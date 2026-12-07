#!/usr/bin/env python3
"""Rebuild the R1 performer from Blender Foundation CC0 anatomy.
Blender 5.1+: blender -b --python performer.py -- --source /path/to/bundle.blend
All generated coordinates are metres; glTF is Y-up and faces -Z.
"""
from __future__ import annotations

import argparse
import hashlib
import heapq
import importlib.util
import json
import math
from pathlib import Path
import struct
import sys

import bmesh
import bpy
import numpy as np
from mathutils import Matrix, Quaternion, Vector
from mathutils.bvhtree import BVHTree

SOURCE_URL = "https://download.blender.org/demo/bundles/bundles-3.6/human-base-meshes-bundle-v1.0.0.zip"
SOURCE_SHA256 = "46a912c0524072ac3b78c35d5d2471df7b8df102394a050ca8cd7184e3393648"
ROOT = Path(__file__).resolve().parents[2]
OUT = ROOT / "public/assets/r1"
# XY landmarks measured on the actual CC0 finger tubes, not the native demo rig.
# Z is fitted between two real skin intersections when each hand is built.
FINGERS = {
    "thumb": [(-.017,.012,0),(-.035,.034,0),(-.0465,.054,0),(-.055,.069,0)],
    "index": [(-.020,.052,0),(-.026,.081,0),(-.031,.103,0),(-.034,.119,0)],
    "middle": [(-.003,.055,0),(-.008,.086,0),(-.0105,.111,0),(-.012,.128,0)],
    "ring": [(.013,.053,0),(.009,.082,0),(.0095,.102,0),(.008,.118,0)],
    "little": [(.022,.048,0),(.026,.073,0),(.031,.092,0),(.0325,.104,0)],
}
# Match the real wrist-to-fingertip length of the same CC0 adult male body.
# Coordinates below remain in the former .64 authoring frame for auditability.
HAND_CALIBRATION_RECORD = json.loads(Path(__file__).with_name("hand-calibration.json").read_text())
if HAND_CALIBRATION_RECORD["source"]["zipSha256"] != SOURCE_SHA256:
    raise RuntimeError("Hand calibration belongs to a different source archive")
HAND_CALIBRATION = HAND_CALIBRATION_RECORD["calibration"]
HAND_SCALE = HAND_CALIBRATION["sourceScale"]
HAND_LEGACY_SCALE = HAND_CALIBRATION["legacySourceScale"]
HAND_WRIST_CENTER = tuple(HAND_CALIBRATION["legacyWristCenter"])
HAND_FITS = {}
CALIBRATED_HAND_TEMPLATE = None
SOURCE_CALIBRATION = None
CUFF_FITS = {}
SKIN = None
NAIL = None
RIG = None
HEAD_XFORM = Matrix.Identity(4)


def active(obj):
    bpy.ops.object.select_all(action="DESELECT")
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj


def material(name, color, roughness=.5, metallic=0):
    mat = bpy.data.materials.new(name)
    mat.diffuse_color = (*color, 1)
    mat.use_nodes = True
    mat.node_tree.nodes.clear()
    p = mat.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
    output = mat.node_tree.nodes.new("ShaderNodeOutputMaterial")
    mat.node_tree.links.new(p.outputs["BSDF"], output.inputs["Surface"])
    p.inputs["Base Color"].default_value = (*color,1)
    p.inputs["Roughness"].default_value = roughness
    p.inputs["Metallic"].default_value = metallic
    return mat


def load_object(source, name):
    with bpy.data.libraries.load(str(source), link=False) as (src, dst):
        if name not in src.objects:
            raise RuntimeError("Source object missing: " + name)
        dst.objects = [name]
    obj = dst.objects[0]
    bpy.context.collection.objects.link(obj)
    if obj.asset_data:
        obj.asset_clear()
    obj.animation_data_clear()
    bpy.context.view_layer.update()
    return obj


def apply_modifiers(obj):
    active(obj)
    for modifier in list(obj.modifiers):
        bpy.ops.object.modifier_apply(modifier=modifier.name)


def smooth(obj):
    for face in obj.data.polygons:
        face.use_smooth = True


def remove_vertices(obj, predicate):
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    remove = [v for v in bm.verts if predicate(v.co)]
    bmesh.ops.delete(bm, geom=remove, context="VERTS")
    bm.to_mesh(obj.data)
    bm.free()
    obj.data.update()


def smooth_boundary(obj):
    bm=bmesh.new();bm.from_mesh(obj.data)
    vertices=[v for v in bm.verts if v.is_boundary]
    for _ in range(6):
        positions={}
        for v in vertices:
            neighbors=[e.other_vert(v).co for e in v.link_edges if e.is_boundary]
            if neighbors:positions[v]=(v.co+sum(neighbors,Vector())/len(neighbors))*.5
        for v,position in positions.items():v.co=position
    bm.to_mesh(obj.data);bm.free()


def noncoplanar_triangle_crossing(first,second):
    epsilon=np.finfo(np.float64).eps
    vertices=np.asarray([first,second],dtype=np.float64)
    if vertices.shape!=(2,3,3) or not np.isfinite(vertices).all():
        raise ValueError('Two finite 3D triangles required')
    origin=vertices.mean(axis=(0,1))
    scale=float(np.linalg.norm(np.ptp(vertices.reshape((-1,3)),axis=0)))
    if scale<=0:raise ValueError('Degenerate zero-size triangle pair')
    vertices=(vertices-origin)/scale
    hits=[]
    for edges,target in ((vertices[0],vertices[1]),(vertices[1],vertices[0])):
        e1=target[1]-target[0];e2=target[2]-target[0]
        normal=np.cross(e1,e2);nlength=float(np.linalg.norm(normal))
        if nlength<=64*epsilon*float(np.linalg.norm(e1)*np.linalg.norm(e2)):
            raise ValueError('Degenerate target triangle')
        # Project onto the plane with the largest signed area. This avoids
        # squaring a small Gram determinant for skinny surface triangles.
        axis=int(np.argmax(np.abs(normal)));u=(axis+1)%3;v=(axis+2)%3
        denominator=float(e1[u]*e2[v]-e1[v]*e2[u])
        for i in range(3):
            start=edges[i];delta=edges[(i+1)%3]-start
            distance=float(np.dot(start-target[0],normal));rate=float(np.dot(delta,normal))
            if abs(rate)<=64*epsilon*nlength*float(np.linalg.norm(delta)):continue
            parameter=-distance/rate
            if parameter < -128*epsilon or parameter > 1+128*epsilon:continue
            point=start+delta*parameter;offset=point-target[0]
            b=float((offset[u]*e2[v]-offset[v]*e2[u])/denominator)
            c=float((e1[u]*offset[v]-e1[v]*offset[u])/denominator)
            tolerance=256*epsilon
            if b < -tolerance or c < -tolerance or b+c > 1+tolerance:continue
            if not any(np.linalg.norm(point-old)<=256*epsilon for old in hits):hits.append(point)
    length=max((float(np.linalg.norm(a-b))*scale for a in hits for b in hits),default=0.)
    return length,[tuple(float(x) for x in point*scale+origin) for point in hits]


def garment_crossings(points, triangles):
    """Actual nonadjacent crossings; the source threshold remains 0.001 mm."""
    vertices = np.asarray(points, dtype=np.float64)
    if vertices.ndim != 2 or vertices.shape[1] != 3 or not np.isfinite(vertices).all():
        raise ValueError("Finite garment vertices required")
    center = vertices.mean(axis=0)
    original = BVHTree.FromPolygons(points, triangles, all_triangles=True)
    conditioned = BVHTree.FromPolygons(
        [Vector((point-center)*1000) for point in vertices], triangles, all_triangles=True)
    candidates = set(original.overlap(original)) | set(conditioned.overlap(conditioned))
    pairs = []; affected = set()
    for first, second in sorted(candidates):
        if first >= second:
            continue
        a, b = triangles[first], triangles[second]
        if set(a) & set(b):
            continue
        # Blender's ray/triangle helper has an absolute determinant epsilon:
        # millimetre skin triangles can be classified as parallel in metres.
        length, _ = noncoplanar_triangle_crossing(vertices[list(a)], vertices[list(b)])
        if length > 1e-6:
            pairs.append((first, second)); affected.update(a); affected.update(b)
    return pairs, affected


def subset(obj, name, predicate, mat, offset=0, smooth_iterations=0, boundary_smooth=True, limit_offset_by_clearance=False):
    copy = obj.copy()
    copy.data = obj.data.copy()
    copy.name = name
    bpy.context.collection.objects.link(copy)
    remove_vertices(copy, lambda co: not predicate(co))
    copy.data.materials.clear()
    copy.data.materials.append(mat)
    # Copy the sculpted anatomy, with a small normal expansion for cloth volume.
    if boundary_smooth:smooth_boundary(copy)
    copy.data.update()
    original=[v.co.copy() for v in copy.data.vertices]
    normals=[v.normal.copy() for v in copy.data.vertices]
    offsets=[offset]*len(normals)
    if offset>0 and limit_offset_by_clearance:
        # Opposing surfaces in the axilla cannot both expand by a fixed 6 mm.
        # Limit the local expansion against the actual unexpanded garment.
        surface=BVHTree.FromPolygons([v.co.copy() for v in copy.data.vertices],
            [list(face.vertices) for face in copy.data.polygons])
        for vertex,normal in zip(copy.data.vertices,normals):
            hit,other_normal,_,distance=surface.ray_cast(vertex.co+normal*.00001,normal,offset*3)
            if hit is not None and other_normal.dot(normal)<-.1:
                offsets[vertex.index]=min(offset,.35*(distance+.00001))
    neighbors=[set() for _ in original]
    for edge in copy.data.edges:
        a,b=edge.vertices;neighbors[a].add(b);neighbors[b].add(a)
    crossing_history=[]
    for iteration in range(17 if limit_offset_by_clearance else 1):
        for v,point,normal,amount in zip(copy.data.vertices,original,normals,offsets):
            v.co=point+normal*amount
        copy.data.update()
        if smooth_iterations:
            mod = copy.modifiers.new("Soft garment surface", "SMOOTH")
            mod.factor = .7
            mod.iterations = smooth_iterations
            active(copy)
            bpy.ops.object.modifier_apply(modifier=mod.name)
        if not limit_offset_by_clearance:break
        copy.data.calc_loop_triangles()
        triangles=[tuple(t.vertices) for t in copy.data.loop_triangles]
        pairs,affected=garment_crossings([v.co.copy() for v in copy.data.vertices],triangles)
        crossing_history.append(len(pairs))
        if not pairs:break
        surrounding=set().union(*(neighbors[i] for i in affected))-affected
        for i in affected:offsets[i]*=.5
        for i in surrounding:offsets[i]*=.75
    else:
        raise RuntimeError("Source garment offset still intersects after clearance fitting")
    if limit_offset_by_clearance:
        copy["garmentNormalOffset"]={"requestedM":offset,"minimumAppliedM":min(offsets),
            "limitedVertices":sum(value<offset for value in offsets),"crossingPairsPerIteration":crossing_history,
            "method":"Opposite-surface normal clearance followed by actual nonadjacent triangle intersection limiting; only implicated local normal offsets are reduced. Authoring constraint, not cloth physics."}
    smooth(copy)
    return copy


def bind_garment_neck(sweater):
    """Clothing must not inherit the source body's jaw-to-head weight field."""
    head=sweater.vertex_groups["head"];neck=sweater.vertex_groups["neck"]
    changed=0;maximum=0.
    for vertex in sweater.data.vertices:
        values={weight.group:weight.weight for weight in vertex.groups}
        amount=values.get(head.index,0.)
        if amount<=0:continue
        head.remove([vertex.index])
        neck.add([vertex.index],values.get(neck.index,0.)+amount,"REPLACE")
        changed+=1;maximum=max(maximum,amount)
    ensure_weights(sweater)
    sweater["garmentNeckBinding"]={"movedHeadWeightVertices":changed,"maxOriginalHeadWeight":maximum,
        "method":"Transfer only inherited head influence to the neck before seated rest baking; body skin and all limb weights remain unchanged."}


def add_bone(name, head, tail, parent=None, deform=True):
    bone = RIG.data.edit_bones.new(name)
    bone.head = head
    bone.tail = tail
    if parent:
        bone.parent = RIG.data.edit_bones[parent]
    bone.use_deform = deform
    return bone


def clear_source_weights(obj):
    # CC0 meshes can contain deform-layer indices without named vertex groups.
    # A new pelvis group at index zero must not inherit those old mask values.
    obj.vertex_groups.clear()
    bm = bmesh.new()
    bm.from_mesh(obj.data)
    layer = bm.verts.layers.deform.active
    if layer:
        for vertex in bm.verts:
            vertex[layer].clear()
    bm.to_mesh(obj.data)
    bm.free()
    if any(vertex.groups for vertex in obj.data.vertices):
        raise RuntimeError("Source deform weights were not completely cleared")


def head_weight(point):
    x, y, z = point
    front = max(0., min(1., (y + .025) / .110))
    front = front * front * (3 - 2 * front)
    full = 1.634 - .080 * front
    value = max(0., min(1., (z - (full - .045)) / .045))
    return value * value * (3 - 2 * value)


def bind_body(obj):
    clear_source_weights(obj)
    # The jaw belongs to the head; its transition to the neck follows the
    # underside of the jaw and rises toward the back of the skull.
    def ease(value):
        t=max(0,min(1,value))
        return t*t*(3-2*t)
    anchors=[(.99,"pelvis"),(1.16,"spine"),(1.365,"chest"),(1.52,"neck"),(1.63,"head")]
    groups={bone.name:obj.vertex_groups.new(name=bone.name) for bone in RIG.data.bones if bone.use_deform}
    for v in obj.data.vertices:
        x,y,z=v.co;side="r" if x>=0 else "l"
        weights={}
        if z>=1.50 and abs(x)<.165:
            head=head_weight(v.co);weights={"neck":1-head,"head":head}
        elif z<=anchors[0][0]:
            weights={"pelvis":1}
        elif z>=anchors[-1][0]:
            weights={"head":1}
        else:
            for (low,a),(high,b) in zip(anchors,anchors[1:]):
                if low<=z<=high:
                    t=ease((z-low)/(high-low));weights={a:1-t,b:t};break
        leg=ease((1.02-z)/.15)
        if leg:
            if z<.17:
                foot=ease((.17-z)/.1)
                lower={"shin_"+side:1-foot,"foot_"+side:foot}
            else:
                shin=ease((.60-z)/.16)
                lower={"thigh_"+side:1-shin,"shin_"+side:shin}
            weights={name:value*(1-leg) for name,value in weights.items()}
            for name,value in lower.items():weights[name]=weights.get(name,0)+value*leg
        arm=ease((abs(x)-.165)/.08) if z>.98 else 0
        if arm:
            forearm=ease((1.26-z)/.12)
            weights={name:value*(1-arm) for name,value in weights.items()}
            weights["upperarm_"+side]=(1-forearm)*arm
            weights["forearm_"+side]=forearm*arm
        for name,weight in weights.items():
            if weight>1e-5:groups[name].add([v.index],min(1.0,weight),"REPLACE")
    obj.parent=RIG
    mod=obj.modifiers.new("Performer deformation","ARMATURE")
    mod.object=RIG;mod.use_deform_preserve_volume=True
    ensure_weights(obj)
    obj["bodyWeightContract"] = "Cleared source deform layer; anatomical neck transition v2"


def ensure_weights(obj):
    deform = {b.name for b in RIG.data.bones if b.use_deform}
    groups = {g.index:g.name for g in obj.vertex_groups}
    totals = [sum(g.weight for g in v.groups if groups.get(g.group) in deform) for v in obj.data.vertices]
    invalid = [v.index for v, total in zip(obj.data.vertices, totals)
               if not math.isfinite(total) or abs(total - 1) > .00002
               or any(g.group not in groups or g.weight < 0 for g in v.groups)]
    if invalid:
        samples = [(index, [(groups.get(g.group, "orphan"), g.weight) for g in obj.data.vertices[index].groups]) for index in invalid[:3]]
        raise RuntimeError(f"{obj.name}: {len(invalid)} invalid skin weights; sum range {min(totals)}..{max(totals)}; samples {samples}")


def transfer_surface_weights(obj, points, triangles, weights):
    """Transfer a garment field after thickness/bevel through actual surface triangles."""
    surface = BVHTree.FromPolygons(points, triangles, all_triangles=True)
    obj.vertex_groups.clear()
    groups = {name: obj.vertex_groups.new(name=name) for name in sorted({name for row in weights for name in row})}
    maximum_distance = 0.
    for vertex in obj.data.vertices:
        hit, _, index, distance = surface.find_nearest(vertex.co)
        maximum_distance = max(maximum_distance, distance)
        ids = triangles[index]
        a, b, c = (points[i] for i in ids)
        uv = np.linalg.lstsq(np.array([b-a, c-a]).T, np.array(hit-a), rcond=None)[0]
        bary = np.clip((1-uv.sum(), uv[0], uv[1]), 0, 1)
        bary /= bary.sum()
        result = {}
        for factor, i in zip(bary, ids):
            for name, weight in weights[i].items():
                result[name] = result.get(name, 0) + float(factor) * weight
        total = sum(result.values())
        for name, value in result.items():
            if value > 0:
                groups[name].add([vertex.index], value/total, "REPLACE")
    ensure_weights(obj)
    obj["surfaceWeightTransfer"] = json.dumps({"vertices":len(obj.data.vertices),
        "maximumDistanceM":maximum_distance,"method":"Closest original triangle, positive normalized barycentric weights"})


def rigid_bind(obj, bone_name):
    obj.parent = RIG
    obj.matrix_parent_inverse = RIG.matrix_world.inverted()
    group = obj.vertex_groups.get(bone_name) or obj.vertex_groups.new(name=bone_name)
    group.add(list(range(len(obj.data.vertices))), 1, "REPLACE")
    mod = obj.modifiers.new("Performer deformation", "ARMATURE")
    mod.object = RIG
    mod.use_deform_preserve_volume = True


