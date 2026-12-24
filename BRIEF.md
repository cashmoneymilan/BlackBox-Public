# BlackBox

## Goal
Keep weekend matches in view on Mac and make a show easy to pick up on another screen. Preserve accounts, signing identities, downloads and the [Retro interface](DESIGN.md).

## Status
The [Roku 1.0.6 browsing update](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/roku-v1.0.6-preview) and [Apple TV preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.2) (1.9.1 build 40) are on weekend-tv-preview. The [original preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.1) has the Mac and iOS downloads. Stable 1.9.0 is unchanged.

A Roku 3830CA retained the linked library after updating to 1.0.6. Median input handling for a one-card scroll fell from 32 to 3 ms. Two tab cycles, rapid reversals and episode focus passed. On 1.0.5, muted episode tests reached five seconds with the first MKV link and again with an automatic retry after a forced failure. Apple TV simulator checks covered the six browsing screens and four local videos with sound selection, expansion and restore. The tvOS package needs signing and provisioning. See [verification](VERIFICATION.md).

## Decisions
Use the original launcher icon, Inter and Android TV’s navigation and episode layout. Hold a single splash during Roku startup. Keep user sources and footage private. Apple TV supports up to four players. Roku uses one player and pinned switching. See [setup](TV.md).

## Parked
Physical Apple TV pairing, full episode and audio checks, cross-device progress, cold launch recording, long sports sessions, captions, HDR, live recovery and launch footage. Verify before promoting a stable release.
