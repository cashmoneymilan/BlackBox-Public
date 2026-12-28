#!/usr/bin/env python3
"""Package unsigned Apple mobile/TV apps and the public Roku channel after building."""
from pathlib import Path
import os
import shutil
import subprocess
import sys
import zipfile

root = Path(__file__).resolve().parent.parent
products = root / "build/DerivedData/Build/Products"
stage = root / "build/preview2"
stage.mkdir(exist_ok=True, parents=True)


def verify(platform, file):
    subprocess.run([sys.executable, root / "scripts/check-package.py", platform, file], check=True)


for platform, path in [("iOS", "Release-iphoneos/Streamline.app"),
                       ("tvOS", "Public-appletvos/BlackBoxTV.app")]:
    app = products / path
    archive = stage / f"BlackBox-{platform}-2.0.0-45-unsigned.ipa"
    if archive.exists():
        raise FileExistsError(archive)
    temporary = archive.with_suffix(".partial")
    with zipfile.ZipFile(temporary, "w", zipfile.ZIP_DEFLATED) as package:
        for file in sorted(app.rglob("*")):
            if file.is_symlink():
                raise ValueError("Unexpected symlink")
            if file.is_file():
                package.write(file, "Payload/" + file.relative_to(app.parent).as_posix())
    verify(platform, temporary)
    os.rename(temporary, archive)

roku = root / "build/tv-checks/BlackBox-Roku.zip"
verify("Roku", roku)
target = stage / "BlackBox-Roku-2.0.1.zip"
if target.exists():
    raise FileExistsError(target)
shutil.copyfile(roku, target)
verify("Roku", target)
