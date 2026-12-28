# BlackBox preview checks

The latest checks are listed first. The platform table records the initial preview on 24 December 2026.

## 2.0 preview 2

Apple build 52 compiled in Release and Debug. The universal Mac app matched the prior public signing requirement and entitlements. The signed DMG passed notarization, stapling and Gatekeeper. iOS and tvOS remain unsigned. Roku 2.0.2 passed scene and package checks. The preview test suite passed including account isolation, local imports, shared progress, skip controls and TV handoff fixtures.

Clean builds use the empty Apple gallery and tracked Roku resources. Package checks rejected an unstripped Apple test archive containing local build paths. The final five packages passed inspection. Public signing identities and app identifiers remain visible by design.

Android TV code 27 passed 94 debug and 94 release tests, lint with 20 warnings and no errors, and release certificate, package, version and launcher checks. The Android stable updater remains on code 26. No physical upgrade, household sync or real-source playback is claimed for these packages.

## Household profiles and player consistency

Mac 47 was signed for local development and compared to Mac 46. The private gallery was verified separately. Public packages must use the empty public catalogue. Tested the shared profile controls with an isolated SwiftUI render. Ten account tests passed with a closed transport including rejected credentials, relaunch, scoped settings, history, downloads, picture keys, delayed requests and returning to the owner. No real household records were edited. iOS and tvOS simulator targets compiled.

Roku scene tests now exercise The Boondocks S1E2 through credits, manual advance, cancel, autoplay disabled and a full countdown after completion. The package passed validation. Android preview passed 93 debug and 93 release tests, including the same episode timing. Eight lint warnings remain. Neither TV build was deployed.

| Experience | Current differences |
| --- | --- |
| Viewer selection | Personal Apple devices restore the active viewer. TVs start with a picker and support a short return window. |
| Watching together | Roku can write progress to two viewers. Other clients use one active viewer. |
| Multiview | Mac and Apple TV include match grids. Phone and tablet have mobile playback and downloads. |
| Search | Android uses a speech provider and microphone permissions. Roku requires dictation support. |
| Recommendations | Apple personal devices use local taste data. Android TV can sync ratings through the linked service. |
| Episode controls | Manual intro, manual Up Next and a ten-second post-playback countdown. TV remotes and touch controls use different layouts. |

## Episode controls after preview 1

- Apple Debug builds passed on macOS and the iOS and tvOS simulator targets. The Mac Release build 46 passed signature, entitlement and designated requirement comparison against the local build 37.
- 50 skip checks and 22 desktop layout checks passed. A muted local Mac test used the obsolete automatic skip preference. The intro stayed on screen. A 68-second test showed Skip Ending and Up Next together. VLC held the last frame in its paused state, which initially suppressed the countdown. After the fix a 13-second clip completed, showed a cancellable countdown and advanced to episode two. Intentional pause and pending seek were checked separately in the timing policy.
- The TV uses native contextual actions. Double-check remote focus, cancellation and provider-specific timings on hardware. The older Roku and Android TV players still start their countdown during the credits when autoplay is enabled. No TV installations or public package updates in this pass.

## 2.0 preview 1

- **Mac, iOS and tvOS** compiled in Release and Debug. Build 45. The mounted Mac disk image passed signature verification, notarization, stapling and Gatekeeper checks. Its designated requirement and entitlements match the previous public distribution. A separate development-signed Mac installation was left untouched.
- **Offline files** passed nine account checks including a real local MP4 import, sign-out, stale remove, pause, resume and retry attempts, switching back after restart, and an unreadable index. A signed-out device does not assign unattributed provider downloads to a new sign-in.
- **Phone and tablet** ran a silent local clip on the iPhone 18 Pro, folded Duo and iPad Pro 11-inch simulators. A 35-second checkpoint resumed at 35.68, 35.67 and 35.74 seconds respectively. Each sought forward and back by about 15 seconds with subtitles disabled. The two phone runtimes reported PiP unavailable and suspended playback in the background. iPad reported active PiP over Settings. The compact iPad sheet now shows the primary action on opening.
- **Apple TV simulator** verified four advancing AVPlayers, one audio selection moving from the first tile to the third, and unchanged players after expanding and restoring. Startup during an inactive scene no longer disables the recovery loop.
- **Distribution** checked version, bundle, manifests, notices, package contents and SHA-256 hashes. The private Roku ZIP failed the public packaging test as expected. No household gallery is in the downloads. Public iOS and tvOS packages require signing.
- **Android TV** remains on the separate 1.5.4 distribution. An isolated preview passed 90 JVM tests. An API 34 emulator opened the picker, Home, Library, Live, Archer, source setup, Search and the Google voice prompt. Silent video paused and resumed. A controlled service failure verified Home retry. The previous production APK installed separately. A signed upgrade, speech recognition and physical playback remain unverified.
- **Still open** are a physical TV-to-TV sync round trip, audible playback with real sources, remote and HDR checks, physical phone PiP, and a full live match with sleep and wake. A simulator or a silent clip cannot certify those results.

