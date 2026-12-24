## Unreleased

- Switch live Persian transcription and WAV recognition to TinyASR's INT4 TZF7 model with Silero VAD.
- Verify the compressed downloads and extracted files. The size figures below include the voice activity detector for TinyASR and exclude app binaries.
- Build the native runtime from pinned Rust source and use the same recognition engine in the browser.
- Give the Flutter example a dark launch screen and recording view with a live waveform, elapsed time and a Persian transcript that updates as you speak.

### Model size and performance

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