def bake_rest(objects,bone_names=None):
    for obj in objects:
        active(obj)
        for mod in list(obj.modifiers):
            if mod.type == "ARMATURE":
                bpy.ops.object.modifier_apply(modifier=mod.name)
    active(RIG)
    bpy.ops.object.mode_set(mode="POSE")
    if bone_names is not None:
        selected=set(bone_names)
        for bone in RIG.pose.bones:bone.select=bone.name in selected
    bpy.ops.pose.armature_apply(selected=bone_names is not None)
    bpy.ops.object.mode_set(mode="OBJECT")
    for obj in objects:
        mod = obj.modifiers.new("Performer deformation", "ARMATURE")
        mod.object = RIG
        mod.use_deform_preserve_volume = True


def pose_bone_to(name, head, tail):
    bone = RIG.data.bones[name]
    rest = bone.matrix_local.copy()
    direction = Vector(tail) - Vector(head)
    rotation = (bone.tail_local-bone.head_local).rotation_difference(direction)
    matrix = rotation.to_matrix() @ rest.to_3x3()
    matrix.col[1] *= direction.length / bone.length
    world = matrix.to_4x4()
    world.translation = Vector(head)
    RIG.pose.bones[name].matrix = world
    bpy.context.view_layer.update()


def fixed_length_joint(head, tail, old_head, old_joint, old_tail):
    upper=(old_joint-old_head).length;lower=(old_tail-old_joint).length
    delta=tail-head;distance=delta.length
    if not abs(upper-lower)+1e-6 < distance < upper+lower-1e-6:
        raise RuntimeError("Seating calibration would change a limb length")
    axis=delta/distance
    along=(upper*upper-lower*lower+distance*distance)/(2*distance)
    center=head+axis*along
    pole=old_joint-center;pole-=axis*pole.dot(axis)
    if pole.length<1e-6:raise RuntimeError("Seated limb has no stable bend direction")
    return center+pole.normalized()*math.sqrt(max(0,upper*upper-along*along))


def calibrate_seating(targets, trousers):
    """Fit the retained CC0 gluteal surface to the actual piano cushion."""
    path=ROOT/"public/assets/r1/piano.glb"
    if not path.exists():raise RuntimeError("Build piano.py before calibrating the seated performer")
    spec=importlib.util.spec_from_file_location("seat_glb_reader",Path(__file__).with_name("verify-performer-mechanics.py"))
    reader=importlib.util.module_from_spec(spec);spec.loader.exec_module(reader)
    asset=reader.load_glb(path);document=asset[0];world,_=gltf_world_matrices(document)
    nodes=[(i,node) for i,node in enumerate(document["nodes"]) if node.get("name")=="bench_Leather"]
    if len(nodes)!=1:raise RuntimeError("Expected the actual piano bench leather surface")
    index,node=nodes[0];points=[];triangles=[]
    for primitive in document["meshes"][node["mesh"]]["primitives"]:
        if primitive.get("mode",4)!=4:raise RuntimeError("Bench calibration requires triangle surfaces")
        offset=len(points)
        for value in reader.accessor(asset,primitive["attributes"]["POSITION"])[1]:
            point=world[index]@Vector(value);points.append(Vector((point.x,-point.z,point.y)))
        indices=[row[0] for row in reader.accessor(asset,primitive["indices"])[1]]
        triangles.extend(tuple(offset+i for i in indices[k:k+3]) for k in range(0,len(indices),3))
    seat=BVHTree.FromPolygons(points,triangles,all_triangles=True)
    base={name:(Vector(head),Vector(tail)) for name,(head,tail) in targets.items()}
    pelvis=base["pelvis"][0];samples=[]
    for x in np.arange(-.20,.2001,.002):
        for y in np.arange(pelvis.y-.12,pelvis.y+.0801,.002):
            hit,_,triangle,_=seat.ray_cast(Vector((x,y,.70)),Vector((0,0,-1)),.40)
            if hit is not None:samples.append((float(x),float(y),hit.z,triangle))
    if len(samples)<1000:raise RuntimeError("The actual bench does not support the authored pelvis footprint")
    drop=0.;history=[];goal=.0005
    for iteration in range(8):
        shift=Vector((0,0,drop))
        for name in ("pelvis","spine","chest","neck","head"):
            targets[name]=tuple(point-shift for point in base[name])
        for side in ("l","r"):
            for first,second in (("upperarm_","forearm_"),("thigh_","shin_")):
                a,b=base[first+side];_,c=base[second+side]
                head=a-shift;joint=fixed_length_joint(head,c,a,b,c)
                targets[first+side]=(head,joint);targets[second+side]=(joint,c)
        for name,(head,tail) in targets.items():pose_bone_to(name,head,tail)
        evaluated=trousers.evaluated_get(bpy.context.evaluated_depsgraph_get())
        mesh=evaluated.to_mesh();mesh.calc_loop_triangles()
        surface=BVHTree.FromPolygons([trousers.matrix_world@v.co for v in mesh.vertices],
            [tuple(t.vertices) for t in mesh.loop_triangles],all_triangles=True)
        hits=[]
        for x,y,height,seat_triangle in samples:
            hit,_,triangle,_=surface.ray_cast(Vector((x,y,height-.14)),Vector((0,0,1)),.35)
            if hit is not None:hits.append((hit.z-height,hit.copy(),height,triangle,seat_triangle))
        evaluated.to_mesh_clear()
        if not hits:raise RuntimeError("The posed gluteal surface misses the actual bench")
        minimum=min(hits,key=lambda item:item[0]);gap,point,seat_height,body_triangle,seat_triangle=minimum
        history.append({"pelvisDropM":drop,"minimumGapM":gap,"supportRays":len(hits)})
        if abs(gap-goal)<.00005:break
        drop+=gap-goal
        if not -.005<drop<.035:raise RuntimeError("Seat correction exceeds the measured source-anatomy mismatch")
    else:raise RuntimeError("Actual-surface seating calibration did not converge")
    RIG["seatingCalibration"]=json.dumps({"pianoSha256":hashlib.sha256(path.read_bytes()).hexdigest(),
        "surface":"bench_Leather actual triangles","method":"2 mm support grid on retained source gluteal anatomy; fixed wrists, ankles and limb lengths",
        "authoredClearanceM":goal,"pelvisDropM":drop,"finalMinimumGapM":gap,
        "bodyContactWorld":[point.x,point.z,-point.y],"seatContactWorld":[point.x,seat_height,-point.y],
        "bodyTriangle":body_triangle,"seatTriangle":seat_triangle,"iterations":history})


def make_body(source):
    global RIG, HEAD_XFORM
    body = load_object(source,"GEO-body_male_realistic")
    body.name = "Performer_Skin"
    body.location = (0,0,0)
    body.rotation_euler = (0,0,0)
    apply_modifiers(body)
    body.data.transform(Matrix.Rotation(math.pi,4,"Z"))
    remove_vertices(body, lambda v: abs(v.x) > .30 and v.z < 1.025)
    body.data.materials.clear()
    body.data.materials.append(SKIN)
    smooth(body)

    data = bpy.data.armatures.new("PerformerSkeleton")
    RIG = bpy.data.objects.new("PerformerRig",data)
    bpy.context.collection.objects.link(RIG)
    active(RIG)
    bpy.ops.object.mode_set(mode="EDIT")
    add_bone("pelvis",(0,0,.95),(0,0,1.06))
    add_bone("spine",(0,0,1.06),(0,0,1.26),"pelvis")
    add_bone("chest",(0,0,1.26),(0,0,1.47),"spine")
    add_bone("neck",(0,0,1.47),(0,0,1.59),"chest")
    add_bone("head",(0,0,1.59),(0,0,1.78),"neck")
    for side, sign in (("l",-1),("r",1)):
        add_bone("upperarm_"+side,(sign*.19,0,1.465),(sign*.322,-.016,1.20),"chest")
        add_bone("forearm_"+side,(sign*.322,-.016,1.20),(sign*.403,.039,1.025),"upperarm_"+side)
        add_bone("thigh_"+side,(sign*.095,0,.95),(sign*.117,.015,.52),"pelvis")
        add_bone("shin_"+side,(sign*.117,.015,.52),(sign*.127,.010,.10),"thigh_"+side)
        add_bone("foot_"+side,(sign*.127,.010,.10),(sign*.147,.18,.04),"shin_"+side)
    bpy.ops.object.mode_set(mode="OBJECT")
    bind_body(body)

    knit = material("Charcoal fine knit",(.018,.024,.028),.88)
    trouser = material("Graphite wool",(.014,.018,.022),.92)
    leather = material("Black soft leather",(.013,.016,.019),.38)
    # Face and hands remain real skin; garment surfaces follow the same skin weights.
    sweater = subset(body,"Performer_Sweater",lambda c: .985 < c.z < 1.555,knit,.006,5,limit_offset_by_clearance=True)
    bind_garment_neck(sweater)
    trousers = subset(body,"Performer_Trousers",lambda c: .090 < c.z < 1.035 and abs(c.x)<.26,trouser,.006,5)
    shape_garments(sweater,trousers)
    collar=[]
    # Covered skin is removed: garments provide the outer full-body surface.
    # Keep an overlapping, continuous neck under the ribbed collar. Cutting the
    # silhouette at the collar top leaves visible holes between mesh rows.
    remove_vertices(body,lambda c:c.z<1.49)
    # The collar follows the real neck surface and its existing weight field.
    # Do not squeeze the jaw into a cylinder or overwrite its lower skin weights.
    body.data.update()

    eyes = []
    for source_side, side in (("L","l"),("R","r")):
        eye = load_object(source,"GEO-body_male_realistic.eye."+source_side)
        full = Matrix.Rotation(math.pi,4,"Z") @ Matrix.Translation(Vector((2.2947542667,0,0))) @ eye.matrix_world
        eye.data.transform(full)
        eye.matrix_world = Matrix.Identity(4)
        eye.name = "Performer_Eye_"+side
        # Anatomical source left becomes world -X after turning the character.
        rigid_bind(eye,"head")
        eyes.append(eye)
        smooth(eye)

    objects = [body,sweater,trousers,*collar,*eyes]
    source_head=RIG.data.bones["head"].matrix_local.copy()
    targets = {
        "pelvis":((0,-.72,.62),(0,-.70,.73)),
        "spine":((0,-.70,.73),(0,-.65,.93)),
        "chest":((0,-.65,.93),(0,-.605,1.14)),
        "neck":((0,-.605,1.14),(0,-.58,1.26)),
        "head":((0,-.58,1.26),(0,-.565,1.45)),
    }
    for side,sign in (("l",-1),("r",1)):
        targets.update({
            "upperarm_"+side:((sign*.19,-.605,1.105),(sign*.285,-.405,.905)),
            "forearm_"+side:((sign*.285,-.405,.905),(sign*.17,-.25,.8)),
            "thigh_"+side:((sign*.095,-.72,.62),(sign*.13,-.31,.52)),
            "shin_"+side:((sign*.13,-.31,.52),(sign*.13,-.35,.1)),
            "foot_"+side:((sign*.13,-.35,.1),(sign*.13,-.18,.04)),
        })
    # A real pianist leans toward the keys. Keep segment lengths while opening
    # the reachable black-key region; hands themselves retain their exact bind pose.
    pivot=Vector((0,-.72,.62))
    lean=Matrix.Rotation(math.radians(-9),3,"X")
    for name in ("pelvis","spine","chest","neck","head"):
        targets[name]=tuple(pivot+lean@(Vector(point)-pivot) for point in targets[name])
    for side,sign in (("l",-1),("r",1)):
        original_shoulder=Vector((sign*.19,-.605,1.105))
        original_elbow=Vector((sign*.285,-.405,.905))
        wrist=Vector((sign*.17,-.25,.8))
        shoulder=pivot+lean@(original_shoulder-pivot)
        upper=(original_elbow-original_shoulder).length
        lower=(wrist-original_elbow).length
        delta=wrist-shoulder;distance=delta.length;axis=delta.normalized()
        along=(upper*upper-lower*lower+distance*distance)/(2*distance)
        height=math.sqrt(max(0,upper*upper-along*along))
        pole=Vector((sign*.7,-.2,-1))
        pole=(pole-axis*pole.dot(axis)).normalized()
        elbow=shoulder+axis*along+pole*height
        targets["upperarm_"+side]=(shoulder,elbow)
        targets["forearm_"+side]=(elbow,wrist)
    calibrate_seating(targets,trousers)
    HEAD_XFORM=RIG.pose.bones["head"].matrix@source_head.inverted()
    bake_rest(objects)
    # Materialize the exact requested joint chain after baking; inherited scale
    # must not leave a forearm head a few millimetres off the upper-arm tail.
    active(RIG);bpy.ops.object.mode_set(mode="EDIT")
    for name,(head,tail) in targets.items():
        bone=RIG.data.edit_bones[name];dorsal=bone.z_axis.copy()
        bone.head=head;bone.tail=tail;bone.align_roll(dorsal)
    bpy.ops.object.mode_set(mode="OBJECT")
    objects+=make_collar(body,sweater)
    objects+=make_footwear(leather)
    return body,eyes,objects


def shape_garments(sweater,trousers):
    def ease(value):
        t=max(0,min(1,value));return t*t*(3-2*t)
    for vertex in sweater.data.vertices:
        co=vertex.co.copy();x,y,z=co;sign=1 if x>=0 else -1
        # Preserve the continuous CC0 shoulder/armpit. Independently forcing
        # this junction into torso and arm cylinders folds it through itself.
        lower_sleeve=ease((1.32-z)/.12)
        if z<1.49:
            width=.183+.028*ease((z-1.1)/.29)
            depth=.139+.012*ease((z-1.1)/.25)
            angle=math.atan2((y-.021)/depth,x/width)
            target=Vector((width*math.cos(angle),.021+depth*math.sin(angle),z))
            amount=ease((.235-abs(x))/.07)*ease((1.49-z)/.1)*lower_sleeve
            co=co.lerp(target,amount)
        arm_amount=ease((abs(x)-.205)/.065)*lower_sleeve
        if arm_amount:
            shoulder=Vector((sign*.19,0,1.465));elbow=Vector((sign*.322,-.016,1.20));wrist=Vector((sign*.403,.039,1.025))
            a,b=(shoulder,elbow) if z>1.20 else (elbow,wrist)
            axis=b-a;t=max(0,min(1,(Vector((x,y,z))-a).dot(axis)/axis.length_squared))
            center=a+axis*t;radial=Vector((x,y,z))-center
            if radial.length>.001:
                radius=(.072*(1-t)+.058*t) if z>1.20 else (.058*(1-t)+.034*t)
                co=co.lerp(center+radial.normalized()*radius,arm_amount)
        if z>1.515 and abs(x)<.16:
            angle=math.atan2(y-.028,x)
            target=Vector((.073*math.cos(angle),.028+.077*math.sin(angle),z))
            co=co.lerp(target,ease((z-1.515)/.035))
        co.z=min(co.z,1.548)
        vertex.co=co
    for vertex in trousers.data.vertices:
        co=vertex.co.copy();x,y,z=co
        if z<.93:
            sign=1 if x>=0 else -1
            center_x=sign*(.127 if z<.15 else .117+(.52-z)*.027)
            center_y=.012
            radius=.059+.024*ease((z-.12)/.65)
            angle=math.atan2((y-center_y)/(radius*.98),(x-center_x)/radius)
            target=Vector((center_x+radius*math.cos(angle),center_y+radius*.98*math.sin(angle),z))
            # Preserve the source gluteal volume; round only the lower trouser legs.
            vertex.co=co.lerp(target,ease((.84-z)/.10))
    for obj in (sweater,trousers):
        obj.data.update()
        modifier=obj.modifiers.new("Fabric drape","SMOOTH");modifier.factor=.55;modifier.iterations=5
        active(obj);bpy.ops.object.modifier_apply(modifier=modifier.name)


def make_mesh(name,vertices,faces,mat):
    mesh=bpy.data.meshes.new(name+" mesh");mesh.from_pydata(vertices,[],faces);mesh.update()
    bm=bmesh.new();bm.from_mesh(mesh);bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces));bm.to_mesh(mesh);bm.free()
    obj=bpy.data.objects.new(name,mesh);bpy.context.collection.objects.link(obj)
    obj.data.materials.append(mat);smooth(obj)
    return obj


def stamp_author_vertex_ids(objects):
    """Keep author vertices distinct across export splits and nearby surfaces."""
    name="_R1_AUTHOR_VERTEX"
    for obj in objects:
        attribute=obj.data.attributes.get(name)
        if len(obj.data.vertices)>=2**24:
            raise ValueError("Author vertex IDs exceed exact Float32 integers")
        if attribute and (attribute.data_type!="FLOAT" or attribute.domain!="POINT"):
            raise ValueError("Invalid reserved author vertex attribute: "+obj.name)
    for obj in objects:
        attribute=obj.data.attributes.get(name) or obj.data.attributes.new(name=name,type="FLOAT",domain="POINT")
        attribute.data.foreach_set("value",list(range(len(obj.data.vertices))))
    return name


