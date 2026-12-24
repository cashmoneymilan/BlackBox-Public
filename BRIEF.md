# BlackBox

## Goal
Keep weekend matches in view on Mac and make a show easy to pick up on another screen. Preserve accounts, signing identities, downloads and the [Retro interface](DESIGN.md).

## Status
The [Roku 1.0.9 player and search update](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/roku-v1.0.9-preview) and [Apple TV preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.2) (1.9.1 build 40) are on weekend-tv-preview. The [original preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.1) has the Mac and iOS downloads. Stable 1.9.0 is unchanged.

A Roku 3830CA reopened the linked Home screen after installation. Checks covered the Android TV style controls, both menus, seeking, next episode, ranked search and artwork. The old player showed video while retrying links from one provider. Roku reported no playable audio on two links. Version 1.0.9 checks across providers before showing video. Both test titles selected English AC-3 on the first try. Forced fallback succeeded on the second link. Keep 1.0.8 for rollback. Playback tests ran muted. Roku reported voice entry disabled. Apple TV simulator checks covered six screens and four local videos. The tvOS package needs signing and provisioning. See [verification](VERIFICATION.md).

## Decisions
Use the original launcher icon, Inter and Android TV’s navigation and episode layout. Hold a single splash during Roku startup. Keep user sources and footage private. Apple TV supports up to four players. Roku uses one player and pinned switching. See [setup](TV.md).

## Parked
Physical remote and microphone, speaker output, physical Apple TV pairing, full episode checks, cross-device progress, cold launch recording, long sports sessions, captions, HDR, live recovery and launch footage. Verify before promoting a stable release.