## Roku 2.0.1 on hardware

Installed the household build in place on the 3830CA, verified both saved viewer portraits and Watch Together, ran the disposable muted driver, then installed the regular household package again. Compared the final fingerprint, queried the active version and checked the profile picker. The 53 local portraits and private catalogue configuration matched the previous package byte for byte. The public ZIP contains none of those files.

The physical player opened a silent H.264/AAC file with two episode IDs, showed the transport controls, paused and resumed, waited for confirmation to skip an injected intro, cancelled the countdown and started the following episode on command. Captions stayed suppressed on both. This test exercised actual SceneGraph controls through their key handler, with no household writes. It did not measure real dialogue volume, physical button travel, provider availability or cloud progress. The 1.0.20 rollback is retained.

## 2.0 Matchday and empty setup

- Mac, iOS and tvOS Debug targets built. Tested exact team matching, four-tile failover and retry, relaunch with fresh links, expired events, changed sound, mute, and account switching. Apple TV restored the NFL and NHL fixture in order with NHL selected for sound. Upcoming episodes use confirmed dates within 60 days. The Archer fixture excludes unavailable dates and duplicate shows.
- Captured a silent local movie playing on the iPhone 18 Pro, folded Duo and iPad Pro 11-inch simulators. Reviewed Home, Live, library, downloads, search and settings. Rechecked Live and Archer detail after adding channel fallback titles and direct setup. The compact iPad hero was subsequently shortened in build 45.
- Mac captures behind other windows were black. With the QA window in front, the four local videos advanced with changing decoded frames and one unmuted element. Reviewed the Mac library, search, settings and fallback titles. A full fixture with sleep and an audible transition remains open.
- Inspected Apple TV simulator profiles, Home, Live, two and four direct-feed tiles, settings and Archer detail. The captured four-tile image does not prove remote audio switching. The follow-up check above verified the handoff.
- These isolated QA apps use separate identifiers. No paired TV, authenticated Mac or phone installation was replaced for these checks.

## 2.0 playback preferences

The 97 player policy cases cover a new episode with a rotated link, viewer and show isolation, audio selection, and a seek that must not count as sustained playback. Roku exercised language selection, failed replacements and caption defaults in the player replay. The Mac layout checks passed 22 cases. The three Apple targets compiled after adding single-track detection. An enabled audio track does not prove audible dialogue. Speaker checks and real remote track changes remain open.

## 2.0 Roku rewatch

The off-device SceneGraph suite passed and the ZIP validated. Replayed The Boondocks S1E2 with each viewer separately ahead on E4. The earlier viewer advanced and the later viewer kept E4. The tests also exercised stale server data, same-episode rewinds, solo replay, a shared direct feed, dismissal, marking a card watched and clearing a confirmed finale. Hardware menu focus, actual sound and authenticated progress from two accounts remain open.

## 2.0 Apple handoff

Mac, iOS and tvOS Debug targets built. Offline behavior tests resumed the Roku checkpoint at 15:30 on Apple, removed a card without erasing progress, restored it on fresh playback despite clock skew, advanced from Archer S10E4 to E5 and omitted an unavailable E6. Apple TV tested its separate viewer model with the same completion and finale. Real remote input and real account writes remain pending.

## 2.0 account separation

The Mac and iOS simulator Debug builds compiled. The Apple regression suite, Mac layout cases and picture service tests passed. The account suite runs the shared library and Stremio client against isolated preferences, an in-memory vault and a closed test transport. Archer S10E4 cleared on sign-out and stayed absent on a second account after reopening. A renewed token restored the right owner. Remote unsave preserved playback. Offline edits survived a restart, uploaded once to their owner, and a delayed library response could not replace the next account. A verified old session recovered its pending edits. Downloads remain device-local. Real Keychain migration and switching accounts on a physical device still require verification.

