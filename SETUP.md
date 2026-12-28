# Set up BlackBox

[Choose a download](README.md#get-blackbox) · [First play](#first-play) · [Agent checklist](#agent-checklist)

Choose one device. You can use the download links without cloning this repository or installing a coding assistant. For Apple mobile and TV, the source route below uses a Mac with Xcode.

## Mac

1. Download the notarized Mac preview from the device table. Open the disk image and drag BlackBox into Applications.
2. If you see a replacement prompt and previously installed from Xcode, stop. A differently signed app can lose access to existing Keychain items. Keep that installation separate.
3. Open BlackBox from Applications. For a local test choose **Library → Downloads → Import Video**. Importing copies the file, so allow space. For streaming, open Settings and sign in to Stremio or use **Add a private source** with a trusted compatible manifest.

## Android TV

This signed preview is newer than the stable updater. A direct downgrade may be blocked. Keep [1.5.4](https://github.com/cashmoneymilan/blackbox-tv/releases/tag/v1.5.4) if you need the stable version.

1. Download the [TV APK](https://github.com/cashmoneymilan/BlackBox-Public/releases/download/v2.0.0-preview.2/BlackBox-TV-2.0.0-preview.1.apk) on a computer and transfer it by USB, or use a browser on the TV. Use this APK only on Android TV or Google TV.
2. Open the APK using the TV's file manager. If prompted, allow that installer to install unknown apps for this installation, then turn that permission back off.
3. Choose **Install**, then **Open**. Configure your own sources in Settings. If an update reports a signature conflict, keep the installed app and check which distribution it came from before proceeding.

## Roku

1. Download the ZIP from the [device table](README.md#get-blackbox). Keep it zipped. Use a computer on the same network as the Roku.
2. Follow [Roku’s illustrated developer setup](https://developer.roku.com/dev/docs/developer-setup). On the remote press **Home ×3, Up ×2, Right, Left, Right, Left, Right**. Note the address shown, enable the installer, set its password and let the Roku restart.
3. Open that local address in a browser. Sign in as **rokudev** with the password you just set. **Stop if the developer slot is in use.** Installing another ZIP replaces that channel. The public ZIP uses initials and excludes personal artwork.
4. In the Developer Application Installer, upload the unchanged ZIP and install. From BlackBox Home, press Up, open the gear and select **Link Stremio** or **Connect feed**.

## iPhone and iPad

The IPA is unsigned. Opening it in Safari won't install it. For a first install, use Xcode.

1. On a Mac, [download the source](https://github.com/cashmoneymilan/BlackBox-Public/archive/refs/heads/main.zip), extract it and open Terminal in the extracted folder. Install Xcode and [CocoaPods](https://guides.cocoapods.org/using/getting-started.html) if needed.
2. Run `cd Streamline && pod install --deployment && open Streamline.xcworkspace`. Use the workspace so Xcode can find the dependencies.
3. Select the **Streamline** scheme and app target. Under **Signing & Capabilities**, choose your own team and a unique bundle identifier. Connect and trust your device, select it as the destination and press Run. Complete any development prompts on the device.
4. Go to **Library → Downloads** and tap the folder with a plus to import a video. You can also connect a source in Settings.

## Apple TV

1. Download and extract the [source](https://github.com/cashmoneymilan/BlackBox-Public/archive/refs/heads/main.zip) on your Mac. Open **AppleTV/BlackBoxTV.xcodeproj** and select the **BlackBoxTV** scheme. This target does not need CocoaPods.
2. On Apple TV, open **Settings → Remotes and Devices → Remote App and Devices**. Pair it in Xcode on the same network. Enter the displayed code locally.
3. Select your team for **BlackBoxTV** and **Shelf**. Use a unique bundle ID for the app and append `.shelf` to that ID for the extension. Select the paired Apple TV and press Run. If signing the IPA yourself, both targets need provisioning.
4. Open **Link Stremio** and complete the link on your own device, or use a compatible feed. See [TV controls](TV.md).

## First play

- **No account yet?** On Mac, iPhone or iPad try a local MP4 you own. TVs need a compatible source. Only use media you have permission to play.
- **Posters but nothing plays?** Check that your provider can play the same title and episode. A catalogue alone supplies metadata. TV playback needs a supported direct stream. A webpage that embeds a player won't work as a TV feed.
- **Checking resume?** Play for a minute, exit playback normally and reopen the title. For a second device, select the same linked profile and episode. Local files do not transfer between devices. See [verification limits](VERIFICATION.md) for cross-device testing.
- **Still stuck?** Include the device, OS, BlackBox version and exact error in a report. Remove private links, tokens, email addresses, pairing codes and viewing history.

## Agent checklist

1. Confirm the target device and OS, including whether an existing installation needs preserving. The computer running the agent may be different from the playback device.
2. Use a clean checkout of this public repo. From its root run `python3 scripts/download.py TARGET` with one of `mac`, `android-tv`, `roku`, `ios` or `tvos`. Requires Python 3.8+ and curl. On Windows use `py -3`. The helper verifies the pinned SHA-256 and saves to Downloads. Choose another directory with `--output PATH`. It never installs, signs or replaces an app. Stop on a mismatch.
3. Prefer the DMG, APK or Roku ZIP when available. For iPhone, iPad and Apple TV follow the Xcode route above unless the user already has an IPA signing workflow. Keep signing changes local. Leave account access, passwords, codes and prompts to the user. Never disable platform protections or replace another developer channel.
4. Verify first play and resume with a user-selected file or authorized stream. Report download, installation and playback separately. A successful download alone only verifies the package.