def unify_footwear(obj):
    """Build one shoe boundary before skinning, retaining its sole and materials."""
    if obj.data.shape_keys:
        raise ValueError('Footwear source must not contain shape keys')
    expected='foot_'+obj.name.rsplit('_',1)[1]
    if len(obj.vertex_groups)!=1 or obj.vertex_groups[0].name!=expected:
        raise ValueError('Expected the existing single foot binding')
    if any(len(v.groups)!=1 or v.groups[0].weight!=1 for v in obj.data.vertices):
        raise ValueError('Footwear source must have exact rigid foot weights')
    if any(m.type!='ARMATURE' for m in obj.modifiers):
        raise ValueError('Apply source geometry modifiers before footwear union')
    bm=bmesh.new();bm.from_mesh(obj.data)
    boundary=[e for e in bm.edges if e.is_boundary]
    if len(boundary)!=40:
        bm.free();raise ValueError('Expected four original open decoration tube ends')
    caps=bmesh.ops.holes_fill(bm,edges=boundary,sides=10)['faces']
    if len(caps)!=4 or any(len(f.verts)!=10 for f in caps):
        bm.free();raise ValueError('Decoration tube closure did not preserve its four end loops')
    for face in caps:
        materials={f.material_index for e in face.edges for f in e.link_faces if f!=face}
        if len(materials)!=1:
            bm.free();raise ValueError('Ambiguous decoration cap material')
        face.material_index=materials.pop();face.smooth=True
    bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
    if not all(e.is_manifold for e in bm.edges):
        bm.free();raise ValueError('All source components must be closed before exact union')
    before={'vertices':len(bm.verts),'polygons':len(bm.faces),'capCount':len(caps),'volume':bm.calc_volume(signed=True)}
    bm.to_mesh(obj.data);bm.free();obj.data.update()
    bpy.ops.object.select_all(action='DESELECT');obj.select_set(True);bpy.context.view_layer.objects.active=obj
    collection=bpy.data.collections.new('Temporary empty exact shoe union')
    modifier=obj.modifiers.new('Closed footwear component union','BOOLEAN')
    modifier.operation='UNION';modifier.operand_type='COLLECTION';modifier.collection=collection
    modifier.solver='EXACT';modifier.use_self=True;modifier.material_mode='TRANSFER'
    while obj.modifiers.find(modifier.name)>0:
        bpy.ops.object.modifier_move_up(modifier=modifier.name)
    try:
        result=bpy.ops.object.modifier_apply(modifier=modifier.name)
        if result!={'FINISHED'}:
            raise RuntimeError('Exact footwear union did not complete')
    finally:
        bpy.data.collections.remove(collection)
    bm=bmesh.new();bm.from_mesh(obj.data)
    coincident={};welds={}
    for vertex in bm.verts:
        point=tuple(vertex.co)
        if point in coincident:welds[vertex]=coincident[point]
        else:coincident[point]=vertex
    exact_welds=len(welds)
    if welds:
        bmesh.ops.weld_verts(bm,targetmap=welds,use_centroid=False)
        bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
    bm.to_mesh(obj.data);obj.data.update()
    after={'exactCoincidentVerticesMerged':exact_welds,'vertices':len(bm.verts),'polygons':len(bm.faces),'boundaryEdges':sum(e.is_boundary for e in bm.edges),'nonmanifoldEdges':sum(not e.is_manifold for e in bm.edges),'volume':bm.calc_volume(signed=True)}
    bm.free()
    if after['nonmanifoldEdges'] or after['volume']<=0:
        raise RuntimeError('Exact union did not produce a closed positive-volume surface')
    raw=[[(g.group,g.weight)for g in v.groups]for v in obj.data.vertices]
    values=[g[1]for row in raw for g in row]
    after['unassignedBooleanVertices']=sum(not row for row in raw)
    after['rawWeightRange']=[min(values),max(values)]if values else None
    after['weightsRebound']=sum(len(row)!=1 or row[0][1]!=1 for row in raw)
    # Boolean intersection vertices may have no deform group. All source
    # components belong to this one foot, so the binding remains exactly rigid.
    obj.vertex_groups[expected].add(list(range(len(obj.data.vertices))),1,'REPLACE')
    if any(len(v.groups)!=1 or v.groups[0].weight!=1 for v in obj.data.vertices):
        raise RuntimeError('Rigid foot binding was not restored after union')
    report={'before':before,'after':after,'binding':expected,'method':'Cap the four decoration tube ends; exact union removes interior component faces before armature deformation.'}
    obj['footwearSourceRepair']=json.dumps(report,sort_keys=True)
    return report


def make_footwear(leather):
    sole=material("Layered loafer sole",(.008,.010,.012),.83)
    stitch=material("Leather stitching",(.045,.036,.030),.85)
    # Horizontal last: a rounded forefoot, curved vamp, low heel and separate sole.
    sections=[(-.427,.016,.060),(-.416,.033,.078),(-.390,.041,.091),(-.350,.046,.103),(-.307,.050,.105),(-.265,.053,.087),(-.222,.052,.065),(-.182,.046,.055),(-.150,.034,.048),(-.133,.015,.039),(-.130,.002,.029)]
    result=[]
    for side,sign in (("l",-1),("r",1)):
        xcenter=sign*.13;count=25;vertices=[];faces=[]
        for y,width,top in sections:
            for n in range(count):
                angle=math.pi*n/(count-1)
                vertices.append((xcenter+width*math.cos(angle),y,.022+(top-.022)*math.sin(angle)**.72))
        for row in range(len(sections)-1):
            for n in range(count-1):
                a=row*count+n;b=a+1
                faces.append((a,a+count,b+count,b))
            a=row*count;b=a+count-1
            faces.append((a,b,b+count,a+count))
        faces.append(tuple(reversed(range(count))))
        faces.append(tuple((len(sections)-1)*count+n for n in range(count)))
        upper=make_mesh("Performer_Loafer_"+side,vertices,faces,leather)
        sub=upper.modifiers.new("Rounded leather last","SUBSURF");sub.levels=2
        apply_modifiers(upper);rigid_bind(upper,"foot_"+side)
        outline=[(xcenter+width+.002,y) for y,width,_ in sections]+[(xcenter-width-.002,y) for y,width,_ in reversed(sections)]
        size=len(outline);verts=[(x,y,z) for z in (.004,.023) for x,y in outline]
        fs=[tuple(reversed(range(size))),tuple(range(size,2*size))]
        fs += [(n,(n+1)%size,(n+1)%size+size,n+size) for n in range(size)]
        outsole=make_mesh("Low heel sole "+side,verts,fs,sole)
        bevel=outsole.modifiers.new("Sole edge","BEVEL");bevel.width=.003;bevel.segments=3
        apply_modifiers(outsole);rigid_bind(outsole,"foot_"+side)
        # A narrow penny-loafer band and stitching distinguish leather from a boot block.
        bandpoints=[]
        for n in range(13):
            a=.12+(math.pi-.24)*n/12
            bandpoints.append((xcenter+.051*math.cos(a),-.277,.024+.072*math.sin(a)**.72))
        band=curve_mesh("Loafer upper band "+side,bandpoints,.0045,leather,"foot_"+side)
        seam=[]
        for n in range(23):
            angle=math.pi*n/22
            seam.append((xcenter+.042*math.cos(angle),-.198+.056*math.sin(angle),.043+.009*math.sin(angle)))
        seam_obj=curve_mesh("Loafer toe stitching "+side,seam,.00065,stitch,"foot_"+side)
        active(upper)
        for obj in (outsole,band,seam_obj):obj.select_set(True)
        bpy.ops.object.join()
        unify_footwear(upper)
        result.append(upper)
    return result


def finger_shaft_flexions(names,side):
    bones=[RIG.data.bones[name] for name in names]
    shafts=[(bone.tail_local-bone.head_local).normalized() for bone in bones]
    palm=RIG.data.bones["hand_"+side].matrix_local.to_3x3()
    x,y,z=(palm.col[index].normalized() for index in range(3))
    first=-math.atan2(shafts[0].dot(z),math.hypot(shafts[0].dot(x),shafts[0].dot(y)))
    hinge=lambda a,b,bone:-math.atan2(a.cross(b).dot(bone.matrix_local.to_3x3().col[0].normalized()),a.dot(b))
    return [first,hinge(shafts[0],shafts[1],bones[1]),hinge(shafts[1],shafts[2],bones[2])]


def configure_whole_body_hand(source_path):
    """Prepare one explicit candidate source; the full-body generator retains its own input."""
    global CALIBRATED_HAND_TEMPLATE,SOURCE_CALIBRATION,FINGERS
    global HAND_SCALE,HAND_LEGACY_SCALE,HAND_WRIST_CENTER,HAND_CALIBRATION_RECORD,HAND_CALIBRATION
    if CALIBRATED_HAND_TEMPLATE is not None:raise RuntimeError("Whole-body source already configured")
    path=Path(__file__).with_name("whole_body_hand_source.py")
    spec=importlib.util.spec_from_file_location("whole_body_hand_source",path)
    module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module)
    hand,record=module.extract(source_path,HAND_CALIBRATION_RECORD)
    HAND_SCALE=HAND_LEGACY_SCALE=1.;HAND_WRIST_CENTER=(0.,0.,0.)
    FINGERS=record["landmarks"]
    fitted=fit_finger_axes(hand,"r")
    clear_source_weights(hand)
    hand.data.materials.clear();hand.data.materials.append(material("Source anatomical skin",(.52,.285,.185),.62));smooth(hand)
    hand["sourceObject"]="GEO-body_male_realistic";hand["sourceLicense"]="CC0-1.0"
    hand["sourceSelection"]="Right hand, exact incision 25mm proximal to measured wrist; no scale or reshape"
    record["fitted"]={k:[list(v) for v in points] for k,points in fitted.items()}
    record["shaftCheck"]=HAND_FITS["r"]
    record["rawPointSHA256"]=hashlib.sha256(np.asarray([tuple(v.co) for v in hand.data.vertices],dtype="<f8").tobytes()).hexdigest()
    record["rawEdgeSHA256"]=hashlib.sha256(np.asarray([tuple(e.vertices) for e in hand.data.edges],dtype="<i8").tobytes()).hexdigest()
    archive=OUT/"calibrated-hand-source.blend"
    bpy.data.libraries.write(str(archive),{hand})
    record["calibratedSourceSHA256"]=hashlib.sha256(archive.read_bytes()).hexdigest()
    record["calibrationSourceSHA256"]=hashlib.sha256(path.read_bytes()).hexdigest()
    (OUT/"hand-source-calibration.json").write_text(json.dumps(record,indent=2)+"\n")
    SOURCE_CALIBRATION=record;FINGERS=record["fitted"];CALIBRATED_HAND_TEMPLATE=hand
    for collection in list(hand.users_collection):collection.objects.unlink(hand)
    HAND_CALIBRATION_RECORD={
        "version":4,"source":{"url":SOURCE_URL,"zipSha256":SOURCE_SHA256,"license":"CC0-1.0",
            "objects":["GEO-body_male_realistic"],"sourceBlendSHA256":record["sourceSHA256"],
            "calibratedSourceSHA256":record["calibratedSourceSHA256"],"rawPointSHA256":record["rawPointSHA256"]},
        "handSourceFrame":{"id":"whole-body-source-original-nails-dorsal-right-left-mirror-x",
            "rightRotation":[[1,0,0,0],[0,1,0,0],[0,0,1,0],[0,0,0,1]],"dorsal":"+Z","palm":"-Z",
            "sourceToCanonical":record["sourceToCanonical"]},
        "calibration":{"sourceScale":1.,"legacySourceScale":1.,"legacyWristCenter":[0,0,0],
            "method":"Whole-body CC0 source, measured distal thumb surface frame and original thumb rest",
            "nonUniformMeshStretch":False},
        "scope":"Source-geometry calibration; no measured internal CMC axes or performance acceptance."}
    HAND_CALIBRATION=HAND_CALIBRATION_RECORD["calibration"]
    return record


def load_calibrated_hand():
    if CALIBRATED_HAND_TEMPLATE is None:raise RuntimeError("Whole-body source not configured")
    hand=CALIBRATED_HAND_TEMPLATE.copy();hand.data=CALIBRATED_HAND_TEMPLATE.data.copy()
    bpy.context.collection.objects.link(hand)
    if len(hand.data.vertices)!=SOURCE_CALIBRATION["handVertices"]:
        raise RuntimeError("Calibrated hand source identity mismatch")
    repair_path=Path(__file__).with_name("source-fold-repair.py")
    spec=importlib.util.spec_from_file_location("source_fold_repair",repair_path)
    repair=importlib.util.module_from_spec(spec);spec.loader.exec_module(repair)
    repaired=repair.repair_source_nail_folds(hand)
    HAND_CALIBRATION_RECORD["version"]=5
    HAND_CALIBRATION_RECORD["source"]["staticNailFoldRepair"]=repaired
    SOURCE_CALIBRATION["staticNailFoldRepair"]=repaired
    (OUT/"source-fold-repair.json").write_text(json.dumps(repaired,indent=2)+"\n")
    before=[tuple(v.co) for v in hand.data.vertices]
    bm=bmesh.new();bm.from_mesh(hand.data)
    boundary=[edge for edge in bm.edges if edge.is_boundary]
    if len(boundary)!=48:raise RuntimeError("Unexpected source incision")
    filled=bmesh.ops.holes_fill(bm,edges=boundary,sides=0)["faces"]
    if len(filled)!=1 or len(filled[0].verts)!=48:raise RuntimeError("Wrist cap changed")
    layer=bm.loops.layers.uv.active
    axis=Vector((0,-.13917310096,.99026806874))
    points=np.array([[loop.vert.co.x,loop.vert.co.dot(axis)] for loop in filled[0].loops])
    low,high=points.min(axis=0),points.max(axis=0)
    for loop,point in zip(filled[0].loops,points):
        loop[layer].uv=tuple((point-low)/(high-low)*np.array((.08,.2))+np.array((1.02,.4)))
    bmesh.ops.recalc_face_normals(bm,faces=list(bm.faces))
    if not all(edge.is_manifold for edge in bm.edges):raise RuntimeError("Wrist cap not closed")
    bm.to_mesh(hand.data);bm.free();hand.data.update()
    if before!=[tuple(v.co) for v in hand.data.vertices]:raise RuntimeError("Source cap moved surface")
    return hand

def measure_thumb_surface_axes(hand,points,side):
    """Fit the actual distal cross-section, not the global palm normal."""
    head,tail=points[2:]
    length=(tail-head).length
    longitudinal=(tail-head).normalized()
    dorsal=Vector((0,0,1));dorsal=(dorsal-longitudinal*dorsal.dot(longitudinal)).normalized()
    across=longitudinal.cross(dorsal).normalized()
    samples=[];areas=[]
    hand.data.calc_loop_triangles()
    for triangle in hand.data.loop_triangles:
        vertices=[hand.data.vertices[index].co for index in triangle.vertices]
        center=sum(vertices,Vector())/3
        delta=center-head;fraction=delta.dot(longitudinal)/length
        radial=delta-longitudinal*delta.dot(longitudinal)
        if .15<fraction<.8 and radial.length<.018:
            samples.append((radial.dot(across),radial.dot(dorsal)))
            areas.append((vertices[1]-vertices[0]).cross(vertices[2]-vertices[0]).length*.5)
    if len(samples)<20:raise RuntimeError("No distal source cross-section")
    values=np.asarray(samples);weights=np.asarray(areas);weights/=weights.sum()
    center=(values*weights[:,None]).sum(axis=0)
    covariance=(values-center).T@((values-center)*weights[:,None])
    eigenvalues,eigenvectors=np.linalg.eigh(covariance)
    minor=eigenvectors[:,0]
    measured=(across*float(minor[0])+dorsal*float(minor[1])).normalized()
    if measured.z<0:measured=-measured
    if eigenvalues[1]/eigenvalues[0]<1.08:
        raise RuntimeError("Source thumb section too circular to resolve surface frame")
    frames=[]
    for a,b in zip(points,points[1:]):
        direction=(b-a).normalized()
        frame=longitudinal.rotation_difference(direction)@measured
        frames.append((frame-direction*frame.dot(direction)).normalized())
    transported=[list(v) for v in frames]
    # ponytail: CMC 仍是腕参考姿态代理；取得人物内部关节测量后才能替换为偏轴和平移模型。
    mc_axis=(points[1]-points[0]).normalized()
    palm_dorsal=Vector((0,0,1))
    frames[0]=(palm_dorsal-mc_axis*palm_dorsal.dot(mc_axis)).normalized()
    HAND_FITS[side]["thumbSurfaceFrame"]={
        "method":"Area-weighted second moment of the actual distal CC0 surface section; minor radial axis with visually verified dorsal sign",
        "sampleTriangles":len(samples),"longitudinalWindow":[.15,.8],
        "eigenvaluesM2":eigenvalues.tolist(),"anisotropy":float(eigenvalues[1]/eigenvalues[0]),
        "sourceDistalDorsal":list(measured),
        "oldPalmAlignedDistalDorsal":list(dorsal),
        "dorsalDifferenceDegrees":math.degrees(measured.angle(dorsal)),
        "distalFrameTransportCandidates":transported,
        "runtimeBoneDorsals":[list(v) for v in frames],
        "cmcBasis":"Wrist-referenced orthonormal orientation proxy; independent from MCP/IP surface hinge frames",
        "limitations":"MCP/IP use surface-shape frames, not internal bone imaging. CMC uses a separate wrist-referenced 3D orientation proxy; no fixed physiological Euler-axis claim.",
    }
    return frames

