#!/usr/bin/env python3
"""Fetch pinned, attributed piano recordings and the CC0 score; build browser audio.
Run from any directory: python3 tools/prepare_assets.py
Requires curl and ffmpeg. This script never changes the original native app assets.
"""
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path
from urllib.parse import quote
import hashlib
import json
import re
import shutil
import subprocess
import tempfile
import zipfile

ROOT = Path(__file__).resolve().parents[1]
BANK = ROOT / 'public/assets/audio/salamander'
SCORES = ROOT / 'scores'
REVISION = '3382bf9496bba2486f5ab0de55a264d1dfc38404'
UPSTREAM = f'https://raw.githubusercontent.com/sfzinstruments/SalamanderGrandPiano/{REVISION}'
LAYERS = [(2, 31), (7, 54), (11, 85), (15, 117)]
SCORE_URL = 'https://noctavepiano.com/partitions/satie-gymnopedie-1/satie-gymnopedie-1.mxl'
SCORE_XML_SHA256 = 'd589f95df335932a9e2db54d7ca9cd68110c60beaaa4a55aa23b0745bd6a6f60'


def fetch(url, destination):
    destination.parent.mkdir(parents=True, exist_ok=True)
    subprocess.run(['curl', '--fail', '--location', '--silent', '--show-error',
                    '--retry', '2', '--max-time', '90', url, '-o', str(destination)], check=True)


def main():
    if not shutil.which('ffmpeg'):
        raise SystemExit('ffmpeg is required to prepare the licensed sample bank.')
    BANK.mkdir(parents=True, exist_ok=True)
    SCORES.mkdir(parents=True, exist_ok=True)
    fetch(f'{UPSTREAM}/LICENSE', BANK / 'LICENSE-CC-BY-3.0.txt')
    fetch(f'{UPSTREAM}/README.md', BANK / 'UPSTREAM-README.md')
    manifest_path = BANK / 'manifest.json'
    previous = json.loads(manifest_path.read_text())['samples'] if manifest_path.exists() else []
    expected_hashes = {sample['file']: sample['sha256'] for sample in previous}
    with tempfile.TemporaryDirectory(prefix='happypianist-r1-assets-') as temporary:
        temp = Path(temporary)
        archive_path = temp / 'score.mxl'
        fetch(SCORE_URL, archive_path)
        with zipfile.ZipFile(archive_path) as archive:
            names = [n for n in archive.namelist() if n.endswith(('.musicxml', '.xml')) and not n.startswith('META-INF/')]
            if len(names) != 1:
                raise ValueError(f'Expected one score document, got {names}')
            score_bytes = archive.read(names[0])
        if hashlib.sha256(score_bytes).hexdigest() != SCORE_XML_SHA256:
            raise ValueError('The publisher score changed; review the edition before replacing the pinned source.')
        (SCORES / 'satie-gymnopedie-1.original.mxl').write_bytes(archive_path.read_bytes())
        (SCORES / 'satie-gymnopedie-1.original.musicxml').write_bytes(score_bytes)
        tuning_path = temp / 'tune.txt'
        fetch(f'{UPSTREAM}/Data/tune_ret.txt', tuning_path)
        tuning = {int(i): int(value) for i, value in re.findall(r'\$TUNE(\d+) (-?\d+)', tuning_path.read_text())}
        offsets = {}
        for layer, _ in LAYERS:
            path = temp / f'velocity-{layer}.txt'
            fetch(f'{UPSTREAM}/Data/vel_{layer:02d}.txt', path)
            offsets[layer] = {int(i): int(value) for i, value in re.findall(r'\$OFF(\d+) (\d+)', path.read_text())}
        tasks = []
        for index, midi in enumerate(range(21, 109, 3), 1):
            name = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'][midi % 12]
            name += str(midi // 12 - 1)
            for layer, velocity in LAYERS:
                tasks.append((index, midi, name, layer, velocity))

        def prepare(task):
            index, midi, name, layer, velocity = task
            source_name = f'{name}v{layer}.flac'
            destination = BANK / f'{midi}-v{layer}.m4a'
            source_url = f'{UPSTREAM}/Samples/{quote(source_name)}'
            verified = destination.exists() and expected_hashes.get(destination.name) == hashlib.sha256(destination.read_bytes()).hexdigest()
            if not verified:
                source = temp / source_name
                fetch(source_url, source)
                if source.read_bytes()[:4] != b'fLaC':
                    raise ValueError(f'Expected a real FLAC recording: {source_name}')
                # Upstream onset offsets are in 48 kHz samples; preserve stereo and recorded dynamics.
                offset = offsets[layer][index] / 48000
                subprocess.run(['ffmpeg', '-v', 'error', '-y', '-ss', str(offset), '-i', str(source),
                                '-t', '12', '-af', 'afade=t=out:st=11.7:d=0.3',
                                '-c:a', 'aac', '-b:a', '256k', '-ar', '48000',
                                '-movflags', '+faststart', str(temp / destination.name)], check=True)
                (temp / destination.name).replace(destination)
            return {'midi': midi, 'layer': layer, 'velocity': velocity,
                    'file': destination.name, 'tuneCents': tuning[index],
                    'sha256': hashlib.sha256(destination.read_bytes()).hexdigest(),
                    'source': source_url, 'onsetTrimSamples': offsets[layer][index]}
        with ThreadPoolExecutor(max_workers=6) as pool:
            samples = list(pool.map(prepare, tasks))
    manifest = {'name': 'Salamander Grand Piano V3', 'author': 'Alexander Holm',
                'license': 'CC BY 3.0', 'licenseURL': 'https://creativecommons.org/licenses/by/3.0/',
                'sourceRevision': REVISION, 'sampleRate': 48000, 'channels': 2,
                'changes': 'Four velocity layers; upstream onset trim; retuning cents in playback; stereo AAC 256 kb/s; at most 12 s with 0.3 s fade. No normalization.',
                'samples': samples}
    temporary_manifest = BANK / 'manifest.pending.json'
    temporary_manifest.write_text(json.dumps(manifest, indent=2) + '\n')
    temporary_manifest.replace(manifest_path)
    print(json.dumps({'samples': len(samples), 'bytes': sum((BANK / s['file']).stat().st_size for s in samples),
                      'scoreSHA256': hashlib.sha256(score_bytes).hexdigest()}, indent=2))


if __name__ == '__main__':
    main()
