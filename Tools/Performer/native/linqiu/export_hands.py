"""Extract the current LinQiu hand surfaces and their original USD skin binding."""

import argparse
import hashlib
import json
from pathlib import Path
from tempfile import TemporaryDirectory
from zipfile import ZipFile

from pxr import Sdf, Usd, UsdGeom, UsdShade, UsdSkel, UsdUtils, Vt


def weighted_vertices(mesh, joints):
    binding = UsdSkel.BindingAPI(mesh)
    indices = binding.GetJointIndicesPrimvar()
    weights = binding.GetJointWeightsPrimvar()
    width = indices.GetElementSize()
    names = binding.GetJointsAttr().Get()
    columns = [joints.index(name) for name in names] if names else range(len(joints))
    influences = list(zip((columns[index] for index in indices.ComputeFlattened()), weights.ComputeFlattened()))
    return [influences[start:start + width] for start in range(0, len(influences), width)]


def hand_corners(mesh, influences, region):
    selected = [any(weight > 0 and index in region for index, weight in row) for row in influences]
    topology = mesh.GetFaceVertexIndicesAttr().Get()
    return [corner for start in range(0, len(topology), 3)
            if any(selected[vertex] for vertex in topology[start:start + 3])
            for corner in range(start, start + 3)]


def skin(binding, influences, joint_map):
    width = len(influences[0])
    binding.CreateJointIndicesPrimvar(False, width).Set(
        Vt.IntArray([joint_map[index] if weight > 0 else 0 for row in influences for index, weight in row]))
    binding.CreateJointWeightsPrimvar(False, width).Set(
        Vt.FloatArray([weight for row in influences for _, weight in row]))


