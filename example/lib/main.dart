import 'dart:async';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';

import 'audio_meter.dart';
import 'demo_backend.dart';
import 'demo_backend_native.dart'
    if (dart.library.js_interop) 'demo_backend_web.dart';

const _background = Color(0xFF0C1118);
const _mint = Color(0xFF76E4C1);
const _muted = Color(0xFFA0B1C2);
const _coral = Color(0xFFFF827A);
const _border = Color(0xFF2B3947);

void main() => runApp(const FarsiDemo());

class FarsiDemo extends StatelessWidget {
  const FarsiDemo({
    super.key,
    this.locateBackend = createBackend,
    this.createRecorder = AudioRecorder.new,
  });

  final Future<DemoBackend> Function() locateBackend;
  final AudioRecorder Function() createRecorder;

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'گفتار فارسی به متن',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      brightness: Brightness.dark,
      colorSchemeSeed: _mint,
      scaffoldBackgroundColor: _background,
      fontFamily: 'Vazirmatn',
      snackBarTheme: const SnackBarThemeData(
        backgroundColor: _border,
        contentTextStyle: TextStyle(
          color: Colors.white,
          fontFamily: 'Vazirmatn',
        ),
      ),
    ),
    home: Directionality(
      textDirection: TextDirection.rtl,
      child: _TranscriptionPage(
        locateBackend: locateBackend,
        createRecorder: createRecorder,
      ),
    ),
  );
}

enum _Phase { checking, idle, downloading, opening, recording, finishing, file }

class _TranscriptionPage extends StatefulWidget {
  const _TranscriptionPage({
    required this.locateBackend,
    required this.createRecorder,
  });

  final Future<DemoBackend> Function() locateBackend;
  final AudioRecorder Function() createRecorder;

  @override
  State<_TranscriptionPage> createState() => _TranscriptionPageState();
}

class _TranscriptionPageState extends State<_TranscriptionPage> {
  final _meter = AudioMeter();
  final _scroll = ScrollController();
  AudioRecorder? _recorder;
  DemoBackend? _backend;
  _Phase _phase = _Phase.checking;
  bool _ready = false;
  double _progress = 0;
  String _transcript = '';
  String? _error;

  @override
  void initState() {
    super.initState();
    unawaited(_checkModel());
  }

  @override
  void dispose() {
    if (_recorder case final recorder?) unawaited(recorder.dispose());
    _meter.dispose();
    _scroll.dispose();
    _backend?.dispose();
    super.dispose();
  }

  Future<void> _checkModel() async {
    await _run(_Phase.checking, () async {
      final backend = await widget.locateBackend();
      if (!mounted) {
        backend.dispose();
        return;
      }
      _backend = backend;
      final installed = await backend.isPrepared();
      if (mounted) setState(() => _ready = installed);
    });
  }

  Future<void> _download() async {
    await _run(_Phase.downloading, () async {
      await _backend!.prepare(
        onProgress: (fraction) {
          final nextPercent = (fraction * 100).floor() / 100;
          if (mounted && nextPercent != _progress) {
            setState(() => _progress = nextPercent);
          }
        },
      );
      if (mounted) setState(() => _ready = true);
    });
  }

  Future<void> _openFile() async {
    await _run(_Phase.file, () async {
      final file = await openFile(
        acceptedTypeGroups: const [
          XTypeGroup(
            label: 'WAV audio',
            extensions: ['wav'],
            uniformTypeIdentifiers: ['com.microsoft.waveform-audio'],
            mimeTypes: ['audio/wav', 'audio/x-wav'],
          ),
        ],
      );
      if (file == null || !mounted) return;
      _meter.reset();
      setState(() => _transcript = '');
      final transcript = await _backend!.transcribeFile(file);
      if (mounted) setState(() => _transcript = transcript);
    });
  }

