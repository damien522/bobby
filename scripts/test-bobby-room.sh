#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/bobby-bobby-room.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc -swift-version 6 -strict-concurrency=complete \
    NotchBuddy/Sources/App/BobbyRoom.swift NotchBuddy/Sources/App/GitHubPulse.swift \
    tests/BobbyRoomTests.swift -o "$TEST_DIR/bobby-room-tests"
"$TEST_DIR/bobby-room-tests"
