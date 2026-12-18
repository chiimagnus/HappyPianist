"""Pose and rebind the original Peppermint skin for a local recital import."""
import json
import math
from pathlib import Path
import sys

import bpy
import bmesh
import numpy as np
from mathutils import Matrix, Vector
from pxr import Usd, UsdGeom, UsdSkel

sys.path.insert(0, str(Path(__file__).resolve().parent))
from check_seated_asset import check, digest
from peppermint_playing_surface import rebuild_hands


UP = Vector((0, 0, 1))
FORWARD = Vector((1, 0, 0))
TO_STAGE = Matrix.Rotation(math.pi / 2, 4, "Z")


def basis(direction, reference):
    aim = direction.normalized()
    cross = aim.cross(reference).normalized()
    return Matrix((aim, cross.cross(aim), cross)).transposed()


def bend(start, end, upper, lower, pole):
    direction = end - start
    span = direction.length
    if not abs(upper - lower) < span < upper + lower:
        raise ValueError("Seated target is outside the original limb's reach")
    axis = direction.normalized()
    along = (upper**2 - lower**2 + span**2) / (2 * span)
    away = (pole - axis * pole.dot(axis)).normalized()
    return start + axis * along + away * math.sqrt(upper**2 - along**2)


def aim(bone, start, direction, rest_direction, reference, rest_reference):
    rotation = basis(direction, reference) @ basis(rest_direction, rest_reference).transposed()
    pose = rotation.to_4x4() @ bone.bone.matrix_local
    pose.translation = start
    bone.matrix = pose
    bpy.context.view_layer.update()


def seat(rig, height, depth, wrist_height, wrist_depth, ankle_depth):
    bones = rig.pose.bones
    origin = bones["origin"]
    pose = origin.matrix.copy()
    pose.translation += Vector((-depth, 0, height - bones["pelvis"].head.z))
    origin.matrix = pose
    bpy.context.view_layer.update()

    for side, sign in (("l", 1), ("r", -1)):
        def limb(*names):
            return [bones[f"{side}_{name}"] for name in names]

        lateral = Vector((0, sign, 0))
        thigh, shin, foot = limb("thigh", "shin", "foot")
        hip_point = thigh.head.copy()
        ankle = Vector((-ankle_depth, sign * 0.104, 0.116))
        upper, lower = shin.bone.head_local - thigh.bone.head_local, foot.bone.head_local - shin.bone.head_local
        knee = bend(hip_point, ankle, upper.length, lower.length, FORWARD)
        aim(thigh, hip_point, knee - hip_point, upper, lateral, lateral)
        aim(shin, knee, ankle - knee, lower, lateral, lateral)
        aim(foot, ankle, FORWARD, FORWARD, UP, UP)

        upperarm, forearm, hand = limb("upperarm", "forearm", "hand")
        shoulder = upperarm.head.copy()
        wrist = Vector((-wrist_depth, sign * 0.19, wrist_height))
        upper = forearm.bone.head_local - upperarm.bone.head_local
        lower = hand.bone.head_local - forearm.bone.head_local
        elbow = bend(shoulder, wrist, upper.length, lower.length, Vector((-0.65, sign, -1)))
        aim(upperarm, shoulder, elbow - shoulder, upper, FORWARD, UP)
        aim(forearm, elbow, wrist - elbow, lower, UP, UP)
        aim(hand, wrist, Vector((1, 0, -0.25)), lateral, -lateral, FORWARD)


