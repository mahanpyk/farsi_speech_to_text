import 'dart:typed_data';

import 'package:farsi_speech_to_text/src/wav_pcm16.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads mono PCM16 after a padded metadata chunk at 16 kHz', () {
    final wav = _wav(16000);
    expect(decodeWavPcm16(wav), [0, 0.5, -0.5]);
  });

  test('resamples a WAV using the source rate', () {
    expect(decodeWavPcm16(_wav(8000)), [0, 0.25, 0.5, 0, -0.5, -0.5]);
  });

  test('rejects truncated data and stereo WAV files', () {
    final wav = _wav(16000);
    expect(
      () => decodeWavPcm16(wav.sublist(0, wav.length - 1)),
      throwsFormatException,
    );
    ByteData.sublistView(wav).setUint16(32, 2, Endian.little);
    expect(() => decodeWavPcm16(wav), throwsFormatException);
  });
}

Uint8List _wav(int rate) {
  final bytes = Uint8List(60);
  final view = ByteData.sublistView(bytes);
  bytes.setRange(0, 4, 'RIFF'.codeUnits);
  view.setUint32(4, bytes.length - 8, Endian.little);
  bytes.setRange(8, 12, 'WAVE'.codeUnits);
  bytes.setRange(12, 16, 'JUNK'.codeUnits);
  view.setUint32(16, 1, Endian.little);
  bytes.setRange(22, 26, 'fmt '.codeUnits);
  view.setUint32(26, 16, Endian.little);
  view.setUint16(30, 1, Endian.little);
  view.setUint16(32, 1, Endian.little);
  view.setUint32(34, rate, Endian.little);
  view.setUint32(38, rate * 2, Endian.little);
  view.setUint16(42, 2, Endian.little);
  view.setUint16(44, 16, Endian.little);
  bytes.setRange(46, 50, 'data'.codeUnits);
  view.setUint32(50, 6, Endian.little);
  view.setInt16(54, 0, Endian.little);
  view.setInt16(56, 16384, Endian.little);
  view.setInt16(58, -16384, Endian.little);
  return bytes;
}
