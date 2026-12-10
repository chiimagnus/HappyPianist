"""Refine a reviewed actor's face while freezing its hand, limb and shoe inputs.

Run with Blender already opening the reviewed performer.blend. The source eye
origin is recovered from corresponding CC0 vertices, not a mean or sphere fit.
The output is always an isolated candidate and requires expression review.
"""
import argparse
import hashlib
import importlib.util
import json
import math
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector
from mathutils.bvhtree import BVHTree


def module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    value = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(value)
    return value


def tree(obj):
    obj.data.calc_loop_triangles()
    return BVHTree.FromPolygons([obj.matrix_world @ v.co for v in obj.data.vertices],
        [tuple(t.vertices) for t in obj.data.loop_triangles], all_triangles=True)


def aperture(body_tree, eye_tree, frame):
    direction = frame.to_3x3() @ Vector((0, -1, 0))
    result = []
    for x in np.linspace(-.022, .022, 89):
        visible = []
        for z in np.linspace(-.015, .015, 301):
            origin = frame @ Vector((x, .065, z))
            globe = eye_tree.ray_cast(origin, direction, .12)
            skin = body_tree.ray_cast(origin, direction, .12)
            visible.append(globe[0] is not None and (skin[0] is None or globe[3] < skin[3] - .000005))
        indices = np.flatnonzero(visible)
        if not len(indices):
            continue
        segments = np.split(indices, np.flatnonzero(np.diff(indices) > 1) + 1)
        segment = max(segments, key=len)
        if len(segment) > 1:
            result.append((float(x), -.015 + segment[0] * .0001, -.015 + segment[-1] * .0001))
    if len(result) < 10:
        raise RuntimeError("The actual eye aperture could not be resolved")
    return np.asarray(result)


def polar_aperture(body_tree, eye_tree, frame):
    """Resolve the socket opening along radial rays about the real eye pivot."""
    angles = np.linspace(-.9, .9, 361)
    result = []
    for x in np.linspace(-.022, .022, 89):
        visible = []
        for angle in angles:
            direction = frame.to_3x3() @ Vector((0, -math.cos(angle), -math.sin(angle)))
            origin = frame @ Vector((x, .065*math.cos(angle), .065*math.sin(angle)))
            eye = eye_tree.ray_cast(origin, direction, .12)
            skin = body_tree.ray_cast(origin, direction, .12)
            visible.append(eye[0] is not None and (skin[0] is None or eye[3] < skin[3]-.000005))
        indices = np.flatnonzero(visible)
        if len(indices) > 2:
            segments = np.split(indices, np.flatnonzero(np.diff(indices)>1)+1)
            segment = max(segments, key=len)
            result.append((x, angles[segment[0]], angles[segment[-1]]))
    if len(result) < 10:
        raise RuntimeError("The radial eye aperture could not be resolved")
    return np.asarray(result)


