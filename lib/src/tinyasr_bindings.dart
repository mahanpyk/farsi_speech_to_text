import 'dart:ffi';

import 'package:ffi/ffi.dart';

const _asset = 'package:farsi_speech_to_text/tinyasr';

final class TinyAsrModels extends Opaque {}

final class TinyAsrSession extends Opaque {}

@Native<
  Pointer<TinyAsrModels> Function(
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Size,
  )
>(symbol: 'tinyasr_load_file', assetId: _asset)
external Pointer<TinyAsrModels> loadModels(
  Pointer<Utf8> modelPath,
  Pointer<Utf8> vadPath,
  Pointer<Utf8> error,
  int errorLength,
);

@Native<Void Function(Pointer<TinyAsrModels>, Uint32)>(
  symbol: 'tinyasr_set_threads',
  assetId: _asset,
)
external void setThreads(Pointer<TinyAsrModels> models, int threads);

@Native<Void Function(Pointer<TinyAsrModels>)>(
  symbol: 'tinyasr_free',
  assetId: _asset,
)
external void freeModels(Pointer<TinyAsrModels> models);

@Native<
  Pointer<TinyAsrSession> Function(
    Pointer<TinyAsrModels>,
    Pointer<Utf8>,
    Pointer<Utf8>,
    Pointer<NativeFunction<Double Function()>>,
    Uint32,
    Int32,
  )
>(symbol: 'tinyasr_session_new', assetId: _asset)
external Pointer<TinyAsrSession> newSession(
  Pointer<TinyAsrModels> models,
  Pointer<Utf8> languages,
  Pointer<Utf8> startLanguage,
  Pointer<NativeFunction<Double Function()>> clock,
  int beam,
  int lowCpu,
);

@Native<Pointer<Utf8> Function(Pointer<TinyAsrSession>, Pointer<Float>, Size)>(
  symbol: 'tinyasr_session_push',
  assetId: _asset,
)
external Pointer<Utf8> pushSession(
  Pointer<TinyAsrSession> session,
  Pointer<Float> pcm,
  int length,
);

@Native<Pointer<Utf8> Function(Pointer<TinyAsrSession>)>(
  symbol: 'tinyasr_session_finish',
  assetId: _asset,
)
external Pointer<Utf8> finishSession(Pointer<TinyAsrSession> session);

@Native<Void Function(Pointer<TinyAsrSession>)>(
  symbol: 'tinyasr_session_free',
  assetId: _asset,
)
external void freeSession(Pointer<TinyAsrSession> session);
