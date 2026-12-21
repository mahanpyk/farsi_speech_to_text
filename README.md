# farsi_speech_to_text

Show Persian text as people speak in your Flutter app. Each update revises the transcript in place. Stop recording to get the final text, or transcribe an existing WAV file.

- **On-device recognition.** Audio and transcripts stay on the device. Recognition works offline once the model is available.
- **37.8 MB download.** The Persian TinyASR INT4 model and Silero voice activity detector take 42.3 MB on disk after extraction on native platforms.
- **Live feedback.** On an Apple M3 Pro, the recognizer produced its first words after 1.4 seconds of input audio and processed the entire 7.74-second [sample](#demo) in 1.54 seconds when fed without pauses.

![The dark Flutter example recording Persian speech with a waveform, elapsed time and a live right-to-left transcript](doc/demo/live-transcription.png)

[Run the example](example/README.md) · [Stream microphone audio](#transcribe-live-pcm-audio) · [Use Flutter Web](#flutter-web)

## Quick start

The package requires Flutter 3.41 or later and Dart 3.11 or later. For a first run, try the example in Chrome or on macOS. The first run needs an internet connection and storage for the **37.8 MB** model download. Native builds also require a stable Rust toolchain.

### Get your first transcript

Clone the repository and run the included app. The example was tested with Flutter 3.50.

```sh
git clone https://github.com/mahanpyk/farsi_speech_to_text.git
cd farsi_speech_to_text/example
flutter pub get
flutter run -d chrome
```

On macOS with the Flutter desktop toolchain configured, you can run `flutter run -d macos` instead. See the [example setup](example/README.md) for other devices.

1. Select **آماده‌سازی مدل** (Prepare model) if prompted.
2. Select **شروع ضبط** (Start recording), allow microphone access and speak Persian. Watch the waveform and the changing text under **متن زنده** (Live transcript).
3. Select **توقف ضبط** (Stop recording) to finalize the text. Use the copy icon to copy it.

To try the same example without a microphone, [download the Persian WAV][demo-wav], select **انتخاب فایل WAV** (Choose WAV file) and open `fa_ir_0320.wav`.

### Add it to your Flutter app

From your app directory, install the dependency.

```sh
flutter pub add farsi_speech_to_text
```

On Android, iOS, macOS, Windows, and Linux, pass a writable model directory and the local path of a Persian WAV file to this function. For example, put the model in a subdirectory of `getApplicationSupportDirectory()` from [path_provider](https://pub.dev/packages/path_provider). Check the [native app configuration](#native-permissions) before downloading the model or opening files.

```dart
import 'dart:io';

import 'package:farsi_speech_to_text/farsi_speech_to_text.dart';

Future<String> transcribePersianWav(
  Directory modelDirectory,
  String wavPath, {
  void Function(double)? onDownloadProgress,
}) async {
  final model = FarsiModel.at(modelDirectory);
  try {
    await model.verify();
  } on FarsiModelException {
    await model.download(onProgress: onDownloadProgress);
  }

  return FarsiSpeechToText(model: model).transcribeWav(wavPath);
}
```

For Flutter Web, read the selected file as bytes and use the [browser API](#flutter-web).

## Demo

[Play the Persian input clip][demo-player] or [download the WAV][demo-wav]. The screenshot above shows the example receiving this clip through a virtual microphone in Chrome. TinyASR returned the following final transcript for the file.

> در آب و هوای گرم خاورمیانه، خانه زیاد اهمیت نداشت.

In a native test on an Apple M3 Pro, TinyASR produced 11 interim updates and processed the clip at **5× real time**. The test fed 100 ms chunks of 16 kHz mono PCM16 as fast as possible. The median of five timed runs with two CPU threads was 1.54 s, including model loading and finalization. The first update came after 1.4 s of audio had been supplied. Actual microphone latency depends on the device, speech and input buffering.

The clip is from [Google FLEURS](https://huggingface.co/datasets/google/fleurs), distributed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/) and used here as provided by [FluidInference](https://huggingface.co/datasets/FluidInference/fleurs-full).

[demo-wav]: https://huggingface.co/datasets/FluidInference/fleurs-full/resolve/1cca811bb8ea4d370345f108f00518167040282c/fa_ir/fa_ir_0320.wav
[demo-player]: https://huggingface.co/datasets/FluidInference/fleurs-full/blob/1cca811bb8ea4d370345f108f00518167040282c/fa_ir/fa_ir_0320.wav

## Platform support

The package requires Flutter 3.41+ and Dart 3.11+. The example includes a runner for each platform listed below.

| Platform | Native runtime target |
| --- | --- |
| Android | Rust Android target plus Android NDK |
| iOS | Rust iOS device or simulator target |
| macOS | Rust macOS target |
| Linux | Rust Linux target and native linker |
| Windows | Rust Windows MSVC target |
| Web | Bundled TinyASR WebAssembly runtime, no Rust installation required |

Install [Rust](https://rustup.rs/) for native builds. Flutter builds the bundled TinyASR source as a native asset. Install the Rust target corresponding to the device architecture, for example `rustup target add aarch64-linux-android` for Android arm64 or `rustup target add aarch64-apple-ios` for an iOS device. Universal macOS release builds require both `aarch64-apple-darwin` and `x86_64-apple-darwin`. See the [example setup](example/README.md).

## Install from a local checkout

To use a local checkout, add its directory to your app's `pubspec.yaml` and run `flutter pub get`.

```yaml
dependencies:
  farsi_speech_to_text:
    path: /path/to/farsi_speech_to_text
```

## Prepare the model

Use a writable directory dedicated to this model. Call `download()` when the user chooses to install the model. The initial download is **37.8 MB (36.0 MiB)**. Reuse a `FarsiModel` instance when transcribing multiple files to keep its successful integrity check cached.

- `isInstalled()` checks that all required files are present and match their expected sizes.
- `verify()` checks SHA-256 digests. Recognition calls it automatically on first use. Keep the verified files in place for the lifetime of that `FarsiModel` instance.
- `download()` fetches the pinned model and reuses files whose digests already match. Its optional callback receives a fraction from 0 to 1.
- To set up on an offline device, decompress `fa.tzf.gz` and `silero_vad.onnx.gz` from the [pinned TinyASR revision](https://huggingface.co/TelegramMessenger/TinyASR/tree/444b8ff30da9237f4b0e9532bf483d158dde40cb/models) into the model directory as `fa.tzf` and `silero_vad.onnx`.

The native recognizer uses two CPU threads by default. Set `numThreads` to a value from 1 to 32 to tune it for your device.

## Transcribe a WAV file

Call `transcribeWav` with the local path to a non-empty, mono, signed 16-bit PCM WAV file. This API loads the file into memory. For long recordings, decode the audio in chunks and use the streaming API.

To prepare another audio format or a stereo recording, convert it to mono PCM WAV first.

```sh
ffmpeg -i recording.m4a -ac 1 -ar 16000 -c:a pcm_s16le speech.wav
```

## Transcribe live PCM audio

Feed a `Stream<Uint8List>` of raw **16 kHz, mono, signed 16-bit little-endian PCM**. Each update contains the full hypothesis so far. Replace displayed text with the latest `FarsiTranscript.text`. Close the input to flush the remaining audio and receive one update with `isFinal` set to `true`. Cancel the result subscription to abandon the session.

```dart
import 'dart:typed_data';

import 'package:farsi_speech_to_text/farsi_speech_to_text.dart';

Future<void> transcribeLive(
  FarsiSpeechToText recognizer,
  Stream<Uint8List> pcmAudio,
  void Function(String text, bool isFinal) onTranscript,
) async {
  await for (final result in recognizer.transcribePcm16(pcmAudio)) {
    onTranscript(result.text, result.isFinal);
  }
}
```

The caller supplies the audio stream and handles microphone permission. The [example app](example/) uses [record](https://pub.dev/packages/record) with `AudioEncoder.pcm16bits`, `sampleRate: 16000`, and `numChannels: 1`.

### Native permissions

| Platform | App configuration |
| --- | --- |
| Android | Add `android.permission.RECORD_AUDIO` to the manifest and request runtime permission for microphone capture. Add `android.permission.INTERNET` for model downloads. |
| iOS | Add `NSMicrophoneUsageDescription` to `Info.plist` for microphone capture. |
| macOS | Add `NSMicrophoneUsageDescription` to `Info.plist`. For sandboxed apps, add `com.apple.security.device.audio-input` for capture, `com.apple.security.network.client` for downloads, and `com.apple.security.files.user-selected.read-only` when using a picker to read WAV files. |
| Linux and Windows | Check the OS settings and follow the platform setup for your chosen recorder. |

## Flutter Web

Use `FarsiWebSpeechToText` to transcribe a selected WAV file's bytes or a microphone PCM stream. It runs the same model in a Web Worker using WebAssembly. Serve the app over HTTPS in production or use localhost for development. The browser needs Worker support, WebAssembly SIMD, and sufficient quota in its Origin Private File System (OPFS) for the model. [Origin-private file storage](https://fs.spec.whatwg.org/#origin-private-file-system)

```dart
import 'dart:typed_data';

import 'package:farsi_speech_to_text/farsi_speech_to_text.dart';

Future<String> transcribeBrowserWav(Uint8List wavBytes) async {
  final recognizer = FarsiWebSpeechToText();
  try {
    await recognizer.prepare();
    return await recognizer.transcribeWavBytes(wavBytes);
  } finally {
    recognizer.dispose();
  }
}
```

For live audio, use `transcribePcm16` with the same mono, 16 kHz PCM format as the native API. Run one transcription at a time per recognizer. Reuse it for subsequent sessions and call `dispose()` when finished.

The first preparation downloads 37.8 MB of compressed model files. The browser stores it in OPFS for that origin. Clearing site storage removes the cached model. Model preparation also requires memory to verify and load the weights. Start with a current desktop Chromium browser and measure peak memory on the browsers and devices you target. Deploy and cache the Flutter app and WebAssembly runtime assets as well if the page needs to open offline. [Flutter Web build guide](https://docs.flutter.dev/platform-integration/web/building)

The default model source is Hugging Face. To serve the model from a mirror, pass its directory URL to `modelBaseUri` and host the exact pinned gzip files. For a cross-origin mirror, allow the app's origin using CORS.

The browser API reports malformed audio as a `FormatException` and unavailable browser capabilities, a failed download, or overlapping recognition as a `StateError`. For browser microphone capture, use your recorder's browser permission flow.

Build with `flutter build web` or `flutter build web --wasm` and serve the entire `build/web/` directory. Serve JavaScript assets as JavaScript and `.wasm` assets as `application/wasm`. [Flutter WebAssembly deployment guide](https://docs.flutter.dev/platform-integration/web/wasm#serve-the-built-output-with-an-http-server)

## Native errors

| Error | Meaning |
| --- | --- |
| `FarsiModelException` | A model file is missing, truncated, or has an unexpected digest. Call `download()` to repair the model, or restore the pinned decompressed files. |
| `FileSystemException` | The WAV path or the model storage is inaccessible. `FarsiModelException` is a subtype, so catch it first when distinguishing the two. |
| `FormatException` | The WAV could not be decoded, or the PCM stream ended midway through a sample. |
| Network or timeout error | The download did not complete. Check connectivity and retry `download()`. |

Stream errors arrive on the result stream. Wrap an `await for` loop in a `try`/`catch`, or set `onError` on the subscription.

## Model, privacy, and app size

The package uses TinyASR's Persian INT4 model with live streaming and voice activity detection. Recognition runs on the CPU in a background isolate on native platforms and in a dedicated Web Worker in the browser. The initial HTTPS transfer fetches model files from Hugging Face. Recognition reads local model files and audio.

| Model content | Download | Installed native |
| --- | ---: | ---: |
| Persian ASR | 35,815,690 bytes | 40,114,515 bytes |
| Silero VAD | 1,936,861 bytes | 2,204,103 bytes |
| **Total** | **37,752,551 bytes** | **42,318,618 bytes** |

The model downloads separately from the app. Release artifact sizes depend on the target architecture and Flutter build settings.

## Acknowledgments and licenses

The recognition runtime and Persian model come from [TinyASR](https://github.com/dkaraush/tinyasr) and [TelegramMessenger/TinyASR](https://huggingface.co/TelegramMessenger/TinyASR), respectively. The upstream Rust source is included under [native/tinyasr](native/tinyasr) with its [GPL-3.0 license](native/tinyasr/LICENSE). The existing Dart code is licensed under [Apache 2.0](LICENSE). Distribution of the combined TinyASR-based app must comply with the applicable GPL terms, including corresponding source requirements. The model repository also specifies GPL-3.0. See the upstream repositories for attribution and original licenses.

## Contributing

See the [contributor guide](CONTRIBUTING.md) for pull requests, local validation, and author review.