def refine_lids(body, eyes, rig):
    """Use the actual eye/head occlusion contour for a small rim and crease."""
    body_tree = tree(body)
    basis = body.data.shape_keys.key_blocks["Basis"]
    original = np.array([tuple(v.co) for v in basis.data])
    records = {}
    for eye in eyes:
        side = eye.name[-1]
        frame = rig.matrix_world @ rig.data.bones["eye_" + side].matrix_local
        inverse = frame.inverted()
        globe = tree(eye)
        curve = aperture(body_tree, globe, frame)
        direction = frame.to_3x3() @ Vector((0, -1, 0))
        points = np.array([tuple(inverse @ Vector(p)) for p in original])
        deltas = np.zeros_like(points)
        rim_strength = np.zeros(len(points))
        def surface_y(x, z):
            hit = globe.ray_cast(frame @ Vector((x, .065, z)), direction, .12)
            return .065 - hit[3] if hit[0] is not None else None
        for i, (x, y, z) in enumerate(points):
            if x < curve[0, 0] - .002 or x > curve[-1, 0] + .002:
                continue
            low, high = np.interp(x, curve[:, 0], curve[:, 1]), np.interp(x, curve[:, 0], curve[:, 2])
            gap = high - low
            if gap < .0001:
                continue
            outer = min(1, max(0, (x - curve[0, 0] + .002) / .003),
                        max(0, (curve[-1, 0] + .002 - x) / .003))
            upper = z >= (low + high) * .5
            d = z - high if upper else low - z
            surface = surface_y(x, z)
            if d < -.001 or d > .010 or surface is None or y < surface - .0015 or y > surface + .012:
                continue
            rim = math.exp(-.5 * ((d - .00065) / .00105) ** 2)
            if upper:
                offset = .00080 * rim + .00035 * math.exp(-.5 * ((d - .0021) / .0023) ** 2)
                offset -= .00060 * math.exp(-.5 * ((d - .0046) / .0011) ** 2)
            else:
                offset = .00065 * rim - .00018 * math.exp(-.5 * ((d - .0030) / .0012) ** 2)
            target_y = y + offset * outer
            if -.0003 < d < .0018 and y >= surface - .0006:
                target_y = max(target_y, surface + .00018 * outer)
            deltas[i, 1] = target_y - y
            rim_strength[i] = rim * outer
        rotation = frame.to_3x3()
        for key in body.data.shape_keys.key_blocks:
            for i in np.flatnonzero(np.linalg.norm(deltas, axis=1) > 0):
                key.data[int(i)].co += rotation @ Vector(deltas[i])
        # Move the orbital skin around its actual eye axis. A monotone angular
        # map preserves the ordering of the socket lining and outer eyelid;
        # straight vertical compression folded those surfaces through each other.
        body.data.calc_loop_triangles()
        refined_tree = BVHTree.FromPolygons([v.co for v in basis.data],
            [tuple(t.vertices) for t in body.data.loop_triangles], all_triangles=True)
        polar = polar_aperture(refined_tree, globe, frame)
        blink = body.data.shape_keys.key_blocks["blink_" + side]
        for i, neutral in enumerate(basis.data):
            blink.data[i].co = neutral.co
            x, y, z = inverse @ neutral.co
            if not polar[0,0]-.003 < x < polar[-1,0]+.003:
                continue
            low = float(np.interp(x, polar[:,0], polar[:,1]))
            high = float(np.interp(x, polar[:,0], polar[:,2]))
            angle = math.atan2(z,y)
            if not low-.45 < angle < high+.50:
                continue
            slit = low+.22*(high-low)
            half_gap = .00005
            if angle > high:
                target = angle-(high-slit-half_gap)*(1-smoothstep(0,.50,angle-high))
            elif angle < low:
                target = angle+(slit-low-half_gap)*(1-smoothstep(0,.45,low-angle))
            else:
                target = slit-half_gap+2*half_gap*(angle-low)/(high-low)
            amount = smoothstep(polar[0,0]-.003,polar[0,0],x)
            amount *= 1-smoothstep(polar[-1,0],polar[-1,0]+.003,x)
            target = angle+(target-angle)*amount
            radius = math.hypot(y,z)
            envelope = smoothstep(low-.45,low,angle)*(1-smoothstep(high,high+.50,angle))
            envelope *= 1-smoothstep(.022,.032,radius)
            closed_radius = radius+.0006*amount*envelope
            blink.data[i].co = neutral.co + rotation @ Vector((0,
                closed_radius*math.cos(target)-y, closed_radius*math.sin(target)-z))
        layer = body.data.color_attributes.get("Tint")
        if layer:
            for i in np.flatnonzero(rim_strength > .01):
                tint = np.array(layer.data[int(i)].color[:3])
                amount = float(rim_strength[i]) * .20
                layer.data[int(i)].color = (*(tint * (1 - amount) + np.array((.30, .135, .115)) * amount), 1)
        records[side] = {"apertureXZ": curve.tolist(), "polarAperture": polar.tolist(),
            "closureGapRadians": .0001, "authoredRadialClearanceM": .0006, "modifiedVertices": int(np.count_nonzero(np.linalg.norm(deltas, axis=1))),
            "maximumNeutralDisplacementM": float(np.max(np.linalg.norm(deltas, axis=1))),
            "method": "Actual radial eye/head occlusion, monotone angular closure about the original eye pivot, preserved radial skin layering"}
    body.data.update()
    body["eyelidRefinement"] = json.dumps(records)
    return records


def smoothstep(a, b, x):
    t = max(0., min(1., (x - a) / (b - a)))
    return t * t * (3 - 2 * t)


