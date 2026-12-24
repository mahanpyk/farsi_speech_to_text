'use strict';

const sampleRate = 16000;
const fetchTimeoutMs = 45000;
const cacheName = 'farsi_speech_to_text-tinyasr-444b8ff3';
const defaultModelBase =
  'https://huggingface.co/TelegramMessenger/TinyASR/resolve/444b8ff30da9237f4b0e9532bf483d158dde40cb/models/';

// Same pinned compressed assets and checksums as the native model manifest.
const modelAssets = [
  ['fa.tzf.gz', 35815690, '88dce8f9af55e337f325834222808017fe5764a35e5a8ac52375b4779808e71f'],
  ['silero_vad.onnx.gz', 1936861, '4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13'],
];

let modulePromise;
let recognizer;
let live;
let commands = Promise.resolve();

class AudioFormatError extends Error {}

self.onmessage = ({ data }) => {
  commands = commands.then(async () => {
    try {
      const text = await dispatch(data);
      self.postMessage({ id: data.id, text });
    } catch (error) {
      self.postMessage({
        id: data.id,
        error: error instanceof Error ? error.message : String(error),
        formatError: error instanceof AudioFormatError,
      });
    }
  });
};

async function dispatch({ id, type, modelBase, bytes }) {
  switch (type) {
    case 'prepare': {
      let sent = -1;
      await prepare(modelBase ?? defaultModelBase, fraction => {
        const progress = Math.floor(fraction * 1000) / 1000;
        if (progress !== sent) self.postMessage({ id, progress });
        sent = progress;
      });
      return;
    }
    case 'wav':
      return transcribeWav(bytes);
    case 'begin':
      if (live) throw new Error('A Persian transcription is already running.');
      live = { stream: openStream(), pending: null, hasAudio: false };
      return;
    case 'pcm':
      return addPcm(bytes);
    case 'finish':
      return finishPcm();
    case 'end':
      closeLive();
      return;
    default:
      throw new Error('Unknown Persian speech worker command.');
  }
}

async function loadWasm() {
  const url = new URL('tinyasr.wasm', self.location.href);
  const response = await fetch(url);
  if (!response.ok) throw new Error('Failed to load the TinyASR WebAssembly runtime.');
  const { instance } = await WebAssembly.instantiate(await response.arrayBuffer(), {
    env: { now: () => performance.now() / 1000 },
  });
  const wasm = instance.exports;
  if (wasm.tinyasr_version() !== 9) throw new Error('Unsupported TinyASR runtime version.');
  return wasm;
}

function allocate(wasm, length) {
  const pointer = wasm.tinyasr_alloc(length);
  if (!pointer) throw new Error('TinyASR could not allocate memory.');
  return pointer;
}

function copyBytes(wasm, bytes) {
  const pointer = allocate(wasm, bytes.byteLength);
  new Uint8Array(wasm.memory.buffer, pointer, bytes.byteLength).set(bytes);
  return [pointer, bytes.byteLength];
}

function readString(wasm, pointer) {
  if (!pointer) throw new Error('TinyASR returned no result.');
  const memory = new Uint8Array(wasm.memory.buffer);
  const end = memory.indexOf(0, pointer);
  if (end < 0) throw new Error('TinyASR returned an invalid string.');
  return new TextDecoder().decode(memory.subarray(pointer, end));
}

async function decompress(bytes) {
  const stream = new Blob([bytes]).stream().pipeThrough(new DecompressionStream('gzip'));
  return new Uint8Array(await new Response(stream).arrayBuffer());
}

async function prepare(base, progress) {
  if (recognizer) return;
  if (!navigator.storage?.getDirectory || !crypto.subtle || typeof DecompressionStream !== 'function') {
    throw new Error('This browser does not provide secure local model storage and gzip support.');
  }

  const storage = await navigator.storage.getDirectory();
  const directory = await storage.getDirectoryHandle(cacheName, { create: true });
  const wasm = await (modulePromise ??= loadWasm().catch(error => {
    modulePromise = undefined;
    throw error;
  }));
  const allocations = [];
  const total = modelAssets.reduce((sum, [, bytes]) => sum + bytes, 0);
  let complete = 0;
  progress(0);

  try {
    for (const [name, length, hash] of modelAssets) {
      const file = await directory.getFileHandle(name, { create: true });
      let bytes = await readVerified(file, length, hash);
      if (!bytes) {
        bytes = await download(file, new URL(name, base), length, hash, received => {
          progress((complete + received) / total);
        });
      }
      allocations.push(copyBytes(wasm, await decompress(bytes)));
      complete += length;
      progress(complete / total);
    }

    const errorLength = 256;
    const error = allocate(wasm, errorLength);
    allocations.push([error, errorLength]);
    const model = wasm.tinyasr_load(...allocations[0], ...allocations[1], error, errorLength);
    if (!model) throw new Error(readString(wasm, error) || 'Failed to load the Persian model.');
    recognizer = { wasm, model };
  } catch (error) {
    modulePromise = undefined;
    throw error;
  } finally {
    // The Rust model owns its weights once loaded. Release the input buffers.
    for (const allocation of allocations) wasm.tinyasr_dealloc(...allocation);
  }
}

