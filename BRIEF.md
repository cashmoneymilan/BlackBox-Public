# BlackBox

## Goal
Keep weekend matches in view on Mac and make a show easy to pick up on another screen. Preserve accounts, signing identities, downloads and the [Retro interface](DESIGN.md).

## Status
The [Roku 1.0.10 source and resume preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/roku-v1.0.10-preview) and [Apple TV preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.2) (1.9.1 build 40) are on weekend-tv-preview. The [original preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.1) has the Mac and iOS downloads. Stable 1.9.0 is unchanged.

Roku 1.0.13 is installed on the 3830CA. The live picker showed the existing account and Add Profile. The regular package reopened Home with Resume focused after a quick restart. Keep 1.0.9 as the playback rollback. Apple TV 42 and Top Shelf ran on a 2022 Apple TV 4K. A viewer confirmed picture and sound on 41. The 42 player and short return passed simulator remote tests. The public IPA still requires local signing. See [verification](VERIFICATION.md).

## Decisions
Use native Apple TV controls and the original Retro design on Roku. Select a Stremio viewer on launch. Share sources, isolate progress and watchlists, and allow a 15-minute return. Hold a single splash during Roku startup. Keep user sources and footage private. Apple TV supports up to four players. Roku uses one player and pinned switching. See [setup](TV.md).

## Parked
Physical remote and microphone, speaker output, Apple TV build 42 remote and real playback, full episode checks, cross-device progress, cold launch recording, long sports sessions, captions, HDR, live recovery and launch footage. Verify before promoting a stable release.
