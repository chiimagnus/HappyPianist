#!/usr/bin/env python3
"""Real Python/Swift CLI contracts. Synthetic geometry here is never motion acceptance evidence."""
import copy
import json
import math
from pathlib import Path
import subprocess
import unittest
import test_contracts as base

CONTRACT = {**base.MOTION_CONTRACT, 'kind': 'wrist-quintic/v3',
            'maximumFingerAngularRadiansPerSecond': 12}
KINDS = ('attack-start', 'attack-end', 'release-start', 'release-end')


class MechanicalContracts(base.ExportContracts):
    def mechanical_report(self, value):
        piece, report = self.transfer_fixture(value)
        report['wristTracks'] = []
        rows = []
        for hand in ('left', 'right'):
            own = [note for note in value['notes'] if note['hand'] == hand]
            event_map = {}
            for note in own:
                for kind, field in zip(KINDS, ('attackStart', 'time', 'release', 'releaseEnd')):
                    event_map.setdefault(note[field], []).append({'kind': kind, 'occurrenceID': note['id']})
            if not event_map:
                event_map[0] = []
            samples = []
            for time, events in sorted(event_map.items()):
                occupied = sorted(n['id'] for n in own if n['attackStart'] <= time < n['releaseEnd'])
                ids = sorted(set(occupied) | {e['occurrenceID'] for e in events if e['kind'] == 'release-end'})
                contacts = []
                for note in own:
                    if note['id'] not in ids:
                        continue
                    if time >= note['releaseEnd'] or time <= note['attackStart']:
                        depth = 0
                    elif note['time'] <= time <= note['release']:
                        depth = 1
                    else:
                        start, end = (note['attackStart'], note['time']) if time < note['time'] else (note['release'], note['releaseEnd'])
                        u = (time-start)/(end-start)
                        depth = 6*u**5-15*u**4+10*u**3
                        if time > note['release']:
                            depth = 1-depth
                    contacts.append({'id': note['id'], 'midi': note['midi'], 'finger': note['finger'], 'depth': depth})
                parameters = [0.0]*25
                parameters[3] = .005*time
                sample = {'time': time, 'events': sorted(events, key=lambda e: (e['occurrenceID'], KINDS.index(e['kind']))),
                          'occupiedIDs': occupied, 'contactIDs': ids, 'contacts': contacts,
                          'position': [.01*time, .78, .2], 'rotation': [0, math.sin(.005*time), 0, math.cos(.005*time)],
                          'fingerParameters': parameters}
                samples.append(sample)
                rows.append({**copy.deepcopy(sample), 'hand': hand,
                             'actualWrist': sample['position'][:], 'actualRotation': sample['rotation'][:],
                             'contacts': [{**c, 'capGapMM': 0, 'targetSurfaceMM': 0} for c in contacts],
                             'wristResidualMM': 0, 'maxPositivePenetrationMM': 0, 'maxSurfaceWitnessDepthMM': 0,
                             'unresolvedSurfaceTriangles': 0, 'fingerIntersectionPairs': 0})
            report['wristTracks'].append({'hand': hand, 'samples': samples})
        report['endpointValidation'] = {
            'kind': 'actual-glb-mechanical-events', 'scope': 'paired-planned-wrists',
            'motionContract': copy.deepcopy(CONTRACT),
            'thresholdsMM': {'capGap': .5, 'targetSurface': .5, 'penetration': .5, 'wrist': .05},
            'rows': rows, 'failureCount': 0, 'eventMotionFailures': [],
        }
        return piece, report

    def mechanical_fixture(self, notes=None, profile='r1-piano-physical-ownership-v6'):
        if notes is None:
            held = self.native_note(duration=8, kind='quarter', notations='<technical><fingering>1</fingering></technical>')
            rest = '<note><rest/><duration>1</duration><type>32nd</type><staff>1</staff></note>'
            notes = held + '<backup><duration>8</duration></backup>' + rest
            notes += self.native_note('E', notations='<technical><fingering>2</fingering></technical>')
            notes += self.native_note('G', notations='<technical><fingering>3</fingering></technical>')
        result, source, output = self.native_source_candidate(notes, profile=profile)
        self.assertEqual(result.returncode, 0, result.stderr)
        piece, report = self.mechanical_report(json.loads(output.read_text()))
        return source, piece, report

    def snapshot(self, piece, report):
        self.sequence += 1
        wrist = self.root / f'mechanical-wrist-{self.sequence}.json'
        result = self.run_transfer(piece, report, wrist)
        self.assertEqual(result.returncode, 0, result.stderr)
        return wrist, json.loads(wrist.read_text())

    def raw_snapshot(self, piece, report):
        return {'schemaVersion': 4, 'evidenceKind': 'endpoints', 'motionContract': copy.deepcopy(CONTRACT),
                'performanceSource': report['performanceSource'], 'sourceReportSHA256': base.digest(json.dumps(report).encode()),
                'hashes': report['hashes'], 'inputPaths': report['inputPaths'],
                'tracks': copy.deepcopy(report['wristTracks'])}

    def native_check(self, source, piece, evidence, expected=True):
        self.sequence += 1
        wrist = base.save(self.root / f'native-event-{self.sequence}.json', evidence)
        output = self.root / f'native-output-{self.sequence}.json'
        marker = b'existing evidence must survive any failure'
        if not expected:
            output.write_bytes(marker)
        result = self.run_export(source, piece, wrist, output, policy='native-source/v1')
        if expected:
            self.assertEqual(result.returncode, 0, result.stderr)
            return json.loads(output.read_text())
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertEqual(output.read_bytes(), marker)
        return result

    def pose_change(self, report, hand, index, **values):
        sample = next(t for t in report['wristTracks'] if t['hand'] == hand)['samples'][index]
        sample.update(copy.deepcopy(values))
        row = next(r for r in report['endpointValidation']['rows'] if r['hand'] == hand and r['time'] == sample['time'])
        for name, value in values.items():
            row[{'position': 'actualWrist', 'rotation': 'actualRotation'}.get(name, name)] = copy.deepcopy(value)

    def test_recital_plan_retains_the_same_native_facts_without_promoting_motion(self):
        source, piece, _ = self.mechanical_fixture()
        original = json.loads(piece.read_text())
        output = self.root / 'recital-plan.json'
        result = self.run_tool(['--recital-plan', source, piece, base.GEOMETRY, output])
        self.assertEqual(result.returncode, 0, result.stderr)
        plan = json.loads(output.read_text())
        self.assertEqual(plan['id']['rawValue'], original['source']['nativePlanID'])
        self.assertEqual(plan['sourceScoreIdentity']['scoreRevision'], base.digest(source.read_bytes()))
        self.assertEqual(len(plan['noteEvents']), len(original['logicalNotes']))
        self.assertEqual(len(plan['physicalKeyPlan']['strokes']), len(original['notes']))
        for actual, expected in zip(plan['noteEvents'], original['logicalNotes']):
            for key in ('midiNote', 'writtenOnTick', 'writtenOffTick', 'performedOnTick', 'performedOffTick'):
                self.assertEqual(actual[key], expected[key])
        second = self.root / 'recital-plan-second.json'
        repeat = self.run_tool(['--recital-plan', source, piece, base.GEOMETRY, second])
        self.assertEqual(repeat.returncode, 0, repeat.stderr)
        self.assertEqual(output.read_bytes(), second.read_bytes())
        self.assertIn('not motion or performance acceptance', result.stdout)
        self.assertIn(base.digest(output.read_bytes()), result.stdout)
        self.assertIn(base.digest(source.read_bytes()), result.stdout)
        self.assertIn(base.digest(piece.read_bytes()), result.stdout)
        self.assertIn(base.digest(base.GEOMETRY.read_bytes()), result.stdout)
        self.assertEqual(json.loads(piece.read_text()), original)

    def test_recital_plan_rejects_changed_source_music_fingers_and_meter(self):
        source, piece, _ = self.mechanical_fixture(self.native_note())
        original = json.loads(piece.read_text())
        variants = [
            ('source', lambda p: p['source'].update(sha256='0'*64)),
            ('identity', lambda p: p['source'].update(nativePlanID='other-plan')),
            ('finger', lambda p: p['notes'][0].update(finger=6)),
            ('release', lambda p: p['notes'][0].update(release=p['notes'][0]['release']+.01)),
            ('owner', lambda p: p['notes'][0]['owners'][0].update(endTick=0)),
            ('logical', lambda p: p['logicalNotes'][0].update(writtenOffTick=0)),
            ('meter', lambda p: p['measures'][0].update(beats=17)),
            ('schema', lambda p: p.update(performanceSchemaVersion=1)),
        ]
        for name, mutate in variants:
            with self.subTest(mutation=name):
                value = copy.deepcopy(original)
                mutate(value)
                candidate = base.save(self.root / (name+'-input.json'), value)
                output = self.root / (name+'-plan.json')
                result = self.run_tool(['--recital-plan', source, candidate, base.GEOMETRY, output])
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(output.exists())
                self.assertEqual(json.loads(candidate.read_text()), value)
                if name == 'finger':
                    self.assertIn('Frozen canonical physical stroke', result.stderr)
                    self.assertIn(original['notes'][0]['id'], result.stderr)
        wrong_source = self.root / 'wrong-source.musicxml'
        wrong_source.write_text(source.read_text().replace('<step>C</step>', '<step>D</step>'))
        output = self.root / 'wrong-source-plan.json'
        result = self.run_tool(['--recital-plan', wrong_source, piece, base.GEOMETRY, output])
        self.assertNotEqual(result.returncode, 0)
        self.assertFalse(output.exists())

    def test_recital_plan_checks_declared_keyboard_identity_before_replanning(self):
        source, piece, _ = self.mechanical_fixture(self.native_note())
        altered = self.root / 'same-geometry-different-bytes.json'
        altered.write_bytes(base.GEOMETRY.read_bytes() + b'\n')
        output = self.root / 'wrong-keyboard-plan.json'
        result = self.run_tool(['--recital-plan', source, piece, altered, output])
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Frozen keyboard identity', result.stderr)
        self.assertFalse(output.exists())

    def test_recital_plan_duration_covers_final_rest_and_control_events(self):
        quarter = self.native_note(duration=8, kind='quarter')
        rest = '<note><rest/><duration>24</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note>'
        for suffix in ('', '<direction><staff>1</staff><sound damper-pedal="0"/></direction>'):
            with self.subTest(final_control=bool(suffix)):
                result, source, piece = self.native_source_candidate(quarter + rest + suffix)
                self.assertEqual(result.returncode, 0, result.stderr)
                original = json.loads(piece.read_text())
                boundary = max([m['end'] for m in original['measures']]
                               + [p['time'] for p in original['pedals']])
                self.assertGreater(boundary, max(n['releaseEnd'] for n in original['notes']))
                for duration in (boundary, boundary - .01):
                    value = copy.deepcopy(original)
                    value['duration'] = duration
                    candidate = base.save(piece.parent / ('duration-'+str(duration)+'.json'), value)
                    output = piece.parent / ('plan-'+str(duration)+'.json')
                    result = self.run_tool(['--recital-plan', source, candidate, base.GEOMETRY, output])
                    if duration == boundary:
                        self.assertEqual(result.returncode, 0, result.stderr)
                        self.assertTrue(output.exists())
                    else:
                        self.assertNotEqual(result.returncode, 0)
                        self.assertFalse(output.exists())
                    self.assertEqual(json.loads(candidate.read_text()), value)

    def test_recital_schedule_keeps_fermata_in_final_rest(self):
        rest = '<note><rest/><duration>24</duration><voice>1</voice><type>half</type><dot/><staff>1</staff></note>'
        for fermata in (False, True):
            for final_control in (False, True):
                with self.subTest(fermata=fermata, final_control=final_control):
                    quarter = self.native_note(duration=8, kind='quarter',
                                               notations='<fermata/>' if fermata else '')
                    suffix = '<direction><staff>1</staff><sound damper-pedal="0"/></direction>' if final_control else ''
                    result, source, piece = self.native_source_candidate(quarter + rest + suffix)
                    self.assertEqual(result.returncode, 0, result.stderr)
                    original = json.loads(piece.read_text())
                    pause = .3 if fermata else 0
                    self.assertAlmostEqual(original['notes'][0]['release'], 1.6 + pause)
                    self.assertAlmostEqual(original['measures'][-1]['end'], 3.4 + pause)
                    self.assertAlmostEqual(original['duration'], 4.4 + pause)
                    output = piece.parent / 'recital-plan.json'
                    result = self.run_tool(['--recital-plan', source, piece, base.GEOMETRY, output])
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertTrue(output.exists())
                    if fermata:
                        # Reproduces the previously accepted lost-pause boundary.
                        truncated = copy.deepcopy(original)
                        truncated['measures'][-1]['end'] -= pause
                        candidate = base.save(piece.parent / 'lost-pause.json', truncated)
                        rejected_output = piece.parent / 'lost-pause-plan.json'
                        result = self.run_tool(['--recital-plan', source, candidate, base.GEOMETRY, rejected_output])
                        self.assertNotEqual(result.returncode, 0)
                        self.assertFalse(rejected_output.exists())
                        self.assertEqual(json.loads(candidate.read_text()), truncated)

    def test_recital_plan_cannot_overwrite_or_alias_input_or_production(self):
        source, piece, _ = self.mechanical_fixture()
        for name, protected in [('source', source), ('performance', piece), ('keyboard', base.GEOMETRY)]:
            before = protected.read_bytes()
            for kind in ('same', 'symbolic', 'hard'):
                with self.subTest(input=name, alias=kind):
                    output = protected if kind == 'same' else self.root / (name+'-'+kind+'.json')
                    if kind == 'symbolic':
                        output.symlink_to(protected)
                    elif kind == 'hard':
                        base.os.link(protected, output)
                    result = self.run_tool(['--recital-plan', source, piece, base.GEOMETRY, output])
                    self.assertNotEqual(result.returncode, 0)
                    self.assertEqual(protected.read_bytes(), before)
        output = self.root / 'existing.json'
        output.write_bytes(b'existing output')
        result = self.run_tool(['--recital-plan', source, piece, base.GEOMETRY, output])
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(output.read_bytes(), b'existing output')
        repository = base.ROOT.parent.parent
        for directory in (base.ROOT / 'public', repository / 'HappyPianistAVP/Resources',
                          repository / 'Packages/RealityKitContent', repository / 'docs'):
            with self.subTest(production=directory):
                forbidden = directory / ('recital-plan-forbidden-'+str(base.os.getpid())+'.json')
                self.assertFalse(forbidden.exists())
                self.addCleanup(lambda path=forbidden: path.unlink(missing_ok=True))
                result = self.run_tool(['--recital-plan', source, piece, base.GEOMETRY, forbidden])
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(forbidden.exists())

    def test_v3_independent_release_and_held_contact_native_fixed_point(self):
        source, piece, report = self.mechanical_fixture()
        wrist, evidence = self.snapshot(piece, report)
        value = json.loads(piece.read_text())
        self.assertEqual(evidence['schemaVersion'], 4)
        self.assertEqual(evidence['motionContract'], CONTRACT)
        samples = evidence['tracks'][1]['samples']
        first = value['notes'][0]['id']
        held_rows = [s for s in samples if first in s['occupiedIDs'] and len(s['contactIDs']) > 1]
        self.assertTrue(held_rows)
        self.assertTrue(all(next(c for c in s['contacts'] if c['id'] == first)['depth'] == 1 for s in held_rows))
        start = next(s for s in samples if {'kind': 'attack-start', 'occurrenceID': first} in s['events'])
        end = next(s for s in samples if {'kind': 'release-end', 'occurrenceID': first} in s['events'])
        self.assertNotEqual(start['position'], end['position'])
        exported = self.native_check(source, piece, evidence)
        self.assertEqual(exported['notes'], value['notes'])
        self.assertEqual(exported['source']['transferGeometry']['mechanicalEventCount'], sum(len(t['samples']) for t in evidence['tracks']))
        self.assertNotIn('fixedPreparationSeconds', exported['source']['transferGeometry'])
        check = self.run_export(source, piece, wrist, '--check-only', policy='native-source/v1')
        self.assertEqual(check.returncode, 0, check.stderr)
        protected = self.run_export(source, piece, wrist, base.PRODUCTION, policy='native-source/v1')
        self.assertNotEqual(protected.returncode, 0)
        self.assertIn('production performance', protected.stderr)

    def test_v6_physical_wire_is_complete_and_tampering_cannot_reach_formal_output(self):
        source, piece, report = self.mechanical_fixture()
        original = json.loads(piece.read_text())
        self.assertEqual(original['performanceSchemaVersion'], 2)
        self.assertEqual(original['source']['physicalKeyPlanSchemaVersion'], 3)
        self.assertEqual(len(original['logicalNotes']), len(original['notes']))
        structural = [
            ('missing-schema', lambda p: p.pop('performanceSchemaVersion')),
            ('unknown-schema', lambda p: p.update(performanceSchemaVersion=3)),
            ('boolean-schema', lambda p: p.update(performanceSchemaVersion=True)),
            ('missing-plan-schema', lambda p: p['source'].pop('physicalKeyPlanSchemaVersion')),
            ('retired-plan-schema', lambda p: p['source'].update(physicalKeyPlanSchemaVersion=1)),
            ('boolean-plan-schema', lambda p: p['source'].update(physicalKeyPlanSchemaVersion=True)),
            ('retired-profile', lambda p: p['source'].update(interpretationProfile='r1-piano-physical-ownership-v4')),
            ('wrong-profile', lambda p: p['source'].update(interpretationProfile='generic-score-v1')),
            ('retired-v5-profile', lambda p: p['source'].update(interpretationProfile='r1-piano-physical-ownership-v5')),
            ('retired-v5-plan-schema', lambda p: p['source'].update(physicalKeyPlanSchemaVersion=2)),
            ('missing-joint-planning', lambda p: p['source'].pop('jointPlanning')),
            ('null-hand-allocation', lambda p: p['source'].update(handAllocation=None)),
            ('unknown-joint-algorithm', lambda p: p['source']['jointPlanning'].update(algorithmID='unknown')),
            ('foreign-joint-keyboard', lambda p: p['source']['jointPlanning'].update(keyboardSHA256='b'*64)),
            ('wrong-joint-lead', lambda p: p['source']['jointPlanning'].update(leadInSeconds=2)),
            ('changed-joint-attack', lambda p: p['source']['jointPlanning']['mechanicalTiming'].update(attackSeconds=.03)),
            ('changed-joint-release', lambda p: p['source']['jointPlanning']['mechanicalTiming'].update(releaseSeconds=.04)),
            ('changed-joint-span', lambda p: p['source']['jointPlanning']['motionLimits'].update(maximumHandSpanMeters=.201)),
            ('retired-proxy-speed', lambda p: p['source']['jointPlanning']['motionLimits'].update(maximumHandTravelMetersPerSecond=1.2)),
            ('boolean-joint-states', lambda p: p['source']['jointPlanning']['search'].update(maximumStates=True)),
            ('zero-joint-states', lambda p: p['source']['jointPlanning']['search'].update(maximumStates=0)),
            ('out-of-range-joint-candidate', lambda p: p['source']['jointPlanning'].update(candidateIndex=8)),
            ('foreign-exploration-id', lambda p: p['source']['jointPlanning']['search'].update(explorationOccurrenceIDs=['foreign'])),
            ('duplicate-exploration-id', lambda p: p['source']['jointPlanning']['search'].update(explorationOccurrenceIDs=[p['notes'][0]['id']]*2)),
            ('missing-selected-hand', lambda p: p['notes'][0].pop('performanceHandAssignment')),
            ('changed-source-finger', lambda p: p['notes'][0].update(finger=2)),
            ('changed-finger-source', lambda p: p['notes'][0].update(fingeringSource='planned')),
            ('changed-attack-gate', lambda p: p['notes'][0].update(attackStart=p['notes'][0]['attackStart']+.001)),
            ('changed-release-gate', lambda p: p['notes'][0].update(releaseEnd=p['notes'][0]['releaseEnd']+.001)),
            ('missing-joint-provenance', lambda p: p['notes'][0].update(physicalProvenance=[
                row for row in p['notes'][0]['physicalProvenance'] if not row.get('detail', '').startswith('joint-hand-fingering:')])),
            ('missing-logical', lambda p: p.pop('logicalNotes')),
            ('missing-logical-attack', lambda p: p['logicalNotes'].pop()),
            ('duplicate-logical', lambda p: p['logicalNotes'].__setitem__(1, copy.deepcopy(p['logicalNotes'][0]))),
            ('wrong-attack', lambda p: p['notes'][0].update(attackEventID=p['notes'][1]['id'])),
            ('wrong-source', lambda p: p['notes'][0].update(sourceID='foreign-source')),
            ('missing-owners', lambda p: p['notes'][0].pop('owners')),
            ('changed-owner-end', lambda p: p['notes'][0]['owners'][0].update(endTick=p['notes'][0]['offTick']-1)),
            ('duplicate-owner', lambda p: p['notes'][0]['owners'].append(copy.deepcopy(p['notes'][0]['owners'][0]))),
            ('wrong-pitch-owner', lambda p: p['notes'][0]['owners'][0].update(noteEventID=p['notes'][1]['id'])),
            ('foreign-hand-source', lambda p: p['notes'][0].update(handSourceEventID=p['notes'][1]['id'])),
            ('wrong-rearm', lambda p: p['notes'][0].update(rearmForEventID=p['notes'][1]['id'])),
            ('missing-provenance', lambda p: p['notes'][0].pop('physicalProvenance')),
            ('duplicate-written-fact', lambda p: p['notes'][0].update(writtenOffTick=p['logicalNotes'][0]['writtenOffTick'])),
            ('changed-physical-native-off', lambda p: p['notes'][0].update(nativeRelease=p['notes'][0]['nativeRelease']+.001)),
            ('changed-physical-off-tick', lambda p: p['notes'][0].update(offTick=p['notes'][0]['offTick']+1)),
            ('changed-hand', lambda p: p['notes'][0].update(hand='left')),
        ]
        native_facts = [
            ('logical-written-off', lambda p: p['logicalNotes'][0].update(writtenOffTick=p['logicalNotes'][0]['writtenOffTick']+1)),
            ('logical-timing-provenance', lambda p: p['logicalNotes'][0].update(timingProvenance=[])),
            ('logical-contributors', lambda p: p['logicalNotes'][0]['contributingPerformedNoteIDs'].append('invented-contributor')),
            ('physical-provenance', lambda p: p['notes'][0].update(physicalProvenance=[])),
        ]
        for label, mutate in structural + native_facts:
            with self.subTest(mutation=label):
                value = copy.deepcopy(original)
                mutate(value)
                changed_piece, changed_report = self.mechanical_report(value)
                if label in {name for name, _ in structural}:
                    output = self.root / f'wire-rejected-{label}.json'
                    rejected = self.run_transfer(changed_piece, changed_report, output)
                    self.assertNotEqual(rejected.returncode, 0, rejected.stdout)
                    self.assertFalse(output.exists())
                evidence = self.raw_snapshot(changed_piece, changed_report)
                self.native_check(source, changed_piece, evidence, expected=False)

    def test_v6_unison_polyphony_reaches_one_complete_physical_event_stream(self):
        source, piece, report = self.mechanical_fixture(self.native_unison_notes())
        original = json.loads(piece.read_text())
        self.assertEqual((len(original['logicalNotes']), len(original['notes'])), (3, 2))
        logical = {note['id']: note for note in original['logicalNotes']}
        shared = next(note for note in original['notes'] if len(note['attackEventIDs']) == 2)
        attacks = [logical[identity] for identity in shared['attackEventIDs']]
        self.assertEqual({note['voice'] for note in attacks}, {1, 2})
        self.assertLess(min(note['performedOffTick'] for note in attacks), shared['offTick'])
        self.assertEqual(max(note['performedOffTick'] for note in attacks), shared['offTick'])
        self.assertEqual(shared['voice'], 2)
        self.assertAlmostEqual(shared['velocity'],
                               max(note['velocityResolution']['velocity'] for note in attacks)/127)
        self.assertEqual(sorted(identity for note in original['notes'] for identity in note['attackEventIDs']),
                         sorted(logical))
        wrist, evidence = self.snapshot(piece, report)
        events = [event for track in evidence['tracks'] for sample in track['samples']
                  for event in sample['events']]
        expected = {(kind, note['id']) for note in original['notes'] for kind in KINDS}
        self.assertEqual(len(events), 4*len(original['notes']))
        self.assertEqual({(event['kind'], event['occurrenceID']) for event in events}, expected)
        last = max((sample for track in evidence['tracks'] for sample in track['samples']), key=lambda s: s['time'])
        final = max(original['notes'], key=lambda n: n['releaseEnd'])
        self.assertEqual(last['events'], [{'kind': 'release-end', 'occurrenceID': final['id']}])
        self.assertEqual(last['occupiedIDs'], [])
        self.assertEqual(last['contactIDs'], [final['id']])
        self.assertEqual([contact['depth'] for contact in last['contacts']], [0])
        exported = self.native_check(source, piece, evidence)
        self.assertEqual(exported['notes'], original['notes'])
        self.assertEqual(exported['logicalNotes'], original['logicalNotes'])
        checked = self.run_export(source, piece, wrist, '--check-only', policy='native-source/v1')
        self.assertEqual(checked.returncode, 0, checked.stderr)
        archive = self.root / 'unison-recital-plan.json'
        result = self.run_tool(['--recital-plan', source, piece, base.GEOMETRY, archive])
        self.assertEqual(result.returncode, 0, result.stderr)
        plan = json.loads(archive.read_text())
        self.assertEqual(len(plan['noteEvents']), 3)
        self.assertEqual(len(plan['physicalKeyPlan']['strokes']), 2)

    def test_v6_unison_partition_rejects_incomplete_duplicate_foreign_and_extra_attacks(self):
        source, piece, _ = self.mechanical_fixture(self.native_unison_notes())
        original = json.loads(piece.read_text())
        shared_index = next(i for i, note in enumerate(original['notes']) if len(note['attackEventIDs']) == 2)
        following_index = 1-shared_index
        shared_id = original['notes'][shared_index]['id']
        following_id = original['notes'][following_index]['id']
        variants = [
            ('missing-group', lambda p: p['notes'][shared_index].pop('attackEventIDs')),
            ('empty-group', lambda p: p['notes'][shared_index].update(attackEventIDs=[])),
            ('non-array-group', lambda p: p['notes'][shared_index].update(attackEventIDs=shared_id)),
            ('invalid-group-member', lambda p: p['notes'][shared_index]['attackEventIDs'].append(True)),
            ('omitted-voice', lambda p: p['notes'][shared_index].update(attackEventIDs=[shared_id])),
            ('duplicate-attack', lambda p: p['notes'][shared_index]['attackEventIDs'].append(shared_id)),
            ('foreign-attack', lambda p: p['notes'][shared_index]['attackEventIDs'].append('foreign')),
            ('different-key-and-onset', lambda p: p['notes'][shared_index]['attackEventIDs'].append(following_id)),
            ('attack-in-two-groups', lambda p: p['notes'][following_index]['attackEventIDs'].append(shared_id)),
            ('missing-physical-attack', lambda p: p['notes'].pop(following_index)),
            ('duplicate-physical-stroke', lambda p: p['notes'].append(copy.deepcopy(p['notes'][shared_index]))),
            ('wrong-group-velocity', lambda p: p['notes'][shared_index].update(velocity=.1)),
            ('missing-unison-provenance', lambda p: p['notes'][shared_index].update(physicalProvenance=[
                row for row in p['notes'][shared_index]['physicalProvenance']
                if not row.get('detail', '').startswith('shared-unison-attack:')])),
        ]
        for label, mutate in variants:
            with self.subTest(mutation=label):
                value = copy.deepcopy(original)
                mutate(value)
                changed_piece, report = self.mechanical_report(value)
                frozen = changed_piece.read_bytes()
                output = self.root / ('partition-rejected-'+label+'.json')
                result = self.run_transfer(changed_piece, report, output)
                self.assertNotEqual(result.returncode, 0, result.stdout)
                self.assertFalse(output.exists())
                self.native_check(source, changed_piece, self.raw_snapshot(changed_piece, report), expected=False)
                self.assertEqual(changed_piece.read_bytes(), frozen)

    def test_v6_grouped_attacks_cannot_hide_in_the_legacy_schema(self):
        legacy = copy.deepcopy(self.original)
        legacy['notes'][0]['attackEventIDs'] = [legacy['notes'][0]['id']]
        piece, report = self.transfer_fixture(legacy)
        output = self.root / 'legacy-hidden-group.json'
        result = self.run_transfer(piece, report, output)
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('Legacy performance cannot consume canonical physical ownership', result.stderr)
        self.assertFalse(output.exists())

    def test_v6_real_satie_requires_complete_logical_ownership_and_declared_gaps(self):
        initial = self.root / 'actual-satie-physical.json'
        result = self.run_tool(['--source-candidate', base.LEGACY_SOURCE, initial,
                                '--interpretation-profile', 'r1-piano-physical-ownership-v6'])
        self.assertEqual(result.returncode, 0, result.stderr)
        original = json.loads(initial.read_text())
        self.assertEqual(len(original['notes']), 455)
        self.assertEqual(len(original['logicalNotes']), 455)
        rearmed = [n['id'] for n in original['notes'] if 'rearmForEventID' in n]
        continued = sorted({o['noteEventID'] for n in original['notes'] for o in n['owners']
                            if o['noteEventID'] != n['id']})
        self.assertEqual(len(rearmed), 8)
        self.assertEqual(len(continued), 2)
        # Real native score facts; the existing surface fixture is synthetic contract data only.
        piece, report = self.mechanical_report(original)
        self.snapshot(piece, report)
        variants = []
        for identity in rearmed:
            value = copy.deepcopy(original)
            next(n for n in value['notes'] if n['id'] == identity).pop('rearmForEventID')
            variants.append(('missing-rearm-' + identity, value, 'Canonical logical ownership has an unexplained gap'))
        for identity in continued:
            value = copy.deepcopy(original)
            tail = max((n for n in value['notes'] if any(o['noteEventID'] == identity for o in n['owners'])),
                       key=lambda n: n['offTick'])
            tail['offTick'] -= 1
            for owner in tail['owners']:
                owner['endTick'] = min(owner['endTick'], tail['offTick'])
            # Every per-stroke intersection remains exact; the logical end still loses one tick.
            variants.append(('truncated-owner-tail-' + identity, value, 'Canonical logical owner endpoints are incomplete'))
        for index, (label, value, reason) in enumerate(variants):
            with self.subTest(mutation=label):
                piece, report = self.mechanical_report(value)
                output = self.root / f'incomplete-logical-ownership-{index}.json'
                rejected = self.run_transfer(piece, report, output)
                self.assertNotEqual(rejected.returncode, 0, rejected.stdout)
                self.assertIn(reason, rejected.stderr)
                self.assertFalse(output.exists())

    def test_v6_canonical_ownership_rejects_exporter_hand_and_release_rewriting(self):
        source, piece, _ = self.mechanical_fixture()
        original = json.loads(piece.read_text())
        for policy, initialize in (('wide-chord-highest-note/v1', False), ('native-source/v1', True)):
            with self.subTest(policy=policy, initialize=initialize):
                rejected, candidate, report = self.probe(original, source=source, policy=policy, initialize=initialize)
                self.assertNotEqual(rejected.returncode, 0)
                self.assertIn('Canonical physical ownership requires native-source/v1', rejected.stderr)
                self.assertFalse(candidate.exists())
                self.assertFalse(report.exists())
        # Even deleting gates cannot make a v6 physical release a legacy helper input.
        stripped = copy.deepcopy(original)
        for note in stripped['notes']:
            note.pop('attackStart')
            note.pop('releaseEnd')
        frozen = base.save(self.root / 'physical-without-gates.json', stripped)
        output = self.root / 'physical-legacy-release-report.json'
        result = self.run_tool(['--fingering-probe', frozen, output, '--initialize-release'])
        self.assertEqual(result.returncode, 0, result.stderr)
        preview = json.loads(output.read_text())['releaseInitialization']
        self.assertEqual(preview['status'], 'blocked')
        self.assertIn('Canonical physical strokes must not be rewritten', preview['error'])
        self.assertNotIn('notes', preview)

    def test_v3_shared_rearm_keeps_release_end_witness_and_idle_hand(self):
        note = self.native_note(notations='<technical><fingering>2</fingering></technical>')
        source, piece, report = self.mechanical_fixture(note*4)
        original = json.loads(piece.read_text())
        for first, following in zip(original['notes'], original['notes'][1:]):
            self.assertGreater(following['time']-first['release'], 0)
            self.assertLess(following['time']-first['release'], .08)
            self.assertEqual(first['releaseEnd'], following['attackStart'])
            self.assertLess(first['releaseEnd'], first['release']+.045)
            self.assertGreater(following['attackStart'], following['time']-.035)
        _, evidence = self.snapshot(piece, report)
        self.assertEqual(evidence['tracks'][0]['samples'][0]['events'], [])
        self.assertEqual(evidence['tracks'][0]['samples'][0]['time'], 0)
        boundary = next(s for s in evidence['tracks'][1]['samples'] if len(s['contactIDs']) == 2)
        self.assertEqual(len(boundary['occupiedIDs']), 1)
        self.assertEqual([c['depth'] for c in boundary['contacts']], [0, 0])
        self.assertEqual(len({c['finger'] for c in boundary['contacts']}), 1)
        self.native_check(source, piece, evidence)
        broken = copy.deepcopy(evidence)
        row = next(s for s in broken['tracks'][1]['samples'] if len(s['contactIDs']) == 2)
        row['contactIDs'] = row['occupiedIDs'][:]
        row['contacts'] = [c for c in row['contacts'] if c['id'] in row['occupiedIDs']]
        self.native_check(source, piece, broken, expected=False)
        stale = copy.deepcopy(original)
        stale['notes'][1]['attackStart'] = stale['notes'][1]['time']-.035
        stale_piece, stale_report = self.mechanical_report(stale)
        rejected_output = self.root / 'uncompressed-rearm-snapshot.json'
        rejected = self.run_transfer(stale_piece, stale_report, rejected_output)
        self.assertNotEqual(rejected.returncode, 0, rejected.stdout)
        self.assertFalse(rejected_output.exists())
        self.assertIn('native mechanical timeline', rejected.stderr)
        self.native_check(source, stale_piece, self.raw_snapshot(stale_piece, stale_report), expected=False)

    def test_v3_report_requires_complete_actual_events_not_runtime_or_legacy_rows(self):
        _, piece, original = self.mechanical_fixture()
        mutations = [
            lambda r: r['endpointValidation'].update(kind='actual-runtime-mechanical-events'),
            lambda r: r['endpointValidation'].update(kind='actual-glb-up-down'),
            lambda r: r['endpointValidation'].update(scope='partial-diagnostic'),
            lambda r: r['endpointValidation'].update(eventMotionFailures=['unresolved segment']),
            lambda r: r['endpointValidation'].pop('eventMotionFailures'),
            lambda r: r['endpointValidation']['rows'].pop(),
            lambda r: r['wristTracks'][1]['samples'].pop(),
            lambda r: r['endpointValidation']['rows'][1].update(events=[]),
            lambda r: r['endpointValidation']['rows'][0].update(time=False),
            lambda r: r['endpointValidation']['rows'][1]['contacts'][0].update(finger=True),
            lambda r: r['wristTracks'][1]['samples'][0]['contacts'][0].update(finger=True),
            lambda r: r['endpointValidation']['rows'][1].pop('fingerParameters'),
            lambda r: r['endpointValidation']['rows'][1].update(maxPositivePenetrationMM=.500001),
            lambda r: r['endpointValidation']['rows'][1].update(fingerIntersectionPairs=1),
            lambda r: r['endpointValidation']['rows'][1].update(actualRotation=[0, 0, 0, 2]),
            lambda r: r['endpointValidation']['rows'][1]['contacts'][0].update(depth=.25),
            lambda r: r['inputPaths'].update({'src/scene/handContact.ts': r['performanceSource']['path']}),
        ]
        for index, mutate in enumerate(mutations):
            with self.subTest(case=index):
                report = copy.deepcopy(original)
                mutate(report)
                output = self.root / f'bad-event-report-{index}.json'
                result = self.run_transfer(piece, report, output)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(output.exists())

    def test_v3_swift_independently_rejects_incomplete_or_stale_snapshots(self):
        source, piece, report = self.mechanical_fixture()
        _, original = self.snapshot(piece, report)
        mutations = [
            lambda w: w.update(evidenceKind='rendered-clip'),
            lambda w: w['motionContract'].update(maximumFingerAngularRadiansPerSecond=13),
            lambda w: w['tracks'].pop(0),
            lambda w: w['tracks'][1]['samples'].pop(),
            lambda w: w['tracks'][1]['samples'][0]['events'].append(w['tracks'][1]['samples'][0]['events'][0]),
            lambda w: w['tracks'][1]['samples'][0].update(occupiedIDs=[]),
            lambda w: w['tracks'][1]['samples'][0]['contacts'][0].update(depth=.5),
            lambda w: w['tracks'][1]['samples'][0].update(fingerParameters=[0]*24),
            lambda w: w['tracks'][1]['samples'][0].update(rotation=[0, 0, 0, 2]),
            lambda w: w['performanceSource'].update(sha256='0'*64),
            lambda w: w['hashes'].update({'src/scene/handContact.ts': '0'*64}),
            lambda w: w['inputPaths'].update({'src/scene/handContact.ts': w['performanceSource']['path']}),
        ]
        for index, mutate in enumerate(mutations):
            with self.subTest(case=index):
                evidence = copy.deepcopy(original)
                mutate(evidence)
                self.native_check(source, piece, evidence, expected=False)

    def test_v3_shared_self_evaluator_identity_is_required_and_protected(self):
        source, piece, original = self.mechanical_fixture()
        for key in ('src/scene/handSelfContact.ts', 'src/scene/handSurfaces.ts'):
            self.assertEqual(original['hashes'][key], base.digest((base.ROOT/key).read_bytes()))
            for case, python_reason, swift_reason in (
                ('missing', 'Mechanical evidence must identify', 'Schema 4 evidence must identify'),
                ('stale', 'Stale motion evidence: '+key, 'Stale mechanical event source or asset: '+key),
                ('performance-alias', 'Performance identity must not replace', 'Performance identity must not replace'),
            ):
                with self.subTest(case=case):
                    report = copy.deepcopy(original)
                    if case == 'missing':
                        report['hashes'].pop(key)
                        report['inputPaths'].pop(key)
                    elif case == 'stale':
                        report['hashes'][key] = '0'*64
                    else:
                        report['inputPaths'][key] = report['performanceSource']['path']
                    output = self.root / ('shared-self-'+case+'.json')
                    result = self.run_transfer(piece, report, output)
                    self.assertNotEqual(result.returncode, 0, result.stdout)
                    self.assertIn(python_reason, result.stderr)
                    self.assertFalse(output.exists())
                    result = self.native_check(source, piece, self.raw_snapshot(piece, report), expected=False)
                    self.assertIn(swift_reason, result.stderr)

    def test_v3_copied_bytes_rebuild_after_original_paths_are_removed(self):
        source, piece, report = self.mechanical_fixture()
        endpoint = self.root/'fixture-endpoints.json'
        copied = self.root/'copied'
        copied.mkdir()
        new_source, new_piece, new_endpoint = copied/'source.musicxml', copied/'piece.json', copied/'endpoints.json'
        new_source.write_bytes(source.read_bytes())
        new_piece.write_bytes(piece.read_bytes())
        new_endpoint.write_bytes(endpoint.read_bytes())
        report_path = base.save(copied/'report.json', report)
        source.unlink()
        piece.unlink()
        endpoint.unlink()
        wrist = copied/'wrist.json'
        result = subprocess.run([base.sys.executable, str(base.ROOT/'tools/prepare_transfers.py'), str(report_path),
                                 '--piece-file', str(new_piece), '--endpoint-file', str(new_endpoint),
                                 '--output', str(wrist)], cwd=base.ROOT, text=True, capture_output=True, timeout=30)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.native_check(new_source, new_piece, json.loads(wrist.read_text()))

    def test_v3_same_finger_cannot_relocate_to_a_different_key_at_zero_time(self):
        fingering = '<technical><fingering>2</fingering></technical>'
        rest = '<note><rest/><duration>2</duration><type>16th</type></note>'
        notes = self.native_note(notations=fingering) + rest + self.native_note('D', notations=fingering)
        # Arbitrary timing is allowed only in this generic diagnostic fixture.
        # Canonical R1 gate tampering is rejected separately before motion checks.
        source, initial, _ = self.mechanical_fixture(notes, profile='generic-score-v1')
        value = json.loads(initial.read_text())
        self.assertEqual([n['finger'] for n in value['notes']], [2, 2])
        value['notes'][0]['releaseEnd'] = value['notes'][1]['attackStart']
        piece, report = self.mechanical_report(value)
        result = self.run_transfer(piece, report, self.root/'zero-relocation.json')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('zero time', result.stderr)
        self.native_check(source, piece, self.raw_snapshot(piece, report), expected=False)

    def test_v3_each_wrist_and_finger_speed_limit_is_rechecked(self):
        source, piece, original = self.mechanical_fixture(self.native_note())
        for name, value in (
                ('position', [.06, .78, .2]),
                ('rotation', [0, 0, math.sin(.12/2), math.cos(.12/2)]),
                ('fingerParameters', [0, 0, 0, .25] + [0]*21),
                ('fingerParameters', [1e308, 1e308, 1e308] + [0]*22)):
            with self.subTest(component=name):
                report = copy.deepcopy(original)
                self.pose_change(report, 'right', 1, **{name: value})
                output = self.root / f'bad-speed-{name}.json'
                self.assertNotEqual(self.run_transfer(piece, report, output).returncode, 0)
                self.assertFalse(output.exists())
                self.native_check(source, piece, self.raw_snapshot(piece, report), expected=False)

    def test_v3_free_interval_lift_is_bounded_without_old_release_reservation(self):
        rest = '<note><rest/><duration>8</duration><type>quarter</type></note>'
        source, piece, original = self.mechanical_fixture(self.native_note() + rest + self.native_note())
        samples = original['wristTracks'][1]['samples']
        first, last = samples[3], samples[4]
        self.assertEqual(first['occupiedIDs'], [])
        dt = last['time']-first['time']
        factor = CONTRACT['quinticPeakFactor']*CONTRACT['maximumPlaybackRate']
        for fraction, accepted in ((.75, True), (.99, False)):
            report = copy.deepcopy(original)
            distance = fraction*dt*CONTRACT['maximumLinearMetersPerSecond']/factor
            for index, sample in enumerate(report['wristTracks'][1]['samples']):
                self.pose_change(report, 'right', index, position=[distance if index >= 4 else 0, .78, .2],
                                 rotation=[0, 0, 0, 1], fingerParameters=[0]*25)
            output = self.root / f'lift-{fraction}.json'
            result = self.run_transfer(piece, report, output)
            self.assertEqual(result.returncode == 0, accepted, result.stderr)
            self.native_check(source, piece, self.raw_snapshot(piece, report), expected=accepted)

    def test_v3_near_angle_nlerp_peak_and_thumb_clamp_derivative_are_not_euler_shortcuts(self):
        # Kinematic boundary controls deliberately vary time; they are generic
        # diagnostics, not native R1 timing or performance acceptance.
        source, initial, _ = self.mechanical_fixture(self.native_note(), profile='generic-score-v1')
        value = json.loads(initial.read_text())
        # SO(3) angle is just below the wrist budget, but Three's nlerp peak exceeds it.
        value['notes'][0]['attackStart'] = value['notes'][0]['time']-.02
        piece, report = self.mechanical_report(value)
        factor = CONTRACT['quinticPeakFactor']*CONTRACT['maximumPlaybackRate']
        angle = .02*CONTRACT['maximumAngularRadiansPerSecond']/factor*(1-1e-5)
        for index in range(4):
            self.pose_change(report, 'right', index, position=[0, .78, .2], fingerParameters=[0]*25,
                             rotation=[0, 0, 0, 1] if index == 0 else [0, math.sin(angle/2), 0, math.cos(angle/2)])
        self.assertNotEqual(self.run_transfer(piece, report, self.root/'nlerp.json').returncode, 0)
        self.native_check(source, piece, self.raw_snapshot(piece, report), expected=False)
        # Thumb opposition crosses its moving abduction clamp: travel is sqrt(1.25), not 1.
        for hand, sign in (('left', -1), ('right', 1)):
            note = self.native_note(notations=f'<technical><fingering hand="{hand}">2</fingering></technical>')
            source, initial, _ = self.mechanical_fixture(note, profile='generic-score-v1')
            for duration, accepted in ((.215, False), (.24, True)):
                with self.subTest(hand=hand, duration=duration):
                    value = json.loads(initial.read_text())
                    value['notes'][0]['attackStart'] = value['notes'][0]['time']-duration
                    piece, report = self.mechanical_report(value)
                    for index in range(4):
                        parameters = [0, .4*sign, 0 if index == 0 else sign, 0, 0]+[0]*20
                        self.pose_change(report, hand, index, position=[0, .78, .2], rotation=[0, 0, 0, 1],
                                         fingerParameters=parameters)
                    output = self.root/f'thumb-clamp-{hand}-{duration}.json'
                    result = self.run_transfer(piece, report, output)
                    self.assertEqual(result.returncode == 0, accepted, result.stderr)
                    self.native_check(source, piece, self.raw_snapshot(piece, report), expected=accepted)

    def test_v3_speed_matches_actual_three_with_tolerated_quaternion_norm_error(self):
        # These measured quaternion boundaries use diagnostic timing; canonical
        # R1 consumers must retain their unchanged Core mechanical gates.
        source, initial, _ = self.mechanical_fixture(self.native_note(), profile='generic-score-v1')
        value = json.loads(initial.read_text())
        first_scale, last_scale = math.sqrt(1+8e-6), math.sqrt(1-6e-6)
        cases = [
            ([0, 0, 0, first_scale], [0, math.sin(.05/2)*last_scale, 0, math.cos(.05/2)*last_scale]),
            ([0, 0, 0, first_scale], [0, math.sin(1.1/2)*last_scale, 0, math.cos(1.1/2)*last_scale]),
            ([math.sin(.4/2)*first_scale, 0, 0, math.cos(.4/2)*first_scale],
             [0, -math.sin(.7/2)*last_scale, 0, -math.cos(.7/2)*last_scale]),
        ]
        script = """
import {Quaternion} from 'three';
const [from,to]=JSON.parse(process.argv[1]).map(values=>new Quaternion().fromArray(values));
const at=u=>from.clone().slerp(to,u).normalize();
const angle=(a,b)=>{const d=a.conjugate().multiply(b).normalize();return 2*Math.atan2(Math.hypot(d.x,d.y,d.z),Math.abs(d.w));};
let peak=0;
for(let i=0;i<=2000;i++){
  const u=i/2000,a=Math.max(0,u-1e-6),b=Math.min(1,u+1e-6);
  peak=Math.max(peak,angle(at(a),at(b))/(b-a));
}
process.stdout.write(JSON.stringify(peak));
"""
        factor = CONTRACT['quinticPeakFactor']*CONTRACT['maximumPlaybackRate']
        for case, (first, last) in enumerate(cases):
            measured = subprocess.run(['node', '--input-type=module', '-e', script, json.dumps([first, last])],
                                      cwd=base.ROOT, text=True, capture_output=True, timeout=20)
            self.assertEqual(measured.returncode, 0, measured.stderr)
            actual_travel = json.loads(measured.stdout)
            for margin, accepted in ((1.00001, True), (.99999, False)):
                with self.subTest(case=case, margin=margin):
                    candidate = copy.deepcopy(value)
                    duration = actual_travel*factor/CONTRACT['maximumAngularRadiansPerSecond']*margin
                    candidate['notes'][0]['attackStart'] = candidate['notes'][0]['time']-duration
                    piece, report = self.mechanical_report(candidate)
                    for index in range(4):
                        self.pose_change(report, 'right', index, position=[0, .78, .2], fingerParameters=[0]*25,
                                         rotation=first if index == 0 else last)
                    output = self.root / f'three-{case}-{margin}.json'
                    result = self.run_transfer(piece, report, output)
                    self.assertEqual(result.returncode == 0, accepted, result.stderr)
                    self.native_check(source, piece, self.raw_snapshot(piece, report), expected=accepted)

    def test_v3_exporter_only_release_shortening_cannot_be_promoted(self):
        notes = '<direction><sound damper-pedal="100"/></direction>'
        notes += self.native_note(duration=8, kind='quarter') + self.native_note('D', duration=8, kind='quarter')
        notes += '<direction><sound damper-pedal="0"/></direction>'
        for profile in ('generic-score-v1', 'r1-piano-physical-ownership-v6'):
            with self.subTest(profile=profile):
                source, initial, _ = self.mechanical_fixture(notes, profile=profile)
                value = json.loads(initial.read_text())
                note = value['notes'][0]
                self.assertGreater(note['soundOff'], note['release'])
                note['release'] -= .1
                note['physicalRelease'] = note['release']
                note['duration'] = note['release'] - note['time']
                note['releaseSource'] = 'pedal-assisted-hand-transfer'
                self.assertLess(note['release'], note['nativeRelease']+value['leadInSeconds'])
                piece, report = self.mechanical_report(value)
                result = self.run_transfer(piece, report, self.root/'forbidden-old-off.json')
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('Canonical physical stroke differs' if profile.endswith('v6')
                              else 'unique native plan release', result.stderr)
                evidence = self.raw_snapshot(piece, report)
                wrist = base.save(self.root/'old-off-wrist.json', evidence)
                output = self.root/'old-off-promoted.json'
                result = self.run_export(source, piece, wrist, output, policy='native-source/v1')
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('Frozen canonical physical stroke differs' if profile.endswith('v6')
                              else 'unique native plan release', result.stderr)
                self.assertFalse(output.exists())


if __name__ == '__main__':
    unittest.main(verbosity=2)
