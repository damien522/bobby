# BOBBY

Bobby lives in the MacBook notch and follows your AI coding agents (Claude Code, Codex and more): what they are doing, when they need your OK, and when they are done. Mac only, for personal use.

## Build

Requires macOS 15 or later, Xcode and XcodeGen (`brew install xcodegen`).

```
./scripts/install-bobby.sh
```

It builds Bobby, signs it with the local "Bobby Local Signing" certificate (a stable identity, so macOS keeps its permissions across builds), installs it in /Applications and relaunches it. No distribution, no notarization.

## License

The source code is under the MIT License: see [LICENSE](LICENSE). Bobby's name, character, icons and sounds: see [LICENSE-ASSETS.md](LICENSE-ASSETS.md).
