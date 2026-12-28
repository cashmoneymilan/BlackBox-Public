#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/qc build/ModuleCache.noindex
swiftc -D ACCOUNT_TESTS -module-cache-path build/ModuleCache.noindex \
  Streamline/Sources/{Models,Network,Watched,Cloud,Library,PictureGallery}.swift \
  Streamline/Tests/AccountBoundaryTests.swift -lz -o build/qc/accounts
build/qc/accounts
