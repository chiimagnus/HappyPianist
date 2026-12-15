#!/usr/bin/env python3
"""Regenerate the bundled canonical name map from the pinned official metadata."""
import argparse
import hashlib
import json
from pathlib import Path

SMUFL_SHA = '1d05352599a20983d1c901635dc75d76f063c0987a7bee65f145325fc3e0d29f'
BRAVURA_SHA = '5c18a034a857c69be2720fe0cab655a17df934556b51925690789d5530c9881c'

def load(path, digest):
    data = path.read_bytes()
    if hashlib.sha256(data).hexdigest() != digest:
        raise ValueError(f'Pinned upstream bytes differ: {path}')
    return json.loads(data)

def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--smufl-glyphnames', type=Path, required=True)
    parser.add_argument('--bravura-metadata', type=Path, required=True)
    parser.add_argument('--output', type=Path, required=True)
    args = parser.parse_args()
    standard = load(args.smufl_glyphnames, SMUFL_SHA)
    font = load(args.bravura_metadata, BRAVURA_SHA)
    if len(standard) != 2932 or font['fontName'] != 'Bravura' or font['fontVersion'] != 1.392:
        raise ValueError('Unexpected SMuFL 1.4 / Bravura 1.392 metadata')
    # The standard wins the one collision: caesuraSingleStroke has both an old
    # optional F42C mapping and its standard E4D7 glyph in this same font.
    names = font['optionalGlyphs'] | standard
    mapping = {name: int(item['codepoint'].removeprefix('U+'), 16) for name, item in names.items()}
    if len(mapping) != 3449 or any(not (0xE000 <= codepoint <= 0xF8FF) for codepoint in mapping.values()):
        raise ValueError('Unexpected pinned name or private-use range')
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(json.dumps(mapping, indent=2, sort_keys=True) + '\n', encoding='utf-8')
    print(f'{len(mapping)} canonical names written to {args.output}')

if __name__ == '__main__':
    main()
