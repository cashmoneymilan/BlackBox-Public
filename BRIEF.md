# BlackBox

## Goal
Keep weekend matches in view on Mac and make a show easy to pick up on another screen. Preserve accounts, signing identities, downloads and the [Retro interface](DESIGN.md).

## Status
[Preview 3 downloads for Mac, iPhone, iPad, Apple TV and Roku](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.3) · Apple 1.9.1 build 43 and Roku 1.0.16 on weekend-tv-preview. Stable 1.9.0 is unchanged. Apple TV and Roku were updated in place. The Mac disk image is notarized. Both IPAs require local signing.

Search now recovers alternative poster and backdrop images. Cards stay identifiable when a provider has no artwork. Checked Entourage on a 3830CA and in the tvOS simulator, plus Archer on Mac and in iPhone and iPad simulators. A viewer confirmed picture and sound on Apple TV 41. The newer player passed remote checks in Simulator on 42. Keep Roku 1.0.9 as the playback rollback. See [verification](VERIFICATION.md).

## Decisions
Use native Apple TV controls and the original Retro design on Roku. Select a Stremio viewer on launch. Share sources, isolate progress and watchlists, and allow a 15-minute return. Hold a single splash during Roku startup. Keep user sources and footage private. Apple TV supports up to four players. Roku uses one player and pinned switching. See [setup](TV.md).

## Parked
Physical remote and microphone, speaker output, Apple TV build 43 remote and real playback, full episode checks, cross-device progress, cold launch recording, long sports sessions, captions, HDR, live recovery and launch footage. Verify before promoting a stable release.