def bind_hand(hand,side,origin,chains,positions):
    """Conditioned native binding with explicit palm supports and retained forearm field."""
    global RIG,HEAT_HELPER_NAMES
    if CALIBRATED_HAND_TEMPLATE is None:return bind_legacy_hand(hand,side,origin,chains,positions)
    actual=RIG
    palm=actual.data.bones["hand_"+side]
    axis=(palm.tail_local-palm.head_local).normalized()
    cmc=actual.data.bones[chains["thumb"][0]].head_local.copy()
    carpal=palm.head_local+axis*(cmc-palm.head_local).dot(axis)
    proxy=actual.copy();proxy.data=actual.data.copy();proxy.name="J native palm supports "+side
    bpy.context.collection.objects.link(proxy)
    active(proxy);bpy.ops.object.mode_set(mode="EDIT")
    helpers=[]
    for finger in ("index","middle","ring","little"):
        name="authoring_"+finger+"_metacarpal_"+side
        bone=proxy.data.edit_bones.new(name);bone.head=carpal
        bone.tail=actual.data.bones[chains[finger][0]].head_local.copy()
        bone.parent=proxy.data.edit_bones[palm.name];bone.use_connect=False;bone.use_deform=True
        bone.align_roll(palm.matrix_local.to_3x3().col[2]);helpers.append(name)
    bpy.ops.object.mode_set(mode="OBJECT")
    points=[tuple(v.co) for v in hand.data.vertices]
    world=hand.matrix_world.copy();rig_world=proxy.matrix_world.copy()
    try:
        RIG=proxy;HEAT_HELPER_NAMES={side:helpers}
        proxy.matrix_world=Matrix.Scale(10.,4)@rig_world
        hand.matrix_world=Matrix.Scale(10.,4)@world
        bpy.context.view_layer.update()
        _bind_hand_native(hand,side,origin,chains,positions)
        proxy.matrix_world=rig_world;hand.matrix_world=world
        groups={g.index:g.name for g in hand.vertex_groups}
        rows=[{groups[g.group]:g.weight for g in v.groups} for v in hand.data.vertices]
        totals=[sum(row.values()) for row in rows]
        merged=[row.get(palm.name,0)+sum(row.get(n,0) for n in helpers) for row in rows]
        for name in helpers:hand.vertex_groups.remove(hand.vertex_groups[name])
        group=hand.vertex_groups[palm.name]
        for index,weight in enumerate(merged):
            if weight>0:group.add([index],min(float(weight),1.),"REPLACE")
        # ponytail: 腕下皮肤和衣袖共用既有 forearm 过渡；只消除近端 MC1 拖动，不能单方重划腕带。
        local_from_mesh=actual.matrix_world.inverted()@world
        points_rig=[local_from_mesh@v.co for v in hand.data.vertices]
        caps=[p for p in hand.data.polygons if len(p.vertices)==48]
        if len(caps)!=1:raise RuntimeError("Expected the original 48-edge wrist incision")
        incision=tuple(caps[0].vertices)
        mc_axis=actual.data.bones[chains["thumb"][0]].tail_local-cmc
        mc_length=mc_axis.length;mc_axis.normalize()
        forearm="forearm_"+side;thumb=chains["thumb"][0]
        touched=0;maximum_transfer=0.
        def ease(value):
            value=max(0.,min(1.,value));return value*value*(3-2*value)
        for i,point in enumerate(points_rig):
            original_thumb=rows[i].get(thumb,0.)
            native_share=ease((point-cmc).dot(mc_axis)/(mc_length*.25))
            transfer=original_thumb*(1-native_share)
            if transfer>1e-7:touched+=1
            maximum_transfer=max(maximum_transfer,transfer)
            for name,value in ((palm.name,merged[i]+transfer),(thumb,original_thumb-transfer)):
                if value>0:hand.vertex_groups[name].add([i],float(value),"REPLACE")
                else:hand.vertex_groups[name].remove([i])
        preserved_forearm=[]
        for i,vertex in enumerate(hand.data.vertices):
            value=sum(g.weight for g in vertex.groups if hand.vertex_groups[g.group].name==forearm)
            preserved_forearm.append(abs(value-rows[i].get(forearm,0.)))
        if max(preserved_forearm)!=0.:raise RuntimeError("Proximal MC1 transfer changed forearm ownership")
        incision_forearm=[]
        for i in incision:
            values={hand.vertex_groups[g.group].name:g.weight for g in hand.data.vertices[i].groups}
            incision_forearm.append(values.get(forearm,0.)/sum(values.values()))
        boundary_record={"incisionVertices":list(incision),"MC1TransitionFraction":.25,"verticesChanged":touched,
            "maximumTransferredRawThumbWeight":maximum_transfer,
            "forearmRawFieldMaximumDifference":max(preserved_forearm),
            "incisionNormalizedForearmRange":[min(incision_forearm),max(incision_forearm)],
            "construction":"Preserve the raw native forearm field exactly. Transfer only proximal MC1 raw mass continuously to the existing hand owner, matching the garment helper's finger-to-hand responsibility. Distal native MC1 field resumes by one quarter of the actual source MC1 shaft. Normalization remains owned by subdivision and export.",
            "sourceGeometryChanged":False,"physiologicalCalibration":False}
        (OUT/("wrist-ownership-control-"+side+".json")).write_text(json.dumps(boundary_record,indent=2)+"\n")
        after=[sum(g.weight for g in v.groups) for v in hand.data.vertices]
        error=max(abs(a-b) for a,b in zip(totals,after))
        if error>2e-7:raise RuntimeError("Palm support aggregation changed total")
        for modifier in hand.modifiers:
            if modifier.type=="ARMATURE":modifier.object=actual
        hand.parent=actual;hand.matrix_world=world
        if points!=[tuple(v.co) for v in hand.data.vertices]:raise RuntimeError("Binding moved source")
        HAND_FITS[side]["binding"].update({
            "method":"Native digit and four metacarpal fields; preserved forearm ownership and continuous proximal MC1-to-hand transfer; source-derived thumb surface frame",
            "authoringHelpers":helpers,"wristTissueBoundary":boundary_record,"runtimeExtraBones":0,"worldScaleConditioning":10.,
            "rawTotalPreservationMaxDifference":error,"sourceGeometryUnchanged":True})
    finally:
        RIG=actual;HEAT_HELPER_NAMES={}
        if bpy.context.object is not None and bpy.context.object.mode!="OBJECT":bpy.ops.object.mode_set(mode="OBJECT")
        data=proxy.data;bpy.data.objects.remove(proxy,do_unlink=True)
        if data.users==0:bpy.data.armatures.remove(data)

def _bind_hand_native(hand,side,origin,chains,positions):
    """Native Blender heat binding on the unchanged actual hand skeleton.

    This field intentionally remains raw until the existing surface subdivision
    retains and normalizes its four influences. No alternate binding fallback.
    """
    import ctypes
    import os
    allowed={"forearm_"+side,"hand_"+side,*(name for chain in chains.values() for name in chain)}
    helpers=globals().get("HEAT_HELPER_NAMES",{}).get(side,())
    allowed.update(helpers)
    if len(allowed)!=17+len(helpers) or hand.vertex_groups:
        raise RuntimeError("Heat binding requires the unchanged unbound 17-bone hand")
    flags={bone.name:bone.use_deform for bone in RIG.data.bones}
    if any(not flags.get(name,False) for name in allowed):
        raise RuntimeError("Heat binding palette contains missing or nondeforming joints")
    before=[tuple(vertex.co) for vertex in hand.data.vertices]
    world=hand.matrix_world.copy()
    log=OUT/("auto-heat-"+side+"-operator.log")
    if log.exists():raise RuntimeError("Refusing to overwrite native binding evidence")
    libc=ctypes.CDLL(None)
    sys.stdout.flush();sys.stderr.flush();libc.fflush(None)
    saved=[os.dup(1),os.dup(2)]
    for bone in RIG.data.bones:bone.use_deform=bone.name in allowed
    try:
        with log.open("wb") as stream:
            os.dup2(stream.fileno(),1);os.dup2(stream.fileno(),2)
            try:
                active(hand);RIG.select_set(True);bpy.context.view_layer.objects.active=RIG
                bpy.ops.object.parent_set(type="ARMATURE_AUTO")
            finally:
                sys.stdout.flush();sys.stderr.flush();libc.fflush(None)
                for fd,saved_fd in zip((1,2),saved):os.dup2(saved_fd,fd);os.close(saved_fd)
    finally:
        for bone in RIG.data.bones:bone.use_deform=flags[bone.name]
    bpy.context.view_layer.update()
    messages=log.read_text(errors="replace")
    if "failed" in messages.lower() or "error:" in messages.lower():
        raise RuntimeError("Native automatic binding reported failure: "+str(log))
    groups={group.index:group.name for group in hand.vertex_groups}
    rows=[[(groups.get(weight.group),weight.weight) for weight in vertex.groups] for vertex in hand.data.vertices]
    totals=[sum(weight for _,weight in row) for row in rows]
    if before!=[tuple(vertex.co) for vertex in hand.data.vertices] or world!=hand.matrix_world:
        raise RuntimeError("Automatic parenting changed source geometry or placement")
    if any(not math.isfinite(total) or total<=0 for total in totals) or any(
        name not in allowed or not math.isfinite(weight) or weight<0 or weight>1
        for row in rows for name,weight in row):
        raise RuntimeError("Native heat field has missing, invalid or foreign influence")
    if any(bone.use_deform!=flags[bone.name] for bone in RIG.data.bones):
        raise RuntimeError("Automatic binding failed to restore the original deform palette")
    modifiers=[modifier for modifier in hand.modifiers if modifier.type=="ARMATURE"]
    if len(modifiers)!=1 or modifiers[0].object!=RIG or not modifiers[0].use_vertex_groups or modifiers[0].use_bone_envelopes:
        raise RuntimeError("Automatic binding did not produce a single vertex-group armature")
    modifiers[0].use_deform_preserve_volume=True
    HAND_FITS[side]["binding"]={
        "method":"Blender native ARMATURE_AUTO with explicit deform palette and raw-field validation",
        "nativeOperator":"bpy.ops.object.parent_set(type=ARMATURE_AUTO)",
        "bonePalette":sorted(allowed),"rawVertices":len(rows),
        "rawWeightSumRange":[min(totals),max(totals)],
        "rawMaximumInfluences":max(sum(weight>0 for _,weight in row) for row in rows),
        "rawFieldContract":"Finite nonnegative native field with positive total at every vertex; final normalization is owned by the existing Catmull-Clark retain-four step, then strict ensure_weights",
        "fallbackUsed":False,"geometryAndWorldTransformUnchanged":True,
        "operatorLog":log.name,"operatorLogSha256":hashlib.sha256(log.read_bytes()).hexdigest(),
        "validationScope":"Binding generation only; actual GLB contact and complete motion require new validation"}

def make_hand(source, side, sign, extra_subdivision=0, preserve_wrist=False):
    hand = load_calibrated_hand() if CALIBRATED_HAND_TEMPLATE is not None else load_object(source,"Hand  - Realistic")
    hand.name = "Performer_Hand_"+side
    hand.location = (0,0,0)
    hand.rotation_euler = (0,0,0)
    hand.scale = (1,1,1)
    apply_modifiers(hand)
    # The raw CC0 thenar and palm hollow establish the volar side; the old
    # X90/right-mirror basis put that surface on the nominal dorsal side.
    frame=HAND_CALIBRATION_RECORD["handSourceFrame"]
    mirror = -1 if side == "l" else 1
    transform = Matrix.Diagonal((mirror*HAND_SCALE,HAND_SCALE,HAND_SCALE,1)) @ Matrix(frame["rightRotation"])
    hand["anatomicalSourceFrame"]=frame["id"]
    hand.data.transform(transform)
    if mirror < 0:
        bm = bmesh.new(); bm.from_mesh(hand.data)
        bmesh.ops.reverse_faces(bm, faces=list(bm.faces))
        bm.to_mesh(hand.data); bm.free()
    fitted=fit_finger_axes(hand,side)
    thumb_axes=measure_thumb_surface_axes(hand,fitted["thumb"],side) if CALIBRATED_HAND_TEMPLATE is not None else None
    ratio=HAND_SCALE/HAND_LEGACY_SCALE
    source_wrist=Vector((HAND_WRIST_CENTER[0]*(1 if side=="r" else -1),HAND_WRIST_CENTER[1],HAND_WRIST_CENTER[2]))*ratio
    wrist_world=RIG.data.bones["hand_"+side].head_local.copy() if preserve_wrist else Vector((sign*.17,-.25,.8))
    origin=wrist_world-source_wrist
    hand.data.transform(Matrix.Translation(origin))
    hand.data.materials.clear()
    hand.data.materials.append(SKIN)
    hand.data.materials.append(NAIL)
    smooth(hand)

    active(RIG)
    bpy.ops.object.mode_set(mode="EDIT")
    if not preserve_wrist:
        wrist = add_bone("hand_"+side,wrist_world,wrist_world+Vector((0,.045*ratio,0)),"forearm_"+side)
        wrist.align_roll(Vector((0,0,1)))
    chains = {}
    positions_by_finger={finger:[origin+point for point in points] for finger,points in fitted.items()}
    for finger,positions in positions_by_finger.items():
        names = []
        for n in range(3):
            name = f"{finger}_{n+1}_{side}"
            bone = add_bone(name,positions[n],positions[n+1],"hand_"+side if n==0 else names[-1])
            bone.align_roll(thumb_axes[n] if thumb_axes is not None and finger=="thumb" else Vector((0,0,1)))
            names.append(name)
        chains[finger] = names
    bpy.ops.object.mode_set(mode="OBJECT")
    # Each anatomical digit has explicit, smooth hinge weights. The distal pad
    # belongs fully to its terminal phalanx, so its marker stays on actual skin.
    bind_hand(hand,side,origin,chains,positions_by_finger)
    if extra_subdivision:
        if extra_subdivision!=1:raise RuntimeError("Only one reviewed surface subdivision step is supported")
        # Subdivide the original CC0 surface and its existing physical weight field
        # together, before rest-pose flexion. This is Catmull-Clark, not triangulation.
        for modifier in list(hand.modifiers):
            if modifier.type=="ARMATURE":hand.modifiers.remove(modifier)
        active(hand)
        subdivision=hand.modifiers.new("CC0 hand surface subdivision","SUBSURF")
        subdivision.subdivision_type="CATMULL_CLARK"
        subdivision.levels=1;subdivision.render_levels=1
        subdivision.boundary_smooth="ALL"
        bpy.ops.object.modifier_apply(modifier=subdivision.name)
        max_discarded=0.
        for vertex in hand.data.vertices:
            weights=sorted(((g.group,g.weight) for g in vertex.groups if g.weight>1e-8),key=lambda pair:pair[1],reverse=True)
            retained=weights[:4];total=sum(weight for _,weight in retained)
            if total<=0:raise RuntimeError("Subdivision produced an unweighted hand vertex")
            max_discarded=max(max_discarded,sum(weight for _,weight in weights[4:]))
            for group,_ in weights:hand.vertex_groups[group].remove([vertex.index])
            for group,weight in retained:hand.vertex_groups[group].add([vertex.index],weight/total,"REPLACE")
        modifier=hand.modifiers.new("Performer deformation","ARMATURE")
        modifier.object=RIG;modifier.use_deform_preserve_volume=True
        tree=BVHTree.FromPolygons([v.co for v in hand.data.vertices],[list(f.vertices) for f in hand.data.polygons])
        clearances=[]
        for points in positions_by_finger.values():
            for a,b in zip(points,points[1:]):
                for sample in range(13):
                    point=a.lerp(b,sample/12)
                    low=tree.ray_cast(point-Vector((0,0,.08)),Vector((0,0,1)),.16)[0]
                    high=tree.ray_cast(point+Vector((0,0,.08)),Vector((0,0,-1)),.16)[0]
                    if low is None or high is None:raise RuntimeError("Refined hand axis missed actual skin")
                    clearance=min(point.z-low.z,high.z-point.z)
                    if clearance<.0005:raise RuntimeError("Refined hand axis left its real skin tube")
                    clearances.append(clearance)
        HAND_FITS[side]["surfaceSubdivision"]={"sourceMultiresLevel":1,"extraCatmullClarkLevels":1,"vertices":len(hand.data.vertices),"weightMethod":"Interpolate the established continuous field with the same surface subdivision, then retain and normalize four influences","maxDiscardedInfluence":max_discarded,"minimumShaftSkinClearanceM":min(clearances),"shaftSamples":len(clearances)}
    if CALIBRATED_HAND_TEMPLATE is not None:
        # Thumb nail material follows the fitted distal source-surface frame.
        for polygon in hand.data.polygons:
            polygon.material_index=0
            for finger,names in chains.items():
                bone=RIG.data.bones[names[-1]]
                inverse=bone.matrix_local.inverted()
                c=inverse@polygon.center
                normal=(inverse.to_3x3()@polygon.normal).normalized()
                if normal.z>.35 and abs(c.x)<(.007 if finger=="thumb" else .006) and .002<c.y<bone.length-.002:
                    polygon.material_index=1
                    break
    else:
        # Assign the dorsal nail islands by actual surface region, retaining their topology.
        for polygon in hand.data.polygons:
            c = polygon.center-origin
            if polygon.normal.z > .35:
                for finger,points in fitted.items():
                    tip = points[3]
                    if abs(c.x-tip.x)<(.006 if finger!="thumb" else .007) and tip.y-.019<c.y<tip.y-.003:
                        polygon.material_index=1
    rest={}
    for finger,names in chains.items():
        raw=finger_shaft_flexions(names,side)
        target=None if finger=="thumb" else [math.radians(value) for value in (20,25,15)]
        # This is an authored rest seed, not a physiological bound or an approval
        # of motion. Fit the actual shaft angles instead of adding old curl values.
        angles=((0.,0.,0.) if CALIBRATED_HAND_TEMPLATE is not None else (-.12,-.23,-.18)) if target is None else [before-after for before,after in zip(raw,target)]
        rest[finger]={"rawShaftDegrees":[math.degrees(value) for value in raw],
            "targetShaftDegrees":None if target is None else [20,25,15],"appliedLocalXRadians":list(angles)}
        for name,angle in zip(names,angles):
            pb=RIG.pose.bones[name]
            pb.rotation_mode="XYZ"
            pb.rotation_euler.x=angle
    bpy.context.view_layer.update()
    bake_rest([hand],bone_names=[name for names in chains.values() for name in names])
    HAND_FITS[side]["interphalangealBinding"] = bind_interphalangeal_weights(hand, side)
    for finger,names in chains.items():
        actual=finger_shaft_flexions(names,side)
        rest[finger]["measuredShaftDegrees"]=[math.degrees(value) for value in actual]
        target=rest[finger]["targetShaftDegrees"]
        error=None if target is None else max(abs(value-math.radians(goal)) for value,goal in zip(actual,target))
        rest[finger]["maximumTargetErrorRadians"]=error
        if error is not None and error>1e-5:raise RuntimeError("Actual rest shaft target missed: "+side+"/"+finger)
    HAND_FITS[side]["authoredRest"]={"scope":"Engineering seed from actual shaft angles; not anatomical limits or performance acceptance. The candidate source preserves original thumb rest; legacy source retains its historical engineering seed.","digits":rest}
    return hand,chains


