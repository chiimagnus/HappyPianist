"""Regress millimetre triangle crossings in the real Blender asset generator.

Run from any directory:
  blender -b --python-exit-code 1 --python test-performer-geometry.py

The fixtures are original f32 Three-deformed CC0 hand triangles. Expected line
lengths were independently computed by double-precision plane intersection.
This tests noncoplanar pairs only; no general collision-free claim is made.
"""
from pathlib import Path
import importlib.util
import itertools
import json
import unittest
import numpy as np

HERE = Path(__file__).resolve().parent
spec = importlib.util.spec_from_file_location('performer_geometry', HERE.parent / 'performer' / 'performer.py')
performer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(performer)
FIXTURES = json.loads((HERE / 'performer-geometry-fixtures.json').read_text())['witnesses']


class PerformerGeometryTests(unittest.TestCase):
    def test_original_skin_witnesses_and_vertex_order(self):
        self.assertEqual(len(FIXTURES), 24)
        permutations = list(itertools.permutations(range(3)))
        for witness in FIXTURES:
            self.assertTrue(set(witness['sourceIDs'][0]).isdisjoint(witness['sourceIDs'][1]))
            a, b = np.asarray(witness['triangles'])
            for ia in permutations:
                for ib in permutations:
                    with self.subTest(pose=witness['pose'], side=witness['side'], a=ia, b=ib):
                        length, _ = performer.noncoplanar_triangle_crossing(a[list(ia)], b[list(ib)])
                        self.assertAlmostEqual(length, witness['lineMM'] / 1000, delta=1e-10)

    def test_scale_rotation_translation_and_garment_caller(self):
        for witness in FIXTURES:
            a, b = np.asarray(witness['triangles'])
            for theta, factor, shift in itertools.product((0., .37, 1.91), (1e-3, 1., 1e3), ((0, 0, 0), (12.3, -8.9, 1.7))):
                c, s = np.cos(theta), np.sin(theta)
                rotation = np.array([[c, 0, s], [0, 1, 0], [-s, 0, c]])
                ta, tb = [p @ rotation.T * factor + np.asarray(shift) for p in (a, b)]
                with self.subTest(pose=witness['pose'], theta=theta, factor=factor, shift=shift):
                    length, _ = performer.noncoplanar_triangle_crossing(ta, tb)
                    self.assertAlmostEqual(length / factor, witness['lineMM'] / 1000, delta=2e-9)
                    pairs, affected = performer.garment_crossings(np.concatenate((ta, tb)), [(0, 1, 2), (3, 4, 5)])
                    expected = [(0, 1)] if witness['lineMM'] / 1000 * factor > 1e-6 else []
                    self.assertEqual(pairs, expected)
                    self.assertEqual(affected, set(range(6)) if expected else set())

    @staticmethod
    def crossing(length):
        a = np.array([[0, 0, 0], [2 * length, 0, 0], [0, 2 * length, 0.]])
        b = np.array([[.25 * length, .25 * length, -length], [.25 * length, .25 * length, length], [1.25 * length, .25 * length, 0.]])
        return a, b

    def test_unchanged_engineering_thresholds_and_separation(self):
        for expected in (.0000005, .0000015, .000049, .000051, .001, .01):
            a, b = self.crossing(expected)
            length, _ = performer.noncoplanar_triangle_crossing(a, b)
            self.assertAlmostEqual(length, expected, delta=1e-12)
            separated, _ = performer.noncoplanar_triangle_crossing(a, b + np.array([0, 0, 3 * expected]))
            self.assertEqual(separated, 0)
            pairs, _ = performer.garment_crossings(np.concatenate((a, b)), [(0, 1, 2), (3, 4, 5)])
            self.assertEqual(bool(pairs), expected > 1e-6)
            self.assertEqual(length > .00005, expected > .00005)

    def test_shared_source_edge_exclusion_belongs_to_caller(self):
        a = np.array([[0, 0, 0], [.002, 0, 0], [0, .002, 0.]])
        b = np.array([[0, 0, 0], [.002, 0, 0], [.001, 0, .002]])
        length, _ = performer.noncoplanar_triangle_crossing(a, b)
        self.assertAlmostEqual(length, .002, delta=1e-12)
        pairs, affected = performer.garment_crossings(np.concatenate((a, b[2:])), [(0, 1, 2), (0, 1, 3)])
        self.assertEqual((pairs, affected), ([], set()))

    def test_coplanar_overlap_is_outside_transverse_crossing_scope(self):
        a = np.array([[0, 0, 0], [.002, 0, 0], [0, .002, 0.]])
        b = a + np.array([.0001, .0001, 0])
        length, _ = performer.noncoplanar_triangle_crossing(a, b)
        self.assertEqual(length, 0)

    def test_invalid_geometry_fails_explicitly(self):
        a, b = self.crossing(.001)
        for invalid in (np.full((3, 3), float('nan')), np.zeros((3, 3)), np.ones((2, 3))):
            with self.subTest(invalid=invalid.tolist()), self.assertRaises(ValueError):
                performer.noncoplanar_triangle_crossing(invalid, b)
        with self.assertRaises(ValueError):
            performer.garment_crossings(np.full((6, 3), float('inf')), [(0, 1, 2), (3, 4, 5)])


if __name__ == '__main__':
    unittest.main(argv=[str(Path(__file__))], verbosity=2)
