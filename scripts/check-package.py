#!/usr/bin/env python3
"""Inspect public distributions, including the exact files that will be uploaded."""
import argparse
import re
import json
from pathlib import Path, PurePosixPath
import plistlib
import subprocess
import zipfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parent.parent


def require(condition, reason):
    if not condition:
        raise ValueError(reason)



def check_privacy(files, get):
    # Check packaged bytes including embedded frameworks and debug symbol paths.
    home = str(Path.home()).encode()
    for name in files:
        path = PurePosixPath(name)
        require(path.name.lower() not in {"starter.json", "preferences.json", "local.properties"}
                and path.suffix.lower() not in {".jks", ".keystore", ".p12", ".p8", ".key", ".sqlite", ".env"},
                "Private file in package")
        data = get(name)
        if home.startswith((b"/Users/", b"/home/")):
            require(home + b"/" not in data, "Local build path in " + name)
        require(not re.search(rb"-----BEGIN (?:EC |RSA |OPENSSH )?PRIVATE KEY-----\s+[A-Za-z0-9+/]{48,}", data),
                "Private key material in " + name)
        require(not re.search(rb"(?i)@(icloud|gmail|me|outlook|hotmail|protonmail)\.com\b", data),
                "Personal email domain in " + name)


def check_apple(files, get, target, version, build):
    check_privacy(files, get)
    bundle, identifier, notices = {
        "iOS": ("Streamline", "ca.milan.streamline", ["MovieLens.txt", "MobileVLCKit-LGPL-2.1.txt"]),
        "tvOS": ("BlackBoxTV", "ca.blackbox.player.tv", ["OFL.txt"]),
        "Mac": ("BlackBox", "ca.milan.blackbox.mac", ["MovieLens.txt", "VLCKit-LGPL-2.1.txt", "VLCKit-NOTICE.txt"]),
    }[target]
    root = "Contents/" if target == "Mac" else "Payload/" + bundle + ".app/"
    resources = root + ("Resources/" if target == "Mac" else "")
    info = plistlib.loads(get(root + "Info.plist"))
    require(info["CFBundleIdentifier"] == identifier, "Wrong bundle identifier")
    require(info["CFBundleShortVersionString"] == version and info["CFBundleVersion"] == build, "Wrong version")
    executable = root + ("MacOS/" if target == "Mac" else "") + info["CFBundleExecutable"]
    require(executable in files, "Missing executable")
    require("BlackBoxKeychainService" not in info or ".qa." not in info["BlackBoxKeychainService"], "QA vault")
    gallery = resources + "portraits/index.json"
    require(json.loads(get(gallery)) == {"art": {}, "collections": []}, "Personal gallery or connection settings")
    for notice in notices:
        require(any(f.endswith("/" + notice) for f in files), "Missing " + notice)
    for name in files:
        path = PurePosixPath(name)
        require(name.startswith(root) and ".." not in path.parts, "Unexpected path")
        require("portraits" not in path.parts or name == gallery, "Private portraits")
        require(not path.name.lower().endswith((".p8", ".p12", ".pem", ".mobileprovision", ".mkv", ".mp4", ".mov",
                                               ".db", ".sqlite", ".key", ".env", ".log")), "Private asset")
        if target != "Mac":
            require("_CodeSignature" not in path.parts, "Signing residue in unsigned package")
        if path.suffix.lower() == ".json":
            require(name in {gallery, resources + "MovieNeighbours.json"}, "Unexpected JSON in release")
    if target == "tvOS":
        shelf = plistlib.loads(get(root + "PlugIns/Shelf.appex/Info.plist"))
        require(shelf["CFBundleIdentifier"].startswith(identifier + ".") and
                shelf["CFBundleVersion"] == build and shelf["CFBundleShortVersionString"] == version, "Shelf mismatch")


def check_roku(files, get):
    check_privacy(files, get)
    listing = subprocess.check_output(["git", "ls-files", "--", "Roku/manifest", "Roku/components",
                                       "Roku/source", "Roku/fonts", "Roku/images"], cwd=ROOT, text=True)
    public = {name.removeprefix("Roku/") for name in listing.splitlines()}
    require(files == public | {"source/bslib.brs"}, "Unexpected file set in Roku ZIP")
    for name in public:
        expected, actual = (ROOT / "Roku" / name).read_bytes(), get(name)
        if name.endswith(".xml"):
            # BrighterScript formats the XML and adds its runtime import.
            tree = ET.fromstring(actual)
            runtime = tree.find("./script[@uri='pkg:/source/bslib.brs']")
            if runtime is not None:
                tree.remove(runtime)
            expected = ET.canonicalize(expected, strip_text=True)
            actual = ET.canonicalize(ET.tostring(tree), strip_text=True)
        require(expected == actual, "Public Roku resource changed: " + name)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("target", choices=["iOS", "tvOS", "Mac", "Roku", "AndroidTV"])
    parser.add_argument("package", type=Path)
    parser.add_argument("--version", default="2.0.0")
    parser.add_argument("--build", default="52")
    args = parser.parse_args()
    if args.target == "Mac":
        files = {p.relative_to(args.package).as_posix() for p in args.package.rglob("*") if p.is_file()}
        check_apple(files, lambda name: (args.package / name).read_bytes(), args.target, args.version, args.build)
    else:
        with zipfile.ZipFile(args.package) as archive:
            require(archive.testzip() is None, "Bad ZIP")
            paths = [i.filename for i in archive.infolist() if not i.is_dir()]
            require(len(paths) == len(set(paths)), "Duplicate file")
            if args.target == "AndroidTV":
                require("AndroidManifest.xml" in paths and "classes.dex" in paths, "Invalid TV APK")
                require(all(not name.startswith("assets/") or name in {
                    "assets/dexopt/baseline.prof", "assets/dexopt/baseline.profm"
                } for name in paths), "Unexpected Android asset")
                check_privacy(paths, archive.read)
            elif args.target == "Roku":
                check_roku(set(paths), archive.read)
            else:
                check_apple(set(paths), archive.read, args.target, args.version, args.build)
    print("PASS", args.target, "public package")


if __name__ == "__main__":
    main()
