## 0.2.0

Persian microphone and WAV transcription now use TinyASR INT4 with Silero voice activity detection. The combined download is **37.8 MB**, down 94.3% from 0.1.1. Recognition stays on the device.

### Upgrading from 0.1.x

- **Native builds require Rust.** Install stable Rust and the target for each platform you build. Flutter compiles the bundled runtime through a build hook. See [native setup](native/README.md).
- **Prepare the model again.** Existing Nemotron files are incompatible. On native platforms, use a dedicated directory and call `FarsiModel.download()`. The installer checks the compressed and extracted files with SHA-256. It leaves old downloads in place.
- **Update web deployments.** Deploy the worker and `tinyasr.wasm` together. Call `FarsiWebSpeechToText.prepare()` to populate the new browser cache. Custom mirrors must serve the pinned `fa.tzf.gz` and `silero_vad.onnx.gz` archives. See [web setup](README.md#flutter-web).
- **Review licensing before distribution.** The bundled TinyASR runtime and Persian model use the GPL. See [licenses and attribution](README.md#acknowledgments-and-licenses).

### Live transcription and demo

- Keep using `transcribePcm16` with mono 16 kHz PCM16 audio. Each interim result replaces the displayed text. Closing the input produces the final transcript.
- The [Flutter example](example/README.md) opens in dark mode and shows a waveform, elapsed time and a live right-to-left Persian transcript. Stop recording to finalize and copy the text.

### Model size and performance

Sizes include Silero VAD for TinyASR and exclude the app binary. MB uses decimal units.

| Metric | Nemotron INT8 | TinyASR INT4 | Change |
| --- | ---: | ---: | ---: |
| Model download | 666.6 MB | 37.8 MB | 94.3% smaller |
| Installed native files | 666.6 MB | 42.3 MB | 93.7% smaller |
| Processing time for 7.74 s of speech | 2.50 s | 1.54 s | 38% less time |
| Audio supplied before first interim text | 1.9 s | 1.4 s | 0.5 s earlier |

TinyASR processed the [Persian demo clip](README.md#demo) at **1.62× the throughput** of Nemotron on an Apple M3 Pro with two inference threads. Each engine had one warm-up and five alternating timed runs. The median includes recognizer startup, loading the verified model, decoding and finalization. The test supplied 100 ms chunks of mono 16 kHz PCM16 without pauses, so the first-update figures measure input duration. Live latency and throughput vary by device and recording.

## 0.1.1

- Add an English quick start that covers installing the package, preparing the model, and transcribing a first Persian WAV file.
- Add a playable Persian WAV sample, its actual transcript, and a screenshot of the Flutter example running in Chrome.

## 0.1.0

- Recognize Persian speech with the fine-tuned Nemotron streaming model.
- Transcribe mono PCM16 WAV and live 16 kHz PCM16 audio on Android, iOS, Linux, macOS, and Windows.
- Run the same model in a dedicated WebAssembly worker on compatible browsers.
- Download and verify the pinned INT8 weights separately from the app.
- Include a six-platform Flutter demo and an English integration guide.
- Add pull request checks, contribution guidance, dependency updates, and a disabled merge ruleset template.
