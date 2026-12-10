"""Native static piano I/O. Blender authors the mesh; USDZ is the sole model."""
from pathlib import Path
import hashlib
import math
import shutil
import tempfile

import numpy as np
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdUtils, Vt

# Row-vector basis: Blender Z-up to stage Y-up, pianist +Z.
BASIS = np.array([[1,0,0,0],[0,0,-1,0],[0,1,0,0],[0,0,0,1]], dtype=float)


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def finite_number(value):
    return type(value) in (int, float) and np.isfinite(value)


def finite_vector(value, count):
    return isinstance(value, list) and len(value) == count and all(finite_number(v) for v in value)


def validate_geometry(geometry):
    if (type(geometry.get('version')) is not int or geometry['version'] != 1
            or geometry.get('units') != 'metres' or geometry.get('upAxis') != 'Y'
            or geometry.get('pianistDirection') != '+Z'):
        raise ValueError('Unsupported piano geometry coordinates')
    keys, sustain, dampers = geometry['keys'], geometry['sustain'], geometry['dampers']
    actions = dampers['action']
    for entries, expected in ((keys, list(range(21, 109))), (actions, list(range(21, 90)))):
        if (not isinstance(entries, list) or len(entries) != len(expected)
                or any(not isinstance(entry, dict) or type(entry.get('midi')) is not int for entry in entries)
                or [entry['midi'] for entry in entries] != expected):
            raise ValueError('Incomplete piano geometry MIDI coverage')
    records = keys + [sustain] + actions
    names = [record.get('node') for record in records]
    if any(not isinstance(name, str) or not name for name in names) or len(set(names)) != len(names):
        raise ValueError('Ambiguous piano action nodes')
    for entry in keys + [sustain]:
        angle = entry.get('maxAngle')
        if not finite_number(angle) or not 0 < angle < .5 or not finite_vector(entry.get('pivot'), 3):
            raise ValueError('Invalid piano action pivot or travel')
    if not finite_vector(sustain.get('axis'), 3) or sustain['axis'] != [1, 0, 0]:
        raise ValueError('Unsupported sustain axis')
    if (not isinstance(dampers.get('node'), str) or not dampers['node']
            or any(not finite_number(dampers.get(key)) for key in ('lift', 'keyLiftStart', 'pedalLiftStart', 'pedalLiftEnd'))
            or not 0 < dampers['lift'] <= .02 or not 0 <= dampers['keyLiftStart'] < 1
            or not 0 <= dampers['pedalLiftStart'] < dampers['pedalLiftEnd'] <= 1
            or any(not finite_vector(entry.get('restPosition'), 3) or not finite_number(entry.get('rotationY')) for entry in actions)):
        raise ValueError('Invalid damper geometry')
    return records


def open_stage(path):
    stage = Usd.Stage.Open(str(path))
    if (not stage or not stage.GetDefaultPrim() or UsdGeom.GetStageUpAxis(stage) != UsdGeom.Tokens.y
            or UsdGeom.GetStageMetersPerUnit(stage) != 1):
        raise ValueError('Piano USD must have a default prim, Y-up and metre units')
    return stage


def mesh_arrays(prim):
    mesh = UsdGeom.Mesh(prim)
    points = np.asarray(mesh.GetPointsAttr().Get(), dtype=np.float32)
    counts = np.asarray(mesh.GetFaceVertexCountsAttr().Get(), dtype=np.int64)
    indices = np.asarray(mesh.GetFaceVertexIndicesAttr().Get(), dtype=np.int64)
    normals = np.asarray(mesh.GetNormalsAttr().Get(), dtype=np.float32)
    if (not len(points) or points.ndim != 2 or points.shape[1] != 3 or not np.isfinite(points).all()
            or not len(counts) or not np.all(counts == 3) or len(indices) != 3*len(counts)
            or min(indices) < 0 or max(indices) >= len(points)
            or normals.ndim != 2 or normals.shape[1] != 3 or not np.isfinite(normals).all()):
        raise ValueError(f'Invalid triangle mesh: {prim.GetPath()}')
    lengths = {'vertex': len(points), 'varying': len(points), 'faceVarying': len(indices),
               'uniform': len(counts), 'constant': 1}
    if lengths.get(str(mesh.GetNormalsInterpolation())) != len(normals):
        raise ValueError(f'Invalid normal interpolation: {prim.GetPath()}')
    return mesh, points, indices, normals


