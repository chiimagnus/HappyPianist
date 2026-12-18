"""Bake an authored seated pose from a flat, rigless T-pose USD and a measured recipe."""
import argparse
import json
import os
from pathlib import Path
from shutil import copyfile
from tempfile import TemporaryDirectory

import numpy as np
from pxr import Sdf, Usd, UsdGeom, UsdSkel, UsdUtils, Vt

from piano_asset import digest, finite_vector, mesh_arrays


def vector(data, count=3):
    if not finite_vector(data, count):
        raise ValueError(f"Expected {count} finite coordinates")
    return np.asarray(data)


def unit(direction):
    length = np.linalg.norm(direction)
    if length <= 1e-9:
        raise ValueError("A landmark segment or pole direction is degenerate")
    return direction / length


def smooth(value, interval):
    start, width = interval
    ratio = np.clip((value - start) / width, 0, 1)
    return ratio * ratio * (3 - 2 * ratio)


def rotation(direction, forward):
    axis = unit(direction)
    normal = unit(forward - axis * np.dot(forward, axis))
    return np.stack([axis, normal, np.cross(axis, normal)], axis=1)


def joint(root, end, first_length, second_length, preferred):
    axis = unit(end - root)
    span = np.linalg.norm(end - root)
    if not abs(first_length - second_length) < span < first_length + second_length:
        raise ValueError("Target is outside the measured two-segment limb reach")
    along = (first_length**2 - second_length**2 + span**2) / (2 * span)
    perpendicular = unit(preferred - axis * np.dot(preferred, axis))
    return root + axis * along + perpendicular * np.sqrt(first_length**2 - along**2)


def transform(rest_start, rest_end, target_start, target_end, source_normal, target_normal):
    rest_frame = rotation(rest_end - rest_start, source_normal)
    target_frame = rotation(target_end - target_start, target_normal)
    matrix = target_frame @ rest_frame.T
    return matrix, target_start - matrix @ rest_start


def mirrored(coordinates, sign, center_x=0):
    lateral, height, depth = vector(coordinates)
    return np.array([center_x + sign * lateral, height, depth])