def native_material(material, textures, packaged):
    tree = material.node_tree
    source = next(node for node in tree.nodes if node.type in ("BSDF_PRINCIPLED", "EMISSION"))
    color = source.inputs["Base Color" if source.type == "BSDF_PRINCIPLED" else "Color"]
    color_value = tuple(color.default_value)
    image = color.links[0].from_node.image if color.is_linked else None
    alpha = source.inputs.get("Alpha")
    alpha_value = alpha.default_value if alpha else 1
    mask = alpha.links[0].from_node.image if alpha and alpha.is_linked else None
    alpha_from_color = mask is not None and alpha.links[0].from_socket.name == "Color"

    def texture_for(image, use_luminance=False):
        key = image.name, use_luminance
        if key not in packaged:
            if not use_luminance and Path(image.name).suffix.lower() == ".png" and image.packed_file:
                packaged[key] = image
            else:
                path = textures / (Path(image.name).stem + ("-mask" if use_luminance else "") + ".png")
                pixels = np.empty(len(image.pixels), dtype=np.float32)
                image.pixels.foreach_get(pixels)
                if use_luminance:
                    rows = pixels.reshape(-1, 4)
                    rows[:, 3] = rows[:, :3].mean(axis=1)
                    rows[:, :3] = 1
                converted = bpy.data.images.new(path.stem, *image.size, alpha=True)
                converted.pixels.foreach_set(pixels)
                converted.file_format = "PNG"
                converted.save(filepath=str(path))
                packed = bpy.data.images.load(str(path))
                packed.pack()
                packaged[key] = packed
                bpy.data.images.remove(converted)
        return packaged[key]

    tree.nodes.clear()
    output = tree.nodes.new("ShaderNodeOutputMaterial")
    surface = tree.nodes.new("ShaderNodeBsdfPrincipled")
    surface.inputs["Roughness"].default_value = 0.85
    surface.inputs["Base Color"].default_value = color_value
    surface.inputs["Alpha"].default_value = alpha_value
    if image:
        texture = tree.nodes.new("ShaderNodeTexImage")
        texture.image = texture_for(image)
        tree.links.new(texture.outputs["Color"], surface.inputs["Base Color"])
    if mask:
        texture = tree.nodes.new("ShaderNodeTexImage")
        texture.image = texture_for(mask, alpha_from_color)
        tree.links.new(texture.outputs["Alpha"], surface.inputs["Alpha"])
    tree.links.new(surface.outputs["BSDF"], output.inputs["Surface"])


def native_semantics(joints, model_digest):
    paths = {str(path).rsplit("/", 1)[-1]: str(path) for path in joints}
    semantics = {"version": 1, "modelSHA256": model_digest}
    for hand, side in (("left", "l"), ("right", "r")):
        semantics[hand] = {
            "arm": [paths[f"{side}_{segment}"] for segment in ("upperarm", "forearm", "hand")],
            "digits": [[paths[f"{side}_{finger}_{index:02}"] for index in range(count)]
                       for finger, count in (("thumb", 3), ("index", 4), ("middle", 4), ("ring", 4), ("pinky", 4))],
        }
    return semantics


def remove_render_layers(body):
    signatures = {}
    vertices = []
    for vertex in body.data.vertices:
        weights = tuple(sorted((group.group, group.weight) for group in vertex.groups if group.weight > 0))
        signature = (tuple(vertex.co), weights)
        vertices.append(signatures.setdefault(signature, len(signatures)))
    bag = {group.index for group in body.vertex_groups if group.name.startswith("bag_belt_")}
    strap = {vertex.index for vertex in body.data.vertices
             if sum(group.weight for group in vertex.groups if group.group in bag) > 0.5}
    materials = [material.name for material in body.data.materials]

    bpy.ops.object.mode_set(mode="EDIT")
    mesh = bmesh.from_edit_mesh(body.data)
    outlines = [face for face in mesh.faces
                if materials[face.material_index].startswith("MI_ch1000_Outline")
                or all(vertex.index in strap for vertex in face.verts)]
    remaining = set(mesh.faces) - set(outlines)
    layers = {"MI_ch1000_NPR_inline"}
    layers.update(name for name in materials if name.endswith(" lines"))
    seen = set()
    duplicates = []
    for face in sorted(remaining, key=lambda face: (materials[face.material_index] in layers, face.index)):
        signature = tuple(sorted(vertices[vertex.index] for vertex in face.verts))
        if signature in seen:
            duplicates.append(face)
        else:
            seen.add(signature)
    bmesh.ops.delete(mesh, geom=outlines + duplicates, context="FACES")
    bmesh.update_edit_mesh(body.data)
    bpy.ops.object.mode_set(mode="OBJECT")
    bpy.ops.object.material_slot_remove_unused()
    print("RENDER_LAYERS", len(outlines), "coincident duplicates", len(duplicates))