def validate_piano(path, geometry):
    records = validate_geometry(geometry)
    stage = open_stage(path); cache = UsdGeom.XformCache()
    root = stage.GetDefaultPrim()
    nodes = {}
    for prim in Usd.PrimRange(root):
        if prim.IsA(UsdGeom.Xform):
            nodes.setdefault(prim.GetName(), []).append(prim)
    if not np.allclose(np.asarray(cache.GetLocalToWorldTransform(root)), np.eye(4), atol=1e-6, rtol=0):
        raise ValueError('Piano root must be the stage coordinate frame')
    maximum = 0.
    for record in records:
        matches = nodes.get(record['node'], [])
        if len(matches) != 1 or not any(p.IsA(UsdGeom.Mesh) for p in Usd.PrimRange(matches[0])):
            raise ValueError('Missing or ambiguous piano action: ' + record['node'])
        prim = matches[0]
        angle = record.get('rotationY', 0); c, s = math.cos(angle), math.sin(angle)
        expected = np.array([[c,0,-s,0],[0,1,0,0],[s,0,c,0],[*record.get('pivot', record.get('restPosition')),1]])
        actual = np.asarray(cache.GetLocalToWorldTransform(prim), dtype=float)
        # Actions also write local orientations and translations at runtime.
        local = np.asarray(UsdGeom.Xformable(prim).GetLocalTransformation(), dtype=float)
        error = max(float(np.max(np.abs(actual-expected))), float(np.max(np.abs(local-expected))))
        maximum = max(maximum,error)
        if not np.isfinite(actual).all() or error > 1e-6:
            raise ValueError(f'Piano action matrix differs: {record["node"]} / {error}')
    meshes = vertices = triangles = 0
    for prim in Usd.PrimRange(root):
        if not prim.IsA(UsdGeom.Mesh):continue
        mesh, points, indices, normals = mesh_arrays(prim)
        if mesh.GetSubdivisionSchemeAttr().Get() != UsdGeom.Tokens.none:
            raise ValueError('Piano mesh must not subdivide at runtime')
        material, _ = UsdShade.MaterialBindingAPI(prim).ComputeBoundMaterial()
        if not material or not material.GetPrim().IsValid():
            raise ValueError('Piano mesh missing material: ' + str(prim.GetPath()))
        meshes += 1; vertices += len(points); triangles += len(indices)//3
    if not meshes:raise ValueError('Empty piano')
    for prim in stage.Traverse():
        if prim.IsA(UsdShade.Shader):
            shader=UsdShade.Shader(prim)
            if shader.GetIdAttr().Get()=='UsdUVTexture':
                value=shader.GetInput('file').Get()
                if not value or not value.resolvedPath:raise ValueError('Unresolved piano texture: '+str(prim.GetPath()))
    return {'sha256':digest(path), 'fileBytes':Path(path).stat().st_size, 'meshes':meshes,
            'vertices':vertices, 'triangles':triangles, 'actionNodes':len(records),
            'maximumActionMatrixError':maximum}


def bench_surface(path):
    """Actual packaged cushion triangles in Blender's authoring frame."""
    stage=open_stage(path); cache=UsdGeom.XformCache()
    seats=[p for p in stage.Traverse() if p.IsA(UsdGeom.Xform) and p.GetName()=='bench_Leather']
    if len(seats)!=1:raise ValueError('Expected the actual piano bench leather surface')
    points=[]; triangles=[]
    for prim in Usd.PrimRange(seats[0]):
        if not prim.IsA(UsdGeom.Mesh):continue
        _, v, indices, _ = mesh_arrays(prim)
        world=(np.column_stack((v,np.ones(len(v))))@np.asarray(cache.GetLocalToWorldTransform(prim)))@BASIS.T
        offset=len(points);points.extend(world[:,:3].tolist());triangles.extend((indices.reshape(-1,3)+offset).tolist())
    if not triangles:raise ValueError('Piano bench has no actual triangles')
    return points,triangles


