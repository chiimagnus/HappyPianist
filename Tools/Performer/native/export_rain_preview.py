"""Convert the pinned CC-BY Rain character to a seated, skinned static stage candidate.

Run with Blender --background --disable-autoexec SOURCE --python-exit-code 1
--python Tools/Performer/native/export_rain_preview.py -- OUTPUT_DIRECTORY [--portrait-study] [--hand-study] [--forward-gaze] [--skin-finish FINISH]
The original control rig is evaluated offline; the exported bind pose is NOT
a validated piano performance or a replacement for the original deformation rig.
"""
import argparse
import bpy
import hashlib
import json
import math
import numpy as np
import sys
from pathlib import Path
from mathutils import Matrix, Vector
from pxr import Gf, Sdf, Usd, UsdGeom, UsdShade, UsdSkel, UsdUtils

sys.path.insert(0, str(Path(__file__).resolve().parent))
from rain_hand_proportions import HandFrame, SIDES, resized_joint, weights_for_side
from rain_stage_fit import clearance, fit_rain, fitted_piano, piano_surface, verify_exported_seating
from rain_portrait import darken_iris, head_coordinates, soften_hair_tone
from rain_skin_finish import FINISHES, bake_skin_finish, verify_skin_bindings

SOURCE_SHA = "b146bdfe74ead7d80468325a4fb410eb785b6a7c880ad39a69eafb52bf32784d"
SOURCE_URL = "https://studio.blender.org/characters/rain/v4/"
CREDIT = "Rain Rig (CC) Blender Foundation | studio.blender.org"
source = Path(bpy.data.filepath)
parser = argparse.ArgumentParser(description="Export a seated Rain asset without changing the source or installed stage.")
parser.add_argument("output", type=Path)
parser.add_argument("--portrait-study", action="store_true", help="apply the local facial study, not the distribution baseline")
parser.add_argument("--hand-study", action="store_true", help="resize the seated hand mesh and the same phalange bind geometry")
parser.add_argument("--forward-gaze", action="store_true", help="keep a neutral, slightly lowered paired gaze after seating")
parser.add_argument("--skin-finish", choices=FINISHES, help="bake a PBR skin finish for face and body")
options = parser.parse_args(sys.argv[sys.argv.index("--") + 1:])
out = options.output.resolve()
assert hashlib.sha256(source.read_bytes()).hexdigest() == SOURCE_SHA
assert bpy.app.version == (5, 1, 1), bpy.app.version
assert not out.exists(), out
out.mkdir(parents=True)
rig = bpy.data.objects["RIG-rain"]
scene = bpy.context.scene
# Fit the authoring rig before rebinding its evaluated seated geometry.
piano = Path(__file__).resolve().parents[3] / "Resources/Piano/piano.usdz"
shift, static_fit = fit_rain(rig, piano, forward_gaze=options.forward_gaze)

# The original cornea and eye-dot use renderer-specific shaders; retain the
# actual textured eye surface for this static preview, not opaque overlays.
objects = [o for o in scene.objects if o.type == "MESH" and o.name.startswith("GEO-rain-")
           and not o.hide_render and o.name not in ("GEO-rain-eye_cornea", "GEO-rain-eye_dots")]
assert len(objects) == 16
for obj in objects:
    for mod in obj.modifiers:
        if mod.type == "SUBSURF":
            mod.levels = min(mod.render_levels, 1 if "head" not in obj.name else 2)
bpy.context.view_layer.update()
dg = bpy.context.evaluated_depsgraph_get()
deforms = {b.name: b for b in rig.data.bones if b.use_deform}
poses = {name: rig.pose.bones[name].matrix.copy() for name in deforms}
study_frames = ({side: HandFrame.make({name: tuple(m.translation) for name, m in poses.items()}, side)
                 for side in SIDES} if options.hand_study else {})
