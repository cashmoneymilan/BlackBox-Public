"""Package the optional TV navigation test after verify-tv.sh. Never publish this ZIP."""
import argparse
from pathlib import Path
from zipfile import ZIP_DEFLATED, ZipFile

parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument("--scroll", action="store_true", help="Measure Home scrolling and verify focus restoration")
args = parser.parse_args()
root = Path(__file__).resolve().parents[1]
artifacts = root / "build/tv-checks"
driver = "Scroll" if args.scroll else "Browse"
probe = (root / f"Roku/tests/{driver}.brs").read_bytes()
test_zip = artifacts / f"BlackBox-{driver}Check.zip"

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
