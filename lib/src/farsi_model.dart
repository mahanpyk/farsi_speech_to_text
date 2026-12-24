import 'dart:async';
import 'dart:io';
import 'dart:isolate';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

const modelName = 'fa.tzf';
const vadName = 'silero_vad.onnx';

typedef _Asset = ({
  String name,
  int bytes,
  String hash,
  int archiveBytes,
  String archiveHash,
});

const _origin =
    'https://huggingface.co/TelegramMessenger/TinyASR/resolve/'
    '444b8ff30da9237f4b0e9532bf483d158dde40cb/models/';

const _assets = <_Asset>[
  (
    name: vadName,
    bytes: 2204103,
    hash: 'f6f4407b41e05e277e7f5cfd9b9ae957b1dfe763c6076a934734c0b448e09b31',
    archiveBytes: 1936861,
    archiveHash:
        '4f4fd094f7d05a852d037c5c190c91fd2c0b87047f4f788da63ad7322e7fbc13',
  ),
  (
    name: modelName,
    bytes: 40114515,
    hash: 'a80a02ad9ebf8d07b44ab748f7117a76406dab060b4db24d919095e4aab18d8e',
    archiveBytes: 35815690,
    archiveHash:
        '88dce8f9af55e337f325834222808017fe5764a35e5a8ac52375b4779808e71f',
  ),
];

/// A missing, incomplete, or invalid Persian model file.
final class FarsiModelException extends FileSystemException {
  /// Identifies the model file that failed a check.
  const FarsiModelException(super.message, super.path);
}

/// The TinyASR Persian model and its voice activity detector.
final class FarsiModel {
  /// Uses [directory] as the location of the pinned model files.
  FarsiModel.at(Directory directory) : directory = directory.absolute;

  /// The directory that holds the installed, decompressed model files.
  final Directory directory;

  Future<void>? _verified;
  Future<void>? _downloading;

  /// Checks whether all required files are present and have the expected sizes.
  ///
  /// Use [verify] to check their SHA-256 hashes before running inference.
  Future<bool> isInstalled() async {
    for (final asset in _assets) {
      if (!await _hasExpectedSize(_file(directory.path, asset), asset)) {
        return false;
      }
    }
    return true;
  }

  /// Verifies the integrity of the model files.
  ///
  /// Throws a [FarsiModelException] for a missing, truncated or corrupt file.
  /// Successful verification is cached for this instance. Use a fresh instance
  /// after replacing files in [directory].
  Future<void> verify() async {
    final path = directory.path;
    try {
      await (_verified ??= Isolate.run(() => _verifyFiles(path)));
    } catch (_) {
      _verified = null;
      rethrow;
    }
  }

  /// Downloads the pinned model and verifies its SHA-256 hashes.
  ///
  /// The compressed download is about 37.8 MB. Existing verified files are
  /// reused on retry.
  /// [onProgress] receives the fraction of bytes available from zero to one.
  /// Concurrent calls on this instance share a download and its first callback.
  Future<void> download({void Function(double fraction)? onProgress}) async {
    if (_downloading case final existing?) return existing;
    final task = _install(onProgress);
    _downloading = task;
    try {
      await task;
    } finally {
      _downloading = null;
    }
  }

  Future<void> _install(void Function(double)? onProgress) async {
    await directory.create(recursive: true);
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 20);
    final total = _assets.fold(0, (count, asset) => count + asset.archiveBytes);
    var complete = 0;
    try {
      onProgress?.call(0);
      for (final asset in _assets) {
        final path = _file(directory.path, asset).path;
        if (!await _matchesInBackground(path, asset)) {
          await _downloadAsset(client, path, asset, (bytes) {
            onProgress?.call((complete + bytes) / total);
          });
        }
        complete += asset.archiveBytes;
        onProgress?.call(complete / total);
      }
      _verified = Future.value();
    } finally {
      client.close(force: true);
    }
  }
}

File _file(String directory, _Asset asset) =>
    File(p.join(directory, asset.name));

