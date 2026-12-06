"""Literal GLB geometry and standard USD material encoding for the R1 static assets.

This bounded profile covers the actual room and piano sources: one TRIANGLES
primitive per mesh, float POSITION/NORMAL/UV sets, opaque PBR/clearcoat/unlit,
embedded PNG/JPEG, linear filtering and standard texture transforms. Other
features fail explicitly; the character's skin/morph contract is separate.

References: Khronos glTF 2.0, KHR_texture_transform and UsdPreviewSurface 2.5.
The native renderer still needs visual, lighting and sampler validation.
"""
from pathlib import Path
import argparse
import hashlib
import importlib.util
import json
import math
import struct
import sys
import numpy as np
from pxr import Gf, Sdf, Tf, Usd, UsdGeom, UsdShade, UsdUtils, Vt


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def indexed(items, index, label):
    if type(index) is not int or not 0 <= index < len(items):
        raise ValueError('Invalid ' + label + ' index: ' + repr(index))
    return items[index]


def scalar(value, label, minimum=None, maximum=None):
    if type(value) not in (int, float) or not math.isfinite(value):
        raise ValueError('Nonfinite or nonnumeric ' + label)
    if minimum is not None and value < minimum or maximum is not None and value > maximum:
        raise ValueError('Out-of-range ' + label)
    return value


def color(value, count, label):
    if not isinstance(value, list) or len(value) != count:
        raise ValueError('Invalid ' + label)
    for component in value:
        scalar(component, label, 0, 1)


def coordinate_set(info):
    transform = info.get('extensions', {}).get('KHR_texture_transform', {})
    coordinate = transform.get('texCoord', info.get('texCoord', 0))
    if type(coordinate) is not int or coordinate not in (0, 1):
        raise ValueError('Static texture profile supports UV0 and UV1 only')
    return coordinate


def material_coordinates(source):
    pbr = source.get('pbrMetallicRoughness', {})
    infos = [pbr.get('baseColorTexture')]
    if 'KHR_materials_unlit' not in source.get('extensions', {}):
        infos += [pbr.get('metallicRoughnessTexture'), source.get('normalTexture')]
    return {coordinate_set(info) for info in infos if info is not None}


def texture_source(loaded, info, directory):
    """Extract original image bytes and sampling coordinates without shader nodes.

    The returned file is relative to directory. The transform maps already
    flipped USD UVs; rotation is in degrees and wrapping uses USD token names.
    """
    asset, binary = loaded
    extensions = info.get('extensions', {})
    if set(extensions) - {'KHR_texture_transform'}:
        raise ValueError('Unsupported static texture extension')
    transform = extensions.get('KHR_texture_transform', {})
    coordinate = coordinate_set(info)
    source = indexed(asset['textures'], info['index'], 'texture')
    image = indexed(asset['images'], source['source'], 'texture image')
    suffix = {'image/png': '.png', 'image/jpeg': '.jpg'}.get(image.get('mimeType'))
    if suffix is None or 'bufferView' not in image or 'uri' in image:
        raise ValueError('Static textures must be embedded PNG or JPEG')
    view = indexed(asset['bufferViews'], image['bufferView'], 'image buffer view')
    offset, length = view.get('byteOffset', 0), view['byteLength']
    if view.get('buffer', 0) != 0 or offset < 0 or length <= 0 or offset + length > len(binary):
        raise ValueError('Invalid embedded texture range')
    pixels = binary[offset:offset + length]
    name = hashlib.sha256(pixels).hexdigest() + suffix
    folder = directory / 'textures'
    folder.mkdir(exist_ok=True)
    destination = folder / name
    if destination.exists() and destination.read_bytes() != pixels:
        raise ValueError('Static texture identity collision')
    destination.write_bytes(pixels)
    sampler = indexed(asset.get('samplers', []), source['sampler'], 'sampler') if 'sampler' in source else {}
    if sampler.get('magFilter', 9729) != 9729 or sampler.get('minFilter', 9987) != 9987:
        raise ValueError('Static profile requires linear / trilinear source filtering')
    wraps = {10497: 'repeat', 33071: 'clamp', 33648: 'mirror'}
    sx, sy = transform.get('scale', [1, 1]); ox, oy = transform.get('offset', [0, 0])
    rotation = transform.get('rotation', 0)
    for component in [sx, sy, ox, oy, rotation]:
        scalar(component, 'texture transform')
    # F * (T R S) * F with F(u,v)=(u,1-v): preserve glTF's top-left convention.
    return {
        'file': './textures/' + name, 'texCoord': coordinate,
        'wrapS': wraps[sampler.get('wrapS', 10497)],
        'wrapT': wraps[sampler.get('wrapT', 10497)],
        'scale': (sx, sy), 'rotationDegrees': -math.degrees(rotation),
        'translation': (ox - math.sin(rotation) * sy, 1 - oy - math.cos(rotation) * sy),
    }


