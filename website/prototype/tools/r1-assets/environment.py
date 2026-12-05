"""Download the explicitly selected CC0 environment maps from Poly Haven.
Run with Python 3.11+. Downloads are verified against the provider's MD5.
Original assets: https://polyhaven.com/a/studio_small_09,
https://polyhaven.com/a/wood_floor, https://polyhaven.com/a/beige_wall_001.
License: https://polyhaven.com/license (CC0; commercial use and redistribution).
"""
from pathlib import Path
from urllib.request import urlopen, Request
import hashlib
import json

ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / 'public/assets/environment'
OUT.mkdir(parents=True, exist_ok=True)
selected = [('studio_small_09', 'hdri', '1k', 'hdr')]
for name in ('wood_floor', 'beige_wall_001'):
    selected += [(name, channel, '1k', 'jpg') for channel in ('Diffuse', 'nor_gl', 'Rough')]
records = []
cache = {}
for name, channel, resolution, extension in selected:
    if name not in cache:
        with urlopen(Request('https://api.polyhaven.com/files/' + name, headers={'User-Agent':'HappyPianist asset build'}), timeout=30) as response:
            cache[name] = json.load(response)
    entry = cache[name][channel][resolution][extension]
    target = OUT / entry['url'].rsplit('/',1)[-1]
    if not target.exists() or hashlib.md5(target.read_bytes()).hexdigest() != entry['md5']:
        with urlopen(Request(entry['url'], headers={'User-Agent':'HappyPianist asset build'}), timeout=60) as response:
            data = response.read()
        if len(data) != entry['size'] or hashlib.md5(data).hexdigest() != entry['md5']:
            raise ValueError('Provider size / checksum mismatch for ' + target.name)
        target.write_bytes(data)
    data = target.read_bytes()
    records.append({'file':target.name, 'source':entry['url'], 'page':'https://polyhaven.com/a/'+name, 'license':'CC0-1.0', 'bytes':len(data), 'sha256':hashlib.sha256(data).hexdigest()})
    print(target.name, len(data))
(OUT / 'sources.json').write_text(json.dumps(records, indent=2)+'\n')
