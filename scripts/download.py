"""Download a pinned release for a person or agent. Never install or sign it."""
import argparse
import hashlib
from pathlib import Path
import shutil
import subprocess
import tempfile

BASE = "https://github.com/cashmoneymilan/"
PREVIEW = "BlackBox-Public/releases/download/v2.0.0-preview.2/"
ASSETS = {
    "mac": (PREVIEW + "BlackBox-Mac-2.0.0-52.dmg", "8e12f24066df14b9abf4be31e7656781a01a4e72536a8ffef80b7ca72264f98b"),
    "android-tv": ("BlackBox-Public/releases/download/v2.0.0-preview.2/BlackBox-TV-2.0.0-preview.1.apk", "03f27166cfd52d3a127e92767786223de5deb8cd34131a51e999dcb64fde5072"),
    "roku": (PREVIEW + "BlackBox-Roku-2.0.2.zip", "3cf275ed783d62864a3a71ccca11b5bbe8c6f7b85ff12282fd2c4a49b785120e"),
    "ios": (PREVIEW + "BlackBox-iOS-2.0.0-52-unsigned.ipa", "a9502b3e624e163dc367aa364caac64ca0762f805b5264336586cc7bd40353a5"),
    "tvos": (PREVIEW + "BlackBox-tvOS-2.0.0-52-unsigned.ipa", "d91365710b1c16aacd5af6495fa4d0d28ade624eddea5991664c1f89616f42ad"),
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