# Evaluated surfaces retain the author's masks, shape correctives, B-bone
# deformation and subdivision in the seated pose. Rebind at that pose;
# weighted bones are real donor bones, not invented animation channels.
new_data = bpy.data.armatures.new("RainPreviewSkeleton")
new_rig = bpy.data.objects.new("RainPreviewSkeleton", new_data)
scene.collection.objects.link(new_rig)
bpy.ops.object.select_all(action="DESELECT")
new_rig.select_set(True)
bpy.context.view_layer.objects.active = new_rig
bpy.ops.object.mode_set(mode="EDIT")
root = new_data.edit_bones.new("RainRoot")
root.head = (0, 0, 0)
root.tail = (0, 0, .1)
for name, matrix in poses.items():
    bone = new_data.edit_bones.new(name)
    head = matrix.translation
    direction = matrix.to_3x3() @ Vector((0, 1, 0))
    tail = head + direction.normalized() * max(.0001, deforms[name].length)
    if study_frames:
        head = Vector(resized_joint(name, tuple(head), study_frames))
        tail = Vector(resized_joint(name, tuple(tail), study_frames))
    bone.head, bone.tail = head, tail
    bone.align_roll(matrix.to_3x3() @ Vector((0, 0, 1)))
for name, original in deforms.items():
    parent = original.parent
    while parent and parent.name not in deforms:
        parent = parent.parent
    new_data.edit_bones[name].parent = new_data.edit_bones[parent.name] if parent else root
bpy.ops.object.mode_set(mode="OBJECT")
stage = Matrix.Translation((0, -shift, 0)) @ Matrix.Rotation(math.pi, 4, "Z")
new_rig.matrix_world = stage @ rig.matrix_world
meshes = []
records = []
for original in objects:
    mesh = bpy.data.meshes.new_from_object(original.evaluated_get(dg), preserve_all_data_layers=True, depsgraph=dg)
    obj = bpy.data.objects.new(original.name.replace("GEO-rain-", "Rain-"), mesh)
    scene.collection.objects.link(obj)
    obj.parent = new_rig
    obj.matrix_world = stage @ original.matrix_world
    feature = obj.name.removeprefix("Rain-")
    if study_frames and feature == "body":
        local = np.empty((len(mesh.vertices), 3), dtype=np.float32)
        mesh.vertices.foreach_get("co", local.ravel())
        to_rig = rig.matrix_world.inverted() @ original.matrix_world
        transform = np.asarray(to_rig)
        rig_points = local @ transform[:3, :3].T + transform[:3, 3]
        changed = rig_points.copy()
        names = [group.name for group in original.vertex_groups]
        witnesses = {}
        instrument, geometry = fitted_piano(piano, piano.with_name("piano-geometry.json"), static_fit["seating"])
        keys = piano_surface(instrument, {key["node"] for key in geometry["keys"]})
        for side, frame in study_frames.items():
            ids = {i for i, name in enumerate(names) if weights_for_side(name, side)}
            hand_weights = np.array([min(1, sum(g.weight for g in v.groups if g.group in ids))
                                     for v in mesh.vertices])
            moved = frame.resized(rig_points)
            changed += (moved - rig_points)*hand_weights[:, None]
            skin = changed[hand_weights > .27]
            stage_skin = np.stack((-skin[:, 0], skin[:, 2], skin[:, 1] + shift), axis=1)
            witnesses[side] = clearance(stage_skin, keys)
        static_fit["hands"] = witnesses
        inverse = np.asarray(to_rig.inverted())
        moved = changed @ inverse[:3, :3].T + inverse[:3, 3]
        mesh.vertices.foreach_set("co", moved.astype(np.float32).ravel())
        mesh.update()
    if (options.portrait_study and feature in {"head", "eyelashes", "eyebrows", "eyes"}
            or options.forward_gaze and feature in {"head", "eyelashes"}):
        # Change geometry in the same seated frame as the plan and mesh,
        # not the author's source control rig, bone weights or texture UVs.
        local = np.empty((len(mesh.vertices), 3), dtype=np.float32)
        mesh.vertices.foreach_get("co", local.ravel())
        transform = np.asarray(obj.matrix_world)
        seated = local @ transform[:3, :3].T + transform[:3, 3]
        changed = head_coordinates(seated, feature, forward_lids=options.forward_gaze, portrait=options.portrait_study)
        inverse = np.asarray(obj.matrix_world.inverted())
        moved = changed @ inverse[:3, :3].T + inverse[:3, 3]
        mesh.vertices.foreach_set("co", moved.astype(np.float32).ravel())
        mesh.update()
        print("PORTRAIT_SHAPE", feature, float(np.linalg.norm(changed-seated, axis=1).max()), flush=True)
    # new_from_object already retains the original named group table and all
    # authoring weights (including zero slots). Keep them until texture baking,
    # then rebuild the skin from only the real nonzero deform influences.
    assert [g.name for g in obj.vertex_groups] == [g.name for g in original.vertex_groups]
    arm = obj.modifiers.new("Rain skin", "ARMATURE")
    arm.object = new_rig
    if obj.data.uv_layers.get("UVMap"):
        obj.data.uv_layers.active = obj.data.uv_layers["UVMap"]
        obj.data.uv_layers["UVMap"].active_render = True
    records.append({"name": obj.name, "vertices": len(mesh.vertices),
                    "polygons": len(mesh.polygons), "source": original.name})
    meshes.append(obj)
