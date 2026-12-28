# BlackBox

Watch your own movies, shows and live streams across Mac, iPhone, iPad and TV. Bring a file, a compatible source or your own configured Stremio account. **No AI agent required.** BlackBox includes no subscription or media.

## Get BlackBox

| Device | Download | What you need |
| --- | --- | --- |
| Mac | [2.0 preview · DMG](https://github.com/cashmoneymilan/BlackBox-Public/releases/download/v2.0.0-preview.2/BlackBox-Mac-2.0.0-52.dmg) | [macOS 14+](SETUP.md#mac), Intel or Apple silicon |
| Android TV / Google TV | [2.0 preview · APK](https://github.com/cashmoneymilan/BlackBox-Public/releases/download/v2.0.0-preview.2/BlackBox-TV-2.0.0-preview.1.apk) | [Sideload on TV](SETUP.md#android-tv) |
| Roku | [2.0.2 preview · ZIP](https://github.com/cashmoneymilan/BlackBox-Public/releases/download/v2.0.0-preview.2/BlackBox-Roku-2.0.2.zip) | [Developer mode and a free developer slot](SETUP.md#roku) |
| iPhone / iPad | [Build with Xcode](SETUP.md#iphone-and-ipad) · [unsigned IPA](https://github.com/cashmoneymilan/BlackBox-Public/releases/download/v2.0.0-preview.2/BlackBox-iOS-2.0.0-52-unsigned.ipa) | iOS or iPadOS 17+, Apple signing |
| Apple TV | [Build with Xcode](SETUP.md#apple-tv) · [unsigned IPA](https://github.com/cashmoneymilan/BlackBox-Public/releases/download/v2.0.0-preview.2/BlackBox-tvOS-2.0.0-52-unsigned.ipa) | tvOS 17+, app and Shelf signing |

**Quickest way to try it** — On Mac, open the DMG and drag BlackBox into Applications. Open **Library → Downloads → Import Video** and choose a video you own. Play it, stop partway through and reopen it to resume. No login needed for local playback. If you already use a development build, [check before replacing it](SETUP.md#mac).

**Already use Stremio?** Connect it in Settings. A catalogue can show posters even when no playable source is available. [First play and troubleshooting](SETUP.md#first-play)

## Using a coding agent

Paste this into your coding agent and replace the device name.

> Help me set up BlackBox on [my device]. Read https://github.com/cashmoneymilan/BlackBox-Public/blob/main/SETUP.md and follow the agent checklist. Use the published build where possible. Check the download, preserve any existing install, and walk me through first playback. I’ll handle credentials and device prompts locally.

[Preview release notes](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v2.0.0-preview.2) · [TV controls](TV.md) · [What we tested](VERIFICATION.md) · [Android TV releases](https://github.com/cashmoneymilan/blackbox-tv/releases)

This checkout includes the Apple and Roku preview source. Android TV is distributed as a signed APK, with [1.5.4 stable](https://github.com/cashmoneymilan/blackbox-tv/releases/tag/v1.5.4) still available. Check the downgrade caveat before updating. The 2.0 Apple downloads are build 52. Later development builds may look different. Public builds exclude private galleries, provider credentials and viewing history.

## Build

Use recent Xcode and CocoaPods. Run `pod install --deployment` in the folder for your target and open its workspace.

| Platform | Folder | Workspace | Scheme |
| --- | --- | --- | --- |
| Mac | BlackBoxMac | BlackBoxMac.xcworkspace | BlackBoxMac |
| iPhone and iPad | Streamline | Streamline.xcworkspace | Streamline |

Choose your own team for device builds. Keep signing settings local. The developer-signed Mac download and a build you sign yourself have different signing identities. Keep them separate if you already have an authenticated installation.

Run **scripts/verify-preview.sh** with Bash to exercise playback, downloads, accounts, discovery, match grids, TV handoff and picture sync. Add **--build** to compile all Apple targets without signing.

## Credits

The collaborative recommendations table is derived from MovieLens and retains its [original conditions](Streamline/Resources/Licenses/MovieLens.txt), including the restriction on commercial use. BlackBox links dynamically to [VLCKit](Streamline/Resources/Licenses/VLCKit-NOTICE.txt). Its license and the iOS dependency acknowledgements are included in this repository.