def bind_interphalangeal_weights(hand, side):
    """Build the post-rest LBS field from the actual source shafts and surface."""
    names = [bone.name for bone in RIG.data.bones]
    lookup = {name: i for i, name in enumerate(names)}
    points = np.asarray([tuple(hand.matrix_world @ vertex.co) for vertex in hand.data.vertices])
    frames = np.asarray([np.asarray(RIG.matrix_world @ bone.matrix_local) for bone in RIG.data.bones])
    before = np.zeros((len(points), len(names)), dtype=np.float64)
    for vertex in hand.data.vertices:
        for value in vertex.groups:
            name = hand.vertex_groups[value.group].name
            if value.weight > 0:
                if name not in lookup:
                    raise RuntimeError("Interphalangeal field has a foreign influence: " + name)
                before[vertex.index, lookup[name]] = value.weight
    if (not np.isfinite(points).all() or not np.isfinite(before).all()
            or np.min(before) < 0 or np.max(before) > 1
            or np.max(np.abs(before.sum(axis=1) - 1)) > 2e-6
            or np.max(np.count_nonzero(before, axis=1)) > 4):
        raise RuntimeError("Interphalangeal field requires the reviewed four-influence source")
    result = before.copy()
    fields = []
    for finger in ("thumb", "index", "middle", "ring", "little"):
        joints = [lookup[f"{finger}_{i}_{side}"] for i in (1, 2, 3)]
        mass = before[:, joints].sum(axis=1)
        owned = (mass > .99) & np.isin(np.argmax(before, axis=1), joints)
        fractions = []
        for segment in (1, 2):
            joint, previous = joints[segment], joints[segment-1]
            center = frames[joint, :3, 3]
            incoming = center - frames[previous, :3, 3]
            incoming /= np.linalg.norm(incoming)
            outgoing = frames[joint, :3, 1].copy()
            outgoing /= np.linalg.norm(outgoing)
            longitudinal = incoming + outgoing
            longitudinal /= np.linalg.norm(longitudinal)
            distance = (points-center) @ longitudinal
            inverse = np.linalg.inv(frames[joint])
            local = points @ inverse[:3, :3].T + inverse[:3, 3]
            near = owned & (np.abs(distance) < .002)
            if np.count_nonzero(near) < 8:
                raise RuntimeError("Insufficient source hinge section: " + names[joint])
            # ponytail: X 为局部屈伸轴，YZ 是旋转力臂；crossSectionVertices 计数前后各 2 mm 的有限材料带。
            # 1.25 倍半宽仅是当前同源 LBS 候选的工程规则，不是解剖范围或无碰撞证明。
            radius = float(np.linalg.norm(local[near, 1:3], axis=1).max())
            half_width = 1.25 * radius
            if not np.isfinite(half_width) or half_width <= 0:
                raise RuntimeError("Invalid source hinge radius")
            parameter = np.clip((distance+half_width)/(2*half_width), 0, 1)
            fractions.append(parameter*parameter*(3-2*parameter))
            fields.append({"joint": names[joint], "applied": finger != "thumb" or segment == 2,
                           "radiusMeters": radius, "halfWidthMeters": half_width,
                           "crossSectionVertices": int(near.sum())})
        proximal, distal = fractions
        if finger == "thumb":
            proximal = np.divide(before[:, joints[1]]+before[:, joints[2]], mass,
                                 out=np.zeros_like(mass), where=mass > 0)
        result[:, joints[0]] = mass*(1-proximal)
        result[:, joints[1]] = mass*proximal*(1-distal)
        result[:, joints[2]] = mass*proximal*distal
    if (not np.isfinite(result).all() or np.min(result) < 0
            or np.max(result) > 1+2e-6 or np.max(np.count_nonzero(result, axis=1)) > 4
            or np.max(np.abs(result.sum(axis=1)-before.sum(axis=1))) > 1e-12):
        raise RuntimeError("Interphalangeal field cannot be stored without losing influences")
    # ponytail: 原 Float 总量可略超 1；显式采用 Blender 的 [0,1] 存储值并逐项回读，不把保存前字段当成作者事实。
    stored = np.clip(result, 0, 1).astype(np.float32)
    groups = {group.name: group for group in hand.vertex_groups}
    changed = np.flatnonzero(np.any(stored.astype(np.float64) != before, axis=1))
    for index in changed:
        for column in np.flatnonzero((before[index] > 0) | (stored[index] > 0)):
            name, weight = names[column], float(stored[index, column])
            if weight:
                group = groups.get(name)
                if group is None:
                    group = hand.vertex_groups.new(name=name)
                    groups[name] = group
                group.add([int(index)], weight, "REPLACE")
            else:
                groups[name].remove([int(index)])
    actual = np.zeros_like(stored)
    for vertex in hand.data.vertices:
        for value in vertex.groups:
            if value.weight > 0:
                actual[vertex.index, lookup[hand.vertex_groups[value.group].name]] = value.weight
    if not np.array_equal(actual, stored) or np.max(np.abs(actual.sum(axis=1, dtype=np.float64)-1)) > 2e-6:
        raise RuntimeError("Stored interphalangeal field differs from its intended Float values")
    return {"method": "Post-rest compact cubic shaft-angle-bisector interphalangeal field",
            "scope": "Engineering LBS field; radius factor 1.25 is not a physiological parameter or a collision certificate.",
            "hinges": sum(value["applied"] for value in fields), "fields": fields,
            "changedVertices": len(changed), "maximumInfluences": int(np.count_nonzero(actual, axis=1).max()),
            "maximumStorageAdjustment": float(np.abs(result-actual).max()),
            "storedWeightSHA256": hashlib.sha256(actual.astype("<f4").tobytes()).hexdigest(),
            "boneNames": names, "sourceTopologyUnchanged": True, "nativeImportVerified": False}


def fit_finger_axes(hand,side):
    ratio=HAND_SCALE/HAND_LEGACY_SCALE
    tree=BVHTree.FromPolygons([v.co for v in hand.data.vertices],[list(f.vertices) for f in hand.data.polygons])
    def interval(x,y):
        low=tree.ray_cast(Vector((x,y,-.06)),Vector((0,0,1)),.15)[0]
        high=tree.ray_cast(Vector((x,y,.08)),Vector((0,0,-1)),.15)[0]
        if low is None or high is None or high.z-low.z<.002:
            raise RuntimeError(f"Finger axis lies outside real skin: {side}, {x:.5f}, {y:.5f}")
        return low.z,high.z
    fitted={};clearances=[]
    for finger,landmarks in FINGERS.items():
        points=[]
        for x,y,_ in landmarks:
            x*=ratio*(1 if side=="r" else -1)
            y*=ratio
            low,high=interval(x,y)
            points.append(Vector((x,y,(low+high)*.5)))
        for a,b in zip(points,points[1:]):
            for n in range(13):
                p=a.lerp(b,n/12)
                low,high=interval(p.x,p.y)
                clearance=min(p.z-low,high-p.z)
                if clearance<.0005:raise RuntimeError(f"{side}/{finger}: shaft is not inside its skin tube")
                clearances.append(clearance)
        fitted[finger]=points
    HAND_FITS[side]={"unposedBlenderCenters":{finger:[list(p) for p in points] for finger,points in fitted.items()},"shaftSamples":len(clearances),"minimumShaftSkinClearanceM":min(clearances)}
    return fitted


def bind_legacy_hand(hand,side,origin,chains,positions):
    def ease(value):
        t=max(0,min(1,value));return t*t*(3-2*t)
    ratio=HAND_SCALE/HAND_LEGACY_SCALE
    wrist=RIG.data.bones["hand_"+side].head_local
    groups={name:hand.vertex_groups.new(name=name) for name in ["forearm_"+side,"hand_"+side,*(name for chain in chains.values() for name in chain)]}
    names=list(groups);columns={name:n for n,name in enumerate(names)}
    field=np.zeros((len(hand.data.vertices),len(names)),dtype=np.float64)
    pinned=np.zeros(len(hand.data.vertices),dtype=bool)
    for vertex in hand.data.vertices:
        best=None
        for finger,points in positions.items():
            cumulative=0
            for segment,(a,b) in enumerate(zip(points,points[1:])):
                delta=b-a
                projected=(vertex.co-a).dot(delta)/delta.length_squared
                t=max(0,min(1,projected))
                distance=(vertex.co-(a+delta*t)).length_squared
                candidate=(distance,finger,cumulative+projected*delta.length)
                if best is None or candidate[0]<best[0]:best=candidate
                cumulative+=delta.length
        _,finger,travel=best
        points=positions[finger];lengths=[(b-a).length for a,b in zip(points,points[1:])]
        amount=ease(travel/(.016*ratio))
        if vertex.co.y<origin.y-.002*ratio and finger!="thumb":amount=0
        weights={"hand_"+side:1-amount}
        joints=[lengths[0],lengths[0]+lengths[1]]
        second=ease((travel-(joints[0]-.006*ratio))/(.012*ratio))
        third=ease((travel-(joints[1]-.005*ratio))/(.010*ratio))
        values=[1-second,second*(1-third),third]
        for name,value in zip(chains[finger],values):
            weights[name]=value*amount
        # The source includes a forearm stump. It follows the forearm, while the
        # actual narrow wrist section pivots with hand_l/r.
        hand_amount=ease((vertex.co.y-wrist.y+.008*ratio)/(.016*ratio))
        weights={name:value*hand_amount for name,value in weights.items()}
        weights["forearm_"+side]=1-hand_amount
        for name,value in weights.items():field[vertex.index,columns[name]]=value
        pinned[vertex.index]=(vertex.co.y<origin.y-.003*ratio or (third>.9999 and travel>joints[1]+.009*ratio))
    # Smooth through actual surface adjacency, never across the gap between digits.
    # This removes categorical nearest-axis seams in the thumb web and palm.
    rows=[];cols=[];factors=[]
    for edge in hand.data.edges:
        a,b=edge.vertices
        factor=1/max(.0003*ratio,(hand.data.vertices[a].co-hand.data.vertices[b].co).length)
        rows.extend((a,b));cols.extend((b,a));factors.extend((factor,factor))
    rows=np.asarray(rows);cols=np.asarray(cols);factors=np.asarray(factors)
    degree=np.bincount(rows,weights=factors,minlength=len(field))
    for _ in range(12):
        neighbor=np.zeros_like(field)
        np.add.at(neighbor,rows,field[cols]*factors[:,None])
        average=neighbor/np.maximum(degree[:,None],1e-12)
        field[~pinned]=field[~pinned]*.30+average[~pinned]*.70
    # glTF uses four influences; choose and normalize them explicitly.
    for index,values in enumerate(field):
        chosen=np.argsort(values)[-4:]
        total=float(values[chosen].sum())
        if total<=0:raise RuntimeError("Empty smoothed skin weights")
        for column in chosen:
            weight=float(values[column])/total
            if weight>1e-6:groups[names[column]].add([index],min(1.0,weight),"REPLACE")
    hand.parent=RIG
    mod=hand.modifiers.new("Performer deformation","ARMATURE");mod.object=RIG;mod.use_deform_preserve_volume=True
    ensure_weights(hand)


def add_contact_markers(hands,chains,update_existing=False):
    contacts={}
    active(RIG)
    bpy.ops.object.mode_set(mode="EDIT")
    for side,hand in hands.items():
        contacts[side]={}
        for finger,names in chains[side].items():
            bone=RIG.data.edit_bones[names[-1]]
            # Pad is sampled from the final skinned anatomical surface, not the bone tip.
            # The closest underside to the distal tip is stable under rigid distal motion.
            dorsal=bone.matrix.to_3x3().col[2].normalized() if CALIBRATED_HAND_TEMPLATE is not None else Vector((0,0,1))
            target=bone.tail.copy()-dorsal*.0045
            eligible=[]
            group=hand.vertex_groups[names[-1]].index
            for v in hand.data.vertices:
                weight=sum(g.weight for g in v.groups if g.group==group)
                if weight>.99999 and v.normal.dot(dorsal)<-.10:
                    eligible.append((v.index,v.co.copy()))
            if not eligible:
                raise RuntimeError("No anatomical pad surface: "+finger+" "+side)
            vertex_index,pad=min(eligible,key=lambda pair:(pair[1]-target).length_squared)
            # Marker is a non-deforming bone: exported glTF child of distal phalanx.
            marker_name=f"{finger}_tip_{side}"
            marker=RIG.data.edit_bones.get(marker_name)
            if marker is not None:
                if not update_existing:raise RuntimeError("Contact marker already exists: "+marker_name)
                marker.head=pad;marker.tail=pad+Vector((0,.002,0));marker.parent=bone;marker.use_deform=False
            else:marker=add_bone(marker_name,pad,pad+Vector((0,.002,0)),names[-1],False)
            contacts[side][finger]={"chain":names,"tip":marker.name,"padBlender":list(pad),"normalBlender":list(hand.data.vertices[vertex_index].normal),"sourceVertexIndex":vertex_index,"sourceMesh":hand.name}
    bpy.ops.object.mode_set(mode="OBJECT")
    return contacts


def add_foot_markers():
    shoe=bpy.data.objects["Performer_Loafer_r"]
    tree=BVHTree.FromPolygons([v.co for v in shoe.data.vertices],[list(f.vertices) for f in shoe.data.polygons])
    ymin=min(v.co.y for v in shoe.data.vertices);ymax=max(v.co.y for v in shoe.data.vertices)
    zmin=min(v.co.z for v in shoe.data.vertices)
    points={}
    for name,fraction in (("heel_r",.12),("pedal_contact_r",.74)):
        y=ymin+(ymax-ymin)*fraction
        section=[v.co.x for v in shoe.data.vertices if abs(v.co.y-y)<.02]
        x=(min(section)+max(section))*.5
        point,normal,_,_=tree.ray_cast(Vector((x,y,zmin-.05)),Vector((0,0,1)),.2)
        if point is None or normal.z>-.5:raise RuntimeError("Foot marker did not hit the actual outsole")
        points[name]={"pointBlender":list(point),"normalBlender":list(normal),"sourceMesh":shoe.name}
    active(RIG);bpy.ops.object.mode_set(mode="EDIT")
    for name,item in points.items():
        point=Vector(item["pointBlender"])
        add_bone(name,point,point+Vector((0,0,.003)),"foot_r",False)
    bpy.ops.object.mode_set(mode="OBJECT")
    return points


def curve_mesh(name,points,radius,mat,bone):
    curve=bpy.data.curves.new(name,"CURVE")
    curve.dimensions="3D"
    curve.resolution_u=4
    curve.bevel_depth=radius
    curve.bevel_resolution=3
    spline=curve.splines.new("BEZIER")
    spline.bezier_points.add(len(points)-1)
    for point,co in zip(spline.bezier_points,points):
        point.co=co;point.handle_left_type="AUTO";point.handle_right_type="AUTO"
    if name.startswith("Hair fiber"):
        for n,point in enumerate(spline.bezier_points):point.radius=.18+.82*math.sin(math.pi*n/(len(points)-1))**.4
    obj=bpy.data.objects.new(name,curve)
    bpy.context.collection.objects.link(obj)
    active(obj);bpy.ops.object.convert(target="MESH")
    obj=bpy.context.object
    # Curve conversion localizes the generated UV layer name. A fixed name
    # keeps joined footwear identical across Blender interface languages.
    for index,layer in enumerate(obj.data.uv_layers):
        layer.name="FootwearSurface" if index==0 else f"FootwearSurface{index}"
    obj.data.materials.append(mat);smooth(obj);rigid_bind(obj,bone)
    return obj


def vertex_color_material(name,roughness=.5):
    mat=material(name,(1,1,1),roughness)
    node=mat.node_tree.nodes.new("ShaderNodeVertexColor")
    node.layer_name="Tint"
    shader=next(n for n in mat.node_tree.nodes if n.type=="BSDF_PRINCIPLED")
    mat.node_tree.links.new(node.outputs["Color"],shader.inputs["Base Color"])
    return mat


def point_colors(obj,colors):
    layer=obj.data.color_attributes.get("Tint") or obj.data.color_attributes.new(name="Tint",type="FLOAT_COLOR",domain="POINT")
    for datum,color in zip(layer.data,colors):datum.color=(*color,1)
    obj.data.color_attributes.active_color=layer


def make_eye_material():
    # A procedural, packed circular iris avoids polygon-shaped pupils. This is
    # authored texture math, with no photographs, generated imagery or downloads.
    size=256
    yy,xx=np.mgrid[0:size,0:size].astype(np.float64)
    x=(xx+.5)/size-.5;y=(yy+.5)/size-.5
    y+=.0015/.034
    radius=np.sqrt(x*x+y*y);angle=np.arctan2(y,x)
    iris_radius=.0061/.034;pupil_radius=.0026/.034
    t=np.clip(radius/iris_radius,0,1)
    spokes=.5+.5*np.sin(angle*49+np.sin(angle*17)*.7+t*22)
    rays=.5+.5*np.sin(angle*103+t*11)
    color=np.empty((size,size,4),dtype=np.float32)
    color[:,:,:3]=np.array((.85,.835,.80))
    iris=np.stack((.24+.095*spokes+.035*rays,.14+.075*spokes+.023*rays,.075+.043*spokes+.015*rays),axis=-1)
    limbal=1-.57*np.clip((t-.86)/.14,0,1)
    iris*=limbal[:,:,None]
    mask=np.clip((iris_radius-radius)*size+1,0,1)
    color[:,:,:3]=color[:,:,:3]*(1-mask[:,:,None])+iris*mask[:,:,None]
    pupil=np.clip((pupil_radius-radius)*size+1,0,1)
    color[:,:,:3]=color[:,:,:3]*(1-pupil[:,:,None])+np.array((.012,.009,.007))*pupil[:,:,None]
    color[:,:,3]=1
    image=bpy.data.images.new("Authored hazel iris",width=size,height=size,alpha=True)
    image.colorspace_settings.name="sRGB"
    image.pixels.foreach_set(color.reshape(-1))
    image.pack()
    mat=material("Soft sclera and hazel iris",(1,1,1),.22)
    shader=next(n for n in mat.node_tree.nodes if n.type=="BSDF_PRINCIPLED")
    shader.inputs["Coat Weight"].default_value=.18
    shader.inputs["Coat Roughness"].default_value=.15
    texture=mat.node_tree.nodes.new("ShaderNodeTexImage");texture.image=image
    mat.node_tree.links.new(texture.outputs["Color"],shader.inputs["Base Color"])
    return mat


def scalp_density(source):
    x,y,z=source
    t=max(0,min(1,(y-.015)/.085));front=t*t*(3-2*t)
    line=1.636+.095*front+.008*(x/.08)**2*front
    density=max(0,min(1,(z-line)/.012))
    # A coherent side fade leaves the whole ear clear. An oval ear mask
    # previously cleared scalp above the ear yet missed the recessed concha.
    side=max(0,min(1,(abs(x)-.062)/.009))
    side*=max(0,min(1,(y+.060)/.030))*max(0,min(1,(.100-y)/.025))
    side_fade=max(0,min(1,(z-1.704)/.017));side_fade=side_fade*side_fade*(3-2*side_fade)
    density*=1-side*(1-side_fade)
    helix=max(0,min(1,(abs(x)-.092)/.007))*max(0,min(1,(1.720-z)/.010))
    if -.030<y<.060:density*=1-helix
    return density*density*(3-2*density)


