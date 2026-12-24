# BlackBox

A native video player for Mac, iPhone and iPad. Bring your own files and sources.

**TV preview** — [Apple TV and Roku installation, account linking and controls](TV.md) · [Roku 1.0.10](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/roku-v1.0.10-preview) · [Apple TV preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.2) · [Mac and iOS preview](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v1.9.1-preview.1)

The preview is for testing. Roku 1.0.10 passed offline source selection and resume import checks. The last hardware check on the 3830CA used 1.0.9. A live handoff, full episodes and physical Apple TV playback still need verification. The links below point to the stable release.

[Download BlackBox for Mac](https://github.com/cashmoneymilan/BlackBox-Public/releases/latest/download/BlackBox.dmg) · [All downloads and checksums](https://github.com/cashmoneymilan/BlackBox-Public/releases/latest)

## First play

On macOS 14 or later, open the disk image and drag BlackBox to Applications. Open **Library → Downloads → Import Video** and pick a video you own. Importing copies the file to local storage. Play it, stop partway through and open it again to pick up where you left off.

To use your own streaming sources, open **Settings**. Connect your Stremio account or add a compatible source you trust. A catalog listing by itself does not provide a playable stream. Availability depends on the provider.

The app ships without a streaming subscription, source credentials, watch history or films. Online discovery, live listings, artwork and streaming use third-party services. Only use content you have permission to watch. Never post provider links or account details in issues.

## Build

Use recent Xcode and CocoaPods. Run `pod install --deployment` in the folder for your target and open its workspace.

| Platform | Folder | Workspace | Scheme |
| --- | --- | --- | --- |
| Mac | BlackBoxMac | BlackBoxMac.xcworkspace | BlackBoxMac |
| iPhone and iPad | Streamline | Streamline.xcworkspace | Streamline |

Choose your own team for device builds. Keep signing settings local. The developer-signed Mac download and a build you sign yourself have different signing identities. Keep them separate if you already have an authenticated installation.

Run `bash scripts/verify.sh` for playback, account, discovery and download behavior and `bash scripts/verify-mac-player.sh` for the Mac layout cases.

## Credits

The collaborative recommendations table is derived from MovieLens and retains its [original conditions](Streamline/Resources/Licenses/MovieLens.txt), including the restriction on commercial use. BlackBox links dynamically to [VLCKit](Streamline/Resources/Licenses/VLCKit-NOTICE.txt). Its license and the iOS dependency acknowledgements are included in this repository.

## iPhone download

The iOS 17+ IPA is unsigned. It requires your own signing and provisioning before installation. It has been built and archive-checked, but has not been run on a physical device. The source project is the easiest route for Xcode users.

