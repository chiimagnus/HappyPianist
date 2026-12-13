#!/usr/bin/env python3
"""Exercise the native offline executable; never writes production files."""
from pathlib import Path
import copy
import hashlib
import itertools
import json
import math
import os
import subprocess
import sys
import tempfile
import unittest
import xml.etree.ElementTree as ET
import zipfile

REPO = Path(__file__).resolve().parents[2]
ROOT = REPO
BINARY = Path(sys.argv.pop(1)).resolve() if len(sys.argv) > 1 else None
HISTORICAL_PERFORMANCE = Path(__file__).resolve().parent / 'Fixtures/historical-satie-performance.json'
SCORES = REPO / 'Resources/Music/satie-gymnopedie-1'
LEGACY_SOURCE = SCORES / 'satie-gymnopedie-1.performance.musicxml'
GEOMETRY = REPO / 'Resources/Piano/piano-geometry.json'
MOTION_CONTRACT = {
    'kind': 'wrist-quintic/v2',
    'maximumPlaybackRate': 1.25,
    'maximumLinearMetersPerSecond': 2.5,
    'maximumAngularRadiansPerSecond': 6,
    'commonWristRotationToleranceRadians': 1e-4,
    'commonWristPositionToleranceMeters': .00005,
    'quinticPeakFactor': 1.875,
}


def digest(data):
    return hashlib.sha256(data).hexdigest()


def save(path, value):
    path.write_text(json.dumps(value, ensure_ascii=False, indent=2) + '\n')
    return path


# Complete authored test score: two wide chords, simultaneous held melody,
# pedal sustain and a repeated three-measure form. No local/user score is copied.
CONTRACT_SCORE = """<?xml version="1.0" encoding="utf-8"?>
<score-partwise version="4.0">
<work><work-title>Exporter contract fixture</work-title></work>
<part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
<part id="P1">
<measure number="1">
<attributes><divisions>480</divisions><time><beats>4</beats><beat-type>4</beat-type></time><staves>2</staves><clef number="1"><sign>G</sign><line>2</line></clef><clef number="2"><sign>F</sign><line>4</line></clef></attributes>
<barline location="left"><repeat direction="forward"/></barline>
<direction><sound tempo="60"/></direction>
<direction><offset sound="yes">0</offset><staff>2</staff><sound damper-pedal="100"/></direction>
<note><pitch><step>D</step><octave>5</octave></pitch><duration>720</duration><voice>1</voice><type>quarter</type><dot/><staff>1</staff></note>
<note><rest/><duration>960</duration><voice>1</voice><type>half</type><staff>1</staff></note>
<note><rest/><duration>240</duration><voice>1</voice><type>eighth</type><staff>1</staff></note>
<backup><duration>1920</duration></backup>
<note><pitch><step>G</step><octave>2</octave></pitch><duration>360</duration><voice>2</voice><type>eighth</type><dot/><staff>2</staff></note>
<note><rest/><duration>120</duration><voice>2</voice><type>16th</type><staff>2</staff></note>
<note><pitch><step>C</step><octave>3</octave></pitch><duration>480</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
<note><chord/><pitch><step>G</step><octave>3</octave></pitch><duration>480</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
<note><chord/><pitch><step>D</step><octave>4</octave></pitch><duration>480</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
<note><rest/><duration>960</duration><voice>2</voice><type>half</type><staff>2</staff></note>
</measure>
<measure number="2">
<note><pitch><step>E</step><octave>5</octave></pitch><duration>720</duration><voice>1</voice><type>quarter</type><dot/><staff>1</staff></note>
<note><rest/><duration>960</duration><voice>1</voice><type>half</type><staff>1</staff></note>
<note><rest/><duration>240</duration><voice>1</voice><type>eighth</type><staff>1</staff></note>
<backup><duration>1920</duration></backup>
<note><pitch><step>A</step><octave>2</octave></pitch><duration>360</duration><voice>2</voice><type>eighth</type><dot/><staff>2</staff></note>
<note><rest/><duration>120</duration><voice>2</voice><type>16th</type><staff>2</staff></note>
<note><pitch><step>D</step><octave>3</octave></pitch><duration>480</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
<note><chord/><pitch><step>A</step><octave>3</octave></pitch><duration>480</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
<note><chord/><pitch><step>E</step><octave>4</octave></pitch><duration>480</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
<note><rest/><duration>960</duration><voice>2</voice><type>half</type><staff>2</staff></note>
</measure>
<measure number="3">
<note><pitch><step>C</step><octave>5</octave></pitch><duration>480</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
<note><pitch><step>D</step><octave>5</octave></pitch><duration>480</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
<note><pitch><step>E</step><octave>5</octave></pitch><duration>480</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
<note><rest/><duration>480</duration><voice>1</voice><type>quarter</type><staff>1</staff></note>
<backup><duration>1920</duration></backup>
<note><pitch><step>C</step><octave>3</octave></pitch><duration>480</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
<note><rest/><duration>480</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
<note><pitch><step>G</step><octave>3</octave></pitch><duration>480</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
<note><rest/><duration>480</duration><voice>2</voice><type>quarter</type><staff>2</staff></note>
<direction><offset sound="yes">0</offset><staff>2</staff><sound damper-pedal="0"/></direction>
<barline location="right"><repeat direction="backward" times="2"/></barline>
</measure>
</part></score-partwise>
"""


def legacy_contract_piece(source, output):
    source_bytes = source.read_bytes()
    result = subprocess.run([str(BINARY), '--source-candidate', str(source), str(output),
                             '--interpretation-profile', 'generic-score-v1',
                             '--keyboard-geometry', str(GEOMETRY)],
                            cwd=ROOT, text=True, capture_output=True, timeout=90)
    if result.returncode:
        raise AssertionError(result.stderr)
    if source.read_bytes() != source_bytes:
        raise AssertionError('Source-candidate changed its input MusicXML')
    value = json.loads(output.read_text())
    # Only omit the optional event gates to exercise the retained v2 diagnostic
    # format. Native plan facts, fingers, audio offs and releases stay untouched.
    for note in value['notes']:
        del note['attackStart']
        del note['releaseEnd']
    return value


