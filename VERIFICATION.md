# BlackBox 1.9.1 preview checks

Release scope and test limits for the 24 December 2026 preview.

| Platform | Observed | Still open |
| --- | --- | --- |
| Mac | Four separate local clips rendered under the header. The selected tile retained its border. Home, search, empty Library, Live and Settings inspected in an isolated app. Public DMG matched the previous release’s signing requirement. Gatekeeper accepted both disk image and mounted app. | A full match with audible handoffs, retries, sleep and wake, and keyboard use during playback. No personal installation was replaced. |
| Folded Duo | The profile button sits below status on the side rail. The Library picker and Downloads body align. Live filters stop before status. The recorded launch revealed a landscape player after a black interval. | Compare the interval on a physical phone. Exercise orientation refusal, return, interruptions, PiP and credits. |
| Regular iPhone | Local clip reached landscape. The Downloads heading retained a top-right profile action. | Physical playback, linked accounts, downloads, subtitle and language switching, resume, next episode and series finale. |
| iPad | Local clip played. Corrected the phone-specific Downloads heading and confirmed the new label on an 11-inch iPad Pro simulator. | Compact windows, rotation, sidebar return, restored downloads and multitasking. |
| Apple TV | tvOS 17+ arm64 archive compiled with the Top Shelf extension. Fourth-generation 4K simulator showed solo, two- and four-player video. An automated focus change moved the unmuted player from first to third. All four clocks advanced and object identities survived expansion and restore. Build 40 rendered Home, Search, Library, Live, Settings and a focused Archer S10 E4. Four local clips advanced with the third tile unmuted after expansion and restoration. | 2022 third-generation hardware, pairing, remote events, audible sound, Top Shelf activation, authenticated media, HDR, caption selection and sustained load. |
| Roku | A 3830CA on Roku OS 16.0.4 installed 1.0.4 over BlackBox. The linked Home capture showed full-height artwork, synopsis, Resume and landscape cards. The launch beacon reported 3.915 s on that run. A separate navigation build drove the app’s directional-key handler through Home, Live, Library, Settings, Search and Archer S10 E4. Episode 4 was visibly focused. The regular package excludes this driver. | Frame-by-frame cold launch, physical remote key repeats, launcher tile in the system menu, provider playback, subtitle selection, live switching, audio, long sessions and memory pressure. |
| Android TV | Original published 1.5.4 APK matched its release digest. Clean Android 14 TV emulator covered Home, Search, show detail, season navigation, Live, Library and Settings. Selecting the requested episode prompted for a source. Three live channels retried without a confirmed picture during the observation windows. | Playback with an account and working sources. Repeat on Google TV hardware and locate matching release source before modifying that build. |

## Repeatable checks

- The existing Swift checks cover playback policy, discovery, sports, skips, downloads and casting. New layout cases check containment and pairwise non-overlap for one to four tiles. The 22 Mac player layout cases passed.
- [TV checks](scripts/verify-tv.sh) compile shared Swift models, test feed sorting, progress conflicts and profile state, then run the BrightScript catalogue scenarios, compile SceneGraph code and check ZIP integrity.
- Simulator tests used silent, local media. The Apple TV test used a launch argument and direct state changes. It does not prove remote focus behavior on hardware.
- Inspect the [download notes](TV.md) before installing. The uploaded archives passed integrity checks and were re-downloaded without authentication. Real-world account synchronization and sideload updates have not been signed off.
