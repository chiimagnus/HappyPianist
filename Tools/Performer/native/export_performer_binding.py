#!/usr/bin/env python3
"""Verify an independent RealityKit capture against the exact USD and rig, then emit a Debug research contract.

Run with Blender's bundled Python (OpenUSD). This does not generate motion or change assets.
The capture is made by capture_performer_binding.swift before any pose is installed.
"""
import argparse
from collections import Counter, defaultdict
import hashlib
import json
import math
from pathlib import Path
import struct

from pxr import Usd, UsdGeom, UsdSkel


WEIGHT_TOLERANCE = 0.000001
MATRIX_TOLERANCE = 0.0001


def require(value, message):
    if not value:
        raise ValueError(message)


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def packed_hash(values, format):
    return hashlib.sha256(b"".join(struct.pack(format, *value) for value in values)).hexdigest()


def trs_columns(value):
    x, y, z, w = value["rotation"]
    sx, sy, sz = value["scale"]
    tx, ty, tz = value["translation"]
    return [
        (1 - 2 * (y*y + z*z)) * sx, 2 * (x*y + z*w) * sx, 2 * (x*z - y*w) * sx, 0,
        2 * (x*y - z*w) * sy, (1 - 2 * (x*x + z*z)) * sy, 2 * (y*z + x*w) * sy, 0,
        2 * (x*z + y*w) * sz, 2 * (y*z - x*w) * sz, (1 - 2 * (x*x + y*y)) * sz, 0,
        tx, ty, tz, 1,
    ]


def usd_rows(value):
    # USD uses row vectors; these row-major coefficients are the native column-major matrix.
    return [float(value[row][column]) for row in range(4) for column in range(4)]


def canonical_triangle(vertices):
    a, b, c = vertices
    return min((a, b, c), (b, c, a), (c, a, b))


def skin_weights(slots, names):
    values = defaultdict(float)
    for index, weight in slots:
        require(math.isfinite(weight) and weight >= 0, "nonfinite or negative skin weight")
        if weight:
            require(0 <= index < len(names), "active skin index is outside the native skeleton")
            values[names[index]] += weight
    require(abs(sum(values.values()) - 1) <= 0.00001, "skin weights are not normalized")
    return dict(values)


def unpack_float(word):
    return struct.unpack("<f", struct.pack("<I", word))[0]


def decode_native_buffers(model):
    # Float bit patterns preserve signed zero; decimal JSON integers cannot do so.
    for joint in model["skeleton"]:
        joint["inverseBind"] = [unpack_float(word) for word in joint["inverseBindWords"]]
    for part in model["parts"]:
        raw = part["buffers"]
        raw["positions"] = [[unpack_float(word) for word in row] for row in raw["positionWords"]]
        raw["normals"] = [[unpack_float(word) for word in row] for row in raw["normalWords"]]
        raw["influences"] = [[index, unpack_float(word)] for index, word in raw["influenceWords"]]