def scalp_density(point):
    x, y, z = point
    front = smoothstep(.025, .11, y)
    temple = smoothstep(.035, .075, abs(x))
    line = 1.637 + .091 * front + .009 * temple * front
    density = smoothstep(line - .002, line + .008, z)
    side = smoothstep(.060, .080, abs(x))
    back = 1 - smoothstep(-.045, .010, y)
    fade = smoothstep(1.666-.025*back, 1.729-.012*back, z)
    density *= 1 - max(side, .95*back) * (1 - fade)
    # A narrow taper in front of the actual ear, with an ear-clear side fade.
    sideburn = smoothstep(.061, .077, abs(x)) * smoothstep(1.652, 1.680, z)
    sideburn *= 1 - smoothstep(1.708, 1.731, z)
    sideburn *= math.exp(-.5 * ((y - .066) / .009) ** 2)
    density = max(density, sideburn * .82)
    ear = smoothstep(.088, .100, abs(x)) * (1 - smoothstep(1.698, 1.722, z))
    ear *= smoothstep(-.050, -.026, y) * (1-smoothstep(.037, .060, y))
    density *= 1 - ear
    # The part is expressed by actual opposing guide directions. A density
    # color subtraction here made an artificial pale line in the first sample.
    return max(0, min(1., density))


