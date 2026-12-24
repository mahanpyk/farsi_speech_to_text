import 'dart:math' as math;
import 'dart:typed_data';

import 'pcm16_decoder.dart';

const _targetRate = 16000;

/// Reads mono PCM16 WAV samples and converts them to 16 kHz normalized audio.
Float32List decodeWavPcm16(Uint8List bytes) {
  const invalid = FormatException('Expected a non-empty mono, 16-bit PCM WAV.');
  final view = ByteData.sublistView(bytes);
  if (bytes.length < 12 ||
      view.getUint32(0) != 0x52494646 ||
      view.getUint32(8) != 0x57415645) {
    throw invalid;
  }
  final limit = view.getUint32(4, Endian.little) + 8;
  if (limit > bytes.length) throw invalid;

  var rate = 0;
  Uint8List? pcm;
  for (var offset = 12; offset + 8 <= limit;) {
    final type = view.getUint32(offset);
    final length = view.getUint32(offset + 4, Endian.little);
    final start = offset + 8;
    final end = start + length;
    if (end > limit) throw invalid;
    if (type == 0x666d7420) {
      if (length < 16 ||
          view.getUint16(start, Endian.little) != 1 ||
          view.getUint16(start + 2, Endian.little) != 1 ||
          view.getUint16(start + 12, Endian.little) != 2 ||
          view.getUint16(start + 14, Endian.little) != 16) {
        throw invalid;
      }
      rate = view.getUint32(start + 4, Endian.little);
    } else if (type == 0x64617461 && pcm == null) {
      pcm = Uint8List.sublistView(bytes, start, end);
    }
    offset = end + length % 2;
  }
  if (rate == 0 ||
      rate > 384000 ||
      pcm == null ||
      pcm.isEmpty ||
      pcm.length.isOdd) {
    throw invalid;
  }
  final samples = Pcm16Decoder().add(pcm);
  if (rate == _targetRate) return samples;

  final resampled = Float32List(
    math.max(1, (samples.length * _targetRate / rate).round()),
  );
  for (var i = 0; i < resampled.length; i++) {
    final position = i * rate / _targetRate;
    final left = math.min(position.floor(), samples.length - 1);
    final right = math.min(left + 1, samples.length - 1);
    resampled[i] =
        samples[left] + (samples[right] - samples[left]) * (position - left);
  }
  return resampled;
}