## Original failures before the 2.0 fixes

An isolated Swift run exercised the shared Mac and mobile library, the Apple TV viewer model and the shelf selection policies. It used in-memory account credentials, a test preferences suite and simulated Stremio responses. No real accounts, app installations or remote data changed. These were the baseline findings before 2.0.

- **Account separation.** Load Archer S10E4 at 15:30 of 25:00 and save the show on account A. Sign out, link account B with an empty library, then recreate the library and restore the connection. Both the resume card and watchlist item stayed visible to B. Verify B sees neither, A recovers both, offline edits remain with their owner and downloaded files survive.
- **Watchlist removal.** Refresh with the same record marked removed. Apple TV dropped it. Mac and mobile kept the bookmark. Retest with and without an unsent local edit.
- **Continue Watching.** Send a newer completion for the episode. The Mac kept the series available for Up Next. The iPhone, iPad and Apple TV shelf policies dropped it. Verify that the next available episode appears across clients, a series finale clears, and a late offline update cannot rewind a newer session.

## Roku 1.0.20 and Apple TV 44

- Verified the private service rejected a catalogue-only credential and extra data. Tested concurrent saves, stale offline edits, missing records and resets. A dedicated QA identity exchanged choices from Swift to physical Roku and back through the production endpoint. The household choices were not changed by the test.
- Both linked Roku viewers received server revisions. Reinstalled the regular package, verified the installer fingerprint and running version, and checked the two previous portraits on screen.
- The tvOS release matched the previous signing requirement. Living Room reported build 44 installed. It was asleep and declined foreground launch. The physical Apple TV display check is deferred.
- Apple device and simulator builds compiled. The isolated Swift client verified the real catalogue and the Apple regression suite ran. Android TV was left untouched.

## Picture gallery and Roku 1.0.19

- On a 3830CA, the diagnostic build opened the live profile picker, reported a successful read from the private catalogue, showed seven suggestions, opened a cast row, previewed four looks and returned to the same shelf. Checked screenshots at 1080p. Saving was disabled during this test.
- Replaced the diagnostic package with the regular home package. The installer fingerprint matched the local ZIP. Device info reported 1.0.19 and the previous pictures remained selected. Persistence, Back, per-viewer isolation and repeated catalogue updates passed off device.
- Verified the catalogue rejects missing and incorrect reader keys and serves the approved reference list with a valid key. Checked artwork against the packaged files and confirmed no gallery in the public Roku ZIP. The Apple targets built with and without the optional gallery. Inspected stock phone, tablet and TV simulator screens plus the isolated Mac view. No authenticated Apple installation changed.
- Pending hardware checks include saving a different picture on a spare viewer and trying new remote-only artwork after a cold launch.

## Roku 1.0.18

- On the 3830CA, a temporary muted test joined two distinct linked profiles. The Boondocks S1E2 played to 17.758 seconds with Skip Intro visible. OK requested the 31.963-second marker and the player reported 32.119 seconds. Inspected the button in the action row and alone after the controls faded.
- Sought to the credits. Up Next displayed the S1E3 still, name, Play Now and Cancel. The timer held while paused for 15 seconds. Right and OK cancelled it. The test explicitly re-enabled the countdown, observed ten through one, then confirmed S1E3 playback with captions off. Returning to the picker cleared the second viewer.
- The offline scene test covers Play Now, cancellation through natural completion, disabling autoplay, late marker focus and the paused countdown. The hardware test drove the app’s key handlers and disabled progress persistence and uploads for both viewers. Physical remote input and live writes to both accounts remain unverified.

- An offline replay of The Boondocks S1E4 reproduced the previous source losing priority before the replacement started. Simulated timeout, missing audio and stream errors now restore the previous selection and position once. A second failure opens Streams. The successful replacement case updates the ranking after sustained playback. Diagnostic labels exclude raw player messages. This exercise used inert links and simulated player events. Actual source availability and speaker volume response are open hardware checks.

