# BlackBox TV · Retro

The reference is the [shipping Android TV app, 1.5.4](https://github.com/cashmoneymilan/blackbox-tv/releases/tag/v1.5.4). The reference captures are local development evidence and contain no source assets for distribution.

| Reference from the running app | Decision for Roku and Apple TV |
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