def texture(stage, path, loaded, info, directory, color_space, scale, bias):
    source = texture_source(loaded, info, directory)
    coordinate = source['texCoord']
    reader = UsdShade.Shader.Define(stage, path.AppendChild('Coordinates'))
    reader.CreateIdAttr('UsdPrimvarReader_float2')
    reader.CreateInput('varname', Sdf.ValueTypeNames.String).Set('st' if coordinate == 0 else f'st{coordinate}')
    reader.CreateOutput('result', Sdf.ValueTypeNames.Float2)
    mapping = UsdShade.Shader.Define(stage, path.AppendChild('Transform'))
    mapping.CreateIdAttr('UsdTransform2d')
    mapping.CreateInput('in', Sdf.ValueTypeNames.Float2).ConnectToSource(reader.ConnectableAPI(), 'result')
    mapping.CreateInput('scale', Sdf.ValueTypeNames.Float2).Set(Gf.Vec2f(*source['scale']))
    mapping.CreateInput('rotation', Sdf.ValueTypeNames.Float).Set(source['rotationDegrees'])
    mapping.CreateInput('translation', Sdf.ValueTypeNames.Float2).Set(Gf.Vec2f(*source['translation']))
    mapping.CreateOutput('result', Sdf.ValueTypeNames.Float2)
    shader = UsdShade.Shader.Define(stage, path)
    shader.CreateIdAttr('UsdUVTexture')
    shader.CreateInput('file', Sdf.ValueTypeNames.Asset).Set(Sdf.AssetPath(source['file']))
    shader.CreateInput('sourceColorSpace', Sdf.ValueTypeNames.Token).Set(color_space)
    shader.CreateInput('wrapS', Sdf.ValueTypeNames.Token).Set(source['wrapS'])
    shader.CreateInput('wrapT', Sdf.ValueTypeNames.Token).Set(source['wrapT'])
    shader.CreateInput('scale', Sdf.ValueTypeNames.Float4).Set(Gf.Vec4f(*scale))
    shader.CreateInput('bias', Sdf.ValueTypeNames.Float4).Set(Gf.Vec4f(*bias))
    shader.CreateInput('st', Sdf.ValueTypeNames.Float2).ConnectToSource(mapping.ConnectableAPI(), 'result')
    for name in ['r', 'g', 'b', 'a']:
        shader.CreateOutput(name, Sdf.ValueTypeNames.Float)
    shader.CreateOutput('rgb', Sdf.ValueTypeNames.Float3)
    return shader


