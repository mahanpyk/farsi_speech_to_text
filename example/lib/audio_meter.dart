import 'dart:math' as math;
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';

// Each bar represents 40 ms of 16 kHz mono PCM16, independent of packet size.
class AudioMeter extends ChangeNotifier {
  final levels = List<double>.filled(120, 0);
  int _samples = 0;
  int _peak = 0;
  int? _lowByte;

  String get elapsed {
    final seconds = _samples ~/ 16000;
    return '${(seconds ~/ 60).toString().padLeft(2, '0')}:${(seconds % 60).toString().padLeft(2, '0')}';
  }

  void reset() {
    levels.fillRange(0, levels.length, 0);
    _samples = 0;
    _peak = 0;
    _lowByte = null;
    notifyListeners();
  }

  void add(Uint8List bytes) {
    final previous = _samples;
    final data = ByteData.sublistView(bytes);
    var offset = 0;
    if (_lowByte != null && bytes.isNotEmpty) {
      _sample((data.getInt8(0) << 8) | _lowByte!);
      _lowByte = null;
      offset++;
    }
    while (offset + 1 < bytes.length) {
      _sample(data.getInt16(offset, Endian.little));
      offset += 2;
    }
    if (offset < bytes.length) _lowByte = bytes[offset];
    if (previous ~/ 640 != _samples ~/ 640) notifyListeners();
  }

  void _sample(int sample) {
    _peak = math.max(_peak, sample.abs());
    _samples++;
    if (_samples % 640 != 0) return;
    levels.setRange(0, levels.length - 1, levels, 1);
    levels.last = _peak / 32768;
    _peak = 0;
  }
}

class Waveform extends CustomPainter {
  Waveform(this.meter) : super(repaint: meter);

  final AudioMeter meter;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..strokeCap = StrokeCap.round
      ..shader = const LinearGradient(
        colors: [Color(0xFF5689EB), Color(0xFF4FDEC3), Color(0xFF9FF4C8)],
      ).createShader(Offset.zero & size);
    final count = math.min(meter.levels.length, (size.width / 5).floor());
    if (count < 1) return;
    final spacing = size.width / count;
    paint.strokeWidth = spacing * 0.53;
    final middle = size.height / 2;
    // Scale quiet speech to the visible window. Cap the gain so that
    // background noise during silence doesn't fill the display.
    final visible = meter.levels.skip(meter.levels.length - count);
    final peak = visible.fold<double>(0.012, math.max);
    for (var i = 0; i < count; i++) {
      final level = meter.levels[meter.levels.length - count + i];
      final x = (i + 0.5) * spacing;
      final height = (middle - 2) * level / peak;
      canvas.drawLine(
        Offset(x, middle - height),
        Offset(x, middle + height),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(Waveform oldDelegate) => oldDelegate.meter != meter;
}
