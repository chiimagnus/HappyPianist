#!/usr/bin/env python3
"""Native R1 plan export and canonical ownership contracts."""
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
        result = self.run_tool(['--recital-plan', source, output])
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
        repeat = self.run_tool(['--recital-plan', source, second])
        self.assertEqual(repeat.returncode, 0, repeat.stderr)
        self.assertEqual(output.read_bytes(), second.read_bytes())
        self.assertIn('not motion or performance acceptance', result.stdout)
        self.assertIn(base.digest(output.read_bytes()), result.stdout)
        self.assertIn(base.digest(source.read_bytes()), result.stdout)
        self.assertEqual(json.loads(piece.read_text()), original)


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
                plan = piece.parent / 'final-rest-plan.json'
                projection = piece.parent / 'final-rest-projection.json'
                result = self.run_tool(['--recital-plan', source, plan, '--research-projection', projection])
                self.assertEqual(result.returncode, 0, result.stderr)
                self.assertEqual(projection.read_bytes(), piece.read_bytes())
                self.assertAlmostEqual(original['duration'], boundary + 1)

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
                    result = self.run_tool(['--recital-plan', source, output])
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertTrue(output.exists())
                    if final_control:
                        self.assertEqual(len(original['pedals']), 1)
                        self.assertAlmostEqual(original['pedals'][0]['time'], 3.4 + pause)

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
                    result = self.run_tool(['--recital-plan', source, output])
                    self.assertNotEqual(result.returncode, 0)
                    self.assertEqual(protected.read_bytes(), before)
        output = self.root / 'existing.json'
        output.write_bytes(b'existing output')
        result = self.run_tool(['--recital-plan', source, output])
        self.assertNotEqual(result.returncode, 0)
        self.assertEqual(output.read_bytes(), b'existing output')
        repository = base.REPO
        for directory in (repository / 'Resources/Piano',
                          repository / 'Resources/Performer', repository / 'Resources/App',
                          repository / 'Packages/RealityKitContent', repository / 'docs'):
            with self.subTest(production=directory):
                forbidden = directory / ('recital-plan-forbidden-'+str(base.os.getpid())+'.json')
                self.assertFalse(forbidden.exists())
                self.addCleanup(lambda path=forbidden: path.unlink(missing_ok=True))
                result = self.run_tool(['--recital-plan', source, forbidden])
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
                             else [command, source, output])
                result = self.run_tool(arguments)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn('new, distinct private', result.stderr)
                self.assertFalse(parent.exists())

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
        result = self.run_tool(['--recital-plan', source, archive])
        self.assertEqual(result.returncode, 0, result.stderr)
        plan = json.loads(archive.read_text())
        self.assertEqual(len(plan['noteEvents']), 3)
        self.assertEqual(len(plan['physicalKeyPlan']['strokes']), 2)


    def test_v6_repeated_tie_requires_complete_logical_ownership_and_declared_gaps(self):
        source, initial = self.tied_ownership_fixture()
        original = json.loads(initial.read_bytes())
        self.assertEqual(len(original['notes']), 6)
        self.assertEqual(len(original['logicalNotes']), 6)
        rearmed = [n['id'] for n in original['notes'] if 'rearmForEventID' in n]
        continued = sorted({o['noteEventID'] for n in original['notes'] for o in n['owners']
                            if o['noteEventID'] != n['id']})
        self.assertEqual(len(rearmed), 4)
        self.assertEqual(len(continued), 2)
        plan = self.root / 'repeat-tie-plan.json'
        result = self.run_tool(['--recital-plan', source, plan])
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assert_plan_matches_piece(plan, original)

    def test_formal_plan_takes_no_frozen_projection_or_keyboard_override(self):
        source, piece = self.candidate_fixture()
        plan = self.root / 'no-plan.json'
        before = piece.read_bytes()
        for arguments in (['--recital-plan', source, piece, base.GEOMETRY, plan],
                          ['--recital-plan', source, plan, '--keyboard-geometry', base.GEOMETRY]):
            with self.subTest(arguments=arguments):
                self.assertNotEqual(self.run_tool(arguments).returncode, 0)
                self.assertFalse(plan.exists())
        self.assertEqual(piece.read_bytes(), before)

    def test_research_projection_is_output_only_and_keeps_requested_configuration(self):
        source, piece = self.candidate_fixture()
        original = json.loads(piece.read_bytes())
        configuration = original['source']['jointPlanning']
        configuration['leadInSeconds'] = 2.25
        requested = base.save(self.root / 'planning-configuration.json', configuration)
        plan = self.root / 'different-lead-plan.json'
        projection = self.root / 'different-lead-projection.json'
        options = ['--planning-configuration', requested]
        result = self.run_tool(['--recital-plan', source, plan, '--research-projection', projection, *options])
        self.assertEqual(result.returncode, 0, result.stderr)
        projected = json.loads(projection.read_bytes())
        archive = self.assert_plan_matches_piece(plan, projected)
        self.assertEqual(archive['physicalKeyPlan']['planning']['configuration'], configuration)
        self.assertEqual(projected['leadInSeconds'], 2.25)
        self.assertAlmostEqual(projected['notes'][0]['time'] - original['notes'][0]['time'], 1.25)
        for bad in (plan, source, self.root / 'absent-root' / 'record.json'):
            output = bad if bad == plan else self.root / 'absent-root'
            if bad == source:
                output = self.root / 'unused-plan.json'
            rejected = self.run_tool(['--recital-plan', source, output, '--research-projection', bad, *options])
            self.assertNotEqual(rejected.returncode, 0, rejected.stdout)
        self.assertFalse((self.root / 'absent-root').exists())
        self.assertFalse((self.root / 'unused-plan.json').exists())
        self.assertEqual(requested.read_text(), json.dumps(configuration, ensure_ascii=False, indent=2)+'\n')


    def test_recital_performance_embeds_the_same_plan_and_no_hidden_companions(self):
        source, study = self.candidate_fixture()
        result, plan = self.export_plan(source=source)
        self.assertEqual(result.returncode, 0, result.stderr)
        path = self.root / '曲目.hpperformance'
        title = '引号 "曲目" & 标题'
        projection = self.root / 'explicit-projection.json'
        result = self.run_tool(['--recital-performance', source, path, '--title', title,
                                '--research-projection', projection])
        self.assertEqual(result.returncode, 0, result.stderr)
        document = json.loads(path.read_bytes())
        self.assertEqual(set(document), {'version', 'title', 'planJSON'})
        self.assertEqual(document['version'], 1)
        self.assertEqual(document['title'], title)
        self.assertEqual(document['planJSON'].encode('utf-8'), plan.read_bytes())
        self.assertEqual(projection.read_bytes(), study.read_bytes())

    def test_recital_performance_embeds_original_matching_research_object(self):
        source, _ = self.candidate_fixture()
        result, plan = self.export_plan(source=source)
        self.assertEqual(result.returncode, 0, result.stderr)
        prefix = 'Stage configuration: rain-v4; physicalIdentity: '
        physical = next(line.removeprefix(prefix) for line in result.stdout.splitlines() if line.startswith(prefix))
        digest = base.digest(plan.read_bytes())
        motion = {'version': 2, 'kind': 'research-local-trs/v2',
                  'identities': {'score': base.digest(source.read_bytes()), 'plan': digest,
                                 'physicalConfiguration': physical},
                  'rotationFrames': [{'time': 1.6000000000000001, 'rotations': [[0., 0., 0., 1.]]}]}
        # A wire-level fixture only; the App's native contract validates full poses and coverage.
        candidate = base.save(self.root / 'research.json', motion)
        output = self.root / 'motion.hpperformance'
        generated = self.run_tool(['--recital-performance', source, output, '--motion', candidate])
        self.assertEqual(generated.returncode, 0, generated.stderr)
        self.assertIn(candidate.read_bytes(), output.read_bytes())
        self.assertEqual(json.loads(output.read_bytes())['motion'], motion)
        for field in motion['identities']:
            old = motion['identities'][field]
            motion['identities'][field] = '0' * 64
            alternate = base.save(self.root / f'wrong-{field}.json', motion)
            rejected = self.root / f'{field}.hpperformance'
            result = self.run_tool(['--recital-performance', source, rejected, '--motion', alternate])
            self.assertNotEqual(result.returncode, 0)
            self.assertIn('does not match the exact version 2', result.stderr)
            self.assertFalse(rejected.exists())
            motion['identities'][field] = old
        motion.update(version=1, kind='research-local-trs/v1')
        alternate = base.save(self.root / 'obsolete.json', motion)
        rejected = self.root / 'obsolete.hpperformance'
        self.assertNotEqual(self.run_tool(['--recital-performance', source, rejected, '--motion', alternate]).returncode, 0)
        self.assertFalse(rejected.exists())

    def test_recital_performance_requires_distinct_extension_and_nonempty_title(self):
        source, _ = self.candidate_fixture()
        path = self.root / 'ambiguous.json'
        output = path.with_suffix('.hpperformance')
        for args in (['--recital-performance', source, path],
                     ['--recital-performance', source, output, '--title', '   '],
                     ['--recital-plan', source, output],
                     ['--recital-plan', source, path, '--research-projection', output],
                     ['--source-candidate', source, output, '--interpretation-profile', 'r1-piano-physical-ownership-v6']):
            with self.subTest(args=args):
                result = self.run_tool(args)
                self.assertNotEqual(result.returncode, 0)
                self.assertFalse(path.exists())
                self.assertFalse(output.exists())


if __name__ == '__main__':
    unittest.main(verbosity=2)