def materials(stage, loaded, directory):
    result = []
    names = set()
    for index, source in enumerate(loaded[0]['materials']):
        name = Tf.MakeValidIdentifier(source.get('name', f'Material_{index}'))
        if name in names:
            raise ValueError('Static material names collide after USD normalization')
        names.add(name)
        if source.get('alphaMode', 'OPAQUE') != 'OPAQUE':
            raise ValueError('Static profile does not silently approximate transparency')
        extensions = source.get('extensions', {})
        if set(extensions) - {'KHR_materials_clearcoat', 'KHR_materials_unlit'}:
            raise ValueError('Unsupported static material extension')
        coat = extensions.get('KHR_materials_clearcoat', {})
        if set(coat) - {'clearcoatFactor', 'clearcoatRoughnessFactor'}:
            raise ValueError('Static clearcoat texture requires a separately validated profile')
        if source.get('occlusionTexture') or source.get('emissiveTexture'):
            raise ValueError('Unsupported static auxiliary texture')
        pbr = source.get('pbrMetallicRoughness', {})
        base = pbr.get('baseColorFactor', [1, 1, 1, 1])
        color(base, 4, 'base color')
        color(source.get('emissiveFactor', [0, 0, 0]), 3, 'emissive color')
        scalar(pbr.get('metallicFactor', 1), 'metallic factor', 0, 1)
        scalar(pbr.get('roughnessFactor', 1), 'roughness factor', 0, 1)
        scalar(coat.get('clearcoatFactor', 0), 'clearcoat factor', 0, 1)
        scalar(coat.get('clearcoatRoughnessFactor', 0), 'clearcoat roughness', 0, 1)
        if 'normalTexture' in source:
            scalar(source['normalTexture'].get('scale', 1), 'normal scale')
        unlit = 'KHR_materials_unlit' in extensions
        material = UsdShade.Material.Define(stage, '/root/Materials/' + name)
        shader = UsdShade.Shader.Define(stage, material.GetPath().AppendChild('Surface'))
        shader.CreateIdAttr('UsdPreviewSurface')
        shader.CreateOutput('surface', Sdf.ValueTypeNames.Token)
        material.CreateSurfaceOutput().ConnectToSource(shader.ConnectableAPI(), 'surface')
        shader.CreateInput('useSpecularWorkflow', Sdf.ValueTypeNames.Int).Set(0)
        shader.CreateInput('opacity', Sdf.ValueTypeNames.Float).Set(1)
        shader.CreateInput('diffuseColor', Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*(base[:3] if not unlit else [0, 0, 0])))
        shader.CreateInput('metallic', Sdf.ValueTypeNames.Float).Set(1 if unlit else pbr.get('metallicFactor', 1))
        shader.CreateInput('roughness', Sdf.ValueTypeNames.Float).Set(1 if unlit else pbr.get('roughnessFactor', 1))
        shader.CreateInput('emissiveColor', Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*(base[:3] if unlit else source.get('emissiveFactor', [0, 0, 0]))))
        shader.CreateInput('clearcoat', Sdf.ValueTypeNames.Float).Set(0 if unlit else coat.get('clearcoatFactor', 0))
        shader.CreateInput('clearcoatRoughness', Sdf.ValueTypeNames.Float).Set(coat.get('clearcoatRoughnessFactor', 0))
        if 'baseColorTexture' in pbr:
            tex = texture(stage, material.GetPath().AppendChild('BaseColor'), loaded, pbr['baseColorTexture'], directory, 'sRGB', base, [0, 0, 0, 0])
            shader.GetInput('emissiveColor' if unlit else 'diffuseColor').ConnectToSource(tex.ConnectableAPI(), 'rgb')
        if not unlit and 'metallicRoughnessTexture' in pbr:
            tex = texture(stage, material.GetPath().AppendChild('MetallicRoughness'), loaded, pbr['metallicRoughnessTexture'], directory, 'raw', [1, pbr.get('roughnessFactor', 1), pbr.get('metallicFactor', 1), 1], [0, 0, 0, 0])
            shader.GetInput('metallic').ConnectToSource(tex.ConnectableAPI(), 'b')
            shader.GetInput('roughness').ConnectToSource(tex.ConnectableAPI(), 'g')
        if not unlit and 'normalTexture' in source:
            strength = source['normalTexture'].get('scale', 1)
            tex = texture(stage, material.GetPath().AppendChild('Normal'), loaded, source['normalTexture'], directory, 'raw', [2 * strength, 2 * strength, 2, 1], [-strength, -strength, -1, 0])
            shader.CreateInput('normal', Sdf.ValueTypeNames.Normal3f).ConnectToSource(tex.ConnectableAPI(), 'rgb')
        material.GetPrim().SetCustomDataByKey('r1SourceMaterial', index)
        material.GetPrim().SetCustomDataByKey('r1Unlit', unlit)
        result.append(material)
    return result