def tint_face(body):
    inverse=HEAD_XFORM.inverted()
    colors=[]; finishes=[]
    source_points=[inverse@vertex.co for vertex in body.data.vertices]
    nose=max((point for point in source_points if abs(point.x)<.018 and 1.64<point.z<1.69),key=lambda point:point.y)
    base=np.array((.52,.285,.185))
    eye_centers=[inverse@RIG.data.bones["eye_"+side].head_local for side in ("l","r")]
    for vertex in body.data.vertices:
        x,y,z=inverse@vertex.co
        def gaussian(cx,cy,cz,sx,sy,sz):
            return math.exp(-.5*((x-cx)/sx)**2-.5*((y-cy)/sy)**2-.5*((z-cz)/sz)**2)
        cheeks=gaussian(-.046,.105,1.665,.024,.04,.022)+gaussian(.046,.105,1.665,.024,.04,.022)
        ears=gaussian(-.079,.019,1.671,.016,.04,.038)+gaussian(.079,.019,1.671,.016,.04,.038)
        upper_lip=gaussian(0,.148,1.616,.023,.019,.0027)
        lower_lip=gaussian(0,.147,1.606,.024,.019,.0032)
        eyes=sum(gaussian(center.x,center.y+.012,center.z,.022,.024,.010) for center in eye_centers)
        jaw=gaussian(0,.09,1.598,.052,.034,.026)
        nose_tip=gaussian(nose.x,nose.y,nose.z,.016,.024,.016)
        forehead=gaussian(0,.099,1.740,.040,.045,.030)
        color=base+np.array((.046,-.015,-.008))*cheeks+np.array((.060,-.015,-.007))*ears
        color=color*(1-.88*upper_lip)+np.array((.30,.120,.115))*(.88*upper_lip)
        color=color*(1-.82*lower_lip)+np.array((.40,.180,.160))*(.82*lower_lip)
        color+=np.array((-.037,-.028,-.013))*eyes+np.array((-.017,-.005,.010))*jaw
        color+=np.array((.020,-.006,-.004))*nose_tip+np.array((.008,.005,-.002))*forehead
        finishes.append(float(np.clip(.68-.105*nose_tip-.065*forehead-.17*max(upper_lip,lower_lip)-.025*eyes,.46,.70)))
        density=scalp_density((x,y,z))
        hair=np.array((.0085,.0055,.0038))*(1+.12*math.sin(x*735+y*521+z*159))
        color=color*(1-density)+hair*density
        colors.append(np.clip(color,0,1))
    face_material=vertex_color_material("Subtle facial skin tones",.68)
    shader=next(n for n in face_material.node_tree.nodes if n.type=="BSDF_PRINCIPLED")
    shader.inputs["Specular IOR Level"].default_value=.28
    scalp_material=vertex_color_material("Matte short-hair scalp",.94)
    scalp_shader=next(n for n in scalp_material.node_tree.nodes if n.type=="BSDF_PRINCIPLED")
    scalp_shader.inputs["Specular IOR Level"].default_value=.10
    body.data.materials.clear();body.data.materials.append(face_material);body.data.materials.append(scalp_material)
    for polygon in body.data.polygons:
        density=sum(scalp_density(inverse@body.data.vertices[i].co) for i in polygon.vertices)/len(polygon.vertices)
        polygon.material_index=1 if density>.4 else 0
    point_colors(body,colors)
    import importlib.util
    spec=importlib.util.spec_from_file_location("performer_surfaces",Path(__file__).with_name("refine_performer_surfaces.py"))
    surfaces=importlib.util.module_from_spec(spec);spec.loader.exec_module(surfaces)
    finish=surfaces.assign_roughness_texture(body,face_material,finishes,"Authored facial finish zones")
    body["facialOpticalZones"]=json.dumps(finish|{"sourceNoseCenter":list(nose),"zones":["lips","nose","forehead","eyelids","cheeks","ears"]})


def tapered_strand(vertices,faces,points,normals,radius):
    # Tiny tapered triangular tubes give a natural irregular silhouette without
    # transparent hair cards or a large solid cap.
    start=len(vertices)
    axis=(points[-1]-points[0]).normalized()
    lateral=axis.cross(normals[0]).normalized()
    if lateral.length<.01:lateral=axis.cross(Vector((1,0,0))).normalized()
    tangent=axis.cross(lateral).normalized()
    for point,width in ((points[0],radius),(points[1],radius*.70)):
        for side in range(3):
            angle=2*math.pi*side/3
            vertices.append(point+lateral*math.cos(angle)*width+tangent*math.sin(angle)*width)
    vertices.append(points[2])
    for side in range(3):
        nxt=(side+1)%3
        faces.append((start+side,start+nxt,start+3+nxt,start+3+side))
        faces.append((start+3+side,start+3+nxt,start+6))


def make_eyebrows(body,centers,mat):
    surface=BVHTree.FromPolygons([v.co for v in body.data.vertices],[list(f.vertices) for f in body.data.polygons])
    inverse=HEAD_XFORM.inverted();rotation=HEAD_XFORM.to_3x3()
    rng=np.random.default_rng(87135)
    result=[]
    for side,center in centers.items():
        local=inverse@center;sign=-1 if local.x<0 else 1
        vertices=[];faces=[]
        for _ in range(180):
            u=float(rng.beta(1.45,1.9))
            x=local.x+sign*(-.016+.034*u)
            z=local.z+.015+.004*math.sin(math.pi*u)-.002*u+float(rng.normal(0,.0008))*(.3+math.sin(math.pi*u))
            length=float(rng.uniform(.0022,.0040))*(1-.30*u)
            points=[];normals=[]
            for step in (0,.52,1):
                px=x+sign*length*.62*step
                pz=z+length*.75*step
                origin=HEAD_XFORM@Vector((px,local.y+.08,pz))
                hit,normal,_,_=surface.ray_cast(origin,rotation@Vector((0,-1,0)),.15)
                if hit is None:break
                points.append(hit+normal*(.00009+.00010*math.sin(math.pi*step)))
                normals.append(normal)
            if len(points)==3:
                tapered_strand(vertices,faces,points,normals,float(rng.uniform(.00010,.00017))*(.5+.5*math.sin(math.pi*u)))
        obj=make_mesh("Performer_Brow_"+side,vertices,faces,mat);rigid_bind(obj,"head")
        obj.shape_key_add(name="Basis",from_mix=False)
        key=obj.shape_key_add(name="brow_up",from_mix=False);key.value=0
        up=rotation@Vector((0,0,.004))
        for vertex in key.data:vertex.co+=up
        result.append(obj)
    return result


def source_eye_pivots(source,eyes):
    """Recover the CC0 author's globe origin; the iris makes a vertex mean biased."""
    result={}
    for eye in eyes:
        side=eye.name[-1]
        original=load_object(source,"GEO-body_male_realistic.eye."+side.upper())
        reference=np.array([tuple(v.co) for v in original.data.vertices],dtype=np.float64)
        actual=np.array([tuple(eye.matrix_world@v.co) for v in eye.data.vertices],dtype=np.float64)
        if len(reference)!=len(actual):
            raise RuntimeError("Eye topology no longer corresponds to the original source")
        homogeneous=np.column_stack((reference,np.ones(len(reference))))
        coefficients=np.linalg.lstsq(homogeneous,actual,rcond=None)[0]
        error=float(np.linalg.norm(homogeneous@coefficients-actual,axis=1).max())
        if error>.000002:
            raise RuntimeError("Original eye origin mapping is ambiguous: "+str(error))
        result[side]={"sourceObject":original.name.split(".00")[0],
            "sourceVertexCount":len(reference),"maxAffineMappingErrorM":error,
            "originBlender":coefficients[3].tolist(),
            "vertexMeanBlender":actual.mean(axis=0).tolist(),
            "sourceToBlenderMatrix":np.vstack((coefficients.T,[0,0,0,1])).tolist(),
            "sourceToCanonicalBodyMatrix":[list(row) for row in
                Matrix.Rotation(math.pi,4,"Z")@Matrix.Translation(Vector((2.2947542667,0,0)))@original.matrix_world]}
        data=original.data
        bpy.data.objects.remove(original,do_unlink=True)
        if data.users==0:bpy.data.meshes.remove(data)
    return result


def make_face(body,eyes,eye_pivots):
    eyemat=make_eye_material()
    hairmat=material("Deep chestnut hair",(.012,.008,.005),.90)
    hair_shader=next(n for n in hairmat.node_tree.nodes if n.type=="BSDF_PRINCIPLED")
    hair_shader.inputs["Specular IOR Level"].default_value=.15
    browmat=material("Fine eyebrow hairs",(.022,.013,.009),.88)
    for eye in eyes:
        center=sum((v.co for v in eye.data.vertices),Vector())/len(eye.data.vertices)
        eye.data.materials.clear();eye.data.materials.append(eyemat)
        uv=eye.data.uv_layers.active or eye.data.uv_layers.new(name="Iris")
        inverse_rotation=HEAD_XFORM.to_3x3().inverted()
        for face in eye.data.polygons:face.material_index=0
        for loop in eye.data.loops:
            co=inverse_rotation@(eye.data.vertices[loop.vertex_index].co-center)
            uv.data[loop.index].uv=(.5+co.x/.034,.5+co.z/.034)
        side=eye.name[-1]
        active(RIG);bpy.ops.object.mode_set(mode="EDIT")
        pivot=Vector(eye_pivots[side]["originBlender"])
        add_bone("eye_"+side,pivot,pivot+HEAD_XFORM.to_3x3()@Vector((0,.015,0)),"head")
        eye["rotationPivotEvidence"]=json.dumps(eye_pivots[side])
        bpy.ops.object.mode_set(mode="OBJECT")
        eye.vertex_groups.clear()
        group=eye.vertex_groups.new(name="eye_"+side)
        group.add(list(range(len(eye.data.vertices))),1,"REPLACE")

    # Hair uses the real cranial surface. It is not a spherical helmet primitive.
    inverse=HEAD_XFORM.inverted()
    def in_hair(co):
        return scalp_density(inverse@co)>.001
    # The scalp itself stays part of the actual head. This temporary surface
    # only places individual fibers; no offset cap is rendered or exported.
    hair=subset(body,"Scalp sampling surface",in_hair,hairmat,0,0,False)
    hair.vertex_groups.clear()
    group=hair.vertex_groups.new(name="head")
    group.add(list(range(len(hair.data.vertices))),1,"REPLACE")
    hair_fibers=add_hair_fibers(hair,hairmat)
    bpy.data.objects.remove(hair,do_unlink=True)
    hair_fibers.name="Performer_Hair"
    tint_face(body)

    body.shape_key_add(name="Basis",from_mix=False)
    for name in ("blink_l","blink_r","brow_up","jaw_open"):
        key=body.shape_key_add(name=name,from_mix=False)
        key.value=0
    # Eyelid displacements remain local to the sculpted orbital rings.
    centers={}
    for eye in eyes:
        centers[eye.name[-1]]=sum((v.co for v in eye.data.vertices),Vector())/len(eye.data.vertices)
    for side,center in centers.items():
        key=body.data.shape_keys.key_blocks["blink_"+side]
        for v in body.data.vertices:
            co=v.co
            relative=HEAD_XFORM.to_3x3().inverted()@(co-center)
            dx=relative.x/.021;dz=relative.z/.014
            if abs(dx)<1.1 and abs(dz)<1.35 and relative.y>.002:
                strength=max(0,1-dx*dx)**.5
                amount=(-.009 if dz>0 else .005)*strength*max(0,1-abs(abs(dz)-.35))
                key.data[v.index].co+=HEAD_XFORM.to_3x3()@Vector((0,0,amount))
        eye["lookControl"]="eye_"+side

    brow=body.data.shape_keys.key_blocks["brow_up"]
    jaw=body.data.shape_keys.key_blocks["jaw_open"]
    for v in body.data.vertices:
        co=v.co
        for center in centers.values():
            if abs(co.x-center.x)<.035 and center.z+.014<co.z<center.z+.045 and co.y>center.y:
                brow.data[v.index].co.z += .004*max(0,1-abs(co.x-center.x)/.035)
        local=HEAD_XFORM.inverted()@co
        if 1.585<local.z<1.637 and abs(local.x)<.052 and local.y>.085:
            weight=max(0,1-abs(local.x)/.06)*max(0,1-abs(local.z-1.607)/.035)
            jaw.data[v.index].co+=HEAD_XFORM.to_3x3()@Vector((0,-.002*weight,-.009*weight))
    eyebrows=make_eyebrows(body,centers,browmat)
    return [hair_fibers,*eyebrows]


def add_hair_fibers(hair,mat):
    mesh=hair.data
    # Geodesic distance from the actual hairline controls a soft density fade.
    counts={};adjacency=[[] for _ in mesh.vertices]
    for face in mesh.polygons:
        for a,b in zip(face.vertices,(*face.vertices[1:],face.vertices[0])):
            edge=tuple(sorted((a,b)));counts[edge]=counts.get(edge,0)+1
    for edge in mesh.edges:
        a,b=edge.vertices;length=(mesh.vertices[a].co-mesh.vertices[b].co).length
        adjacency[a].append((b,length));adjacency[b].append((a,length))
    distance=[float("inf")]*len(mesh.vertices);queue=[]
    for (a,b),count in counts.items():
        if count==1:
            for vertex in (a,b):
                if distance[vertex]!=0:
                    distance[vertex]=0;heapq.heappush(queue,(0,vertex))
    while queue:
        dist,index=heapq.heappop(queue)
        if dist!=distance[index]:continue
        for other,length in adjacency[index]:
            candidate=dist+length
            if candidate<distance[other]:
                distance[other]=candidate;heapq.heappush(queue,(candidate,other))
    rng=np.random.default_rng(32471)
    colors=[]
    for vertex,dist in zip(mesh.vertices,distance):
        t=max(0,min(1,dist/.007));t=t*t*(3-2*t)
        # Leave a narrow visible scalp transition rather than a hard cap edge.
        tint=np.array((.50,.273,.176))*(1-t)+np.array((.019,.012,.008))*t
        colors.append(tint)
    point_colors(hair,colors)
    mesh.calc_loop_triangles()
    triangles=list(mesh.loop_triangles)
    areas=np.array([tri.area for tri in triangles],dtype=np.float64);areas/=areas.sum()
    picks=rng.choice(len(triangles),size=8500,p=areas)
    inverse=HEAD_XFORM.inverted();rotation=HEAD_XFORM.to_3x3()
    vertices=[];faces=[]
    for pick in picks:
        tri=triangles[int(pick)]
        weights=rng.uniform(0,1,2)
        if weights.sum()>1:weights=1-weights
        weights=(1-float(weights.sum()),float(weights[0]),float(weights[1]))
        indices=tri.vertices
        point=sum((mesh.vertices[i].co*w for i,w in zip(indices,weights)),Vector())
        normal=sum((mesh.vertices[i].normal*w for i,w in zip(indices,weights)),Vector()).normalized()
        boundary=sum(distance[i]*w for i,w in zip(indices,weights))
        density=max(0,min(1,boundary/.006))
        if float(rng.uniform())>density:continue
        source=inverse@point
        crown=max(0,min(1,(source.z-1.695)/.09))
        length=float(rng.uniform(.0015,.0031))*(.55+crown*.95)*(.45+.55*density)
        flow=rotation@Vector((-.45,-.7,.06))
        tangent=flow-normal*flow.dot(normal)
        if tangent.length<.001:tangent=normal.cross(rotation@Vector((1,0,0)))
        tangent.normalize()
        # Short irregular tufts follow the scalp with a slight lifted crown.
        direction=(normal*(.65-.20*crown)+tangent*(.45+.20*crown)).normalized()
        jitter=rotation@Vector((float(rng.uniform(-.18,.18)),float(rng.uniform(-.18,.18)),float(rng.uniform(-.08,.08))))
        direction=(direction+jitter).normalized()
        root=point-normal*.00010
        middle=root+direction*length*.50
        tip=root+direction*length+normal*length*.10
        tapered_strand(vertices,faces,(root,middle,tip),(normal,normal,normal),float(rng.uniform(.00010,.00017)))
    fibers=make_mesh("Performer_ShortHair",vertices,faces,mat)
    rigid_bind(fibers,"head")
    return fibers


def boundary_rings(obj):
    counts={}
    for face in obj.data.polygons:
        for a,b in zip(face.vertices,(*face.vertices[1:],face.vertices[0])):
            edge=tuple(sorted((a,b)));counts[edge]=counts.get(edge,0)+1
    adjacency={}
    for (a,b),count in counts.items():
        if count==1:
            adjacency.setdefault(a,[]).append(b);adjacency.setdefault(b,[]).append(a)
    visited=set();rings=[]
    for start in adjacency:
        if start in visited:continue
        ring=[];previous=None;current=start
        while current not in visited:
            if len(adjacency[current])!=2:raise RuntimeError("Garment boundary is not a closed ring")
            visited.add(current);ring.append(current)
            next_vertex=next(v for v in adjacency[current] if v!=previous)
            previous,current=current,next_vertex
        if current!=start:raise RuntimeError("Garment boundary is branched")
        rings.append(ring)
    return rings


def nearest_boundary(obj,point):
    return min(boundary_rings(obj),key=lambda ring:(sum((obj.data.vertices[i].co for i in ring),Vector())/len(ring)-point).length_squared)


def ring_faces(count,rows):
    return [(r*count+n,r*count+(n+1)%count,(r+1)*count+(n+1)%count,(r+1)*count+n) for r in range(rows-1) for n in range(count)]


def orient_tube(obj,center,axis):
    score=0
    for face in obj.data.polygons:
        radial=face.center-center;radial-=axis*radial.dot(axis)
        score+=face.normal.dot(radial)
    if score<0:
        bm=bmesh.new();bm.from_mesh(obj.data)
        bmesh.ops.reverse_faces(bm,faces=list(bm.faces));bm.to_mesh(obj.data);bm.free()
        obj.data.update()


def wrist_garment_weights(weights,side):
    result={}
    for name,amount in weights.items():
        target="hand_"+side if name.startswith(tuple(finger+"_" for finger in FINGERS)) else name
        result[target]=result.get(target,0)+amount
    return result


