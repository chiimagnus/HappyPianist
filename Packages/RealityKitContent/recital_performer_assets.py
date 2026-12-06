"""Literal geometry, skin and morph export for the reviewed R1 performer profile.

The shared GLB reader owns binary validation. This module accepts one explicit
rig, one four-influence skin, and its opaque triangle primitives. It preserves
source attributes and both morph deltas without a Blender mesh round trip.
Rendering, anatomy and complete musical motion remain separate acceptance gates.
"""
import json

import numpy as np
from pxr import Gf, Sdf, Tf, Usd, UsdGeom, UsdShade, UsdSkel, Vt

import recital_static_assets as common
from recital_performer_materials import build_materials


def read_accessor(loaded, reader, index, kind, components, normalized=False):
    item = common.indexed(loaded[0]['accessors'], index, 'accessor')
    if (item['type'] != kind or item['componentType'] not in components
            or bool(item.get('normalized', False)) != normalized):
        raise ValueError('Unsupported performer accessor type')
    values = np.asarray(reader.accessor(loaded, index)[1])
    if values.shape != (item['count'], reader.WIDTHS[kind]) or not np.isfinite(values).all():
        raise ValueError('Nonfinite or incomplete performer accessor')
    if normalized:
        values = values / {5121: 255, 5123: 65535}[item['componentType']]
    return values.astype(np.float32 if item['componentType'] == 5126 or normalized else np.int64)


def local_matrix(node):
    if 'matrix' in node:
        if any(key in node for key in ('translation', 'rotation', 'scale')):
            raise ValueError('Mixed matrix and TRS')
        values = node['matrix']
        if not isinstance(values, list) or len(values) != 16:
            raise ValueError('Invalid performer matrix')
        for value in values:
            common.scalar(value, 'performer matrix')
        result = np.asarray(values, dtype=float).reshape(4, 4).T
    else:
        fields = [('rotation', [0, 0, 0, 1]), ('translation', [0, 0, 0]), ('scale', [1, 1, 1])]
        values = []
        for name, default in fields:
            value = node.get(name, default)
            if not isinstance(value, list) or len(value) != len(default):
                raise ValueError('Invalid performer ' + name)
            for component in value:
                common.scalar(component, 'performer ' + name)
            values.append(value)
        q, t, scale = values
        if abs(np.dot(q, q) - 1) > 1e-5 or min(scale) <= 0:
            raise ValueError('Invalid performer rotation or scale')
        row_matrix = (Gf.Matrix4d(1).SetScale(Gf.Vec3d(*scale))
                      * Gf.Matrix4d(1).SetRotate(Gf.Quatd(q[3], Gf.Vec3d(*q[:3])))
                      * Gf.Matrix4d(1).SetTranslate(Gf.Vec3d(*t)))
        result = np.asarray(row_matrix, dtype=float).T
    columns = result[:3, :3]
    lengths = np.linalg.norm(columns, axis=0)
    if (not np.isfinite(result).all() or np.max(np.abs(result[3] - [0, 0, 0, 1])) > 1e-12
            or min(lengths) <= 0 or np.linalg.det(columns) <= 1e-12):
        raise ValueError('Invalid positive affine performer transform')
    directions = columns / lengths
    if np.max(np.abs(directions.T @ directions - np.eye(3))) > 1e-5:
        raise ValueError('Sheared performer transforms cannot enter native TRS playback')
    return result


