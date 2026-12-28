# BlackBox

BlackBox brings shows, films and live games together on Mac, iPhone, iPad, Apple TV and Roku. Bring your own video files and sources.

**[BlackBox 2.0 preview downloads](https://github.com/cashmoneymilan/BlackBox-Public/releases/tag/v2.0.0-preview.1)** · [TV setup and controls](TV.md) · [Verification and limits](VERIFICATION.md)

Pick up the next released episode, follow teams and restore a match grid. On Roku, choose two profiles to watch together without rolling back the person who is further ahead. The Mac disk image is notarized. iOS and tvOS require signing. The public Roku package uses initials. Keep your existing gallery build if you use a personal catalogue.

## Stable release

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

Run **scripts/verify-preview.sh** with Bash to exercise playback, downloads, accounts, discovery, match grids, TV handoff and picture sync. Add **--build** to compile all Apple targets without signing.

## Credits

The collaborative recommendations table is derived from MovieLens and retains its [original conditions](Streamline/Resources/Licenses/MovieLens.txt), including the restriction on commercial use. BlackBox links dynamically to [VLCKit](Streamline/Resources/Licenses/VLCKit-NOTICE.txt). Its license and the iOS dependency acknowledgements are included in this repository.

## iPhone download

The iOS 17+ IPA is unsigned. It requires your own signing and provisioning before installation. It has been built and archive-checked, but has not been run on a physical device. The source project is the easiest route for Xcode users.