def export(destination, blend):
    scene = bpy.data.scenes["Scene"]
    bpy.context.window.scene = scene
    rig = scene.objects["Peppermint"]
    body = scene.objects["base"]
    skin, = body.modifiers
    if skin.type != "ARMATURE" or skin.object != rig or len(rig.data.bones) != 437:
        raise ValueError("Expected the source Peppermint armature and authored body skin")
    if rig.matrix_world != Matrix.Identity(4) or body.matrix_world != Matrix.Identity(4):
        raise ValueError("Unexpected source coordinates")
    seat(rig, height=0.597, depth=0.680, wrist_height=0.805, wrist_depth=0.313, ankle_depth=0.326)
    graph = bpy.context.evaluated_depsgraph_get()
    posed = bpy.data.meshes.new_from_object(body.evaluated_get(graph), preserve_all_data_layers=True, depsgraph=graph)
    if len(posed.vertices) != len(body.data.vertices):
        raise ValueError("The posed surface changed the original skin topology")
    for obj in list(scene.objects):
        if obj not in (rig, body):
            bpy.data.objects.remove(obj, do_unlink=True)

    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    bpy.ops.object.mode_set(mode="POSE")
    bpy.ops.pose.armature_apply(selected=False)
    bpy.ops.object.mode_set(mode="OBJECT")
    body.data = posed
    body.parent = rig
    rig.matrix_world = TO_STAGE
    bpy.ops.object.select_all(action="DESELECT")
    body.select_set(True)
    bpy.context.view_layer.objects.active = body
    remove_render_layers(body)
    rebuild_hands(body, rig)
    textures = destination / "textures"
    textures.mkdir()
    packaged = {}
    for material in body.data.materials:
        native_material(material, textures, packaged)
    bpy.ops.outliner.orphans_purge(do_local_ids=True, do_linked_ids=False, do_recursive=True)

    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    scene.name = "Peppermint at the piano"
    bpy.ops.wm.save_as_mainfile(filepath=str(blend))
    model = destination / "performer.usdz"
    bpy.ops.wm.usd_export(filepath=str(model), selected_objects_only=True,
        export_animation=False, export_armatures=True, export_shapekeys=False,
        export_materials=True, export_mesh_colors=False, export_custom_properties=False,
        export_subdivision="IGNORE", triangulate_meshes=True, convert_orientation=True,
        export_global_forward_selection="NEGATIVE_Z", export_global_up_selection="Y")
    stage = Usd.Stage.Open(str(model))
    skeleton, = (UsdSkel.Skeleton(prim) for prim in stage.Traverse() if prim.IsA(UsdSkel.Skeleton))
    geometry, = (prim for prim in stage.Traverse() if prim.IsA(UsdGeom.Mesh))
    joints = skeleton.GetJointsAttr().Get()
    if (len(joints) != len(rig.data.bones)
            or not UsdSkel.BindingAPI(geometry).GetJointWeightsPrimvar().HasValue()):
        raise ValueError("Export lost the authored skeleton or skin")

    piano = Path(__file__).resolve().parents[3] / "Resources/Piano/piano.usdz"
    model_digest = digest(model)
    profile = {
        "version": 1, "title": "Peppermint · 原骨架坐姿", "jointCount": len(rig.data.bones),
        "license": "Hi-Fi RUSH / N1ghtinGalez port；仅本机使用，不得再分发",
        "seating": {"depthOffsetMM": -75, "seatHeightMM": 453},
        "seatFit": {
            "performerSHA256": model_digest, "pianoModelSHA256": digest(piano),
            "pianoGeometrySHA256": digest(piano.with_name("piano-geometry.json")),
            "leftSupport": [-0.10388624, 0.45488957, 0.63198908],
            "rightSupport": [0.10388265, 0.45495322, 0.63068218],
        },
    }
    config = destination / "performer.json"
    config.write_text(json.dumps(profile, ensure_ascii=False, indent=2) + "\n")
    report = check(destination, piano)
    if report["triangleOverlaps"]:
        raise ValueError(f"Seated surface intersects the stage: {report['triangleOverlaps']}")
    (destination / "rig.json").write_text(json.dumps(native_semantics(joints, model_digest), indent=2) + "\n")
    print("SEATED_FIT", json.dumps(report))


if __name__ == "__main__":
    output, = sys.argv[sys.argv.index("--") + 1:]
    path = Path(output).resolve()
    blend = path.with_name(path.name + ".blend")
    if blend.exists():
        raise FileExistsError(blend)
    path.mkdir(parents=True)
    export(path, blend)
