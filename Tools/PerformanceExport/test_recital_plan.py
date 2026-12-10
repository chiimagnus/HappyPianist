#!/usr/bin/env python3
"""Native R1 plan export and canonical ownership contracts."""
import copy
import json
import unittest
import test_contracts as base


class RecitalPlanContracts(base.ExportContracts):
    def candidate_fixture(self, notes=None, profile='r1-piano-physical-ownership-v6'):
        if notes is None:
            held = self.native_note(duration=8, kind='quarter', notations='<technical><fingering>1</fingering></technical>')
            rest = '<note><rest/><duration>1</duration><type>32nd</type><staff>1</staff></note>'
            notes = held + '<backup><duration>8</duration></backup>' + rest
            notes += self.native_note('E', notations='<technical><fingering>2</fingering></technical>')
            notes += self.native_note('G', notations='<technical><fingering>3</fingering></technical>')
        result, source, output = self.native_source_candidate(notes, profile=profile)
        self.assertEqual(result.returncode, 0, result.stderr)
        return source, output

    def reject_plan(self, source, changed, label):
        frozen = changed.read_bytes()
        output = self.root / (label + '.json')
        result = self.run_tool(['--recital-plan', source, changed, base.GEOMETRY, output])
        self.assertNotEqual(result.returncode, 0, result.stdout)
        self.assertFalse(output.exists())
        self.assertEqual(changed.read_bytes(), frozen)

    def test_retired_web_export_and_wrist_preview_cannot_write_output(self):
        source, piece = self.candidate_fixture()
        wrist = base.save(self.root / 'retired-wrist.json', {})
        output = self.root / 'retired-output.json'
        for arguments in ([source, output, wrist, '--performance-input', piece, '--hand-policy', 'native-source/v1'],
                          ['--fingering-probe', piece, output, '--release-wrists', wrist]):
            result = self.run_tool(arguments)
            self.assertNotEqual(result.returncode, 0)
            self.assertFalse(output.exists())

    def test_recital_plan_retains_the_same_native_facts_without_promoting_motion(self):
        source, piece = self.candidate_fixture()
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
        source, piece = self.candidate_fixture(self.native_note())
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
        source, piece = self.candidate_fixture(self.native_note())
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
        source, piece = self.candidate_fixture()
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
        repository = base.REPO
        for directory in (repository / 'Resources/Music', repository / 'Resources/Piano',
                          repository / 'Resources/Performer', repository / 'Resources/App',
                          repository / 'Packages/RealityKitContent', repository / 'docs'):
            with self.subTest(production=directory):
                forbidden = directory / ('recital-plan-forbidden-'+str(base.os.getpid())+'.json')
                self.assertFalse(forbidden.exists())
                self.addCleanup(lambda path=forbidden: path.unlink(missing_ok=True))
                result = self.run_tool(['--recital-plan', source, piece, base.GEOMETRY, forbidden])
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(forbidden.exists())


    def test_private_exports_reject_repository_alias_and_missing_parents(self):
        source, piece = self.candidate_fixture()
        alias = self.root / 'repository-alias'
        alias.symlink_to(base.REPO, target_is_directory=True)
        parent = alias / ('forbidden-export-' + str(base.os.getpid()))
        self.assertFalse(parent.exists())
        for command in ('--source-candidate', '--recital-plan'):
            with self.subTest(command=command):
                output = parent / 'nested' / 'output.json'
                arguments = ([command, source, output, '--interpretation-profile',
                              'r1-piano-physical-ownership-v6'] if command == '--source-candidate'
                             else [command, source, piece, base.GEOMETRY, output])
                result = self.run_tool(arguments)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('new private', result.stderr)
                self.assertFalse(parent.exists())

    def test_v6_physical_wire_is_complete_and_tampering_cannot_reach_formal_output(self):
        source, piece = self.candidate_fixture()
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
                changed = base.save(self.root / f'wire-input-{label}.json', value)
                self.reject_plan(source, changed, f'wire-rejected-{label}')


    def test_v6_unison_polyphony_reaches_one_complete_physical_event_stream(self):
        source, piece = self.candidate_fixture(self.native_unison_notes())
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
        archive = self.root / 'unison-recital-plan.json'
        result = self.run_tool(['--recital-plan', source, piece, base.GEOMETRY, archive])
        self.assertEqual(result.returncode, 0, result.stderr)
        plan = json.loads(archive.read_text())
        self.assertEqual(len(plan['noteEvents']), 3)
        self.assertEqual(len(plan['physicalKeyPlan']['strokes']), 2)


    def test_v6_unison_partition_rejects_incomplete_duplicate_foreign_and_extra_attacks(self):
        source, piece = self.candidate_fixture(self.native_unison_notes())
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
                changed = base.save(self.root / f'partition-input-{label}.json', value)
                self.reject_plan(source, changed, f'partition-rejected-{label}')


    def test_v6_grouped_attacks_cannot_hide_in_the_legacy_schema(self):
        legacy = copy.deepcopy(self.original)
        legacy['notes'][0]['attackEventIDs'] = [legacy['notes'][0]['id']]
        rejected, output, _ = self.probe(legacy, policy='native-source/v1')
        self.assertNotEqual(rejected.returncode, 0)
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
        plan = self.root / 'real-satie-plan.json'
        result = self.run_tool(['--recital-plan', base.LEGACY_SOURCE, initial, base.GEOMETRY, plan])
        self.assertEqual(result.returncode, 0, result.stderr)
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
                changed = base.save(self.root / f'incomplete-ownership-{index}.json', value)
                self.reject_plan(base.LEGACY_SOURCE, changed, f'incomplete-ownership-plan-{index}')


    def test_v6_canonical_ownership_rejects_exporter_hand_and_release_rewriting(self):
        source, piece = self.candidate_fixture()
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


if __name__ == '__main__':
    unittest.main(verbosity=2)
