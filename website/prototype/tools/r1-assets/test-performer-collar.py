"""Verify collar construction against a frozen full actor whose neck is already cut.

blender -b --factory-startup --python-exit-code 1 --python this_file -- --blend /path/to/performer.blend
"""
from pathlib import Path
import argparse, hashlib, importlib.util, sys, unittest
import bpy
import numpy as np

parser = argparse.ArgumentParser()
parser.add_argument('--blend', type=Path, required=True)
args = parser.parse_args(sys.argv[sys.argv.index('--') + 1:])
source = args.blend.resolve()
source_digest = hashlib.sha256(source.read_bytes()).hexdigest()
spec = importlib.util.spec_from_file_location('tested_collar_source', Path(__file__).with_name('performer.py'))
performer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(performer)


def coordinates(points):
    values = np.empty(len(points) * 3, dtype=np.float32)
    points.foreach_get('co', values)
    return values.reshape(-1, 3)


def shape_settings(body):
    keys = body.data.shape_keys
    return None if keys is None else {
        'active': body.active_shape_key_index,
        'relative': keys.use_relative,
        'keys': [(k.name, k.relative_key.name, k.value, k.mute, k.interpolation,
                  k.slider_min, k.slider_max) for k in keys.key_blocks],
    }


class CollarSourceTests(unittest.TestCase):
    def check_collar(self, mode):
        bpy.ops.wm.open_mainfile(filepath=str(source))
        performer.RIG = bpy.data.objects['PerformerRig']
        body = bpy.data.objects['Performer_Skin']
        sweater = bpy.data.objects['Performer_Sweater']
        self.assertIsNotNone(body.data.shape_keys)
        self.assertGreaterEqual(len(body.data.shape_keys.key_blocks), 3)
        if mode == 'active expression':
            body.active_shape_key_index = 2
            body.data.shape_keys.key_blocks[1].value = .37
            body.data.shape_keys.key_blocks[2].value = .61
        elif mode == 'relative expression':
            body.active_shape_key_index = 1
            body.data.shape_keys.key_blocks[2].relative_key = body.data.shape_keys.key_blocks[1]
            body.data.shape_keys.key_blocks[2].value = .43
            body.data.shape_keys.key_blocks[1].mute = True
        elif mode == 'without shape keys':
            body.shape_key_clear()
        bpy.context.view_layer.update()
        keys = body.data.shape_keys
        expected = coordinates(keys.reference_key.data if keys else body.data.vertices)
        shapes = {k.name: coordinates(k.data) for k in keys.key_blocks} if keys else {}
        settings = shape_settings(body)
        weights = [[(g.group, g.weight) for g in v.groups] for v in body.data.vertices]
        polygons = [tuple(p.vertices) for p in body.data.polygons]
        matrix = body.matrix_world.copy()
        captured = []
        original_bvh = performer.BVHTree

        class Probe:
            @staticmethod
            def FromPolygons(points, faces, *arguments, **keywords):
                points, faces = list(points), list(faces)
                captured.append(np.array([p[:] for p in points], dtype=np.float32))
                return original_bvh.FromPolygons(points, faces, *arguments, **keywords)

        old_collar = bpy.data.objects.get('Performer_Collar')
        if old_collar is not None:
            bpy.data.objects.remove(old_collar, do_unlink=True)
        performer.BVHTree = Probe
        try:
            result = performer.make_collar(body, sweater)
        finally:
            performer.BVHTree = original_bvh
        self.assertEqual(len(result), 1)
        self.assertEqual(result[0].name, 'Performer_Collar')
        self.assertGreater(len(result[0].data.vertices), 0)
        self.assertGreaterEqual(len(captured), 1)
        np.testing.assert_array_equal(captured[0], expected)
        self.assertEqual([tuple(p.vertices) for p in body.data.polygons], polygons)
        self.assertEqual([[(g.group, g.weight) for g in v.groups] for v in body.data.vertices], weights)
        self.assertEqual(shape_settings(body), settings)
        self.assertEqual(body.matrix_world, matrix)
        np.testing.assert_array_equal(coordinates(body.data.vertices), expected)
        if shapes:
            self.assertEqual(set(shapes), {k.name for k in body.data.shape_keys.key_blocks})
            for key in body.data.shape_keys.key_blocks:
                np.testing.assert_array_equal(coordinates(key.data), shapes[key.name])
        else:
            self.assertIsNone(body.data.shape_keys)
        points, triangles, owners = [], [], []
        for obj in (body, result[0]):
            mesh = obj.data
            mesh.calc_loop_triangles()
            basis = mesh.shape_keys.reference_key.data if mesh.shape_keys else mesh.vertices
            offset = len(points)
            points.extend(obj.matrix_world @ vertex.co for vertex in basis)
            triangles.extend(tuple(offset + i for i in triangle.vertices) for triangle in mesh.loop_triangles)
            owners.extend([obj.name] * len(mesh.loop_triangles))
        pairs, _ = performer.garment_crossings(points, triangles)
        crossings = [(a, b) for a, b in pairs if owners[a] != owners[b]]
        print(f'{mode}: collar/skin crossing triangles = {len(crossings)}', flush=True)
        self.assertEqual(len(crossings), 0, crossings[:6])
        self.assertEqual(hashlib.sha256(source.read_bytes()).hexdigest(), source_digest)

    def test_full_collar_preserves_basis_expressions_and_shape_free_source(self):
        for mode in ('neutral', 'active expression', 'relative expression', 'without shape keys'):
            with self.subTest(mode=mode):
                self.check_collar(mode)


if __name__ == '__main__':
    unittest.main(argv=[str(Path(__file__))], verbosity=2)
