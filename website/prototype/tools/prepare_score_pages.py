#!/usr/bin/env python3
"""Download the CC0 PDF and render original pages; measured layout drives runtime overlays."""
from pathlib import Path
import hashlib
import json
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
OUT = ROOT / 'public/assets/score/satie-gymnopedie-1'
URL = 'https://noctavepiano.com/partitions/satie-gymnopedie-1/satie-gymnopedie-1.pdf'
if not shutil.which('pdftoppm'):
    raise RuntimeError('Install Poppler to rebuild the static pages; no browser is used.')
OUT.mkdir(parents=True, exist_ok=True)
pdf = OUT / 'score.pdf'
with tempfile.TemporaryDirectory(prefix='happypianist-score-pages-') as temporary:
    downloaded = Path(temporary) / 'score.pdf'
    subprocess.run(['curl', '--fail', '--location', '--silent', '--show-error', '--retry', '2',
                    '--max-time', '90', URL, '-o', str(downloaded)], check=True)
    data = downloaded.read_bytes()
    if hashlib.sha256(data).hexdigest() != 'a8453bb11625c38279988be518ec92ab33d0b7f89c3e79a43976297d08e038dd':
        raise ValueError('The publisher PDF changed; review before replacing the pinned edition.')
    pdf.write_bytes(data)
subprocess.run(['pdftoppm', '-png', '-scale-to', '2200', str(pdf), str(OUT / 'page')], check=True)
pages = sorted(OUT.glob('page-*.png'))
if len(pages) != 2:
    raise ValueError('Unexpected score edition page count')
provenance = {'url': URL, 'license': 'CC0 1.0', 'edition': 'Noctave; Mutopia / Evin Robertson',
              'sha256': hashlib.sha256(pdf.read_bytes()).hexdigest(),
              'pages': [p.name for p in pages],
              'presentation': 'Original score pages with a runtime measure overlay from verified PDF barline regions. No per-note tracking.',
              'performanceEdition': 'Audio adds declared pedal, tempo breathing and release offsets; see scores/README.md.'}
(OUT / 'provenance.json').write_text(json.dumps(provenance, indent=2) + '\n')
print(json.dumps(provenance, indent=2))
