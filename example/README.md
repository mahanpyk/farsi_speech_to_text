# Persian speech-to-text demo

The Flutter demo opens in dark mode. Start recording to see the input waveform, elapsed time and a right-to-left Persian transcript. The waveform and clock follow the same PCM stream that TinyASR receives.

![Recording the Persian demo clip through a virtual microphone in Chrome](../doc/demo/live-transcription.png)

## Run the app

Use Flutter 3.50 and Dart 3.14 for the demo. Install [Rust](https://rustup.rs/) for native builds and the Rust target for your device. From the package directory, run the following on macOS.

```sh
cd example
flutter pub get
flutter run -d macos
```

For Android or iOS, run `flutter devices`, then `flutter run -d <device-id>`. An iOS device build uses your local signing settings.

Run `flutter run -d linux` on Linux or `flutter run -d windows` on Windows. Linux microphone capture uses `parecord`, `pactl`, and `ffmpeg`. [Flutter Linux setup](https://docs.flutter.dev/platform-integration/linux/setup) · [Flutter Windows setup](https://docs.flutter.dev/platform-integration/windows/setup) · [Linux recorder prerequisites](https://pub.dev/packages/record/versions/6.2.0#linux)

Run `flutter run -d chrome` for the browser demo. For a hosted deployment, serve the build over HTTPS. If you host an exact copy of the two model archives on a mirror, set `FARSI_MODEL_BASE_URL` to its directory.

```sh
flutter run -d chrome --dart-define=FARSI_MODEL_BASE_URL=https://example.com/models/
```

## Try transcription

1. Select **آماده‌سازی مدل** to prepare the model. The initial download is about 37.8 MB. The native app stores it in its support directory, and the browser stores it for the current site.
2. Select **شروع ضبط** and allow microphone access. Speak Persian and watch **متن زنده**. Words may change as the recognizer hears more of the sentence.
3. Select **توقف ضبط** to finish. Use the **کپی متن** icon to copy the result.

For a repeatable demo, download the [sample clip](../README.md#demo) and open it with **انتخاب فایل WAV**. You can also use your own non-empty, mono, 16-bit PCM WAV file.

The interface uses [Vazirmatn](https://github.com/rastikerdar/vazirmatn) under the [SIL Open Font License](fonts/OFL.txt).

See the [package README](../README.md) for the Dart API, supported platforms, permissions, and attribution.
