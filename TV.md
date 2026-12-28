# BlackBox TV preview

Use a test profile you control. No streaming subscription, match feed or title is bundled. You can browse some catalogues without a source. Playback requires an authorized direct video stream that your TV can decode. Web-only players in the Mac and phone Live tabs won't open on these TV players.

[Roku 1.0.17 preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/roku-v1.0.17-preview) · [Preview 3 for Mac, iPhone, iPad and Apple TV](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.3)

## Install

- **Apple TV** — Open [BlackBoxTV.xcodeproj](AppleTV/BlackBoxTV.xcodeproj) in Xcode. Select your team for the app and the Shelf extension, use your own matching bundle identifiers, pair the Apple TV and run the BlackBoxTV scheme. The download is an unsigned arm64 tvOS 17+ IPA. It needs device provisioning and signing, including the nested extension. The iPhone and iPad IPA is a separate iOS 17+ build.
- **Roku** — Follow [Roku developer setup](https://developer.roku.com/dev/docs/developer-setup). Check the Developer Application Installer before uploading the ZIP. Stop if another developer app is installed. Roku has a single developer slot. Use the password only on the local installer. Upload the ZIP intact. Installation and first launch were verified on a 3830CA. On Home, press Up and choose the gear to connect a source. Updating BlackBox in place retains the selected profile.
- **Mac** — The DMG uses the same Developer ID requirement as the previous public release. Anyone using a separate development-signed installation should keep it separate. This release doesn't migrate between signing identities.
- **Android TV** — The [existing Android TV release](https://github.com/cashmoneymilan/blackbox-tv/releases/tag/v1.5.4) is unchanged.

### Roku 1.0.18 preview build

**Trying another source.** For episodes and movies, BlackBox remembers your place and retries the previous source once if a manual alternative fails before establishing playback. The previous source keeps its ranking until the alternative passes the playback check. Open **Streams** to see the failure category and a numeric code when Roku supplies one. A listed link may still fail on your device.

**Watch Together** is for two people watching on one Roku. Highlight the first person, press Down, then choose **Watch Together**. Highlight the second viewer and press OK. Enter any required profile PINs on the TV. Back cancels selection. Both portraits appear when the session starts.

The first viewer supplies Home, playback settings, resume position and Watchlist. Movie and episode progress goes to each viewer separately. The 2.0 branch compares shared checkpoints separately for each viewer. A later season, episode or position on a linked profile keeps its place when you rewatch together. Solo replays still work. A personal feed shares progress only when both profiles have the same feed address. Live channels have no episode progress. **Settings → Switch profile** ends the shared session. Quick return applies only to solo viewing.

**Settings → Home** cycles through Continue, Football, Shows and Pinned. Football puts pinned football channels first, including NFL. Shows leads with saved series or recent shows. If the selected row is empty the next available row appears. The picture sets the accent on the profile, selected tab and player timeline.

### Profile pictures

On **Who’s watching?**, highlight an unlocked viewer and press **✱**. In a gallery build, browse **For you** or press Down for **Browse by title**. Open a title, choose a character and preview their looks. The last tile opens the four initial styles. Press **OK** to save or **Back** to cancel. The picture follows the viewer ID even after a rename. In private sync builds, linked viewers share their picture with Apple TV. Unlinked profiles stay on the device. Use **Settings → Switch profile** to return to the picker.

The public ZIP offers four initial styles. To add local artwork you have permission to use, put one to eight square `.jpg` or `.png` pictures with short lowercase filenames in `build/portraits/`. Run `bash scripts/verify-tv.sh` followed by `python3 scripts/roku-portraits.py`. For every personal update install `build/tv-checks/BlackBox-Home.zip` and keep it private. The script leaves the public `BlackBox-Roku.zip` untouched.

In the 1.0.18 build, the optional local `build/portraits/preferences.json` supports an `accents` object mapping portrait filenames without extensions to blue, red, gold, teal or slate, and a `home` object mapping profile display names to the initial Home choice. A viewer’s saved Home choice takes precedence.

On Apple TV, hold Select on an unlocked viewer or use **Settings → Change Picture**. On iPhone, iPad and Mac use the picture option in account settings. The gallery appears when local artwork is configured.

#### Private gallery builds

Keep the private directory outside source control. The Apple projects use the empty index under `scripts/portraits` by default. For a private build, set `BB_GALLERY_DIR` to the absolute path of `build/gallery` in the checked-in projects. For Roku, the packaging script prefers `build/gallery/portraits/index.json` over the flat portrait pack. Home preferences and seeded viewer names stay in the private Roku package.

The private index contains `choices` (stable artwork keys), `art` (each key has a local file, label, accent and a frame in avatar diameters), and `collections` (IMDb ID, title, cover, and cast with a name and ordered look keys). Place the image files beside the index. Optional `feed` and `access` fields point to the HTTPS catalogue and its read token. Keep these builds private.

For additions, review the full-size picture and a small circular preview. Append unique look keys to the same character or create a title in the cumulative `build/gallery/remote.json` file. Use `url` and `image` for public TVmaze picture and cover references in place of local filenames. Run `scripts/picture-feed.py` with Python to validate the allowed fields, URLs and crops, then deploy only the generated `build/gallery-service` directory. The reader key stays outside the deploy directory. Clients merge additions on launch and preserve bundled IDs. Future online pictures can require a connection. Keep viewer names, play history, credentials and local files out of the remote catalogue.

#### Picture sync

Roku 1.0.20 and later and Apple TV build 44 refresh on opening the profile picker and about every 30 seconds while it is visible. On Roku only unlocked, linked profiles participate. Roku supplies the initial pictures when the store is empty. Apple TV can change a picture from the profile picker or Settings. The phone, tablet and Mac targets use the signed-in account. Resetting a portrait restores the native placeholder on Apple. An offline change stays queued. If another device already committed a newer revision, that version wins.

The optional sync service uses a dedicated private Vercel Blob store connected to the production catalogue project with OIDC. The deployment script’s `--enable-sync` option creates the local picture key and includes it in the private index. Preserve this key across updates. It scopes the opaque viewer IDs and is separate from the read-only catalogue key. Publish only the generated service folder. Never distribute the home builds or the index containing those keys. The server accepts only a derived viewer ID, an allowed picture key and the previous revision. It checks the storage version on writes. Use the isolated QA viewer for live tests.

## Artwork

Cards try alternative images when the first URL fails. If a public film or series still has no usable picture, BlackBox can send its IMDb title ID to IMDb's suggestion service. It only accepts artwork for the same ID. This lookup excludes account credentials, viewing progress, search text and private feed URLs. The image hosts receive ordinary network requests. A title stays visible if a poster is unavailable. Roku keeps a small cache in memory and clears it on viewer changes.

## First play

In preview 3, choose **My Profile**, then **Settings → Link Stremio**. Open [Stremio Link](https://link.stremio.com/) on your phone and enter the TV code. Link each TV once to the same account. Earlier previews may still use local profiles.

Choose your Stremio profile or **Add Profile**. Creating a profile changes the linked Stremio account. Each person uses the household add-ons with their own Stremio library and watch progress. A profile PIN stays on the TV during entry. Change viewers with **Settings → Switch Profile**. A quick return within 15 minutes can reopen the last profile. A fresh launch after that interval asks again. Roku relies on the last exit time reported by the device. When the time is unavailable or the profile requires a PIN on a fresh launch, choose the viewer again.

Roku automatically retries a temporary profile loading failure twice. Continue Watching shows up to 12 titles, most recently updated first, with one card per series. Check the season, episode and time left on a card before pressing Resume. After an episode finishes, a card can change from **Watched** to **Up next** when episode information arrives.

On Apple TV press Up when the transport bar is visible to reach the 10-second skips, restart and fit/fill. Next Episode appears when another episode exists. The source menu appears for titles with multiple direct links. AVKit handles audio and caption options supplied by the stream.

Choose Search and find a movie or show. On Apple TV choose a season and episode. On Roku select the series, move down to seasons and then to episodes. Use Left and Right within a row or Rewind and Fast Forward to move between seasons. Back returns to the selected show. Direct series feeds show each episode as its own card. Availability, formats and language choices depend on the stream and device.

Apple TV also accepts a compatible HTTPS add-on manifest in Settings. On either TV you can connect an HTTPS JSON feed. Use unique stable string IDs, including across feeds. Replace the reserved example URLs with your own authorized media.

```json
{
  "items": [
    {"id":"match-1","type":"live","title":"Pitch 1","url":"https://example.invalid/field.m3u8"},
    {"id":"film-1","type":"movie","title":"Match review","url":"https://example.invalid/review.mp4"},
    {"id":"show-1-4","type":"series","series":"Weekend","season":1,"episode":4,"title":"Fourth round","url":"https://example.invalid/round.mp4"}
  ]
}
```

Optional fields include `poster` and `description`. Use HTTPS for artwork and media. If the video address has no file extension, set `format` to `hls`, `dash`, `mkv` or `mp4` for Roku. For a linked account, BlackBox combines eligible direct links from connected providers. It tries up to four automatically. The Streams menu offers up to 24 choices. Each attempt has a 15-second startup limit. Keep private URLs out of source control and screenshots.

## Match day

**Apple TV** — Pin two to four direct channels from their detail screens. Select Multiview in Live. Move focus to hand off sound. Select to enlarge one game, then press Back to restore the grid. Play or Pause controls the focused player. The Top Shelf opens Home, Live or Library without putting personal titles on the system screen.

**Roku** — Press Options (*) on live channels to pin them. During playback press Down, move between pins, then press OK to switch or Back to cancel. One stream plays at a time. Options also saves regular titles. For You uses local viewing history. Press Instant Replay on a recommendation to hide it. Hold an arrow to move through a row or tab bar.

### Continue Watching in the 2.0 branch

On Roku highlight a Continue Watching card and press **✱** for Start Over, Choose Episode, Mark as Watched, Remove or Watchlist. On Apple devices use the card’s context menu. Removing a card on one device preserves progress. Resuming the title brings it back. A confirmed finale leaves the row.

### Roku player

Press **Play/Pause** at any time during playback. With the controls hidden, **OK** also toggles playback. Press **Up** to see the controls. Move left or right along the buttons and press **OK** to choose an action.

- **Streams** opens the source list. **Options (✱)** opens it directly. Switching sources keeps your position in a movie or episode.
- **Audio & Subtitles** starts with captions off on every stream, including source changes and new episodes. Choose the Roku setting or an available subtitle track for this stream only. Your system setting stays unchanged. If the text is part of the video image, try **Streams**.
- **Skip Intro** waits for OK. Press Down or Back to dismiss the button without leaving the episode. You can also select it beside Pause while the controls are visible. For supported linked episodes BlackBox asks [TheIntroDB](https://theintrodb.org/) for opening and credits times using the public IMDb series ID, season, episode and runtime. The request excludes your account and stream URL. If the opening time is missing, **Skip Intro · 85s** offers a manual jump during the first four minutes of episodes longer than ten minutes.
- **Up Next** shows the upcoming episode when credits start, or near the end if timing is unavailable. Choose **Play Now**, or press Right and OK for **Cancel**. Back also cancels for the rest of this episode. Pausing freezes the ten-second countdown. If playback ends first, the next episode starts unless cancelled. Turn off **Auto next episode** to wait for confirmation at the end. **Next Episode** remains available in the player.

Each viewer can change **Skip Intro button** and **Auto next episode** independently in **Settings** on this Roku.

For movies and episodes, press **Up** from the buttons to focus the timeline. **Left / Right** skips ten seconds on the timeline or with controls hidden. Press **Up** again to choose the round skip buttons. **Rewind** goes back ten seconds and **Fast Forward** jumps ahead thirty. **Down** returns to the timeline and buttons. **Back** closes a menu, hides controls during playback or exits the player.

BlackBox keeps the loading screen up while checking for playable audio on a movie or episode. If Roku reports no usable audio, BlackBox tries another track when available, then another source during automatic startup. It cannot detect silence inside a valid track or a muted TV.

### Choosing a source for the next episode

For linked movies and shows, BlackBox uses the first 15-second checkpoint with advancing playback and an active audio track to remember a working source. When you return to that movie or start another episode of the series, it looks for a similar release from the same provider among fresh links. The audio check still runs. Use **✱** to switch manually, including when a recognised track sounds silent.

A successful match gets priority for up to 30 days. A source replaced after successful playback of an alternative moves down for a day, as do links with no playable audio. Other playback failures move down for 30 minutes. A later successful selection replaces the prior preference. Each profile keeps at most 12 recent outcomes on that Roku. The records contain short identifiers, an outcome and an expiration time. They exclude media links, filenames and credentials. Live TV and direct feeds keep their existing order.

### Roku search and voice

Exact titles and title prefixes rank ahead of matches later in a title. Check the year and type to distinguish titles with the same name. If a poster fails to load, the card tries the backdrop and keeps the title visible.

Use the six-column keyboard. Hold an arrow to move through letters, then release it to stop. Press **Play** to jump to results or **Options (✱)** on the grid to open the system keyboard. The search field also accepts external keyboard input.

BlackBox handles Roku playback commands including pause, resume and seek. Search dictation depends on Roku enabling voice entry. The test stick reported dictation disabled on both the inline field and the system keyboard. A microphone test is still pending.

## Storage and limits

The Apple TV app uses Keychain for connections and local preferences for playback state. The Roku app uses its registry. Disconnecting the owner's profile signs this TV out of Stremio. With a linked Stremio account, Roku reads the library and resume positions on profile load and **Settings → Refresh**. Linked movies and episodes send progress periodically during playback and on pause or exit when a duration is available. Roku pins, direct feeds and source preferences stay on the device. A new progress write corrects the field names on the updated record. Keep a backup of your own library. Cross-device sync, login persistence, live recovery, subtitles, 4K HDR and real remotes need hardware checks.

The Swift tests and Roku catalogue tests run with `bash scripts/verify-tv.sh`. The script installs pinned build tools under the ignored build directory when needed. It creates the ZIP under `build/tv-checks`. The off-device BrightScript interpreter covers catalogue and progress logic. The optional [navigation test](Roku/tests/Browse.brs), packaged by the [debug packager](scripts/roku-browse-check.py), runs on a Roku in a separate test build and is excluded from the regular ZIP. It exercises navigation without playing media. XcodeGen can regenerate the Apple TV project from [project.yml](AppleTV/project.yml).

Use `python3 scripts/roku-browse-check.py --scroll` after verification to package the optional [scrolling test](Roku/tests/Scroll.brs). This test needs at least 18 discovery titles in each Home row it exercises. It checks focus, timing, poster reuse, tab cycling, direction changes and the final selection. It does not start playback. Restore the regular ZIP after testing.

The optional [household test](Roku/tests/Household.brs) uses the same packager with the `--profiles` option. Run it on a test TV with one linked, unlocked owner. It selects that viewer after 12 seconds, checks the primary Home action and leaves playback stopped. Reinstall the regular ZIP promptly to check profile restoration. Keep diagnostic packages off the release page.

The optional [device playback check](scripts/roku-playback-check.py) uses the public ZIP and one temporary private LAN address for a silent 40-second H.264/AAC clip. It replaces the picker with a test viewer and disables persistence. The script never installs anything. Install only on a free test device, observe the test log for playback, pause, manual skip, cancellation and next episode, then restore the exact regular ZIP. Never publish the test package.