def hierarchy(asset):
    if len(asset.get('skins', [])) != 1 or asset.get('animations') or asset.get('cameras'):
        raise ValueError('Performer profile requires one rig and separately validated motion')
    allowed_extensions = {'KHR_materials_specular', 'KHR_materials_clearcoat', 'KHR_texture_transform'}
    if (set(asset.get('extensionsUsed', [])) - allowed_extensions
            or set(asset.get('extensionsRequired', [])) - set(asset.get('extensionsUsed', []))
            or asset.get('extensions')):
        raise ValueError('Unsupported performer extension')
    nodes = asset['nodes']
    names = [node.get('name') for node in nodes]
    if (any(not isinstance(name, str) or not name or Tf.MakeValidIdentifier(name) != name for name in names)
            or len(set(names)) != len(names)):
        raise ValueError('Performer node names must be unique USD identifiers')
    parents = {}
    for index, node in enumerate(nodes):
        if node.get('extensions') or 'camera' in node or ('mesh' not in node and ('skin' in node or 'weights' in node)):
            raise ValueError('Unsupported performer node role')
        for child in node.get('children', []):
            common.indexed(nodes, child, 'child')
            if child in parents:
                raise ValueError('Repeated performer node parent')
            parents[child] = index
    roots = set(range(len(nodes))) - set(parents)
    if len(roots) != 1 or len(asset.get('scenes', [])) != 1:
        raise ValueError('Ambiguous performer scene root')
    root_index = next(iter(roots))
    scene = common.indexed(asset['scenes'], asset.get('scene', 0), 'scene')
    if scene.get('nodes') != [root_index] or scene.get('extensions'):
        raise ValueError('Incomplete or unsupported performer scene')
    local = [local_matrix(node) for node in nodes]
    world = {}

    def locate(index, visiting):
        if index in visiting:
            raise ValueError('Performer node cycle')
        if index not in world:
            parent = locate(parents[index], visiting | {index}) if index in parents else np.eye(4)
            world[index] = parent @ local[index]
        return world[index]

    for index in range(len(nodes)):
        locate(index, set())
    skin = asset['skins'][0]
    joints = skin['joints']
    if not joints or len(joints) != len(set(joints)) or skin.get('extensions'):
        raise ValueError('Invalid performer skin joints')
    for joint in joints:
        common.indexed(nodes, joint, 'skin joint')
    joint_roots = [joint for joint in joints if parents.get(joint) == root_index]
    if len(joint_roots) != 1 or ('skeleton' in skin and skin['skeleton'] != joint_roots[0]):
        raise ValueError('Performer skin requires its complete explicit skeleton root')
    joint_paths, order = {}, []

    def joint_path(joint):
        if joint not in joint_paths:
            parent = parents.get(joint)
            if parent == root_index:
                prefix = ''
            elif parent in joints:
                prefix = joint_path(parent) + '/'
            else:
                raise ValueError('Performer joint has an unrepresented parent')
            joint_paths[joint] = prefix + nodes[joint]['name']
            order.append(joint)
        return joint_paths[joint]

    for joint in joints:
        joint_path(joint)
    mesh_nodes = [index for index, node in enumerate(nodes) if 'mesh' in node]
    if ({root_index} & (set(joints) | set(mesh_nodes)) or set(joints) & set(mesh_nodes)
            or set(range(len(nodes))) != {root_index} | set(joints) | set(mesh_nodes)):
        raise ValueError('Unconsumed or overlapping performer node roles')
    mesh_indices = [nodes[index]['mesh'] for index in mesh_nodes]
    for index in mesh_indices:
        common.indexed(asset['meshes'], index, 'mesh')
    if len(set(mesh_indices)) != len(mesh_indices) or set(mesh_indices) != set(range(len(asset['meshes']))):
        raise ValueError('Performer meshes must each have one source node')
    for index in mesh_nodes:
        node = nodes[index]
        if (parents.get(index) != root_index or type(node.get('skin')) is not int
                or node['skin'] != 0 or not np.array_equal(local[index], np.eye(4))):
            raise ValueError('Performer meshes require common rig-local coordinates')
    return nodes, root_index, local, world, joints, order, joint_paths, mesh_nodes


def morph_channels(asset, nodes, mesh_nodes):
    channels, defaults, owners = {}, {}, {}
    for index in mesh_nodes:
        node = nodes[index]
        mesh = asset['meshes'][node['mesh']]
        if mesh.get('extensions') or not mesh.get('primitives'):
            raise ValueError('Unsupported or empty performer mesh')
        names = mesh.get('extras', {}).get('targetNames', [])
        if (not isinstance(names, list) or any(not isinstance(name, str) or not name for name in names)
                or len(set(names)) != len(names)
                or len(set(map(Tf.MakeValidIdentifier, names))) != len(names)):
            raise ValueError('Ambiguous morph names')
        weights = node.get('weights', mesh.get('weights', [0] * len(names)))
        if not isinstance(weights, list) or len(weights) != len(names):
            raise ValueError('Incomplete default morph weights')
        if names:
            channels[node['name']] = {}
        for name, weight in zip(names, weights):
            common.scalar(weight, 'default morph weight')
            channel = Tf.MakeValidIdentifier(node['name'] + '_' + name)
            if channel in owners:
                raise ValueError('Global morph channel collision')
            owners[channel] = (node['name'], name)
            channels[node['name']][channel] = name
            defaults[channel] = weight
        for primitive in mesh['primitives']:
            if len(primitive.get('targets', [])) != len(names):
                raise ValueError('Incomplete primitive morphs or missing source names')
    return channels, defaults


