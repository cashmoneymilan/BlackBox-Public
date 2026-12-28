#!/usr/bin/env bash
# Run on a Mac with Xcode, CocoaPods dependencies, Python 3 and Node installed.
# This script never installs apps, signs releases, contacts TVs or edits a viewer.
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/verify.sh
bash scripts/verify-tv.sh
bash scripts/verify-mac-player.sh
node --test scripts/picture-sync/store.test.mjs
python3 scripts/check-package.py Roku build/tv-checks/BlackBox-Roku.zip

if [[ "${1:-}" == "--build" ]]; then
    for mode in Release Debug; do
        for platform in mac ios tv; do
            case "$platform" in
                mac) project=(-workspace BlackBoxMac/BlackBoxMac.xcworkspace -scheme BlackBoxMac)
                     destination="platform=macOS" ;;
                ios) project=(-workspace Streamline/Streamline.xcworkspace -scheme Streamline)
                     destination="generic/platform=iOS" ;;
                tv)  project=(-project AppleTV/BlackBoxTV.xcodeproj -scheme BlackBoxTV)
                     destination="generic/platform=tvOS"
                     if [[ "$mode" == Release ]]; then
                         project+=(CONFIGURATION_BUILD_DIR="$PWD/build/DerivedData/Build/Products/Public-appletvos")
                     fi ;;
            esac
            if [[ "$mode" == Debug && "$platform" != mac ]]; then destination="$destination Simulator"; fi
            xcodebuild "${project[@]}" -destination "$destination" -configuration "$mode" \
                -derivedDataPath build/DerivedData CODE_SIGNING_ALLOWED=NO BB_GALLERY_DIR="$PWD/scripts" build
        done
    done
    # Strip debug paths in the isolated unsigned build before distribution checks.
    app=build/DerivedData/Build/Products/Release/BlackBox.app
    xcrun strip -S "$app/Contents/MacOS/BlackBox"
    python3 scripts/check-package.py Mac "$app"
fi
