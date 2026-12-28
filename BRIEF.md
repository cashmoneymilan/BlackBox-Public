# BlackBox

## Goal
Keep weekend matches in view on Mac and make a show easy to pick up on another screen. Preserve accounts, signing identities, downloads and the [Retro interface](DESIGN.md).

## Status
[2.0 acceptance record](RELEASE-2.md). The shared Mac and mobile library now isolates accounts and offline edits. Account regression tests and unsigned Mac and iOS simulator builds passed. Production installs are unchanged. Apple clients now resolve released episodes on Continue Watching and provide card controls. Roku protects both viewers during a shared rewatch and adds Continue Watching actions. Apple and Roku remember playback preferences per viewer and show. Apple clients show upcoming episodes. Mac and mobile can follow teams. Mac and Apple TV can restore grids. Simulator and hardware evidence is in [verification](VERIFICATION.md).

Roku 2.0.1 passed the muted physical player check and is installed with the household gallery. Apple TV still has build 44. The private picture service accepted both linked Roku viewers. The physical Roku and isolated Swift client exchanged test portraits both ways. Living Room was asleep after installation, so its live picker check is pending. Phone, tablet and Mac builds compiled with sync. Android TV is deferred.

Roku 1.0.18 playback checks covered two-viewer sign-in, manual Skip Intro, pausing and cancelling Up Next, the countdown into the next episode, captions off and return to the picker. Tested progress writes and failed source recovery offline. Verify live progress on both accounts before replacing the [1.0.17 download](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/roku-v1.0.17-preview). See [verification](VERIFICATION.md).

[Apple preview 3](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.3) remains at 1.9.1 build 43. The preview Mac image is notarized and the two IPAs require local signing. Stable 1.9.0 is unchanged.

## Decisions
Keep native Apple TV controls and Retro on Roku. Stremio viewers share providers and keep separate progress, with a 15-minute return window. Keep pictures and watch history out of the sync service. A private read-only catalogue adds public artwork. A separate endpoint syncs the picture ID per linked viewer. See [gallery design](DESIGN.md#picture-gallery). Only solo sessions can return automatically. Shared sessions write progress to both viewers and keep the first viewer’s Home and watchlist. Package private images separately and exclude them and household names from GitHub. Start every stream with captions off. Require OK to skip an intro. Label the 85-second fallback. Give viewers ten seconds to cancel Up Next and let each viewer disable autoplay. See [TV setup](TV.md).

## Parked
Test an empty install through first playback before filming.

Check Living Room after wake. Revisit Android TV when its release source and hardware are ready. Confirm picture assignment with the remote on a spare viewer before general release.

Check speaker volume response across audio tracks and sources, physical remotes, microphones, a second stream with overlapping subtitles, cross-device progress, HDR and long sports sessions. Revisit quick profile switching and profile pins after playback checks. Record the weekend launch film before promoting stable.