Future<bool> _hasExpectedSize(File file, _Asset asset) async {
  final stat = await file.stat();
  return stat.type == FileSystemEntityType.file && stat.size == asset.bytes;
}

Future<bool> _matches(String path, _Asset asset) async {
  final file = File(path);
  if (!await _hasExpectedSize(file, asset)) return false;
  final digest = await sha256.bind(file.openRead()).first;
  return digest.toString() == asset.hash;
}

Future<bool> _matchesInBackground(String path, _Asset asset) =>
    Isolate.run(() => _matches(path, asset));

Future<void> _verifyFiles(String directory) async {
  for (final asset in _assets) {
    final path = _file(directory, asset).path;
    if (!await _matches(path, asset)) {
      throw FarsiModelException('Missing or invalid Persian model file', path);
    }
  }
}

Future<void> _downloadAsset(
  HttpClient client,
  String path,
  _Asset asset,
  void Function(int) onProgress,
) async {
  final staging = await Directory(p.dirname(path)).createTemp('.download-');
  try {
    final archive = File(p.join(staging.path, '${asset.name}.gz'));
    // The compressed pack is small enough to retry a full transfer.
    for (var attempt = 0; ; attempt++) {
      try {
        await _downloadArchive(client, archive, asset, onProgress);
        break;
      } catch (error) {
        if (attempt == 2 ||
            (error is! IOException && error is! TimeoutException)) {
          rethrow;
        }
      }
    }
    final archivePath = archive.path;
    final digest = await Isolate.run(() async {
      return (await sha256.bind(File(archivePath).openRead()).first).toString();
    });
    if (digest != asset.archiveHash) {
      throw FarsiModelException(
        'Model download failed SHA-256 verification',
        path,
      );
    }

    final temporary = _file(staging.path, asset);
    final installedPath = temporary.path;
    // Decompress off the UI isolate and verify the installed bytes as well.
    await Isolate.run(() => _unpack(archivePath, installedPath, asset));
    await temporary.rename(path);
  } finally {
    await staging.delete(recursive: true);
  }
}

Future<void> _unpack(String archive, String path, _Asset asset) async {
  var length = 0;
  final sink = await File(path).open(mode: FileMode.write);
  try {
    await for (final chunk in File(
      archive,
    ).openRead().transform(gzip.decoder)) {
      length += chunk.length;
      if (length > asset.bytes) {
        throw FarsiModelException(
          'Decompressed model exceeds expected size',
          path,
        );
      }
      await sink.writeFrom(chunk);
    }
  } finally {
    await sink.close();
  }
  if (!await _matches(path, asset)) {
    throw FarsiModelException(
      'Decompressed model failed SHA-256 verification',
      path,
    );
  }
}

Future<void> _downloadArchive(
  HttpClient client,
  File archive,
  _Asset asset,
  void Function(int) onProgress,
) async {
  final uri = Uri.parse('$_origin${asset.name}.gz?download=true');
  final request = await client.getUrl(uri);
  request.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');

  const timeout = Duration(seconds: 45);
  final response = await request.close().timeout(
    timeout,
    onTimeout: () {
      request.abort();
      throw TimeoutException('Model download response timed out', timeout);
    },
  );
  if (response.statusCode != HttpStatus.ok) {
    unawaited(response.listen(null).cancel());
    throw HttpException(
      'Unexpected model download response (HTTP ${response.statusCode})',
      uri: uri,
    );
  }

  var received = 0;
  final sink = await archive.open(mode: FileMode.write);
  try {
    await for (final bytes in response.timeout(timeout)) {
      received += bytes.length;
      if (received > asset.archiveBytes) {
        throw FarsiModelException(
          'Model download exceeds expected size',
          archive.path,
        );
      }
      await sink.writeFrom(bytes);
      onProgress(received);
    }
  } finally {
    await sink.close();
  }
  if (received != asset.archiveBytes) {
    throw HttpException(
      'Model download ended before the expected size',
      uri: uri,
    );
  }
}
