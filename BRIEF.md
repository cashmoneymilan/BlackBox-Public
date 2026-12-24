# BlackBox

## Goal
Keep the weekend's matches in view on Mac and make an episode easy to pick up on another screen. Preserve existing accounts, signing identities, downloads and the Retro interface.

## Status
[1.9.1 preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.1) is public on `weekend-tv-preview`. Stable 1.9.0 is unchanged. The Mac DMG passed notarization, mounting and signature checks. The iOS and tvOS IPAs need signing. The Roku 1.0.1 ZIP passed packaging and logic checks. A 3830CA installed it in an empty developer slot and rendered the source setup screen. All five published files matched after anonymous download.

Mac and Apple TV simulator showed four moving local clips. The simulator handed off sound selection and restored the same players after expansion. A local episode-length stream, real audio, linked accounts and playback on physical TVs remain unverified. The folded phone, regular phone and iPad simulator checks used an isolated identity. See [verification](VERIFICATION.md).

## Decisions
Keep direct media sources user-supplied. Apple TV supports up to four simultaneous players. Roku uses one player with pinned channel switching. No private configuration or personal videos ship. See [setup](TV.md).

## Parked
Hardware login and playback, sync conflicts across real devices, long sports sessions, captions, HDR, live recovery and launch footage. Verify before promoting a stable release.