def export_performer_glb(glb, stage_path, reader):
    if stage_path.exists():
        raise ValueError('Performer stage output must be new')
    loaded = reader.load_glb(glb)
    asset = loaded[0]
    nodes, root_index, local, world, joints, order, joint_paths, mesh_nodes = hierarchy(asset)
    channels, shape_defaults = morph_channels(asset, nodes, mesh_nodes)
    author_identity = '_R1_AUTHOR_VERTEX'
    identity_presence = [author_identity in primitive['attributes']
        for index in mesh_nodes for primitive in asset['meshes'][nodes[index]['mesh']]['primitives']]
    if any(identity_presence) and not all(identity_presence):
        raise ValueError('Incomplete performer author vertex identities')

    def read(index, kind, components, normalized=False):
        return read_accessor(loaded, reader, index, kind, components, normalized)

    ibm = read(asset['skins'][0]['inverseBindMatrices'], 'MAT4', {5126}).reshape(-1, 4, 4).transpose(0, 2, 1).astype(float)
    if (len(ibm) != len(joints) or any(abs(np.linalg.det(matrix)) < 1e-12 for matrix in ibm)
            or np.max(np.abs(ibm[:, 3, :] - [0, 0, 0, 1])) > 1e-6):
        raise ValueError('Invalid inverse bind matrices')
    source_joint_lookup = {joint: index for index, joint in enumerate(joints)}
    order_lookup = {joint: index for index, joint in enumerate(order)}
    remap = np.array([order_lookup[joint] for joint in joints], dtype=np.int64)
    stage = Usd.Stage.CreateNew(str(stage_path))
    root = UsdGeom.Xform.Define(stage, '/root')
    stage.SetDefaultPrim(root.GetPrim())
    UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
    UsdGeom.SetStageMetersPerUnit(stage, 1)
    materials, material_report = build_materials(stage, loaded, stage_path.parent)
    rig = UsdSkel.Root.Define(stage, '/root/PerformerRig')
    UsdGeom.Xformable(rig).AddTransformOp(UsdGeom.XformOp.PrecisionDouble, 'SourceGLB').Set(Gf.Matrix4d(local[root_index].T.tolist()))
    skeleton = UsdSkel.Skeleton.Define(stage, '/root/PerformerRig/Skeleton')
    skeleton.CreateJointsAttr().Set([joint_paths[joint] for joint in order])
    skeleton.CreateRestTransformsAttr().Set(Vt.Matrix4dArray([Gf.Matrix4d(local[joint].T.tolist()) for joint in order]))
    skeleton.CreateBindTransformsAttr().Set(Vt.Matrix4dArray([
        Gf.Matrix4d(np.linalg.inv(ibm[source_joint_lookup[joint]]).T.tolist()) for joint in order]))
    expected = []
    for index in mesh_nodes:
        source_node = nodes[index]
        source_mesh = asset['meshes'][source_node['mesh']]
        target_names = source_mesh.get('extras', {}).get('targetNames', [])
        for primitive_index, primitive in enumerate(source_mesh['primitives']):
            attrs = primitive['attributes']
            allowed = {'POSITION', 'NORMAL', 'TEXCOORD_0', 'TEXCOORD_1', 'COLOR_0', 'JOINTS_0', 'WEIGHTS_0', author_identity}
            if primitive.get('mode', 4) != 4 or set(attrs) - allowed or primitive.get('extensions'):
                raise ValueError('Unsupported performer primitive')
            position = read(attrs['POSITION'], 'VEC3', {5126})
            normal = read(attrs['NORMAL'], 'VEC3', {5126})
            joint = read(attrs['JOINTS_0'], 'VEC4', {5121, 5123})
            weights = read(attrs['WEIGHTS_0'], 'VEC4', {5126})
            if (not len(position) or len(normal) != len(position) or len(joint) != len(position)
                    or len(weights) != len(position) or np.any(joint < 0) or np.any(joint >= len(joints))
                    or np.any(weights < 0) or np.any(weights > 1)
                    or np.max(np.abs(weights.sum(axis=1) - 1)) > 1e-6
                    or np.max(np.abs(np.linalg.norm(normal, axis=1) - 1)) > 1e-4):
                raise ValueError('Invalid source skin or normals')
            indices = read(primitive['indices'], 'SCALAR', {5121, 5123, 5125}).reshape(-1) if 'indices' in primitive else np.arange(len(position))
            if not len(indices) or len(indices) % 3 or np.any(indices >= len(position)):
                raise ValueError('Invalid performer triangles')
            material_index = primitive['material']
            material = common.indexed(materials, material_index, 'material')
            source_material = asset['materials'][material_index]
            for coordinate in common.material_coordinates(source_material):
                if 'TEXCOORD_' + str(coordinate) not in attrs:
                    raise ValueError('Missing required performer UV')
            name = source_node['name'] + '_P' + str(primitive_index)
            mesh = UsdGeom.Mesh.Define(stage, rig.GetPath().AppendChild(name))
            mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
            mesh.CreateOrientationAttr(UsdGeom.Tokens.rightHanded)
            mesh.CreatePointsAttr(Vt.Vec3fArray.FromNumpy(position))
            mesh.CreateNormalsAttr(Vt.Vec3fArray.FromNumpy(normal))
            mesh.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
            mesh.CreateFaceVertexCountsAttr(Vt.IntArray([3] * (len(indices) // 3)))
            mesh.CreateFaceVertexIndicesAttr(Vt.IntArray(indices.tolist()))
            double_sided = source_material.get('doubleSided', False)
            if type(double_sided) is not bool:
                raise ValueError('Invalid material double-sided flag')
            mesh.CreateDoubleSidedAttr(double_sided)
            mesh.CreateExtentAttr(Vt.Vec3fArray([
                Gf.Vec3f(*map(float, position.min(axis=0))), Gf.Vec3f(*map(float, position.max(axis=0)))]))
            primvars = {}
            if author_identity in attrs:
                author_ids = read(attrs[author_identity], 'SCALAR', {5126}).reshape(-1)
                if (len(author_ids) != len(position) or np.any(author_ids < 0)
                        or np.any(author_ids >= 2**24) or np.any(author_ids != np.floor(author_ids))):
                    raise ValueError('Invalid performer author vertex identities')
                primvars[author_identity] = author_ids
                UsdGeom.PrimvarsAPI(mesh).CreatePrimvar(author_identity, Sdf.ValueTypeNames.FloatArray,
                    UsdGeom.Tokens.vertex).Set(Vt.FloatArray.FromNumpy(author_ids))
            for coordinate in (0, 1):
                key = 'TEXCOORD_' + str(coordinate)
                if key not in attrs:
                    continue
                uv = read(attrs[key], 'VEC2', {5126})
                if len(uv) != len(position):
                    raise ValueError('Incomplete performer UVs')
                uv[:, 1] = 1 - uv[:, 1]
                uv_name = 'st' if coordinate == 0 else 'st1'
                primvars[uv_name] = uv
                UsdGeom.PrimvarsAPI(mesh).CreatePrimvar(uv_name, Sdf.ValueTypeNames.TexCoord2fArray, UsdGeom.Tokens.vertex).Set(Vt.Vec2fArray.FromNumpy(uv))
            if 'COLOR_0' in attrs:
                item = common.indexed(asset['accessors'], attrs['COLOR_0'], 'color accessor')
                if item['type'] not in ('VEC3', 'VEC4'):
                    raise ValueError('Invalid performer color width')
                normalized = bool(item.get('normalized', False))
                color = read(attrs['COLOR_0'], item['type'], {5121, 5123} if normalized else {5126}, normalized)
                if len(color) != len(position) or np.min(color) < 0 or np.max(color) > 1:
                    raise ValueError('Invalid vertex color')
                if color.shape[1] == 4 and np.any(color[:, 3] != 1):
                    raise ValueError('Performer profile does not drop vertex alpha')
                primvars['displayColor'] = color[:, :3].copy()
                UsdGeom.PrimvarsAPI(mesh).CreatePrimvar('displayColor', Sdf.ValueTypeNames.Color3fArray, UsdGeom.Tokens.vertex).Set(Vt.Vec3fArray.FromNumpy(primvars['displayColor']))
            binding = UsdSkel.BindingAPI.Apply(mesh.GetPrim())
            binding.CreateSkeletonRel().SetTargets([skeleton.GetPath()])
            binding.CreateGeomBindTransformAttr().Set(Gf.Matrix4d(1))
            binding.CreateJointIndicesPrimvar(False, 4).Set(Vt.IntArray(remap[joint].reshape(-1).tolist()))
            binding.CreateJointWeightsPrimvar(False, 4).Set(Vt.FloatArray(weights.reshape(-1).tolist()))
            target_paths, morphs = [], []
            for target_index, target in enumerate(primitive.get('targets', [])):
                if set(target) - {'POSITION', 'NORMAL'} or 'POSITION' not in target:
                    raise ValueError('Unsupported morph attributes')
                offsets = read(target['POSITION'], 'VEC3', {5126})
                normal_offsets = read(target['NORMAL'], 'VEC3', {5126}) if 'NORMAL' in target else np.zeros_like(position)
                if offsets.shape != position.shape or normal_offsets.shape != normal.shape:
                    raise ValueError('Incomplete morph')
                shape = UsdSkel.BlendShape.Define(stage, mesh.GetPath().AppendChild(Tf.MakeValidIdentifier(target_names[target_index])))
                shape.CreateOffsetsAttr(Vt.Vec3fArray.FromNumpy(offsets))
                shape.CreateNormalOffsetsAttr(Vt.Vec3fArray.FromNumpy(normal_offsets))
                target_paths.append(shape.GetPath())
                morphs.append((offsets, normal_offsets))
            if target_paths:
                binding.CreateBlendShapesAttr().Set(list(channels[source_node['name']]))
                binding.CreateBlendShapeTargetsRel().SetTargets(target_paths)
            UsdShade.MaterialBindingAPI.Apply(mesh.GetPrim()).Bind(material)
            source_identity = {'nodeIndex': index, 'meshIndex': source_node['mesh'], 'primitiveIndex': primitive_index}
            mesh.GetPrim().SetCustomDataByKey('r1SourceNode', source_node['name'])
            mesh.GetPrim().SetCustomDataByKey('r1SourceNodeIndex', index)
            mesh.GetPrim().SetCustomDataByKey('r1SourceMeshIndex', source_node['mesh'])
            mesh.GetPrim().SetCustomDataByKey('r1SourcePrimitive', primitive_index)
            expected.append({'name': name, 'node': source_node['name'], 'path': str(mesh.GetPath()),
                'source': source_identity, 'morphChannels': [
                    {'name': target_names[i], 'nativeName': channel}
                    for i, channel in enumerate(channels.get(source_node['name'], {}))],
                'positions': position, 'normals': normal, 'joints': joint, 'weights': weights,
                'indices': indices, 'primvars': primvars, 'morphs': morphs})
    if shape_defaults:
        animation = UsdSkel.Animation.Define(stage, skeleton.GetPath().AppendChild('ShapeDefaults'))
        animation.CreateBlendShapesAttr().Set(list(shape_defaults))
        animation.CreateBlendShapeWeightsAttr().Set(Vt.FloatArray(list(shape_defaults.values())))
        UsdSkel.BindingAPI.Apply(skeleton.GetPrim()).CreateAnimationSourceRel().SetTargets([animation.GetPath()])
    stage.GetRootLayer().Save()
    stage = Usd.Stage.Open(str(stage_path))
    skeleton = UsdSkel.Skeleton.Get(stage, skeleton.GetPath())
    maximum = verify_saved_geometry(stage, skeleton, expected, remap, local[root_index], world, joints, ibm)
    report = {'sourceGlbSha256': common.digest(glb), 'usdSha256': common.digest(stage_path),
        'joints': len(order), 'primitives': len(expected), 'vertices': sum(len(entry['positions']) for entry in expected),
        'triangles': sum(len(entry['indices']) // 3 for entry in expected), 'maximumRestSkinErrorM': maximum,
        'attributes': 'Literal POSITION/NORMAL, triangles, skin weights, remapped joint indices, UVs, colors, declared author vertex IDs and every POSITION/NORMAL morph survive USD Float32 roundtrip exactly; UV v becomes 1-v. Rest-skin check precedes morph application.',
        'blendShapeChannels': channels, 'meshes': {entry['name']: {
            'node': entry['node'], 'path': entry['path'], 'source': entry['source'],
            'vertices': len(entry['positions']), 'morphChannels': entry['morphChannels'],
            'triangles': len(entry['indices']) // 3} for entry in expected},
        'materialScope': material_report}
    (stage_path.parent / 'performer-usd-validation.json').write_text(json.dumps(report, indent=2) + '\n')
    return report


def verify_saved_geometry(stage, skeleton, expected, remap, root_matrix, world, joints, ibm):
    cache = UsdSkel.Cache()
    cache.Populate(UsdSkel.Root.Find(skeleton.GetPrim()), Usd.PrimDefaultPredicate)
    transforms = cache.GetSkelQuery(skeleton).ComputeSkinningTransforms(Usd.TimeCode.Default())
    matrices = np.array([world[joint] @ ibm[index] for index, joint in enumerate(joints)])
    maximum = 0.0
    for entry in expected:
        mesh = UsdGeom.Mesh.Get(stage, entry['path'])
        binding = UsdSkel.BindingAPI(mesh)
        identity = entry['source']
        if (mesh.GetPrim().GetCustomDataByKey('r1SourceNodeIndex') != identity['nodeIndex']
                or mesh.GetPrim().GetCustomDataByKey('r1SourceMeshIndex') != identity['meshIndex']
                or mesh.GetPrim().GetCustomDataByKey('r1SourcePrimitive') != identity['primitiveIndex']
                or list(binding.GetBlendShapesAttr().Get() or []) != [c['nativeName'] for c in entry['morphChannels']]
                or len(binding.GetBlendShapeTargetsRel().GetTargets()) != len(entry['morphs'])):
            raise ValueError('Saved USD primitive or morph identity differs from source')
        checks = [(np.array(mesh.GetPointsAttr().Get()), entry['positions']),
                  (np.array(mesh.GetNormalsAttr().Get()), entry['normals']),
                  (np.array(mesh.GetFaceVertexIndicesAttr().Get()), entry['indices']),
                  (np.array(binding.GetJointIndicesPrimvar().Get()).reshape(-1, 4), remap[entry['joints']]),
                  (np.array(binding.GetJointWeightsPrimvar().Get()).reshape(-1, 4), entry['weights'])]
        for name, value in entry['primvars'].items():
            primvar = UsdGeom.PrimvarsAPI(mesh).GetPrimvar(name)
            if name == '_R1_AUTHOR_VERTEX' and primvar.GetInterpolation() != UsdGeom.Tokens.vertex:
                raise ValueError('Saved USD author vertex identity interpolation differs')
            checks.append((np.asarray(primvar.ComputeFlattened()), value))
        for target, (position, normal) in zip(binding.GetBlendShapeTargetsRel().GetTargets(), entry['morphs']):
            shape = UsdSkel.BlendShape.Get(stage, target)
            checks.extend([(np.array(shape.GetOffsetsAttr().Get()), position),
                           (np.array(shape.GetNormalOffsetsAttr().Get()), normal)])
        if any(not np.array_equal(actual, source) for actual, source in checks):
            raise ValueError('Saved USD attribute differs from its literal source')
        points = Vt.Vec3fArray(mesh.GetPointsAttr().Get())
        skin_query = cache.GetSkinningQuery(mesh.GetPrim())
        if not skin_query.ComputeSkinnedPoints(transforms, points, Usd.TimeCode.Default()):
            raise ValueError('Saved USD skin evaluation failed')
        actual = (root_matrix @ np.column_stack((np.asarray(points), np.ones(len(points)))).T).T[:, :3]
        homogeneous = np.column_stack((entry['positions'], np.ones(len(entry['positions']))))
        source = np.einsum('vjab,vb,vj->va', matrices[entry['joints']], homogeneous, entry['weights'])[:, :3]
        maximum = max(maximum, float(np.max(np.linalg.norm(actual - source, axis=1))))
    if maximum > 2e-6:
        raise ValueError('Literal USD rest skin differs from GLB by ' + str(maximum))
    return maximum