def compare_skeleton(source, model):
    paths = [str(value) for value in source.GetJointsAttr().Get()]
    native = model["skeleton"]
    require(len(paths) == len(native) and set(paths) == {joint["path"] for joint in native}, "source/native joint coverage differs")
    pose = {joint["path"]: joint for joint in model["pose"]}
    require(len(pose) == len(paths), "native rest pose coverage differs")
    source_index = {path: index for index, path in enumerate(paths)}
    rest = source.GetRestTransformsAttr().Get()
    bind = source.GetBindTransformsAttr().Get()
    maximum_rest = maximum_bind = maximum_quaternion = 0.0
    evidence = bytearray()
    for joint in native:
        path = joint["path"]
        parent = joint["parent"]
        source_parent = path.rsplit("/", 1)[0] if "/" in path else None
        require((native[parent]["path"] if parent is not None else None) == source_parent, "native parent differs from source")
        index = source_index[path]
        expected = usd_rows(bind[index].GetInverse())
        maximum_bind = max(maximum_bind, max(abs(a-b) for a,b in zip(expected, joint["inverseBind"])))
        maximum_rest = max(maximum_rest, max(abs(a-b) for a,b in zip(usd_rows(rest[index]), trs_columns(pose[path]))))
        maximum_quaternion = max(maximum_quaternion, abs(sum(value*value for value in pose[path]["rotation"]) - 1))
        name = path.encode("utf-8")
        evidence += struct.pack("<I", len(name)) + name + struct.pack("<q", -1 if parent is None else parent)
        evidence += struct.pack("<16f", *joint["inverseBind"])
    require(hashlib.sha256(evidence).hexdigest() == model["skeletonBufferSHA256"], "native skeleton digest does not describe captured bytes")
    require(maximum_rest <= MATRIX_TOLERANCE and maximum_bind <= MATRIX_TOLERANCE, "source/native bind or rest transform exceeds the existing import gate")
    require(maximum_quaternion < 0.00001, "native rest quaternion is not normalized")
    return paths, pose, {"maximumRestCoefficientError": maximum_rest, "maximumInverseBindCoefficientError": maximum_bind,
                         "maximumQuaternionNormSquaredError": maximum_quaternion}


def compare_mesh(mesh, native_parts, source_joint_names, native_joint_names):
    points = [tuple(float(value) for value in point) for point in mesh.GetPointsAttr().Get()]
    counts = list(mesh.GetFaceVertexCountsAttr().Get())
    require(all(value == 3 for value in counts), "source contains unreviewed non-triangle geometry")
    indices = list(mesh.GetFaceVertexIndicesAttr().Get())
    faces = [indices[start:start+3] for start in range(0, len(indices), 3)]
    binding = UsdSkel.BindingAPI(mesh.GetPrim())
    joint_primvar = binding.GetJointIndicesPrimvar()
    weight_primvar = binding.GetJointWeightsPrimvar()
    width = joint_primvar.GetElementSize()
    require(width > 0 and weight_primvar.GetElementSize() == width
            and joint_primvar.GetInterpolation() == "vertex" and weight_primvar.GetInterpolation() == "vertex",
            "unsupported source skin interpolation")
    ji, jw = list(joint_primvar.ComputeFlattened()), list(weight_primvar.ComputeFlattened())
    require(len(ji) == len(jw) == len(points) * width, "source skin buffer length mismatch")
    mesh_joints = binding.GetJointsAttr().Get()
    joint_names = [str(value) for value in mesh_joints] if mesh_joints else source_joint_names
    weights = [skin_weights(zip(ji[index*width:(index+1)*width], jw[index*width:(index+1)*width]), joint_names)
               for index in range(len(points))]
    # UV/normal seams may duplicate an otherwise identical source material vertex.
    # Native buffer identities remain pinned independently; this equivalence only compares the source geometry.
    equivalence = {}
    classes, source_classes = [], []
    bins = defaultdict(list)
    for position, influence in zip(points, weights):
        key = (position, tuple(sorted(influence.items())))
        if key not in equivalence:
            identifier = len(classes)
            equivalence[key] = identifier
            classes.append((position, influence))
            bins[position].append(identifier)
        source_classes.append(equivalence[key])
    subsets = UsdGeom.Subset.GetAllGeomSubsets(mesh)
    groups = [(str(subset.GetPrim().GetName()), list(subset.GetIndicesAttr().Get())) for subset in subsets]
    if not groups:
        groups = [(str(mesh.GetPrim().GetName()), list(range(len(faces))))]
    require(Counter(index for _, group in groups for index in group) == Counter(range(len(faces))), "source material subsets do not exactly cover the mesh")
    source_topology = [Counter(canonical_triangle([source_classes[index] for index in faces[face]]) for face in group)
                       for _, group in groups]
    require(len(native_parts) == len(groups), "native/source material part count differs")
    matched, rows, maximum_position, maximum_weight = set(), [], 0.0, 0.0
    for part in native_parts:
        raw = part["buffers"]
        positions, normals, triangles, influences = raw["positions"], raw["normals"], raw["indices"], raw["influences"]
        native_width = part["skinInfluencesPerVertex"]
        require(len(positions) == len(normals) == part["vertices"] and len(triangles) == part["triangles"] * 3
                and len(influences) == len(positions) * native_width, "native part metadata differs from raw buffers")
        require(packed_hash(positions, "<3f") == part["positionBufferSHA256"]
                and packed_hash(normals, "<3f") == part["normalBufferSHA256"]
                and packed_hash(((value,) for value in triangles), "<I") == part["triangleIndexBufferSHA256"]
                and packed_hash(influences, "<qf") == part["skinInfluenceBufferSHA256"], "native buffer hashes differ from captured bytes")
        native_classes = []
        for vertex, position in enumerate(positions):
            require(all(math.isfinite(value) for value in position), "nonfinite native position")
            actual = skin_weights(influences[vertex*native_width:(vertex+1)*native_width], native_joint_names)
            candidates = []
            # Native/source positions are exactly the same Float values. Nearby hair
            # vertices can differ by one ULP, so a spatial tolerance would conflate them.
            for identifier in bins.get(tuple(position), ()):
                source_position, source_weights = classes[identifier]
                # The importer may round a sub-micro weight to zero. Compare every
                # named influence, including absent values as zero; the exact native
                # slots and their Float bits remain independently pinned above.
                names = source_weights.keys() | actual.keys()
                error = max((abs(source_weights.get(name, 0) - actual.get(name, 0)) for name in names), default=0)
                if error <= WEIGHT_TOLERANCE:
                    candidates.append((identifier, 0.0, error))
            require(len(candidates) == 1, f"native material vertex has {len(candidates)} source matches: {part['modelID']}/{part['partID']}:{vertex}")
            identifier, distance, error = candidates[0]
            native_classes.append(identifier)
            maximum_position = max(maximum_position, distance)
            maximum_weight = max(maximum_weight, error)
        require(all(0 <= index < len(native_classes) for index in triangles), "native triangle index is invalid")
        topology = Counter(canonical_triangle([native_classes[index] for index in triangles[start:start+3]])
                           for start in range(0, len(triangles), 3))
        matches = [index for index, expected in enumerate(source_topology) if expected == topology and index not in matched]
        require(len(matches) == 1, "native material topology cannot be independently mapped to one source subset")
        subset = matches[0]
        matched.add(subset)
        rows.append((part, subset, groups[subset][0]))
    require(len(matched) == len(groups), "source material subset missing from native capture")
    return rows, {"maximumPositionErrorMeters": maximum_position, "maximumWeightError": maximum_weight,
                  "sourceVertices": len(points), "nativeVertices": sum(part["vertices"] for part in native_parts)}