class Pose:
    def __init__(self, recipe):
        center = vector(recipe["sourcePelvis"])
        self.center_x = center[0]
        self.body_matrix = np.diag([-1, 1, -1])
        self.body_offset = vector(recipe["targetPelvis"]) - self.body_matrix @ center
        self.arm = []
        self.leg = []
        self.blend = {key: vector(recipe["blend"][key], 2) for key in (
            "side", "armLateral", "armHeight", "legBelow", "forearm", "hand", "shinBelow", "footBelow")}
        if any(interval[1] <= 0 for interval in self.blend.values()):
            raise ValueError("Skin blend widths must be positive")
        support = recipe["support"]
        self.support_x = vector(support["lateral"], 2)
        self.support_y = vector(support["height"], 2)
        self.support_z = vector(support["depth"], 2)
        if any(bounds[0] >= bounds[1] for bounds in (self.support_x, self.support_y, self.support_z)):
            raise ValueError("Seat support bounds must be strictly increasing")

        arm, leg = recipe["arm"], recipe["leg"]
        up = np.array([0, 1, 0])
        lateral = np.array([1, 0, 0])
        for sign in (-1, 1):
            shoulder, elbow, wrist = (mirrored(arm[key], sign, self.center_x)
                                      for key in ("shoulder", "elbow", "wrist"))
            placed_shoulder = self.body_matrix @ shoulder + self.body_offset
            placed_wrist = mirrored(arm["targetWrist"], -sign)
            placed_elbow = joint(placed_shoulder, placed_wrist, np.linalg.norm(elbow - shoulder),
                                 np.linalg.norm(wrist - elbow), mirrored(arm["elbowPole"], -sign))
            self.arm.append((
                transform(shoulder, elbow, placed_shoulder, placed_elbow, up, up),
                transform(elbow, wrist, placed_elbow, placed_wrist, up, up),
                transform(wrist, wrist + [sign, 0, 0], placed_wrist,
                          placed_wrist + vector(arm["handDirection"]), up, up),
            ))
            hip, knee, ankle = (mirrored(leg[key], sign, self.center_x)
                                for key in ("hip", "knee", "ankle"))
            placed_hip = self.body_matrix @ hip + self.body_offset
            placed_ankle = mirrored(leg["targetAnkle"], -sign)
            placed_knee = joint(placed_hip, placed_ankle, np.linalg.norm(knee - hip),
                                np.linalg.norm(ankle - knee), mirrored(leg["kneePole"], -sign))
            self.leg.append((
                transform(hip, knee, placed_hip, placed_knee, lateral, -lateral),
                transform(knee, ankle, placed_knee, placed_ankle, lateral, -lateral),
                (self.body_matrix, placed_ankle - self.body_matrix @ ankle),
            ))

    def weights(self, world):
        horizontal = world[:, 0] - self.center_x
        height = world[:, 1]
        side = smooth(horizontal, self.blend["side"])
        limb = np.abs(horizontal)
        arms = smooth(limb, self.blend["armLateral"]) * smooth(height, self.blend["armHeight"])
        legs = smooth(-height, self.blend["legBelow"])
        forearm = smooth(limb, self.blend["forearm"])
        hand = smooth(limb, self.blend["hand"])
        shin = smooth(-height, self.blend["shinBelow"])
        foot = smooth(-height, self.blend["footBelow"])
        terms = [(1 - arms - legs, (self.body_matrix, self.body_offset))]
        for index, side_weight in enumerate((1 - side, side)):
            arm = arms * side_weight
            leg = legs * side_weight
            terms.extend(zip((arm * (1 - forearm), arm * (forearm - hand), arm * hand), self.arm[index]))
            terms.extend(zip((leg * (1 - shin), leg * (shin - foot), leg * foot), self.leg[index]))
        weights = [term[0] for term in terms]
        if any(np.any(weight < -1e-12) for weight in weights) or not np.allclose(np.sum(weights, axis=0), 1):
            raise ValueError("Skin blend intervals overlap irregularly")
        return terms

    def bake_mesh(self, prim, cache):
        mesh, local, indices, normals = mesh_arrays(prim)
        xform = np.asarray(cache.GetLocalToWorldTransform(prim))
        inverse = np.linalg.inv(xform)
        world = local @ xform[:3, :3] + xform[3, :3]
        terms = self.weights(world)
        posed = sum(weight[:, None] * (world @ matrix.T + offset) for weight, (matrix, offset) in terms)
        supported = (posed[:, 0] > self.support_x[0]) & (posed[:, 0] < self.support_x[1])
        supported &= (posed[:, 2] > self.support_z[0]) & (posed[:, 2] < self.support_z[1])
        supported &= (posed[:, 1] > self.support_y[0]) & (posed[:, 1] < self.support_y[1])
        posed[supported, 1] = self.support_y[1]
        new_local = posed @ inverse[:3, :3] + inverse[3, :3]
        mesh.GetPointsAttr().Set(Vt.Vec3fArray.FromNumpy(new_local.astype("float32")))
        extent = np.stack([new_local.min(axis=0), new_local.max(axis=0)])
        mesh.GetExtentAttr().Set(Vt.Vec3fArray.FromNumpy(extent.astype("float32")))

        interpolation = mesh.GetNormalsInterpolation()
        if interpolation in ("vertex", "varying"):
            indices = slice(None)
        elif interpolation != "faceVarying":
            raise ValueError(f"Expected vertex or face-varying normals: {prim.GetPath()}")
        normals_world = normals @ inverse[:3, :3].T
        posed_normals = sum(weight[indices, None] * (normals_world @ matrix.T)
                            for weight, (matrix, _) in terms)
        posed_normals = posed_normals @ xform[:3, :3].T
        posed_normals /= np.maximum(np.linalg.norm(posed_normals, axis=1, keepdims=True), 1e-9)
        mesh.GetNormalsAttr().Set(Vt.Vec3fArray.FromNumpy(posed_normals.astype("float32")))


