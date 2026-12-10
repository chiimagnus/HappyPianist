#!/usr/bin/env python3
"""Extract measure regions from the pinned edition's actual PDF barline vectors."""
from pathlib import Path
import argparse
import base64
import hashlib
import json
import re
import shutil
import struct
import subprocess
import tempfile
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
ASSETS = ROOT / 'public/assets/score/satie-gymnopedie-1'
PDF = ASSETS / 'score.pdf'
XML = ROOT / 'scores/satie-gymnopedie-1.original.musicxml'
OUT = ROOT / 'src/data/satie-gymnopedie-1.layout.json'
PDF_SHA = 'a8453bb11625c38279988be518ec92ab33d0b7f89c3e79a43976297d08e038dd'
XML_SHA = 'd589f95df335932a9e2db54d7ca9cd68110c60beaaa4a55aa23b0745bd6a6f60'
SVG = '{http://www.w3.org/2000/svg}'
XHTML = '{http://www.w3.org/1999/xhtml}'
NUMBER = r'[-+]?(?:[0-9]*[.])?[0-9]+'
LINE = re.compile(r'^M\s+(' + NUMBER + r')\s+(' + NUMBER + r')\s+L\s+(' + NUMBER + r')\s+(' + NUMBER + r')\s*$')


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def barline_systems(svg_path):
    root = ET.parse(svg_path).getroot()
    width, height = map(float, root.get('viewBox').split()[2:])
    fragments = {}
    for node in root.iter():
        if node.tag != SVG + 'path' or node.get('stroke') is None:
            continue
        match = LINE.fullmatch(node.get('d', '').strip())
        if not match:
            continue
        # Cairo resolves the source PDF transform onto each stroke.
        matrix = list(map(float, re.findall(NUMBER, node.get('transform', 'matrix(1,0,0,1,0,0)'))))
        if len(matrix) != 6 or abs(matrix[1]) > 1e-9 or abs(matrix[2]) > 1e-9:
            raise ValueError('Unexpected PDF line transform; review this edition.')
        a, _, _, d, e, f = matrix
        x1, y1, x2, y2 = map(float, match.groups())
        x1, y1, x2, y2 = a*x1+e, d*y1+f, a*x2+e, d*y2+f
        stroke = float(node.get('stroke-width', '1')) * abs(a)
        # This pinned edition uses ~0.689 pt normal barlines and thinner note stems.
        if abs(x1-x2) < .01 and abs(y1-y2) > 15 and stroke > .6:
            key = (round(x1, 5), round(stroke, 6))
            fragments.setdefault(key, []).append((min(y1, y2), max(y1, y2)))

    systems = {}
    for (x, stroke), intervals in fragments.items():
        merged = []
        for top, bottom in sorted(intervals):
            if merged and top <= merged[-1][1] + .01:
                merged[-1][1] = max(merged[-1][1], bottom)
            else:
                merged.append([top, bottom])
        for top, bottom in merged:
            if bottom-top < 60:
                continue
            key = (round(top, 3), round(bottom, 3))
            systems.setdefault(key, []).append({'x': x, 'width': stroke, 'top': top, 'bottom': bottom})

    result = []
    for (top, bottom), bars in sorted(systems.items()):
        clusters = []
        for bar in sorted(bars, key=lambda b: b['x']):
            if clusters and bar['x']-clusters[-1][-1]['x'] < 4:
                clusters[-1].append(bar)
            else:
                clusters.append([bar])
        for cluster in clusters:
            if len(cluster) > 1 and (len(cluster) != 2 or min(b['width'] for b in cluster) >= 1
                                     or max(b['width'] for b in cluster) <= 2):
                raise ValueError('Unrecognized compound barline.')
        result.append({'top': top, 'bottom': bottom, 'clusters': clusters})
    return width, height, result


