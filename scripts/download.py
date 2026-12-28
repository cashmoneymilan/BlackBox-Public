"""Download a pinned release for a person or agent. Never install or sign it."""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import tempfile

BASE = "https://github.com/cashmoneymilan/"
PREVIEW = "BlackBox-Public/releases/download/v2.0.0-preview.1/"
ASSETS = {
    "mac": (PREVIEW + "BlackBox-Mac-2.0.0-45.dmg", "d5f86c1a76817486ce78bf9727e669a29a9d63886ba55c9b460f8c45a4754763"),
    "mac-stable": ("BlackBox-Public/releases/download/v1.9.0/BlackBox.dmg", "0ceee2727c6fec5461769dc287cd851181d2b799cec9aee962caaf94ff79a7e1"),
    "android-tv": ("blackbox-tv/releases/download/v1.5.4/BlackBox-TV.apk", "17254311fb31792daed022601e370ccd6130c82a67ba959bd411f0571b486ed3"),
    "roku": (PREVIEW + "BlackBox-Roku-2.0.1.zip", "c76eee05a502bcaf31275bbce9fbbb3ec6199eefe125fd5a84bce03351c458f8"),
    "ios": (PREVIEW + "BlackBox-iOS-2.0.0-45-unsigned.ipa", "7b1700af3ef1d9f0d803a1e1df936c01e6cbe8fe454792407c19ab5def636756"),
    "tvos": (PREVIEW + "BlackBox-tvOS-2.0.0-45-unsigned.ipa", "61d8e1c4b09e63ab8068dc3ea2edc930647f23b4b2a420c652959b8eee4b4708"),
}


def verify(file, expected):
    digest = hashlib.sha256()
    with file.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1024 * 1024), b""):
            digest.update(chunk)
    if digest.hexdigest() != expected:
        raise SystemExit(f"Checksum mismatch for {file.name}. Do not install. Existing files were left alone.")


def download(target, folder):
    asset, expected = ASSETS[target]
    folder.mkdir(parents=True, exist_ok=True)
    dest = folder / Path(asset).name
    if dest.is_symlink():
        raise SystemExit("Choose a folder without a symlink at the download path.")
    if not dest.exists():
        with tempfile.TemporaryDirectory(dir=folder) as tmp:
            tmpfile = Path(tmp) / dest.name
            subprocess.run(["curl", "--disable", "--fail", "--location", "--proto", "=https",
                            "--retry", "2", "--max-time", "300", "--output", str(tmpfile), BASE + asset], check=True)
            verify(tmpfile, expected)
            with tmpfile.open("rb") as src, dest.open("xb") as out:
                shutil.copyfileobj(src, out)
    verify(dest, expected)
    print(f"SHA-256 verified: {dest}")
    print("Unsigned. Requires Apple signing and provisioning." if target in ("ios", "tvos")
          else "Downloaded only. Follow the device instructions in SETUP.md.")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("target", choices=ASSETS)
    parser.add_argument("--output", type=Path, default=Path.home() / "Downloads")
    args = parser.parse_args()
    download(args.target, args.output)
