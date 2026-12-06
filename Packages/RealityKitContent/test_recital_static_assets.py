"""Run with Blender --background --python-exit-code 1 --python this_file.

These regressions originate from an independent review that reproduced silent
negative indexing, fractional triangle indices, missing UVs and invalid material
values. The matrix oracle uses F * (T R S) * F independently of the exporter.
"""
from pathlib import Path
import base64
import importlib.util
import math
import struct
import tempfile
import unittest
import json

import numpy as np
from pxr import Sdf, Usd, UsdShade

ROOT = Path(__file__).resolve().parents[2]


def module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


static = module('tested_static', Path(__file__).with_name('recital_static_assets.py'))
reader = module('source_reader', ROOT / 'website/prototype/tools/r1-assets/verify-performer-mechanics.py')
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


def write_glb(path, document, binary):
    data = json.dumps(document, separators=(',', ':')).encode()
    data += b' ' * (-len(data) % 4)
    binary = bytes(binary) + b'\0' * (-len(binary) % 4)
    header = struct.pack('<III', 0x46546C67, 2, 28 + len(data) + len(binary))
    path.write_bytes(header + struct.pack('<II', len(data), 0x4E4F534A) + data
                    + struct.pack('<II', len(binary), 0x004E4942) + binary)


class StaticAssetContractTests(unittest.TestCase):
    def setUp(self):
        (ROOT / '.build').mkdir(exist_ok=True)
        self.temporary = tempfile.TemporaryDirectory(prefix='r1-static-contract-', dir=ROOT / '.build')
        self.work = Path(self.temporary.name)
        self.addCleanup(self.temporary.cleanup)

    def test_invalid_inputs_cannot_silently_change_source_meaning(self):
        cases = ['valid', 'negative-material', 'fractional-indices', 'missing-uv1',
                 'unsupported-uv2', 'negative-texture', 'nan-factor', 'matrix-and-trs']
        for name in cases:
            with self.subTest(name=name):
                document, binary = fixture()
                pbr = document['materials'][0]['pbrMetallicRoughness']
                if name == 'negative-material':
                    document['meshes'][0]['primitives'][0]['material'] = -1
                if name == 'fractional-indices':
                    document['bufferViews'][3].update(byteOffset=len(binary), byteLength=12)
                    binary.extend(struct.pack('<fff', 0, 1.5, 2))
                    document['buffers'][0]['byteLength'] = len(binary)
                    document['accessors'][3]['componentType'] = 5126
                if name in ['missing-uv1', 'unsupported-uv2', 'negative-texture']:
                    pbr['baseColorTexture'] = {
                        'index': -1 if name == 'negative-texture' else 0,
                        'texCoord': 2 if name == 'unsupported-uv2' else 1 if name == 'missing-uv1' else 0,
                    }
                if name == 'nan-factor':
                    pbr['roughnessFactor'] = float('nan')
                if name == 'matrix-and-trs':
                    document['nodes'][0].update(matrix=np.eye(4).reshape(-1).tolist(), translation=[4, 5, 6])
                folder = self.work / name
                folder.mkdir()
                source = folder / 'source.glb'
                write_glb(source, document, binary)
                if name == 'valid':
                    _, _, _, report = static.export_static_glb(source, folder / 'result.usdc', reader)
                    self.assertEqual(report['meshes'], 1)
                    self.assertEqual(report['maximumSurfaceErrorM'], 0)
                else:
                    with self.assertRaises(ValueError):
                        static.export_static_glb(source, folder / 'result.usdc', reader)

    def test_uv_basis_change_matches_independent_matrix_composition(self):
        document, binary = fixture()
        stage = Usd.Stage.CreateInMemory()
        random = np.random.default_rng(20261206)
        maximum = 0
        for index in range(100):
            scale = random.uniform(-4, 4, 2)
            offset = random.uniform(-2, 2, 2)
            angle = float(random.uniform(-math.pi, math.pi))
            info = {'index': 0, 'extensions': {'KHR_texture_transform': {
                'scale': scale.tolist(), 'offset': offset.tolist(), 'rotation': angle,
            }}}
            static.texture(stage, Sdf.Path('/T' + str(index)), (document, bytes(binary)),
                           info, self.work, 'raw', [1] * 4, [0] * 4)
            transform = UsdShade.Shader(stage.GetPrimAtPath('/T' + str(index) + '/Transform'))
            s = np.asarray(transform.GetInput('scale').Get())
            t = np.asarray(transform.GetInput('translation').Get())
            r = math.radians(transform.GetInput('rotation').Get())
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
    unittest.main(argv=['test_recital_static_assets.py'])
