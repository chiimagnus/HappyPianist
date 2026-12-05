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

    def mechanical_fixture(self, notes=None):
        if notes is None:
            held = self.native_note(duration=8, kind='quarter', notations='<technical><fingering>1</fingering></technical>')
            rest = '<note><rest/><duration>1</duration><type>32nd</type><staff>1</staff></note>'
            notes = held + '<backup><duration>8</duration></backup>' + rest
            notes += self.native_note('E', notations='<technical><fingering>2</fingering></technical>')
            notes += self.native_note('G', notations='<technical><fingering>3</fingering></technical>')
        result, source, output = self.native_source_candidate(notes)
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

    def test_v3_shared_rearm_keeps_release_end_witness_and_idle_hand(self):
        note = self.native_note(notations='<technical><fingering>2</fingering></technical>')
        source, piece, report = self.mechanical_fixture(note*4)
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
        source, initial, _ = self.mechanical_fixture(notes)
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
        source, initial, _ = self.mechanical_fixture(self.native_note())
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
            source, initial, _ = self.mechanical_fixture(note)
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
        source, initial, _ = self.mechanical_fixture(self.native_note())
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
        source, initial, _ = self.mechanical_fixture(notes)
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
        self.assertIn('unique native plan release', result.stderr)
        evidence = self.raw_snapshot(piece, report)
        wrist = base.save(self.root/'old-off-wrist.json', evidence)
        output = self.root/'old-off-promoted.json'
        result = self.run_export(source, piece, wrist, output, policy='native-source/v1')
        self.assertNotEqual(result.returncode, 0)
        self.assertIn('unique native plan release', result.stderr)
        self.assertFalse(output.exists())


if __name__ == '__main__':
    unittest.main(verbosity=2)
