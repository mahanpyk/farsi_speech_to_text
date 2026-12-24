# TinyASR runtime

`tinyasr/` contains the unmodified Rust runtime, C headers, Cargo manifest, upstream README and GPL-3.0 license from [dkaraush/tinyasr, commit 27a9038d667b49350b529dfcadb45c210f98be75](https://github.com/dkaraush/tinyasr/tree/27a9038d667b49350b529dfcadb45c210f98be75). Its API version is 9. The C header in that revision has older descriptive version text. Model weights are provided separately. The local Cargo lockfile contains only TinyASR itself. The package's Flutter build hook compiles these sources offline with the C API enabled as a bundled dynamic library.

Install a current stable Rust toolchain from [rustup.rs](https://rustup.rs), plus the target libraries for the platforms you build. For example, on an Apple Silicon Mac the native target is installed by default. The following commands install targets for macOS, iOS devices and simulators, and Flutter-supported Android architectures.

```sh
rustup target add x86_64-apple-darwin aarch64-apple-ios aarch64-apple-ios-sim x86_64-apple-ios
rustup target add aarch64-linux-android armv7-linux-androideabi x86_64-linux-android
```

Android builds use the NDK selected by Flutter. Apple builds use the platform SDK from Xcode. Windows builds require the MSVC Rust toolchain and Visual Studio C++ build tools. Linux builds require the Linux native linker and development toolchain.

## Browser runtime

`assets/tinyasr.wasm` is the single-threaded SIMD128 WebAssembly binary shipped at `web/tinyasr.wasm` in the same pinned upstream revision. Its SHA-256 is `248e159af2ef58c7fbfa7f6258520de76e2c7c246389df0bbe48373ec403c9d3`. The corresponding Cargo wrapper and its source are included under `tinyasr/web/wasm/`. Run the following commands from the package root to rebuild the browser runtime.

```sh
rustup target add wasm32-unknown-unknown
RUSTFLAGS='-C target-feature=+simd128' cargo build --manifest-path native/tinyasr/web/wasm/Cargo.toml --release --target wasm32-unknown-unknown
cp native/tinyasr/web/wasm/target/wasm32-unknown-unknown/release/tinyasr_web.wasm assets/tinyasr.wasm
```

The exact rebuilt binary hash can vary with the installed Rust compiler version.

To update the vendored runtime, copy the complete `src/`, `include/`, and `web/wasm/` source directories and the `Cargo.toml`, `README.md`, and `LICENSE` files from the chosen upstream Git revision. Update the pinned revision above, regenerate `Cargo.lock` if needed, and keep the C API bindings and browser runtime in sync with the same revision.
