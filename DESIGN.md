# BlackBox TV

## 2.0 continuity

The local [Duo](build/weekend/iPhone%20Duo-home.png), [Mac](build/weekend/mac-home.png) and [Apple TV](build/weekend/tv-Home.png) Home captures show the same hierarchy with different navigation. Keep the Duo rail clear, preserve desktop sidebar alignment and use the existing tvOS card lift. Put the next episode or remaining time on the landscape card. Put restart, episode choice, watched and remove actions in the existing platform context menu. Reserve a progress bar for actual playback and leave absent or future episodes out of the shelf.

## Mac Settings

The supplied build 49 screenshots showed the current avatar twice and split the profile actions. Keep Change Picture with the current viewer, Switch with other viewers and household actions together. Use the existing BBGroup rows and soft buttons. Keep source counts in Sources and show connection errors near their controls. At [wide sizes](build/qc/settings-wide.png) group profiles, account and sources on the left and device preferences on the right. At [narrow sizes](build/qc/settings-small.png) stack in reading order. These local reference captures stay private.

## Mobile and TV Settings

Keep the [folded Duo](build/qc/duo1-preview.png) form inside the system status rail. Match the Mac profile actions and keep source controls one tap away. The [Apple TV](build/qc/tv-preview.png) profile summary stays visible next to native list sections. Keep Roku’s remote-friendly action list with details alongside. Separate automatic episode playback from the manual skip prompt on every platform. Preserve destructive confirmation on TV disconnect. Local previews stay out of the repository.

## Matchday

Keep the [Mac](build/weekend/mac-live-8239.png) sport strip and [folded Duo](build/weekend/iPhone%20Duo-live.png) rail. Put Follow beside the sport choices, restore with the existing header actions and use the title treatment when neither poster nor team badges exist. Keep [four-way playback](build/weekend/final-grid4.png) unobstructed. The visible blue outline identifies the audio tile. Keep dates under the existing poster shelves, with source setup in the existing primary action on empty installs.

## Apple TV