def export(root, capture, contract_path, profile_path, receipt_path, source_profile):
    profile = json.loads(source_profile.read_text())
    performer, piano = profile["performer"], profile["piano"]
    rig_reference, calibration = performer.get("rig"), performer.get("calibration")
    require(rig_reference is not None or calibration is not None, "native binding needs rig or calibration")
    references = [performer["model"], piano["model"], piano["geometry"]]
    references.extend(reference for reference in (rig_reference, calibration) if reference is not None)
    for reference in references:
        require(sha(root / reference["file"]) == reference["sha256"], "source profile identity mismatch")
    raw = json.loads(capture.read_text())
    require(raw["version"] == 2 and raw["performerSHA256"] == performer["model"]["sha256"], "capture belongs to another performer")
    require(len(raw["models"]) == 1, "expected one native skinned model")
    model = raw["models"][0]
    decode_native_buffers(model)
    source = Usd.Stage.Open(str(root / performer["model"]["file"]))
    skeletons = [UsdSkel.Skeleton(prim) for prim in source.Traverse() if prim.IsA(UsdSkel.Skeleton)]
    require(len(skeletons) == 1, "source has no unique skeleton")
    source_paths, poses, skeleton_receipt = compare_skeleton(skeletons[0], model)
    native_paths = [joint["path"] for joint in model["skeleton"]]
    native_parents = {joint["path"]: (native_paths[joint["parent"]] if joint["parent"] is not None else None) for joint in model["skeleton"]}
    anatomical, geometry = {}, {}
    if rig_reference is not None:
        rig = json.loads((root / rig_reference["file"]).read_text())
        require(rig["version"] == 1 and rig["modelSHA256"] == performer["model"]["sha256"], "rig identity mismatch")
        for side in ("left", "right"):
            chain = rig[side]
            require(len(chain["arm"]) == 3 and len(chain["digits"]) == 5, "invalid anatomical chain")
            for names in [chain["arm"]] + [[chain["arm"][-1]] + digit for digit in chain["digits"]]:
                require(all(name in native_parents for name in names), "rig contains an unknown joint")
                for parent, child in zip(names, names[1:]):
                    if native_parents[child] != parent:
                        require(child not in anatomical or anatomical[child] == parent, "conflicting anatomical parent")
                        anatomical[child] = parent
        geometry = rig.get("geometry", {})
    require(len({path.split("/")[-1] for path in native_paths}) == len(native_paths), "binding short names are ambiguous")
    # Discrete geometric attachments; native path and inverse binding remain immutable.
    byShort = {p.rsplit("/", 1)[-1]: p for p in native_paths}
    attach = geometry.get("bridges", {})
    require(all(k in byShort and v in byShort for k, v in attach.items()), "unknown geometry attachment")
    explicit = {byShort[k]: byShort[v] for k,v in attach.items()}
    nativeRoot, = [p for p,b in native_parents.items() if b is None]
    inferred = {}
    if "headAnchor" in geometry or "headExclusivePartIDs" in geometry:
        head = byShort.get(geometry.get("headAnchor"))
        heads = set(geometry.get("headExclusivePartIDs", []))
        require(head in native_parents and native_parents[head] == nativeRoot, "invalid head anchor")
        require(heads and heads <= {p["modelID"] for p in model["parts"]}, "unknown head surface scope")
        families = [None] * len(native_paths)
        for i, path in enumerate(native_paths):
            parent = model["skeleton"][i]["parent"]
            if parent is not None:
                require(parent < i, "import is not parent-before-child")
                families[i] = path if native_paths[parent] == nativeRoot else families[parent]
        uses = {}
        for part in model["parts"]:
            for index in {index for index, weight in part["buffers"]["influences"] if weight > 0}:
                uses.setdefault(families[index], set()).add(part["modelID"])
        inferred = {branch: head for branch, members in uses.items()
                    if branch is not None and branch != head and members <= heads}
    require(set(explicit).isdisjoint(inferred), "multiple geometry sources for one child")
    for child,parent in (explicit | inferred).items():
        require(child != nativeRoot and child != parent and native_parents[child] != parent
                and child not in anatomical, "conflicting geometry attachment")
        anatomical[child] = parent
    # A dependency cycle across either the native or semantic parent mixes is invalid.
    ready = set()
    while len(ready) < len(native_paths):
        length = len(ready)
        for p in native_paths:
            if all(q is None or q in ready for q in [native_parents[p],anatomical.get(p)]):
                ready.add(p)
        require(len(ready) > length, "cycle in native/geometry hierarchy")
    joints = []
    for path in native_paths:
        value = dict(poses[path])
        value.pop("path")
        value.update(name=path.split("/")[-1], parent=native_parents[path].split("/")[-1] if native_parents[path] else None)
        if path in anatomical:
            value["anatomicalParent"] = anatomical[path].split("/")[-1]
        joints.append(value)
    identity = [1 if row == column else 0 for column in range(4) for row in range(4)]
    source_model_transform = usd_rows(UsdGeom.XformCache().GetLocalToWorldTransform(skeletons[0].GetPrim()))
    model_transform_error = max(abs(a-b) for a,b in zip(source_model_transform, model["modelToAsset"]))
    require(model_transform_error <= 0.000001 and all(instance["transform"] == identity for instance in model["instances"]),
            "native model/instance transforms differ from the source")
    skeleton_receipt["maximumModelToAssetCoefficientError"] = model_transform_error
    prims = list(source.Traverse())
    meshes = [(index, prim) for index, prim in enumerate(prims) if prim.IsA(UsdGeom.Mesh)]
    bindings, mesh_receipts = [], []
    for mesh_index, (node_index, prim) in enumerate(meshes):
        parts = [part for part in model["parts"] if part["modelID"] == prim.GetName()]
        require(parts, "source mesh is missing from native capture")
        rows, comparison = compare_mesh(UsdGeom.Mesh(prim), parts, source_paths, native_paths)
        mesh_receipts.append({"source": str(prim.GetPath()), **comparison})
        for part, primitive, label in rows:
            bindings.append(dict(name=str(prim.GetPath()) + "/" + label,
                native=dict(modelID=part["modelID"], partID=part["partID"]),
                source=dict(nodeIndex=node_index, meshIndex=mesh_index, primitiveIndex=primitive),
                vertices=part["vertices"], triangles=part["triangles"], morphChannels=[]))
    require(len(bindings) == len(model["parts"]), "native part is missing source proof")
    captured_model = {key: value for key, value in model.items() if key not in ("skeleton", "pose", "instances")}
    captured_model["parts"] = [{key: value for key, value in part.items() if key != "buffers"} for part in model["parts"]]
    contract = dict(version=3, performerSHA256=performer["model"]["sha256"], performerSourceSha256=performer["sourceSHA256"],
        rigSourceSha256=rig_reference["sha256"] if rig_reference is not None else None,
        pianoSHA256=piano["model"]["sha256"], pianoSourceSha256=piano["sourceSHA256"],
        geometrySHA256=piano["geometry"]["sha256"], units="metres", upAxis="Y", pianistDirection="+Z",
        sourceMeshes=bindings, sourceJoints=joints, models=[captured_model])
    require(not contract_path.exists() and not profile_path.exists() and not receipt_path.exists(), "output exists; retain prior evidence and choose a new output")
    relative = str(contract_path.resolve().relative_to(root.resolve()))
    for destination in (contract_path, profile_path, receipt_path):
        destination.parent.mkdir(parents=True, exist_ok=True)
    contract_path.write_text(json.dumps(contract, ensure_ascii=False, separators=(",", ":")) + "\n")
    profile["scope"] = "localResearch"
    profile["performer"]["binding"] = "verifiedNativeBinding"
    profile["performer"]["nativeImportContract"] = dict(file=relative, sha256=sha(contract_path))
    profile_path.write_text(json.dumps(profile, ensure_ascii=False, indent=2) + "\n")
    receipt = dict(performerSHA256=performer["model"]["sha256"], rigSHA256=contract["rigSourceSha256"],
        captureSHA256=sha(capture), contractSHA256=sha(contract_path), sourceNativeSkeleton=skeleton_receipt,
        anatomicalCompensationJoints=anatomical, meshes=mesh_receipts,
        limitations=["No motion, continuous contact, GPU vertex readback, musical or visual acceptance is implied.",
                     "The native buffer hashes retain original indices and every weight slot; source topology comparison only merges identical source material vertices at UV/normal seams."])
    receipt_path.write_text(json.dumps(receipt, ensure_ascii=False, indent=2) + "\n")
    print(json.dumps({"contract": str(contract_path), "sha256": sha(contract_path), "joints": len(joints),
                      "parts": len(bindings), "compensationJoints": len(anatomical)}, ensure_ascii=False))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--source-root", type=Path, required=True)
    parser.add_argument("--source-profile", type=Path, required=True)
    parser.add_argument("--native-capture", type=Path, required=True)
    parser.add_argument("--output-contract", type=Path, required=True)
    parser.add_argument("--output-profile", type=Path, required=True)
    parser.add_argument("--receipt", type=Path, required=True)
    args = parser.parse_args()
    export(args.source_root, args.native_capture, args.output_contract, args.output_profile, args.receipt,
           args.source_profile)