  Future<void> _startRecording() async {
    await _run(_Phase.opening, () async {
      final recorder = _recorder ??= widget.createRecorder();
      if (!await recorder.hasPermission()) {
        throw StateError('دسترسی میکروفون را در تنظیمات دستگاه فعال کنید.');
      }
      if (!mounted) return;
      _meter.reset();
      setState(() => _transcript = '');

      try {
        await for (final result in _backend!.transcribePcm16(
          _microphone(recorder),
        )) {
          if (!mounted) break;
          setState(() => _transcript = result.text);
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _scroll.hasClients) {
              _scroll.jumpTo(_scroll.position.maxScrollExtent);
            }
          });
        }
      } finally {
        if (mounted && await recorder.isRecording()) await recorder.stop();
      }
    });
  }

  Stream<Uint8List> _microphone(AudioRecorder recorder) async* {
    if (!mounted) return;
    final stream = await recorder.startStream(
      const RecordConfig(
        encoder: AudioEncoder.pcm16bits,
        sampleRate: 16000,
        numChannels: 1,
      ),
    );
    if (!mounted) return;
    setState(() => _phase = _Phase.recording);
    await for (final bytes in stream) {
      if (!mounted) break;
      _meter.add(bytes);
      yield bytes;
    }
  }

  Future<void> _stopRecording() async {
    setState(() => _phase = _Phase.finishing);
    try {
      await _recorder!.stop();
    } catch (error) {
      if (mounted && _phase == _Phase.finishing) {
        setState(() {
          _phase = _Phase.recording;
          _error = error.toString();
        });
      }
    }
  }

  Future<void> _run(_Phase phase, Future<void> Function() action) async {
    setState(() {
      _error = null;
      _phase = phase;
      if (phase == _Phase.downloading) _progress = 0;
    });
    try {
      await action();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        if (needsModelPreparation(error)) {
          _ready = false;
        }
      });
    } finally {
      if (mounted) setState(() => _phase = _Phase.idle);
    }
  }

  String get _status => switch (_phase) {
    _Phase.checking => 'در حال بررسی مدل…',
    _Phase.downloading => 'آماده‌سازی مدل… ${(_progress * 100).round()}٪',
    _Phase.opening => 'در حال آماده‌سازی میکروفون…',
    _Phase.recording => 'در حال ضبط',
    _Phase.finishing => 'در حال تکمیل متن…',
    _Phase.file => 'در حال باز کردن یا پردازش فایل…',
    _Phase.idle when _ready => 'آمادهٔ تبدیل آفلاین',
    _Phase.idle when _backend != null =>
      'آماده‌سازی مدل · دانلود اولیه حدود ۳۸ مگابایت',
    _Phase.idle => 'پوشهٔ مدل در دسترس نیست',
  };

  Future<void> _copy() async {
    await Clipboard.setData(ClipboardData(text: _transcript));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('متن کپی شد')));
  }

  static const _labelStyle = TextStyle(
    fontSize: 16,
    fontWeight: FontWeight.w600,
  );
  bool get _live => _phase == _Phase.recording || _phase == _Phase.finishing;

  @override
  Widget build(BuildContext context) {
    final compact = MediaQuery.sizeOf(context).width < 560;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: compact ? 16 : 32,
              vertical: 24,
            ),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _header(compact),
                  const SizedBox(height: 24),
                  _recordingPanel(compact),
                  if (_error case final error?) ...[
                    const SizedBox(height: 14),
                    Text(error, style: const TextStyle(color: _coral)),
                  ],
                  const SizedBox(height: 20),
                  _controls(),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _header(bool compact) => Row(
    children: [
      const Icon(Icons.graphic_eq_rounded, color: _mint, size: 34),
      const SizedBox(width: 10),
      Expanded(
        child: Text(
          'گفتار فارسی به متن',
          style: TextStyle(
            fontSize: compact ? 21 : 28,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      const Text(
        'TinyASR',
        style: TextStyle(
          color: _muted,
          fontWeight: FontWeight.w600,
          fontSize: 15,
        ),
      ),
    ],
  );

  Widget _recordingPanel(bool compact) {
    final idle = _phase == _Phase.idle;
    final inset = compact ? 18.0 : 28.0;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: const Color(0xFF151E29),
        border: Border.all(color: _border),
        borderRadius: BorderRadius.circular(24),
      ),
      child: Padding(
        padding: EdgeInsets.all(inset),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _statusRow(),
            if (_phase == _Phase.downloading)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 20),
                child: LinearProgressIndicator(value: _progress),
              )
            else if (_ready)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: RepaintBoundary(
                  child: CustomPaint(
                    size: Size.fromHeight(compact ? 76 : 102),
                    painter: Waveform(_meter),
                  ),
                ),
              ),
            if (!_ready && _backend != null)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 14),
                child: FilledButton.tonalIcon(
                  onPressed: idle ? _download : null,
                  icon: const Icon(Icons.download),
                  label: const Text('آماده‌سازی مدل'),
                ),
              ),
            const Divider(height: 1, color: _border),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: Text(
                    _live ? 'متن زنده' : 'متن گفتار',
                    style: _labelStyle.copyWith(color: _live ? _mint : _muted),
                  ),
                ),
                IconButton(
                  onPressed: _transcript.isEmpty ? null : _copy,
                  tooltip: 'کپی متن',
                  color: _muted,
                  icon: const Icon(Icons.copy_rounded, size: 21),
                ),
              ],
            ),
            const SizedBox(height: 6),
            _transcriptText(compact),
          ],
        ),
      ),
    );
  }

  Widget _statusRow() {
    final recording = _phase == _Phase.recording;
    final statusColor = recording
        ? _coral
        : _ready
        ? _mint
        : _muted;
    return Row(
      children: [
        Icon(Icons.circle, size: 10, color: statusColor),
        const SizedBox(width: 10),
        Expanded(
          child: Text(_status, style: _labelStyle.copyWith(color: statusColor)),
        ),
        if (_live || _meter.elapsed != '00:00')
          ListenableBuilder(
            listenable: _meter,
            builder: (context, _) => Text(
              _meter.elapsed,
              textDirection: TextDirection.ltr,
              style: const TextStyle(
                fontSize: 18,
                fontFeatures: [FontFeature.tabularFigures()],
                letterSpacing: 1.5,
              ),
            ),
          ),
      ],
    );
  }

  Widget _transcriptText(bool compact) => ConstrainedBox(
    constraints: BoxConstraints(minHeight: compact ? 130 : 108, maxHeight: 230),
    child: SingleChildScrollView(
      controller: _scroll,
      child: SelectableText(
        _transcript.isNotEmpty
            ? _transcript
            : _live
            ? 'در حال گوش دادن…'
            : 'متن گفتار اینجا نمایش داده می‌شود.',
        style: TextStyle(
          fontSize: _transcript.isEmpty
              ? 17
              : compact
              ? 22
              : 27,
          height: 1.85,
          color: _transcript.isEmpty ? _muted : const Color(0xFFF2F6FB),
        ),
      ),
    ),
  );

  Widget _controls() {
    final idle = _phase == _Phase.idle;
    final recording = _phase == _Phase.recording;
    final buttonShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(14),
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        final stacked =
            constraints.maxWidth < 350 ||
            MediaQuery.textScalerOf(context).scale(16) > 20;
        final width = stacked
            ? constraints.maxWidth
            : (constraints.maxWidth - 14) / 2;
        return Wrap(
          spacing: 14,
          runSpacing: 12,
          children: [
            SizedBox(
              width: width,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: recording ? _coral : _mint,
                  foregroundColor: _background,
                  minimumSize: const Size(0, 54),
                  shape: buttonShape,
                  textStyle: _labelStyle.copyWith(fontFamily: 'Vazirmatn'),
                ),
                onPressed: recording
                    ? _stopRecording
                    : idle && _ready
                    ? _startRecording
                    : null,
                icon: Icon(
                  recording ? Icons.stop_rounded : Icons.mic_rounded,
                  size: 25,
                ),
                label: Text(recording ? 'توقف ضبط' : 'شروع ضبط'),
              ),
            ),
            SizedBox(
              width: width,
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: const Color(0xFFCED9E6),
                  minimumSize: const Size(0, 54),
                  shape: buttonShape,
                  side: const BorderSide(color: _border),
                  textStyle: _labelStyle.copyWith(fontFamily: 'Vazirmatn'),
                ),
                onPressed: idle && _ready ? _openFile : null,
                icon: const Icon(Icons.audio_file_outlined),
                label: const Text('انتخاب فایل WAV'),
              ),
            ),
          ],
        );
      },
    );
  }
}