def build():
    if sha(PDF) != PDF_SHA or sha(XML) != XML_SHA:
        raise ValueError('The pinned PDF or MusicXML changed; review before remapping.')
    for executable in ('pdftocairo', 'pdftotext'):
        if not shutil.which(executable):
            raise RuntimeError('Poppler is required to extract the original PDF layout.')
    source = ET.parse(XML).getroot()
    original_measures = source.findall('./part/measure')
    numbers = [int(measure.get('number')) for measure in original_measures]
    if numbers != list(range(1, 48)):
        raise ValueError('Unexpected source measure identities.')
    opening_repeat = original_measures[0].find('./barline[@location="left"]/repeat')
    if opening_repeat is None or opening_repeat.get('direction') != 'forward':
        raise ValueError('The opening repeat no longer matches the verified PDF.')
    performance = json.loads((ROOT / 'src/data/satie-gymnopedie-1.json').read_text())
    if any(measure['number'] not in numbers for measure in performance['measures']):
        raise ValueError('A performed measure has no source identity.')

    pages, systems = [], []
    with tempfile.TemporaryDirectory(prefix='happypianist-score-layout-') as tmp:
        tmp = Path(tmp)
        subprocess.run(['pdftotext', '-bbox', str(PDF), str(tmp/'text.html')], check=True)
        text_pages = ET.parse(tmp/'text.html').getroot().findall('.//' + XHTML + 'page')
        if len(text_pages) != 2:
            raise ValueError('Unexpected original PDF page count.')
        for page_index, text_page in enumerate(text_pages):
            vector = tmp/f'page-{page_index+1}.svg'
            subprocess.run(['pdftocairo', '-svg', '-f', str(page_index+1), '-l', str(page_index+1),
                            str(PDF), str(vector)], check=True)
            width, height, page_systems = barline_systems(vector)
            if abs(width-float(text_page.get('width'))) > .01 or abs(height-float(text_page.get('height'))) > .01:
                raise ValueError('Vector and text page coordinate systems differ.')
            image = ASSETS/f'page-{page_index+1}.png'
            pixels = struct.unpack('>II', image.read_bytes()[16:24])
            pages.append({'image': str(image.relative_to(ROOT/'public')), 'width': width, 'height': height,
                          'pixelWidth': pixels[0], 'pixelHeight': pixels[1], 'sha256': sha(image)})
            labels = [word for word in text_page.findall(XHTML+'word')
                      if (word.text or '').isdigit() and float(word.get('xMax')) < 60]
            for row, system in enumerate(page_systems):
                if page_index == 0 and row == 0:
                    first = numbers[0]
                    label = {'text': str(first), 'basis': 'Initial source measure and the printed opening repeat.'}
                else:
                    matches = [word for word in labels if 0 < system['top']-float(word.get('yMax')) < 18]
                    if len(matches) != 1:
                        raise ValueError('A system cannot be matched to one printed measure number.')
                    word = matches[0]
                    first = int(word.text)
                    label = {'text': word.text, 'basis': 'Printed PDF system-start measure number.',
                             'bbox': [float(word.get(key)) for key in ('xMin', 'yMin', 'xMax', 'yMax')]}
                systems.append({**system, 'page': page_index, 'index': len(systems),
                                'firstMeasure': first, 'label': label})

    if [system['firstMeasure'] for system in systems] != [1, 9, 18, 27, 36, 45]:
        raise ValueError('Printed system identities changed.')
    regions, evidence = [], []
    for index, system in enumerate(systems):
        first = system['firstMeasure']
        last = systems[index+1]['firstMeasure']-1 if index+1 < len(systems) else numbers[-1]
        clusters = system['clusters']
        if index == 0:
            # The first left connector encloses the clefs/time signature before the opening repeat.
            if len(clusters) != last-first+3 or len(clusters[0]) != 1 or len(clusters[1]) != 2:
                raise ValueError('Opening-repeat prefix cannot be identified from actual barlines.')
            clusters = clusters[1:]
        if len(clusters) != last-first+2:
            raise ValueError(f'System {index+1} barline count disagrees with source measure numbers.')
        page = pages[system['page']]
        top, bottom = system['top'], system['bottom']
        evidence.append({'page': system['page'], 'index': index, 'firstMeasure': first, 'lastMeasure': last,
                         'label': system['label'], 'top': top, 'bottom': bottom,
                         'barlines': [[{'x': b['x'], 'width': b['width']} for b in cluster] for cluster in clusters]})
        for offset, (left_bars, right_bars) in enumerate(zip(clusters, clusters[1:])):
            left = max(bar['x']+bar['width']/2 for bar in left_bars)
            right = min(bar['x']-bar['width']/2 for bar in right_bars)
            if not 10 < right-left < 120:
                raise ValueError('Unexpected bar interior width.')
            regions.append({'number': first+offset, 'page': system['page'], 'system': index,
                            'x': round(left/page['width'], 9), 'y': round(top/page['height'], 9),
                            'width': round((right-left)/page['width'], 9),
                            'height': round((bottom-top)/page['height'], 9),
                            'pdfBounds': [round(v, 6) for v in (left, top, right, bottom)]})
    if [region['number'] for region in regions] != numbers:
        raise ValueError('Missing or duplicated source measure region.')
    return {'version': 1, 'pieceId': performance['id'], 'scorePDF': str(PDF.relative_to(ROOT/'public')),
            'source': {'pdfSHA256': PDF_SHA, 'originalMusicXMLSHA256': XML_SHA,
                       'method': 'Actual PDF vector barlines, checked against printed system-start numbers and MusicXML measure identities.',
                       'scope': 'Measure-level staff regions only. No estimated note coordinates or horizontal time cursor.'},
            'pages': pages, 'systems': evidence, 'measures': regions}


def review(layout, directory):
    directory.mkdir(parents=True, exist_ok=True)
    for index, page in enumerate(layout['pages']):
        png = base64.b64encode((ROOT/'public'/page['image']).read_bytes()).decode('ascii')
        elements = [f'<svg xmlns="http://www.w3.org/2000/svg" width="{page["width"]*2}" height="{page["height"]*2}" viewBox="0 0 {page["width"]} {page["height"]}">',
                    f'<image width="{page["width"]}" height="{page["height"]}" href="data:image/png;base64,{png}"/>']
        for region in layout['measures']:
            if region['page'] != index:
                continue
            x, y, right, bottom = region['pdfBounds']
            elements.append(f'<rect x="{x}" y="{y}" width="{right-x}" height="{bottom-y}" fill="#bf9a50" fill-opacity=".07" stroke="#3b6d9c" stroke-width=".7"/>')
            elements.append(f'<text x="{x+2}" y="{y+6}" fill="#24578c" font-family="sans-serif" font-size="5">{region["number"]}</text>')
        (directory/f'score-layout-page-{index+1}.svg').write_text('\n'.join(elements+['</svg>']))


if __name__ == '__main__':
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--check', action='store_true', help='Verify the saved layout without replacing it.')
    parser.add_argument('--review', type=Path, help='Write two standalone review SVGs to this directory.')
    args = parser.parse_args()
    layout = build()
    text = json.dumps(layout, indent=2, ensure_ascii=False)+'\n'
    if args.check:
        if OUT.read_text() != text:
            raise ValueError('Saved score layout is stale.')
    else:
        OUT.write_text(text)
    if args.review:
        review(layout, args.review)
    print(json.dumps({'path': str(OUT), 'sha256': sha(OUT), 'pages': len(layout['pages']),
                      'systems': len(layout['systems']), 'sourceMeasures': len(layout['measures']),
                      'checked': args.check}))
