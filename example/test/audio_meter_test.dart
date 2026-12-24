import 'dart:typed_data';

import 'package:farsi_speech_to_text_example/audio_meter.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('AudioMeter', () {
    late AudioMeter meter;

    setUp(() {
      meter = AudioMeter();
      addTearDown(meter.dispose);
    });

    test('preserves a signed PCM16 peak split across packets', () {
      final frame = Uint8List(1280);
      ByteData.sublistView(frame).setInt16(1278, -8192, Endian.little);
      meter.add(frame.sublist(0, 1279));
      expect(meter.levels.last, 0);
      meter.add(frame.sublist(1279));
      expect(meter.levels.last, 0.25);
      meter.add(Uint8List(1280));
      expect(meter.levels.reversed.take(2), [0, 0.25]);
    });

    test('resets the clock, waveform and trailing byte between takes', () {
      meter.add(Uint8List(32001)..fillRange(0, 32001, 127));
      expect(meter.elapsed, '00:01');
      expect(meter.levels.last, greaterThan(0));
      meter.reset();
      expect(meter.elapsed, '00:00');
      meter.add(Uint8List(1280));
      expect(meter.levels, everyElement(0));
    });
  });
}
