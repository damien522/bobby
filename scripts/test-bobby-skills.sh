#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
TEST_DIR="$(mktemp -d "${TMPDIR:-/tmp}/bobby-skills.XXXXXX")"
trap 'rm -rf "$TEST_DIR"' EXIT
swiftc -swift-version 6 -strict-concurrency=complete \
    NotchBuddy/Sources/App/BobbySkills.swift tests/BobbySkillsTests.swift -o "$TEST_DIR/bobby-skills-tests"
"$TEST_DIR/bobby-skills-tests"
