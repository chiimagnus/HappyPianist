#!/usr/bin/env python3
"""Create a declared performance edition; the Swift core remains the only interpreter."""
from copy import deepcopy
from fractions import Fraction
from pathlib import Path
import hashlib
import json
import xml.etree.ElementTree as ET

REPO = Path(__file__).resolve().parents[2]
ORIGINAL = (Path('Packages/HappyPianistCore/Sources/HappyPianistTestFixtures/Resources/Fixtures')
            / 'NotationFidelity/ReferenceScores/satie-gymnopedie-1.original.musicxml')
SOURCE = REPO / ORIGINAL
OUTPUT = REPO / 'Resources/Music/satie-gymnopedie-1/satie-gymnopedie-1.performance.musicxml'
DIVISIONS = 480
# Gentle phrase breathing is editorial, not a claim about Satie's tempo markings.
TEMPOS = {8: 70, 9: 72, 12: 68, 13: 72, 20: 68, 21: 72,
          31: 68, 32: 72, 38: 66, 39: 62, 40: 72, 46: 64, 47: 58}
# The source wedges omit destination dynamics. Declare quiet editorial targets so
# the native resolver can realize them rather than guessing or dropping the curves.
DYNAMIC_TARGETS = {7: 'p', 9: 'pp', 15: 'p', 19: 'pp', 24: 'p', 26: 'pp',
                   28: 'p', 30: 'pp', 33: 'p', 38: 'pp', 41: 'p', 47: 'pp'}


def written_facts(root):
    result = []
    for part in root.findall('part'):
        divisions = 1
        for measure in part.findall('measure'):
            if measure.find('attributes/divisions') is not None:
                divisions = int(measure.findtext('attributes/divisions'))
            for child in measure:
                if child.tag not in ('note', 'backup', 'forward'):
                    continue
                pitch = child.find('pitch')
                result.append((part.get('id'), measure.get('number'), child.tag,
                    None if pitch is None else tuple((x.tag, x.text) for x in pitch),
                    Fraction(child.findtext('duration', '0')) / divisions,
                    child.findtext('voice'), child.findtext('staff'),
                    child.find('chord') is not None, child.find('rest') is not None,
                    tuple(x.get('type') for x in child.findall('tie')),
                    tuple(tuple(sorted(x.attrib.items())) for x in child.findall('notations/slur'))))
    return result


def direction(sound, offset=0, staff=2):
    element = ET.Element('direction', {'placement': 'below'})
    kind = ET.SubElement(element, 'direction-type')
    ET.SubElement(kind, 'other-direction', {'print-object': 'no'}).text = 'HappyPianist editorial performance'
    ET.SubElement(element, 'offset', {'sound': 'yes'}).text = str(offset)
    ET.SubElement(element, 'staff').text = str(staff)
    ET.SubElement(element, 'sound', {key: str(value) for key, value in sound.items()})
    return element


def dynamic_direction(mark, staff=1):
    element = ET.Element('direction', {'placement': 'below'})
    kind = ET.SubElement(element, 'direction-type')
    ET.SubElement(ET.SubElement(kind, 'dynamics'), mark)
    ET.SubElement(element, 'staff').text = str(staff)
    return element


