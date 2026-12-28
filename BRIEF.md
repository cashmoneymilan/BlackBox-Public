# BlackBox

## Goal
Keep weekend matches in view on Mac and make a show easy to pick up on another screen. Preserve accounts, signing identities, downloads and the [Retro interface](DESIGN.md).

## Status
Continuity v4 exported with centered device labels, original music and tactile effects. 14 seconds from phone Home through Mac selection to TV playback and the icon. Earlier cuts retained.
Mac 51 installed and reopened with matching signing requirements, private gallery and build 50 rollback. Settings uses two columns on wide windows and groups picture changes with profiles. The Mac sidebar stays expanded while browsing and hides for playback. Mac and mobile expose profiles under account settings. Home keeps recommendations. The separate For You page and ChatGPT connection are gone. Apple builds, isolated account tests and offline Roku package checks passed. Settings previews checked on folded Duo and Apple TV simulators. Roku passed offline Settings checks. Physical devices still await updates.

Watch Together shares playback checkpoints only. Pair again after restarting. A second viewer's pending writes are session-only. Ratings and clears use the signed-in viewer's Stremio library on refresh. Existing local ratings are not bulk uploaded. Verify provider retention across real devices. Search prioritizes exact titles and word prefixes. On-demand controls target ten-second skips, sustained scrubbing, play/pause, episodes, audio, captions, sources, restart and Up Next.

Account separation covers offline files, pending changes and playback preferences. Continue Watching resolves released episodes. Mac and mobile can follow teams. Mac and tvOS restore match grids. [Acceptance record](RELEASE-2.md) and [verification](VERIFICATION.md) distinguish real devices, simulators and automated checks.

The household Roku passed muted transport and episode checks. Physical Apple TV remains on build 44. Android TV preview work passed 94 tests on its private branch. Its distributed version remains 1.5.4.

## Decisions
Keep native Apple TV controls and Retro on Roku. Stremio viewers share providers and keep separate progress, with a 15-minute return window. Keep pictures and watch history out of the sync service. A private read-only catalogue adds public artwork. A separate endpoint syncs the picture ID per linked viewer. See [gallery design](DESIGN.md#picture-gallery). Only solo sessions can return automatically. Shared sessions write progress to both viewers and keep the first viewer’s Home and watchlist. Package private images separately and exclude them and household names from GitHub. Start every stream with captions off. Require OK to skip an intro. Label the 85-second fallback. Give viewers ten seconds to cancel Up Next and let each viewer disable autoplay. See [TV setup](TV.md).

## Parked
Verify real viewer progress across TVs, physical remotes, speaker response on The Boondocks S1E4, caption overlap, phone PiP, HDR and full-match sleep recovery. Reconcile Android 1.5.4 and verify an in-place signed upgrade. Capture the two live-action reactions before cutting the weekend film.