def make_cuffs(hands):
    mat=material("Ribbed cuffs",(.024,.031,.036),.86)
    sweater=bpy.data.objects["Performer_Sweater"]
    result=[]
    for side,hand in hands.items():
        wrist=RIG.data.bones["hand_"+side].head_local
        sweater_before=[vertex.co.copy() for vertex in sweater.data.vertices]
        surface_rays=0;surface_hits=0;support_adjustments=0
        direction=(RIG.data.bones["forearm_"+side].tail_local-RIG.data.bones["forearm_"+side].head_local).normalized()
        forward=(RIG.data.bones["hand_"+side].tail_local-wrist).normalized()
        ring=nearest_boundary(sweater,wrist)
        original=[sweater.data.vertices[i].co.copy() for i in ring]
        rays=[(p-wrist-direction*(p-wrist).dot(direction)).normalized() for p in original]
        ends=[(p-wrist).dot(direction) for p in original]
        start_offset=min(-.050,min((v.co-wrist).dot(direction) for v in hand.data.vertices)-.005)
        # Make the authored sleeve's actual edge a smooth transverse seam.
        # Spread its displacement over 14 cm to avoid collapsing mesh rows.
        for vertex in sweater.data.vertices:
            delta=vertex.co-wrist
            if delta.length>.17:continue
            along=delta.dot(direction);radial=delta-direction*along
            if radial.length<.001:continue
            ray=radial.normalized()
            index=max(range(len(rays)),key=lambda n:ray.dot(rays[n]))
            t=max(0,min(1,(along-(ends[index]-.14))/.14));t=t*t*(3-2*t)
            vertex.co+=direction*(start_offset-ends[index])*t
        for index,point in zip(ring,original):
            radial=point-wrist-direction*(point-wrist).dot(direction)
            sweater.data.vertices[index].co=wrist+direction*start_offset+radial
        sweater.data.update()
        start=[sweater.data.vertices[i].co.copy() for i in ring]
        center=wrist+forward*.012
        rotation=direction.rotation_difference(forward)
        tree=BVHTree.FromPolygons([v.co for v in hand.data.vertices],[list(f.vertices) for f in hand.data.polygons])
        end=[]
        for ray in rays:
            radial=rotation@ray
            hit,normal,_,_=tree.ray_cast(center+radial*.09,-radial,.18)
            if hit is None:raise RuntimeError("Cuff missed the actual wrist surface")
            end.append(hit+normal*.0014)
        fractions=(0,.08,.16,.26,.38,.50,.62,.74,.84,.92,.97,1)
        start_center=sum(start,Vector())/len(start)
        end_center=sum(end,Vector())/len(end)
        cuff_axis=(end_center-start_center).normalized()
        from mathutils.geometry import closest_point_on_tri
        def weights_at_face(point,face_index):
            indices=list(hand.data.polygons[face_index].vertices)
            best=None
            for k in range(1,len(indices)-1):
                tri=(indices[0],indices[k],indices[k+1])
                a,b,c=(hand.data.vertices[i].co for i in tri)
                closest=closest_point_on_tri(point,a,b,c)
                v0=b-a;v1=c-a;v2=closest-a
                d00=v0.dot(v0);d01=v0.dot(v1);d11=v1.dot(v1)
                denominator=d00*d11-d01*d01
                if abs(denominator)<1e-20:continue
                v=(d11*v2.dot(v0)-d01*v2.dot(v1))/denominator
                w=(d00*v2.dot(v1)-d01*v2.dot(v0))/denominator
                bary=[max(0,1-v-w),max(0,v),max(0,w)]
                distance=(point-closest).length_squared
                if best is None or distance<best[0]:best=(distance,tri,bary)
            if best is None:raise RuntimeError("Degenerate wrist surface triangle")
            weights={};total=sum(best[2])
            for index,amount in zip(best[1],best[2]):
                for group in hand.data.vertices[index].groups:
                    name=hand.vertex_groups[group.group].name
                    weights[name]=weights.get(name,0)+amount/total*group.weight
            return weights
        vertices=[];vertex_weights=[]
        # Match each surface sample's real skin weights. A ring-average blend
        # opens the proximal cuff when the wrist rotates over the forearm stump.
        # The sleeve seam itself retains the exact sleeve vertex and weights.
        for t in fractions:
            row_center=start_center.lerp(end_center,t)
            for index,(a,b) in enumerate(zip(start,end)):
                point=a.lerp(b,t)
                sleeve_weights={sweater.vertex_groups[g.group].name:g.weight
                    for g in sweater.data.vertices[ring[index]].groups}
                weights={name:weight*(1-t) for name,weight in sleeve_weights.items()}
                weights['hand_'+side]=weights.get('hand_'+side,0)+t
                if t>0:
                    radial=(point-row_center).normalized()
                    hit,normal,face_index,_=tree.ray_cast(row_center+radial*.16,-radial,.32)
                    surface_rays+=1
                    if hit is not None and (hit-row_center).dot(radial)>0:
                        surface_hits+=1
                        radius=(hit-row_center).dot(radial)+.0028
                        if (point-row_center).dot(radial)<radius:
                            point=row_center+radial*radius
                        weights=weights_at_face(hit,face_index)
                    # The retained forearm stump has a closed, slanted cap.
                    # Ray-fitted rings alone can cut its corner between rows.
                    # A local support envelope rounds the garment over that cap.
                    if t<.84:
                        nearby=[v for v in hand.data.vertices
                            if abs((v.co-row_center).dot(cuff_axis))<.010]
                        if nearby:
                            support=max(nearby,key=lambda v:(v.co-row_center).dot(radial))
                            radius=(support.co-row_center).dot(radial)+.0035
                            if (point-row_center).dot(radial)<radius:
                                point=row_center+radial*radius
                                support_adjustments+=1
                                weights={hand.vertex_groups[g.group].name:g.weight for g in support.groups}
                # A wrist garment follows the palm/forearm transition, not the
                # thumb weights interpolated from nearby thenar skin.
                vertices.append(point);vertex_weights.append(wrist_garment_weights(weights,side))
        count=len(ring)
        cuff=make_mesh("Performer_Cuff_"+side,vertices,ring_faces(count,len(fractions)),mat)
        orient_tube(cuff,wrist,direction)
        group_names={name for weights in vertex_weights for name in weights}
        groups={name:cuff.vertex_groups.new(name=name) for name in sorted(group_names)}
        for index,weights in enumerate(vertex_weights):
            total=sum(weights.values())
            for name,amount in weights.items():
                if amount>0:groups[name].add([index],amount/total,"REPLACE")
        cuff.data.calc_loop_triangles()
        original_points=[vertex.co.copy() for vertex in cuff.data.vertices]
        original_triangles=[tuple(triangle.vertices) for triangle in cuff.data.loop_triangles]
        original_weights=[{cuff.vertex_groups[g.group].name:g.weight for g in vertex.groups} for vertex in cuff.data.vertices]
        solid=cuff.modifiers.new("Cuff thickness","SOLIDIFY");solid.thickness=.0014
        bevel=cuff.modifiers.new("Soft knit edge","BEVEL");bevel.width=.00045;bevel.segments=2
        apply_modifiers(cuff);smooth(cuff)
        transfer_surface_weights(cuff, original_points, original_triangles, original_weights)
        cuff.parent=RIG
        modifier=cuff.modifiers.new("Performer deformation","ARMATURE");modifier.object=RIG
        moved=[(vertex.index,(vertex.co-before).length) for vertex,before in zip(sweater.data.vertices,sweater_before) if (vertex.co-before).length>1e-8]
        CUFF_FITS[side]={"sourceHand":hand.name,"sourceHandVertices":len(hand.data.vertices),
            "anatomicalSourceFrame":hand["anatomicalSourceFrame"],"sourceWristWorld":list(wrist),
            "forearmDirection":list(direction),"sourceStumpMinimumAlongForearmM":start_offset+.005,
            "sleeveSeamAlongForearmM":start_offset,"seamVertices":len(ring),
            "distalSectionWorld":list(center),"distalSurfaceRays":len(rays),
            "intermediateSurfaceRays":surface_rays,"intermediateSurfaceHits":surface_hits,
            "supportEnvelopeAdjustments":support_adjustments,
            "sweaterMovedVertices":[index for index,_ in moved],"maximumSweaterMoveM":max((distance for _,distance in moved),default=0.),
            "fit":"Actual corrected hand surface ray fits and local support envelope; source stump fully behind sleeve seam. Target offsets are authoring allowances, not measured dynamic clearances.",
            "requiredReview":"Actual exported cuff/hand intersections, forearm and wrist motion, and Helium near views"}
        result.append(cuff)
    return result



def bind_collar_neck_field(body, sweater, ring, rim):
    """Continue the real neck field through the neckline and its fabric columns."""
    # A quad with three rim vertices must connect its interior vertex to the
    # middle rim vertex. A diagonal between the two outer rim vertices bridges
    # the bent neckline and can pass through the attached collar during a tilt.
    if sweater.data.shape_keys:
        raise RuntimeError("Neckline triangulation requires the unshaped garment source")
    bm=bmesh.new();bm.from_mesh(sweater.data);bm.verts.ensure_lookup_table()
    boundary={bm.verts[i] for i in ring};split=[]
    for face in list(bm.faces):
        if len(face.verts)!=4 or sum(v in boundary for v in face.verts)!=3:continue
        vertices=list(face.verts);inside=next(i for i,v in enumerate(vertices) if v not in boundary)
        split.append([v.index for v in vertices])
        bmesh.utils.face_split(face,vertices[inside],vertices[(inside+2)%4])
    bm.normal_update();bm.to_mesh(sweater.data);bm.free();sweater.data.update()
    sweater["necklineTriangulation"]=json.dumps({"splitBoundaryQuads":split,
        "method":"Connect each three-rim-vertex quad through its interior diagonal; preserve source vertices, UV corners and boundary edges."})
    body.data.calc_loop_triangles()
    basis=body.data.shape_keys.reference_key.data if body.data.shape_keys else body.data.vertices
    points=[v.co.copy() for v in basis]
    triangles=[tuple(t.vertices) for t in body.data.loop_triangles]
    surface=BVHTree.FromPolygons(points,triangles,all_triangles=True)
    names={g.index:g.name for g in body.vertex_groups}
    skin=[{names[g.group]:g.weight for g in v.groups} for v in body.data.vertices]
    inverse=RIG.data.bones["neck"].matrix_local.inverted()
    samples=[]
    for vertex_id,point in zip(ring,rim):
        hit,_,face,distance=surface.find_nearest(point)
        if hit is None:raise RuntimeError("No neck surface for garment binding")
        ids=triangles[face];a,b,c=(points[i] for i in ids)
        uv,_,rank,_=np.linalg.lstsq(np.array([b-a,c-a]).T,np.array(hit-a),rcond=None)
        if rank!=2 or not np.isfinite(uv).all():
            raise RuntimeError("Ambiguous or non-finite source neck triangle")
        bary=np.clip((1-uv.sum(),uv[0],uv[1]),0,1);bary/=bary.sum()
        head=sum(float(t)*skin[i].get("head",0) for t,i in zip(bary,ids))
        neck=sum(float(t)*skin[i].get("neck",0) for t,i in zip(bary,ids))
        if head+neck<.999:raise RuntimeError("Collar fit is outside the neck/head field")
        local=inverse@sweater.data.vertices[vertex_id].co
        if local.y<=0:raise RuntimeError("Neckline is below its neck joint")
        samples.append((math.atan2(local.z,local.x),head/(head+neck),local.y))
    samples.sort()
    angular_gaps=[b[0]-a[0] for a,b in zip(samples,samples[1:])]+[samples[0][0]+2*math.pi-samples[-1][0]]
    if min(angular_gaps)<1e-8:
        raise RuntimeError("Neckline has ambiguous radial columns")
    samples=[(samples[-1][0]-2*math.pi,*samples[-1][1:]),*samples,
             (samples[0][0]+2*math.pi,*samples[0][1:])]
    head=sweater.vertex_groups.get("head") or sweater.vertex_groups.new(name="head")
    neck=sweater.vertex_groups["neck"];changed=[]
    for vertex in sweater.data.vertices:
        old={g.group:g.weight for g in vertex.groups}
        pool=old.get(head.index,0)+old.get(neck.index,0)
        if pool<=0:continue
        local=inverse@vertex.co
        if local.y<=0:continue
        angle=math.atan2(local.z,local.x)
        left,right=next((a,b) for a,b in zip(samples,samples[1:]) if a[0]<=angle<=b[0])
        t=(angle-left[0])/(right[0]-left[0])
        ratio=left[1]*(1-t)+right[1]*t
        seam=left[2]*(1-t)+right[2]*t
        u=max(0.,min(1.,local.y/seam));blend=u*u*(3-2*u)
        amount=pool*ratio*blend
        if abs(amount-old.get(head.index,0))<=1e-8:continue
        head.remove([vertex.index]);neck.remove([vertex.index])
        if amount>0:head.add([vertex.index],amount,"REPLACE")
        if pool-amount>0:neck.add([vertex.index],pool-amount,"REPLACE")
        changed.append(vertex.index)
    ensure_weights(sweater)
    sweater["garmentContinuousNeckBinding"]=json.dumps({
        "changedVertices":changed,
        "boundaryColumns":len(ring),
        "method":"Actual upper neck skin weights continue along each collar fabric column. An axial C1 blend with piecewise-linear circumferential weights joins the sweater neckline to the neck joint; only its existing neck/head weight pool is redistributed.",
        "scope":"Source articulation hypothesis, not cloth simulation or performance acceptance."})


def bind_collar_weights(collar, sweater, ring, fractions):
    """The ribbed collar belongs to the sweater, not the moving jaw skin."""
    deform = {bone.name for bone in RIG.data.bones if bone.use_deform}
    def vertex_weights(obj, index):
        names = {group.index: group.name for group in obj.vertex_groups}
        values = {names[g.group]: g.weight for g in obj.data.vertices[index].groups
                  if names.get(g.group) in deform and g.weight > 0}
        total = sum(values.values())
        if total <= 0:
            raise RuntimeError("Collar neighbor has no skin weights")
        return {name: value / total for name, value in values.items()}
    ring_weights = [vertex_weights(sweater, i) for i in ring]
    count = len(ring)
    if len(collar.data.vertices) != count * len(fractions):
        raise RuntimeError("Collar weights require the original parametric rings")
    # The whole fabric column shares its continuous sweater-boundary field.
    # A head-only upper rim against a rigid neck seam folds the short strip.
    assignments = [dict(weights) for _ in fractions for weights in ring_weights]
    ids = list(range(len(collar.data.vertices)))
    for group in collar.vertex_groups:
        group.remove(ids)
    groups = {name: collar.vertex_groups.get(name) or collar.vertex_groups.new(name=name)
              for name in sorted({name for values in assignments for name in values})}
    for index, values in enumerate(assignments):
        total = sum(values.values())
        for name, value in values.items():
            if value > 1e-8:
                groups[name].add([index], value / total, "REPLACE")
    ensure_weights(collar)
    return {"vertices": len(assignments), "bones": list(groups),
            "lowerEdge": "Exact sweater boundary vertex and parametric ring",
            "upperEdge": "Sweater-derived fabric weights; actual neck skin overlaps underneath"}


def make_collar(body,sweater):
    mat=material("Fine collar rib",(.016,.022,.026),.9)
    neck=RIG.data.bones["neck"];axis=(neck.tail_local-neck.head_local).normalized()
    ring=nearest_boundary(sweater,neck.tail_local)
    start=[sweater.data.vertices[i].co.copy() for i in ring]
    center=sum(start,Vector())/len(start);collar_height=.014;cut_height=.009
    end_center=center+axis*collar_height;cut_fraction=cut_height/collar_height
    # Keep the continuous neck for garment fitting. Clipping first makes lower
    # rays miss and lets a collar triangle cut across the newly exposed rim.
    shape_keys=body.data.shape_keys
    basis=shape_keys.reference_key if shape_keys else None
    source_points=basis.data if basis else body.data.vertices
    surface=BVHTree.FromPolygons([v.co for v in source_points],[list(f.vertices) for f in body.data.polygons])
    # Cut an exact hidden neck boundary, rather than dropping whole polygons
    # and leaving a jagged skin flap. The collar overlaps it by five millimetres.
    bm=bmesh.new();bm.from_mesh(body.data,use_shape_key=basis is not None,
        shape_key_index=shape_keys.key_blocks.find(basis.name) if basis else 0)
    bmesh.ops.bisect_plane(bm,geom=list(bm.verts)+list(bm.edges)+list(bm.faces),
        dist=.000001,plane_co=center+axis*cut_height,plane_no=axis,
        clear_inner=True,clear_outer=False)
    bm.normal_update();bm.to_mesh(body.data);bm.free();body.data.update()
    if max((v.co-center).dot(axis) for v in body.data.vertices)<.1:
        raise RuntimeError("Neck clipping removed the head")
    # Fit the collar to both real boundaries without changing anatomical skin
    # weights. Fabric binding stays continuous with the sweater.
    end=[]
    for point in start:
        radial=point-center;radial=(radial-axis*radial.dot(axis)).normalized()
        hit,normal,_,_=surface.ray_cast(end_center+radial*.15,-radial,.3)
        if hit is None:raise RuntimeError("Collar missed the continuous neck surface")
        end.append(hit+normal*.0013)
    bind_collar_neck_field(body,sweater,ring,end)
    # A reused source already ends at the cut plane. Make that visible boundary
    # an explicit ring: a face must not bridge a missed lower ray to an upper hit.
    fractions=(0,.12,.30,.50,cut_fraction,.70,.88,1)
    vertices=[]
    for t in fractions:
        row_center=center.lerp(end_center,t)
        for a,b in zip(start,end):
            point=a.lerp(b,t)
            if t>0:point+=axis*(collar_height*t-(point-center).dot(axis))
            relative=point-row_center
            origin=row_center+axis*relative.dot(axis)
            radial=point-origin
            if radial.length>.001:
                ray=radial.normalized()
                # The already-cut boundary has Float32 vertices. Query just inside its
                # remaining surface, keeping the authored ring on the exact cut plane.
                ray_origin=origin+(axis*.00001 if t==cut_fraction else Vector())
                hit,normal,_,_=surface.ray_cast(ray_origin+ray*.15,-ray,.3)
                if hit is not None and normal.dot(ray)>.1:
                    radius=(hit-origin).dot(ray)+.0018
                    if radius>radial.length:point=origin+ray*radius
            vertices.append(point)
    collar=make_mesh("Performer_Collar",vertices,ring_faces(len(ring),len(fractions)),mat)
    orient_tube(collar,center,axis)
    bind_collar_weights(collar, sweater, ring, fractions)
    collar.data.calc_loop_triangles()
    original_points=[vertex.co.copy() for vertex in collar.data.vertices]
    original_triangles=[tuple(triangle.vertices) for triangle in collar.data.loop_triangles]
    original_weights=[{collar.vertex_groups[g.group].name:g.weight for g in vertex.groups} for vertex in collar.data.vertices]
    solid=collar.modifiers.new("Collar thickness","SOLIDIFY");solid.thickness=.0012;solid.offset=1.0
    bevel=collar.modifiers.new("Soft collar edge","BEVEL");bevel.width=.00045;bevel.segments=2
    apply_modifiers(collar)
    transfer_surface_weights(collar, original_points, original_triangles, original_weights)
    collar.parent=RIG
    modifier=collar.modifiers.new("Performer deformation","ARMATURE");modifier.object=RIG
    return [collar]


