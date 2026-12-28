#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
mkdir -p build/tv-checks
swiftc Streamline/Sources/{Models,Network,Cloud,Watched}.swift AppleTV/Sources/Library.swift AppleTV/Tests/Weekend.swift -lz -o build/tv-checks/weekend
tools="$PWD/build/roku-tools/node_modules/.bin"
if [[ ! -x "$tools/bsc" || ! -x "$tools/brs" ]]; then
    npm install --prefix "$PWD/build/roku-tools" --no-save brighterscript@0.73.10 brs@0.45.0
fi
"$tools/brs" -r Roku Roku/source/Catalog.brs Roku/tests/Weekend.brs | tee build/tv-checks/catalog-test.log
grep -q '^PASS Roku weekend' build/tv-checks/catalog-test.log
"$tools/brs" -r Roku Roku/source/Catalog.brs Roku/components/Roster.brs Roku/tests/Roster.brs | tee build/tv-checks/roster-test.log
grep -q '^PASS bounded profile retries' build/tv-checks/roster-test.log
"$tools/brs" -r Roku Roku/source/Catalog.brs Roku/components/Profiles.brs Roku/components/Navigation.brs Roku/components/Retro.brs Roku/components/Account.brs Roku/tests/SceneNode.brs Roku/tests/ViewerFlow.brs | tee build/tv-checks/viewer-flow.log
grep -q '^PASS profile picker' build/tv-checks/viewer-flow.log
"$tools/brs" -r Roku Roku/source/Catalog.brs Roku/components/Playback.brs Roku/tests/StreamSwitch.brs | tee build/tv-checks/stream-switch.log
grep -q '^PASS episode source switch' build/tv-checks/stream-switch.log
"$tools/brs" -r Roku Roku/source/Catalog.brs Roku/components/Retro.brs Roku/components/Playback.brs Roku/components/Controls.brs Roku/tests/SceneNode.brs Roku/tests/EpisodeControls.brs | tee build/tv-checks/episode-controls.log
grep -q '^PASS episode controls' build/tv-checks/episode-controls.log
node Roku/tests/source-flow.cjs
build/tv-checks/weekend build/tv-checks/roku-progress.json
"$tools/bsc" --rootDir Roku --outFile build/tv-checks/BlackBox-Roku.zip --no-project --files 'manifest' 'source/**/*' 'components/**/*' 'images/**/*' 'fonts/**/*'
unzip -tq build/tv-checks/BlackBox-Roku.zip
