import 'dart:async';
import 'dart:typed_data';

import 'package:farsi_speech_to_text/farsi_speech_to_text.dart';
import 'package:farsi_speech_to_text_example/demo_backend.dart';
import 'package:farsi_speech_to_text_example/main.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:record/record.dart';

void main() {
  testWidgets('uses a dark surface even while checking the model', (
    tester,
  ) async {
    final backend = Completer<DemoBackend>();
    await tester.pumpWidget(FarsiDemo(locateBackend: () => backend.future));
    final theme = Theme.of(tester.element(find.byType(Scaffold)));
    expect(theme.brightness, Brightness.dark);
    expect(theme.scaffoldBackgroundColor.computeLuminance(), lessThan(0.05));
    backend.complete(_DemoBackend());
    await tester.pumpAndSettle();
  });

  testWidgets('shows cumulative live text and flushes on stop at phone width', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(360, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final recorder = _Recorder();
    await tester.pumpWidget(
      FarsiDemo(
        locateBackend: () async => _LiveBackend(),
        createRecorder: () => recorder,
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('شروع ضبط'));
    await tester.pumpAndSettle();
    expect(find.text('در حال ضبط'), findsOneWidget);
    recorder.audio.add(Uint8List(32000));
    await tester.pump();
    await tester.pump();
    expect(find.text('سلام'), findsOneWidget);
    expect(find.text('00:01'), findsOneWidget);
    recorder.audio.add(Uint8List(3200));
    await tester.pump();
    await tester.pump();
    expect(find.text('سلام دنیا'), findsOneWidget);
    expect(find.text('سلام'), findsNothing);
    await tester.tap(find.text('توقف ضبط'));
    await tester.pumpAndSettle();
    expect(find.text('سلام دنیا!'), findsOneWidget);
    expect(find.text('شروع ضبط'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('shows a setup failure and keeps recognition unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(
      FarsiDemo(
        locateBackend: () async => throw StateError('Storage unavailable'),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.textContaining('Storage unavailable'), findsOneWidget);
    final record = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'شروع ضبط'),
    );
    expect(record.onPressed, isNull);
  });

  testWidgets('enables recording after preparing and disposes the backend', (
    tester,
  ) async {
    final backend = _DemoBackend();
    await tester.pumpWidget(FarsiDemo(locateBackend: () async => backend));
    await tester.pumpAndSettle();
    final recordButton = find.widgetWithText(FilledButton, 'شروع ضبط');
    expect(tester.widget<FilledButton>(recordButton).onPressed, isNull);

    await tester.tap(find.text('آماده‌سازی مدل'));
    await tester.pumpAndSettle();

    expect(backend.prepareCount, 1);
    expect(tester.widget<FilledButton>(recordButton).onPressed, isNotNull);
    await tester.pumpWidget(const SizedBox.shrink());
    expect(backend.disposed, isTrue);
  });
}

class _DemoBackend implements DemoBackend {
  var prepareCount = 0;
  var disposed = false;

  @override
  Future<bool> isPrepared() async => false;

  @override
  Future<void> prepare({required void Function(double) onProgress}) async {
    prepareCount++;
    onProgress(1);
  }

  @override
  Future<String> transcribeFile(XFile file) async => '';

  @override
  Stream<FarsiTranscript> transcribePcm16(Stream<Uint8List> audio) =>
      const Stream.empty();

  @override
  void dispose() => disposed = true;
}

class _LiveBackend extends _DemoBackend {
  @override
  Future<bool> isPrepared() async => true;

  @override
  Stream<FarsiTranscript> transcribePcm16(Stream<Uint8List> audio) async* {
    var count = 0;
    await for (final _ in audio) {
      count++;
      yield FarsiTranscript(
        text: count == 1 ? 'سلام' : 'سلام دنیا',
        isFinal: false,
      );
    }
    yield const FarsiTranscript(text: 'سلام دنیا!', isFinal: true);
  }
}

class _Recorder implements AudioRecorder {
  final audio = StreamController<Uint8List>();

  @override
  Future<bool> hasPermission({bool request = true}) async => true;

  @override
  Future<Stream<Uint8List>> startStream(RecordConfig config) async =>
      audio.stream;

  @override
  Future<bool> isRecording() async => !audio.isClosed;

  @override
  Future<String?> stop() async {
    await audio.close();
    return null;
  }

  @override
  Future<void> dispose() => audio.close();

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
