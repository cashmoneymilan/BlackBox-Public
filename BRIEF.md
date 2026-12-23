# BlackBox

## Goal
A native video player for Mac and iPhone. Bring your own files and sources.

## Status
Mac and iOS Release builds compiled. Playback tests and 22 desktop layout checks passed. Mac disk image notarized and verified after mounting. Unauthenticated downloads of the signed Mac disk image and unsigned iOS archive matched their published checksums.

## Decisions
Start in Library → Downloads → Import Video, or connect your own streaming setup in Settings. The release includes no personal source configuration or videos. The iOS 17+ IPA is unsigned. It requires your own signing and provisioning before installation. It has been built and archive-checked, but has not been run on a physical device.

## Parked
Physical phone playback, source-specific reliability and cross-device sync testing.

