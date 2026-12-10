#!/usr/bin/env python3
"""Exercise the real offline executable and transfer snapshot CLI; never writes production files."""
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

ROOT = Path(__file__).resolve().parents[2]
BINARY = Path(sys.argv.pop(1)).resolve() if len(sys.argv) > 1 else None
PRODUCTION = ROOT / 'src/data/satie-gymnopedie-1.json'
LEGACY_SOURCE = ROOT / 'scores/satie-gymnopedie-1.performance.musicxml'
GEOMETRY = ROOT / 'public/assets/r1/piano-geometry.json'
TRANSFERS = ROOT / 'scores/satie-gymnopedie-1.wrist-transfers.json'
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
        cls.production_bytes = PRODUCTION.read_bytes()
        cls.constraints_bytes = TRANSFERS.read_bytes()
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
        self.assertEqual(PRODUCTION.read_bytes(), self.production_bytes)
        self.assertEqual(TRANSFERS.read_bytes(), self.constraints_bytes)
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

    def measured_release_preview(self, notes, mutate=None, sustain=True):
        value, _ = self.release_preview(notes, sustain=sustain)
        piece, report = self.transfer_fixture(value)
        # Nonzero synthetic wrist poses test the contract, not actual rig feasibility.
        for track in report['wristTracks']:
            for pose in track['poses']:
                pose['position'] = [.05, .78, .24]
        if mutate:
            mutate(report)
        by_onset = {(t['hand'], p['time']): p for t in report['wristTracks'] for p in t['poses']}
        for row in report['endpointValidation']['rows']:
            pose = by_onset[(row['hand'], row['onset'])]
            row['actualWrist'], row['actualRotation'] = pose['position'], pose['rotation']
        self.sequence += 1
        wrist = self.root / f'preview-wrists-{self.sequence}.json'
        converted = self.run_transfer(piece, report, wrist)
        self.assertEqual(converted.returncode, 0, converted.stderr)
        output = self.root / f'preview-measured-{self.sequence}.json'
        result = self.run_tool(['--fingering-probe', piece, output, '--release-wrists', wrist])
        self.assertEqual(result.returncode, 0, result.stderr)
        return value, json.loads(output.read_text()), piece, wrist, json.loads(wrist.read_text())

    def test_formal_v2_defers_fast_scale_trill_with_foreign_mechanical_contacts(self):
        cases = [
            [(m, 1+i*.1, 1+(i+1)*.1, i+1, 'right') for i, m in enumerate([60, 62, 64, 65, 67])],
            [(m, 1+i*.1, 1+(i+1)*.1, i+1, 'left') for i, m in enumerate([67, 65, 64, 62, 60])],
            [(60 if i%2 == 0 else 62, 1+i*.1, 1+i*.1+.06, 1 if i%2 == 0 else 2, 'right') for i in range(6)],
        ]
        for index, notes in enumerate(cases):
            with self.subTest(case=index):
                value, initialized = self.release_preview(notes, sustain=False)
                self.assertNotEqual(initialized['releaseInitialization']['status'], 'blocked')
                piece, report = self.transfer_fixture(value)
                before = piece.read_bytes()
                output = self.root / f'unsupported-fast-stroke-{index}.json'
                rejected = self.run_transfer(piece, report, output)
                self.assertNotEqual(rejected.returncode, 0)
                self.assertIn('overlapping mechanical', rejected.stderr.lower())
                self.assertFalse(output.exists())
                self.assertEqual(piece.read_bytes(), before)

    def test_formal_v2_rejects_held_even_with_small_actual_wrist_motion(self):
        for hand in ('left', 'right'):
            with self.subTest(hand=hand):
                pitches = [67, 65, 64] if hand == 'left' else [60, 62, 64]
                value, _ = self.release_preview([(pitches[0], 1, 1.6, 1, hand),
                    (pitches[1], 1.1, 1.18, 2, hand), (pitches[2], 1.2, 1.28, 3, hand)])
                piece, report = self.transfer_fixture(value)
                for track in report['wristTracks']:
                    for index, pose in enumerate(track['poses']):
                        pose['position'][0] += index * .005
                positions = {(t['hand'], p['time']): p['position'] for t in report['wristTracks'] for p in t['poses']}
                for row in report['endpointValidation']['rows']:
                    row['actualWrist'] = positions[(row['hand'], row['onset'])]
                output = self.root / f'unsupported-held-{hand}.json'
                rejected = self.run_transfer(piece, report, output)
                self.assertNotEqual(rejected.returncode, 0)
                self.assertIn('overlapping mechanical', rejected.stderr.lower())
                self.assertFalse(output.exists())

    def test_measured_common_wrist_keeps_nonzero_motion_after_actual_release(self):
        notes = [(60, 1, 1.04, 1, 'right'), (62, 1.2, 1.3, 2, 'right')]
        def move(report):
            pose = next(t for t in report['wristTracks'] if t['hand'] == 'right')['poses'][1]
            pose['position'][0] += .00002
            pose['rotation'] = [0, math.sin(.00005/2), 0, math.cos(.00005/2)]
        value, report, _, _, evidence = self.measured_release_preview(notes, move)
        preview = report['releaseInitialization']
        self.assertEqual(preview['status'], 'measured-release-preview-requires-fresh-full-clip', preview)
        previous = preview['notes'][0]
        self.assertEqual(previous['release'], value['notes'][0]['nativeRelease'])
        self.assertGreater(previous['transferWristDistanceMeters'], 0)
        self.assertGreater(previous['transferWristAngleRadians'], 0)
        incoming = next(t for t in evidence['tracks'] if t['hand'] == 'right')['poses'][1]
        self.assertEqual(incoming['upContactOccurrenceIDs'], ['fixture-1'])
        self.assertEqual(incoming['contactOccurrenceIDs'], ['fixture-1'])

    def test_common_up_wrist_does_not_exempt_same_finger_or_same_key_turnover(self):
        for label, midi, finger in [('same-finger', 62, 1), ('same-key', 60, 2)]:
            with self.subTest(case=label):
                notes = [(60, 1, 1.04, 1, 'right'), (midi, 1.125, 1.225, finger, 'right')]
                _, report, _, _, _ = self.measured_release_preview(notes)
                self.assertEqual(report['releaseInitialization']['status'], 'blocked')

    def test_phase_contact_identity_cannot_be_missing_empty_duplicated_or_an_old_union(self):
        value, _ = self.release_preview([(60, 1, 1.04, 1, 'right'), (62, 1.2, 1.3, 2, 'right')])
        piece, base = self.transfer_fixture(value)
        correct = self.root / 'correct-phase-tail.json'
        result = self.run_transfer(piece, base, correct)
        self.assertEqual(result.returncode, 0, result.stderr)
        original = correct.read_bytes()
        row_index = next(i for i, row in enumerate(base['endpointValidation']['rows'])
                         if row['onset'] == 1.2 and row['phase'] == 1)
        variants = [
            ('empty', lambda row: row.update(contactIDs=[], contacts=[])),
            ('missing-new', lambda row: row['contactIDs'].pop()),
            ('duplicate', lambda row: row['contactIDs'].append(row['contactIDs'][0])),
            ('stale-union', lambda row: (row['contactIDs'].append('fixture-0'),
                row['contacts'].append({'id': 'fixture-0', 'midi': 60, 'finger': 1, 'capGapMM': 0, 'targetSurfaceMM': 0}))),
        ]
        for label, mutate in variants:
            with self.subTest(case=label):
                report = copy.deepcopy(base)
                mutate(report['endpointValidation']['rows'][row_index])
                output = self.root / (label + '-phase-tail.json')
                rejected = self.run_transfer(piece, report, output)
                self.assertNotEqual(rejected.returncode, 0)
                self.assertFalse(output.exists())
                self.assertEqual(correct.read_bytes(), original)

    def test_measured_wrist_decoder_rejects_empty_or_stale_phase_contacts_and_same_resource(self):
        notes = [(60, 1, 1.1, 1, 'right'), (62, 1.3, 1.4, 2, 'right')]
        _, _, piece, wrist, evidence = self.measured_release_preview(notes)
        variants = [
            ('missing', lambda e: e['tracks'][1]['poses'][1].pop('contactOccurrenceIDs')),
            ('empty', lambda e: e['tracks'][1]['poses'][1].update(contactOccurrenceIDs=[])),
            ('wrong-phase', lambda e: e['tracks'][1]['poses'][1].update(upContactOccurrenceIDs=['fixture-0'])),
            ('unknown-id', lambda e: e['tracks'][1]['poses'][1]['contactOccurrenceIDs'].append('unmeasured')),
            ('stale-input', lambda e: e['performanceSource'].update(sha256='0'*64)),
        ]
        for label, mutate in variants:
            with self.subTest(case=label):
                bad = copy.deepcopy(evidence)
                mutate(bad)
                save(wrist, bad)
                output = self.root / (label + '-wrist-preview.json')
                result = self.run_tool(['--fingering-probe', piece, output, '--release-wrists', wrist])
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(json.loads(output.read_text())['releaseInitialization']['status'], 'blocked')

    def test_common_up_wrist_uses_the_actual_post_release_window(self):
        displacement, angle = [.000049/math.sqrt(3)]*3, .00009
        required = max(.000049/1.2, 1.875*.000049*1.25/2.5, 1.875*angle*1.25/6)
        for hand in ('left', 'right'):
            pitches = [67, 65] if hand == 'left' else [60, 62]
            for available, accepted in [(.0001, True), (.00001, False)]:
                with self.subTest(hand=hand, available=available):
                    notes = [(pitches[0], 1, 1.04, 1, hand), (pitches[1], 1.12+available, 1.22, 2, hand)]
                    def move(report):
                        pose = next(t for t in report['wristTracks'] if t['hand'] == hand)['poses'][1]
                        pose['position'] = [a+b for a, b in zip(pose['position'], displacement)]
                        pose['rotation'] = [0, math.sin(angle/2), 0, math.cos(angle/2)]
                    _, report, _, _, _ = self.measured_release_preview(notes, move)
                    preview = report['releaseInitialization']
                    self.assertEqual(preview['status'] != 'blocked', accepted, preview)
                    if accepted:
                        self.assertEqual(preview['notes'][0]['release'], 1.04)
                        self.assertAlmostEqual(preview['notes'][0]['transferAirSeconds'], required, places=9)

    def test_earlier_held_occurrence_must_survive_every_measured_phase(self):
        notes = [(60, 1, 1.6, 1, 'right'), (62, 1.1, 1.18, 2, 'right'), (64, 1.2, 1.28, 3, 'right')]
        value, _ = self.release_preview(notes)
        piece, base = self.transfer_fixture(value)
        for phase in (0, 1):
            with self.subTest(phase=phase):
                report = copy.deepcopy(base)
                row = next(r for r in report['endpointValidation']['rows'] if r['onset'] == 1.2 and r['phase'] == phase)
                row['contactIDs'].remove('fixture-0')
                row['contacts'] = [c for c in row['contacts'] if c['id'] != 'fixture-0']
                output = self.root / f'earlier-held-missing-{phase}.json'
                rejected = self.run_transfer(piece, report, output)
                self.assertNotEqual(rejected.returncode, 0)
                self.assertFalse(output.exists())
        _, piece, wrist, evidence, _ = self.formal_fixture(value)
        pose = next(t for t in evidence['tracks'] if t['hand'] == 'right')['poses'][2]
        pose['upContactOccurrenceIDs'].remove('fixture-0')
        pose['contactOccurrenceIDs'].remove('fixture-0')
        save(wrist, evidence)
        output = self.root / 'earlier-held-missing-swift.json'
        result = self.run_tool(['--fingering-probe', piece, output, '--release-wrists', wrist])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(output.read_text())['releaseInitialization']['status'], 'blocked')

    def test_release_diagnostic_protects_input_and_wrist_aliases(self):
        notes = [(60, 1, 1.1, 1, 'right'), (62, 1.3, 1.4, 2, 'right')]
        _, _, piece, wrist, _ = self.measured_release_preview(notes)
        for name, protected in (('performance', piece), ('wrists', wrist)):
            for kind in ('same', 'symbolic', 'hard'):
                with self.subTest(input=name, alias=kind):
                    output = protected if kind == 'same' else self.root / (name+'-'+kind+'.json')
                    if kind == 'symbolic':
                        output.symlink_to(protected)
                    elif kind == 'hard':
                        os.link(protected, output)
                    before = {p: p.read_bytes() for p in (piece, wrist, output)}
                    result = self.run_tool(['--fingering-probe', piece, output, '--release-wrists', wrist])
                    self.assertNotEqual(result.returncode, 0)
                    self.assertIn('must not replace', result.stderr)
                    self.assertEqual({p:p.read_bytes() for p in before}, before)
        keyboard_alias = self.root / 'captured-keyboard-alias.json'
        os.link(GEOMETRY, keyboard_alias)
        saved = GEOMETRY.read_bytes()
        result = self.run_tool(['--fingering-probe', piece, keyboard_alias, '--release-wrists', wrist])
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('must not replace', result.stderr)
        self.assertEqual(GEOMETRY.read_bytes(), saved)
        self.assertEqual(keyboard_alias.read_bytes(), saved)
        original = json.loads(piece.read_bytes())
        variants = [
            lambda v: v['notes'].reverse(),
            lambda v: v['notes'][0].update(nativeRelease=.9),
            lambda v: v['notes'][0].update(physicalRelease=1.05),
            lambda v: v['notes'][0].update(duration=.5),
        ]
        for index, mutate in enumerate(variants):
            with self.subTest(invalid_release_fact=index):
                value = copy.deepcopy(original)
                mutate(value)
                bad_input = save(self.root / f'invalid-release-facts-{index}.json', value)
                output = self.root / f'invalid-release-facts-{index}-report.json'
                rejected = self.run_tool(['--fingering-probe', bad_input, output, '--initialize-release'])
                self.assertEqual(rejected.returncode, 0, rejected.stderr)
                self.assertEqual(json.loads(output.read_text())['releaseInitialization']['status'], 'blocked')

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
        self.assertEqual([(n['id'], n['hand']) for n in candidate['notes']],
                         [(n['id'], n['hand']) for n in self.original['notes']])
        self.assertIn('releaseInitialization', candidate['source'])

    def test_initialized_input_still_requires_formal_measured_wrist_evidence(self):
        initial, candidate_path, _ = self.probe(initialize=True)
        self.assertEqual(initial.returncode, 0, initial.stderr)
        candidate = json.loads(candidate_path.read_text())
        # Synthetic complete wrist values test the CLI contract only, never movement quality.
        source, measured, wrist, evidence, _ = self.formal_fixture(candidate)
        output = self.root / 'measured-after-initialization.json'
        accepted = self.run_export(source, measured, wrist, output)
        self.assertEqual(accepted.returncode, 0, accepted.stderr)
        exported = json.loads(output.read_text())
        self.assertNotIn('releaseInitialization', exported['source'])
        self.assertEqual(exported['source']['transferGeometry']['motionContract'], MOTION_CONTRACT)
        saved = output.read_bytes()
        del evidence['tracks'][0]['poses'][0]['upRotation']
        save(wrist, evidence)
        rejected = self.run_export(source, measured, wrist, output)
        self.assertNotEqual(rejected.returncode, 0)
        self.assertEqual(output.read_bytes(), saved)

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
        source, measured, wrist, _, _ = self.formal_fixture(candidate, modified_source)
        formal = self.root / 'explicit-fingering-formal.json'
        exported = self.run_export(source, measured, wrist, formal)
        self.assertEqual(exported.returncode, 0, exported.stderr)
        for n in json.loads(formal.read_text())['notes']:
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
                source, measured, wrist, _, _ = self.formal_fixture(json.loads(output.read_text()))
                formal = self.root / f'explicit-{provenance}-formal.json'
                exported = self.run_export(source, measured, wrist, formal)
                self.assertEqual(exported.returncode, 0, exported.stderr)
                for n in json.loads(formal.read_text())['notes']:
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
        legacy = json.loads(self.production_bytes)
        self.assertEqual(len(legacy['notes']), 469)
        self.assertNotEqual(legacy['source']['sha256'], digest(LEGACY_SOURCE.read_bytes()))
        output, report = self.root / 'stale-satie.json', self.root / 'stale-satie-report.json'
        result = self.run_tool(['--hand-allocation-probe', LEGACY_SOURCE, PRODUCTION, GEOMETRY,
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
        (copied / 'tools').mkdir(parents=True)
        (copied / 'scores').mkdir()
        script = copied / 'tools/prepare_score.py'
        script.write_bytes((ROOT / 'tools/prepare_score.py').read_bytes())
        source = copied / 'scores/satie-gymnopedie-1.original.musicxml'
        original = (ROOT / 'scores/satie-gymnopedie-1.original.musicxml').read_bytes()
        source.write_bytes(original)
        output = copied / 'scores/satie-gymnopedie-1.performance.musicxml'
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
        outputs = [PRODUCTION, self.fixture_input, self.source, GEOMETRY, symlink]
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

    def test_mechanical_sources_reject_unrepresented_tie_time_only_in_xml_and_mxl(self):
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
                        if tag is None:
                            self.assertEqual(result.returncode, 0, result.stderr)
                            self.assertEqual(len(json.loads(output.read_text())['notes']), 1)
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
        for destination in (output, source, PRODUCTION, ROOT / 'public' / 'must-not-publish-private-score.json'):
            result = self.run_tool(['--source-candidate', source, destination,
                                    '--interpretation-profile', 'r1-piano-physical-ownership-v6'])
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('new private candidate path', result.stderr)
        self.assertEqual(output.read_bytes(), original_bytes)
        self.assertFalse((ROOT / 'public' / 'must-not-publish-private-score.json').exists())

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

    def transfer_fixture(self, value=None):
        if value is None:
            prepared, candidate, _ = self.probe(initialize=True)
            self.assertEqual(prepared.returncode, 0, prepared.stderr)
            value = json.loads(candidate.read_text())
        piece = save(self.root / 'fixture-performance.json', value)
        paths = {key: str(ROOT / key) for key in (
            'public/assets/r1/performer.glb', 'public/assets/r1/performer-rig.json',
            'public/assets/r1/piano.glb', 'public/assets/r1/piano-geometry.json',
            'src/scene/motion.ts', 'src/scene/handContact.ts', 'src/scene/handSelfContact.ts', 'src/scene/handSurfaces.ts', 'src/scene/expression.ts',
            'src/scene/pianoCollision.ts', 'tools/r1-assets/review-motion.ts',
            'tools/r1-assets/hand-frame-review.ts', 'tools/r1-assets/piano-surface-review.ts',
            'tools/r1-assets/glb-for-review.ts')}
        paths[str(piece)] = str(piece)
        tracks = []
        for hand in ('left', 'right'):
            times = sorted({n['time'] for n in value['notes'] if n['hand'] == hand})
            tracks.append({'hand': hand, 'poses': [
                {'time': time, 'position': [0, 0, 0],
                 'occurrenceIDs': [n['id'] for n in value['notes'] if n['hand'] == hand and n['time'] == time]}
                for time in times]})
        # Deliberately synthetic geometry for contract tests, never motion acceptance evidence.
        report = {'changedDuringRun': [], 'scoreNotes': len(value['notes']),
                  'performanceSource': {'path': str(piece), 'sha256': digest(piece.read_bytes())},
                  'hashes': {key: digest(Path(path).read_bytes()) for key, path in paths.items()},
                  'inputPaths': paths, 'wristTracks': tracks}

        rows = []
        for track in tracks:
            for pose in track['poses']:
                pose['rotation'] = [0, 0, 0, 1]
                for phase in (0, 1):
                    phase_time = pose['time'] - .035 + .035 * phase
                    active = [n for n in value['notes'] if n['hand'] == track['hand']
                              and n['time'] <= pose['time'] + 1e-8
                              and n['time'] - .035 <= phase_time + 1e-8
                              and n['release'] + .045 >= phase_time - 1e-8]
                    pose['upContactOccurrenceIDs' if phase == 0 else 'contactOccurrenceIDs'] = [n['id'] for n in active]
                    rows.append({'hand': track['hand'], 'onset': pose['time'],
                                 'time': phase_time, 'phase': phase,
                                 'occurrenceIDs': pose['occurrenceIDs'],
                                 'contactIDs': [n['id'] for n in active],
                                 'actualWrist': pose['position'], 'actualRotation': pose['rotation'],
                                 'wristResidualMM': 0,
                                 'contacts': [{'id': n['id'], 'midi': n['midi'], 'finger': n['finger'],
                                               'capGapMM': 0, 'targetSurfaceMM': 0} for n in active],
                                 'maxPositivePenetrationMM': 0, 'maxSurfaceWitnessDepthMM': 0,
                                 'unresolvedSurfaceTriangles': 0, 'fingerIntersectionPairs': 0})
        report['kind'] = 'endpoints'
        endpoint = save(self.root / 'fixture-endpoints.json', {
            'contractFixture': 'synthetic endpoint parameters, never motion-quality evidence',
            'performanceSHA256': digest(piece.read_bytes())})
        report['endpointSource'] = {'path': str(endpoint), 'sha256': digest(endpoint.read_bytes())}
        report['endpointValidation'] = {
            'kind': 'actual-glb-up-down', 'scope': 'paired-planned-wrists',
            'motionContract': copy.deepcopy(MOTION_CONTRACT),
            'thresholdsMM': {'capGap': .5, 'targetSurface': .5, 'penetration': .5, 'wrist': .05},
            'rows': rows, 'failureCount': 0, 'strokeMotionFailures': [], 'releaseEndpointFailures': []}
        return piece, report

    def run_transfer(self, piece, report, output):
        path = save(self.root / 'fixture-report.json', report)
        arguments = [sys.executable, str(ROOT / 'tools/prepare_transfers.py'), str(path), '--piece-file', str(piece)]
        if report.get('kind') == 'endpoints':
            arguments += ['--endpoint-file', str(self.root / 'fixture-endpoints.json')]
        if output is not None:
            arguments += ['--output', str(output)]
        return subprocess.run(arguments, cwd=ROOT, capture_output=True, text=True, timeout=30)

    def test_transfer_identity_and_explicit_temporary_output(self):
        piece, report = self.transfer_fixture()
        output = self.root / 'wrist.json'
        result = self.run_transfer(piece, report, output)
        self.assertEqual(result.returncode, 0, result.stderr)
        evidence = json.loads(output.read_text())
        self.assertEqual(evidence['schemaVersion'], 3)
        self.assertEqual(Path(evidence['performanceSource']['path']).resolve(), piece.resolve())
        self.assertEqual(evidence['performanceSource']['sha256'], report['performanceSource']['sha256'])
        self.assertNotIn('src/data/satie-gymnopedie-1.json', evidence['hashes'])
        # Formal export never silently chooses a performance input or allocation policy.
        result = self.run_tool([self.source, self.root / 'forbidden-normal-output.json', output])
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse((self.root / 'forbidden-normal-output.json').exists())
        legacy = copy.deepcopy(evidence)
        legacy['schemaVersion'] = 1
        legacy.pop('performanceSource')
        legacy_path = save(self.root / 'legacy-wrist.json', legacy)
        result = self.run_tool([self.source, self.root / 'legacy-output.json', legacy_path,
                                '--performance-input', piece, '--hand-policy', 'native-source/v1'])
        self.assertEqual(result.returncode, 1)
        self.assertIn('Regenerate wrist geometry', result.stderr)
        self.assertFalse((self.root / 'legacy-output.json').exists())
        self.assertNotEqual(self.run_transfer(piece, report, None).returncode, 0)
        self.assertNotEqual(self.run_transfer(piece, report, TRANSFERS).returncode, 0)
        prior = output.read_bytes()
        self.assertNotEqual(self.run_transfer(piece, report, output).returncode, 0)
        self.assertEqual(output.read_bytes(), prior)

    def test_stale_partial_and_mismatched_wrist_reports_are_rejected(self):
        piece, base = self.transfer_fixture()
        changes = [
            lambda r: r.update(changedDuringRun=['motion.ts']),
            lambda r: r.update(scoreNotes=6),
            lambda r: r['performanceSource'].update(sha256='0' * 64),
            lambda r: r['performanceSource'].update(path=str(PRODUCTION)),
            lambda r: r.pop('inputPaths'),
            lambda r: r['hashes'].update({'public/assets/r1/piano-geometry.json': '0' * 64}),
            lambda r: r['wristTracks'][0]['poses'].pop(),
            lambda r: r['wristTracks'][0]['poses'][0].update(position=[0, math.nan, 0]),
            lambda r: r['wristTracks'][0]['poses'][0].update(time=-1),
            lambda r: r['wristTracks'].append(copy.deepcopy(r['wristTracks'][0])),
            lambda r: r['wristTracks'][0]['poses'].reverse(),
            lambda r: r['wristTracks'][0]['poses'][0].update(occurrenceIDs=[]),
            lambda r: r['wristTracks'][0]['poses'][0]['occurrenceIDs'].append(r['wristTracks'][0]['poses'][0]['occurrenceIDs'][0]),
        ]
        for index, change in enumerate(changes):
            with self.subTest(case=index):
                report = copy.deepcopy(base)
                change(report)
                output = self.root / f'invalid-{index}.json'
                self.assertNotEqual(self.run_transfer(piece, report, output).returncode, 0)
                self.assertFalse(output.exists())



    def formal_fixture(self, candidate=None, source_path=None):
        source_path = self.source if source_path is None else source_path
        if candidate is None:
            prepared, candidate_path, _ = self.probe(initialize=True)
            self.assertEqual(prepared.returncode, 0, prepared.stderr)
            candidate = json.loads(candidate_path.read_text())
        piece, report = self.transfer_fixture(candidate)
        source = self.root / 'formal-source.musicxml'
        source.write_bytes(source_path.read_bytes())
        evidence = {
            'schemaVersion': 3,
            'evidenceKind': 'endpoints',
            'motionContract': copy.deepcopy(MOTION_CONTRACT),
            'performanceSource': {'path': '/missing/original/performance.json', 'sha256': digest(piece.read_bytes())},
            'sourceReportSHA256': digest(json.dumps(report).encode()),
            'hashes': report['hashes'],
            'tracks': [{'hand': t['hand'], 'poses': [
                {'sourceTime': p['time'], 'position': p['position'], 'upPosition': p['position'],
                 'rotation': p['rotation'], 'upRotation': p['rotation'], 'occurrenceIDs': p['occurrenceIDs'],
                 'upContactOccurrenceIDs': p['upContactOccurrenceIDs'], 'contactOccurrenceIDs': p['contactOccurrenceIDs']}
                for p in t['poses']]} for t in report['wristTracks']],
        }
        wrist = save(self.root / 'formal-wrist.json', evidence)
        return source, piece, wrist, evidence, candidate

    def run_export(self, source, piece, wrist, output, policy='wide-chord-highest-note/v1'):
        return self.run_tool([source, output, wrist, '--performance-input', piece, '--hand-policy', policy])

    def test_formal_export_preserves_selected_allocation_by_explicit_input(self):
        probe, candidate_path, _ = self.probe(initialize=True)
        self.assertEqual(probe.returncode, 0, probe.stderr)
        candidate = json.loads(candidate_path.read_text())
        piece, report = self.transfer_fixture(candidate)
        evidence = {
            'schemaVersion': 3,
            'evidenceKind': 'endpoints',
            'motionContract': copy.deepcopy(MOTION_CONTRACT),
            'performanceSource': {'path': '/missing/original/performance.json', 'sha256': digest(piece.read_bytes())},
            'sourceReportSHA256': digest(json.dumps(report).encode()),
            'hashes': report['hashes'],
            'tracks': [{'hand': t['hand'], 'poses': [
                {'sourceTime': p['time'], 'position': p['position'], 'upPosition': p['position'],
                 'rotation': p['rotation'], 'upRotation': p['rotation'], 'occurrenceIDs': p['occurrenceIDs'],
                 'upContactOccurrenceIDs': p['upContactOccurrenceIDs'], 'contactOccurrenceIDs': p['contactOccurrenceIDs']}
                for p in t['poses']]} for t in report['wristTracks']],
        }
        wrist = save(self.root / 'formal-wrist.json', evidence)
        output = self.root / 'formal-performance.json'
        result = self.run_tool([self.source, output, wrist, '--performance-input', piece,
                                '--hand-policy', 'wide-chord-highest-note/v1'])
        self.assertEqual(result.returncode, 0, result.stderr)
        exported = json.loads(output.read_text())
        self.assertEqual([(n['id'], n['hand']) for n in exported['notes']],
                         [(n['id'], n['hand']) for n in candidate['notes']])
        self.assertEqual(len(exported['source']['handAllocation']['transferredOccurrenceIDs']), 4)
        self.assertFalse(exported['source']['unplannedFingerings'])
        self.assertFalse(exported['source']['releaseIssues'])
        for before, after in zip(candidate['notes'], exported['notes']):
            for key in ('id', 'sourceID', 'staff', 'voice', 'time', 'nativeTime', 'nativeRelease',
                        'soundOff', 'midi', 'tick', 'offTick', 'writtenOnTick', 'writtenOffTick'):
                self.assertEqual(before[key], after[key], (before['id'], key))

    def test_copied_report_rebuilds_without_original_absolute_paths(self):
        piece, report = self.transfer_fixture()
        copied = self.root / 'clean-copy'
        copied.mkdir()
        copied_piece = copied / 'performance.json'
        copied_piece.write_bytes(piece.read_bytes())
        original_path = report['performanceSource']['path']
        report['performanceSource']['path'] = '/missing/old-checkout/performance.json'
        report['inputPaths'] = {
            key: '/missing/old-checkout/performance.json' if path == original_path
            else '/missing/old-checkout/' + key
            for key, path in report['inputPaths'].items()
        }
        piece.unlink()
        output = copied / 'wrist.json'
        result = self.run_transfer(copied_piece, report, output)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(json.loads(output.read_text())['performanceSource']['sha256'],
                         digest(copied_piece.read_bytes()))



    def test_formal_native_policy_remains_explicit_and_reproducible(self):
        prepared, candidate, _ = self.probe(policy='native-source/v1', initialize=True)
        self.assertEqual(prepared.returncode, 0, prepared.stderr)
        source, piece, wrist, _, _ = self.formal_fixture(json.loads(candidate.read_text()))
        output = self.root / 'native-formal.json'
        result = self.run_export(source, piece, wrist, output, 'native-source/v1')
        self.assertEqual(result.returncode, 0, result.stderr)
        rebuilt = json.loads(output.read_text())
        self.assertEqual(rebuilt['source']['handAllocation']['policy'], 'native-source/v1')
        self.assertEqual(rebuilt['source']['handAllocation']['transferredOccurrenceIDs'], [])
        self.assertEqual([(n['id'], n['hand']) for n in rebuilt['notes']],
                         [(n['id'], n['hand']) for n in self.original['notes']])
        self.assertTrue(all(n.get('finger') in range(1, 6) for n in rebuilt['notes']))

    def test_formal_rebuild_from_clean_copies_after_original_inputs_are_removed(self):
        source, piece, wrist, _, candidate = self.formal_fixture()
        clean = self.root / 'clean-formal-rebuild'
        clean.mkdir()
        copies = []
        for original, name in ((source, 'score.musicxml'), (piece, 'performance.json'), (wrist, 'wrists.json')):
            copied = clean / name
            copied.write_bytes(original.read_bytes())
            copies.append(copied)
            original.unlink()
        output = clean / 'rebuilt.json'
        result = self.run_export(*copies, output)
        self.assertEqual(result.returncode, 0, result.stderr)
        rebuilt = json.loads(output.read_text())
        self.assertEqual([(n['id'], n['hand']) for n in rebuilt['notes']],
                         [(n['id'], n['hand']) for n in candidate['notes']])
        self.assertEqual(rebuilt['source']['transferGeometry']['baselineScoreSHA256'], digest(copies[1].read_bytes()))
        self.assertTrue(rebuilt['source']['motionEvidenceInvalidation']['requiresFreshWristAndClip'])

    def test_formal_stale_wrong_notes_and_geometry_fail_without_changing_output(self):
        source, piece, wrist, evidence, candidate = self.formal_fixture()
        output = self.root / 'existing-formal-output.json'
        sentinel = b'previous complete output stays intact\n'
        output.write_bytes(sentinel)
        cases = [
            ('wrong-performance-bytes', lambda p, w: p['notes'][0].update(velocity=.9), False, 'wide-chord-highest-note/v1'),
            ('forged-native-voice', lambda p, w: p['notes'][0].update(voice=99), True, 'wide-chord-highest-note/v1'),
            ('forged-native-release', lambda p, w: p['notes'][0].update(nativeRelease=99), True, 'wide-chord-highest-note/v1'),
            ('contradictory-actual-hand', lambda p, w: p['notes'][0].update(performanceHandAssignment={'hand': 'left' if p['notes'][0]['hand'] == 'right' else 'right', 'provenance': 'heuristic'}), True, 'wide-chord-highest-note/v1'),
            ('stale-wrist-hash', lambda p, w: w['performanceSource'].update(sha256='0' * 64), False, 'wide-chord-highest-note/v1'),
            ('wrong-key-geometry', lambda p, w: w['hashes'].update({'public/assets/r1/piano-geometry.json': '0' * 64}), False, 'wide-chord-highest-note/v1'),
            ('wrong-performer-geometry', lambda p, w: w['hashes'].update({'public/assets/r1/performer.glb': '0' * 64}), False, 'wide-chord-highest-note/v1'),
            ('missing-wrist-occurrences', lambda p, w: w['tracks'][0]['poses'].pop(), False, 'wide-chord-highest-note/v1'),
            ('duplicate-wrist-hand', lambda p, w: w['tracks'].append(copy.deepcopy(w['tracks'][0])), False, 'wide-chord-highest-note/v1'),
            ('wrong-wrist-hand', lambda p, w: w['tracks'][0].update(hand='right'), False, 'wide-chord-highest-note/v1'),
            ('wrong-wrist-time', lambda p, w: w['tracks'][0]['poses'][0].update(sourceTime=-1), False, 'wide-chord-highest-note/v1'),
            ('nonfinite-wrist-position', lambda p, w: w['tracks'][0]['poses'][0].update(position=[0, math.nan, 0]), False, 'wide-chord-highest-note/v1'),
            ('impossible-wrist-travel', lambda p, w: w['tracks'][0]['poses'][1].update(position=[100, 0, 0]), False, 'wide-chord-highest-note/v1'),
            ('old-wrist-schema', lambda p, w: w.update(schemaVersion=1), False, 'wide-chord-highest-note/v1'),
            ('native-policy-cannot-reset-selected-hands', lambda p, w: None, False, 'native-source/v1'),
            ('unknown-policy', lambda p, w: None, False, 'guess'),
        ]
        for label, mutate, refresh_hash, policy in cases:
            with self.subTest(case=label):
                value, geometry = copy.deepcopy(candidate), copy.deepcopy(evidence)
                mutate(value, geometry)
                save(piece, value)
                if refresh_hash:
                    geometry['performanceSource']['sha256'] = digest(piece.read_bytes())
                save(wrist, geometry)
                result = self.run_export(source, piece, wrist, output, policy)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertEqual(output.read_bytes(), sentinel)
        # A failure must be recoverable with the same explicit output, not a filename-based prohibition.
        save(piece, candidate)
        save(wrist, evidence)
        recovery = self.run_export(source, piece, wrist, output)
        self.assertEqual(recovery.returncode, 0, recovery.stderr)
        self.assertNotEqual(output.read_bytes(), sentinel)

    def test_formal_output_cannot_replace_frozen_input_or_its_aliases(self):
        source, piece, wrist, _, _ = self.formal_fixture()
        for protected in (source, wrist, GEOMETRY):
            with self.subTest(path=str(protected)):
                before = protected.read_bytes()
                result = self.run_export(source, piece, wrist, protected)
                self.assertNotEqual(result.returncode, 0)
                self.assertEqual(protected.read_bytes(), before)
        for kind in ('same-path', 'symlink', 'hardlink'):
            with self.subTest(alias=kind):
                source, piece, wrist, _, _ = self.formal_fixture()
                if kind == 'same-path':
                    output = piece
                else:
                    output = self.root / (kind + '.json')
                    if kind == 'symlink':
                        output.symlink_to(piece)
                    else:
                        os.link(piece, output)
                snapshots = {p: p.read_bytes() for p in (source, piece, wrist, output)}
                result = self.run_export(source, piece, wrist, output)
                self.assertNotEqual(result.returncode, 0, 'Frozen input must not be an output target')
                self.assertIn('Output must not replace', result.stderr)
                for path, before in snapshots.items():
                    self.assertEqual(path.read_bytes(), before)

    def test_transfer_rebuild_in_clean_checkout_uses_explicit_clip_bytes(self):
        piece, report = self.transfer_fixture()
        clean = self.root / 'copied-checkout'
        script = clean / 'tools/prepare_transfers.py'
        script.parent.mkdir(parents=True)
        for dependency in ('prepare_transfers.py', 'mechanical_events.py'):
            (script.parent / dependency).write_bytes((ROOT / 'tools' / dependency).read_bytes())
        for key in report['hashes']:
            if Path(key).is_absolute():
                continue
            copied = clean / key
            copied.parent.mkdir(parents=True, exist_ok=True)
            copied.write_bytes((ROOT / key).read_bytes())
        copied_piece, copied_clip = clean / 'selected.json', clean / 'selected-clip.json'
        copied_piece.write_bytes(piece.read_bytes())
        copied_clip.write_bytes(b'{"contractFixture": "synthetic clip identity, not motion acceptance"}\n')
        old_piece = report['performanceSource']['path']
        report['performanceSource']['path'] = '/missing/retired-checkout/selected.json'
        report['inputPaths'] = {
            key: '/missing/retired-checkout/selected.json' if path == old_piece else '/missing/retired-checkout/' + key
            for key, path in report['inputPaths'].items()
        }
        clip_key = 'public/assets/r1/recital-motion.json'
        report.pop('endpointSource')
        report['kind'] = 'motion'
        report['hashes'][clip_key] = digest(copied_clip.read_bytes())
        report['inputPaths'][clip_key] = '/missing/retired-checkout/selected-clip.json'
        piece.unlink()
        report_path = save(clean / 'motion-report.json', report)
        output = clean / 'wrist.json'
        arguments = [sys.executable, str(script), str(report_path), '--piece-file', str(copied_piece),
                     '--clip-file', str(copied_clip), '--output', str(output)]
        result = subprocess.run(arguments, cwd=clean, capture_output=True, text=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        evidence = json.loads(output.read_text())
        self.assertEqual(evidence['hashes'][clip_key], digest(copied_clip.read_bytes()))
        copied_clip.write_bytes(b'wrong clip bytes')
        rejected = clean / 'rejected.json'
        arguments[-1] = str(rejected)
        failure = subprocess.run(arguments, cwd=clean, capture_output=True, text=True, timeout=30)
        self.assertNotEqual(failure.returncode, 0)
        self.assertIn('Stale motion evidence', failure.stderr)
        self.assertFalse(rejected.exists())



    def test_endpoint_evidence_requires_actual_paired_complete_surfaces(self):
        piece, base = self.transfer_fixture()
        cases = [
            ('missing-validation', lambda r: r.pop('endpointValidation')),
            ('unpaired-body', lambda r: r['endpointValidation'].update(scope='opposite-wrist-bind')),
            ('unknown-kind', lambda r: r.update(kind='diagnostic-endpoints')),
            ('relaxed-threshold', lambda r: r['endpointValidation']['thresholdsMM'].update(capGap=5)),
            ('missing-phase', lambda r: r['endpointValidation']['rows'].pop()),
            ('duplicate-phase', lambda r: r['endpointValidation']['rows'].append(copy.deepcopy(r['endpointValidation']['rows'][0]))),
            ('wrong-phase-time', lambda r: r['endpointValidation']['rows'][0].update(time=0)),
            ('wrong-wrist', lambda r: r['endpointValidation']['rows'][1].update(actualWrist=[.1, 0, 0])),
            ('wrong-rotation', lambda r: r['endpointValidation']['rows'][1].update(actualRotation=[0, 1, 0, 0])),
            ('missing-contact', lambda r: r['endpointValidation']['rows'][0]['contacts'].pop()),
            ('wrong-contact-finger', lambda r: r['endpointValidation']['rows'][0]['contacts'][0].update(finger=9)),
            ('missing-finite-cap', lambda r: r['endpointValidation']['rows'][0]['contacts'][0].update(capGapMM=None)),
            ('air-gap', lambda r: r['endpointValidation']['rows'][0]['contacts'][0].update(capGapMM=.501)),
            ('skin-fit', lambda r: r['endpointValidation']['rows'][0]['contacts'][0].update(targetSurfaceMM=.501)),
            ('wrist-reach', lambda r: r['endpointValidation']['rows'][0].update(wristResidualMM=.051)),
            ('point-penetration', lambda r: r['endpointValidation']['rows'][0].update(maxPositivePenetrationMM=.501)),
            ('surface-penetration', lambda r: r['endpointValidation']['rows'][0].update(maxSurfaceWitnessDepthMM=.501)),
            ('unresolved-triangle', lambda r: r['endpointValidation']['rows'][0].update(unresolvedSurfaceTriangles=1)),
            ('finger-crossing', lambda r: r['endpointValidation']['rows'][0].update(fingerIntersectionPairs=1)),
            ('failed-summary', lambda r: r['endpointValidation'].update(failureCount=1)),
            ('missing-solver-identity', lambda r: (r['hashes'].pop('src/scene/handContact.ts'), r['inputPaths'].pop('src/scene/handContact.ts'))),
        ]
        for label, mutate in cases:
            with self.subTest(case=label):
                report = copy.deepcopy(base)
                mutate(report)
                output = self.root / (label + '.json')
                result = self.run_transfer(piece, report, output)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertFalse(output.exists())


    def test_endpoint_bytes_are_explicit_portable_and_not_a_runtime_clip(self):
        piece, report = self.transfer_fixture()
        endpoint = self.root / 'fixture-endpoints.json'
        copied = self.root / 'portable-endpoints'
        copied.mkdir()
        copied_piece, copied_endpoint = copied / 'performance.json', copied / 'endpoints.json'
        copied_piece.write_bytes(piece.read_bytes())
        copied_endpoint.write_bytes(endpoint.read_bytes())
        report['endpointSource']['path'] = '/missing/retired/endpoints.json'
        old_piece = report['performanceSource']['path']
        report['performanceSource']['path'] = '/missing/retired/performance.json'
        report['inputPaths'] = {key: '/missing/retired/performance.json' if path == old_piece else path
                                for key, path in report['inputPaths'].items()}
        piece.unlink()
        endpoint.unlink()
        report_file = save(copied / 'report.json', report)
        output = copied / 'wrists.json'
        base = [sys.executable, str(ROOT / 'tools/prepare_transfers.py'), str(report_file),
                '--piece-file', str(copied_piece)]
        success = subprocess.run(base + ['--endpoint-file', str(copied_endpoint), '--output', str(output)],
                                 cwd=ROOT, text=True, capture_output=True, timeout=30)
        self.assertEqual(success.returncode, 0, success.stderr)
        result = json.loads(output.read_text())
        self.assertEqual(result['evidenceKind'], 'endpoints')
        self.assertEqual(result['endpointSource']['sha256'], digest(copied_endpoint.read_bytes()))
        before = output.read_bytes()
        failures = [
            ('missing-explicit-endpoint', [], 'explicit --endpoint-file'),
            ('clip-cannot-substitute', ['--clip-file', str(copied_endpoint)], 'masquerade'),
        ]
        for name, arguments, reason in failures:
            result = subprocess.run(base + arguments + ['--output', str(copied / (name + '.json'))],
                                    cwd=ROOT, text=True, capture_output=True, timeout=30)
            self.assertNotEqual(result.returncode, 0)
            self.assertIn(reason, result.stderr)
            self.assertFalse((copied / (name + '.json')).exists())
        copied_endpoint.write_bytes(b'changed saved endpoint parameters')
        rejected = copied / 'wrong-endpoint-bytes.json'
        result = subprocess.run(base + ['--endpoint-file', str(copied_endpoint), '--output', str(rejected)],
                                cwd=ROOT, text=True, capture_output=True, timeout=30)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Endpoint source bytes', result.stderr)
        self.assertFalse(rejected.exists())
        self.assertEqual(output.read_bytes(), before)

    def run_fixed_point_check(self, source, piece, wrist, policy='wide-chord-highest-note/v1'):
        # An older executable treats the new sentinel as a filename; keep red tests inside scratch.
        return subprocess.run([str(BINARY), str(source), '--check-only', str(wrist),
                               '--performance-input', str(piece), '--hand-policy', policy],
                              cwd=self.root, text=True, capture_output=True, timeout=90)

    def test_measured_fingering_cannot_change_before_release_rebuild(self):
        source, piece, wrist, evidence, candidate = self.formal_fixture()
        candidate['notes'][0]['finger'] = 1 if candidate['notes'][0]['finger'] != 1 else 5
        save(piece, candidate)
        evidence['performanceSource']['sha256'] = digest(piece.read_bytes())
        save(wrist, evidence)
        output = self.root / 'retained-output.json'
        sentinel = b'keep earlier complete output'
        output.write_bytes(sentinel)
        result = self.run_export(source, piece, wrist, output)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn('measured hand/finger', result.stderr)
        self.assertEqual(output.read_bytes(), sentinel)

    def test_check_only_rejects_unsettled_contacts_without_writing(self):
        source, piece, wrist, evidence, _ = self.motion_formal_fixture()
        # Make the measured turn require more release time than key-only initialization.
        # The small source otherwise happens to be a fixed point at zero wrist motion.
        following = next(p for t in evidence['tracks'] for p in t['poses']
                         if 'P1:3:3:1:1:1@2' in p['occurrenceIDs'])
        rotation = [0, math.sin(.8/2), 0, math.cos(.8/2)]
        following.update(rotation=rotation, upRotation=rotation)
        save(wrist, evidence)
        before = {path: path.read_bytes() for path in (source, piece, wrist)}
        result = self.run_fixed_point_check(source, piece, wrist)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn('fixed point', result.stderr.lower())
        self.assertFalse((self.root / '--check-only').exists())
        self.assertEqual({path: path.read_bytes() for path in before}, before)

    def test_check_only_stable_motion_facts_preserve_exact_input_bytes(self):
        source, piece, wrist, _, _ = self.formal_fixture()
        output = self.root / 'first-rebuild.json'
        exported = self.run_export(source, piece, wrist, output)
        self.assertEqual(exported.returncode, 0, exported.stderr)
        source, piece, wrist, _, _ = self.formal_fixture(json.loads(output.read_text()))
        before = {path: path.read_bytes() for path in (source, piece, wrist, output)}
        result = self.run_fixed_point_check(source, piece, wrist)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Fixed point verified', result.stdout)
        self.assertFalse((self.root / '--check-only').exists())
        self.assertEqual({path: path.read_bytes() for path in before}, before)


    def motion_formal_fixture(self, candidate=None):
        source, piece, wrist, evidence, candidate = self.formal_fixture(candidate)
        evidence['motionContract'] = copy.deepcopy(MOTION_CONTRACT)
        for track in evidence['tracks']:
            for pose in track['poses']:
                pose.update(upPosition=list(pose['position']),
                            rotation=[0, 0, 0, 1], upRotation=[0, 0, 0, 1])
        save(wrist, evidence)
        return source, piece, wrist, evidence, candidate

    def test_motion_snapshot_retains_actual_two_phase_rotation(self):
        piece, report = self.transfer_fixture()
        report['endpointValidation']['motionContract'] = copy.deepcopy(MOTION_CONTRACT)
        output = self.root / 'motion-wrists.json'
        result = self.run_transfer(piece, report, output)
        self.assertEqual(result.returncode, 0, result.stderr)
        evidence = json.loads(output.read_text())
        self.assertEqual(evidence['schemaVersion'], 3)
        self.assertEqual(evidence['motionContract'], MOTION_CONTRACT)
        for track in evidence['tracks']:
            for pose in track['poses']:
                self.assertEqual(pose['upPosition'], pose['position'])
                self.assertEqual(pose['rotation'], [0, 0, 0, 1])
                self.assertEqual(pose['upRotation'], [0, 0, 0, 1])

    def test_motion_snapshot_canonicalizes_the_measured_phase_at_tolerance_boundary(self):
        piece, report = self.transfer_fixture()
        # A track copy may differ by its allowed 1e-8 m readback tolerance.
        # Canonicalize actual nonzero stroke motion rather than retaining the copied track value.
        report['wristTracks'][0]['poses'][0]['position'] = [-5e-9, 0, 0]
        report['endpointValidation']['rows'][0]['actualWrist'] = [.00005, 0, 0]
        wrist = self.root / 'canonical-phase-wrists.json'
        result = self.run_transfer(piece, report, wrist)
        self.assertEqual(result.returncode, 0, result.stderr)
        output = self.root / 'canonical-phase-performance.json'
        result = self.run_export(self.source, piece, wrist, output)
        self.assertEqual(result.returncode, 0, result.stderr)
        pose = json.loads(wrist.read_text())['tracks'][0]['poses'][0]
        self.assertEqual(pose['position'], [0, 0, 0])
        self.assertEqual(pose['upPosition'], [.00005, 0, 0])

    def test_motion_snapshot_rejects_excess_stroke_speed_or_wrong_contract(self):
        piece, base = self.transfer_fixture()
        base['endpointValidation']['motionContract'] = copy.deepcopy(MOTION_CONTRACT)
        cases = [
            ('excess-attack-rotation', lambda r: r['endpointValidation']['rows'][0].update(
                actualRotation=[0, math.sin(.1 / 2), 0, math.cos(.1 / 2)])),
            ('excess-attack-translation', lambda r: r['endpointValidation']['rows'][0].update(
                actualWrist=[.05, 0, 0])),
            ('missing-contract', lambda r: r['endpointValidation'].pop('motionContract')),
            ('missing-stroke-result', lambda r: r['endpointValidation'].pop('strokeMotionFailures')),
            ('invalid-stroke-result', lambda r: r['endpointValidation'].update(strokeMotionFailures=0)),
            ('reported-stroke-failure', lambda r: r['endpointValidation'].update(strokeMotionFailures=[{'failed': True}])),
            ('missing-release-result', lambda r: r['endpointValidation'].pop('releaseEndpointFailures')),
            ('invalid-release-result', lambda r: r['endpointValidation'].update(releaseEndpointFailures={})),
            ('reported-release-failure', lambda r: r['endpointValidation'].update(releaseEndpointFailures=[{'failed': True}])),
            ('music-seconds-as-wall', lambda r: r['endpointValidation']['motionContract'].update(maximumPlaybackRate=1)),
            ('old-component-linear-gate', lambda r: r['endpointValidation']['motionContract'].update(maximumLinearMetersPerSecond=4)),
            ('old-component-angular-gate', lambda r: r['endpointValidation']['motionContract'].update(maximumAngularRadiansPerSecond=9)),
        ]
        for label, mutate in cases:
            with self.subTest(case=label):
                report = copy.deepcopy(base)
                mutate(report)
                output = self.root / (label + '.json')
                result = self.run_transfer(piece, report, output)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertFalse(output.exists())

    def test_formal_motion_budget_uses_lift_rotation_and_worst_playback_rate(self):
        source, piece, wrist, original, candidate = self.motion_formal_fixture()
        first_id, next_id = 'P1:3:3:1:1:0@2', 'P1:3:3:1:1:1@2'
        before = {n['id']: n for n in candidate['notes']}
        baseline = self.root / 'zero-motion.json'
        result = self.run_export(source, piece, wrist, baseline)
        self.assertEqual(result.returncode, 0, result.stderr)
        baseline_notes = {n['id']: n for n in json.loads(baseline.read_text())['notes']}
        key_x = {k['midi']: k['x'] for k in self.original_geometry['keys']}
        key_distance = abs(key_x[before[first_id]['midi']] - key_x[before[next_id]['midi']])
        cases = [
            ('rotation', [0, 0, 0], .8),
            ('lift-aware-linear', [.12, .16, .08], 0),
            ('combined-max', [.12, .16, .08], 1.1),
        ]
        for label, position, angle in cases:
            with self.subTest(case=label):
                evidence = copy.deepcopy(original)
                selected = next(p for t in evidence['tracks'] for p in t['poses'] if next_id in p['occurrenceIDs'])
                rotation = [0, math.sin(angle / 2), 0, math.cos(angle / 2)]
                selected.update(position=position, upPosition=position, rotation=rotation, upRotation=rotation)
                save(wrist, evidence)
                output = self.root / (label + '.json')
                result = self.run_export(source, piece, wrist, output)
                self.assertEqual(result.returncode, 0, result.stderr)
                notes = {n['id']: n for n in json.loads(output.read_text())['notes']}
                d = math.sqrt(sum(v * v for v in position))
                lift = min(.028, .15 * d)
                derivative_bound = math.sqrt(position[0] ** 2 + position[2] ** 2
                                             + (abs(position[1]) + math.pi * lift) ** 2)
                air = max(.045 + max(key_distance, d) / 1.2,
                          1.875 * derivative_bound * 1.25 / 2.5,
                          1.875 * angle * 1.25 / 6)
                expected = before[next_id]['time'] - .080 - air
                self.assertAlmostEqual(notes[first_id]['release'], expected, places=8)
                self.assertAlmostEqual(notes[first_id]['transferAirSeconds'], air, places=8)
                self.assertAlmostEqual(notes[first_id]['transferWristAngleRadians'], angle, places=8)
                for identity, note in notes.items():
                    self.assertEqual(note['time'], before[identity]['time'])
                    self.assertEqual(note['soundOff'], before[identity]['soundOff'])
                    if identity not in (first_id, next_id):
                        self.assertEqual(note['release'], baseline_notes[identity]['release'])

    def test_formal_motion_rejects_missing_invalid_or_excess_stroke_evidence_atomically(self):
        source, piece, wrist, original, _ = self.motion_formal_fixture()
        cases = [
            ('legacy-schema', lambda e: e.update(schemaVersion=2)),
            ('missing-motion-contract', lambda e: e.pop('motionContract')),
            ('wrong-wall-rate', lambda e: e['motionContract'].update(maximumPlaybackRate=1)),
            ('missing-rotation', lambda e: e['tracks'][0]['poses'][0].pop('rotation')),
            ('missing-up-rotation', lambda e: e['tracks'][0]['poses'][0].pop('upRotation')),
            ('nonunit-rotation', lambda e: e['tracks'][0]['poses'][0].update(rotation=[0, 0, 0, 2])),
            ('zero-rotation', lambda e: e['tracks'][0]['poses'][0].update(rotation=[0, 0, 0, 0])),
            ('excess-stroke-rotation', lambda e: e['tracks'][0]['poses'][0].update(upRotation=[0, math.sin(.1/2), 0, math.cos(.1/2)])),
            ('excess-stroke-position', lambda e: e['tracks'][0]['poses'][0].update(upPosition=[.05, 0, 0])),
        ]
        output = self.root / 'retain-earlier-result.json'
        sentinel = b'previous complete output'
        output.write_bytes(sentinel)
        for label, mutate in cases:
            with self.subTest(case=label):
                evidence = copy.deepcopy(original)
                mutate(evidence)
                save(wrist, evidence)
                result = self.run_export(source, piece, wrist, output)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertEqual(output.read_bytes(), sentinel)

    def test_formal_motion_short_arc_sign_equivalence_and_fixed_point(self):
        source, piece, wrist, evidence, _ = self.motion_formal_fixture()
        next_id = 'P1:3:3:1:1:1@2'
        selected = next(p for t in evidence['tracks'] for p in t['poses'] if next_id in p['occurrenceIDs'])
        q = [0, math.sin(.8 / 2), 0, math.cos(.8 / 2)]
        selected.update(rotation=q, upRotation=q)
        save(wrist, evidence)
        positive = self.root / 'positive.json'
        result = self.run_export(source, piece, wrist, positive)
        self.assertEqual(result.returncode, 0, result.stderr)
        selected.update(rotation=[-v for v in q], upRotation=[-v for v in q])
        save(wrist, evidence)
        negative = self.root / 'negative.json'
        result = self.run_export(source, piece, wrist, negative)
        self.assertEqual(result.returncode, 0, result.stderr)
        final = json.loads(negative.read_text())
        self.assertEqual(final['notes'], json.loads(positive.read_text())['notes'])
        source, piece, wrist, fresh, _ = self.motion_formal_fixture(final)
        selected = next(p for t in fresh['tracks'] for p in t['poses'] if next_id in p['occurrenceIDs'])
        selected.update(rotation=q, upRotation=[-v for v in q])
        save(wrist, fresh)
        before = {p: p.read_bytes() for p in (source, piece, wrist, positive, negative)}
        result = self.run_fixed_point_check(source, piece, wrist)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertIn('Fixed point verified', result.stdout)
        self.assertEqual({p: p.read_bytes() for p in before}, before)

    def test_formal_motion_impossible_turn_preserves_existing_output(self):
        source, piece, wrist, evidence, _ = self.motion_formal_fixture()
        selected = next(p for t in evidence['tracks'] for p in t['poses']
                        if 'P1:3:3:1:1:1@2' in p['occurrenceIDs'])
        selected.update(rotation=[0, 1, 0, 0], upRotation=[0, 1, 0, 0])
        save(wrist, evidence)
        output = self.root / 'protected.json'
        output.write_bytes(b'previous complete output')
        result = self.run_export(source, piece, wrist, output)
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertIn('Insufficient physical contact window', result.stderr)
        self.assertEqual(output.read_bytes(), b'previous complete output')


    def test_v2_moving_stroke_is_preserved_by_python_and_swift(self):
        piece, report = self.transfer_fixture()
        q = [0, math.sin(.02/2), 0, math.cos(.02/2)]
        for row in report['endpointValidation']['rows']:
            if row['phase'] == 0:
                row.update(actualWrist=[0, .011, 0], actualRotation=q)
        wrist = self.root / 'v2-moving-wrists.json'
        result = self.run_transfer(piece, report, wrist)
        self.assertEqual(result.returncode, 0, result.stderr)
        evidence = json.loads(wrist.read_text())
        for track in evidence['tracks']:
            for pose in track['poses']:
                self.assertEqual(pose['upPosition'], [0, .011, 0])
                self.assertEqual(pose['upRotation'], q)
                self.assertEqual(pose['position'], [0, 0, 0])
        output = self.root / 'v2-moving-performance.json'
        result = self.run_export(self.source, piece, wrist, output)
        self.assertEqual(result.returncode, 0, result.stderr)
        notes = json.loads(output.read_text())['notes']
        self.assertEqual(len(notes), 30)
        self.assertTrue(all(abs(n.get('transferWristDistanceMeters', 0)) < 1e-10 for n in notes))
        self.assertTrue(all(abs(n.get('transferWristAngleRadians', 0)) < 1e-7 for n in notes))
        self.assertEqual([(n['id'], n['time'], n['soundOff']) for n in notes],
                         [(n['id'], n['time'], n['soundOff']) for n in json.loads(piece.read_text())['notes']])

    def test_v2_legacy_common_wrist_contract_is_rejected(self):
        piece, report = self.transfer_fixture()
        report['endpointValidation']['motionContract']['kind'] = 'common-wrist-quintic/v1'
        output = self.root / 'legacy-v1-wrists.json'
        self.assertNotEqual(self.run_transfer(piece, report, output).returncode, 0)
        self.assertFalse(output.exists())
        source, piece, wrist, evidence, _ = self.formal_fixture()
        evidence['motionContract']['kind'] = 'common-wrist-quintic/v1'
        save(wrist, evidence)
        output.write_bytes(b'previous complete output')
        result = self.run_export(source, piece, wrist, output)
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(output.read_bytes(), b'previous complete output')

    def test_v2_stroke_speed_uses_actual_norm_short_arc_and_fastest_rate(self):
        piece, base = self.transfer_fixture()
        linear = 2.5*.035/(1.875*1.25)
        angular = 6*.035/(1.875*1.25)
        cases = [('linear-boundary', [linear/math.sqrt(3)]*3, 0, True),
                 ('linear-excess', [linear+1e-6, 0, 0], 0, False),
                 ('component-is-not-norm', [.03, .03, 0], 0, False),
                 ('angular-boundary', [0, 0, 0], angular, True),
                 ('angular-excess', [0, 0, 0], angular+1e-6, False)]
        for label, position, angle, accepted in cases:
            for sign in (1, -1):
                with self.subTest(case=label, sign=sign):
                    report = copy.deepcopy(base)
                    report['endpointValidation']['rows'][0].update(actualWrist=position,
                        actualRotation=[0, sign*math.sin(angle/2), 0, sign*math.cos(angle/2)])
                    output = self.root / f'v2-{label}-{sign}.json'
                    result = self.run_transfer(piece, report, output)
                    self.assertEqual(result.returncode == 0, accepted, result.stderr)
                    self.assertEqual(output.exists(), accepted)

    def test_v2_swift_stroke_speed_rejects_excess_atomically(self):
        source, piece, wrist, base, _ = self.formal_fixture()
        linear = 2.5*.035/(1.875*1.25)
        angular = 6*.035/(1.875*1.25)
        output = self.root / 'v2-speed-output.json'
        output.write_bytes(b'previous complete output')
        for label, position, angle in [('linear', [linear+1e-6, 0, 0], 0),
                                      ('norm', [.03, .03, 0], 0),
                                      ('angular', [0, 0, 0], angular+1e-6)]:
            with self.subTest(case=label):
                evidence = copy.deepcopy(base)
                evidence['tracks'][0]['poses'][0].update(upPosition=position,
                    upRotation=[0, math.sin(angle/2), 0, math.cos(angle/2)])
                save(wrist, evidence)
                result = self.run_export(source, piece, wrist, output)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('stroke', result.stderr.lower())
                self.assertEqual(output.read_bytes(), b'previous complete output')

    def test_v2_free_transfer_uses_up_to_up_without_strike_distance(self):
        source, piece, wrist, evidence, candidate = self.motion_formal_fixture()
        first_id, next_id = 'P1:3:3:1:1:0@2', 'P1:3:3:1:1:1@2'
        previous = next(p for t in evidence['tracks'] for p in t['poses'] if first_id in p['occurrenceIDs'])
        following = next(p for t in evidence['tracks'] for p in t['poses'] if next_id in p['occurrenceIDs'])
        q = lambda angle: [0, math.sin(angle/2), 0, math.cos(angle/2)]
        previous.update(position=[-.005, 0, 0], upPosition=[0, 0, 0], rotation=q(-.02), upRotation=q(0))
        following.update(position=[.125, .16, .08], upPosition=[.12, .16, .08], rotation=q(.82), upRotation=q(.8))
        save(wrist, evidence)
        output = self.root / 'v2-up-transfer.json'
        result = self.run_export(source, piece, wrist, output)
        self.assertEqual(result.returncode, 0, result.stderr)
        note = next(n for n in json.loads(output.read_text())['notes'] if n['id'] == first_id)
        delta = [.12, .16, .08]
        distance = math.sqrt(sum(v*v for v in delta))
        bound = math.sqrt(delta[0]**2+delta[2]**2+(abs(delta[1])+math.pi*min(.028, .15*distance))**2)
        key_x = {key['midi']: key['x'] for key in self.original_geometry['keys']}
        by_id = {n['id']: n for n in candidate['notes']}
        key_distance = abs(key_x[by_id[first_id]['midi']]-key_x[by_id[next_id]['midi']])
        air = max(.045+max(key_distance, distance)/1.2, 1.875*bound*1.25/2.5, 1.875*.8*1.25/6)
        self.assertAlmostEqual(note['transferWristDistanceMeters'], distance)
        self.assertAlmostEqual(note['transferWristAngleRadians'], .8)
        self.assertAlmostEqual(note['transferDerivativeBoundMeters'], bound)
        self.assertAlmostEqual(note['release'], by_id[next_id]['time']-.080-air)

    def test_v2_foreign_held_and_release_tail_are_rejected_without_forging_ids(self):
        cases = [('held', [(60, 1, 1.6, 1, 'right'), (62, 1.1, 1.2, 2, 'right')]),
                 ('tail', [(60, 1, 1.04, 1, 'right'), (62, 1.1, 1.2, 2, 'right')]),
                 ('tail-at-boundary', [(60, 1, 1.055, 1, 'right'), (62, 1.135, 1.25, 2, 'right')])]
        for label, notes in cases:
            with self.subTest(case=label):
                value, _ = self.release_preview(notes)
                piece, report = self.transfer_fixture(value)
                output = self.root / f'v2-{label}-wrists.json'
                result = self.run_transfer(piece, report, output)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('overlapping mechanical', result.stderr.lower())
                self.assertFalse(output.exists())
                _, piece, wrist, _, _ = self.formal_fixture(value)
                preview = self.root / f'v2-{label}-swift.json'
                result = self.run_tool(['--fingering-probe', piece, preview, '--release-wrists', wrist])
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(json.loads(preview.read_text())['releaseInitialization']['status'], 'blocked')

if __name__ == '__main__':
    unittest.main(verbosity=2)
