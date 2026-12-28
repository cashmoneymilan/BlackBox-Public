"""Prepare an authenticated, read-only gallery endpoint. Deploy build/gallery-service only."""
import hashlib
import json
import os
import re
import secrets
from pathlib import Path

build = Path(__file__).resolve().parents[1] / 'build'
local = build / 'gallery'
service = build / 'gallery-service'
data = json.loads((local / 'remote.json').read_text())


def require(ok):
    if not ok:
        raise SystemExit('Invalid public picture list. Check artwork, frames and cast.')


def image(url):
    return re.fullmatch(r'https://static\.tvmaze\.com/uploads/images/(medium_portrait|original_untouched)/\d+/\d+\.(jpg|png)', url)


def text(value):
    return isinstance(value, str) and 0 < len(value) <= 64 and value.isprintable()


require(set(data) == {'art', 'collections'} and len(data['art']) <= 512)
for key, photo in data['art'].items():
    require(re.fullmatch('[a-z0-9_-]{1,32}', key))
    require(set(photo) == {'url', 'label', 'frame', 'accent'} and image(photo['url']))
    require(text(photo['label']) and photo['accent'] in ('blue', 'gold', 'red', 'slate', 'teal'))
    x, y, w, h = photo['frame']
    require(all(type(v) in (float, int) and abs(v) <= 4 for v in [x,y,w,h]))
    require(x <= 0 and y <= 0 and x+w >= .99999 and y+h >= .99999)
ids, used = set(), set()
for show in data['collections']:
    require(set(show) == {'id', 'title', 'image', 'cast'} and text(show['title']))
    require(show['id'] not in ids and re.fullmatch('tt[0-9]+',show['id']) and image(show['image']))
    ids.add(show['id'])
    require(0 < len(show['cast']) <= 64)
    for person in show['cast']:
        require(set(person) == {'name','looks'} and text(person['name']) and 0 < len(person['looks']) <= 32)
        for key in person['looks']:
            require(key not in used)
            used.add(key)
require(used == set(data['art']))
os.umask(0o077)
token = local / 'reader'
if not token.exists():
    token.write_text(secrets.token_urlsafe(40))
digest = hashlib.sha256(('Bearer ' + token.read_text().strip()).encode()).hexdigest()
(service / 'api').mkdir(exist_ok=True,parents=True)
(service / 'public').mkdir(exist_ok=True)
(service / 'public' / 'index.html').write_text('<title>BlackBox</title>')
(service / 'api' / 'catalogue.mjs').write_text("""import { createHash } from 'node:crypto';
const catalogue = """ + json.dumps(data, separators=(',',':')) + """;
export default function handler(req,res) {
  res.setHeader('Cache-Control','private, no-store');
  if (req.method !== 'GET' || createHash('sha256').update(req.headers.authorization || '').digest('hex') !== '""" + digest + """') {
    return res.status(404).end();
  }
  return res.status(200).json(catalogue);
}
""")
print('Prepared',len(ids),'collections with',len(used),'public references.')

# A separate capability, never the read-only gallery token, permits syncing choices.
# The deployment receives digests only. No profile mappings or bundled artwork.
import sys
source = Path(__file__).with_name('picture-sync')
writer = local / 'picture-key'
if '--enable-sync' in sys.argv and not writer.exists():
    writer.write_text(secrets.token_urlsafe(40))
if writer.exists():
    key = writer.read_text().strip()
    index = local / 'portraits' / 'index.json'
    home = json.loads(index.read_text())
    require(len(key) >= 40 and key != token.read_text().strip())
    ids = used | set(home['choices']) | {'initial', 'tone0', 'tone1', 'tone2'}
    hashes = sorted(hashlib.sha256(k.encode()).hexdigest() for k in ids)
    auth = hashlib.sha256(('Bearer ' + key).encode()).hexdigest()
    endpoint = (source / 'endpoint.mjs').read_text()
    (service / 'store.mjs').write_text((source / 'store.mjs').read_text())
    (service / 'api' / 'pictures.mjs').write_text(endpoint.replace('PICTURE_HASHES',json.dumps(hashes)).replace('WRITER_HASH',auth))
    (service / 'package.json').write_text(json.dumps({'name':'blackbox-picture-library','type':'module','private':True,'dependencies':{'@vercel/blob':'3.0.1'}}))
    home['syncToken'] = key
    index.write_text(json.dumps(home,separators=(',',':')))
    index.chmod(0o600)
