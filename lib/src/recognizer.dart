import 'dart:async';
import 'dart:ffi';
import 'dart:io';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:path/path.dart' as p;

import 'farsi_model.dart';
import 'farsi_transcript.dart';
import 'pcm16_decoder.dart';
import 'tinyasr_bindings.dart' as tiny;
import 'tinyasr_events.dart';
import 'wav_pcm16.dart';

const _sampleRate = 16000;

/// Recognizes Persian speech locally with the compact TinyASR model.
final class FarsiSpeechToText {
  /// Creates a recognizer backed by [model] and [numThreads] CPU threads.
  FarsiSpeechToText({required this.model, this.numThreads = 2}) {
    RangeError.checkValueInInterval(numThreads, 1, 32, 'numThreads');
  }

  /// The installed Persian model.
  final FarsiModel model;

  /// The number of inference threads, between 1 and 32.
  final int numThreads;

  /// Transcribes a non-empty mono, 16-bit PCM WAV file.
  ///
  /// Loads the WAV into memory and runs inference in a background isolate.
  /// Throws a [FormatException] if the WAV cannot be decoded.
  Future<String> transcribeWav(String path) async {
    if (!await File(path).exists()) {
      throw FileSystemException('Audio file not found', path);
    }
    await model.verify();
    final directory = model.directory.path;
    final threads = numThreads;
    return Isolate.run(() => _decodeWav(path, directory, threads));
  }

  /// Transcribes a stream of 16 kHz mono, signed little-endian PCM16 audio.
  ///
  /// Each event contains the full transcript so far. Closing [audio] flushes
  /// the buffered samples and produces one final update, even for empty input.
  /// Cancel the returned subscription to release recognition resources early.
  Stream<FarsiTranscript> transcribePcm16(Stream<Uint8List> audio) {
    late final StreamController<FarsiTranscript> results;
    StreamIterator<Uint8List>? input;
    var canceled = false;

    Future<void> recognize() async {
      final replyPort = ReceivePort();
      final replies = StreamIterator<Object?>(replyPort);
      SendPort? commands;
      try {
        await model.verify();
        if (canceled) return;
        await Isolate.spawn(
          _decodeStream,
          (replyPort.sendPort, model.directory.path, numThreads),
          onError: replyPort.sendPort,
          onExit: replyPort.sendPort,
        );
        final commandPort = await _readReply(replies) as SendPort;
        commands = commandPort;
        if (canceled) return;
        final source = input = StreamIterator(audio);
        var previous = '';
        while (!canceled && await source.moveNext()) {
          final bytes = source.current;
          if (bytes.isEmpty) continue;
          commandPort.send(TransferableTypedData.fromList([bytes]));
          final text = await _readReply(replies) as String;
          if (!canceled && text != previous) {
            previous = text;
            results.add(FarsiTranscript(text: text, isFinal: false));
          }
        }
        if (canceled) return;
        commandPort.send(true);
        final text = await _readReply(replies) as String;
        if (!canceled) results.add(FarsiTranscript(text: text, isFinal: true));
      } catch (error, stack) {
        if (!canceled) results.addError(error, stack);
      } finally {
        commands?.send(null);
        await input?.cancel();
        await replies.cancel();
        replyPort.close();
        unawaited(results.close());
      }
    }

    results = StreamController(
      onListen: () => unawaited(recognize()),
      onCancel: () async {
        canceled = true;
        await input?.cancel();
      },
    );
    return results.stream;
  }
}

Future<Object> _readReply(StreamIterator<Object?> replies) async {
  if (await replies.moveNext()) {
    final message = replies.current;
    if (message is List<Object?> && message.length == 2) {
      throw RemoteError(message[0].toString(), message[1].toString());
    }
    if (message is FormatException) throw message;
    if (message != null) return message;
  }
  throw StateError('The Persian speech recognizer exited unexpectedly.');
}

Future<void> _decodeStream((SendPort, String, int) options) async {
  final (replies, directory, threads) = options;
  final engine = _Engine.open(directory, threads);
  final commands = ReceivePort();
  final decoder = Pcm16Decoder();
  var hasAudio = false;
  var previous = '';

  try {
    replies.send(commands.sendPort);
    await for (final input in commands) {
      if (input == null) break;
      if (input == true) {
        final String text;
        try {
          decoder.finish();
          text = hasAudio ? engine.finish() : '';
        } on FormatException catch (error) {
          replies.send(error);
          break;
        }
        replies.send(text);
        break;
      }

      final bytes = (input as TransferableTypedData)
          .materialize()
          .asUint8List();
      final samples = decoder.add(bytes);
      if (samples.isNotEmpty) {
        hasAudio = true;
        engine.add(samples);
        previous = engine.text;
      }
      replies.send(previous);
    }
  } finally {
    commands.close();
    engine.close();
  }
}

String _decodeWav(String path, String directory, int threads) {
  final samples = decodeWavPcm16(File(path).readAsBytesSync());
  final engine = _Engine.open(directory, threads);
  try {
    const chunkSize = _sampleRate ~/ 10;
    for (var offset = 0; offset < samples.length; offset += chunkSize) {
      final end = math.min(offset + chunkSize, samples.length);
      engine.add(Float32List.sublistView(samples, offset, end));
    }
    return engine.finish();
  } finally {
    engine.close();
  }
}

final class _Engine {
  _Engine(this._models, this._session);

  factory _Engine.open(String directory, int threads) {
    final models = using((arena) {
      const errorLength = 512;
      final error = arena<Uint8>(errorLength).cast<Utf8>();
      final models = tiny.loadModels(
        p.join(directory, modelName).toNativeUtf8(allocator: arena),
        p.join(directory, vadName).toNativeUtf8(allocator: arena),
        error,
        errorLength,
      );
      if (models == nullptr) {
        throw FarsiModelException(
          'TinyASR could not load the model: ${error.toDartString()}',
          directory,
        );
      }
      return models;
    });
    try {
      tiny.setThreads(models, threads);
      final session = using((arena) {
        final language = 'fa'.toNativeUtf8(allocator: arena);
        return tiny.newSession(models, language, language, nullptr, 4, 0);
      });
      if (session == nullptr) {
        throw StateError('TinyASR could not open a session.');
      }
      return _Engine(models, session);
    } catch (_) {
      tiny.freeModels(models);
      rethrow;
    }
  }

  final Pointer<tiny.TinyAsrModels> _models;
  final Pointer<tiny.TinyAsrSession> _session;
  final _events = TinyAsrEvents();

  String get text => _events.text;

  void add(Float32List samples) {
    using((arena) {
      final pcm = arena<Float>(samples.length);
      pcm.asTypedList(samples.length).setAll(0, samples);
      _apply(tiny.pushSession(_session, pcm, samples.length));
    });
  }

  String finish() {
    _apply(tiny.finishSession(_session));
    return text;
  }

  void _apply(Pointer<Utf8> events) {
    if (events == nullptr) {
      throw StateError('TinyASR did not return session events.');
    }
    _events.add(events.toDartString());
  }

  void close() {
    tiny.freeSession(_session);
    tiny.freeModels(_models);
  }
}
