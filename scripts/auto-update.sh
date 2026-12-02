#!/bin/bash
# Bobby's nightly update (run by scripts/setup-auto-update.sh's LaunchAgent): if GitHub's main has
# new commits, fast-forward to them, then rebuild and reinstall Bobby. Never touches local changes
# or local commits; a failed build leaves the installed Bobby as it was.
# DRY_RUN=1: say what it would do, change nothing.
set -uo pipefail
cd "$(dirname "$0")/.."
LOG="$HOME/Library/Logs/NotchBuddy/auto-update.log"
mkdir -p "$(dirname "$LOG")"
log() { echo "$(date '+%F %T') $*" | tee -a "$LOG"; }

remote=$(git remote | grep -qx origin && echo origin || git remote | head -1)
branch=$(git rev-parse --abbrev-ref HEAD)
[ "$branch" = main ] || { log "skipped: on branch $branch, not main"; exit 0; }
[ -z "$(git status --porcelain --untracked-files=no)" ] || { log "skipped: local changes"; exit 0; }
git fetch -q "$remote" main 2>>"$LOG" || { log "skipped: GitHub unreachable"; exit 0; }
here=$(git rev-parse HEAD); there=$(git rev-parse "$remote/main")
[ "$here" != "$there" ] || { log "up to date (${here:0:7})"; exit 0; }
git merge-base --is-ancestor HEAD "$remote/main" || { log "skipped: local commits that are not on GitHub"; exit 0; }
if [ "${DRY_RUN:-0}" = 1 ]; then log "would update ${here:0:7} → ${there:0:7} (dry run)"; exit 0; fi
git merge -q --ff-only "$remote/main"
log "updating ${here:0:7} → ${there:0:7}"
if ./scripts/install-bobby.sh >>"$LOG" 2>&1; then log "installed ${there:0:7}"
else log "build failed: the installed Bobby is unchanged"; exit 1; fi
