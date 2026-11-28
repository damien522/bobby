# BOBBY

Bobby lives in the MacBook notch and follows your AI coding agents (Claude Code, Codex and more): what they are doing, when they need your OK, and when they are done. Mac only, for personal use.

## Build

Requires macOS 15 or later, Xcode and XcodeGen (`brew install xcodegen`).

```
cd NotchBuddy && xcodegen && xcodebuild -scheme NotchBuddy -configuration Release build
```

The app is signed locally (no distribution, no notarization).

## License

The source code is under the MIT License: see [LICENSE](LICENSE). Bobby's name, character, icons and sounds: see [LICENSE-ASSETS.md](LICENSE-ASSETS.md).
