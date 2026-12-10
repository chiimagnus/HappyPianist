"""Independent UV matrix oracle for the remaining GLB performer helpers."""
from pathlib import Path
import base64
import importlib.util
import math
import tempfile
import unittest

import numpy as np

ROOT = Path(__file__).resolve().parents[3]


def module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


static = module('tested_glb_support', Path(__file__).resolve().parents[1] / 'native/recital_glb_support.py')
IMAGE = base64.b64decode('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVQIHWP4z8DwHwAFgAI/ScLbtAAAAABJRU5ErkJggg==')


def fixture():
    arrays = [
        np.array([[0, 0, 0], [1, 0, 0], [0, 1, 0]], dtype='<f4'),
        np.tile(np.array([0, 0, 1], dtype='<f4'), (3, 1)),
        np.array([[0, 0], [1, 0], [0, 1]], dtype='<f4'),
        np.array([0, 1, 2], dtype='<u2'),
    ]
    binary, views, accessors = bytearray(), [], []
    for values in arrays:
        binary.extend(b'\0' * (-len(binary) % 4))
        views.append({'buffer': 0, 'byteOffset': len(binary), 'byteLength': values.nbytes})
        binary.extend(values.tobytes())
        kind = f'VEC{values.shape[1]}' if values.ndim == 2 else 'SCALAR'
        accessors.append({'bufferView': len(views) - 1,
                          'componentType': 5126 if values.dtype.kind == 'f' else 5123,
                          'count': len(values), 'type': kind})
    binary.extend(b'\0' * (-len(binary) % 4))
    views.append({'buffer': 0, 'byteOffset': len(binary), 'byteLength': len(IMAGE)})
    binary.extend(IMAGE)
    document = {
        'asset': {'version': '2.0'}, 'scene': 0, 'scenes': [{'nodes': [0]}],
        'nodes': [{'name': 'Node', 'mesh': 0}],
        'meshes': [{'primitives': [{'attributes': {'POSITION': 0, 'NORMAL': 1, 'TEXCOORD_0': 2},
                                   'indices': 3, 'material': 0}]}],
        'materials': [
            {'name': 'A', 'pbrMetallicRoughness': {'baseColorFactor': [1, 0, 0, 1]}},
            {'name': 'B', 'pbrMetallicRoughness': {'baseColorFactor': [0, 1, 0, 1]}},
        ],
        'textures': [{'source': 0}], 'images': [{'mimeType': 'image/png', 'bufferView': 4}],
        'bufferViews': views, 'accessors': accessors, 'buffers': [{'byteLength': len(binary)}],
    }
    return document, binary


class GLBMaterialInputTests(unittest.TestCase):
    def setUp(self):
        (ROOT / '.build').mkdir(exist_ok=True)
        self.temporary = tempfile.TemporaryDirectory(prefix='r1-static-contract-', dir=ROOT / '.build')
        self.work = Path(self.temporary.name)
        self.addCleanup(self.temporary.cleanup)

    def test_uv_basis_change_matches_independent_matrix_composition(self):
        document, binary = fixture()
        random = np.random.default_rng(20261206)
        maximum = 0
        for index in range(100):
            scale = random.uniform(-4, 4, 2)
            offset = random.uniform(-2, 2, 2)
            angle = float(random.uniform(-math.pi, math.pi))
            info = {'index': 0, 'extensions': {'KHR_texture_transform': {
                'scale': scale.tolist(), 'offset': offset.tolist(), 'rotation': angle,
            }}}
            transform = static.texture_source((document, bytes(binary)), info, self.work)
            s = np.asarray(transform['scale']); t = np.asarray(transform['translation'])
            r = math.radians(transform['rotationDegrees'])
            actual = np.array([[math.cos(r), -math.sin(r)], [math.sin(r), math.cos(r)]]) @ np.diag(s)
            source = np.array([[math.cos(angle), -math.sin(angle)],
                               [math.sin(angle), math.cos(angle)]]) @ np.diag(scale)
            for uv in random.uniform(-2, 3, (25, 2)):
                expected = source @ uv + offset
                expected[1] = 1 - expected[1]
                native = actual @ np.array([uv[0], 1 - uv[1]]) + t
                maximum = max(maximum, float(np.max(np.abs(expected - native))))
        self.assertLessEqual(maximum, 2e-6)


if __name__ == '__main__':
    unittest.main(argv=['test_recital_glb_support.py'])
