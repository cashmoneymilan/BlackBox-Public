"""Package a disposable, muted hardware check after verify-tv.sh. Never distribute this ZIP."""
import argparse
import ipaddress
import os
import re
from pathlib import Path
from urllib.parse import urlsplit
from zipfile import ZipFile, ZIP_DEFLATED

parser=argparse.ArgumentParser(description=__doc__)
parser.add_argument("clip",help="Private LAN URL of a silent 40-second H.264/AAC MP4 with byte range support")
url=parser.parse_args().clip
parts=urlsplit(url)
if not (re.fullmatch(r"http://[0-9.]+:[0-9]+/[A-Za-z0-9_-]+\.mp4",url) and
        ipaddress.IPv4Address(parts.hostname).is_private and parts.port):
    raise SystemExit("Use a private IPv4 address, port and plain MP4 filename.")
os.chdir(Path(__file__).resolve().parents[1])
output=Path("build/tv-checks/DeviceCheck.zip")
os.umask(0o077)
with ZipFile("build/tv-checks/BlackBox-Roku.zip") as src,ZipFile(output,'w',ZIP_DEFLATED) as dst:
 for name in src.namelist():
  raw=src.read(name)
  if name=='components/MainScene.brs':
   s=raw.decode().replace('    showProfiles()\n','    startPlaybackCheck()\n',1)
   s=re.sub(r'sub persist\(\).*?end sub','sub persist()\nend sub',s,flags=re.S)
   raw=(s+'\n'+Path('Roku/tests/DevicePlayback.brs').read_text().replace('__SILENT_MOVIE__',url)).encode()
  if name=='components/Retro.brs':
   raw=raw.replace(b'sub showShelf(keepTabs=false as boolean)',b'sub showShelf(keepTabs=false as boolean)\n    if m.qaTimer<>invalid then return')
  if name=='components/Playback.brs':
   raw=raw.replace(b'm.player.enableUI=false',b'm.player.enableUI=false\n    m.player.mute=true')
  dst.writestr(name,raw)
with ZipFile(output) as package:
    if package.testzip():
        raise SystemExit("Invalid package")
print("Private playback check ready. Restore the regular package after the run.")
