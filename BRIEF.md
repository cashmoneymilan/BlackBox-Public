# BlackBox

## Goal
Keep weekend matches in view on Mac and make a show easy to pick up on another screen. Preserve accounts, signing identities, downloads and the [Retro interface](DESIGN.md).

## Status
The [TV update](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.2) targets Roku 1.0.4 and Apple TV 1.9.1 build 40 on weekend-tv-preview. The [original preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.1) has the Mac and iOS downloads. Stable 1.9.0 is unchanged.

A Roku 3830CA installed 1.0.4 in place. The linked library and uncropped artwork rendered. An instrumented navigation run selected Archer S10 E4. Apple TV simulator checks covered the six browsing screens and four local videos with sound selection, expansion and restore. The tvOS package needs signing and provisioning. See [verification](VERIFICATION.md).

## Decisions
Use the original launcher icon, Inter and Android TV’s navigation and episode layout. Hold a single splash during Roku startup. Keep user sources and footage private. Apple TV supports up to four players. Roku uses one player and pinned switching. See [setup](TV.md).

## Parked
Physical Apple TV pairing, real source playback, cross-device progress, cold launch recording, long sports sessions, captions, HDR, live recovery and launch footage. Verify before promoting a stable release.
