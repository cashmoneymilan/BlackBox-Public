# BlackBox

## Goal
Keep weekend matches in view on Mac and make a show easy to pick up on another screen. Preserve accounts, signing identities, downloads and the [Retro interface](DESIGN.md).

## Status
The [Roku 1.0.8 search update](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/roku-v1.0.8-preview) and [Apple TV preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.2) (1.9.1 build 40) are on weekend-tv-preview. The [original preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.1) has the Mac and iOS downloads. Stable 1.9.0 is unchanged.

The rounded search bar was checked empty, typed and cleared on a Roku 3830CA. Previous checks covered pause, resume, seeking, a missing audio track, held arrows, external text input and episode navigation. The installed ZIP reopened the linked Home screen. Playback tests ran muted. The Roku keyboard reported voice entry disabled. Apple TV simulator checks covered the six browsing screens and four local videos with sound selection, expansion and restore. The tvOS package needs signing and provisioning. See [verification](VERIFICATION.md).

## Decisions
Use the original launcher icon, Inter and Android TV’s navigation and episode layout. Hold a single splash during Roku startup. Keep user sources and footage private. Apple TV supports up to four players. Roku uses one player and pinned switching. See [setup](TV.md).

## Parked
Physical remote and microphone, speaker output, physical Apple TV pairing, full episode checks, cross-device progress, cold launch recording, long sports sessions, captions, HDR, live recovery and launch footage. Verify before promoting a stable release.
