#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/player-polish
swiftc -D BLACKBOX_GEOMETRY_TEST BlackBoxMac/Sources/MacPlayer.swift BlackBoxMac/Tests/PlayerLayoutTests.swift -o build/player-polish/player-layout-tests
build/player-polish/player-layout-tests
