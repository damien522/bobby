#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/bobby-desktop.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc NotchBuddy/Sources/App/DesktopBobbyLogic.swift \
    tests/DesktopBobbyTests.swift -o "$TEST_DIR/desktop-bobby-tests"
"$TEST_DIR/desktop-bobby-tests"
