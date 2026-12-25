# BlackBox

## Goal
Keep weekend matches in view on Mac and make a show easy to pick up on another screen. Preserve accounts, signing identities, downloads and the [Retro interface](DESIGN.md).

## Status
The [Roku 1.0.10 source and resume preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/roku-v1.0.10-preview) and [Apple TV preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.2) (1.9.1 build 40) are on weekend-tv-preview. The [original preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.1) has the Mac and iOS downloads. Stable 1.9.0 is unchanged.

Roku 1.0.10 learns which sources work for a series or movie on each profile. Offline testing covered source changes, failures, profile reload and Apple import of new and updated resume records. The 3830CA last ran 1.0.9 with muted player tests. Keep 1.0.9 as the rollback build. Verify 1.0.10 on hardware before promotion. Apple TV build 40 was signed locally, installed and launched on a 2022 Apple TV 4K. The app and Top Shelf processes ran. The public IPA still requires local signing. See [verification](VERIFICATION.md).

## Decisions
Use the original launcher icon, Inter and Android TV’s navigation and episode layout. Hold a single splash during Roku startup. Keep user sources and footage private. Apple TV supports up to four players. Roku uses one player and pinned switching. See [setup](TV.md).

## Parked
Physical remote and microphone, speaker output, Apple TV remote navigation and real playback, full episode checks, cross-device progress, cold launch recording, long sports sessions, captions, HDR, live recovery and launch footage. Verify before promoting a stable release.
