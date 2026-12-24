const assert = require('node:assert/strict');
const { webcrypto } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const test = require('node:test');
const vm = require('node:vm');

const workerSource = fs.readFileSync(path.join(__dirname, '../../assets/farsi_worker.js'), 'utf8');

function createWorker(environment = {}) {
  const messages = [];
  const context = vm.createContext({
    self: {
      location: { href: 'https://app.test/assets/packages/farsi_speech_to_text/assets/farsi_worker.js' },
      postMessage: message => messages.push(message),
    },
    AbortController, Blob, DataView, DecompressionStream, Float32Array,
    Response, TextDecoder, TextEncoder, Uint8Array, URL, WebAssembly,
    crypto: webcrypto, performance, clearTimeout, setTimeout,
    ...environment,
  });
  vm.runInContext(workerSource, context, { filename: 'farsi_worker.js' });
  let nextId = 0;
  return {
    context,
    async request(type, fields = {}) {
      const id = nextId++;
      context.self.onmessage({ data: { id, type, ...fields } });
      await vm.runInContext('commands', context);
      const replies = messages.splice(0).filter(message => message.id === id);
      const reply = replies.pop();
      assert.ok(reply, `No reply for ${type}`);
      return { reply, progress: replies.map(message => message.progress) };
    },
  };
}

// Keep the event contract covered without downloading or allocating the model.
test('TinyASR events produce cumulative and replaceable text', () => {
  const { context } = createWorker();
  const transcript = vm.runInContext('new Transcript()', context);
  transcript.apply([{ type: 'partial', open: [{ text: 'سلام' }], tail: [{ text: 'دن' }] }]);
  assert.equal(transcript.text, 'سلام دن');
  transcript.apply([{ type: 'partial', open: [{ text: 'سلام' }], tail: [{ text: 'دنیا' }] }]);
  assert.equal(transcript.text, 'سلام دنیا');
  transcript.apply([{ type: 'commit', words: [{ text: 'سلام' }, { text: 'دنیا' }] }]);
  assert.equal(transcript.text, 'سلام دنیا');
  transcript.apply([{ type: 'partial', open: [], tail: [{ text: '!', join: true }] }]);
  assert.equal(transcript.text, 'سلام دنیا!');
  transcript.apply([{ type: 'replace', words: [{ text: 'سلام دنیا!' }] }]);
  assert.equal(transcript.text, 'سلام دنیا!');
});

// Optional real-model test. Set FARSI_WEB_TEST_FIXTURES to a directory containing
// the pinned fa.tzf.gz, silero_vad.onnx.gz, and a mono 16 kHz PCM sample.wav.
const fixtures = process.env.FARSI_WEB_TEST_FIXTURES;
test('verified TinyASR model streams partial and final Persian text and is cached', {
  skip: !fixtures,
}, async () => {
  const files = new Map();
  const requests = [];
  let failOnce = true;
  let corruptOnce = true;
  const assets = Object.fromEntries(['fa.tzf.gz', 'silero_vad.onnx.gz'].map(name => [name, fs.readFileSync(path.join(fixtures, name))]));
  const directory = {
    async getFileHandle(name) {
      return {
        async getFile() { return new Blob([files.get(name) ?? new Uint8Array()]); },
        async createWritable() {
          const chunks = [];
          return {
            async write(chunk) { chunks.push(Buffer.from(chunk)); },
            async close() { files.set(name, Buffer.concat(chunks)); },
            async abort() {},
          };
        },
      };
    },
  };
  const environment = {
    navigator: { storage: { async getDirectory() {
      return { async getDirectoryHandle() { return directory; } };
    } } },
    async fetch(url, options = {}) {
      const name = new URL(url).pathname.split('/').pop();
      if (name === 'tinyasr.wasm') {
        return new Response(fs.readFileSync(path.join(__dirname, '../../assets/tinyasr.wasm')));
      }
      requests.push(name);
      assert.ok(assets[name], `Unexpected model asset ${name}`);
      if (name === 'fa.tzf.gz' && failOnce) {
        failOnce = false;
        return new Response('', { status: 503 });
      }
      const bytes = assets[name];
      if (name === 'silero_vad.onnx.gz' && corruptOnce) {
        corruptOnce = false;
        return new Response(new Uint8Array(bytes.length));
      }
      assert.equal(options.headers?.Range, undefined);
      return new Response(bytes);
    },
  };
  const worker = createWorker(environment);
  const prepared = await worker.request('prepare');
  assert.equal(prepared.reply.error, undefined);
  assert.equal(prepared.progress[0], 0);
  assert.equal(prepared.progress.at(-1), 1);
  assert.equal(requests.filter(name => name === 'fa.tzf.gz').length, 2, 'HTTP error retried');
  assert.equal(requests.filter(name => name === 'silero_vad.onnx.gz').length, 2, 'Bad checksum retried');
  assert.deepEqual(files.get('fa.tzf.gz'), assets['fa.tzf.gz']);
  assert.deepEqual(files.get('silero_vad.onnx.gz'), assets['silero_vad.onnx.gz']);

  const wav = fs.readFileSync(path.join(fixtures, 'sample.wav'));
  assert.equal(wav.toString('ascii', 36, 40), 'data');
  const pcm = wav.subarray(44);
  assert.equal((await worker.request('begin')).reply.error, undefined);
  let partial = '';
  for (let offset = 0; offset < pcm.length; offset += 3189) {
    const { reply } = await worker.request('pcm', { bytes: pcm.subarray(offset, offset + 3189) });
    assert.equal(reply.error, undefined);
    if (reply.text) partial = reply.text;
  }
  assert.match(partial, /[آابپتثجچحخدذرزژسشصضطظعغفقکگلمنوهی]/);
  const finished = await worker.request('finish');
  assert.equal(finished.reply.error, undefined);
  assert.match(finished.reply.text, /[آابپتثجچحخدذرزژسشصضطظعغفقکگلمنوهی]/);

  await worker.request('begin');
  assert.equal((await worker.request('pcm', { bytes: Uint8Array.of(0xff) })).reply.error, undefined);
  assert.equal((await worker.request('finish')).reply.formatError, true);
  await worker.request('begin');
  assert.equal((await worker.request('finish')).reply.text, '');

  const secondWorker = createWorker(environment);
  requests.length = 0;
  assert.equal((await secondWorker.request('prepare')).reply.error, undefined);
  assert.deepEqual(requests, [], 'Cache reused across workers');
  const wavResult = await secondWorker.request('wav', { bytes: wav });
  assert.equal(wavResult.reply.error, undefined);
  assert.match(wavResult.reply.text, /[آابپتثجچحخدذرزژسشصضطظعغفقکگلمنوهی]/);
  assert.equal(wavResult.reply.text, finished.reply.text);
});