def make_hair(source, body, head_transform):
    rng = np.random.default_rng(78249)
    inverse = head_transform.inverted()
    rotation = head_transform.to_3x3()
    body.data.calc_loop_triangles()
    triangles = list(body.data.loop_triangles)
    candidates, areas = [], []
    for tri in triangles:
        center = sum((body.data.vertices[i].co for i in tri.vertices), Vector()) / 3
        density = scalp_density(inverse @ center)
        if density > .005:
            candidates.append(tri)
            areas.append(tri.area)
    probabilities = np.asarray(areas) / sum(areas)
    surface = tree(body)
    vertices, faces = [], []
    lengths = []
    for index in rng.choice(len(candidates), size=6000, p=probabilities):
        tri = candidates[int(index)]
        uv = rng.uniform(0, 1, 2)
        if uv.sum() > 1:
            uv = 1 - uv
        weights = (1 - uv.sum(), uv[0], uv[1])
        point = sum((body.data.vertices[i].co * w for i, w in zip(tri.vertices, weights)), Vector())
        normal = sum((body.data.vertices[i].normal * w for i, w in zip(tri.vertices, weights)), Vector()).normalized()
        co = inverse @ point
        density = scalp_density(co)
        if rng.uniform() > density:
            continue
        top = smoothstep(1.710, 1.754, co.z) * (1 - smoothstep(.062, .087, abs(co.x)))
        part_x = .025 - .10 * (co.y - .02)
        lateral = -1 if co.x < part_x else 1
        top_flow = Vector((lateral * .82, -.55, .03))
        if co.y < -.014:
            crown = Vector((co.x + .014, co.y + .028, 0))
            top_flow = Vector((-crown.y - .01, crown.x - .055, 0)).normalized()
        side_flow = Vector((lateral * .06, -.24, -.95))
        flow = rotation @ side_flow.lerp(top_flow, top)
        tangent = flow - normal * flow.dot(normal)
        if tangent.length < .001:
            tangent = normal.cross(rotation @ Vector((1, 0, 0)))
        tangent.normalize()
        lateral_axis = normal.cross(tangent).normalized()
        tangent = (tangent + lateral_axis * float(rng.uniform(-.13, .13))).normalized()
        length = float(rng.uniform(.0015, .0031)) * (1 - top) + float(rng.uniform(.005, .0105)) * top
        length *= .55 + .45 * density
        height = (.00016 + .00210 * top) * float(rng.uniform(.75, 1.15))
        points = [point - normal * .00006]
        normals = [normal]
        for fraction, lift in ((.52, height), (1., height * .40)):
            nearest = surface.find_nearest(point + tangent * length * fraction)
            if nearest[0] is None:
                raise RuntimeError("Hair guide left the real cranial surface")
            points.append(nearest[0] + nearest[1] * lift)
            normals.append(nearest[1])
        radius = float(rng.uniform(.000075, .00012)) * (1 - top) + float(rng.uniform(.00013, .00022)) * top
        source.tapered_strand(vertices, faces, points, normals, radius)
        lengths.append(length)
    hairmat = source.material("Directional matte chestnut short hair", (.009, .006, .0045), .82)
    shader = next(n for n in hairmat.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    shader.inputs["Specular IOR Level"].default_value = .18
    hair = source.make_mesh("Performer_Hair", vertices, faces, hairmat)
    source.rigid_bind(hair, "head")
    hair["hairGuideContract"] = json.dumps({"source": "Actual cranial triangles", "seed": 78249,
        "regions": ["side fade", "tapered sideburns", "offset part", "side sweep", "crown turn"],
        "strands": len(lengths), "lengthRangeM": [min(lengths), max(lengths)], "geometry": "Three-point tapered fibers; no scalp cap"})
    return hair


def refine_lip_tint(body, head_transform, source):
    inverse = head_transform.inverted()
    points = np.array([tuple(inverse @ v.co) for v in body.data.vertices])
    body.data.calc_loop_triangles()
    frontal = BVHTree.FromPolygons(points.tolist(), [tuple(t.vertices) for t in body.data.loop_triangles], all_triangles=True)
    profiles = []
    for x in np.linspace(-.028, .028, 57):
        samples = []
        for z in np.linspace(1.595, 1.624, 117):
            hit = frontal.ray_cast(Vector((x,.30,z)), Vector((0,-1,0)), .30)
            if hit[0] is not None:
                samples.append((z,hit[0].y))
        trough = min((v for v in samples if 1.607 <= v[0] <= 1.612), key=lambda v:v[1])
        lower = max((v for v in samples if trough[0]-.010 <= v[0] < trough[0]-.0005), key=lambda v:v[1])
        upper = max((v for v in samples if trough[0]+.0005 < v[0] <= trough[0]+.0095), key=lambda v:v[1])
        profiles.append((x,trough[0],lower[0],upper[0]))
    profiles = np.asarray(profiles)
    layer = body.data.color_attributes["Tint"]
    nose = max((p for p in points if abs(p[0])<.02 and 1.63<p[2]<1.70), key=lambda p:p[1])
    for index, (x,y,z) in enumerate(points):
        color = np.array(layer.data[index].color[:3])
        if abs(x)<.028 and y>.115 and 1.591<z<1.629:
            slit = np.interp(x, profiles[:,0], profiles[:,1])
            lower = np.interp(x, profiles[:,0], profiles[:,2])
            upper = np.interp(x, profiles[:,0], profiles[:,3])
            width = 1-smoothstep(.018,.027,abs(x))
            upper_mask = math.exp(-.5*((z-upper)/.00225)**2)*width*.82
            lower_mask = math.exp(-.5*((z-lower)/.0028)**2)*width*.76
            crease = math.exp(-.5*((z-slit)/.00065)**2)*width*.16
            color = color*(1-upper_mask)+np.array((.31,.125,.115))*upper_mask
            color = color*(1-lower_mask)+np.array((.39,.185,.165))*lower_mask
            color = color*(1-crease)+np.array((.24,.085,.075))*crease
        alar = sum(math.exp(-.5*((x-sign*.014)/.006)**2-.5*((y-(nose[1]-.010))/.012)**2
                           -.5*((z-(nose[2]-.006))/.005)**2) for sign in (-1,1))
        color += np.array((.012,-.014,-.008))*alar
        layer.data[index].color = (*np.clip(color,0,1),1)
    body["lipLandmarks"] = json.dumps({"source":"Actual frontal head intersections",
        "profiles":profiles.tolist(),"nose":nose.tolist(),"kind":"Authored subdued pigmentation, not measured skin color"})
    return {"profileCount":len(profiles),"centerSlitLowerUpperZ":profiles[len(profiles)//2,1:].tolist(),
            "nose":nose.tolist()}


def validate_source_binding(source, body):
    """A seated bake can retain damaged geometry; require a clean source rebuild."""
    contract = body.get("bodyWeightContract")
    if contract != "Cleared source deform layer; anatomical neck transition v2":
        raise RuntimeError("Rebuild performer.py from the original CC0 source before refining this face")
    source.ensure_weights(body)
    names = {group.index: group.name for group in body.vertex_groups}
    if any(names.get(g.group) not in {"neck", "head"} and g.weight > 1e-7
           for vertex in body.data.vertices for g in vertex.groups):
        raise RuntimeError("Facial skin contains an unrelated body influence")
    return {"method": contract, "faceVertices": len(body.data.vertices),
        "sourceWeightsPreserved": True, "boneFramesChanged": False}


def mechanical_payload(asset, metadata, reader):
    doc = asset[0]
    nodes = {node.get("name"): node for node in doc["nodes"]}
    allowed_visual = {"Performer_Skin", "Performer_Hair", "Performer_Brow_l", "Performer_Brow_r"}
    payload = {"meshes": {}, "frames": {}, "parents": reader.parents(doc),
               "handMetadata": metadata["hands"], "footMetadata": metadata["feet"],
               "boneMetadata": {n:v for n,v in metadata["bones"].items() if n not in {"eye_l", "eye_r"}}}
    for name, node in nodes.items():
        if name not in {"eye_l", "eye_r"}:
            payload["frames"][name] = {key:node.get(key) for key in reader.TRANSFORMS}
        if "mesh" not in node or name in allowed_visual:
            continue
        entries = []
        for primitive in doc["meshes"][node["mesh"]]["primitives"]:
            attributes = {}
            for name_, index in {"indices":primitive["indices"], **primitive["attributes"]}.items():
                schema = {k:doc["accessors"][index].get(k) for k in ("componentType", "type", "count", "normalized")}
                attributes[name_] = {"schema":schema, "sha256":hashlib.sha256(reader.accessor(asset,index)[0]).hexdigest()}
            entries.append(attributes)
        skin = doc["skins"][node["skin"]]
        inverse = {doc["nodes"][joint]["name"]:row for joint,row in
                   zip(skin["joints"],reader.accessor(asset,skin["inverseBindMatrices"])[1])
                   if doc["nodes"][joint]["name"] not in {"eye_l", "eye_r"}}
        payload["meshes"][name] = {"primitives":entries, "inverseBind":inverse,
            "jointOrder":[doc["nodes"][i]["name"] for i in skin["joints"]]}
    return payload


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, default=Path("/tmp/happypianist-blender-assets/human_base_meshes_bundle.blend"))
    parser.add_argument("--output-dir", type=Path, required=True)
    parser.add_argument("--eye-pivots-only", action="store_true")
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    reference = Path(bpy.data.filepath).resolve().parent
    output = args.output_dir.resolve()
    if output == reference:
        raise RuntimeError("Face changes must be written to an isolated candidate")
    output.mkdir(parents=True, exist_ok=True)
    source = module("performer_source", Path(__file__).with_name("performer.py"))
    reader = module("performer_glb", Path(__file__).with_name("verify-performer-mechanics.py"))
    reference_asset = reader.load_glb(reference/"performer.glb")
    identity_presence = ["_R1_AUTHOR_VERTEX" in primitive["attributes"]
        for mesh in reference_asset[0]["meshes"] for primitive in mesh["primitives"]]
    if any(identity_presence) and not all(identity_presence):
        raise RuntimeError("Incomplete reference author vertex identities")
    has_author_ids = bool(identity_presence) and all(identity_presence)
    rig = bpy.data.objects["PerformerRig"]
    body = bpy.data.objects["Performer_Skin"]
    eyes = [bpy.data.objects["Performer_Eye_"+side] for side in ("l","r")]
    source.RIG = rig
    pivots = source.source_eye_pivots(args.source, eyes)
    fixed_frames = {bone.name:bone.matrix_local.copy() for bone in rig.data.bones if not bone.name.startswith("eye_")}
    fixed_lengths = {bone.name:bone.length for bone in rig.data.bones if not bone.name.startswith("eye_")}
    eye_surface = {eye.name:[v.co.copy() for v in eye.data.vertices] for eye in eyes}
    source.active(rig)
    bpy.ops.object.mode_set(mode="EDIT")
    for side, item in pivots.items():
        bone = rig.data.edit_bones["eye_"+side]
        offset = Vector(item["originBlender"]) - bone.head
        bone.head += offset
        bone.tail += offset
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.context.view_layer.update()
    for eye in eyes:
        eye["rotationPivotEvidence"] = json.dumps(pivots[eye.name[-1]])
        assert all(v.co == old for v,old in zip(eye.data.vertices,eye_surface[eye.name]))
    for name, frame in fixed_frames.items():
        assert rig.data.bones[name].matrix_local == frame and rig.data.bones[name].length == fixed_lengths[name]
    lids = None
    binding = None
    if not args.eye_pivots_only:
        head_transform = Matrix(pivots["l"]["sourceToBlenderMatrix"]) @ Matrix(pivots["l"]["sourceToCanonicalBodyMatrix"]).inverted()
        source.HEAD_XFORM = head_transform
        binding = validate_source_binding(source, body)
        source.scalp_density = scalp_density
        source.tint_face(body)
        refine_lip_tint(body, head_transform, source)
        lids = refine_lids(body, eyes, rig)
        old_hair = bpy.data.objects["Performer_Hair"]
        old_data = old_hair.data
        bpy.data.objects.remove(old_hair, do_unlink=True)
        if old_data.users == 0:
            bpy.data.meshes.remove(old_data)
        make_hair(source, body, head_transform)
    objects = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    if has_author_ids:
        source.stamp_author_vertex_ids(objects)
    if not args.eye_pivots_only:
        for obj in objects:
            source.ensure_weights(obj)
    source.active(rig)
    for obj in objects:
        obj.select_set(True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(output/"performer.blend"))
    glb = output/"performer.glb"
    bpy.ops.export_scene.gltf(filepath=str(glb),export_format="GLB",use_selection=True,
        export_yup=True,export_apply=False,export_animations=False,export_tangents=False,
        export_extras=True,export_attributes=has_author_ids,export_morph=True,export_skins=True)
    old_meta = json.loads((reference/"performer-rig.json").read_text())
    metadata = json.loads(json.dumps(old_meta))
    if has_author_ids:
        metadata["authorVertexAttribute"] = "_R1_AUTHOR_VERTEX"
    asset = reader.load_glb(glb)
    matrices, parents = source.gltf_world_matrices(asset[0])
    names = {node.get("name"):i for i,node in enumerate(asset[0]["nodes"])}
    for side in ("l","r"):
        name = "eye_"+side
        bone = rig.data.bones[name]
        world = matrices[names[name]]
        metadata["bones"][name] = {"headWorld":list(world.translation),
            "tailWorld":[bone.tail_local.x,bone.tail_local.z,-bone.tail_local.y],
            "restWorldMatrix":[round(world[r][c],9) for c in range(4) for r in range(4)],"parent":"head"}
    metadata["expressions"]["eyePivotSource"] = pivots
    metadata["stats"] = {"meshObjects":len(objects),"vertices":sum(len(o.data.vertices) for o in objects),
        "triangles":sum(sum(len(p.vertices)-2 for p in o.data.polygons) for o in objects),"glbBytes":glb.stat().st_size}
    metadata["facialRevision"] = {"referenceSha256":hashlib.sha256((reference/"performer.glb").read_bytes()).hexdigest(),
        "eyePivots":"Original CC0 object origins, mapped by corresponding vertices; neutral eye surfaces preserved",
        "eyelids":lids,"skinBinding":binding,"hair":None if args.eye_pivots_only else json.loads(bpy.data.objects["Performer_Hair"]["hairGuideContract"]),
        "validationScope":"Protected mechanical read-back only; expression, eye contact, and rendered appearance require separate checks"}
    before = mechanical_payload(reference_asset, old_meta, reader)
    after = mechanical_payload(asset, metadata, reader)
    if before != after:
        raise RuntimeError("A protected hand, limb, shoe, non-eye frame, or neutral eye surface changed")
    digest = hashlib.sha256(json.dumps(before,sort_keys=True,separators=(",",":")).encode()).hexdigest()
    metadata["facialRevision"]["protectedMechanicalSha256"] = digest
    (output/"performer-rig.json").write_text(json.dumps(metadata,indent=2)+"\n")
    proof = {"referenceSha256":metadata["facialRevision"]["referenceSha256"],
        "candidateSha256":hashlib.sha256(glb.read_bytes()).hexdigest(),
        "protectedMechanicalSha256":digest,"protectedInputsIdentical":True,
        "exemptedBones":["eye_l","eye_r"],"pivots":pivots,"neutralEyeSurfaceIdentical":True,
        "scope":"All protected attributes/indices including complete garments and collar, joint order, non-eye inverse-bind, all other node frames/parents, hand/foot metadata; only face/hair/brow appearance and the calibrated eye pivots may differ",
        "protectedAccessors":{name:{"primitives":item["primitives"],"jointOrder":item["jointOrder"],
            "nonEyeInverseBindSha256":hashlib.sha256(json.dumps(item["inverseBind"],sort_keys=True).encode()).hexdigest()}
            for name,item in before["meshes"].items()},
        "unchangedNodeFrames":before["frames"],"unchangedParents":before["parents"]}
    (output/"facial-mechanical-identity.json").write_text(json.dumps(proof,indent=2)+"\n")
    print("FACE_REVISION "+json.dumps({"sha256":proof["candidateSha256"],"protectedMechanicalSha256":digest,
        "stats":metadata["stats"],"eyelids":None if lids is None else {side:{key:value for key,value in item.items() if key not in {"apertureXZ", "polarAperture"}} for side,item in lids.items()}}),flush=True)


if __name__ == "__main__":
    main()