# Keep only the evaluated export meshes visible, not the original rig widgets.
for original in scene.objects:
    if original not in meshes and original != new_rig:
        original.hide_render = True
        if original.name in bpy.context.view_layer.objects:
            original.hide_set(True)
scene.render.engine = "CYCLES"
scene.cycles.samples = 1
scene.render.bake.margin = 8
textures = out / "textures"
textures.mkdir()
skin_witnesses = {}
# Bake the source shader base color (including vertex color / source texture
# mixing) into native UV textures. Preserve the donor material distinctions.
for obj in meshes:
    bpy.ops.object.select_all(action="DESELECT")
    obj.hide_set(False)
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    if not obj.data.uv_layers:
        raise RuntimeError("No source UV map: "+obj.name)
    size = 2048 if obj.name == "Rain-head" else 1024 if obj.name in (
        "Rain-body","Rain-jeans","Rain-shoes","Rain-hair_main","Rain-hair_ponytail","Rain-top","Rain-eyes") else 512
    # The source body uses UDIM tiles 1001/1002, the head tile 1003.
    # Keep source UVs for shader evaluation and bake into a single native atlas.
    original_uv = obj.data.uv_layers["UVMap"]
    bake_uv = original_uv
    tile_min = math.floor(min(loop.vector.x for loop in original_uv.uv))
    tile_max = math.floor(max(loop.vector.x for loop in original_uv.uv))
    tile_count = tile_max - tile_min + 1
    if tile_min or tile_count > 1:
        bake_uv = obj.data.uv_layers.new(name="RainAtlas")
        for src, dst in zip(original_uv.uv, bake_uv.uv):
            dst.vector = ((src.vector.x-tile_min)/tile_count, src.vector.y)
        original_uv.active_render = True
    image = bpy.data.images.new(obj.name+"-base", width=size*tile_count, height=size, alpha=False)
    image.colorspace_settings.name = "sRGB"
    slots = []
    for index, material in enumerate(list(obj.data.materials)):
        if not material or not material.node_tree:
            raise RuntimeError("Missing source material: "+obj.name)
        m = material.copy()
        obj.data.materials[index] = m
        tree = m.node_tree
        nodes = tree.nodes
        if bake_uv != original_uv:
            uv = nodes.new("ShaderNodeUVMap")
            uv.uv_map = original_uv.name
            for node in nodes:
                if node.type == "TEX_IMAGE" and not node.inputs["Vector"].is_linked:
                    tree.links.new(uv.outputs["UV"], node.inputs["Vector"])
        principled = next((n for n in nodes if n.type == "BSDF_PRINCIPLED"), None)
        output = next((n for n in nodes if n.type == "OUTPUT_MATERIAL" and n.is_active_output), None)
        if not principled or not output:
            raise RuntimeError("No material base color: "+material.name)
        base = principled.inputs["Base Color"]
        emission = nodes.new("ShaderNodeEmission")
        if base.is_linked:
            tree.links.new(base.links[0].from_socket, emission.inputs["Color"])
        else:
            emission.inputs["Color"].default_value = base.default_value
        tree.links.new(emission.outputs[0], output.inputs["Surface"])
        tex = nodes.new("ShaderNodeTexImage")
        tex.image = image
        nodes.active = tex
        slots.append((material.name, principled.inputs["Roughness"].default_value,
                      principled.inputs["Metallic"].default_value))
    bpy.ops.object.bake(type="EMIT", uv_layer=bake_uv.name)
    if options.portrait_study:
        if obj.name == "Rain-eyes":
            darken_iris(image)
        elif obj.name == "Rain-eyebrows" or obj.name.startswith("Rain-hair_"):
            soften_hair_tone(image)
    skin = None
    if options.skin_finish and obj.name in {"Rain-head", "Rain-body"}:
        assert [name for name, _, _ in slots] == ["MAT-rain.body"], (obj.name, slots)
        skin, skin_witnesses[obj.name] = bake_skin_finish(obj, image, bake_uv,
                                                         options.skin_finish, textures, bpy=bpy)
    image.filepath_raw = str(textures/(image.name+".png"))
    image.file_format = "PNG"
    image.save()
    # Export exactly one UV set. This also prevents the hair tangent UV from
    # being mistaken for the baked diffuse atlas by the USD importer.
    obj.data.uv_layers.active = bake_uv
    bake_uv.active_render = True
    for layer in list(obj.data.uv_layers):
        if layer != bake_uv:
            obj.data.uv_layers.remove(layer)
    bake_uv.name = "UVMap"
    for index,(name,roughness,metallic) in enumerate(slots):
        m = bpy.data.materials.new(obj.name+"-"+name)
        m.use_nodes = True
        n=m.node_tree.nodes
        n.clear()
        p=n.new("ShaderNodeBsdfPrincipled")
        output=n.new("ShaderNodeOutputMaterial")
        m.node_tree.links.new(p.outputs["BSDF"],output.inputs["Surface"])
        tex=n.new("ShaderNodeTexImage")
        tex.image=image
        m.node_tree.links.new(tex.outputs["Color"],p.inputs["Base Color"])
        if skin is not None:
            rough_map = n.new("ShaderNodeTexImage")
            rough_map.image = skin
            m.node_tree.links.new(rough_map.outputs["Color"], p.inputs["Roughness"])
        else:
            if options.portrait_study and obj.name in {"Rain-head", "Rain-body"}:
                roughness += .08 * (1 - roughness)
            p.inputs["Roughness"].default_value = roughness
        p.inputs["Metallic"].default_value = metallic
        obj.data.materials[index] = m
    # All shader inputs have been baked. Recreate the skin, rather than
    # duplicating inherited vertex groups or exporting authoring masks.
    names = [group.name for group in obj.vertex_groups]
    weights = [[(names[g.group], g.weight) for g in v.groups
                if g.weight > 0 and names[g.group] in deforms] for v in obj.data.vertices]
    assert all(weights), obj.name
    obj.vertex_groups.clear()
    groups = {name: obj.vertex_groups.new(name=name)
              for name in sorted({name for row in weights for name, _ in row})}
    for index, row in enumerate(weights):
        total = sum(w for _, w in row)
        for name, weight in row:
            groups[name].add([index], weight / total, "REPLACE")
    # Keep geometry topology, normals, material assignments and the one baked UV.
    # Named authoring/color attributes no longer have a runtime consumer.
    for attr in list(obj.data.attributes):
        if not attr.is_required and not attr.name.startswith(".") and attr.name not in (
                "UVMap", "material_index", "sharp_edge", "sharp_face"):
            obj.data.attributes.remove(attr)
    record = next(row for row in records if row["name"] == obj.name)
    record["maxNonzeroInfluences"] = max(map(len, weights))
    print("BAKED",obj.name,size*tile_count,size,flush=True)