tree = ET.parse(SOURCE)
original = deepcopy(tree.getroot())
root = tree.getroot()
release_count = 0
phrase_handover_count = 0
for part in root.findall('part'):
    divisions = 1
    for measure in part.findall('measure'):
        division_node = measure.find('attributes/divisions')
        if division_node is not None:
            divisions = int(division_node.text)
            division_node.text = str(DIVISIONS)
        factor = Fraction(DIVISIONS, divisions)
        source_timing_locks = {note for note in measure.findall('note')
                               if 'attack' in note.attrib or 'release' in note.attrib
                               or note.find('tie') is not None or note.find('notations/tied') is not None}
        for note in measure.findall('note'):
            for attribute in ('attack', 'release'):
                if attribute in note.attrib:
                    scaled = Fraction(note.attrib[attribute]) * factor
                    if scaled.denominator != 1:
                        raise ValueError('Non-integral rescaling would change explicit performance timing')
                    note.set(attribute, str(scaled.numerator))
        for node in measure.findall('.//duration') + measure.findall('.//offset'):
            scaled = Fraction(node.text) * factor
            if scaled.denominator != 1:
                raise ValueError('Non-integral rescaling would change written rhythm')
            node.text = str(scaled.numerator)
        has_second_beat_chord = any(n.find('pitch') is not None and n.findtext('voice') == '5'
                                   for n in measure.findall('note'))
        for note in measure.findall('note'):
            if note.find('pitch') is None or note.find('grace') is not None or note in source_timing_locks:
                continue
            duration = int(note.findtext('duration', '0'))
            staff = int(note.findtext('staff', '1'))
            voice = int(note.findtext('voice', '1'))
            # Left-hand bass is carried by the pedal while the hand travels to beat two.
            # MusicXML release changes performed key-up only; written duration remains intact.
            if staff == 2 and voice == 6 and duration >= DIVISIONS * 3 and has_second_beat_chord:
                note.set('release', str(DIVISIONS * 3 // 4 - duration))
                release_count += 1
            elif staff == 2 and note.find('tie') is None and duration >= DIVISIONS * 2:
                note.set('release', str(-DIVISIONS // 8))
                release_count += 1
        number = int(measure.get('number'))
        if part.get('id') == 'P1' and number in (38, 46):
            # At these phrase endings, the pedal carries C4/E4/C5 while the right
            # hand prepares the next chord. Shared A4 retains its native rearticulation.
            # A quarter-beat release is a first performance preference, not a physical
            # speed standard; the complete hands and sound still need acceptance.
            target_pitches = {('C', Fraction(0), '4'), ('E', Fraction(0), '4'),
                              ('C', Fraction(0), '5')}
            notes = [note for note in measure.findall('note')
                     if note.findtext('staff') == '1' and note.findtext('voice') == '1'
                     and (note.findtext('pitch/step'), Fraction(note.findtext('pitch/alter', '0')),
                          note.findtext('pitch/octave')) in target_pitches]
            selected_pitches = {(note.findtext('pitch/step'), Fraction(note.findtext('pitch/alter', '0')),
                                 note.findtext('pitch/octave')) for note in notes}
            if len(notes) != 3 or selected_pitches != target_pitches:
                raise ValueError(f'Phrase handover requires exactly C4/E4/C5 in measure {number}')
            for note in notes:
                if ('release' in note.attrib or 'attack' in note.attrib
                        or note.find('tie') is not None or note.find('notations/tied') is not None
                        or int(note.findtext('duration', '0')) != DIVISIONS * 3):
                    raise ValueError(f'Phrase handover conflicts with explicit source timing/ties in measure {number}')
                note.set('release', str(-DIVISIONS // 4))
                release_count += 1
                phrase_handover_count += 1
        if number in (37, 45):
            for note in measure.findall('note'):
                if note.find('pitch') is None or note in source_timing_locks:
                    continue
                # These two notated tenths exceed the reference hand span.
                # Roll the low voice first, then the upper chord; the pedal carries the low note.
                if note.findtext('voice') == '7':
                    note.set('release', str(round(.07 * DIVISIONS) - int(note.findtext('duration'))))
                elif note.findtext('voice') == '5':
                    note.set('attack', str(round(.45 * DIVISIONS)))
                    note.set('release', str(-round(.10 * DIVISIONS)))
        additions = [direction({'damper-pedal': 0}, round(DIVISIONS * .04)),
                     direction({'damper-pedal': 100}, round(DIVISIONS * .12))]
        if number == 1:
            additions.extend([dynamic_direction('pp', staff=1), dynamic_direction('pp', staff=2)])
        if number in DYNAMIC_TARGETS:
            additions.append(dynamic_direction(DYNAMIC_TARGETS[number]))
        if number in TEMPOS:
            additions.append(direction({'tempo': TEMPOS[number]}, staff=1))
        insertion = next(i for i, element in enumerate(measure) if element.tag in ('note', 'forward', 'backup'))
        for offset, element in enumerate(additions):
            measure.insert(insertion + offset, element)
        if number == 47:
            # End the pedal at the notated final barline, before the audible decay tail.
            measure.insert(insertion + len(additions),
                           direction({'damper-pedal': 0}, DIVISIONS * 3))

if phrase_handover_count != 6:
    raise AssertionError('The declared phrase handover must affect exactly six source notes')
if written_facts(original) != written_facts(root):
    raise AssertionError('Pitches, written durations, voices, rests, chords, ties or slurs changed')
identification = root.find('identification')
if identification is not None:
    rights = ET.Element('rights')
    rights.text = (
        'HappyPianist performance edits: CC0 1.0. Added editorial pedal, initial pp, '
        'phrase tempi, wedge target dynamics, rolled tenths, left-hand release offsets and '
        'quarter-beat right-hand phrase-chord releases in measures 38 and 46. Original written notes retained.')
    rights_index = next((i for i, child in enumerate(identification)
                         if child.tag not in ('creator', 'rights')), len(identification))
    identification.insert(rights_index, rights)
ET.indent(tree, space='  ')
tree.write(OUTPUT, encoding='utf-8', xml_declaration=True)
print(json.dumps({'output': OUTPUT.name, 'writtenFactsUnchanged': True,
                  'releaseOffsets': release_count, 'phraseHandoverReleaseOffsets': phrase_handover_count,
                  'tempoEdits': len(TEMPOS),
                  'sha256': hashlib.sha256(OUTPUT.read_bytes()).hexdigest()}, indent=2))
