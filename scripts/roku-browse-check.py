"""Package the optional TV navigation test after verify-tv.sh. Never publish this ZIP."""
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

root = Path(__file__).resolve().parents[1]
artifacts = root / "build/tv-checks"
probe = (root / "Roku/tests/Browse.brs").read_bytes()
test_zip = artifacts / "BlackBox-BrowseCheck.zip"

with ZipFile(artifacts / "BlackBox-Roku.zip") as package, ZipFile(test_zip, "w", ZIP_DEFLATED) as result:
    for path in package.namelist():
        contents = package.read(path)
        if path == "components/MainScene.brs":
            setup, separator, rest = contents.partition(b"loadProfile(index)\n")
            if not separator:
                raise RuntimeError("Cannot inject the navigation driver into this version.")
            contents = setup + separator + b"    startCheck()\n" + rest + b"\n" + probe
        result.writestr(path, contents)
print("Navigation test only. Restore the regular package after inspection.", test_zip)