async function hasExpectedDigest(bytes, hash) {
  const digest = new Uint8Array(await crypto.subtle.digest('SHA-256', bytes));
  const hex = Array.from(digest, byte => byte.toString(16).padStart(2, '0')).join('');
  return hex === hash;
}

async function readVerified(handle, length, hash) {
  const file = await handle.getFile();
  if (file.size !== length) return null;
  const bytes = new Uint8Array(await file.arrayBuffer());
  return await hasExpectedDigest(bytes, hash) ? bytes : null;
}

async function download(handle, url, length, hash, progress) {
  if (typeof handle.createWritable !== 'function') {
    throw new Error('This browser does not provide writable local model storage.');
  }

  let bytes;
  for (let attempt = 0; attempt < 3; attempt++) {
    try {
      bytes = await readDownload(url, length, progress);
      if (!await hasExpectedDigest(bytes, hash)) {
        throw new Error('Model failed SHA-256 verification: ' + url.pathname);
      }
      break;
    } catch (error) {
      if (attempt === 2) throw error;
    }
  }

  // Store only verified bytes, so an interrupted or corrupt download cannot
  // overwrite a valid cached model.
  const writer = await handle.createWritable();
  try {
    await writer.write(bytes);
    await writer.close();
  } catch (error) {
    await writer.abort().catch(() => {});
    throw error;
  }
  return bytes;
}

async function readDownload(url, length, progress) {
  url.searchParams.set('download', 'true');
  const controller = new AbortController();
  let timeout;
  let reader;
  const resetTimeout = () => {
    clearTimeout(timeout);
    timeout = setTimeout(() => controller.abort(), fetchTimeoutMs);
  };

  try {
    resetTimeout();
    const response = await fetch(url, { signal: controller.signal, cache: 'no-store' });
    if (!response.ok || !response.body) {
      throw new Error('Unexpected model download response (HTTP ' + response.status + ').');
    }

    const bytes = new Uint8Array(length);
    reader = response.body.getReader();
    let offset = 0;
    for (;;) {
      resetTimeout();
      const { done, value } = await reader.read();
      if (done) break;
      if (offset + value.byteLength > bytes.length) {
        throw new Error('The model response exceeded its expected size.');
      }
      bytes.set(value, offset);
      offset += value.byteLength;
      progress(offset);
    }
    if (offset !== bytes.length) throw new Error('The model response ended early.');
    return bytes;
  } finally {
    clearTimeout(timeout);
    if (reader) reader.releaseLock();
    controller.abort();
  }
}

function appendWords(text, words) {
  for (const word of words) {
    if (text && !word.join) text += ' ';
    text += word.text;
  }
  return text;
}

// TinyASR re-decodes the uncommitted part of the sentence during live input.
// Keep the committed prefix and replace the partial words on each update.
class Transcript {
  committed = '';
  partial = [];

  apply(events) {
    for (const event of events) {
      switch (event.type) {
        case 'commit':
          this.committed = appendWords(this.committed, event.words);
          this.partial = [];
          break;
        case 'replace':
          this.committed = appendWords('', event.words);
          this.partial = [];
          break;
        case 'partial':
          this.partial = [...event.open, ...event.tail];
          break;
      }
    }
  }

  get text() {
    return appendWords(this.committed, this.partial).trim();
  }
}

class TinyAsrStream {
  constructor(wasm, model) {
    this.wasm = wasm;
    this.transcript = new Transcript();
    const language = copyBytes(wasm, new TextEncoder().encode('fa\0'));
    try {
      this.handle = wasm.tinyasr_session_new(model, language[0], language[0], wasm.tinyasr_clock(), 4, 0);
      if (!this.handle) throw new Error('Failed to open a Persian audio stream.');
    } finally {
      wasm.tinyasr_dealloc(...language);
    }
  }