For a household watching matches and continuing shows, lead with one playback action. The [tvOS Home screen](https://support.apple.com/guide/tv/welcome/tvos) showed the focused tile lifting above its row, and the stock Settings app showed one large identity on the left and system actions on the right. Both were inspected in the Apple TV 4K simulator. The [Apple TV app sidebar](https://support.apple.com/guide/tv/navigate-the-apple-tv-app-atvb59b423ba/27/tvos/27) informed the destinations. A remote test showed the sidebar retained focus, so use native top tabs and land on the title action.

Use Apple system title, body and caption roles over BlackBox charcoal, white and secondary text. Keep blue for the primary profile. Preserve 96-point margins, 32-point gaps, 404 × 227 landscape tiles and 220 × 330 discovery art on the 1080-point canvas. Fade the lower edge of full-width art into the shelf. Place captions outside the native card lift. System glass, radius, shadows, native menus and focus animations follow tvOS preferences, including Reduce Motion. No extra scaling. Retain the existing phone layouts.

Ask who is watching before showing personal titles. Give profile switching, loading, empty libraries, unavailable sources and retry a clear action. Show connected only after source and library requests succeed. Use the AVKit transport bar and keep the video unobstructed when controls hide.

## Roku · Retro

The reference is the [shipping Android TV app, 1.5.4](https://github.com/cashmoneymilan/blackbox-tv/releases/tag/v1.5.4). The reference captures are local development evidence and contain no source assets for distribution.

| Reference from the running app | Decision for Roku |
| --- | --- |
| android-start.png | The tracked BlackBox wordmark, centered Search–Home–Live–Library–Settings capsule and blue profile initial sit above the featured artwork. White means focus. Charcoal means selected. Resume and More Info stay together. |
| android-archer-detail.png | Title art, release information, synopsis and actions precede a horizontal season selector. Four episode stills fit across the screen. Focus enlarges the selected still and adds a white outline. |
| android-search.png, android-live.png | Preserve the ten genre colors, portrait discovery posters and four-column live grid. Roku uses a six-column letter and number grid beside results with Space, Delete and Clear below. Apple TV keeps system text entry. |
| android-library.png, android-settings.png | Keep saved items and progress distinct. Use the second pane in Settings to show the profile and source state. |

The FHD canvas uses #101114, #1b1d22, #262931 and #30343d with #3d8bff for the profile. Side margins are 96 pixels. Inter uses the Android app’s 450, 650 and 800 weights, distributed under the [OFL](Roku/fonts/OFL.txt). The [asset builder](scripts/TVAssets.swift) lays out the existing silver TV icon on the native launcher canvases.

Keep a full 16∶9 image on the right and fade the left and lower edges. This preserves the top of tall subjects in the original landscape artwork. Use separate 2∶3 covers in discovery. Roku holds the same wordmark during startup until the sources and first artwork settle, then fades to Home over 220 ms. The fallback deadline is 4.6 seconds.

Review on the TV at normal viewing distance. Check the top edge of the featured image, two-line truncation, caption clearance, episode focus, restoration after Back and the change from an empty to a linked library. Keep personal library captures outside the repository. See [verification](VERIFICATION.md).

On Roku, keep the outline in the selected column as the poster row slides beneath it. A one-card shift uses the existing ease-out curve for 100 ms. Prepare one adjacent card on each side of the moving row. Repeated keys retarget the row without queuing animations. Tab changes show the first viewport of each visited section and clear cached pages when the data or profile changes.

Follow the Android TV player layout on Roku. Keep the episode line, title, round skip buttons, progress and action row together over the lower gradient. Use the existing Inter type, pill shapes and focus colors. Show the active source and format alongside the buttons. Open the track menu on the selected audio track. Center the search text and show type and year under the poster. Keep focus stable as artwork arrives.

The Roku picker keeps the existing circular portraits, Inter weights and white focus outline. Down moves focus to the Watch Together pill. When choosing a partner, the first profile keeps a tinted ring and a checkmark. Both portraits remain visible in navigation. Use the existing blue and genre colours for identity, active tabs and the playback timeline. Keep focused controls white. Settings retains the two-pane arrangement from the Android TV reference, with the first viewer and any partner identified above the source state.

The Android TV PlayerScreen is the reference for episode actions. Keep Skip Intro beside Pause, then use a single white pill at the lower left when the controls fade. Reserve the lower right for the Up Next card, with an episode still, countdown, episode name and Play Now or Cancel. Keep the focused action stable while timings load. Reuse the Retro player margins, type and focus colours. Check the paused card and the playing countdown on a full HD TV.

### Picture gallery

Keep the existing profile picker. Options opens seven suggested portraits above the title shelf. Use the existing Retro profile circles, white focus rings, Inter labels and cover masks. Leave a charcoal gap inside the ring for light artwork. A title opens a compact cast row. A character opens their available looks. OK saves to the selected viewer and Back restores the last focus without changing the picture.

Show the selected character first, then one character per title with recently watched titles ahead of the remaining curated list. Use only the active or unlocked viewer’s local progress. Keep full casts and alternate looks one level deeper. Leave initials accessible. Keep the same artwork IDs when a viewer renames a profile. Bundle the starting set for instant loading and let reviewed additions arrive in the background. A missing picture falls back to the previous profile treatment. The catalogue remains read-only. A separate private endpoint stores a picture key and revision under an opaque viewer identifier. The selection follows a linked viewer across Roku and Apple builds. Offline changes are retried and stale revisions defer to the newer choice.

## Impossible handoff concept

[Knock Knock at 0m14s](https://www.youtube.com/watch?v=RC_0NzJ2mWA&t=14s) inspired the screen crossings. Keep the white fox moving across the bezels, open the phone ahead of it and pull back to reveal the wordmark. This illustrates playback continuity. Both crossings were inspected in the rendered MP4.

V2 uses the search result and selected episode to link the devices. The 11-second 1080p review export uses simulated input over app captures and a short supplied recording. Replace the legacy player shot before release.

V3 opens with matching playback on three screens. The rounded TV in the supplied clip transitions into the app icon. Studio.py renders Cycles plates and projections. StudioCut.py uses OpenCV, Pillow and NumPy with private V2 frames, search and detail captures, and the folded Duo debug overlay on black. Keep all media local. Episode labels and progress graphics are composited.

Five concept stills explore a physical CRT icon, blue LED reflections and a matching closing shot. Treat the generated screens as framing references. Use real UI captures and continuous playback footage for the film.

X review — [Pose](https://x.com/Jaytel/status/2059320775841079493) keeps the same face across changing storefronts. [Cova](https://x.com/covacut/status/2100990018391265297) opens with expressive type built around a face and textured imagery. Proposed test — keep one scene fixed while the player and surroundings change. Drop the mirrored floor, blue edge lights and repeated device portraits.

Editorial.py renders two cuts from local app captures. Match anchors on the common search poster. Archive pairs the opening question with the resume time. Both use the actual CRT mark. Inputs, footage and exports stay local.

Across.py follows the poster and series title across Mac, iPhone, Android TV, Roku and Apple TV. Use real captures and type for context. The Duo fold, labels and playback match are editorial effects. Keep the private media out of Git.

DeviceEdit.py keeps the search window inside frame at 3 seconds. Use the folded Duo simulator dimensions and omit the invented hinge. Stand and remote illustrations distinguish the TVs. The ending uses the same supplied material across devices as a visual analogy for saved progress.

DeviceEdit.py clean mode opens on search and uses sans-serif labels and an in-player progress match. Archive mode retains the original collage direction.

DeviceEdit.py polish mode uses phone Home and Search, a Mac desktop and distinct illustrated remotes. Reuse one portrait across the TV banners and crop the scene proportionally into the icon. The handoff is an editorial composite.
