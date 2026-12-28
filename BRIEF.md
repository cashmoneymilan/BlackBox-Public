# BlackBox

## Goal
Keep weekend matches in view on Mac and make a show easy to pick up on another screen. Preserve accounts, signing identities, downloads and the [Retro interface](DESIGN.md).

## Status
[Roku 1.0.17 preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/roku-v1.0.17-preview) installed on a 3830CA. Verified both profile portraits, the gallery editor and Settings on the device. A muted test of The Boondocks S1E2 → S1E3 verified timed intro skips, automatic advance and captions resetting to off. The reported double caption layer was not reproduced. Keep 1.0.16 for rollback. See [verification](VERIFICATION.md).

[Apple preview 3](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.3) remains at 1.9.1 build 43. Apple TV was updated in place, the Mac image is notarized and the two IPAs require local signing. Stable 1.9.0 is unchanged.

## Decisions
Keep native Apple TV controls and Retro on Roku. Stremio viewers share providers and keep separate progress, with a 15-minute return window. Roku pictures stay local. Package private images separately and exclude them and household names from GitHub. Start every stream with captions off. Skip only verified intro markers. Keep automatic advance and intro skipping adjustable per viewer. See [TV setup](TV.md).

## Parked
Check physical remotes, microphones, speakers, a second stream with overlapping subtitles, cross-device progress, HDR and long sports sessions. Revisit guest viewing, quick profile switching, profile pins and shared episode progress after playback checks. Record the weekend launch film before promoting stable.
