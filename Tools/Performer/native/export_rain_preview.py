"""Convert the pinned CC-BY Rain character to a seated, skinned static stage candidate.

Run with Blender --background --disable-autoexec SOURCE --python-exit-code 1
--python Tools/Performer/native/export_rain_preview.py -- OUTPUT_DIRECTORY
The original control rig is evaluated offline; the exported bind pose is NOT
a validated piano performance or a replacement for the original deformation rig.
"""
import bpy
import hashlib
import json
import math
import sys
from pathlib import Path
from mathutils import Matrix, Vector
from pxr import Usd, UsdGeom, UsdSkel

SOURCE_SHA = "b146bdfe74ead7d80468325a4fb410eb785b6a7c880ad39a69eafb52bf32784d"
SOURCE_URL = "https://studio.blender.org/characters/rain/v4/"
CREDIT = "Rain Rig (CC) Blender Foundation | studio.blender.org"
source = Path(bpy.data.filepath)
out = Path(sys.argv[sys.argv.index("--") + 1]).resolve()
assert hashlib.sha256(source.read_bytes()).hexdigest() == SOURCE_SHA
assert not out.exists(), out
out.mkdir(parents=True)
rig = bpy.data.objects["RIG-rain"]
scene = bpy.context.scene
scene.frame_set(1)
props = rig.pose.bones["Properties_IKFK"]
props["ik_stretch_arms"] = 0.0
props["ik_stretch_legs"] = 0.0
props["ik_pole_follow_feet"] = 0.0
rig.update_tag()
bpy.context.view_layer.update()

def move(name, target, rotation=None):
    bone = rig.pose.bones[name]
    matrix = bone.matrix.copy()
    if rotation is not None:
        matrix = rotation.to_4x4() @ matrix
    matrix.translation = Vector(target)
    bone.matrix = matrix
    bpy.context.view_layer.update()

def point(name):
    return rig.pose.bones[name].head.copy()

# Original forward is -Y, up +Z, left +X. Convert to the common stage
# (Y up, performer positioned on +Z) without rescaling body proportions.
shift = 0.66
def target(x, y, z):
    return (-x, z-shift, y)

pelvis = point("MSTR-Pelvis")
pelvis.z -= .28
move("MSTR-Pelvis", pelvis)
chest = point("MSTR-Chest")
chest.y -= .055
move("MSTR-Chest", chest)
for side, sign in (("L", -1), ("R", 1)):
    move("MSTR-Foot."+side, target(sign*.12, .08, .19 if side=="L" else .15))
    move("IK-Pole-Shin."+side, target(sign*.12, .40, .02))
    move("IK-Pole-Forearm."+side, target(sign*.35, .85, .46))
    move("IK-Hand."+side, target(sign*.23, .79, .28),
         Matrix.Rotation(sign*math.pi/2, 3, "Z"))
# Settle the ponytail from its straight authoring position.
move("FK-Hair_Ponytail2", point("FK-Hair_Ponytail2"), Matrix.Rotation(-math.radians(58), 3, "X"))
move("FK-Hair_Ponytail3", point("FK-Hair_Ponytail3"), Matrix.Rotation(-math.radians(17), 3, "X"))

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
    bone.head = matrix.translation
    direction = matrix.to_3x3() @ Vector((0, 1, 0))
    bone.tail = bone.head + direction.normalized() * max(.0001, deforms[name].length)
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
    # Vertex group indices in evaluated mesh refer to the original group table.
    for group in original.vertex_groups:
        obj.vertex_groups.new(name=group.name)
    for v in mesh.vertices:
        weights = [(g.group, g.weight) for g in v.groups
                   if g.weight > 0 and original.vertex_groups[g.group].name in deforms]
        assert weights, (original.name, v.index)
        total = sum(w for _, w in weights)
        for g, w in weights:
            obj.vertex_groups[g].add([v.index], w/total, "REPLACE")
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
        p.inputs["Roughness"].default_value = roughness
        p.inputs["Metallic"].default_value = metallic
        obj.data.materials[index] = m
    print("BAKED",obj.name,size*tile_count,size,flush=True)

bpy.ops.object.select_all(action="DESELECT")
new_rig.hide_set(False)
new_rig.select_set(True)
for obj in meshes:
    obj.select_set(True)
bpy.context.view_layer.objects.active = new_rig
model = out / "performer.usdz"
bpy.ops.wm.usd_export(filepath=str(model), selected_objects_only=True,
    export_animation=False, export_armatures=True, only_deform_bones=True,
    export_shapekeys=False, export_materials=True, generate_preview_surface=True,
    export_lights=False, export_cameras=False, export_custom_properties=False,
    export_subdivision="IGNORE", triangulate_meshes=True, convert_orientation=True,
    export_global_forward_selection="NEGATIVE_Z", export_global_up_selection="Y")
usd = Usd.Stage.Open(str(model))
skeletons = [UsdSkel.Skeleton(p) for p in usd.Traverse() if p.IsA(UsdSkel.Skeleton)]
assert len(skeletons)==1
joints=list(skeletons[0].GetJointsAttr().Get())
assert len(joints)==len(deforms)+1, len(joints)
readback=[p for p in usd.Traverse() if p.IsA(UsdGeom.Mesh)]
assert len(readback)==len(meshes), (len(readback),len(meshes))
def stage_point(v):
    return [-float(v.x),float(v.z),float(v.y)+shift]
report = {
    "version": 1, "source": {"url": SOURCE_URL, "sha256": SOURCE_SHA,
        "license": "CC-BY-4.0", "credit": CREDIT, "authoringBlender": list(bpy.data.version),
        "converterBlender": list(bpy.app.version)},
    "scope": "Seated static preview; no dynamic contact, collision, expression or performance validation.",
    "stage": {"units": "metres", "upAxis": "Y", "pianistDirection": "+Z", "shiftM": shift},
    "meshRecords": records, "sourceControlJointCount":len(rig.data.bones),
    "deformJointCount":len(deforms), "nativeJointCount":len(joints),
    "jointPaths":[str(x) for x in joints],
    "seatedJointPointsM": {n:stage_point(poses[n].translation) for n in poses},
    "modelSHA256":hashlib.sha256(model.read_bytes()).hexdigest(),
    "notes":["Source evaluated geometry was rebound in the seated pose.",
        "Original control rig and morph correctives are retained in the pinned source, not claimed as native dynamic controls.",
        "Base color baked; roughness and metallic use source Principled values. Renderer-specific cornea and eye dots omitted."],
}
(out/"calibration.json").write_text(json.dumps(report,ensure_ascii=False,indent=2)+"\n")
print("RAIN_EXPORT",len(joints),len(meshes),model.stat().st_size,flush=True)