- The offline picker test exercises both selection orders, a simulated PIN prompt, cancellation, solo return, picture changes and Home preferences. A failed second progress request stays queued while the first succeeds. A retry clears only the intended checkpoint.
- Replayed The Boondocks S1E2 through completion and the opening of S1E3 with in-memory playback and storage. A stale acknowledgement could not clear the completion. Switching to solo stopped writes to the other profile. Checked NFL versus NHL filtering, pin ordering, saved and recent series, and empty rows.
- Reviewed local renders of the picker, two-viewer confirmation and Settings generated from the BrightScript scene with a stand-in renderer. The private gallery is separate. The public and private packages have identical executable files.
- Installed the regular household package in place after testing. Verified the installer fingerprint, running 1.0.18 version, portraits and Watch Together on the linked picker. The public ZIP excludes the household gallery, preferences and test driver.

## Roku 1.0.17

- On a 3830CA, a muted test with progress writes disabled started The Boondocks S1E2. The device caption mode stayed on. The player suppressed the one selectable subtitle track on startup and allowed it when explicitly enabled. The test sought to the last six seconds and let playback finish. S1E3 then played automatically in a new player with captions suppressed again. Both episodes triggered intro seeks around 32 seconds.
- The test did not reproduce two overlapping caption layers. It did not check the TV speakers, watch the full episodes or establish whether a different stream has subtitles in the video itself.
- Verified the picker, picture editor, save and cancel controls, and both playback switches. Fixed a gallery read that blocked startup on hardware and removed square corners behind the circles. Verified the regular app by installed fingerprint, running version and a fresh picker capture. The personal package adds only local assets and a gallery index. The public ZIP excludes these and the test driver.
- Offline checks cover missing and mismatched markers, paused playback, replay, resume, subtitle IDs, season boundaries, future episodes and the end of a series.

## Preview 3 artwork checks

- **Public catalogue.** In the Entourage series results, the original poster and background endpoints had no image for three entries. Exact title ID lookup recovered Super Follower and Gold Medal Entourage. Tiny Entourage retained its title. Never substitute an image using the name alone.
- **Apple.** The tvOS simulator rendered the two recovered posters and the title fallback. The signed app and Shelf passed signature checks. A 2022 Apple TV 4K reported 1.9.1 build 43 after installation. An isolated Mac app and the iPhone 18 Pro and iPad Pro 11-inch simulators showed Archer search results with both posters and labelled cards. The shared loader tests exercised a failed response, undecodable image, exact matches, request coalescing, cache reuse, feed isolation and result ordering.
- **Roku.** On the 3830CA, a temporary test driver opened Home and searched for Entourage. Six of ten visible slots reported ready images and four displayed titles at the sample point. Confirmed the normal 1.0.16 ZIP by fingerprint and running version after replacing the test driver. No test driver ships in this ZIP.
- **Downloads.** Gatekeeper accepted the notarized Mac image and mounted app. Its signing requirement matches the previous public distribution. The unsigned IPAs target iOS and tvOS 17+, include build 43 and passed archive checks. They require local signing.
- **Limits.** No new physical iPhone, iPad, Android TV, Apple TV playback or sustained scrolling test in this round. Catalogue availability can change.

## Initial preview

