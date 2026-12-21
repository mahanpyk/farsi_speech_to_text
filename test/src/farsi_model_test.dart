import 'dart:io';

import 'package:farsi_speech_to_text/farsi_speech_to_text.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late Directory directory;
  late FarsiModel model;
  late HttpServer server;

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('persian_model_test_');
    model = FarsiModel.at(directory);
    server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
  });

  tearDown(() async {
    await server.close(force: true);
    await directory.delete(recursive: true);
  });

  test('checks file digests even when every size matches', () async {
    for (final entry in {
      'silero_vad.onnx': 2204103,
      'fa.tzf': 40114515,
    }.entries) {
      final file = await File(
        '${directory.path}/${entry.key}',
      ).open(mode: FileMode.write);
      await file.truncate(entry.value);
      await file.close();
    }

    expect(await model.isInstalled(), isTrue);
    await expectLater(
      model.verify(),
      throwsA(
        isA<FarsiModelException>().having(
          (e) => e.path,
          'path',
          endsWith('/silero_vad.onnx'),
        ),
      ),
    );
  });

  test('discards a download with the right size and a wrong digest', () async {
    final requests = <String>[];
    server.listen((request) {
      requests.add(request.uri.path);
      request.response
        ..contentLength = 1936861
        ..add(List.filled(1936861, 0));
      request.response.close();
    });
    final client = _LocalClient(server.port);
    final progress = <double>[];

    await HttpOverrides.runZoned(() async {
      await expectLater(
        model.download(onProgress: progress.add),
        throwsA(isA<FarsiModelException>()),
      );
    }, createHttpClient: (_) => client);

    expect(requests, hasLength(1));
    expect(requests.single, endsWith('/silero_vad.onnx.gz'));
    expect(progress, isNotEmpty);
    expect(progress.first, 0);
    expect(progress.last, greaterThan(0));
    expect(await directory.list().toList(), isEmpty);
  });

  test(
    'installs both pinned archives and reuses their decompressed files',
    () async {
      final archiveDirectory = Directory(
        Platform.environment['FARSI_TEST_ARCHIVES']!,
      );
      final requests = <String>[];
      server.listen((request) async {
        final name = request.uri.pathSegments.last;
        requests.add(name);
        final archive = File('${archiveDirectory.path}/$name');
        request.response.contentLength = await archive.length();
        await request.response.addStream(archive.openRead());
        await request.response.close();
      });
      final client = _LocalClient(server.port);
      final progress = <double>[];
      await HttpOverrides.runZoned(() async {
        await model.download(onProgress: progress.add);
        expect(await model.isInstalled(), isTrue);
        await FarsiModel.at(directory).verify();
        expect(await directory.list().length, 2);
        await model.download();
      }, createHttpClient: (_) => client);

      expect(requests, ['silero_vad.onnx.gz', 'fa.tzf.gz']);
      expect(progress.first, 0);
      expect(progress.last, 1);
    },
    skip: Platform.environment['FARSI_TEST_ARCHIVES'] == null
        ? 'Requires the two pinned model archives.'
        : false,
  );

  test('retries a failed HTTP response and shares the download', () async {
    var requests = 0;
    server.listen((request) {
      requests++;
      request.response
        ..statusCode = HttpStatus.serviceUnavailable
        ..close();
    });
    final client = _LocalClient(server.port);

    await HttpOverrides.runZoned(() async {
      final first = model.download();
      final second = model.download();
      await Future.wait([
        expectLater(first, throwsA(isA<HttpException>())),
        expectLater(second, throwsA(isA<HttpException>())),
      ]);
    }, createHttpClient: (_) => client);

    expect(requests, 3);
    expect(await directory.list().toList(), isEmpty);
  });
}

final class _LocalClient implements HttpClient {
  _LocalClient(this.port);

  final int port;
  final HttpClient _client = HttpClient();

  @override
  set connectionTimeout(Duration? timeout) =>
      _client.connectionTimeout = timeout;

  @override
  Future<HttpClientRequest> getUrl(Uri url) => _client.getUrl(
    url.replace(
      scheme: 'http',
      host: InternetAddress.loopbackIPv4.address,
      port: port,
    ),
  );

  @override
  void close({bool force = false}) => _client.close(force: force);

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}