class ExportContracts(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        if BINARY is None or not BINARY.is_file():
            raise RuntimeError('Pass the built PerformanceExport executable as the first argument')
        cls.historical_performance_bytes = HISTORICAL_PERFORMANCE.read_bytes()
        cls.original_geometry = json.loads(GEOMETRY.read_bytes())
        cls.fixture_directory = tempfile.TemporaryDirectory(prefix='hp-export-source-', dir='/tmp')
        cls.addClassCleanup(cls.fixture_directory.cleanup)
        fixture_root = Path(cls.fixture_directory.name)
        cls.source = fixture_root / 'contract-score.musicxml'
        cls.source.write_text(CONTRACT_SCORE)
        cls.fixture_source_bytes = cls.source.read_bytes()
        cls.original = legacy_contract_piece(cls.source, fixture_root / 'native-candidate.json')
        cls.fixture_input = save(fixture_root / 'legacy-format.json', cls.original)

    def setUp(self):
        self.directory = tempfile.TemporaryDirectory(prefix='hp-export-contract-', dir='/tmp')
        self.root = Path(self.directory.name)
        self.sequence = 0

    def tearDown(self):
        self.assertEqual(HISTORICAL_PERFORMANCE.read_bytes(), self.historical_performance_bytes)
        self.assertEqual(self.source.read_bytes(), self.fixture_source_bytes)
        self.directory.cleanup()

    def run_tool(self, arguments):
        return subprocess.run([str(BINARY), *map(str, arguments)], cwd=ROOT,
                              text=True, capture_output=True, timeout=90)

    def probe(self, piece=None, source=None, geometry=None, policy=None, initialize=False):
        self.sequence += 1
        folder = self.root / str(self.sequence)
        folder.mkdir()
        source = self.source if source is None else source
        input_path = self.fixture_input if piece is None else save(folder / 'input.json', piece)
        keyboard = GEOMETRY if geometry is None else save(folder / 'geometry.json', geometry)
        output, report = folder / 'candidate.json', folder / 'report.json'
        arguments = ['--hand-allocation-probe', source, input_path, keyboard, output, report]
        if policy is not None:
            arguments += ['--hand-policy', policy]
        if initialize:
            arguments.append('--initialize-release')
        result = self.run_tool(arguments)
        return result, output, report

    def release_preview(self, notes, sustain=True):
        # Synthetic notes exercise the real native planner and shared Swift helper.
        # This probe does not verify MusicXML and never emits a publishable score.
        value = copy.deepcopy(self.original)
        value.update(leadInSeconds=0, duration=3,
                     pedals=[{'time': 0, 'value': 1}, {'time': 3, 'value': 0}] if sustain else [])
        value['notes'] = []
        for index, (midi, onset, release, finger, hand) in enumerate(notes):
            note = copy.deepcopy(self.original['notes'][0])
            note.update(id=f'fixture-{index}', occurrenceID=f'fixture-{index}',
                        sourceID=f'fixture-source-{index}', midi=midi, time=onset,
                        nativeTime=onset, nativeRelease=release, release=release,
                        physicalRelease=release, duration=release-onset, soundOff=3 if sustain else release,
                        hand=hand, staff=1 if hand == 'right' else 2, finger=finger,
                        fingeringSource='score' if finger is not None else 'planned',
                        releaseSource='native-transport', timingProvenance=[])
            if finger is None:
                note.pop('finger')
            value['notes'].append(note)
        self.sequence += 1
        path = save(self.root / f'release-preview-{self.sequence}.json', value)
        report = self.root / f'release-preview-{self.sequence}-report.json'
        result = self.run_tool(['--fingering-probe', path, report, '--initialize-release'])
        self.assertEqual(result.returncode, 0, result.stderr)
        return value, json.loads(report.read_text())

    def test_fast_different_finger_initialization_keeps_native_contacts(self):
        for hand in ('left', 'right'):
            for explicit in (True, False):
                with self.subTest(hand=hand, explicit=explicit):
                    pitches = [60, 62, 64, 65, 67] if hand == 'right' else [67, 65, 64, 62, 60]
                    notes = [(midi, 1+i*.1, 1+(i+1)*.1, i+1 if explicit else None, hand)
                             for i, midi in enumerate(pitches)]
                    value, report = self.release_preview(notes)
                    self.assertTrue(all(not row.get('unplannedReason') for row in report['results']))
                    preview = report['releaseInitialization']
                    self.assertEqual(preview['status'], 'provisional-requires-actual-wrist-endpoints', preview)
                    self.assertEqual([n['release'] for n in preview['notes']],
                                     [n['nativeRelease'] for n in value['notes']])
                    for note in preview['notes']:
                        self.assertNotIn('transferWristDistanceMeters', note)
                        self.assertNotIn('transferWristAngleRadians', note)
                    for note in preview['notes'][:-1]:
                        self.assertEqual(note.get('transferKind'), 'unmeasured-finger-transition')
                        self.assertNotIn('transferPreparationSeconds', note)
                        self.assertNotIn('transferAirSeconds', note)

    def test_fast_held_contact_and_trill_are_not_assumed_full_hand_flights(self):
        cases = [
            [(60, 1, 1.6, 1, 'right'), (62, 1.1, 1.18, 2, 'right'),
             (64, 1.2, 1.28, 3, 'right'), (67, 1.3, 1.38, 5, 'right')],
            [(60 if i%2 == 0 else 62, 1+i*.1, 1+i*.1+.06, 1 if i%2 == 0 else 2, 'right')
             for i in range(6)],
        ]
        for index, notes in enumerate(cases):
            with self.subTest(case=index):
                value, report = self.release_preview(notes)
                preview = report['releaseInitialization']
                self.assertEqual(preview['status'], 'provisional-requires-actual-wrist-endpoints', preview)
                self.assertEqual([n['release'] for n in preview['notes']],
                                 [n['nativeRelease'] for n in value['notes']])

    def test_fast_different_finger_without_pedal_preserves_sound_and_native_release(self):
        notes = [(60, 1, 1.1, 1, 'right'), (62, 1.3, 1.4, 2, 'right')]
        value, report = self.release_preview(notes, sustain=False)
        preview = report['releaseInitialization']
        self.assertEqual(preview['status'], 'provisional-requires-actual-wrist-endpoints', preview)
        self.assertEqual([(n['release'], n['soundOff']) for n in preview['notes']],
                         [(n['release'], n['soundOff']) for n in value['notes']])

    def test_fast_same_finger_or_same_key_still_requires_mechanical_turnover(self):
        cases = [
            [(60, 1, 1.1, 1, 'right'), (62, 1.1, 1.2, 1, 'right')],
            [(60, 1, 1.1, 1, 'right'), (60, 1.1, 1.2, 2, 'right')],
            [(60, 1, 1.1, 1, 'right'), (60, 1.1, 1.2, 1, 'left')],
            [(60, 1, 1.1, 1, 'right'), (62, 1.06, 1.14, 2, 'right'), (64, 1.15, 1.25, 1, 'right')],
        ]
        for index, notes in enumerate(cases):
            with self.subTest(case=index):
                _, report = self.release_preview(notes)
                self.assertEqual(report['releaseInitialization']['status'], 'blocked')
                self.assertNotIn('notes', report['releaseInitialization'])

    def test_fast_initialization_rejects_overlap_and_keeps_unmeasured_jumps_provisional(self):
        _, overlap = self.release_preview([(60, 1, 1.100001, 1, 'right'), (62, 1.1, 1.2, 1, 'right')])
        self.assertTrue(any(row.get('unplannedReason') for row in overlap['results']))
        self.assertEqual(overlap['releaseInitialization']['status'], 'blocked')
        # The old neutral-finger anchor was not an actual wrist. This diagnostic
        # can retain discrete fingers, but cannot approve the unmeasured jump.
        original, jump = self.release_preview([(48, 1, 1.1, 1, 'right'), (84, 1.1, 1.2, 5, 'right')])
        preview = jump['releaseInitialization']
        self.assertEqual(preview['status'], 'provisional-requires-actual-wrist-endpoints')
        self.assertEqual(preview['notes'][0]['transferKind'], 'unmeasured-finger-transition')
        self.assertNotIn('transferWristDistanceMeters', preview['notes'][0])
        self.assertEqual([note['release'] for note in preview['notes']], [note['release'] for note in original['notes']])


    def test_initialized_release_breaks_new_hand_overlap_without_changing_music(self):
        first, output, report_path = self.probe(initialize=True)
        self.assertEqual(first.returncode, 0, first.stderr)
        candidate = json.loads(output.read_text())
        report = json.loads(report_path.read_text())
        self.assertEqual(len(candidate['notes']), 30)
        self.assertEqual(sum(row['accepted'] for row in report['attempts']), 4)
        self.assertFalse(report['issues'])
        self.assertEqual(report['candidateSHA256'], digest(output.read_bytes()))
        self.assertNotIn('transferGeometry', candidate['source'])
        preparation = candidate['source']['releaseInitialization']
        self.assertEqual(preparation['kind'], 'keyboard-geometry-initialization/v1')
        self.assertEqual(preparation['keyboardSHA256'], digest(GEOMETRY.read_bytes()))
        self.assertEqual(preparation['motionContract'], MOTION_CONTRACT)
        self.assertEqual(preparation['status'], 'provisional-requires-actual-wrist-endpoints')
        self.assertEqual(preparation['unmeasured'], ['wrist-position', 'wrist-rotation', 'skin-and-continuous-motion'])
        mutable_note = {
            'hand', 'finger', 'fingeringSource', 'unplannedReason',
            'sourceHandAssignment', 'performanceHandAssignment', 'handAssignmentReason',
            'release', 'physicalRelease', 'duration', 'releaseSource',
            'transferTargets', 'transferPreparationSeconds', 'transferDistanceMeters',
            'transferWristDistanceMeters', 'transferWristAngleRadians',
            'transferDerivativeBoundMeters', 'transferAirSeconds',
        }
        changed = []
        for old, new in zip(self.original['notes'], candidate['notes']):
            self.assertEqual({k: v for k, v in old.items() if k not in mutable_note},
                             {k: v for k, v in new.items() if k not in mutable_note})
            self.assertEqual(new['physicalRelease'], new['release'])
            self.assertAlmostEqual(new['duration'], new['release'] - new['time'])
            self.assertGreaterEqual(new['duration'] + 1e-9, .035)
            self.assertNotIn('transferWristDistanceMeters', new)
            self.assertNotIn('transferWristAngleRadians', new)
            if abs(old['release'] - new['release']) > 1e-8:
                changed.append(new['id'])
            native_release = new['nativeRelease'] + candidate['leadInSeconds']
            if new['release'] < native_release - 1e-8:
                self.assertEqual(new['releaseSource'], 'pedal-assisted-hand-transfer')
                before = [p for p in candidate['pedals'] if p['time'] <= new['release']]
                self.assertGreaterEqual(before[-1]['value'] if before else 0, .5)
                self.assertFalse(any(new['release'] < p['time'] < native_release and p['value'] < .5
                                     for p in candidate['pedals']))
        self.assertTrue(changed)
        for key in ('pedals', 'tempos', 'measures', 'duration', 'leadInSeconds'):
            self.assertEqual(candidate[key], self.original[key])
        # Both repetitions must release the prior right-hand octave before the transferred attack.
        incoming = [n for n in candidate['notes'] if n['measure'] == 1 and n['staff'] == 2 and n['midi'] == 62]
        self.assertEqual(len(incoming), 2)
        for lower in incoming:
            self.assertEqual(lower['hand'], 'right')
            upper = next(n for n in candidate['notes']
                         if n['measure'] == 1 and n['staff'] == 1 and n['midi'] == 74
                         and n['time'] < lower['time'] < n['nativeRelease'] + candidate['leadInSeconds'])
            self.assertLess(upper['release'], lower['time'] - .08)
        # Independently scan all half-open contacts; the native summary is not the oracle.
        for time in sorted({n[k] for n in candidate['notes'] for k in ('time', 'release')}):
            for hand in ('left', 'right'):
                active = [n for n in candidate['notes'] if n['hand'] == hand and n['time'] <= time < n['release']]
                self.assertLessEqual(len(active), 5)
                self.assertEqual(len(active), len({n['finger'] for n in active}))
                self.assertEqual(len(active), len({n['midi'] for n in active}))

    def test_initialized_release_rebuilds_deterministically_from_actual_key_distances(self):
        # A small, still-valid geometry change must affect the calculation, not a second nominal keyboard.
        keyboard = copy.deepcopy(self.original_geometry)
        for key in keyboard['keys']:
            key['x'] *= 1.01
            key['pivot'][0] = key['x']
        first, output, _ = self.probe(geometry=keyboard, initialize=True)
        self.assertEqual(first.returncode, 0, first.stderr)
        candidate = json.loads(output.read_text())
        repeat, repeated, _ = self.probe(geometry=keyboard, initialize=True)
        self.assertEqual(repeat.returncode, 0, repeat.stderr)
        self.assertEqual(output.read_bytes(), repeated.read_bytes())
        rerun, rebuilt, _ = self.probe(candidate, geometry=keyboard, initialize=True)
        self.assertEqual(rerun.returncode, 0, rerun.stderr)
        self.assertEqual(candidate['notes'], json.loads(rebuilt.read_text())['notes'])
        x = {key['midi']: key['x'] for key in keyboard['keys']}
        for note in candidate['notes']:
            future = [n for n in candidate['notes']
                      if n['time'] > note['time'] + 1e-8 and (n['hand'] == note['hand'] or n['midi'] == note['midi'])]
            if not future:
                self.assertNotIn('transferTargets', note)
                continue
            next_time = future[0]['time']
            targets = [n for n in future if abs(n['time'] - next_time) < 1e-8]
            distance = max(abs(x[n['midi']] - x[note['midi']]) for n in targets)
            lift = min(.028, .15 * distance)
            derivative = math.hypot(distance, math.pi * lift)
            air = max(.045 + distance / 1.2, 1.875 * derivative * 1.25 / 2.5)
            self.assertEqual(note['transferTargets'], [n['id'] for n in targets])
            self.assertAlmostEqual(note['transferDistanceMeters'], distance)
            self.assertAlmostEqual(note['transferDerivativeBoundMeters'], derivative)
            self.assertAlmostEqual(note['transferAirSeconds'], air)
            self.assertAlmostEqual(note['transferPreparationSeconds'], .08 + air)
            self.assertAlmostEqual(note['release'],
                                   min(note['nativeRelease'] + candidate['leadInSeconds'], next_time - .08 - air))
        # Initialization never runs implicitly in the existing comparison command.
        plain, comparison, _ = self.probe(candidate, geometry=keyboard)
        self.assertEqual(plain.returncode, 0, plain.stderr)
        self.assertEqual([n['release'] for n in candidate['notes']],
                         [n['release'] for n in json.loads(comparison.read_text())['notes']])

    def test_initialized_release_preserves_explicit_hand_and_source_fingering(self):
        tree = ET.parse(self.source)
        measure = tree.find("./part/measure[@number='2']")
        note = next(n for n in measure.findall('note')
                    if n.findtext('staff') == '2' and n.findtext('pitch/step') == 'E'
                    and n.findtext('pitch/octave') == '4')
        notation = note.find('notations')
        if notation is None:
            notation = ET.SubElement(note, 'notations')
        technical = ET.SubElement(notation, 'technical')
        ET.SubElement(technical, 'fingering').text = '1'
        modified_source = self.root / 'explicit-initialization.performance.musicxml'
        tree.write(modified_source, encoding='utf-8', xml_declaration=True)
        piece = legacy_contract_piece(modified_source, self.root / 'explicit-initialization-native.json')
        score_ids = {n['id'] for n in piece['notes'] if n['measure'] == 2 and n['staff'] == 2 and n['midi'] == 64}
        teacher_ids = {n['id'] for n in piece['notes'] if n['measure'] == 1 and n['staff'] == 2 and n['midi'] == 62}
        self.assertEqual(len(score_ids), 2)
        self.assertEqual(len(teacher_ids), 2)
        for n in piece['notes']:
            if n['id'] in teacher_ids:
                n['performanceHandAssignment'] = {'hand': 'left', 'provenance': 'teacher'}
        result, output, _ = self.probe(piece, source=modified_source, initialize=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        for n in json.loads(output.read_text())['notes']:
            if n['id'] in score_ids:
                self.assertEqual((n['hand'], n['finger'], n['fingeringSource']), ('left', 1, 'score'))
            if n['id'] in teacher_ids:
                self.assertEqual(n['hand'], 'left')
                self.assertEqual(n['performanceHandAssignment']['provenance'], 'teacher')

    def test_initialized_release_flag_is_explicit_and_protects_existing_evidence(self):
        output, report = self.root / 'candidate.json', self.root / 'report.json'
        base = ['--hand-allocation-probe', self.source, self.fixture_input, GEOMETRY, output, report]
        for suffix in (
            ['--initialize-release', '--initialize-release'],
            ['--initialize-release', '--unknown'],
            ['--hand-policy', 'native-source/v1', '--hand-policy', 'native-source/v1'],
        ):
            result = self.run_tool(base + suffix)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(output.exists())
            self.assertFalse(report.exists())
        result = self.run_tool(base + ['--initialize-release', '--hand-policy', 'wide-chord-highest-note/v1'])
        self.assertEqual(result.returncode, 0, result.stderr)
        saved = output.read_bytes(), report.read_bytes()
        again = self.run_tool(base + ['--hand-policy', 'wide-chord-highest-note/v1', '--initialize-release'])
        self.assertNotEqual(again.returncode, 0)
        self.assertEqual((output.read_bytes(), report.read_bytes()), saved)

    def test_initialized_release_rejects_a_source_valid_but_uncovered_pedal_window(self):
        # Native source remains complete and valid when pedal-down is delayed.
        # Legacy earlier hand release must still require sustain over the whole gap.
        tree = ET.parse(self.source)
        measure = tree.find("./part/measure[@number='1']")
        down = next(d for d in measure.findall('direction')
                    if d.find('sound') is not None and d.find('sound').get('damper-pedal') == '100')
        down.find('offset').text = '358'  # Before the 0.75 s native off, after required hand release.
        changed_source = self.root / 'late-pedal.performance.musicxml'
        tree.write(changed_source, encoding='utf-8', xml_declaration=True)
        piece = legacy_contract_piece(changed_source, self.root / 'late-pedal-native.json')
        basses = [n for n in piece['notes'] if n['measure'] == 1 and n['midi'] == 43]
        downs = [p for p in piece['pedals'] if p['value'] == 1]
        self.assertEqual(len(basses), 2)
        self.assertEqual(len(downs), 2)
        for bass, pedal in zip(basses, downs):
            self.assertEqual(bass['release'], bass['nativeRelease'] + piece['leadInSeconds'])
            self.assertEqual(bass['physicalRelease'], bass['release'])
            self.assertAlmostEqual(pedal['time'], bass['time'] + 358/480)
            self.assertLess(pedal['time'], bass['release'])
        plain, accepted, _ = self.probe(piece, source=changed_source)
        self.assertEqual(plain.returncode, 0, plain.stderr)
        self.assertTrue(accepted.exists())
        attempted, output, report = self.probe(piece, source=changed_source, initialize=True)
        self.assertNotEqual(attempted.returncode, 0)
        self.assertIn('Earlier physical release lacks continuous sustain', attempted.stderr)
        self.assertFalse(output.exists())
        self.assertFalse(report.exists())

    def test_initialized_native_policy_remains_explicit(self):
        result, output, report_path = self.probe(policy='native-source/v1', initialize=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        candidate, report = json.loads(output.read_text()), json.loads(report_path.read_text())
        self.assertEqual(report['policy'], 'native-source/v1')
        self.assertFalse(report['attempts'])
        self.assertFalse(candidate['source']['handAllocation']['transferredOccurrenceIDs'])
        planner_root = ROOT / 'Packages/PianoPerformance/Sources/PianoPerformance'
        values_root = ROOT / 'Packages/PianoPerformance/Sources/ScorePerformance'
        planner_sources = {name: digest((planner_root / name).read_bytes()) for name in (
            'PianoFingeringPlanner.swift', 'PianoJointFingeringPlanner.swift', 'PianoFingeringKeyboardLayout.swift',
            'PianoFingeringKeyboardLayout+Geometry.swift', 'PianoMechanicalContactTimeline.swift',
            'PianoPerformancePlanPreparation.swift')}
        planner_sources.update({'ScorePerformance/' + name: digest((values_root / name).read_bytes()) for name in (
            'PianoFingeringValues.swift', 'PianoMechanicalValues.swift', 'PianoPerformancePlanningValues.swift',
            'ScorePhysicalKeyPlan.swift', 'PianoKeyContactTimeline.swift', 'ScorePerformancePlan+Playback.swift')})
        planner_sha = digest(json.dumps(planner_sources, sort_keys=True, separators=(',', ':')).encode())
        self.assertEqual(report['plannerSourceSHA256'], planner_sha)
        self.assertEqual(candidate['source']['handAllocation']['plannerSourceSHA256'], planner_sha)
        self.assertEqual([(n['id'], n['hand']) for n in candidate['notes']],
                         [(n['id'], n['hand']) for n in self.original['notes']])
        self.assertIn('releaseInitialization', candidate['source'])


    def test_source_candidate_uses_score_title_and_composer_across_xml_and_mxl(self):
        cases = [
            ('work', '<work><work-title>Œuvres &amp; Études</work-title></work>', 'Œuvres & Études', ''),
            ('movement', '<work><work-title>Suite</work-title></work>'
             '<movement-title>第 1 乐章</movement-title><identification>'
             '<creator type="composer">Erik Satie</creator><creator type="composer">李 &amp; 王</creator>'
             '<creator type="lyricist">Not composer</creator></identification>', '第 1 乐章', 'Erik Satie, 李 & 王'),
            ('empty', '<work><work-title> </work-title></work><movement-title> </movement-title>'
             '<identification><creator type="composer"> </creator></identification>', None, ''),
            ('absent', '', None, ''),
        ]
        for pad in range(3):
            title = 'x' * pad + '练' * 1000
            cases.append((f'unicode-{pad}', f'<work><work-title>{title}</work-title></work>', title, ''))
        for (name, header, title, composer), timewise, packaging, utf16, long_prolog in itertools.product(
                cases, (False, True), ('xml', 'mxl', 'mxl-default', 'mxl-prefixed'), (False, True), (False, True)):
            with self.subTest(name=name, timewise=timewise, packaging=packaging, utf16=utf16, long_prolog=long_prolog):
                tree = ET.fromstring(CONTRACT_SCORE.replace(
                    '<work><work-title>Exporter contract fixture</work-title></work>', header))
                if timewise:
                    tree.tag = 'score-timewise'
                    part = tree.find('part')
                    tree.remove(part)
                    for measure in part.findall('measure'):
                        outer = ET.SubElement(tree, 'measure', measure.attrib)
                        inner = ET.SubElement(outer, 'part', part.attrib)
                        inner.extend(list(measure))
                encoding = 'utf-16' if utf16 else 'utf-8'
                prolog = '<!-- <score-partwise/><score-timewise/>' + 'x' * 2100 + '-->' if long_prolog else ''
                payload = (f'<?xml version="1.0" encoding="{encoding}"?>\n'
                           + prolog + ET.tostring(tree, encoding='unicode')).encode(encoding)
                compressed = packaging != 'xml'
                stem = f'metadata-{name}-{timewise}-{packaging}-{utf16}-{long_prolog}'
                source = self.root / (stem + ('.mxl' if compressed else '.musicxml'))
                if compressed:
                    prefix = 'ocf:' if packaging == 'mxl-prefixed' else ''
                    declaration = (' xmlns' + (':ocf' if prefix else '')
                                   + '="urn:oasis:names:tc:opendocument:xmlns:container"') if packaging != 'mxl' else ''
                    with zipfile.ZipFile(source, 'x', zipfile.ZIP_DEFLATED) as archive:
                        archive.writestr('META-INF/container.xml',
                            f'<{prefix}container{declaration}><{prefix}rootfiles>'
                            f'<{prefix}rootfile full-path="different-inner-name.xml"/>'
                            f'</{prefix}rootfiles></{prefix}container>')
                        archive.writestr('different-inner-name.xml', payload)
                else:
                    source.write_bytes(payload)
                piece = legacy_contract_piece(source, self.root / (stem + '.json'))
                self.assertEqual(piece['title'], title if title is not None else stem)
                self.assertEqual(piece['composer'], composer)
                for key in ('notes', 'pedals', 'tempos', 'measures', 'duration', 'leadInSeconds'):
                    self.assertEqual(piece[key], self.original[key])

    def test_complete_candidate_is_deterministic_and_preserves_music(self):
        first, output, report_path = self.probe()
        self.assertEqual(first.returncode, 0, first.stderr)
        second, repeated, _ = self.probe()
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertEqual(output.read_bytes(), repeated.read_bytes())
        candidate, report = json.loads(output.read_text()), json.loads(report_path.read_text())
        self.assertEqual(len(candidate['notes']), 30)
        self.assertEqual(sum(row['accepted'] for row in report['attempts']), 4)
        self.assertEqual([row['time'] for row in report['boundaries']],
                         sorted({n[k] for n in self.original['notes'] for k in ('time', 'release')})[:-1])
        self.assertFalse(report['issues'])
        self.assertEqual(report['candidateSHA256'], digest(output.read_bytes()))
        self.assertEqual(report['keyboardSHA256'], digest(GEOMETRY.read_bytes()))
        mutable_note = {'hand', 'finger', 'fingeringSource', 'unplannedReason',
                        'sourceHandAssignment', 'performanceHandAssignment', 'handAssignmentReason',
                        'transferTargets', 'transferPreparationSeconds', 'transferDistanceMeters',
                        'transferWristDistanceMeters'}
        for old, new in zip(self.original['notes'], candidate['notes']):
            self.assertEqual({k: v for k, v in old.items() if k not in mutable_note},
                             {k: v for k, v in new.items() if k not in mutable_note})
            self.assertEqual(new['sourceHandAssignment']['hand'], 'unknown')
            self.assertEqual(new['performanceHandAssignment']['hand'], new['hand'])
            self.assertNotIn('transferTargets', new)
        for key in ('pedals', 'tempos', 'measures', 'duration', 'leadInSeconds'):
            self.assertEqual(candidate[key], self.original[key])
        self.assertNotIn('transferGeometry', candidate['source'])
        self.assertTrue(candidate['source']['motionEvidenceInvalidation']['requiresFreshWristAndClip'])
        # Independently sweep half-open physical contacts; source report is not the oracle.
        times = sorted({n[k] for n in candidate['notes'] for k in ('time', 'release')})
        for time in times:
            for hand in ('left', 'right'):
                active = [n for n in candidate['notes'] if n['hand'] == hand and n['time'] <= time < n['release']]
                self.assertLessEqual(len(active), 5)
                self.assertEqual(len(active), len({n['finger'] for n in active}))
                self.assertEqual(len(active), len({n['midi'] for n in active}))

    def test_explicit_source_fingering_is_preserved_in_every_repeat(self):
        tree = ET.parse(self.source)
        measure = tree.find("./part/measure[@number='2']")
        note = next(n for n in measure.findall('note')
                    if n.findtext('staff') == '2' and n.findtext('pitch/step') == 'E'
                    and n.findtext('pitch/octave') == '4')
        notation = note.find('notations')
        if notation is None:
            notation = ET.SubElement(note, 'notations')
        technical = ET.SubElement(notation, 'technical')
        ET.SubElement(technical, 'fingering').text = '1'
        modified_source = self.root / 'explicit.performance.musicxml'
        tree.write(modified_source, encoding='utf-8', xml_declaration=True)
        piece = legacy_contract_piece(modified_source, self.root / 'explicit-fingering-native.json')
        ids = {n['id'] for n in piece['notes'] if n['measure'] == 2 and n['staff'] == 2 and n['midi'] == 64}
        self.assertEqual(len(ids), 2)
        result, output, report_path = self.probe(piece, source=modified_source, initialize=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        report = json.loads(report_path.read_text())
        self.assertEqual(sum(row['accepted'] for row in report['attempts']), 2)
        candidate = json.loads(output.read_text())
        for n in candidate['notes']:
            if n['id'] in ids:
                self.assertEqual((n['hand'], n['finger'], n['fingeringSource']), ('left', 1, 'score'))

    def test_explicit_user_and_teacher_hand_assignments_are_not_reallocated(self):
        for provenance in ('user', 'teacher'):
            with self.subTest(provenance=provenance):
                piece = copy.deepcopy(self.original)
                ids = {n['id'] for n in piece['notes'] if n['measure'] == 2 and n['staff'] == 2 and n['midi'] == 64}
                for n in piece['notes']:
                    if n['id'] in ids:
                        n['performanceHandAssignment'] = {'hand': 'left', 'provenance': provenance}
                result, output, report_path = self.probe(piece, initialize=True)
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(sum(row['accepted'] for row in json.loads(report_path.read_text())['attempts']), 2)
                for n in json.loads(output.read_text())['notes']:
                    if n['id'] in ids:
                        self.assertEqual(n['hand'], 'left')
                        self.assertEqual(n['performanceHandAssignment']['provenance'], provenance)

    def test_complete_native_fingering_probe_covers_long_contact_lines(self):
        # Exercise the actual executable without claiming synthetic notes are a source score.
        for count in (513, 2520):
            with self.subTest(contacts=count):
                pitches = [60, 62, 64, 65, 67, 65, 64, 62]
                notes = []
                for index in range(count):
                    onset = index * .15
                    note = {'id': f'long-{index:04d}', 'midi': pitches[index % len(pitches)],
                            'time': onset, 'release': onset + .12, 'velocity': .6,
                            'hand': 'right', 'staff': 1, 'fingeringSource': 'planned'}
                    if index == 0:
                        note.update(finger=1, fingeringSource='score')
                    notes.append(note)
                source = save(self.root / f'long-{count}.json', {'notes': notes})
                first = None
                for replay in range(2):
                    output = self.root / f'long-{count}-report-{replay}.json'
                    result = self.run_tool(['--fingering-probe', source, output])
                    self.assertEqual(result.returncode, 0, result.stderr)
                    report = json.loads(output.read_text())
                    self.assertEqual(report['inputSHA256'], digest(source.read_bytes()))
                    self.assertEqual([row['id'] for row in report['results']], [note['id'] for note in notes])
                    self.assertTrue(all(row.get('hand') == 'right' and 1 <= row.get('finger', 0) <= 5
                                        and 'unplannedReason' not in row for row in report['results']))
                    self.assertEqual(report['results'][0]['source'], 'score')
                    if first is None:
                        first = report['results']
                    else:
                        self.assertEqual(report['results'], first)

    def test_historical_469_satie_snapshot_is_rejected_by_current_native_plan(self):
        # The declared phrase release edition now has a new source identity.
        # Its unchanged historical default must fail that exact boundary first.
        legacy = json.loads(self.historical_performance_bytes)
        self.assertEqual(len(legacy['notes']), 469)
        self.assertNotEqual(legacy['source']['sha256'], digest(LEGACY_SOURCE.read_bytes()))
        output, report = self.root / 'stale-satie.json', self.root / 'stale-satie-report.json'
        result = self.run_tool(['--hand-allocation-probe', LEGACY_SOURCE, HISTORICAL_PERFORMANCE, GEOMETRY,
                                output, report])
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Frozen performance does not match the native source plan', result.stderr)
        self.assertFalse(output.exists())
        self.assertFalse(report.exists())

    def test_split_cross_measure_tie_occurrence_is_rejected_with_current_source_identity(self):
        # A terminal tie is a real written source note, but is not a second attack.
        # Use current source bytes/plan identity so a checksum failure cannot mask this check.
        start = self.native_note(duration=32, kind='whole').replace(
            '</duration>', '</duration><tie type="start"/>', 1)
        end = self.native_note(duration=32, kind='whole').replace(
            '</duration>', '</duration><tie type="stop"/>', 1)
        source = self.root / 'cross-measure-tie.musicxml'
        source.write_text(f"""<score-partwise version="4.0">
<part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
<part id="P1"><measure number="1"><attributes><divisions>8</divisions>
<time><beats>4</beats><beat-type>4</beat-type></time></attributes>
<direction><sound tempo="60"/></direction>{start}</measure>
<measure number="2">{end}</measure></part></score-partwise>""")
        output = self.root / 'current-tie-plan.json'
        result = self.run_tool(['--source-candidate', source, output,
                                '--interpretation-profile', 'generic-score-v1'])
        self.assertEqual(result.returncode, 0, result.stderr)
        current = json.loads(output.read_text())
        self.assertEqual(len(current['notes']), 1)
        self.assertEqual(current['notes'][0]['writtenOffTick'], 8*3840)
        valid, _, _ = self.probe(current, source=source, policy='native-source/v1')
        self.assertEqual(valid.returncode, 0, valid.stderr)
        stale = copy.deepcopy(current)
        continuation = copy.deepcopy(stale['notes'][0])
        continuation.update(id='P1:2:2:1:1:0@1', occurrenceID='P1:2:2:1:1:0@1',
                            sourceID='P1:2:2:1:1:0')
        stale['notes'].append(continuation)
        before = source.read_bytes(), output.read_bytes()
        rejected, candidate, report = self.probe(stale, source=source, policy='native-source/v1')
        self.assertNotEqual(rejected.returncode, 0)
        self.assertIn('every native occurrence exactly once', rejected.stderr)
        self.assertFalse(candidate.exists())
        self.assertFalse(report.exists())
        self.assertEqual((source.read_bytes(), output.read_bytes()), before)

    def test_phrase_release_generator_is_reproducible_and_protects_explicit_source(self):
        copied = self.root / 'edition'
        tools = copied / 'Tools/PerformanceExport'
        scores = copied / 'Resources/Music/satie-gymnopedie-1'
        tools.mkdir(parents=True)
        scores.mkdir(parents=True)
        script = tools / 'prepare_score.py'
        script.write_bytes(Path(__file__).with_name('prepare_score.py').read_bytes())
        source = scores / 'satie-gymnopedie-1.original.musicxml'
        original = (SCORES / 'satie-gymnopedie-1.original.musicxml').read_bytes()
        source.write_bytes(original)
        output = scores / 'satie-gymnopedie-1.performance.musicxml'
        def generate():
            return subprocess.run([sys.executable, str(script)], cwd=copied,
                                  capture_output=True, text=True, timeout=30)
        accepted = generate()
        self.assertEqual(accepted.returncode, 0, accepted.stderr)
        self.assertEqual(json.loads(accepted.stdout)['phraseHandoverReleaseOffsets'], 6)
        self.assertEqual(output.read_bytes(), LEGACY_SOURCE.read_bytes())
        self.assertEqual(source.read_bytes(), original)
        saved = output.read_bytes()
        edition = ET.fromstring(saved)
        marker = 'HappyPianist editorial performance'
        self.assertFalse(any(words.text == marker for words in edition.findall('.//words')))
        editorial = [item for item in edition.findall('.//direction-type/other-direction') if item.text == marker]
        self.assertEqual(len(editorial), 108)
        self.assertTrue(all(item.get('print-object') == 'no' for item in editorial))
        self.assertTrue(all('print-object' not in item.attrib for item in edition.findall('.//direction')))
        identification_order = {'creator': 0, 'rights': 1, 'encoding': 2, 'source': 3, 'relation': 4, 'miscellaneous': 5}
        phases = [identification_order[item.tag] for item in edition.find('identification')]
        self.assertEqual(phases, sorted(phases))
        cases = [(name, value) for name in ('release', 'attack') for value in ('0', '1', '-1')]
        cases += [('tie', 'start'), ('tied', 'start'), ('missing-pitch', ''), ('duplicate-pitch', ''), ('duration', '')]
        for name, value in cases:
            with self.subTest(conflict=name, value=value):
                tree = ET.fromstring(original)
                measure = tree.find("./part/measure[@number='38']")
                notes = [n for n in measure.findall('note')
                         if n.findtext('staff') == '1' and n.findtext('voice') == '1']
                target = notes[0]
                if name in ('release', 'attack'):
                    target.set(name, value)
                elif name == 'tie':
                    target.insert(list(target).index(target.find('duration'))+1, ET.Element('tie', {'type': value}))
                elif name == 'tied':
                    ET.SubElement(target.find('notations'), 'tied', {'type': value})
                elif name == 'missing-pitch':
                    notes[3].find('pitch/step').text = 'D'
                elif name == 'duplicate-pitch':
                    notes[3].find('pitch/octave').text = '4'
                else:
                    target.find('duration').text = '2'
                source.write_bytes(ET.tostring(tree, encoding='utf-8', xml_declaration=True))
                source_bytes = source.read_bytes()
                rejected = generate()
                self.assertNotEqual(rejected.returncode, 0)
                self.assertIn('Phrase handover', rejected.stderr)
                self.assertEqual(source.read_bytes(), source_bytes)
                self.assertEqual(output.read_bytes(), saved)


        # Run the full generator, including the later rolled-tenth overrides.
        # Source locks must survive divisions rescaling even when their value is zero.
        targets = [('bass', 1, '6'), ('chord', 1, '5'),
                   ('rolled-bass', 37, '7'), ('rolled-chord', 37, '5')]
        locks = [(name, value, expected) for name in ('attack', 'release')
                 for value, expected in (('0', '0'), ('-0.25', '-120'), ('0.25', '120'))]
        locks += [(name, kind, None) for name in ('tie', 'tied') for kind in ('start', 'stop')]
        for role, measure_number, voice in targets:
            for name, value, expected in locks:
                with self.subTest(author_lock=role, name=name, value=value):
                    tree = ET.fromstring(original)
                    measure = tree.find(f"./part/measure[@number='{measure_number}']")
                    target = next(n for n in measure.findall('note')
                                  if n.find('pitch') is not None and n.findtext('staff') == '2'
                                  and n.findtext('voice') == voice)
                    if name in ('attack', 'release'):
                        target.set(name, value)
                    elif name == 'tie':
                        target.insert(list(target).index(target.find('duration'))+1,
                                      ET.Element('tie', {'type': value}))
                    else:
                        notation = target.find('notations')
                        if notation is None:
                            notation = ET.SubElement(target, 'notations')
                        ET.SubElement(notation, 'tied', {'type': value})
                    source.write_bytes(ET.tostring(tree, encoding='utf-8', xml_declaration=True))
                    source_bytes = source.read_bytes()
                    accepted = generate()
                    self.assertEqual(accepted.returncode, 0, accepted.stderr)
                    self.assertEqual(source.read_bytes(), source_bytes)
                    measure = ET.parse(output).getroot().find(f"./part/measure[@number='{measure_number}']")
                    actual = next(n for n in measure.findall('note')
                                  if n.find('pitch') is not None and n.findtext('staff') == '2'
                                  and n.findtext('voice') == voice)
                    if expected is not None:
                        self.assertEqual(actual.get(name), expected)
                        self.assertNotIn('release' if name == 'attack' else 'attack', actual.attrib)
                    else:
                        self.assertNotIn('attack', actual.attrib)
                        self.assertNotIn('release', actual.attrib)
                        path = 'tie' if name == 'tie' else 'notations/tied'
                        self.assertTrue(any(item.get('type') == value for item in actual.findall(path)))
        for name in ('attack', 'release'):
            with self.subTest(nonintegral_source_offset=name):
                tree = ET.fromstring(original)
                target = next(n for n in tree.find("./part/measure[@number='1']").findall('note')
                              if n.find('pitch') is not None and n.findtext('voice') == '6')
                target.set(name, '0.0001')
                source.write_bytes(ET.tostring(tree, encoding='utf-8', xml_declaration=True))
                source_bytes, saved = source.read_bytes(), output.read_bytes()
                rejected = generate()
                self.assertNotEqual(rejected.returncode, 0)
                self.assertIn('Non-integral rescaling would change explicit performance timing', rejected.stderr)
                self.assertEqual(source.read_bytes(), source_bytes)
                self.assertEqual(output.read_bytes(), saved)

    def test_longer_input_still_cannot_invent_native_occurrences(self):
        piece = copy.deepcopy(self.original)
        for index in range(513 - len(piece['notes'])):
            note = copy.deepcopy(self.original['notes'][-1])
            note.update(id=f'foreign-{index:03d}', occurrenceID=f'foreign-{index:03d}')
            piece['notes'].append(note)
        piece['notes'].sort(key=lambda note: (note['time'], note['id']))
        result, output, report = self.probe(piece)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('every native occurrence exactly once', result.stderr)
        self.assertFalse(output.exists())
        self.assertFalse(report.exists())

    def test_source_fact_and_input_integrity_failures_write_no_candidate(self):
        changes = [
            ('measure', lambda p: p['notes'][0].update(measure=999)),
            ('staff', lambda p: p['notes'][0].update(staff=3-p['notes'][0]['staff'])),
            ('voice', lambda p: p['notes'][0].update(voice=99)),
            ('time', lambda p: p['notes'][0].update(time=0)),
            ('native_release', lambda p: p['notes'][0].update(nativeRelease=100)),
            ('sound_off', lambda p: p['notes'][0].update(soundOff=100)),
            ('zero_contact', lambda p: p['notes'][0].update(release=p['notes'][0]['time'], physicalRelease=p['notes'][0]['time'], duration=0)),
            ('forged_score_finger', lambda p: p['notes'][0].update(fingeringSource='score')),
            ('forged_source_hand', lambda p: p['notes'][0].update(sourceHandAssignment={'hand': 'right', 'provenance': 'score'})),
            ('forged_performance_score_hand', lambda p: p['notes'][0].update(performanceHandAssignment={'hand': 'left', 'provenance': 'score'})),
            ('pedal', lambda p: p['pedals'][0].update(value=.3)),
            ('tempo', lambda p: p['tempos'][0].update(bpm=900)),
            ('checksum', lambda p: p['source'].update(sha256='0' * 64)),
            ('missing_occurrence', lambda p: p['notes'].pop()),
            ('duplicate_occurrence', lambda p: p['notes'].append(copy.deepcopy(p['notes'][0]))),
            ('unknown_field', lambda p: p.update(unsupportedSourceFact=True)),
        ]
        for label, change in changes:
            with self.subTest(case=label):
                piece = copy.deepcopy(self.original)
                change(piece)
                result, output, report = self.probe(piece)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(output.exists())
                self.assertFalse(report.exists())

    def test_invalid_keyboard_is_rejected(self):
        changes = [
            lambda g: g.update(units='centimetres'),
            lambda g: g['keys'][0].update(midi=22),
            lambda g: g['keys'][1].update(x=g['keys'][0]['x']),
            lambda g: g['keys'][0].update(black=True),
            lambda g: g['keys'][0].update(x=math.nan),
        ]
        for change in changes:
            geometry = copy.deepcopy(self.original_geometry)
            change(geometry)
            result, output, report = self.probe(geometry=geometry)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(output.exists())
            self.assertFalse(report.exists())

    def test_aliases_and_existing_experiment_evidence_are_protected(self):
        symlink = self.root / 'production-symlink.json'
        symlink.symlink_to(self.fixture_input)
        outputs = [HISTORICAL_PERFORMANCE, self.fixture_input, self.source, GEOMETRY, symlink]
        hardlink = self.root / 'production-hardlink.json'
        try:
            os.link(self.fixture_input, hardlink)
            outputs.append(hardlink)
        except OSError as error:
            print(f'Hard-link alias check unavailable on this filesystem: {error}', file=sys.stderr)
        for output in outputs:
            result = self.run_tool(['--hand-allocation-probe', self.source, self.fixture_input, GEOMETRY,
                                    output, self.root / 'report.json'])
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse((self.root / 'report.json').exists())
        same = self.root / 'same.json'
        result = self.run_tool(['--hand-allocation-probe', self.source, self.fixture_input, GEOMETRY, same, same])
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(same.exists())
        sentinel = self.root / 'existing.json'
        sentinel.write_text('keep historical evidence')
        result = self.run_tool(['--hand-allocation-probe', self.source, self.fixture_input, GEOMETRY,
                                sentinel, self.root / 'report.json'])
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(sentinel.read_text(), 'keep historical evidence')

    def native_source_candidate(self, notes, profile='r1-piano-physical-ownership-v6', tempo=100):
        self.sequence += 1
        folder = self.root / f'native-source-{self.sequence}'
        folder.mkdir()
        source = folder / 'source.musicxml'
        source.write_text(f"""<score-partwise version="4.0">
<part-list><score-part id="P1"><part-name>Piano</part-name></score-part></part-list>
<part id="P1"><measure number="1"><attributes><divisions>8</divisions>
<time><beats>4</beats><beat-type>4</beat-type></time></attributes>
<direction><sound tempo="{tempo}"/></direction>{notes}</measure></part></score-partwise>""")
        output = folder / 'candidate.json'
        source_bytes = source.read_bytes()
        result = self.run_tool(['--source-candidate', source, output, '--interpretation-profile', profile])
        self.assertEqual(source.read_bytes(), source_bytes)
        return result, source, output

    @staticmethod
    def native_note(step='C', duration=1, kind='32nd', attributes='', notations=''):
        return (f'<note{attributes}><pitch><step>{step}</step><octave>4</octave></pitch>'
                f'<duration>{duration}</duration><voice>1</voice><type>{kind}</type><staff>1</staff>'
                f'<notations>{notations}</notations></note>')

    def native_unison_notes(self):
        # Two logical voices strike C4 together; the louder voice releases first.
        # D4 follows while C4's mechanical release tail is still occupied.
        first = self.native_note(duration=8, kind='quarter', attributes=' dynamics="45"',
                                 notations='<technical><fingering>1</fingering></technical>')
        second = self.native_note(duration=4, kind='eighth', attributes=' dynamics="90"').replace(
            '<voice>1</voice>', '<voice>2</voice>')
        rest = '<note><rest/><duration>4</duration><voice>2</voice><type>eighth</type><staff>1</staff></note>'
        following = self.native_note('D', duration=8, kind='quarter',
                                     notations='<technical><fingering>2</fingering></technical>').replace(
            '<voice>1</voice>', '<voice>2</voice>')
        return first + '<backup><duration>8</duration></backup>' + second + rest + following

    def test_source_candidate_preserves_split_piano_roles_and_explicit_hand(self):
        def written_notes(octave, manual):
            result = []
            for index, step in enumerate(('C', 'D', 'E', 'F')):
                fingering = ('<notations><technical><fingering hand="left">1</fingering>'
                             '</technical></notations>') if manual and index == 0 else ''
                result.append(f'<note><pitch><step>{step}</step><octave>{octave}</octave></pitch>'
                              f'<duration>1</duration><type>quarter</type>{fingering}</note>')
            return ''.join(result)

        for manual, resting_upper in ((False, False), (True, False), (False, True)):
            with self.subTest(explicit_left_hand=manual, resting_upper=resting_upper):
                source = self.root / f'split-piano-{manual}-{resting_upper}.musicxml'
                parts = []
                for part, clef, line, octave in (('upper', 'G', 2, 4), ('lower', 'F', 4, 3)):
                    notes = ('<note><rest/><duration>1</duration><type>quarter</type></note>' * 4
                             if resting_upper and part == 'upper' else written_notes(octave, manual and part == 'upper'))
                    parts.append(f'<part id="{part}"><measure number="1"><attributes><divisions>1</divisions>'
                                 f'<time><beats>4</beats><beat-type>4</beat-type></time>'
                                 f'<clef><sign>{clef}</sign><line>{line}</line></clef></attributes>'
                                 '<direction><sound tempo="60"/></direction>'
                                 f'{notes}</measure></part>')
                source.write_text('<score-partwise version="4.0"><part-list>'
                                  '<score-part id="upper"><part-name>Piano</part-name></score-part>'
                                  '<score-part id="lower"><part-name>Piano</part-name></score-part>'
                                  '</part-list>' + ''.join(parts) + '</score-partwise>')
                source_bytes = source.read_bytes()
                output = source.with_suffix('.json')
                result = self.run_tool(['--source-candidate', source, output, '--interpretation-profile',
                                        'r1-piano-physical-ownership-v6', '--keyboard-geometry', GEOMETRY])
                self.assertEqual(result.returncode, 0, result.stderr)
                candidate = json.loads(output.read_text())
                self.assertEqual(len(candidate['notes']), 4 if resting_upper else 8)
                self.assertEqual(len(candidate['logicalNotes']), 4 if resting_upper else 8)
                for note in candidate['notes']:
                    expected = 'right' if note['sourceID'].startswith('upper:') else 'left'
                    if manual and note['sourceID'].startswith('upper:') and note['midi'] == 60:
                        expected = 'left'
                        self.assertEqual(note['finger'], 1)
                    self.assertEqual(note['hand'], expected)
                    self.assertEqual(note['staff'], 1)
                    self.assertEqual(note['sourceID'].split(':')[3:5], ['null', 'null'])
                for note in candidate['logicalNotes']:
                    expected = 'right' if note['sourceNoteID'].startswith('upper:') else 'left'
                    provenance = 'heuristic'
                    if manual and note['sourceNoteID'].startswith('upper:') and note['midiNote'] == 60:
                        expected, provenance = 'left', 'score'
                    self.assertEqual(note['handAssignment'], {'hand': expected, 'provenance': provenance})
                plan = output.with_suffix('.plan.json')
                result = self.run_tool(['--recital-plan', source, output, GEOMETRY, plan])
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertTrue(plan.exists())
                if manual:
                    explicit = [event for event in json.loads(plan.read_text())['noteEvents']
                                if event['sourceNoteID']['partID'] == 'upper' and event['midiNote'] == 60]
                    self.assertEqual(len(explicit), 1)
                    self.assertEqual(explicit[0]['handAssignment'], {'hand': 'left', 'provenance': 'score'})
                self.assertEqual(source.read_bytes(), source_bytes)
                self.assertEqual(candidate['source']['sha256'], digest(source_bytes))

    def test_source_candidate_uses_selected_geometry_for_xml_mxl_and_aliases(self):
        result, source, baseline = self.native_source_candidate(self.native_note(duration=8, kind='quarter'))
        self.assertEqual(result.returncode, 0, result.stderr)
        original = json.loads(baseline.read_text())
        default_bytes = GEOMETRY.read_bytes()
        selected = self.root / 'selected-keyboard.json'
        selected.write_bytes(default_bytes + b'\n')
        alias = self.root / 'selected-keyboard-alias.json'
        alias.symlink_to(selected)
        packed = self.root / 'selected-source.mxl'
        with zipfile.ZipFile(packed, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
            archive.writestr('META-INF/container.xml',
                '<container><rootfiles><rootfile full-path="score.musicxml" media-type="application/vnd.recordare.musicxml+xml"/></rootfiles></container>')
            archive.writestr('score.musicxml', source.read_bytes())
        self.assertEqual(original['source']['handAllocation']['keyboardSHA256'], digest(default_bytes))
        for container in (source, packed):
            for index, geometry in enumerate((selected, alias, Path(os.path.relpath(selected, ROOT)))):
                with self.subTest(container=container.suffix, geometry=index):
                    output = self.root / f'selected-{container.suffix[1:]}-{index}.json'
                    result = self.run_tool(['--source-candidate', container, output, '--interpretation-profile',
                                            'r1-piano-physical-ownership-v6', '--keyboard-geometry', geometry])
                    self.assertEqual(result.returncode, 0, result.stderr)
                    candidate = json.loads(output.read_text())
                    self.assertEqual(candidate['source']['handAllocation']['keyboardSHA256'], digest(selected.read_bytes()))
                    self.assertEqual(candidate['notes'], original['notes'])
                    plan = output.with_suffix('.plan.json')
                    result = self.run_tool(['--recital-plan', container, output, selected, plan])
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertTrue(plan.exists())
        self.assertEqual(GEOMETRY.read_bytes(), default_bytes)
        self.assertEqual(selected.read_bytes(), default_bytes + b'\n')

    def test_source_candidate_selected_geometry_keeps_generic_profile(self):
        result, source, baseline = self.native_source_candidate(self.native_note(duration=8, kind='quarter'), profile='generic-score-v1')
        self.assertEqual(result.returncode, 0, result.stderr)
        output = self.root / 'generic-selected.json'
        result = self.run_tool(['--source-candidate', source, output, '--interpretation-profile',
                                'generic-score-v1', '--keyboard-geometry', GEOMETRY])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(output.read_text()), json.loads(baseline.read_text()))

    def test_source_candidate_rejects_bad_selected_geometry_and_protects_its_bytes(self):
        result, source, _ = self.native_source_candidate(self.native_note())
        self.assertEqual(result.returncode, 0, result.stderr)
        selected = self.root / 'bad-keyboard.json'
        for content in (b'not-json', b'{"keys":[]}'):
            with self.subTest(content=content):
                selected.write_bytes(content)
                output = self.root / ('bad-' + digest(content)[:8] + '.json')
                result = self.run_tool(['--source-candidate', source, output, '--interpretation-profile',
                                        'r1-piano-physical-ownership-v6', '--keyboard-geometry', selected])
                self.assertNotEqual(result.returncode, 0)
                self.assertNotIn('Usage:', result.stderr)
                self.assertFalse(output.exists())
                self.assertEqual(selected.read_bytes(), content)
        selected.write_bytes(GEOMETRY.read_bytes())
        result = self.run_tool(['--source-candidate', source, selected, '--interpretation-profile',
                                'r1-piano-physical-ownership-v6', '--keyboard-geometry', selected])
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(selected.read_bytes(), GEOMETRY.read_bytes())
        for tail in (['--keyboard-geometry'], ['--keyboard-geometry', self.root / 'missing.json'],
                     ['--unknown-geometry', selected], ['--keyboard-geometry', selected, '--keyboard-geometry', selected]):
            with self.subTest(tail=tail):
                output = self.root / 'invalid-geometry-argument.json'
                result = self.run_tool(['--source-candidate', source, output, '--interpretation-profile',
                                        'r1-piano-physical-ownership-v6', *tail])
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(output.exists())

    def test_source_candidate_rearticulation_is_native_deterministic_and_explicit(self):
        result, source, output = self.native_source_candidate(self.native_note() * 4)
        self.assertEqual(result.returncode, 0, result.stderr)
        piece = json.loads(output.read_text())
        self.assertEqual(piece['source']['interpretationProfile'], 'r1-piano-physical-ownership-v6')
        self.assertEqual(piece['performanceSchemaVersion'], 2)
        self.assertEqual(piece['source']['physicalKeyPlanSchemaVersion'], 3)
        self.assertEqual(len(piece['notes']), 4)
        logical = {event['id']: event for event in piece['logicalNotes']}
        self.assertEqual(set(logical), {note['id'] for note in piece['notes']})
        for index, note in enumerate(piece['notes']):
            event = logical[note['id']]
            self.assertEqual(note['attackEventID'], event['id'])
            self.assertEqual(note['attackEventIDs'], [event['id']])
            self.assertEqual(note['handSourceEventID'], event['id'])
            self.assertEqual(note['owners'], [{'noteEventID': event['id'], 'startTick': note['tick'], 'endTick': note['offTick']}])
            for field in ('writtenOnTick', 'writtenOffTick', 'writtenPitch', 'timingProvenance', 'velocityResolution'):
                self.assertNotIn(field, note)
            self.assertEqual(note['offTick'], event['performedOffTick'])
            self.assertEqual(note['release'], note['nativeRelease'] + piece['leadInSeconds'])
            self.assertEqual(note['release'], note['physicalRelease'])
            self.assertEqual(note['release'], note['soundOff'])
            self.assertLess(note['attackStart'], note['time'])
            self.assertLess(note['time'], note['release'])
            self.assertLess(note['release'], note['releaseEnd'])
            if index < 3:
                self.assertLess(note['offTick'], event['writtenOffTick'])
                self.assertTrue(any(p.get('detail', '').startswith('piano-rearticulation:')
                                    for p in event['timingProvenance']))
                following = piece['notes'][index + 1]
                self.assertEqual(note['releaseEnd'], following['attackStart'])
                self.assertGreater(following['time'] - note['release'], 0)
            else:
                self.assertEqual(note['offTick'], event['writtenOffTick'])
        replay = output.with_name('replay.json')
        second = self.run_tool(['--source-candidate', source, replay,
                                '--interpretation-profile', 'r1-piano-physical-ownership-v6'])
        self.assertEqual(second.returncode, 0, second.stderr)
        self.assertEqual(output.read_bytes(), replay.read_bytes())
        reconstructed, candidate, _ = self.probe(piece, source=source, policy='native-source/v1')
        self.assertEqual(reconstructed.returncode, 0, reconstructed.stderr)
        rebuilt = json.loads(candidate.read_text())
        self.assertEqual(rebuilt['notes'], piece['notes'])
        self.assertEqual(rebuilt['logicalNotes'], piece['logicalNotes'])
        self.assertTrue(piece['source']['motionEvidenceInvalidation']['requiresFreshWristAndClip'])
        self.assertNotIn('transferGeometry', piece['source'])

    def test_satie_physical_ownership_keeps_complete_ties_and_explicit_logical_releases(self):
        output = self.root / 'satie-canonical-physical.json'
        before = LEGACY_SOURCE.read_bytes()
        result = self.run_tool(['--source-candidate', LEGACY_SOURCE, output,
                                '--interpretation-profile', 'r1-piano-physical-ownership-v6'])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(LEGACY_SOURCE.read_bytes(), before)
        value = json.loads(output.read_text())
        self.assertEqual(value['performanceSchemaVersion'], 2)
        self.assertEqual(len(value['notes']), 455)
        self.assertEqual(len(value['logicalNotes']), 455)
        self.assertEqual(len(value['pedals']), 157)
        logical = {note['id']: note for note in value['logicalNotes']}
        physical = {note['id']: note for note in value['notes']}
        for occurrence, tick_offset in ((8, 0), (47, 449280)):
            held_id = f'P1:9:9:1:1:0@{occurrence}'
            held = logical[held_id]
            self.assertEqual(held['performedOnTick'], 92160+tick_offset)
            self.assertEqual(held['performedOffTick'], 138240+tick_offset)
            self.assertEqual(held['writtenOffTick'], held['performedOffTick'])
            self.assertEqual(held['contributingPerformedNoteIDs'],
                             [f'P1:{measure}:{measure}:1:1:0@{occurrence+measure-9}' for measure in range(9, 13)])
            first_next = f'P1:9:9:2:5:4@{occurrence}'
            self.assertLess(physical[held_id]['offTick'], logical[first_next]['performedOnTick'])
            self.assertEqual(physical[held_id]['rearmForEventID'], first_next)
            for measure in range(9, 13):
                attack_id = f'P1:{measure}:{measure}:2:5:4@{occurrence+measure-9}'
                event, stroke = logical[attack_id], physical[attack_id]
                self.assertEqual(event['performedOffTick']-event['writtenOffTick'], -480)
                self.assertTrue(any(p['kind'] == 'performanceOffset' for p in event['timingProvenance']))
                self.assertEqual(stroke['attackEventID'], event['id'])
                self.assertEqual(stroke['sourceID'], event['sourceNoteID'])
                self.assertEqual((stroke['staff'], stroke['voice']), (2, 5))
                self.assertEqual(stroke['handSourceEventID'], held_id)
                self.assertEqual(stroke['hand'], 'right')
                self.assertGreater(stroke['offTick'], event['performedOffTick'])
                self.assertEqual(stroke['release'], stroke['nativeRelease']+value['leadInSeconds'])
                self.assertEqual(stroke['release'], stroke['physicalRelease'])
                owners = {owner['noteEventID']: owner for owner in stroke['owners']}
                self.assertEqual(owners[held_id], {'noteEventID': held_id,
                                 'startTick': stroke['tick'], 'endTick': stroke['offTick']})
                self.assertEqual(owners[attack_id], {'noteEventID': attack_id,
                                 'startTick': stroke['tick'], 'endTick': event['performedOffTick']})
                if measure < 12:
                    next_id = f'P1:{measure+1}:{measure+1}:2:5:4@{occurrence+measure-8}'
                    self.assertEqual(stroke['rearmForEventID'], next_id)
                    self.assertLess(stroke['offTick'], logical[next_id]['performedOnTick'])
                else:
                    self.assertEqual(stroke['offTick'], held['performedOffTick'])
                    self.assertNotIn('rearmForEventID', stroke)
        rebuilt, candidate, report = self.probe(value, source=LEGACY_SOURCE, policy='native-source/v1')
        self.assertEqual(rebuilt.returncode, 0, rebuilt.stderr)
        self.assertEqual(json.loads(candidate.read_text())['notes'], value['notes'])
        self.assertEqual(json.loads(report.read_text())['issues'], [])

    def test_source_candidate_sound_off_uses_native_note_off_before_same_tick_pedal(self):
        quarter = self.native_note(duration=8, kind='quarter')
        rest = '<note><rest/><duration>16</duration><voice>1</voice><type>half</type><staff>1</staff></note>'
        for profile in ('generic-score-v1', 'r1-piano-physical-ownership-v6'):
            for offset in ('-0.25', '0', '0.25'):
                with self.subTest(profile=profile, pedal_down_offset=offset):
                    down = (f'<direction><offset sound="yes">{offset}</offset><staff>1</staff>'
                            '<sound damper-pedal="100"/></direction>')
                    up = '<direction><offset sound="yes">8</offset><staff>1</staff><sound damper-pedal="0"/></direction>'
                    notes = quarter + down + self.native_note('D', duration=8, kind='quarter') + up + rest
                    result, source, output = self.native_source_candidate(notes, profile=profile, tempo=60)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    value = json.loads(output.read_text())
                    first, second = value['notes']
                    self.assertEqual(first['release'], 2)
                    self.assertEqual(first['soundOff'], 4 if offset == '-0.25' else 2)
                    self.assertEqual(second['release'], 3)
                    self.assertEqual(second['soundOff'], 4)
                    reconstructed, _, _ = self.probe(value, source=source, policy='native-source/v1')
                    self.assertEqual(reconstructed.returncode, 0, reconstructed.stderr)
            with self.subTest(profile=profile, pedal_up_at_release=True):
                down = '<direction><staff>1</staff><sound damper-pedal="100"/></direction>'
                up = '<direction><staff>1</staff><sound damper-pedal="0"/></direction>'
                notes = down + quarter + up + self.native_note('D', duration=8, kind='quarter') + rest
                result, _, output = self.native_source_candidate(notes, profile=profile, tempo=60)
                self.assertEqual(result.returncode, 0, result.stderr)
                value = json.loads(output.read_text())
                self.assertEqual(value['notes'][0]['soundOff'], value['notes'][0]['release'])
                self.assertEqual(value['notes'][1]['soundOff'], value['notes'][1]['release'])

    def test_mechanical_sources_reject_recognized_tie_time_only_in_xml_and_mxl(self):
        cases = [('comment', None, None, False)]
        cases += [(f'{tag}-{value or "empty"}-{prefix}', tag, value, prefix)
                  for tag in ('tie', 'tied') for value in ('1', '') for prefix in (False, True)]
        for profile in ('generic-score-v1', 'r1-piano-physical-ownership-v6'):
            for format in ('partwise', 'timewise', 'utf16-partwise', 'utf16-timewise',
                           'mxl-partwise', 'mxl-timewise', 'mxl-utf16-partwise', 'mxl-utf16-timewise'):
                for label, tag, value, prefix in cases:
                    with self.subTest(profile=profile, format=format, case=label):
                        self.sequence += 1
                        folder = self.root / f'tie-attribute-{self.sequence}'
                        folder.mkdir()
                        note = self.native_note(duration=8, kind='quarter')
                        if tag is None:
                            note = '<!-- <tie time-only="1"/> -->' + note
                        else:
                            name = f'mx:{tag}' if prefix else tag
                            namespace = ' xmlns:mx="http://www.musicxml.org/ns/musicxml"' if prefix else ''
                            element = f'<{name}{namespace} type="start" time-only="{value}"/>'
                            note = note.replace('</duration>', '</duration>'+element, 1) if tag == 'tie' else note.replace('<notations>', '<notations>'+element, 1)
                        content = ('<attributes><divisions>8</divisions><time><beats>4</beats><beat-type>4</beat-type></time></attributes>'
                                   '<direction><sound tempo="60"/></direction>' + note
                                   + '<note><rest/><duration>24</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note>')
                        timewise = format.endswith('timewise')
                        root = 'score-timewise' if timewise else 'score-partwise'
                        body = f'<measure number="1"><part id="P1">{content}</part></measure>' if timewise else f'<part id="P1"><measure number="1">{content}</measure></part>'
                        document = (f'<{root} version="4.0"><part-list><score-part id="P1"><part-name>Guard contract</part-name></score-part></part-list>'
                                    + body + f'</{root}>')
                        xml = ('<?xml version="1.0" encoding="UTF-16"?>'+document).encode('utf-16') if 'utf16' in format else document.encode()
                        source = folder / ('source.mxl' if format.startswith('mxl') else 'source.musicxml')
                        if format.startswith('mxl'):
                            with zipfile.ZipFile(source, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
                                archive.writestr('META-INF/container.xml',
                                                 '<container><rootfiles><rootfile full-path="score/main.musicxml" media-type="application/vnd.recordare.musicxml+xml"/></rootfiles></container>')
                                archive.writestr('score/main.musicxml', xml)
                        else:
                            source.write_bytes(xml)
                        before = source.read_bytes()
                        output = folder / 'candidate.json'
                        result = self.run_tool(['--source-candidate', source, output, '--interpretation-profile', profile])
                        self.assertEqual(source.read_bytes(), before)
                        # The SDK retains qualified names in partwise input; its
                        # timewise conversion dispatches these elements by local name.
                        if tag is None or (prefix and not timewise):
                            self.assertEqual(result.returncode, 0, result.stderr)
                            notes = json.loads(output.read_text())['notes']
                            self.assertEqual(len(notes), 1)
                            self.assertEqual(notes[0]['midi'], 60)
                        else:
                            self.assertNotEqual(result.returncode, 0)
                            self.assertIn('cannot represent MusicXML tie time-only', result.stderr)
                            self.assertFalse(output.exists())

    def test_source_candidate_preserves_explicit_zero_and_generic_default(self):
        for profile in ('generic-score-v1', 'r1-piano-physical-ownership-v6'):
            with self.subTest(profile=profile):
                notes = self.native_note(attributes=' release="0"') + self.native_note()
                result, _, output = self.native_source_candidate(notes, profile=profile)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('physical-key-rearm-gap-missing' if profile == 'r1-piano-physical-ownership-v6'
                              else 'no positive native rearm window', result.stderr)
                self.assertFalse(output.exists())
        for profile in ('generic-score-v1', 'r1-piano-physical-ownership-v6'):
            for slurred in (False, True):
                with self.subTest(profile=profile, explicit_overlap=slurred):
                    start = '<slur type="start" number="1"/>' if slurred else ''
                    stop = '<slur type="stop" number="1"/>' if slurred else ''
                    notes = self.native_note(attributes=' release="0.25"', notations=start)
                    notes += self.native_note(notations=stop)
                    result, _, output = self.native_source_candidate(notes, profile=profile)
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn('physical-key-overlapping-logical-owners-unsupported' if profile == 'r1-piano-physical-ownership-v6'
                                  else 'Native transport changed ScorePerformancePlan onset/release', result.stderr)
                    self.assertFalse(output.exists())
        # A written positive offset across a different key does not use retrigger reduction.
        notes = self.native_note(attributes=' release="0.25"') + self.native_note('D')
        result, _, output = self.native_source_candidate(notes)
        self.assertEqual(result.returncode, 0, result.stderr)
        untouched = json.loads(output.read_text())['notes']
        self.assertGreater(untouched[0]['release'], untouched[1]['time'])
        self.assertEqual(untouched[0]['release'], untouched[0]['nativeRelease'] + 1)
        result, _, output = self.native_source_candidate(self.native_note() * 2, profile='generic-score-v1')
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(output.exists())
        notes = self.native_note(notations='<articulations><staccato/></articulations>') * 4
        result, _, output = self.native_source_candidate(notes)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertFalse(any(p.get('detail', '').startswith('piano-rearticulation:')
                             for n in json.loads(output.read_text())['logicalNotes'] for p in n['timingProvenance']))

    def test_source_candidate_plans_held_and_new_contacts_over_complete_mechanical_gates(self):
        held = self.native_note(duration=8, kind='quarter',
                                notations='<technical><fingering>1</fingering></technical>')
        rest = '<note><rest/><duration>1</duration><type>32nd</type><staff>1</staff></note>'
        notes = held + '<backup><duration>8</duration></backup>' + rest
        notes += self.native_note('E', notations='<technical><fingering>2</fingering></technical>')
        notes += self.native_note('G', notations='<technical><fingering>3</fingering></technical>')
        result, source, output = self.native_source_candidate(notes)
        self.assertEqual(result.returncode, 0, result.stderr)
        piece = json.loads(output.read_text())
        self.assertEqual([n['finger'] for n in piece['notes']], [1, 2, 3])
        self.assertTrue(all(n['fingeringSource'] == 'score' for n in piece['notes']))
        self.assertGreater(piece['notes'][0]['releaseEnd'], piece['notes'][2]['attackStart'])
        self.assertEqual(piece['notes'][0]['offTick'], piece['logicalNotes'][0]['writtenOffTick'])
        reconstructed, _, report = self.probe(piece, source=source, policy='native-source/v1')
        self.assertEqual(reconstructed.returncode, 0, reconstructed.stderr)
        self.assertEqual(json.loads(report.read_text())['issues'], [])

    def test_source_candidate_rejects_invalid_gates_profile_or_changed_native_release(self):
        result, source, output = self.native_source_candidate(self.native_note() * 4)
        self.assertEqual(result.returncode, 0, result.stderr)
        original = json.loads(output.read_text())
        variants = []
        missing = copy.deepcopy(original)
        del missing['notes'][0]['releaseEnd']
        variants.append(missing)
        reversed_gate = copy.deepcopy(original)
        reversed_gate['notes'][0]['attackStart'] = reversed_gate['notes'][0]['time']
        variants.append(reversed_gate)
        changed_native = copy.deepcopy(original)
        changed_native['notes'][0]['nativeRelease'] += .001
        variants.append(changed_native)
        wrong_profile = copy.deepcopy(original)
        wrong_profile['source']['interpretationProfile'] = 'generic-score-v1'
        variants.append(wrong_profile)
        for retired in ('r1-piano-rearticulation-v1', 'r1-piano-rearticulation-v2', 'r1-piano-rearticulation-v3', 'r1-piano-physical-ownership-v4'):
            retired_profile = copy.deepcopy(original)
            retired_profile['source']['interpretationProfile'] = retired
            variants.append(retired_profile)
        for piece in variants:
            result, candidate, _ = self.probe(piece, source=source, policy='native-source/v1')
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(candidate.exists())
        for profile in ('invented-profile', 'r1-piano-rearticulation-v1', 'r1-piano-rearticulation-v2', 'r1-piano-rearticulation-v3', 'r1-piano-physical-ownership-v4'):
            with self.subTest(profile=profile):
                unknown, _, candidate = self.native_source_candidate(self.native_note(), profile=profile)
                self.assertNotEqual(unknown.returncode, 0)
                self.assertIn('Unsupported interpretation profile', unknown.stderr)
                self.assertFalse(candidate.exists())

    def test_source_candidate_protects_existing_and_public_outputs(self):
        result, source, output = self.native_source_candidate(self.native_note())
        self.assertEqual(result.returncode, 0, result.stderr)
        original_bytes = output.read_bytes()
        for destination in (output, source, HISTORICAL_PERFORMANCE, REPO / 'Resources/Music' / 'must-not-publish-private-score.json'):
            result = self.run_tool(['--source-candidate', source, destination,
                                    '--interpretation-profile', 'r1-piano-physical-ownership-v6'])
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('new private candidate path', result.stderr)
        self.assertEqual(output.read_bytes(), original_bytes)
        self.assertFalse((REPO / 'Resources/Music' / 'must-not-publish-private-score.json').exists())

    def test_source_candidate_rejects_tie_start_release_but_allows_terminal_release(self):
        start = '<tie type="start"/>'
        middle = '<tie type="stop"/><tie type="start"/>'
        stop = '<tie type="stop"/>'
        for profile in ('generic-score-v1', 'r1-piano-physical-ownership-v6'):
            for position in ('start', 'middle', 'end'):
                for offset in ('-0.25', '0', '0.25'):
                    with self.subTest(profile=profile, position=position, release=offset):
                        notes = ''
                        for label, tie in (('start', start), ('middle', middle), ('end', stop)):
                            attributes = f' release="{offset}"' if label == position else ''
                            note = self.native_note(duration=4, kind='eighth', attributes=attributes)
                            notes += note.replace('</duration>', '</duration>' + tie, 1)
                        notes += self.native_note('D')
                        result, _, output = self.native_source_candidate(notes, profile=profile)
                        if position != 'end':
                            self.assertNotEqual(result.returncode, 0)
                            if profile == 'r1-piano-physical-ownership-v6':
                                self.assertIn('Native preparation failed at physicalKeyPlan', result.stderr)
                                self.assertIn('physical-key-tie-start-release-conflict', result.stderr)
                            else:
                                self.assertIn('R1 mechanical candidate has conflicting source timing', result.stderr)
                                self.assertIn('explicit release on a tie-start', result.stderr)
                            self.assertFalse(output.exists())
                        else:
                            self.assertEqual(result.returncode, 0, result.stderr)
                            value = json.loads(output.read_text())
                            self.assertEqual(len(value['notes']), 2)
                            held = value['notes'][0]
                            logical = next((n for n in value.get('logicalNotes', []) if n['id'] == held['id']), held)
                            self.assertEqual(held['offTick']-logical['writtenOffTick'], round(float(offset)*480))
                            self.assertEqual(held['release'], held['nativeRelease']+value['leadInSeconds'])


if __name__ == '__main__':
    unittest.main(verbosity=2)