| Platform | Observed | Still open |
| --- | --- | --- |
| Mac | Four separate local clips rendered under the header. The selected tile retained its border. Home, search, empty Library, Live and Settings inspected in an isolated app. Public DMG matched the previous release’s signing requirement. Gatekeeper accepted both disk image and mounted app. | A full match with audible handoffs, retries, sleep and wake, and keyboard use during playback. No personal installation was replaced. |
| Folded Duo | The profile button sits below status on the side rail. The Library picker and Downloads body align. Live filters stop before status. The recorded launch revealed a landscape player after a black interval. | Compare the interval on a physical phone. Exercise orientation refusal, return, interruptions, PiP and credits. |
| Regular iPhone | Local clip reached landscape. The Downloads heading retained a top-right profile action. | Physical playback, linked accounts, downloads, subtitle and language switching, resume, next episode and series finale. |
| iPad | Local clip played. Corrected the phone-specific Downloads heading and confirmed the new label on an 11-inch iPad Pro simulator. | Compact windows, rotation, sidebar return, restored downloads and multitasking. |
| Apple TV | tvOS 17+ arm64 archive compiled with the Top Shelf extension. Fourth-generation 4K simulator showed solo, two- and four-player video. An automated focus change moved the unmuted player from first to third. All four clocks advanced and object identities survived expansion and restore. Build 40 rendered Home, Search, Library, Live, Settings and a focused Archer S10 E4. Four local clips advanced with the third tile unmuted after expansion and restoration. On a 2022 third-generation Apple TV 4K running tvOS 27.2.1, Xcode paired and installed a local development build. Both targets passed signature and device profile checks. The installed version was 1.9.1 (40). The app and Shelf processes were present after launch. | Remote events, audible sound, Top Shelf presentation, authenticated media, HDR, caption selection and sustained load. |
| Roku | A 3830CA on Roku OS 16.0.4 installed 1.0.4 over BlackBox. The linked Home capture showed full-height artwork, synopsis, Resume and landscape cards. The launch beacon reported 3.915 s on that run. A separate navigation build drove the app’s directional-key handler through Home, Live, Library, Settings, Search and Archer S10 E4. Episode 4 was visibly focused. On the same stick, two instrumented runs reached five seconds of playback on a linked episode, once with automatic MKV detection and once after forcing the first link to fail. Both ran muted with progress writes disabled. The regular 1.0.5 ZIP excludes the test driver and reopened the linked Home screen after installation. | Frame-by-frame cold launch, physical remote key repeats, launcher tile in the system menu, full episodes, subtitle selection, live switching, audio, long sessions and memory pressure. |
| Android TV | Original published 1.5.4 APK matched its release digest. Clean Android 14 TV emulator covered Home, Search, show detail, season navigation, Live, Library and Settings. Selecting the requested episode prompted for a source. Three live channels retried without a confirmed picture during the observation windows. | Playback with an account and working sources. Repeat on Google TV hardware and locate matching release source before modifying that build. |

## Repeatable checks

- The existing Swift checks cover playback policy, discovery, sports, skips, downloads and casting. New layout cases check containment and pairwise non-overlap for one to four tiles. The 22 Mac player layout cases passed.
- [TV checks](scripts/verify-tv.sh) compile shared Swift models, test feed sorting, progress conflicts and profile state, then run the BrightScript catalogue scenarios, compile SceneGraph code and check ZIP integrity.
- Simulator tests used silent, local media. The Apple TV test used a launch argument and direct state changes. It does not prove remote focus behavior on hardware.
- Inspect the [download notes](TV.md) before installing. The uploaded archives passed integrity checks and were re-downloaded without authentication. Real-world account synchronization and sideload updates have not been signed off.

## Roku 1.0.6 navigation

Compared two instrumented packages on the same 3830CA. Each run exercised 32 Home inputs and ten tab changes through the actual key handler. Figures are synchronous handler time in milliseconds, rounded to the timer’s precision. The measurements exclude physical remote transport, display latency and subsequent animation frames.

| Input | Sample count | 1.0.5 median | 1.0.6 median |
| --- | ---: | ---: | ---: |
| Horizontal moves shifting the row | 22 | 32 ms | 3 ms |
| Vertical moves between rows | 4 | 30 ms | 20 ms |
| Two cycles through the five tabs | 10 | 25 ms | 0.5 ms |

The old layout discarded 16 cards on every horizontal shift. The new layout reused 17 including neighbors off screen. The first visits to Live, Library, Settings and Search still took 9–22 ms in the final run. Revisited tabs took 0–1 ms. The test observed intermediate positions, a fixed outline and a settled row after reversing direction. The separate browse test selected Archer S10 E4. Captures confirmed the Search and episode selections. The regular 1.0.6 ZIP reopened Home with Resume and Continue Watching. Physical remote behavior and sustained frame rate remain unmeasured.

## Roku 1.0.7 playback and search

Instrumented builds on a 3830CA used the app's key and transport handlers. The playback probe muted the test player and suppressed progress writes. An episode paused at 5.07 seconds, stayed paused, resumed with OK and reached 16.45 seconds after a ten-second skip. Injected Roku transport commands paused and resumed the player. A movie with no detected audio automatically switched to a link with an active English AC-3 track. The overlay showed a timeline and the available audio and source actions. Speaker output, physical remote buttons and microphone delivery remain unverified.

The [browse test](Roku/tests/Browse.brs) held Right, verified that release stopped movement, typed a grid letter, deleted it, entered a query with simulated external keyboard events and opened the target episode from results. Closing the system keyboard restored focus. The native field and dialog both reported voice entry disabled. The [scroll test](Roku/tests/Scroll.brs) completed both tab cycles, reversals and the animation check. The installed distribution ZIP excluded the test drivers and reopened Home with Resume and Continue Watching.