def copy_mesh(source, target, old_mesh, output_path, corners, influences, joint_map):
    layer = target.GetRootLayer()
    source_path = old_mesh.GetPath()
    Sdf.CopySpec(source, source_path, layer, output_path)
    mesh = UsdGeom.Mesh.Get(target, output_path)
    kept = influences
    if corners is not None:
        original_indices = old_mesh.GetFaceVertexIndicesAttr().Get()
        vertices = list(dict.fromkeys(original_indices[corner] for corner in corners))
        remap = {original: index for index, original in enumerate(vertices)}
        original_points = old_mesh.GetPointsAttr().Get()
        points = Vt.Vec3fArray([original_points[vertex] for vertex in vertices])
        mesh.GetPointsAttr().Set(points)
        mesh.GetExtentAttr().Set(UsdGeom.PointBased.ComputeExtent(points))
        mesh.GetFaceVertexCountsAttr().Set(Vt.IntArray([3] * (len(corners) // 3)))
        mesh.GetFaceVertexIndicesAttr().Set(Vt.IntArray([remap[original_indices[corner]] for corner in corners]))
        normals = old_mesh.GetNormalsAttr().Get()
        mesh.GetNormalsAttr().Set(Vt.Vec3fArray([normals[corner] for corner in corners]))
        uv = UsdGeom.PrimvarsAPI(old_mesh).GetPrimvar("st").ComputeFlattened()
        output_uv = UsdGeom.PrimvarsAPI(mesh).GetPrimvar("st")
        mesh.GetPrim().RemoveProperty("primvars:st:indices")
        output_uv.Set(Vt.Vec2fArray([uv[corner] for corner in corners]))
        kept = [influences[vertex] for vertex in vertices]
    mesh.GetPrim().RemoveProperty("skel:joints")
    skin(UsdSkel.BindingAPI.Apply(mesh.GetPrim()), kept, joint_map)
    return mesh


def collect_binding(stage, source_rig):
    skeleton = next(UsdSkel.Skeleton(prim) for prim in stage.Traverse() if prim.IsA(UsdSkel.Skeleton))
    paths = list(map(str, skeleton.GetJointsAttr().Get()))
    source_body, = source_rig["geometry"]["contactModelIDs"]
    body = next(UsdGeom.Mesh(prim) for prim in stage.Traverse() if prim.GetName() == source_body)
    assert set(body.GetFaceVertexCountsAttr().Get()) == {3}
    assert body.GetNormalsInterpolation() == UsdGeom.Tokens.faceVarying
    body_skin = weighted_vertices(body, paths)
    used, meshes = set(), []
    for side, title in (("left", "LeftHand"), ("right", "RightHand")):
        forearm = source_rig[side]["arm"][1]
        region = {index for index, path in enumerate(paths)
                  if path == forearm or path.startswith(forearm + "/")}
        corners = hand_corners(body, body_skin, region)
        assert corners
        body_indices = body.GetFaceVertexIndicesAttr().Get()
        side_meshes = [(body, title, corners, body_skin)]
        used.update(region)
        used.update(index for vertex in {body_indices[corner] for corner in corners}
                    for index, weight in body_skin[vertex] if weight > 0)
        for prim in stage.Traverse():
            if prim.IsA(UsdGeom.Mesh) and f"LQ_{side}_" in str(prim.GetPath()) and "_nail/" in str(prim.GetPath()):
                nail = UsdGeom.Mesh(prim)
                nail_skin = weighted_vertices(nail, paths)
                nail_joints = {index for row in nail_skin for index, weight in row if weight > 0}
                assert nail_joints and nail_joints <= region
                side_meshes.append((nail, prim.GetName(), None, nail_skin))
        assert len(side_meshes) == 6
        meshes.extend(side_meshes)
    joint_paths = {path for index in used for path in Sdf.Path(paths[index]).GetPrefixes()}
    retained = [index for index, path in enumerate(paths) if Sdf.Path(path) in joint_paths]
    return skeleton, retained, meshes


def export(source_directory, destination):
    source_model = source_directory / "performer.usdz"
    rig = json.loads((source_directory / "rig.json").read_text())
    assert hashlib.sha256(source_model.read_bytes()).hexdigest() == rig["modelSHA256"]
    source = Usd.Stage.Open(str(source_model))
    skeleton, joints, meshes = collect_binding(source, rig)
    joint_map = {old: new for new, old in enumerate(joints)}
    destination.mkdir(parents=True, exist_ok=False)
    package = destination / "LinQiuHands.usdz"
    with TemporaryDirectory() as scratch:
        directory = Path(scratch)
        layer_path = directory / "LinQiuHands.usdc"
        target = Usd.Stage.CreateNew(str(layer_path))
        UsdGeom.SetStageUpAxis(target, UsdGeom.GetStageUpAxis(source))
        UsdGeom.SetStageMetersPerUnit(target, UsdGeom.GetStageMetersPerUnit(source))
        source_layer = source.Flatten()
        layer = target.GetRootLayer()
        root_path = source.GetDefaultPrim().GetPath()
        skel_path = skeleton.GetPath()
        Sdf.CopySpec(source_layer, root_path, layer, root_path)
        target.SetDefaultPrim(target.GetPrimAtPath(root_path))
        target_skeleton = UsdSkel.Skeleton.Get(target, skel_path)
        for attr in (target_skeleton.GetJointsAttr(), target_skeleton.GetBindTransformsAttr(),
                     target_skeleton.GetRestTransformsAttr(), target_skeleton.GetPrim().GetAttribute("primvars:blender:bone_lengths")):
            values = attr.Get()
            attr.Set(type(values)([values[index] for index in joints]))

        for child in list(target_skeleton.GetPrim().GetParent().GetChildren()):
            if child != target_skeleton.GetPrim():
                target.RemovePrim(child.GetPath())
        material_paths = set()
        for mesh, name, corners, influences in meshes:
            parent = mesh.GetPath().GetParentPath()
            if not target.GetPrimAtPath(parent):
                Sdf.CopySpec(source_layer, parent, layer, parent)
                if corners is not None:
                    target.RemovePrim(mesh.GetPath())
            output_path = parent.AppendChild(name)
            exported = copy_mesh(source_layer, target, mesh, output_path, corners, influences, joint_map)
            for prim in Usd.PrimRange(exported.GetPrim()):
                material = UsdShade.MaterialBindingAPI(prim).ComputeBoundMaterial()[0]
                if material:
                    material_paths.add(material.GetPath())
        material_scope = target.GetPrimAtPath(root_path.AppendChild("_materials"))
        for material in list(material_scope.GetChildren()):
            if material.GetPath() not in material_paths:
                target.RemovePrim(material.GetPath())
        with ZipFile(source_model) as archive:
            for material_path in sorted(material_paths):
                for prim in Usd.PrimRange(target.GetPrimAtPath(material_path)):
                    for attr in prim.GetAuthoredAttributes():
                        if attr.GetTypeName() != Sdf.ValueTypeNames.Asset:
                            continue
                        member = Path(attr.Get().path.split("[")[-1].removesuffix("]"))
                        assert member.parent == Path("textures")
                        texture = directory / member
                        texture.parent.mkdir(exist_ok=True)
                        if not texture.exists():
                            texture.write_bytes(archive.read(member.as_posix()))
                        attr.Set(Sdf.AssetPath("./" + member.as_posix()))
        layer.Save()
        if not UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(str(layer_path)), str(package)):
            raise RuntimeError("Unable to package the standalone hand asset")
    rig["modelSHA256"] = hashlib.sha256(package.read_bytes()).hexdigest()
    rig["geometry"]["contactModelIDs"] = ["LeftHand", "RightHand"]
    (destination / "rig.json").write_text(json.dumps(rig, indent=2) + "\n")
    print(f"{package}: {len(joints)} joints, {len(meshes)} skinned meshes")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="LinQiu asset directory")
    parser.add_argument("destination", type=Path, help="new local asset directory")
    args = parser.parse_args()
    export(args.source, args.destination)
