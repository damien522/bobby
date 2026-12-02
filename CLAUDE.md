# Bobby — guide for AI coding agents

Bobby is a native macOS app (`NotchBuddy/`, Swift 6, SwiftUI + AppKit) that shows AI coding agent sessions in the MacBook notch. Mac only.

## Build
```
./scripts/install-bobby.sh   # build, sign with "Bobby Local Signing", install, relaunch
```

## Installing Bobby on a new Mac (when asked « installe Bobby »)
1. Check the prerequisites: Apple silicon, macOS 15+, full Xcode (`xcodebuild -version`; if missing, ask the user to install it from the App Store and open it once), Homebrew, then `brew install xcodegen cmake`.
2. Run `./scripts/install-bobby.sh` from the repo root. It creates the « Bobby Local Signing » certificate once (scripts/setup-signing.sh, login keychain; macOS may ask the user for the keychain password: let them type it), builds Bobby with its local voice and call brain (a few minutes the first time), installs it in /Applications and opens it.
3. Tell the user that the first launch walks them through profile, permissions (they click Allow themselves), keys, model downloads and voice, then Settings → Agents to install the Claude Code hooks.
4. Stay on the `main` branch and turn on the nightly update: `./scripts/setup-auto-update.sh`. Every night at 4:00 (or when the Mac wakes) it fast-forwards `main` from GitHub and reinstalls Bobby when there is something new. The log is in `~/Library/Logs/NotchBuddy/auto-update.log`, and `./scripts/setup-auto-update.sh --remove` turns it off. To update now, run `./scripts/auto-update.sh`.
5. Never commit or push from someone else's Mac.
`NotchBuddy/project.yml` is the XcodeGen project: never edit the `.xcodeproj` by hand.

## Rules
- Keep `LICENSE` with its original copyright line (MIT condition).
- Bundle identifier: `fr.damien.bobby`.
- No telemetry. Updates only through `scripts/auto-update.sh`: a git fast-forward of `main`, rebuilt and signed on the Mac, never a downloaded binary. It leaves local changes, local commits and other branches alone.
- Never overwrite `~/.claude/settings.json`: dated backup, merge, show the diff, write only after the user confirms.
- Never send an email or approve a permission without an explicit click.
- Secrets live in the Keychain, never on disk or in git.