## Roku 1.0.9 player and search

A Roku 3830CA reproduced repeated starts without remote input. The first two links played video while reporting no audio format and zero tracks. On the updated build a series episode and a movie selected English AC-3 on the first attempt. When a known failing link was placed first, the loading screen covered the audio check and the second link selected English AC-3. The track menu opened on that selection.

Scripted key events exercised pause, both menus, held menu navigation, timeline seeking, a 30-second jump and playback of the next episode. A three-letter query returned the intended series first. A film sharing a name with other results appeared first with poster, year, backdrop and description after failed artwork was deprioritized. The distribution ZIP reopened the linked Home screen without the test driver.

The Android TV layout was checked using local video on a temporary emulator, since removed. Roku playback probes ran muted with progress writes disabled. Speaker output, physical remote and microphone use, caption rendering, full episodes and live playback still need hardware checks.

## Roku 1.0.10 source selection and progress

The offline playback test exercised the production ranker, playback checkpoint and progress formatter. It simulated a link with no audio, a working second provider, a saved profile, new episode URLs and a change in provider order. The next episode preferred the working source. Switching away lowered its priority. Additional checks covered timeouts, preference expiry, the history limit, profile isolation, direct links, live ordering and unrelated titles. The interpreter uses test substitutes for the player, registry, network and two native digest objects.

The Apple receiver originally skipped the generated progress record because the offset key was lowercase. After the fix the actual Apple importer read the same episode at 15 minutes 30 seconds from both a new and a repaired record. The test sent no account requests. A physical 1.0.10 playback run and a live two-device sync check remain outstanding.

## TV household preview

- Installed development builds 41 and 42 in place on the same physical 2022 Apple TV 4K. Confirmed that the Stremio profile picker read the existing account on 41 and received a report of picture and sound. Verified build 42 and Top Shelf signatures, provisioning and running processes. Keep build 41 as the local rollback.
- On the Apple TV 4K simulator, checked Home, Settings, source entry, Library, Search, Entourage results, Live, Archer S10 E4, failure handling, solo playback and four-player Multiview. The remote tests opened details, returned to Home, checked quick re-entry and played a silent localhost clip with the native transport actions. The time boundary was tested at 899 and 900 seconds. The control test skips when the isolated localhost fixture is absent.
- Roku 1.0.11 passed offline checks but stalled on a 3830CA. The device log identified a call to roAppManager on the render thread. The main thread now supplies only the exit timestamp to the scene. Offline checks covered missing and future exit times, the 899 and 900 second boundary, profile parsing, bookmark preservation, source selection, resume and packaging.
- Roku 1.0.13 on that stick showed the linked owner and Add Profile. The [test driver](Roku/tests/Household.brs) moved focus right and left, selected the unlocked owner and checked the primary Home action. A device screenshot confirmed the focus ring and another showed Resume selected. Replacing the test build immediately with the regular ZIP restored the same title and focus without input. The installer fingerprint matched the regular ZIP and the device reported BlackBox 1.0.13. This checked a quick restart after an in-place update. Physical Home button re-entry and a 15-minute wait on hardware remain untested.
- Still open are a two-person handoff with a real second Stremio profile, PIN entry, remote audio track changes, manual source changes during a full episode and physical testing of the build 42 controls.

## Roku 1.0.14

- Offline tests exercised retry limits, recovery on the second response, explicit account errors, recent title order, local updates awaiting sync, episode labels and completion. The TV checks and Roku package validation passed.
- A diagnostic build on the 3830CA simulated a failed first profile read. The picker recovered automatically and displayed the linked profile and Add Profile. The first row showed season and episode numbers for shows and remaining time for shows and movies.
- Reinstalled the regular ZIP in place, checked its fingerprint and running version, and confirmed the same episode and Resume focus after a quick return. The initial failure on the original build was not captured. Android TV ordering was checked against the app logic, with a live comparison still pending.

## Roku 1.0.15

- An offline check ran the request handlers with simulated tasks. Episode lookup, source selection, library refresh, account linking and direct feed loading left the banner empty. Simulated account and feed failures displayed their error messages and retry cleared them. The TV suite and ZIP validation passed.
- Updated a 3830CA in place from 1.0.14. The installer reported success and the installed fingerprint matched the tested ZIP. The device reported BlackBox 1.0.15 running. A device screenshot showed Home with Continue Watching, episode labels and time remaining intact.
