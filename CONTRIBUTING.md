# Contributing

The most useful thing you can share is how Auphen works for you, above all if you live with tremor or limited hand control. [Open an issue](https://github.com/neshath/Auphen/issues/new/choose). You do not need to write code.

## Building and testing

**macOS**, with Xcode 16 or later:

```bash
swift test --disable-sandbox
xcodebuild -project Auphen.xcodeproj -scheme Auphen -derivedDataPath /private/tmp/AuphenDerivedData build
```

**Linux and Windows**, with [Rust](https://rustup.rs):

```bash
cd desktop
cargo test
cargo clippy --all-targets -- -D warnings
cargo build --release
tests/linux.sh x11        # or x11-plain, or wayland
```

On Windows, run `tests/windows.ps1` instead of the last line, and leave the mouse alone while it runs.

**Android**, with the Android SDK and Java 17:

```bash
cd android
./gradlew testDebugUnitTest lintDebug installDebug
tests/device.sh
```

## Rules

- Keep the idea: a dial, paths to real buttons, aim, lock on, click.
- Never let Auphen click without a deliberate movement.
- Keep everything on the device.
- A change to how the interaction behaves belongs in all three versions, with a test. See [how it is built](docs/architecture.md).
- Run the simulation before and after a change to aiming, and share both results.