bpy.ops.object.select_all(action="DESELECT")
new_rig.hide_set(False)
new_rig.select_set(True)
for obj in meshes:
    obj.select_set(True)
bpy.context.view_layer.objects.active = new_rig
model = out / "performer.usdz"
layer = model.with_suffix(".usdc")
bpy.ops.wm.usd_export(filepath=str(layer), selected_objects_only=True,
    export_animation=False, export_armatures=True, only_deform_bones=True,
    export_shapekeys=False, export_materials=True, export_mesh_colors=False, generate_preview_surface=True,
    export_lights=False, export_cameras=False, export_custom_properties=False,
    export_subdivision="IGNORE", triangulate_meshes=True, convert_orientation=True,
    export_global_forward_selection="NEGATIVE_Z", export_global_up_selection="Y")
usd = Usd.Stage.Open(str(layer))
skeletons = [UsdSkel.Skeleton(p) for p in usd.Traverse() if p.IsA(UsdSkel.Skeleton)]
assert len(skeletons)==1
skeleton = skeletons[0]
joints = skeleton.GetJointsAttr().Get()
assert len(joints)==len(deforms)+1, len(joints)
bind = np.asarray(skeleton.GetBindTransformsAttr().Get()).copy()
linear = bind[:, :3, :3]
left, _, right = np.linalg.svd(linear)
rotations = left @ right
if np.any(np.linalg.det(rotations) <= 0) or np.max(abs(rotations - linear)) > 1e-4:
    raise ValueError("Rain rigid bind contains unexpected scale, reflection or shear")
