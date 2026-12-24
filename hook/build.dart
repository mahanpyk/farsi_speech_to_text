import 'dart:io';

import 'package:code_assets/code_assets.dart';
import 'package:hooks/hooks.dart';
import 'package:path/path.dart' as p;

void main(List<String> args) async {
  await build(args, (input, output) async {
    if (!input.config.buildCodeAssets) return;

    final config = input.config.code;
    final target = _rustTarget(config);
    final source = Directory.fromUri(
      input.packageRoot.resolve('native/tinyasr/'),
    );
    final buildDir = input.outputDirectory.resolve('cargo/');
    final libraryName = switch (config.targetOS) {
      OS.macOS || OS.iOS => 'libtinyasr.dylib',
      OS.windows => 'tinyasr.dll',
      _ => 'libtinyasr.so',
    };
    final library = buildDir.resolve('$target/release/$libraryName');

    // Cargo needs only the local, pinned source. Keep all generated files out
    // of the package directory, which can be a read-only pub cache.
    output.dependencies.add(source.uri.resolve('Cargo.toml'));
    output.dependencies.add(source.uri.resolve('Cargo.lock'));
    final rustSource = Directory.fromUri(source.uri.resolve('src/'));
    output.dependencies.add(rustSource.uri);
    await for (final entity in rustSource.list(recursive: true)) {
      if (entity is File) output.dependencies.add(entity.uri);
    }

    final environment = <String, String>{};
    final linkerFlags = <String>[];
    if (config.targetOS == OS.android) {
      final compiler = config.cCompiler?.compiler;
      if (compiler == null) {
        throw StateError('The Android NDK is required to build TinyASR.');
      }
      final clangTarget = switch (config.targetArchitecture) {
        Architecture.arm => 'armv7a-linux-androideabi',
        Architecture.arm64 => 'aarch64-linux-android',
        Architecture.ia32 => 'i686-linux-android',
        Architecture.x64 => 'x86_64-linux-android',
        _ => throw UnsupportedError('Unsupported Android architecture.'),
      };
      final targetKey = target.toUpperCase().replaceAll('-', '_');
      environment['CARGO_TARGET_${targetKey}_LINKER'] = compiler.toFilePath();
      linkerFlags.addAll([
        '-C',
        'link-arg=--target=$clangTarget${config.android.targetNdkApi}',
        '-C',
        'link-arg=-Wl,-z,max-page-size=16384',
      ]);
    } else if (config.targetOS == OS.macOS) {
      // The integer getter is available in code_assets 1.x as well as 2.x.
      environment['MACOSX_DEPLOYMENT_TARGET'] =
          // ignore: deprecated_member_use
          '${config.macOS.targetVersion}.0';
    } else if (config.targetOS == OS.iOS) {
      environment['IPHONEOS_DEPLOYMENT_TARGET'] =
          // ignore: deprecated_member_use
          '${config.iOS.targetVersion}.0';
    }

    final cargo = _cargoExecutable();
    final result = await Process.run(
      cargo,
      [
        'rustc',
        '--offline',
        '--locked',
        '--release',
        '--features',
        'c-api',
        '--crate-type',
        'cdylib',
        '--target',
        target,
        '--target-dir',
        buildDir.toFilePath(),
        '--',
        '-C',
        'strip=symbols',
        ...linkerFlags,
      ],
      workingDirectory: source.path,
      environment: environment,
    );
    if (result.exitCode != 0) {
      throw StateError(
        'Could not build TinyASR for $target. Install the Rust toolchain '
        'with `rustup target add $target` and the platform build tools.\n'
        '${result.stdout}\n${result.stderr}',
      );
    }
    if (!File.fromUri(library).existsSync()) {
      throw StateError('Cargo did not produce $libraryName for $target.');
    }
    output.assets.code.add(
      CodeAsset(
        package: input.packageName,
        name: 'tinyasr',
        linkMode: DynamicLoadingBundled(),
        file: library,
      ),
    );
  });
}

String _rustTarget(CodeConfig config) {
  final arch = config.targetArchitecture;
  return switch ((config.targetOS, arch)) {
    (OS.macOS, Architecture.arm64) => 'aarch64-apple-darwin',
    (OS.macOS, Architecture.x64) => 'x86_64-apple-darwin',
    (OS.iOS, Architecture.arm64)
        when config.iOS.targetSdk == IOSSdk.iPhoneSimulator =>
      'aarch64-apple-ios-sim',
    (OS.iOS, Architecture.arm64) => 'aarch64-apple-ios',
    (OS.iOS, Architecture.x64) => 'x86_64-apple-ios',
    (OS.android, Architecture.arm) => 'armv7-linux-androideabi',
    (OS.android, Architecture.arm64) => 'aarch64-linux-android',
    (OS.android, Architecture.ia32) => 'i686-linux-android',
    (OS.android, Architecture.x64) => 'x86_64-linux-android',
    (OS.linux, Architecture.arm) => 'armv7-unknown-linux-gnueabihf',
    (OS.linux, Architecture.arm64) => 'aarch64-unknown-linux-gnu',
    (OS.linux, Architecture.ia32) => 'i686-unknown-linux-gnu',
    (OS.linux, Architecture.x64) => 'x86_64-unknown-linux-gnu',
    (OS.linux, Architecture.riscv64) => 'riscv64gc-unknown-linux-gnu',
    (OS.windows, Architecture.arm64) => 'aarch64-pc-windows-msvc',
    (OS.windows, Architecture.ia32) => 'i686-pc-windows-msvc',
    (OS.windows, Architecture.x64) => 'x86_64-pc-windows-msvc',
    _ => throw UnsupportedError(
      'TinyASR does not support ${config.targetOS} $arch.',
    ),
  };
}

String _cargoExecutable() {
  final environment = Platform.environment;
  final executable = Platform.isWindows ? 'cargo.exe' : 'cargo';
  final pathSeparator = Platform.isWindows ? ';' : ':';
  final home = environment[Platform.isWindows ? 'USERPROFILE' : 'HOME'];
  final cargoHome =
      environment['CARGO_HOME'] ??
      (home == null ? null : p.join(home, '.cargo'));
  final searchPaths = [
    ...?environment['PATH']?.split(pathSeparator),
    if (cargoHome != null) p.join(cargoHome, 'bin'),
  ];
  for (final directory in searchPaths) {
    final candidate = p.join(directory, executable);
    if (directory.isNotEmpty && File(candidate).existsSync()) return candidate;
  }
  throw StateError(
    'Cargo is required to build TinyASR. Install Rust from https://rustup.rs/ '
    'and make Cargo available on PATH.',
  );
}
