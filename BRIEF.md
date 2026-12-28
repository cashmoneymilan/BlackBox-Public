# BlackBox

## Goal
Keep weekend matches in view on Mac and make a show easy to pick up on another screen. Preserve accounts, signing identities, downloads and the [Retro interface](DESIGN.md).

## Status
Roku 1.0.18 is built and awaiting hardware testing. Offline checks covered Watch Together, independent progress, Home preferences, picture colours and returning to the previous source after a manual switch fails. Validate the picker, both histories and the return to solo on the stick before publishing. [Roku 1.0.17](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/roku-v1.0.17-preview) remains installed and available. Its muted hardware test confirmed timed intro skips, automatic episode advance and captions resetting to off. See [verification](VERIFICATION.md).

[Apple preview 3](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.3) remains at 1.9.1 build 43. Apple TV was updated in place, the Mac image is notarized and the two IPAs require local signing. Stable 1.9.0 is unchanged.

## Decisions
Keep native Apple TV controls and Retro on Roku. Stremio viewers share providers and keep separate progress, with a 15-minute return window. Roku pictures stay local. Only solo sessions can return automatically. Shared sessions write progress to both viewers and keep the first viewer’s Home and watchlist. Package private images separately and exclude them and household names from GitHub. Start every stream with captions off. Skip only verified intro markers. Keep automatic advance and intro skipping adjustable per viewer. See [TV setup](TV.md).

## Parked
Check speaker volume response across audio tracks and sources, physical remotes, microphones, a second stream with overlapping subtitles, cross-device progress, HDR and long sports sessions. Revisit quick profile switching and profile pins after playback checks. Record the weekend launch film before promoting stable.