def validate_digit_deformation(hands,contacts):
    saved={bone.name:bone.matrix_basis.copy() for bone in RIG.pose.bones}
    results=[]
    for side,hand in hands.items():
        rest=[v.co.copy() for v in hand.data.vertices]
        edges=[(e.vertices[0],e.vertices[1],(rest[e.vertices[0]]-rest[e.vertices[1]]).length) for e in hand.data.edges]
        edges=[e for e in edges if e[2]>.00025]
        for finger,item in contacts[side].items():
            for name,matrix in saved.items():RIG.pose.bones[name].matrix_basis=matrix
            for name,angle in zip(item["chain"],(-.40,-.65,-.35)):
                bone=RIG.pose.bones[name];bone.rotation_mode="XYZ";bone.rotation_euler.x=angle
            bpy.context.view_layer.update()
            evaluated=hand.evaluated_get(bpy.context.evaluated_depsgraph_get());mesh=evaluated.to_mesh()
            stretches=sorted((mesh.vertices[a].co-mesh.vertices[b].co).length/length for a,b,length in edges)
            row={"hand":side,"finger":finger,"maxEdgeStretch":stretches[-1],"p99EdgeStretch":stretches[int(len(stretches)*.99)]}
            results.append(row)
            evaluated.to_mesh_clear()
            if row["maxEdgeStretch"]>4:
                restorer={name:matrix for name,matrix in saved.items()}
                for name,matrix in restorer.items():RIG.pose.bones[name].matrix_basis=matrix
                bpy.ops.wm.save_as_mainfile(filepath=str(OUT/"skin-diagnostic-failed.blend"))
                raise RuntimeError("Finger skin tears across weight groups: "+str(row))
    for name,matrix in saved.items():RIG.pose.bones[name].matrix_basis=matrix
    bpy.context.view_layer.update()
    return results


def validate_skin_contacts(hands,contacts,foot_contacts):
    saved={bone.name:bone.matrix_basis.copy() for bone in RIG.pose.bones}
    errors=[]
    for angle in (0,.35,-.25):
        for side in hands:
            for item in contacts[side].values():
                for n,name in enumerate(item["chain"]):
                    bone=RIG.pose.bones[name];bone.rotation_mode="XYZ";bone.rotation_euler.x=angle*(.7+n*.15)
            RIG.pose.bones["hand_"+side].rotation_mode="XYZ"
            RIG.pose.bones["hand_"+side].rotation_euler.z=angle*.2
            RIG.pose.bones["forearm_"+side].rotation_mode="XYZ"
            RIG.pose.bones["forearm_"+side].rotation_euler.z=angle*.2
        bpy.context.view_layer.update()
        graph=bpy.context.evaluated_depsgraph_get()
        for side,hand in hands.items():
            evaluated=hand.evaluated_get(graph);mesh=evaluated.to_mesh()
            for finger,item in contacts[side].items():
                actual=hand.matrix_world@mesh.vertices[item["sourceVertexIndex"]].co
                marker=RIG.matrix_world@RIG.pose.bones[item["tip"]].head
                error=(actual-marker).length
                errors.append(error)
                if error>.0003:raise RuntimeError(f"Pad detached from skin: {side}/{finger}, {error:.6f} m")
            evaluated.to_mesh_clear()
    for bone in RIG.pose.bones:bone.matrix_basis=saved[bone.name]
    bpy.context.view_layer.update()
    body=bpy.data.objects["Performer_Skin"]
    for key in body.data.shape_keys.key_blocks:
        if key.name!="Basis" and key.value!=0:raise RuntimeError("Expression must be neutral at export")
    foot_errors=[]
    shoe=bpy.data.objects["Performer_Loafer_r"]
    for angle in (0,-.4,.4):
        foot=RIG.pose.bones["foot_r"];foot.rotation_mode="XYZ";foot.rotation_euler.x=angle
        bpy.context.view_layer.update()
        evaluated=shoe.evaluated_get(bpy.context.evaluated_depsgraph_get());mesh=evaluated.to_mesh()
        tree=BVHTree.FromPolygons([shoe.matrix_world@v.co for v in mesh.vertices],[list(f.vertices) for f in mesh.polygons])
        for name in foot_contacts:
            marker=RIG.matrix_world@RIG.pose.bones[name].head
            hit,_,_,distance=tree.find_nearest(marker)
            if hit is None or distance>.0001:raise RuntimeError("Foot contact marker detached from outsole")
            foot_errors.append(distance)
        evaluated.to_mesh_clear()
    for name,matrix in saved.items():RIG.pose.bones[name].matrix_basis=matrix
    bpy.context.view_layer.update()
    return {"padSamples":len(errors),"maxPadSkinErrorM":max(errors),"poses":["bind","flexion and wrist/forearm rotation","extension and wrist/forearm rotation"],"method":"Four-influence linear blend skinned mesh compared with contact markers; same skinning class as glTF","footSamples":len(foot_errors),"maxFootSurfaceErrorM":max(foot_errors),"individualFingerFlexion":validate_digit_deformation(hands,contacts)}


def gltf_world_matrices(document):
    nodes=document["nodes"]
    parents={}
    for index,node in enumerate(nodes):
        for child in node.get("children",[]):parents[child]=index
    matrices={}
    def world(index):
        if index in matrices:return matrices[index]
        n=nodes[index]
        if "matrix" in n:
            flat=n["matrix"]
            local=Matrix([[flat[c*4+r] for c in range(4)] for r in range(4)])
        else:
            q=n.get("rotation",[0,0,0,1])
            local=Matrix.LocRotScale(Vector(n.get("translation",[0,0,0])),Quaternion((q[3],q[0],q[1],q[2])),Vector(n.get("scale",[1,1,1])))
        matrices[index]=(world(parents[index])@local) if index in parents else local
        return matrices[index]
    for index in range(len(nodes)):world(index)
    return matrices,parents


def label_motion_contract(metadata):
    """Separate historical isolated skin samples from the current solver domain."""
    for hand in metadata["hands"].values():
        for finger in hand["fingers"].values():
            old=finger.pop("engineeringLimitsRelativeToBind",None)
            if old is not None:
                if "historicalIsolatedSkinTestEnvelope" in finger:
                    raise RuntimeError("Duplicate historical joint-limit metadata")
                finger["historicalIsolatedSkinTestEnvelope"]=old
            historical=finger["historicalIsolatedSkinTestEnvelope"]
            historical["scope"]=("Historical isolated skin-test envelope only; not the current solver configuration, "
                "not a medical range, and not approval of every combination or continuous path")
    metadata["motionValidation"]={
        "authority":"website/prototype/src/scene/handContact.ts",
        "entryPoints":["contactProblem","solveContactCycle"],
        "scope":"The solver source defines the current coupled candidate domain; its search bounds are not a validated motion envelope",
        "fullTrajectoryStatus":"pending independent validation for this complete asset identity",
        "evidenceAuthority":"docs/piano-performance-quality.md",
    }
    return metadata


def export_metadata(glb,contacts,foot_contacts,objects,validation):
    raw=glb.read_bytes();length,kind=struct.unpack_from("<II",raw,12)
    doc=json.loads(raw[20:20+length])
    matrices,parents=gltf_world_matrices(doc)
    names={n.get("name"):i for i,n in enumerate(doc["nodes"])}
    convert=lambda p:Vector((p[0],p[2],-p[1]))
    flatten=lambda m:[round(m[r][c],9) for c in range(4) for r in range(4)]
    bones={}
    for b in RIG.data.bones:
        if b.name not in names:raise RuntimeError("Export omitted bone "+b.name)
        i=names[b.name]
        actual=matrices[i].translation
        expected=convert(b.head_local)
        if (actual-expected).length>.0001:raise RuntimeError("Bone frame export mismatch: "+b.name)
        bones[b.name]={"headWorld":list(actual),"tailWorld":list(convert(b.tail_local)),"restWorldMatrix":flatten(matrices[i]),"parent":doc["nodes"][parents[i]].get("name") if i in parents else None}
    hands={}
    for side,fingers in contacts.items():
        hands["left" if side=="l" else "right"]={"wrist":"hand_"+side,"calibration":HAND_CALIBRATION,"anatomicalFit":HAND_FITS[side],"axes":{"length":"+Y","dorsal":"+Z","flexion":"-X relative to bind"},"fingers":{}}
        for finger,item in fingers.items():
            distal=matrices[names[item["chain"][-1]]]
            tip=matrices[names[item["tip"]]].translation
            normal=convert(item["normalBlender"]).normalized()
            local_normal=(distal.to_3x3().transposed()@normal).normalized()
            local_offset=distal.inverted()@tip
            if local_offset.z>.001:raise RuntimeError("Pad is above its fitted phalanx axis: "+finger+" "+side)
            hands["left" if side=="l" else "right"]["fingers"][finger]={"chain":item["chain"],"tip":item["tip"],"padWorld":list(tip),"padLocalOffset":list(local_offset),"padNormalWorld":list(normal),"padNormalLocal":list(local_normal),"engineeringLimitsRelativeToBind":{"mcp":{"x":[-.40,.25],"y":[-.20,.20] if finger=="thumb" else [-.10,.10],"z":[-.40,.40] if finger=="thumb" else [-.22,.22]},"pip":{"x":[-.65,.20],"y":[-.08,.08],"z":[-.08,.08]},"dip":{"x":[-.35,.25],"y":[-.08,.08],"z":[-.08,.08]},"scope":"Conservative prototype controls, not medical ranges; dynamic path combinations need runtime validation"},"padDefinition":"Actual final bind-pose mesh vertex on the distal palmar surface","sourceMesh":item["sourceMesh"],"sourceVertexIndex":item["sourceVertexIndex"]}
    foot_world=matrices[names["foot_r"]]
    feet={"right":{"bone":"foot_r","contacts":{}}}
    for name,item in foot_contacts.items():
        point=matrices[names[name]].translation
        normal=convert(item["normalBlender"]).normalized()
        feet["right"]["contacts"][name]={"world":list(point),"localOffset":list(foot_world.inverted()@point),"normalWorld":list(normal),"normalLocal":list((foot_world.to_3x3().transposed()@normal).normalized()),"sourceMesh":item["sourceMesh"]}
    meta={"version":1,"coordinateSystem":{"units":"metres","up":"+Y","forward":"-Z","left":"-X","right":"+X"},"root":"PerformerRig","bindPose":"Seated, relaxed hands above the keys","source":{"url":SOURCE_URL,"zipSha256":SOURCE_SHA256,"license":"CC0-1.0","objects":["GEO-body_male_realistic","GEO-body_male_realistic.eye.L","GEO-body_male_realistic.eye.R","Hand  - Realistic"]},"bones":bones,"hands":hands,"feet":feet,"expressions":{"mesh":"Performer_Skin","browMeshes":["Performer_Brow_l","Performer_Brow_r"],"morphTargets":["blink_l","blink_r","brow_up","jaw_open"],"eyeBones":["eye_l","eye_r"]},"validation":validation,"stats":{"meshObjects":len(objects),"vertices":sum(len(o.data.vertices) for o in objects),"triangles":sum(sum(len(f.vertices)-2 for f in o.data.polygons) for o in objects),"glbBytes":len(raw)}}
    meta["authorVertexAttribute"]="_R1_AUTHOR_VERTEX"
    if CUFF_FITS:meta["wristGarments"]=CUFF_FITS
    if "seatingCalibration" in RIG:meta["seating"]=json.loads(RIG["seatingCalibration"])
    label_motion_contract(meta)
    (OUT/"performer-rig.json").write_text(json.dumps(meta,indent=2)+"\n")
    return meta


def render_preview(path):
    scene=bpy.context.scene
    scene.render.engine="CYCLES"
    scene.cycles.samples=24
    scene.cycles.device="CPU"
    scene.cycles.use_denoising=True
    scene.render.resolution_x=1000;scene.render.resolution_y=1000;scene.render.resolution_percentage=100
    scene.world.color=(.18,.18,.18)
    bpy.ops.object.camera_add(location=(2.1,2.7,1.65))
    camera=bpy.context.object
    camera.rotation_euler=(Vector((0,-.42,.87))-camera.location).to_track_quat("-Z","Y").to_euler()
    camera.data.lens=60;scene.camera=camera
    for name,location,power,size,color in [
        ("Portrait key",(1.0,1.5,2.6),200,2.0,(1,.82,.68)),
        ("Portrait fill",(-1.7,.5,1.6),100,2.0,(.68,.8,1)),
        ("Portrait rim",(0,-2,2.5),220,1.5,(1,.9,.78)),
    ]:
        bpy.ops.object.light_add(type="AREA",location=location)
        light=bpy.context.object;light.name=name;light.data.energy=power;light.data.shape="DISK";light.data.size=size;light.data.color=color
        light.rotation_euler=(Vector((0,-.5,.9))-light.location).to_track_quat("-Z","Y").to_euler()
    bpy.ops.mesh.primitive_plane_add(size=200)
    plane=bpy.context.object;plane.data.materials.append(material("Preview floor",(.08,.095,.1),.9))
    # Review prop only; no benchmark plane/bench is exported with the character.
    bpy.ops.mesh.primitive_cube_add(size=1,location=(0,-.72,.455))
    bench=bpy.context.object;bench.scale=(.62,.36,.05);bench.data.materials.append(material("Preview bench",(.018,.024,.028),.7))
    bpy.ops.mesh.primitive_cube_add(size=1,location=(0,.02,.715))
    keyboard=bpy.context.object;keyboard.scale=(1.22,.25,.045);keyboard.data.materials.append(material("Preview key plane",(.6,.61,.58),.5))
    scene.render.filepath=str(path);bpy.ops.render.render(write_still=True)


def main():
    global SKIN,NAIL,OUT
    parser=argparse.ArgumentParser()
    parser.add_argument("--source",default="/tmp/happypianist-blender-assets/human_base_meshes_bundle.blend")
    parser.add_argument("--render",action="store_true")
    parser.add_argument("--output-dir",help="Isolated candidate directory; never overwrites the production asset or source blend")
    args=parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    if args.output_dir:OUT=Path(args.output_dir).expanduser().resolve()
    source=Path(args.source)
    archive=source.with_name("human-base-meshes-bundle-v1.0.0.zip")
    if archive.exists() and hashlib.sha256(archive.read_bytes()).hexdigest()!=SOURCE_SHA256:
        raise RuntimeError("Source archive hash mismatch")
    OUT.mkdir(parents=True,exist_ok=True)
    bpy.ops.object.select_all(action="SELECT");bpy.ops.object.delete(use_global=False)
    SKIN=material("Warm natural skin",(.52,.285,.185),.48)
    NAIL=material("Natural nails",(.54,.34,.27),.32)
    body,eyes,objects=make_body(source)
    print("PERFORMER_STAGE seated body bound",flush=True)
    hands={};chains={}
    for side,sign in (("l",-1),("r",1)):
        hand,hand_chains=make_hand(source,side,sign)
        hands[side]=hand;chains[side]=hand_chains;objects.append(hand)
        print("PERFORMER_STAGE hand "+side+" bound",flush=True)
    contacts=add_contact_markers(hands,chains)
    foot_contacts=add_foot_markers()
    objects+=make_face(body,eyes,source_eye_pivots(source,eyes))
    objects+=make_cuffs(hands)
    spec=importlib.util.spec_from_file_location("performer_surfaces",Path(__file__).with_name("refine_performer_surfaces.py"))
    surfaces=importlib.util.module_from_spec(spec);spec.loader.exec_module(surfaces)
    optics=surfaces.refine_hands(RIG,hands)
    (OUT/"hand-optics.json").write_text(json.dumps(optics,indent=2)+"\n")
    for obj in objects:
        ensure_weights(obj)
        obj.data.validate(clean_customdata=False)
        for modifier in obj.modifiers:
            if modifier.type=="ARMATURE":modifier.use_deform_preserve_volume=False
    validation=validate_skin_contacts(hands,contacts,foot_contacts)
    RIG["sourceLicense"]="CC0-1.0"
    RIG["sourceURL"]=SOURCE_URL
    RIG["note"]="Presentation-only actor. Animation is driven by score transport; never user-performance evidence."
    stamp_author_vertex_ids(objects)
    active(RIG)
    for obj in objects:obj.select_set(True)
    blend=OUT/"performer.blend" if args.output_dir else Path(__file__).with_suffix(".blend")
    bpy.context.preferences.filepaths.save_version=0
    bpy.ops.wm.save_as_mainfile(filepath=str(blend))
    glb=OUT/"performer.glb"
    temporary=OUT/"performer-building.glb"
    bpy.ops.export_scene.gltf(filepath=str(temporary),export_format="GLB",use_selection=True,export_yup=True,export_apply=False,export_animations=False,export_extras=True,export_attributes=True,export_morph=True,export_skins=True)
    meta=export_metadata(temporary,contacts,foot_contacts,objects,validation)
    temporary.replace(glb)
    print("PERFORMER_RESULT "+json.dumps(meta["stats"]))
    if args.render:render_preview(OUT/"performer-preview.png")


if __name__=="__main__":main()
