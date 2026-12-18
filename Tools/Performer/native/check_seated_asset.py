"""Check an imported performer's baked seated pose against the native piano."""
from functools import cached_property
import json
from pathlib import Path
import sys

from mathutils import Vector
from mathutils.bvhtree import BVHTree
import numpy as np
from pxr import Usd, UsdGeom, UsdSkel, Vt

sys.path.insert(0, str(Path(__file__).resolve().parent))
from piano_asset import digest, finite_vector, mesh_arrays, open_stage


class Part:
    def __init__(self, path, points, triangles):
        self.path = path
        self.points = points
        self.triangles = triangles
        self.lower = points.min(axis=0)
        self.upper = points.max(axis=0)

    @cached_property
    def tree(self):
        return BVHTree.FromPolygons(self.points.tolist(), self.triangles.tolist(), all_triangles=True)


def parts(path):
    stage = open_stage(path)
    transforms = UsdGeom.XformCache()
    skeletons = UsdSkel.Cache()
    for prim in stage.Traverse():
        if prim.IsA(UsdSkel.Root):
            skeletons.Populate(UsdSkel.Root(prim), Usd.PrimDefaultPredicate)
    result = []
    for prim in Usd.PrimRange.Stage(stage, Usd.TraverseInstanceProxies()):
        if prim.IsA(UsdGeom.PointInstancer):
            raise ValueError(f"Bake point instances before checking: {prim.GetPath()}")
        if not prim.IsA(UsdGeom.Mesh):
            continue
        mesh, points, triangles, _ = mesh_arrays(prim)
        if mesh.GetSubdivisionSchemeAttr().Get() != UsdGeom.Tokens.none:
            raise ValueError(f"Expected a final triangle surface: {prim.GetPath()}")
        matrix = np.asarray(transforms.GetLocalToWorldTransform(prim))
        world = points @ matrix[:3, :3] + matrix[3, :3]
        if not np.isfinite(world).all():
            raise ValueError(f"Invalid mesh transform: {prim.GetPath()}")
        if skeleton := UsdSkel.BindingAPI(prim).GetInheritedSkeleton():
            verify_seated_bind(skeletons, skeleton, prim, points, world, transforms)
        result.append(Part(prim.GetPath(), world, triangles.reshape(-1, 3)))
    if not result:
        raise ValueError(f"No triangle meshes in {path}")
    return result


def verify_seated_bind(cache, skeleton, prim, points, world, transforms):
    query = cache.GetSkelQuery(skeleton)
    skin = cache.GetSkinningQuery(prim)
    if (not query or not query.HasBindPose() or not query.HasRestPose() or query.GetAnimQuery()
            or not skin or not skin.HasJointInfluences() or skin.HasBlendShapes()):
        raise ValueError(f"Expected an unanimated seated bind pose: {prim.GetPath()}")
    time = Usd.TimeCode.Default()
    skinned = Vt.Vec3fArray.FromNumpy(points)
    if not skin.ComputeSkinnedPoints(query.ComputeSkinningTransforms(time), skinned, time):
        raise ValueError(f"Invalid seated skin: {prim.GetPath()}")
    matrix = np.asarray(transforms.GetLocalToWorldTransform(skeleton.GetPrim()))
    evaluated = np.asarray(skinned) @ matrix[:3, :3] + matrix[3, :3]
    if not np.allclose(world, evaluated, atol=1e-5, rtol=0):
        raise ValueError(f"Skin changes the seated bind surface: {prim.GetPath()}")


def place_bench(instrument, geometry, seating):
    reference = geometry["bench"]
    bench_parts = [part for part in instrument if reference["node"] in str(part.path).split("/")[:-1]]
    offset, height = seating["depthOffsetMM"], seating["seatHeightMM"]
    if (not bench_parts or type(offset) is not int or not -250 <= offset <= 250
            or type(height) is not int or not 350 <= height <= 600):
        raise ValueError("Invalid piano bench or seated dimensions")
    floor = min(part.lower[1] for part in bench_parts)
    top = max(part.upper[1] for part in bench_parts)
    authored = reference["seatHeight"]
    if abs(top - authored) >= 0.001 or authored <= floor or height / 1000 <= floor:
        raise ValueError("Piano bench bounds differ from the authored height")
    ratio = (height / 1000 - floor) / (authored - floor)
    scale = np.array([1, ratio, 1])
    shift = np.array([0, floor * (1 - ratio), offset / 1000])
    return [Part(part.path, part.points * scale + shift, part.triangles) if part in bench_parts else part
            for part in instrument]


