"""Add a private gallery to a verified BlackBox Roku ZIP. Never modify the public ZIP."""
import json
import re
from pathlib import Path
from zipfile import ZipFile, ZIP_DEFLATED

root = Path(__file__).resolve().parents[1] / "build"
gallery = root / "portraits"
packages = root / "tv-checks"
source = packages / "BlackBox-Roku.zip"
dest = packages / "BlackBox-Home.zip"
images = sorted(p for p in gallery.glob("*") if p.suffix in {".png", ".jpg"})
if not 1 <= len(images) <= 8:
    raise SystemExit("Place 1–8 PNG or JPEG portraits in build/portraits.")
frames_path = gallery / "frames.json"
frames = json.loads(frames_path.read_text()) if frames_path.exists() else {}
prefs_path = gallery / "preferences.json"
prefs = json.loads(prefs_path.read_text()) if prefs_path.exists() else {}
accents = prefs.get("accents", {})
home_modes = prefs.get("home", {})
if not isinstance(accents, dict) or any(a not in ("red", "gold", "blue", "slate", "teal") for a in accents.values()):
    raise SystemExit("Use a supported accent for each portrait.")
if not isinstance(home_modes, dict) or any(mode not in ("Continue", "Football", "Shows", "Pinned") for mode in home_modes.values()):
    raise SystemExit("Choose Continue, Football, Shows or Pinned for Home.")
art = {}
for path in images:
    if not re.fullmatch("[a-z0-9_-]{1,32}", path.stem) or path.is_symlink() or path.stem in art:
        raise SystemExit("Use unique, short lowercase names, digits, underscores or dashes.")
    with path.open("rb") as f:
        header = f.read(8)
    if not header.startswith((bytes.fromhex("89504e470d0a1a0a"), bytes.fromhex("ffd8ff"))):
        raise SystemExit("Use a PNG or JPEG.")
    # Position the original image under the circular mask in units of the avatar diameter.
    frame = frames.get(path.stem, [0, 0, 1, 1])
    if len(frame) != 4 or not all(type(x) in (int, float) and -4 <= x <= 4 for x in frame):
        raise SystemExit("Use [x, y, width, height] for each portrait.")
    x, y, w, h = frame
    if x > 0 or y > 0 or x + w < 1 or y + h < 1:
        raise SystemExit("Each frame must cover the avatar.")
    art[path.stem] = {"file":path.name, "frame":frame, "accent":accents.get(path.stem,"blue")}
choices = [path.stem for path in images]
seeds = gallery / "defaults.json"
defaults = json.loads(seeds.read_text()) if seeds.exists() else {}
if not isinstance(defaults, dict) or any(icon not in choices for icon in defaults.values()):
    raise SystemExit("Each optional default must name an included portrait.")
with ZipFile(source) as public, ZipFile(dest, "w", ZIP_DEFLATED) as home:
    for item in public.namelist():
        home.writestr(item, public.read(item))
    for path in images:
        home.write(path, "portraits/" + path.name)
    home.writestr("portraits/index.json", json.dumps({"choices":choices, "defaults":defaults, "art":art, "home":home_modes}))
with ZipFile(dest) as home:
    if home.testzip():
        raise SystemExit("The local ZIP did not pass verification.")
print(f"Prepared {dest.name} with {len(images)} local portraits. Keep this ZIP private.")
