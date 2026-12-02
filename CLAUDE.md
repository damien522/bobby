# Bobby — guide for AI coding agents

Bobby is a native macOS app (`NotchBuddy/`, Swift 6, SwiftUI + AppKit) that shows AI coding agent sessions in the MacBook notch. Mac only.

## Build
```
./scripts/install-bobby.sh   # build, sign with "Bobby Local Signing", install, relaunch
```

## Installing Bobby on a new Mac (when asked « installe Bobby », by Claude Code, Codex or any agent)
You do the whole install yourself; the person only acts where macOS requires them.
1. Clone the repo (if not done) and stay on `main`: `git clone https://github.com/damien522/bobby.git ~/Developer/bobby`.
2. Run `./scripts/install-bobby.sh` from the repo root. It starts with `scripts/setup-mac.sh`, which checks the Mac (Apple silicon, macOS 15+) and installs what is missing: Xcode, Homebrew, xcodegen, cmake.
   - Exit code 2 means the person has to act. The script printed « 👉 ACTION NÉCESSAIRE » and exactly what to do: install Xcode from the App Store page it opened (then open Xcode once), or paste one line in the Terminal app and type their Mac password (Homebrew and Xcode's setup need it; you cannot type it for them). Relay that text as is, wait until they say it is done, then run `./scripts/install-bobby.sh` again.
   - Then it creates the « Bobby Local Signing » certificate once (macOS may ask for the keychain password: let them type it), builds Bobby with its local voice and call brain (several minutes the first time), installs it in /Applications and opens it.
3. Turn on the nightly update: `./scripts/setup-auto-update.sh`. Every night at 4:00 (or when the Mac wakes) it fast-forwards `main` from GitHub and reinstalls Bobby when there is something new. Log: `~/Library/Logs/NotchBuddy/auto-update.log`; `--remove` turns it off; `./scripts/auto-update.sh` updates now.
4. Point the person to `docs/CONFIGURATION.md` (French setup guide) and walk them through it if they want. Tell them: the first launch walks them through profile, permissions (they click Allow themselves), keys, model downloads and voice; then Settings → Agents installs the Claude Code (and Codex) hooks. Claude's plan usage shows on its own once Claude Code is signed in.
5. Never commit or push from someone else's Mac.
`NotchBuddy/project.yml` is the XcodeGen project: never edit the `.xcodeproj` by hand.

## Rules
- Keep `LICENSE` with its original copyright line (MIT condition).
- Bundle identifier: `fr.damien.bobby`.
- No telemetry. Updates only through `scripts/auto-update.sh`: a git fast-forward of `main`, rebuilt and signed on the Mac, never a downloaded binary. It leaves local changes, local commits and other branches alone.
- Never overwrite `~/.claude/settings.json`: dated backup, merge, show the diff, write only after the user confirms.
- Never send an email or approve a permission without an explicit click.
- Secrets live in the Keychain, never on disk or in git.