def bake(source, recipe, destination):
    if type(recipe["version"]) is not int or recipe["version"] != 1 or digest(source) != recipe["sourceSHA256"]:
        raise ValueError("Expected recipe version 1 and its exact source USD")
    if source.suffix.lower() not in (".usd", ".usda", ".usdc") or destination.suffix.lower() != ".usdz":
        raise ValueError("Expected a flat source USD and a new USDZ destination")
    if destination.exists() or destination.is_symlink():
        raise ValueError("Destination already exists")
    root_layer = Sdf.Layer.FindOrOpen(str(source))
    if not root_layer or root_layer.GetCompositionAssetDependencies():
        raise ValueError("Flatten the source USD composition before baking")
    stage = Usd.Stage.Open(root_layer)
    if (not stage or not stage.GetDefaultPrim() or UsdGeom.GetStageUpAxis(stage) != UsdGeom.Tokens.y
            or UsdGeom.GetStageMetersPerUnit(stage) != 1):
        raise ValueError("Expected a source USD with a default prim, Y-up and metre units")
    pose = Pose(recipe)
    cache = UsdGeom.XformCache()
    meshes = []
    for prim in stage.Traverse():
        if (prim.IsInstance() or prim.IsA(UsdGeom.PointInstancer) or prim.IsA(UsdSkel.Skeleton)
                or any(attribute.GetNumTimeSamples() for attribute in prim.GetAttributes())):
            raise ValueError(f"Expected static, non-instanced and rigless geometry: {prim.GetPath()}")
        if prim.IsA(UsdGeom.Mesh):
            meshes.append(prim)
    if not meshes:
        raise ValueError("No triangle meshes to bake")
    for mesh in meshes:
        pose.bake_mesh(mesh, cache)

    with TemporaryDirectory(prefix=".seated-", dir=destination.parent) as directory:
        scratch = Path(directory)

        def texture_path(asset):
            if not asset:
                return asset
            texture = (source.parent / asset).resolve()
            if not texture.is_relative_to(source.parent) or not texture.is_file():
                raise ValueError(f"Only local, existing asset dependencies are supported: {asset}")
            relative = texture.relative_to(source.parent)
            staged = scratch / relative
            if staged in (scratch / "performer.usdc", scratch / "performer.usdz"):
                raise ValueError(f"Asset dependency conflicts with the output package: {asset}")
            if not staged.is_file():
                staged.parent.mkdir(parents=True, exist_ok=True)
                copyfile(texture, staged)
            return relative.as_posix()

        UsdUtils.ModifyAssetPaths(root_layer, texture_path)
        posed_layer = scratch / "performer.usdc"
        packaged = scratch / "performer.usdz"
        if not root_layer.Export(str(posed_layer)) or not UsdUtils.CreateNewUsdzPackage(
                Sdf.AssetPath(str(posed_layer)), str(packaged)):
            raise ValueError("Failed to package the posed USDZ")
        os.link(packaged, destination)
    print(f"Baked {len(meshes)} static mesh parts: {destination}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("source", type=Path, help="Flat, unpacked T-pose USD with its local textures")
    parser.add_argument("recipe", type=Path, help="Measured pose and seat support parameters in JSON")
    parser.add_argument("output", type=Path, help="New seated USDZ in an existing directory")
    args = parser.parse_args()
    try:
        bake(args.source.resolve(strict=True), json.loads(args.recipe.read_text()), args.output.absolute())
    except (KeyError, OSError, TypeError, ValueError, np.linalg.LinAlgError) as error:
        raise SystemExit(f"Seated bake failed: {error}") from error


if __name__ == "__main__":
    main()