  add(samples) {
    if (samples.length === 0) return;
    const wasm = this.wasm;
    const pointer = allocate(wasm, samples.byteLength);
    try {
      new Float32Array(wasm.memory.buffer, pointer, samples.length).set(samples);
      this.transcript.apply(JSON.parse(readString(wasm, wasm.tinyasr_session_push(this.handle, pointer, samples.length))));
    } finally {
      wasm.tinyasr_dealloc(pointer, samples.byteLength);
    }
  }

  finish() {
    const wasm = this.wasm;
    this.transcript.apply(JSON.parse(readString(wasm, wasm.tinyasr_session_finish(this.handle))));
    return this.text;
  }

  get text() { return this.transcript.text; }

  free() { this.wasm.tinyasr_session_free(this.handle); }
}

function openStream() {
  if (!recognizer) throw new Error('The Persian recognition model is not ready.');
  return new TinyAsrStream(recognizer.wasm, recognizer.model);
}

function addPcm(bytes) {
  if (!live) throw new Error('No live Persian transcription is running.');
  const pending = live.pending;
  const samples = new Float32Array(Math.floor((bytes.length + (pending === null ? 0 : 1)) / 2));
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  let offset = 0;
  let sample = 0;
  if (pending !== null && bytes.length > 0) {
    samples[sample++] = ((view.getInt8(0) << 8) | pending) / 32768;
    offset++;
  }
  while (offset + 1 < bytes.length) {
    samples[sample++] = view.getInt16(offset, true) / 32768;
    offset += 2;
  }
  if (bytes.length > 0) {
    live.pending = offset < bytes.length ? bytes[offset] : null;
  }
  if (samples.length > 0) {
    live.hasAudio = true;
    live.stream.add(samples);
  }
  return live.stream.text;
}

function finishPcm() {
  if (!live) throw new Error('No live Persian transcription is running.');
  try {
    if (live.pending !== null) throw new AudioFormatError('PCM16 input ends with an incomplete sample.');
    return live.hasAudio ? live.stream.finish() : '';
  } finally {
    closeLive();
  }
}

function closeLive() {
  if (!live) return;
  live.stream.free();
  live = undefined;
}

function transcribeWav(bytes) {
  const { view, dataOffset, dataLength, rate } = readWav(bytes);
  const stream = openStream();
  try {
    const sourceCount = dataLength / 2;
    const count = Math.max(1, Math.round(sourceCount * sampleRate / rate));
    // TinyASR always consumes 16 kHz audio. Resample other WAV rates while
    // keeping only one short chunk of decoded samples in memory.
    for (let offset = 0; offset < count; offset += 1600) {
      const samples = new Float32Array(Math.min(count - offset, 1600));
      for (let i = 0; i < samples.length; i++) {
        const source = (offset + i) * rate / sampleRate;
        const left = Math.min(Math.floor(source), sourceCount - 1);
        const right = Math.min(left + 1, sourceCount - 1);
        const fraction = source - left;
        const a = view.getInt16(dataOffset + left * 2, true);
        const b = view.getInt16(dataOffset + right * 2, true);
        samples[i] = (a + fraction * (b - a)) / 32768;
      }
      stream.add(samples);
    }
    return stream.finish();
  } finally {
    stream.free();
  }
}

function readWav(bytes) {
  const formatError = new AudioFormatError('Expected a non-empty mono, 16-bit PCM WAV.');
  const view = new DataView(bytes.buffer, bytes.byteOffset, bytes.byteLength);
  // RIFF/WAVE chunk identifiers read as four ASCII bytes in order.
  if (view.byteLength < 12 || view.getUint32(0) !== 0x52494646 || view.getUint32(8) !== 0x57415645) {
    throw formatError;
  }
  const limit = view.getUint32(4, true) + 8;
  if (limit > view.byteLength) throw formatError;

  let rate = 0;
  let dataOffset = 0;
  let dataLength = 0;
  for (let offset = 12; offset + 8 <= limit;) {
    const type = view.getUint32(offset);
    const length = view.getUint32(offset + 4, true);
    const start = offset + 8;
    const end = start + length;
    if (end > limit) throw formatError;

    if (type === 0x666d7420) { // fmt
      if (
        length < 16 || view.getUint16(start, true) !== 1 ||
        view.getUint16(start + 2, true) !== 1 ||
        view.getUint16(start + 12, true) !== 2 ||
        view.getUint16(start + 14, true) !== 16
      ) throw formatError;
      rate = view.getUint32(start + 4, true);
    } else if (type === 0x64617461 && dataLength === 0) { // data
      dataOffset = start;
      dataLength = length;
    }

    offset = end + (length % 2);
  }

  if (rate === 0 || rate > 384000 || dataLength === 0 || dataLength % 2 !== 0) throw formatError;
  return { view, dataOffset, dataLength, rate };
}