bind[:, :3, :3] = rotations
matrices = [Gf.Matrix4d(matrix.tolist()) for matrix in bind]
topology = UsdSkel.Topology(joints)
skeleton.GetBindTransformsAttr().Set(matrices)
skeleton.GetRestTransformsAttr().Set(UsdSkel.ComputeJointLocalTransforms(topology, matrices))
usd.GetRootLayer().Save()
if not UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(str(layer)), str(model)):
    raise ValueError("Failed to package the seated Rain asset")
layer.unlink()
usd = Usd.Stage.Open(str(model))
readback=[p for p in usd.Traverse() if p.IsA(UsdGeom.Mesh)]
assert len(readback)==len(meshes), (len(readback),len(meshes))
skin_bindings = verify_skin_bindings(readback, UsdShade) if options.skin_finish else None
# Assert the runtime asset contains no padded authoring group slots beyond
# the maximum actual nonzero influences, and no unused shader primvars.
for prim in readback:
    binding = UsdSkel.BindingAPI(prim)
    weights = binding.GetJointWeightsPrimvar()
    stride = weights.GetElementSize()
    values = list(weights.Get())
    assert stride == max(sum(w > 0 for w in values[i:i+stride])
                         for i in range(0, len(values), stride)), prim.GetPath()
    extra = [v.GetPrimvarName() for v in UsdGeom.PrimvarsAPI(prim).GetPrimvars()
             if v.HasValue() and not str(v.GetPrimvarName()).startswith("skel:")
             and str(v.GetPrimvarName()) != "st"]
    assert not extra, (prim.GetPath(), extra)
print("RAIN_EXPORTED_SEATING",
      json.dumps(verify_exported_seating(model, piano, piano.with_name("piano-geometry.json"), static_fit)),
      flush=True)
def stage_point(v):
    return [-float(v[0]),float(v[2]),float(v[1])+shift]
report = {
    "version": 1, "source": {"url": SOURCE_URL, "sha256": SOURCE_SHA,
        "license": "CC-BY-4.0", "credit": CREDIT, "authoringBlender": list(bpy.data.version),
        "converterBlender": list(bpy.app.version)},
    "scope": "Seated static preview; no dynamic contact, collision, expression or performance validation.",
    "stage": {"units": "metres", "upAxis": "Y", "pianistDirection": "+Z", "shiftM": shift},
    "staticFit": static_fit,
    "meshRecords": records, "sourceControlJointCount":len(rig.data.bones),
    "deformJointCount":len(deforms), "nativeJointCount":len(joints),
    "jointPaths":[str(x) for x in joints],
    "seatedJointPointsM": {n:stage_point(resized_joint(n, tuple(pose.translation), study_frames)
                        if study_frames else pose.translation) for n, pose in poses.items()},
    "modelSHA256":hashlib.sha256(model.read_bytes()).hexdigest(),
    "notes":["Source evaluated geometry was rebound in the seated pose.",
        "Original control rig and morph correctives are retained in the pinned source, not claimed as native dynamic controls.",
        "Base color baked; roughness and metallic use source Principled values. Renderer-specific cornea and eye dots omitted.",
        "Authoring-only masks and zero skin slots removed; all nonzero deform influences retained."],
}
if options.portrait_study:
    report["portraitStudy"] = True
if options.hand_study:
    report["handStudy"] = True
if options.skin_finish:
    report["skinFinish"] = {"profile": options.skin_finish, "regions": skin_witnesses,
                            "surface": skin_bindings}
    report["notes"][2] = ("Skin albedo and non-color roughness atlases are baked; "
                          "other surfaces preserve donor factors. Renderer-specific cornea and eye dots omitted.")
(out/"calibration.json").write_text(json.dumps(report,ensure_ascii=False,indent=2)+"\n")
print("RAIN_EXPORT",len(joints),len(meshes),model.stat().st_size,flush=True)