def normalize(stage):
    """Convert every local frame and mesh attribute, not just the root rotation.

    The latter would leave the action axes in Blender coordinates.
    """
    c=BASIS[:3,:3].astype(np.float32)
    for prim in stage.Traverse():
        if prim.IsA(UsdGeom.Xformable):
            x=UsdGeom.Xformable(prim);m=np.asarray(x.GetLocalTransformation(),dtype=float);reset=x.GetResetXformStack()
            x.MakeMatrixXform().Set(Gf.Matrix4d((BASIS.T@m@BASIS).tolist()));x.SetResetXformStack(reset)
        if not prim.IsA(UsdGeom.Mesh):continue
        mesh,points,indices,normals=mesh_arrays(prim)
        points=points@c;normals=normals@c
        # Blender emits corner normals. Compact exact (point,normal) pairs;
        # preserve corner UV indices and all other primvars. No smoothing.
        if mesh.GetNormalsInterpolation()==UsdGeom.Tokens.faceVarying:
            keys=np.column_stack((indices.astype(np.uint32),normals.view(np.uint32)))
            _, first, remap=np.unique(keys,axis=0,return_index=True,return_inverse=True)
            source=indices[first]
            for pv in UsdGeom.PrimvarsAPI(prim).GetPrimvars():
                if pv.GetInterpolation() in (UsdGeom.Tokens.vertex,UsdGeom.Tokens.varying) and pv.HasValue():
                    values=np.asarray(pv.GetIndices() if pv.IsIndexed() else pv.Get(),dtype=None)
                    if len(values)!=len(points):raise ValueError('Unsupported per-vertex piano primvar')
                    if pv.IsIndexed():pv.SetIndices(Vt.IntArray(values[source].tolist()))
                    else:raise ValueError('Unexpected unindexed per-vertex piano primvar')
            points=points[source];normals=normals[first];indices=remap.reshape(-1)
            mesh.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
        mesh.GetPointsAttr().Set(Vt.Vec3fArray.FromNumpy(points));mesh.GetNormalsAttr().Set(Vt.Vec3fArray.FromNumpy(normals))
        mesh.GetFaceVertexIndicesAttr().Set(Vt.IntArray(indices.tolist()))
        mesh.GetExtentAttr().Set(Vt.Vec3fArray.FromNumpy(np.stack([points.min(axis=0),points.max(axis=0)])))
    UsdGeom.SetStageUpAxis(stage,UsdGeom.Tokens.y)


def export_piano(destination, geometry):
    import bpy
    destination=Path(destination)
    if destination.exists():raise FileExistsError(destination)
    with tempfile.TemporaryDirectory(prefix='.piano-usd-',dir=destination.parent) as temp:
        folder=Path(temp);raw=folder/'raw.usdc';native=folder/'piano.usdc';packaged=folder/'piano.usdz'
        # Native Blender export preserves actual material connections and UVs.
        bpy.ops.wm.usd_export(filepath=str(raw),convert_orientation=False,convert_scene_units='METERS',root_prim_path='/root',
            export_animation=False,export_cameras=False,export_lights=False,export_hair=False,export_curves=False,
            export_armatures=False,export_shapekeys=False,export_materials=True,generate_preview_surface=True,
            generate_materialx_network=False,triangulate_meshes=True,quad_method='BEAUTY',evaluation_mode='VIEWPORT',
            xform_op_mode='MAT',merge_parent_xform=False,export_custom_properties=False,author_blender_name=False)
        stage=Usd.Stage.Open(str(raw));normalize(stage)
        # Export a fresh crate, not an incremental save with dead arrays.
        if not stage.GetRootLayer().Export(str(native)):raise RuntimeError('USD export failed')
        if not UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(str(native)),str(packaged)):
            raise RuntimeError('USDZ packaging failed')
        report=validate_piano(packaged,geometry)
        shutil.copyfile(packaged,destination)
        if digest(destination)!=report['sha256']:raise RuntimeError('USDZ publication changed bytes')
        return report
