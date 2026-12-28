#!/usr/bin/env bash
set -euo pipefail
blackbox_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
blackbox_test_dir="$(mktemp -d "${TMPDIR:-/tmp}/blackbox-checks.XXXXXX")"
trap 'rm -rf "$blackbox_test_dir"' EXIT
cd "$blackbox_root"
swiftc Streamline/Sources/Models.swift Streamline/Sources/Network.swift \
  Streamline/Sources/Cloud.swift Streamline/Sources/Watched.swift \
  Streamline/Sources/Recommendations.swift Streamline/Sources/AnimeDiscovery.swift \
  Streamline/Sources/ChatGPTRecommendations.swift Streamline/Sources/ChatGPTPlanTypes.swift \
  Streamline/Tests/ReleaseTests.swift \
  -lz -o "$blackbox_test_dir/release-tests"
"$blackbox_test_dir/release-tests"
swiftc Streamline/Sources/Models.swift Streamline/Tests/SportsTests.swift \
  -o "$blackbox_test_dir/sports-tests"
"$blackbox_test_dir/sports-tests"

swiftc Streamline/Sources/Models.swift Streamline/Sources/Network.swift \
  Streamline/Sources/Recommendations.swift Streamline/Sources/AnimeDiscovery.swift \
  Streamline/Tests/DiscoveryTests.swift \
  -o "$blackbox_test_dir/discovery-tests"
"$blackbox_test_dir/discovery-tests"

swiftc Streamline/Sources/Models.swift Streamline/Sources/SkipSegments.swift \
  Streamline/Tests/SkipTests.swift -o "$blackbox_test_dir/skip-tests"
"$blackbox_test_dir/skip-tests"

swiftc Streamline/Sources/Models.swift Streamline/Tests/SeasonDownloadTests.swift \
  -o "$blackbox_test_dir/season-tests"
"$blackbox_test_dir/season-tests"

swiftc Streamline/Sources/Models.swift Streamline/Tests/PlayerPolicyTests.swift \
  -o "$blackbox_test_dir/player-policy-tests"
"$blackbox_test_dir/player-policy-tests"

swiftc Streamline/Sources/Models.swift Streamline/Tests/CastPolicyTests.swift \
  -o "$blackbox_test_dir/cast-policy-tests"
"$blackbox_test_dir/cast-policy-tests"

swiftc Streamline/Sources/Models.swift Streamline/Sources/PictureGallery.swift Streamline/Tests/PictureTests.swift \
  -o "$blackbox_test_dir/picture-tests"
"$blackbox_test_dir/picture-tests"
bash scripts/verify-accounts.sh
bash scripts/verify-matchday.sh