def export_static_glb(glb, stage_path, reader):
    raw = Path(glb).read_bytes()
    if len(raw) < 28 or struct.unpack_from('<III', raw) != (0x46546C67, 2, len(raw)):
        raise ValueError('Static source must be a complete GLB 2 file')
    json_length, json_kind = struct.unpack_from('<II', raw, 12)
    if json_kind != 0x4E4F534A or 28 + json_length > len(raw):
        raise ValueError('Static source has no complete JSON chunk')
    binary_length, binary_kind = struct.unpack_from('<II', raw, 20 + json_length)
    if binary_kind != 0x004E4942 or 28 + json_length + binary_length != len(raw):
        raise ValueError('Static source has no complete embedded binary chunk')
    loaded = reader.load_glb(glb)
    asset = loaded[0]
    supported = {'KHR_texture_transform', 'KHR_materials_clearcoat', 'KHR_materials_unlit'}
    if set(asset.get('extensionsUsed', [])) - supported or asset.get('skins') or asset.get('animations'):
        raise ValueError('Static source has unsupported features')
    if stage_path.exists():
        raise ValueError('Static output must be new')
    nodes = asset['nodes']; parents = {}; local = []
    for index, node in enumerate(nodes):
        for child in node.get('children', []):
            if type(child) is not int or not 0 <= child < len(nodes) or child in parents:
                raise ValueError('Static GLB is not a node tree')
            parents[child] = index
        if 'matrix' in node and any(key in node for key in ('translation', 'rotation', 'scale')):
            raise ValueError('A glTF node cannot contain both matrix and TRS')
        if any(key in node for key in ('skin', 'weights', 'camera')):
            raise ValueError('Static profile does not consume skin, weights or cameras')
        if 'matrix' in node:
            matrix = Gf.Matrix4d(np.asarray(node['matrix'], dtype=float).reshape(4, 4).tolist())
        else:
            q = node.get('rotation', [0, 0, 0, 1])
            matrix = Gf.Matrix4d(1).SetScale(Gf.Vec3d(*node.get('scale', [1, 1, 1]))) * Gf.Matrix4d(1).SetRotate(Gf.Quatd(q[3], Gf.Vec3d(*q[:3]))) * Gf.Matrix4d(1).SetTranslate(Gf.Vec3d(*node.get('translation', [0, 0, 0])))
        if not np.isfinite(np.asarray(matrix)).all():
            raise ValueError('Nonfinite static transform')
        local.append(matrix)
    world = {}; paths = {}
    def locate(index, visiting):
        if index in visiting:
            raise ValueError('Static source contains a node cycle')
        if index not in world:
            if index in parents:
                locate(parents[index], visiting | {index})
                world[index] = local[index] * world[parents[index]]
                parent_path = paths[parents[index]]
            else:
                world[index] = local[index]; parent_path = Sdf.Path('/root')
            paths[index] = parent_path.AppendChild(Tf.MakeValidIdentifier(nodes[index]['name']))
        return paths[index]
    for index in range(len(nodes)):locate(index, set())
    source_nodes = {Tf.MakeValidIdentifier(node['name']): (index, node) for index, node in enumerate(nodes)}
    if len(source_nodes) != len(nodes):raise ValueError('Static node names collide after normalization')
    roots = set(range(len(nodes))) - set(parents)
    if len(asset.get('scenes', [])) != 1 or set(indexed(asset['scenes'], asset.get('scene', 0), 'scene')['nodes']) != roots:
        raise ValueError('Static source has ambiguous or detached scene nodes')
    stage = Usd.Stage.CreateNew(str(stage_path))
    root = UsdGeom.Xform.Define(stage, '/root')
    stage.SetDefaultPrim(root.GetPrim()); UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y); UsdGeom.SetStageMetersPerUnit(stage, 1)
    UsdGeom.Scope.Define(stage, '/root/Materials')
    material_list = materials(stage, loaded, stage_path.parent)
    expected = []; vertex_count = 0
    def values(index):
        accessor = indexed(asset['accessors'], index, 'accessor')
        if accessor.get('sparse') or accessor.get('normalized') or accessor.get('bufferView') is None:
            raise ValueError('Static profile requires explicit non-normalized accessors')
        return np.asarray(reader.accessor(loaded, index)[1])
    for index, node in enumerate(nodes):
        transform = UsdGeom.Xform.Define(stage, paths[index])
        transform.AddTransformOp(UsdGeom.XformOp.PrecisionDouble, 'SourceGLB').Set(local[index])
        if 'mesh' not in node:continue
        primitives = indexed(asset['meshes'], node['mesh'], 'mesh')['primitives']
        if len(primitives) != 1:raise ValueError('Static profile requires one primitive per source mesh')
        primitive = primitives[0]; attributes = primitive['attributes']
        if primitive.get('mode', 4) != 4 or primitive.get('targets') or set(attributes) - {'POSITION', 'NORMAL', 'TEXCOORD_0', 'TEXCOORD_1'}:
            raise ValueError('Unsupported static primitive attributes')
        for name, accessor in attributes.items():
            if indexed(asset['accessors'], accessor, 'vertex accessor')['componentType'] != 5126:raise ValueError('Static vertex attributes must be float32')
        positions = values(attributes['POSITION']).astype(np.float32); normals = values(attributes['NORMAL']).astype(np.float32)
        if positions.shape != normals.shape or positions.ndim != 2 or positions.shape[1] != 3 or not len(positions) or not np.isfinite(positions).all() or not np.isfinite(normals).all():
            raise ValueError('Invalid static positions or normals')
        if 'indices' in primitive:
            index_accessor = indexed(asset['accessors'], primitive['indices'], 'triangle accessor')
            if index_accessor['componentType'] not in (5121, 5123, 5125) or index_accessor['type'] != 'SCALAR':
                raise ValueError('Triangle indices must be unsigned integer scalars')
        indices = values(primitive['indices']).reshape(-1).astype(np.int64) if 'indices' in primitive else np.arange(len(positions))
        material_index = primitive['material']
        source_material = indexed(asset['materials'], material_index, 'material')
        for coordinate in material_coordinates(source_material):
            if f'TEXCOORD_{coordinate}' not in attributes:
                raise ValueError('Material requires an absent texture coordinate set')
        if not len(indices) or len(indices) % 3 or np.min(indices) < 0 or np.max(indices) >= len(positions):raise ValueError('Incomplete static triangles')
        mesh = UsdGeom.Mesh.Define(stage, paths[index].AppendChild('Geometry'))
        mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none);mesh.CreateOrientationAttr(UsdGeom.Tokens.rightHanded)
        mesh.CreatePointsAttr(Vt.Vec3fArray.FromNumpy(positions));mesh.CreateNormalsAttr(Vt.Vec3fArray.FromNumpy(normals));mesh.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
        mesh.CreateFaceVertexCountsAttr(Vt.IntArray([3] * (len(indices)//3)));mesh.CreateFaceVertexIndicesAttr(Vt.IntArray(indices.tolist()))
        mesh.CreateExtentAttr(Vt.Vec3fArray([Gf.Vec3f(*map(float,positions.min(axis=0))),Gf.Vec3f(*map(float,positions.max(axis=0)))]))
        for set_index in [0, 1]:
            key=f'TEXCOORD_{set_index}'
            if key not in attributes:continue
            uv=values(attributes[key]).astype(np.float32)
            if uv.shape!=(len(positions),2) or not np.isfinite(uv).all():raise ValueError('Invalid static UVs')
            uv[:,1]=1-uv[:,1]
            UsdGeom.PrimvarsAPI(mesh).CreatePrimvar('st' if set_index==0 else 'st1',Sdf.ValueTypeNames.TexCoord2fArray,UsdGeom.Tokens.vertex).Set(Vt.Vec2fArray.FromNumpy(uv))
        mesh.CreateDoubleSidedAttr(source_material.get('doubleSided',False))
        UsdShade.MaterialBindingAPI.Apply(mesh.GetPrim()).Bind(material_list[material_index])
        expected.append((index,str(mesh.GetPath()),positions,normals,indices));vertex_count+=len(positions)
    stage.GetRootLayer().Save();stage=Usd.Stage.Open(str(stage_path));cache=UsdGeom.XformCache();maximum=0.
    for index,path,positions,normals,indices in expected:
        mesh=UsdGeom.Mesh(stage.GetPrimAtPath(path));actual=np.asarray(mesh.GetPointsAttr().Get(),dtype=float)
        if not np.array_equal(actual,positions) or not np.array_equal(np.asarray(mesh.GetNormalsAttr().Get()),normals) or not np.array_equal(np.asarray(mesh.GetFaceVertexIndicesAttr().Get()),indices):
            raise ValueError('Literal static geometry changed during USD roundtrip')
        frame=np.asarray(cache.GetLocalToWorldTransform(mesh.GetPrim()),dtype=float).T
        source=np.asarray(world[index],dtype=float).T
        actual_world=(frame@np.column_stack((actual,np.ones(len(actual)))).T).T[:,:3]
        expected_world=(source@np.column_stack((positions,np.ones(len(positions)))).T).T[:,:3]
        maximum=max(maximum,float(np.linalg.norm(actual_world-expected_world,axis=1).max()))
    if not expected or maximum>0.000002:raise ValueError('Static surface/world transform changed')
    report={'sourceGlbSha256':digest(glb),'meshes':len(expected),'vertices':vertex_count,'maximumSurfaceErrorM':maximum,'geometryEncoding':'literal float32 attributes and float64 GLB local matrices','materialEncoding':'UsdPreviewSurface with explicit source factors, texture transforms and UV primvars','unlitEncoding':'opaque emission with black metallic albedo; native appearance remains unaccepted','samplerScope':'Source linear/trilinear profile and wrap modes; actual native filtering remains a renderer gate'}
    frames=[np.asarray(world[i],dtype=float).T for i in range(len(nodes))]
    return stage,source_nodes,frames,report


def package(stage_path):
    destination = stage_path.with_suffix('.usdz')
    if not UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(str(stage_path)), str(destination)):
        raise RuntimeError('USDZ packaging failed: ' + str(stage_path))
    if not Usd.Stage.Open(str(destination)):
        raise RuntimeError('Packaged USD cannot be reopened')
    return destination


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument('--source', type=Path, required=True, help='Frozen room or piano GLB')
    parser.add_argument('--output', type=Path, required=True, help='New isolated output directory')
    argv = sys.argv[sys.argv.index('--') + 1:] if '--' in sys.argv else sys.argv[1:]
    args = parser.parse_args(argv)
    source, output = args.source.resolve(), args.output.resolve()
    if output.exists():
        raise ValueError('Output must be a new isolated directory')
    source_hash = digest(source)
    output.mkdir(parents=True)
    root = Path(__file__).resolve().parents[2]
    reader_path = root / 'website/prototype/tools/r1-assets/verify-performer-mechanics.py'
    spec = importlib.util.spec_from_file_location('r1_static_reader', reader_path)
    reader = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(reader)
    stage_path = output / (source.stem + '.usdc')
    _, _, _, report = export_static_glb(source, stage_path, reader)
    archive = package(stage_path)
    if digest(source) != source_hash:
        raise RuntimeError('Static conversion input changed while exporting')
    report.update(sourceFile=str(source), sourceUnchanged=True,
                  exporterSha256=digest(__file__), readerSha256=digest(reader_path),
                  usdSha256=digest(stage_path), usdzSha256=digest(archive))
    report_path = output / (source.stem + '-usd-validation.json')
    report_path.write_text(json.dumps(report, indent=2) + '\n')
    print('R1_STATIC_ASSET ' + json.dumps({'file': str(archive), 'sha256': report['usdzSha256'],
          'sourceSha256': source_hash, 'meshes': report['meshes'], 'report': str(report_path)}))


if __name__ == '__main__':
    main()
