# BlackBox

## Goal
Keep weekend matches in view on Mac and make a show easy to pick up on another screen. Preserve accounts, signing identities, downloads and the [Retro interface](DESIGN.md).

## Status
Roku 1.0.19 is installed on the 3830CA. Open the gallery with ✱ on an unlocked profile. Verified the on-device picker, cast, looks, private feed and preserved selections. The Apple targets and the separate Android TV checkout have gallery builds for local testing. Only the Roku was updated.

Roku 1.0.18 playback checks covered two-viewer sign-in, manual Skip Intro, pausing and cancelling Up Next, the countdown into the next episode, captions off and return to the picker. Tested progress writes and failed source recovery offline. Verify live progress on both accounts before replacing the [1.0.17 download](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/roku-v1.0.17-preview). See [verification](VERIFICATION.md).

[Apple preview 3](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.3) remains at 1.9.1 build 43. Apple TV was updated in place, the Mac image is notarized and the two IPAs require local signing. Stable 1.9.0 is unchanged.

## Decisions
Keep native Apple TV controls and Retro on Roku. Stremio viewers share providers and keep separate progress, with a 15-minute return window. Picture choices stay local. A private read-only catalogue adds public artwork without receiving viewer history. See [gallery design](DESIGN.md#picture-gallery). Only solo sessions can return automatically. Shared sessions write progress to both viewers and keep the first viewer’s Home and watchlist. Package private images separately and exclude them and household names from GitHub. Start every stream with captions off. Require OK to skip an intro. Label the 85-second fallback. Give viewers ten seconds to cancel Up Next and let each viewer disable autoplay. See [TV setup](TV.md).

## Parked
Test on physical Apple and Android devices. Confirm picture assignment with the remote on a spare viewer before general release.

Check speaker volume response across audio tracks and sources, physical remotes, microphones, a second stream with overlapping subtitles, cross-device progress, HDR and long sports sessions. Revisit quick profile switching and profile pins after playback checks. Record the weekend launch film before promoting stable.
