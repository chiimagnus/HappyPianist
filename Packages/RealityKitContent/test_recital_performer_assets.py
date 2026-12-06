"""Regression tests for the actual literal performer export boundary.

Run from the repository root with Blender --background --factory-startup
--python-exit-code 1 --python Packages/RealityKitContent/test_recital_performer_assets.py.
GPU color/normal and full-performance acceptance are separate from these tests.
"""
from copy import deepcopy
import importlib.util
import json
from pathlib import Path
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch
import zlib

import numpy as np
from pxr import Usd, UsdGeom, UsdSkel

sys.path.insert(0, str(Path(__file__).resolve().parent))
from recital_performer_assets import export_performer_glb

ROOT = Path(__file__).resolve().parents[2]
SPEC = importlib.util.spec_from_file_location('performer_reader', ROOT / 'website/prototype/tools/r1-assets/verify-performer-mechanics.py')
READER = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(READER)


def fixture():
    """Independent small GLB with two joints, two meshes and normal morphs."""
    binary = bytearray()
    views, accessors = [], []

    def view(data):
        binary.extend(b'\0' * (-len(binary) % 4))
        index = len(views)
        views.append({'buffer': 0, 'byteOffset': len(binary), 'byteLength': len(data)})
        binary.extend(data)
        return index

    def add(values, kind, component=5126):
        flat = np.asarray(values).reshape(-1).tolist()
        width = {'SCALAR': 1, 'VEC2': 2, 'VEC3': 3, 'VEC4': 4, 'MAT4': 16}[kind]
        data = struct.pack('<' + {5126: 'f', 5123: 'H', 5121: 'B'}[component] * len(flat), *flat)
        index = len(accessors)
        accessors.append({'bufferView': view(data), 'componentType': component, 'count': len(flat) // width, 'type': kind})
        return index

    def chunk(kind, data):
        return struct.pack('>I', len(data)) + kind + data + struct.pack('>I', zlib.crc32(kind + data) & 0xffffffff)

    png = b'\x89PNG\r\n\x1a\n' + chunk(b'IHDR', struct.pack('>IIBBBBB', 1, 1, 8, 2, 0, 0, 0))
    png += chunk(b'IDAT', zlib.compress(b'\0\x80\x80\xff')) + chunk(b'IEND', b'')
    image_view = view(png)
    position = add([[0, 0, 0], [1, 0, 0], [0, 1, 0]], 'VEC3')
    normal = add([[0, 0, 1]] * 3, 'VEC3')
    uv = add([[0, 0], [1, 0], [0, 1]], 'VEC2')
    color = add([[.5, .2, .1], [.3, .4, .2], [.1, .2, .6]], 'VEC3')
    joints = add([[0, 1, 0, 0]] * 3, 'VEC4', 5121)
    weights = add([[.5, .5, 0, 0]] * 3, 'VEC4')
    indices = add([0, 1, 2], 'SCALAR', 5123)
    binds = add([np.eye(4), np.eye(4)], 'MAT4')
    offset = add([[0, 0, .02], [0, 0, .01], [0, 0, .03]], 'VEC3')
    normal_offset = add([[.01, .02, 0], [.02, .03, 0], [.03, .04, 0]], 'VEC3')
    attrs = {'POSITION': position, 'NORMAL': normal, 'TEXCOORD_0': uv, 'TEXCOORD_1': uv, 'JOINTS_0': joints, 'WEIGHTS_0': weights}
    target = {'POSITION': offset, 'NORMAL': normal_offset}
    primitives = [dict(attributes={**attrs, 'COLOR_0': color}, indices=indices, material=0, targets=[target, target]),
                  dict(attributes=attrs, indices=indices, material=1, targets=[target])]
    asset = {'asset': {'version': '2.0'}, 'scene': 0, 'scenes': [{'nodes': [0]}],
        'extensionsUsed': ['KHR_texture_transform'], 'nodes': [
            {'name': 'PerformerRig', 'children': [1, 3, 4]},
            {'name': 'pelvis', 'children': [2]}, {'name': 'head'},
            {'name': 'Face', 'mesh': 0, 'skin': 0}, {'name': 'Brows', 'mesh': 1, 'skin': 0}],
        'skins': [{'joints': [1, 2], 'inverseBindMatrices': binds}],
        'meshes': [{'primitives': [primitives[0]], 'extras': {'targetNames': ['blink_l', 'blink_r']}, 'weights': [0, 0]},
                   {'primitives': [primitives[1]], 'extras': {'targetNames': ['brow_up']}, 'weights': [0]}],
        'materials': [{'name': 'Skin', 'pbrMetallicRoughness': {'metallicFactor': 0, 'roughnessFactor': .7}},
                      {'name': 'Brow', 'pbrMetallicRoughness': {'baseColorFactor': [.1, .1, .1, 1], 'metallicFactor': 0, 'roughnessFactor': .9}}],
        'textures': [{'source': 0}], 'images': [{'bufferView': image_view, 'mimeType': 'image/png'}],
        'accessors': accessors, 'bufferViews': views, 'buffers': [{'byteLength': len(binary)}]}
    return asset, binary


def save_glb(path, asset, binary):
    payload = json.dumps(asset, separators=(',', ':')).encode()
    payload += b' ' * (-len(payload) % 4)
    binary = bytes(binary) + b'\0' * (-len(binary) % 4)
    data = struct.pack('<II', len(payload), 0x4e4f534a) + payload
    data += struct.pack('<II', len(binary), 0x004e4942) + binary
    path.write_bytes(struct.pack('<III', 0x46546c67, 2, len(data) + 12) + data)


def overwrite_float(asset, binary, accessor, values):
    item = asset['accessors'][accessor]
    view = asset['bufferViews'][item['bufferView']]
    offset = view.get('byteOffset', 0) + item.get('byteOffset', 0)
    struct.pack_into('<' + 'f' * len(values), binary, offset, *values)


def add_author_identity(asset, binary):
    binary.extend(b'\0' * (-len(binary) % 4))
    index = len(asset['accessors'])
    view = len(asset['bufferViews'])
    asset['bufferViews'].append({'buffer': 0, 'byteOffset': len(binary), 'byteLength': 12})
    binary.extend(struct.pack('<fff', 0, 1, 2))
    asset['accessors'].append({'bufferView': view, 'componentType': 5126, 'count': 3, 'type': 'SCALAR'})
    asset['buffers'][0]['byteLength'] = len(binary)
    for mesh in asset['meshes']:
        for primitive in mesh['primitives']:
            primitive['attributes']['_R1_AUTHOR_VERTEX'] = index
    return index


class PerformerExportTests(unittest.TestCase):
    def convert(self, asset, binary, folder):
        source = folder / 'source.glb'
        save_glb(source, asset, binary)
        return export_performer_glb(source, folder / 'performer.usdc', READER)

    def test_all_primitives_morph_positions_normals_and_channels_survive(self):
        asset, binary = fixture()
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            report = self.convert(asset, binary, folder)
            self.assertEqual((report['primitives'], report['vertices'], report['triangles'], report['joints']), (2, 6, 2, 2))
            self.assertEqual(set(report['meshes']), {'Face_P0', 'Brows_P0'})
            self.assertEqual(report['blendShapeChannels'], {'Face': {'Face_blink_l': 'blink_l', 'Face_blink_r': 'blink_r'}, 'Brows': {'Brows_brow_up': 'brow_up'}})
            stage = Usd.Stage.Open(str(folder / 'performer.usdc'))
            self.assertEqual(len([prim for prim in stage.Traverse() if prim.IsA(UsdGeom.Mesh)]), 2)
            for name in ('Face_P0/blink_l', 'Face_P0/blink_r', 'Brows_P0/brow_up'):
                shape = UsdSkel.BlendShape.Get(stage, '/root/PerformerRig/' + name)
                np.testing.assert_array_equal(np.asarray(shape.GetOffsetsAttr().Get()), np.array([[0, 0, .02], [0, 0, .01], [0, 0, .03]], dtype=np.float32))
                np.testing.assert_array_equal(np.asarray(shape.GetNormalOffsetsAttr().Get()), np.array([[.01, .02, 0], [.02, .03, 0], [.03, .04, 0]], dtype=np.float32))
            self.assertLessEqual(report['maximumRestSkinErrorM'], 2e-6)

    def test_each_source_primitive_keeps_its_identity_and_own_morph_targets(self):
        asset, binary = fixture()
        asset['meshes'][0]['primitives'].append(deepcopy(asset['meshes'][0]['primitives'][0]))
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            report = self.convert(asset, binary, folder)
            stage = Usd.Stage.Open(str(folder / 'performer.usdc'))
            self.assertEqual(report['primitives'], 3)
            for name, node, mesh_index, primitive in [('Face_P0', 3, 0, 0), ('Face_P1', 3, 0, 1), ('Brows_P0', 4, 1, 0)]:
                row = report['meshes'][name]
                self.assertEqual(row['source'], {'nodeIndex': node, 'meshIndex': mesh_index, 'primitiveIndex': primitive})
                native = UsdGeom.Mesh.Get(stage, row['path']).GetPrim()
                self.assertEqual(native.GetCustomDataByKey('r1SourceNodeIndex'), node)
                self.assertEqual(native.GetCustomDataByKey('r1SourceMeshIndex'), mesh_index)
                self.assertEqual(native.GetCustomDataByKey('r1SourcePrimitive'), primitive)
            for name in ['Face_P0', 'Face_P1']:
                self.assertEqual(report['meshes'][name]['morphChannels'], [
                    {'name': 'blink_l', 'nativeName': 'Face_blink_l'},
                    {'name': 'blink_r', 'nativeName': 'Face_blink_r'}])
                mesh = UsdGeom.Mesh.Get(stage, report['meshes'][name]['path'])
                targets = UsdSkel.BindingAPI(mesh.GetPrim()).GetBlendShapeTargetsRel().GetTargets()
                self.assertEqual([str(path) for path in targets], [
                    '/root/PerformerRig/' + name + '/blink_l', '/root/PerformerRig/' + name + '/blink_r'])

    def test_author_vertex_identity_survives_material_splits(self):
        asset, binary = fixture()
        add_author_identity(asset, binary)
        asset['meshes'][0]['primitives'].append(deepcopy(asset['meshes'][0]['primitives'][0]))
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            report = self.convert(asset, binary, folder)
            stage = Usd.Stage.Open(str(folder / 'performer.usdc'))
            self.assertEqual(report['primitives'], 3)
            for row in report['meshes'].values():
                identity = UsdGeom.PrimvarsAPI(stage.GetPrimAtPath(row['path'])).GetPrimvar('_R1_AUTHOR_VERTEX')
                self.assertEqual(identity.GetInterpolation(), UsdGeom.Tokens.vertex)
                np.testing.assert_array_equal(identity.ComputeFlattened(), [0, 1, 2])

    def test_invalid_author_vertex_identity_is_not_silently_dropped(self):
        cases = [
            ('negative', lambda a, b, i: overwrite_float(a, b, i, [-1])),
            ('fractional', lambda a, b, i: overwrite_float(a, b, i, [.5])),
            ('overflow', lambda a, b, i: overwrite_float(a, b, i, [2**24])),
            ('nonfinite', lambda a, b, i: overwrite_float(a, b, i, [float('nan')])),
            ('wrong count', lambda a, b, i: a['accessors'][i].update(count=2)),
            ('wrong type', lambda a, b, i: a['accessors'][i].update(type='VEC3', count=1)),
            ('integer component', lambda a, b, i: a['accessors'][i].update(componentType=5123)),
            ('normalized', lambda a, b, i: a['accessors'][i].update(normalized=True)),
            ('partially missing', lambda a, b, i: a['meshes'][1]['primitives'][0]['attributes'].pop('_R1_AUTHOR_VERTEX')),
            ('unknown attribute', lambda a, b, i: a['meshes'][1]['primitives'][0]['attributes'].update(_UNKNOWN_ID=i)),
        ]
        for name, mutate in cases:
            with self.subTest(case=name), tempfile.TemporaryDirectory() as temp:
                asset, binary = fixture()
                identity = add_author_identity(asset, binary)
                mutate(asset, binary, identity)
                with self.assertRaises(ValueError):
                    self.convert(asset, binary, Path(temp))

    def test_saved_author_vertex_identity_corruption_is_rejected(self):
        import recital_performer_assets as exporter
        original = exporter.verify_saved_geometry
        for mutation in ('values', 'interpolation', 'indices'):
            with self.subTest(mutation=mutation), tempfile.TemporaryDirectory() as temp:
                asset, binary = fixture()
                add_author_identity(asset, binary)
                def corrupt(stage, skeleton, expected, *args):
                    identity = UsdGeom.PrimvarsAPI(stage.GetPrimAtPath(expected[0]['path'])).GetPrimvar('_R1_AUTHOR_VERTEX')
                    if mutation == 'values': identity.Set([0., 1., 3.])
                    elif mutation == 'interpolation': identity.SetInterpolation(UsdGeom.Tokens.constant)
                    else: identity.SetIndices([2, 1, 0])
                    return original(stage, skeleton, expected, *args)
                with patch.object(exporter, 'verify_saved_geometry', side_effect=corrupt), self.assertRaises(ValueError):
                    self.convert(asset, binary, Path(temp))

    def test_valid_source_normal_mapping_and_default_morphs_are_explicit(self):
        asset, binary = fixture()
        asset['materials'][1]['normalTexture'] = {'index': 0, 'extensions': {'KHR_texture_transform': {'offset': [-.5, .2], 'scale': [.5, 1]}}}
        asset['nodes'][3]['weights'] = [.2, -.1]
        with tempfile.TemporaryDirectory() as temp:
            folder = Path(temp)
            self.convert(asset, binary, folder)
            stage = Usd.Stage.Open(str(folder / 'performer.usdc'))
            defaults = UsdSkel.Animation.Get(stage, '/root/PerformerRig/Skeleton/ShapeDefaults')
            np.testing.assert_array_equal(np.asarray(defaults.GetBlendShapeWeightsAttr().Get()), np.array([.2, -.1, 0], dtype=np.float32))
            self.assertEqual(len(list((folder / 'textures').iterdir())), 1)

    def test_unsupported_source_contracts_fail_without_silent_omission(self):
        def duplicate_mesh(a, b):
            a['meshes'].append(deepcopy(a['meshes'][0]))

        def global_channels(a, b):
            a['nodes'][3]['name'] = 'A'; a['nodes'][4]['name'] = 'A_B'
            a['meshes'][0]['extras']['targetNames'] = ['B_C', 'D']; a['meshes'][1]['extras']['targetNames'] = ['C']

        def short_uv(a, b):
            a['accessors'][a['meshes'][0]['primitives'][0]['attributes']['TEXCOORD_0']]['count'] = 2

        def shear(a, b):
            a['nodes'][2]['matrix'] = [1, 0, 0, 0, .2, 1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1]

        def zero_normal(a, b):
            overwrite_float(a, b, a['meshes'][0]['primitives'][0]['attributes']['NORMAL'], [0, 0, 0])

        def bad_weights(a, b):
            overwrite_float(a, b, a['meshes'][0]['primitives'][0]['attributes']['WEIGHTS_0'], [.2, .2, .2, .2])

        cases = [
            ('unconsumed mesh', duplicate_mesh, 'each have one source node'),
            ('unconsumed node', lambda a, b: a['nodes'].append({'name': 'Unused'}), 'scene root'),
            ('node name collision', lambda a, b: a['nodes'][4].update(name='Face'), 'unique USD'),
            ('invalid joint name', lambda a, b: a['nodes'][2].update(name='head/eye'), 'unique USD'),
            ('repeated node parent', lambda a, b: a['nodes'][0]['children'].append(2), 'Repeated performer node parent'),
            ('sheared joint', shear, 'Sheared performer'),
            ('mesh coordinate offset', lambda a, b: a['nodes'][3].update(translation=[.1, 0, 0]), 'rig-local'),
            ('wrong skin', lambda a, b: a['nodes'][3].update(skin=True), 'rig-local'),
            ('morph sanitized collision', lambda a, b: a['meshes'][0]['extras'].update(targetNames=['a-b', 'a_b']), 'Ambiguous morph'),
            ('global channel collision', global_channels, 'Global morph'),
            ('missing morph name', lambda a, b: a['meshes'][0].pop('extras'), 'default morph'),
            ('missing primitive morph', lambda a, b: a['meshes'][0]['primitives'][0]['targets'].pop(), 'Incomplete primitive morph'),
            ('unsupported morph tangent', lambda a, b: a['meshes'][0]['primitives'][0]['targets'][0].update(TANGENT=0), 'Unsupported morph'),
            ('unrepresented tangent', lambda a, b: a['meshes'][0]['primitives'][0]['attributes'].update(TANGENT=0), 'Unsupported performer primitive'),
            ('second influence set', lambda a, b: a['meshes'][0]['primitives'][0]['attributes'].update(JOINTS_1=0), 'Unsupported performer primitive'),
            ('incomplete UV', short_uv, 'Incomplete performer UV'),
            ('zero normal', zero_normal, 'Invalid source skin or normals'),
            ('invalid weights', bad_weights, 'Invalid source skin or normals'),
            ('material side flag', lambda a, b: a['materials'][0].update(doubleSided='false'), 'double-sided'),
            ('unused material', lambda a, b: a['materials'].append({'name': 'Unused'}), 'Ambiguous performer material'),
            ('discarded camera', lambda a, b: a['nodes'][0].update(camera=0), 'node role'),
            ('unsupported mesh extension', lambda a, b: a['meshes'][0].update(extensions={'unknown': {}}), 'Unsupported or empty'),
            ('unsupported primitive extension', lambda a, b: a['meshes'][0]['primitives'][0].update(extensions={'unknown': {}}), 'Unsupported performer primitive'),
            ('vertex and texture multiplication', lambda a, b: a['materials'][0]['pbrMetallicRoughness'].update(baseColorTexture={'index': 0}), 'Combined textured'),
            ('colored texture factor', lambda a, b: a['materials'][1]['pbrMetallicRoughness'].update(baseColorTexture={'index': 0}, baseColorFactor=[.1, .2, .3, 1]), 'Colored texture factors'),
            ('normal UV1 basis', lambda a, b: a['materials'][1].update(normalTexture={'index': 0, 'texCoord': 1}), 'normal basis'),
            ('normal rotated basis', lambda a, b: a['materials'][1].update(normalTexture={'index': 0, 'extensions': {'KHR_texture_transform': {'rotation': .1}}}), 'normal basis'),
            ('normal mirrored basis', lambda a, b: a['materials'][1].update(normalTexture={'index': 0, 'extensions': {'KHR_texture_transform': {'scale': [-1, 1]}}}), 'normal basis'),
            ('image extension', lambda a, b: (a['materials'][1].update(normalTexture={'index': 0}), a['images'][0].update(extensions={'unknown': {}})), 'image or sampler extension'),
        ]
        for name, mutation, message in cases:
            with self.subTest(name=name), tempfile.TemporaryDirectory() as temp:
                asset, binary = fixture()
                mutation(asset, binary)
                with self.assertRaisesRegex((ValueError, KeyError), message):
                    self.convert(asset, binary, Path(temp))


class ExportEntryTests(unittest.TestCase):
    """Exercise publication and input identity; fake converters isolate this boundary.

    The genuine Blender/GLB conversion is covered above and by frozen full-I CLI
    evidence. These stubs never stand in for successful geometry or GPU validation.
    """
    @classmethod
    def setUpClass(cls):
        import export_recital_assets
        cls.entry = export_recital_assets

    def sources(self, root):
        performer, piano = root / 'performer-source', root / 'piano-source'
        performer.mkdir(); piano.mkdir()
        asset, binary = fixture()
        save_glb(performer / 'performer.glb', asset, binary)
        (performer / 'performer.blend').write_bytes(b'authoring input identity fixture')
        identity = np.eye(4).reshape(-1).tolist()
        rig = {'version': 1, 'root': 'PerformerRig',
               'coordinateSystem': {'units': 'metres', 'up': '+Y', 'forward': '-Z', 'left': '-X', 'right': '+X'},
               'bones': {'pelvis': {'parent': 'PerformerRig', 'restWorldMatrix': identity},
                         'head': {'parent': 'pelvis', 'restWorldMatrix': identity}}}
        (performer / 'performer-rig.json').write_text(json.dumps(rig))
        (piano / 'piano.glb').write_bytes(b'static input identity fixture')
        (piano / 'piano-manifest.json').write_text(json.dumps({'sha256': self.entry.digest(piano / 'piano.glb'), 'fileBytes': (piano / 'piano.glb').stat().st_size}))
        geometry = {'version': 1, 'units': 'metres', 'upAxis': 'Y', 'pianistDirection': '+Z',
                    'keys': [{'midi': midi, 'node': f'key_{midi}', 'pivot': [0, 0, 0], 'maxAngle': .1} for midi in range(21, 109)],
                    'sustain': {'node': 'pedal_sustain', 'axis': [1, 0, 0], 'pivot': [0, 0, 0], 'maxAngle': .1},
                    'dampers': {'node': 'dampers', 'lift': .008, 'keyLiftStart': .5, 'pedalLiftStart': .12, 'pedalLiftEnd': .92,
                                'action': [{'midi': midi, 'node': f'damper_{midi}', 'restPosition': [0, 0, 0], 'rotationY': 0} for midi in range(21, 90)]}}
        (piano / 'piano-geometry.json').write_text(json.dumps(geometry))
        return performer, piano

    def fake_performer(self, source, output, merge, reader):
        artifact = output / 'performer.usdz'; artifact.write_bytes(b'converted performer')
        return artifact, [], {'sourceGlbSha256': self.entry.digest(source / 'performer.glb'), 'nativeMeshes': []}

    def fake_piano(self, source, output, reader):
        artifact = output / 'piano.usdz'; artifact.write_bytes(b'converted piano')
        (output / 'piano-geometry.json').write_bytes((source / 'piano-geometry.json').read_bytes())
        return artifact, {'sourceGlbSha256': self.entry.digest(source / 'piano.glb')}

    def test_entry_publishes_only_after_complete_immutable_inputs(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp); source, piano = self.sources(root); output = root / 'output'
            with patch.object(self.entry, 'performer', side_effect=self.fake_performer), patch.object(self.entry, 'piano', side_effect=self.fake_piano):
                contract = self.entry.export_sources(source, piano, output)
            self.assertEqual(json.loads((output / 'spatial-assets.json').read_text()), contract)
            proof = json.loads((output / 'source-validation.json').read_text())
            self.assertTrue(proof['allOriginalAndFrozenInputsUnchanged'])
            self.assertEqual(len(proof['sources']), 6)
            for name, record in proof['sources'].items():
                self.assertEqual(record['sha256'], self.entry.digest(Path(record['path'])))
            self.assertNotIn('motion', contract)
            self.assertEqual(contract['version'], 2)
            self.assertEqual(sorted(p.name for p in root.iterdir()), ['output', 'performer-source', 'piano-source'])

    def test_known_rig_profiles_keep_the_same_strict_actual_matrix_boundary(self):
        with tempfile.TemporaryDirectory() as temp:
            source, _ = self.sources(Path(temp))
            rig = json.loads((source / 'performer-rig.json').read_text())
            asset = READER.load_glb(source / 'performer.glb')[0]
            for version in (1, 2):
                rig['version'] = version
                self.assertEqual(self.entry.validate_rig(rig, asset), {
                    'metadataVersion': version, 'joints': 2, 'maximumRestWorldCoefficientError': 0})
                for field, value in [('parent', 'PerformerRig'), ('restWorldMatrix', [0] * 16)]:
                    changed = deepcopy(rig)
                    changed['bones']['head'][field] = value
                    with self.subTest(version=version, field=field), self.assertRaises(ValueError):
                        self.entry.validate_rig(changed, asset)
            for version in (0, 3, '2', True, 2.0):
                rig['version'] = version
                with self.subTest(version=version), self.assertRaises(ValueError):
                    self.entry.validate_rig(rig, asset)

    def test_entry_refuses_unsafe_or_incomplete_inputs_before_output_creation(self):
        def json_change(path, change):
            value = json.loads(path.read_text()); change(value); path.write_text(json.dumps(value))

        cases = [('missing ' + name, lambda s, p, n=name: ((s if n in self.entry.PERFORMER_INPUTS else p) / n).unlink()) for name in self.entry.PERFORMER_INPUTS + self.entry.PIANO_INPUTS]
        cases += [
            ('manifest digest', lambda s, p: json_change(p / 'piano-manifest.json', lambda v: v.update(sha256='0' * 64))),
            ('manifest boolean size', lambda s, p: json_change(p / 'piano-manifest.json', lambda v: v.update(fileBytes=True))),
            ('rig parent', lambda s, p: json_change(s / 'performer-rig.json', lambda v: v['bones']['head'].update(parent='PerformerRig'))),
            ('rig matrix', lambda s, p: json_change(s / 'performer-rig.json', lambda v: v['bones']['head']['restWorldMatrix'].__setitem__(12, .01))),
            ('rig missing bone', lambda s, p: json_change(s / 'performer-rig.json', lambda v: v['bones'].pop('head'))),
            ('geometry boolean MIDI', lambda s, p: json_change(p / 'piano-geometry.json', lambda v: v['keys'][0].update(midi=True))),
            ('geometry boolean travel', lambda s, p: json_change(p / 'piano-geometry.json', lambda v: v['keys'][0].update(maxAngle=True))),
            ('duplicate JSON key', lambda s, p: (p / 'piano-manifest.json').write_text('{"sha256":"first","sha256":"second"}')),
            ('nonfinite JSON', lambda s, p: (p / 'piano-manifest.json').write_text('{"fileBytes":NaN}')),
        ]
        for name, mutation in cases:
            with self.subTest(name=name), tempfile.TemporaryDirectory() as temp:
                root = Path(temp); source, piano = self.sources(root); output = root / 'not-created' / 'output'
                mutation(source, piano)
                with self.assertRaises((ValueError, RuntimeError)), patch.object(self.entry, 'performer') as producer:
                    self.entry.export_sources(source, piano, output)
                producer.assert_not_called()
                self.assertFalse(output.parent.exists())
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp); source, piano = self.sources(root)
            existing = root / 'existing'; existing.mkdir(); (existing / 'sentinel').write_text('keep')
            symlink = root / 'dangling'; symlink.symlink_to(root / 'absent')
            for output in (existing, symlink, source / 'new-output', piano / 'new-output'):
                with self.subTest(output=output.name), self.assertRaises(RuntimeError):
                    self.entry.export_sources(source, piano, output)
            self.assertEqual((existing / 'sentinel').read_text(), 'keep')
            self.assertTrue(symlink.is_symlink())
            self.assertFalse((source / 'new-output').exists())
            self.assertFalse((piano / 'new-output').exists())

    def test_entry_rejects_each_late_original_input_change(self):
        for name in self.entry.PERFORMER_INPUTS + self.entry.PIANO_INPUTS:
            with self.subTest(input=name), tempfile.TemporaryDirectory() as temp:
                root = Path(temp); source, piano = self.sources(root); output = root / 'output'
                original = (source if name in self.entry.PERFORMER_INPUTS else piano) / name
                frozen_identity = self.entry.digest(original)
                def change_after_conversion(frozen, assets, reader):
                    result = self.fake_piano(frozen, assets, reader)
                    original.write_bytes(original.read_bytes() + b'\n')
                    return result
                with patch.object(self.entry, 'performer', side_effect=self.fake_performer), patch.object(self.entry, 'piano', side_effect=change_after_conversion), self.assertRaisesRegex(RuntimeError, 'identity changed'):
                    self.entry.export_sources(source, piano, output)
                self.assertNotEqual(self.entry.digest(original), frozen_identity)
                self.assertFalse(output.exists())
                self.assertFalse(list(root.glob('.output-*')))

    def test_entry_failure_or_late_destination_never_publishes_contract(self):
        for condition in ('producer failure', 'late destination', 'publish failure'):
            with self.subTest(condition=condition), tempfile.TemporaryDirectory() as temp:
                root = Path(temp); source, piano = self.sources(root); output = root / 'output'
                original_rename = Path.rename
                def producer(frozen, assets, reader):
                    if condition == 'producer failure':
                        raise RuntimeError('Injected conversion failure')
                    result = self.fake_piano(frozen, assets, reader)
                    if condition == 'late destination':
                        output.mkdir(); (output / 'sentinel').write_text('keep')
                    return result
                def publish(path, target):
                    if condition == 'publish failure' and path.name == 'piano.usdz':
                        raise OSError('Injected publication failure')
                    return original_rename(path, target)
                with patch.object(self.entry, 'performer', side_effect=self.fake_performer), patch.object(self.entry, 'piano', side_effect=producer), patch.object(Path, 'rename', publish), self.assertRaises((RuntimeError, OSError)):
                    self.entry.export_sources(source, piano, output)
                self.assertFalse((output / 'spatial-assets.json').exists())
                self.assertFalse(list(root.glob('.output-*')))
                if condition == 'late destination':
                    self.assertEqual((output / 'sentinel').read_text(), 'keep')
                if condition == 'producer failure':
                    self.assertFalse(output.exists())

    def room_sources(self, root):
        source = root / 'room-source'; source.mkdir()
        for name in self.entry.ROOM_INPUTS:
            (source / name).write_bytes(('Identity fixture: ' + name).encode())
        return source

    def fake_room(self, source, output, reader):
        room = output / 'room.usdz'; room.write_bytes(b'converted room')
        probe = output / 'room.exr'; probe.write_bytes((source / 'environment.exr').read_bytes())
        return {'room': self.entry.reference(room), 'radiance': self.entry.reference(probe)}

    def test_optional_room_is_frozen_with_the_same_atomic_contract(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp); source, piano = self.sources(root)
            room = self.room_sources(root); output = root / 'output'
            with patch.object(self.entry, 'performer', side_effect=self.fake_performer), patch.object(self.entry, 'piano', side_effect=self.fake_piano), patch.object(self.entry, 'room', side_effect=self.fake_room):
                contract = self.entry.export_sources(source, piano, output, room)
            proof = json.loads((output / 'source-validation.json').read_text())
            self.assertEqual(len(proof['sources']), 9)
            self.assertTrue(proof['allOriginalAndFrozenInputsUnchanged'])
            self.assertEqual(contract['environment']['room'], self.entry.reference(output / 'room.usdz'))
            self.assertEqual(json.loads((output / 'spatial-assets.json').read_text()), contract)

    def test_optional_room_missing_inputs_and_nested_output_never_convert(self):
        for name in self.entry.ROOM_INPUTS + ('nested output',):
            with self.subTest(input=name), tempfile.TemporaryDirectory() as temp:
                root = Path(temp); source, piano = self.sources(root); room = self.room_sources(root)
                output = room / 'new-output' if name == 'nested output' else root / 'absent' / 'output'
                if name != 'nested output':
                    (room / name).unlink()
                with patch.object(self.entry, 'performer') as producer, self.assertRaises((ValueError, RuntimeError)):
                    self.entry.export_sources(source, piano, output, room)
                producer.assert_not_called()
                self.assertFalse(output.exists())

    def test_optional_room_failure_and_each_late_input_change_never_publish(self):
        for location in ('original', 'frozen'):
            for name in self.entry.ROOM_INPUTS + ('producer failure',):
                with self.subTest(location=location, input=name), tempfile.TemporaryDirectory() as temp:
                    root = Path(temp); source, piano = self.sources(root); room = self.room_sources(root)
                    output = root / 'output'
                    def producer(frozen, assets, reader):
                        if name == 'producer failure':
                            raise RuntimeError('Injected room conversion failure')
                        result = self.fake_room(frozen, assets, reader)
                        path = (room if location == 'original' else frozen) / name
                        path.write_bytes(path.read_bytes() + b'changed')
                        return result
                    with patch.object(self.entry, 'performer', side_effect=self.fake_performer), patch.object(self.entry, 'piano', side_effect=self.fake_piano), patch.object(self.entry, 'room', side_effect=producer), self.assertRaises(RuntimeError):
                        self.entry.export_sources(source, piano, output, room)
                    self.assertFalse(output.exists())
                    self.assertFalse(list(root.glob('.output-*')))

    def test_unverified_motion_option_is_not_a_public_entry(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp); output = root / 'output'
            with patch.object(sys, 'argv', ['Blender', '--', '--performer', str(root), '--piano', str(root), '--output', str(output), '--motion', str(root / 'samples.jsonl')]), self.assertRaises(SystemExit) as error:
                self.entry.main()
            self.assertEqual(error.exception.code, 2)
            self.assertFalse(output.exists())


class RoomSourceTests(unittest.TestCase):
    """Small real GLB/EXR boundary fixtures; never rendered-room acceptance."""
    @classmethod
    def setUpClass(cls):
        import bpy
        import export_recital_assets
        import test_recital_static_assets
        cls.entry, cls.static = export_recital_assets, test_recital_static_assets
        cls.temporary = tempfile.TemporaryDirectory()
        cls.addClassCleanup(cls.temporary.cleanup)
        probe = Path(cls.temporary.name) / 'fixture.exr'
        image = bpy.data.images.new('R1 room contract fixture', 1024, 512, alpha=True, float_buffer=True)
        scene = bpy.data.scenes.new('R1 room contract export')
        try:
            image.pixels.foreach_set(np.tile(np.array([2, .5, .25, 1], dtype=np.float32), 1024 * 512))
            scene.render.image_settings.file_format = 'OPEN_EXR'
            scene.render.image_settings.color_mode = 'RGBA'
            scene.render.image_settings.color_depth = '32'
            image.save_render(str(probe), scene=scene)
            cls.probe = probe.read_bytes()
        finally:
            bpy.data.images.remove(image)
            bpy.data.scenes.remove(scene)

    def source(self, root):
        source = root / 'source'; source.mkdir()
        asset, binary = self.static.fixture()
        self.static.write_glb(source / 'environment.glb', asset, binary)
        (source / 'environment.exr').write_bytes(self.probe)
        matrix = np.eye(4).reshape(-1).tolist(); matrix[12:15] = [1, 1, 1]
        light = {'matrixWorld': matrix, 'color': [1, .8, .6], 'targetWorld': [0, 0, 0], 'intensity': 2}
        report = {'state': 'complete', 'atmosphere': 'warm', 'sha256': self.entry.digest(source / 'environment.glb'),
                  'bytes': (source / 'environment.glb').stat().st_size, 'meshes': 1, 'triangles': 1,
                  'coordinateSystem': {'unit': 'metre', 'up': '+Y', 'performerSide': '+Z'},
                  'environmentProbe': {'file': 'environment.exr', 'sha256': self.entry.digest(source / 'environment.exr'),
                      'bytes': len(self.probe), 'layout': 'equirectangular', 'colorSpace': 'linear-srgb',
                      'floatBits': 32, 'width': 1024, 'height': 512, 'roundTripMaximumError': 0, 'alpha': 1},
                  'sourceEnvironment': {'capturePosition': [0, 1.1, -.65], 'finalPMREMIntensity': 1, 'finalRotation': [0, 0, 0, 'XYZ']},
                  'sourceLights': [dict(light, type='DirectionalLight'), dict(light, type='SpotLight', angle=.6, penumbra=.2, distance=8, decay=2)]}
        return source, report

    def test_actual_float_image_and_triangle_keep_their_values(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp); source, report = self.source(root); output = root / 'output'; output.mkdir()
            (source / 'environment-review.json').write_text(json.dumps(report))
            contract = self.entry.room(source, output, READER)
            self.assertEqual((contract['meshCount'], contract['triangleCount']), (1, 1))
            self.assertEqual(contract['radiance']['sha256'], self.entry.digest(source / 'environment.exr'))
            self.assertAlmostEqual(contract['accent']['light']['intensity'], 2 * np.pi)
            self.assertAlmostEqual(contract['accent']['innerAngleDegrees'], .48 * 180 / np.pi)
            actual = json.loads((output / 'room-usd-validation.json').read_text())
            self.assertEqual(actual['decodedRadianceRange'], [.25, 2])
            self.assertEqual(actual['maximumSurfaceErrorM'], 0)

    def test_room_metadata_cannot_silently_change_geometry_or_lighting(self):
        cases = [
            ('source identity', lambda r: r.update(sha256='0' * 64)),
            ('boolean count', lambda r: r.update(meshes=True)),
            ('oversize geometry', lambda r: r.update(triangles=2_000_001)),
            ('mesh mismatch', lambda r: r.update(meshes=2)),
            ('probe identity', lambda r: r['environmentProbe'].update(sha256='0' * 64)),
            ('probe dimensions', lambda r: r['environmentProbe'].update(width=512)),
            ('probe precision', lambda r: r['environmentProbe'].update(floatBits=16)),
            ('probe error', lambda r: r['environmentProbe'].update(roundTripMaximumError=.001)),
            ('boolean alpha', lambda r: r['environmentProbe'].update(alpha=True)),
            ('capture position', lambda r: r['sourceEnvironment'].update(capturePosition=[0, 0, 0])),
            ('rotation', lambda r: r['sourceEnvironment'].update(finalRotation=[0, .72, 0, 'XYZ'])),
            ('missing direct light', lambda r: r.update(sourceLights=[])),
            ('invalid direct light', lambda r: r.update(sourceLights=[1])),
            ('negative intensity', lambda r: r['sourceLights'][0].update(intensity=-1)),
            ('coincident target', lambda r: r['sourceLights'][0].update(targetWorld=[1, 1, 1])),
            ('boolean vector', lambda r: r['sourceLights'][0].update(color=[True, .8, .6])),
            ('invalid cone', lambda r: r['sourceLights'][1].update(angle=2)),
            ('invalid penumbra', lambda r: r['sourceLights'][1].update(penumbra=2)),
            ('invalid radius', lambda r: r['sourceLights'][1].update(distance=0)),
            ('unknown falloff', lambda r: r['sourceLights'][1].update(decay=1)),
        ]
        for name, mutate in cases:
            with self.subTest(name=name), tempfile.TemporaryDirectory() as temp:
                root = Path(temp); source, report = self.source(root); output = root / 'output'; output.mkdir()
                mutate(report)
                (source / 'environment-review.json').write_text(json.dumps(report))
                with self.assertRaises(ValueError):
                    self.entry.room(source, output, READER)
                self.assertFalse((output / 'room-usd-validation.json').exists())


if __name__ == '__main__':
    unittest.main(argv=[__file__], verbosity=2)
