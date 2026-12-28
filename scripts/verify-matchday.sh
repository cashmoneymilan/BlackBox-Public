#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/qc build/ModuleCache.noindex
swiftc -module-cache-path build/ModuleCache.noindex Streamline/Sources/{Models,Network,Streamed}.swift \
  Streamline/Tests/MatchdayTests.swift -o build/qc/matchday
build/qc/matchday
