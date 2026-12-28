# BlackBox

## Goal
Keep weekend matches in view on Mac and make a show easy to pick up on another screen. Preserve accounts, signing identities, downloads and the [Retro interface](DESIGN.md).

## Status
Public setup covers all five device families. Use README.md for pinned packages and SETUP.md for first play. Apple 2.0 remains a preview. Android TV is a separate APK. Keep scripts/download.py hashes aligned with release assets.
[2.0 preview 2](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v2.0.0-preview.2) includes Mac, mobile and Apple TV build 52, plus Roku 2.0.2. Older Apple downloads containing local compiler paths are retired. The Mac image is notarized. Sign the mobile and TV IPAs locally. The public channel uses initials. Keep a personal gallery installation separate.

Account separation covers offline files, pending changes and playback preferences. Continue Watching resolves released episodes. Mac and mobile can follow teams. Mac and tvOS restore match grids. [Acceptance record](RELEASE-2.md) and [verification](VERIFICATION.md) distinguish real devices, simulators and automated checks.

The household Roku passed muted transport and episode checks. Physical Apple TV remains on build 44. Android TV code 27 passed 94 tests per variant and signer checks. Stable updates remain on 1.5.4.

## Decisions
Keep native Apple TV controls and Retro on Roku. Stremio viewers share providers and keep separate progress, with a 15-minute return window. Keep pictures and watch history out of the sync service. A private read-only catalogue adds public artwork. A separate endpoint syncs the picture ID per linked viewer. See [gallery design](DESIGN.md#picture-gallery). Only solo sessions can return automatically. Shared sessions write progress to both viewers and keep the first viewer’s Home and watchlist. Package private images separately and exclude them and household names from GitHub. Start every stream with captions off. Require OK to skip an intro. Label the 85-second fallback. Give viewers ten seconds to cancel Up Next and let each viewer disable autoplay. See [TV setup](TV.md).

## Parked
Verify real viewer progress across TVs, physical remotes, speaker response on The Boondocks S1E4, caption overlap, phone PiP, HDR and full-match sleep recovery. Reconcile Android 1.5.4 and verify an in-place signed upgrade. Capture the two live-action reactions before cutting the weekend film.
