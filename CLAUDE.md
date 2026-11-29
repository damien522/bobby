# Bobby — guide for AI coding agents

Bobby is a native macOS app (`NotchBuddy/`, Swift 6, SwiftUI + AppKit) that shows AI coding agent sessions in the MacBook notch. Mac only.

## Build
```
./scripts/install-bobby.sh   # build, sign with "Bobby Local Signing", install, relaunch
```
`NotchBuddy/project.yml` is the XcodeGen project: never edit the `.xcodeproj` by hand.

## Rules
- Keep `LICENSE` with its original copyright line (MIT condition).
- Bundle identifier: `fr.damien.bobby`.
- No telemetry, no self-update.
- Never overwrite `~/.claude/settings.json`: dated backup, merge, show the diff, write only after the user confirms.
- Never send an email or approve a permission without an explicit click.
- Secrets live in the Keychain, never on disk or in git.