def check_support(contact, body, cushions):
    if not any(np.any(np.sum((part.points - contact) ** 2, axis=1) <= 0.003 ** 2) for part in body):
        raise ValueError("Support point is not on an authored character vertex")
    front = min(part.lower[2] for part in cushions)
    rear = max(part.upper[2] for part in cushions)
    if rear <= front:
        raise ValueError("Piano cushion has no seat depth")
    fraction = float((contact[2] - front) / (rear - front))
    if not 1 / 3 <= fraction <= 0.5:
        raise ValueError("Support point is outside the front-to-rear seating band")
    start = Vector((contact[0], max(part.upper[1] for part in cushions) + 1, contact[2]))
    hits = [part.tree.ray_cast(start, Vector((0, -1, 0)), 2)[0] for part in cushions
            if np.all(part.lower[[0, 2]] <= contact[[0, 2]]) and np.all(contact[[0, 2]] <= part.upper[[0, 2]])]
    heights = [hit.y for hit in hits if hit is not None]
    if not heights:
        raise ValueError("No cushion triangles under the support point")
    gap = float(contact[1] - max(heights))
    if not 0 <= gap <= 0.010:
        raise ValueError(f"Support point is not within 0–10 mm above the cushion: {gap * 1000:.2f} mm")
    return {"gapM": gap, "depthFraction": fraction}


def overlaps(body, instrument):
    lower = np.stack([part.lower for part in body])
    upper = np.stack([part.upper for part in body])
    pairs = {}
    for surface in instrument:
        hits = {}
        candidates = np.flatnonzero(np.all((lower <= surface.upper) & (surface.lower <= upper), axis=1))
        for index in candidates:
            part = body[index]
            count = len(part.tree.overlap(surface.tree))
            if count:
                hits[str(part.path)] = count
        if hits:
            pairs[str(surface.path)] = hits
    return pairs


def check(directory, piano):
    profile_path = directory / "performer.json"
    if profile_path.is_symlink():
        raise ValueError("Expected a local performer.json file")
    profile = json.loads(profile_path.read_text())
    models = [directory / f"performer.{suffix}" for suffix in ("usd", "usda", "usdc", "usdz")
              if (directory / f"performer.{suffix}").is_file()]
    if type(profile["version"]) is not int or profile["version"] != 1 or len(models) != 1 or models[0].is_symlink():
        raise ValueError("Expected one configured performer model and version 1 profile")
    fit = profile["seatFit"]
    model = models[0]
    geometry_path = piano.with_name("piano-geometry.json")
    for key, path in (("performerSHA256", model), ("pianoModelSHA256", piano),
                      ("pianoGeometrySHA256", geometry_path)):
        if fit[key] != digest(path):
            raise ValueError(f"Seated fit does not match {key}")

    geometry = json.loads(geometry_path.read_text())
    body = parts(model)
    instrument = parts(piano)
    if (seating := profile.get("seating")) is not None:
        instrument = place_bench(instrument, geometry, seating)
    cushions = [part for part in instrument if "bench_Leather" in str(part.path).split("/")[:-1]]
    if not cushions:
        raise ValueError("Piano has no cushion triangles")
    left, right = fit["leftSupport"], fit["rightSupport"]
    if not finite_vector(left, 3) or not finite_vector(right, 3) or right[0] - left[0] < 0.040:
        raise ValueError("Expected finite left and right support points at least 40 mm apart")

    supports = {label: check_support(np.asarray(point), body, cushions)
                for label, point in (("left", left), ("right", right))}
    return {"supports": supports, "triangleOverlaps": overlaps(body, instrument)}


def main():
    arguments = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else sys.argv[1:]
    if len(arguments) != 1:
        raise SystemExit("Usage after --: performer-directory")
    piano = Path(__file__).resolve().parents[3] / "Resources/Piano/piano.usdz"
    try:
        report = check(Path(arguments[0]), piano)
    except (KeyError, OSError, TypeError, ValueError) as error:
        raise SystemExit(f"Seated fit check failed: {error}") from error
    print(json.dumps(report, indent=2))
    if report["triangleOverlaps"]:
        raise SystemExit("Seated fit check failed: character and instrument triangles intersect")


if __name__ == "__main__":
    main()
