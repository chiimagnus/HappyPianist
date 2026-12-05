"""Rebuild isolated anatomical hands while keeping a reviewed actor's body.

Open the reviewed performer.blend before running this script. Hands are fitted
and skinned from the currently calibrated raw CC0 source, with one additional
Catmull-Clark step before rest flexion. Old digit frames are never reused.
Body, garments, shoes, wrists and non-hand bones stay exact. Contact markers
and dorsal optical detail are rebuilt from the new actual surface.
"""
import argparse
import hashlib
import importlib.util
import json
import sys
from pathlib import Path

import bpy
from mathutils import Vector


def load_module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    result = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(result)
    return result


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, default=Path("/tmp/happypianist-blender-assets/human_base_meshes_bundle.blend"))
    parser.add_argument("--output-dir", type=Path, required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    reference = Path(bpy.data.filepath).resolve().parent
    output = args.output_dir.resolve()
    if output == reference:
        raise RuntimeError("The mechanical candidate must not overwrite its reference")
    output.mkdir(parents=True, exist_ok=True)
    reference_metadata = json.loads((reference/"performer-rig.json").read_text())
    source = load_module("performer_source", Path(__file__).with_name("performer.py"))
    source.OUT = output
    original_rig = bpy.data.objects["PerformerRig"]
    original_hands = {side:bpy.data.objects["Performer_Hand_"+side] for side in ("l","r")}
    digit_prefixes=("thumb_","index_","middle_","ring_","little_")
    hand_prefixes=("hand_",*digit_prefixes)
    fixed_frames = {bone.name:bone.matrix_local.copy() for bone in original_rig.data.bones if not bone.name.startswith(digit_prefixes)}
    fixed_lengths = {bone.name:bone.length for bone in original_rig.data.bones if not bone.name.startswith(digit_prefixes)}
    cuff_weight_revision={}
    for side in original_hands:
        cuff=bpy.data.objects["Performer_Cuff_"+side];changed=0;maximum=0.
        for vertex in cuff.data.vertices:
            weights={cuff.vertex_groups[group.group].name:group.weight for group in vertex.groups}
            revised=source.wrist_garment_weights(weights,side)
            if revised==weights:continue
            changed+=1
            maximum=max(maximum,sum(weight for name,weight in weights.items() if name.startswith(digit_prefixes)))
            for name in weights:cuff.vertex_groups[name].remove([vertex.index])
            for name,weight in revised.items():
                group=cuff.vertex_groups.get(name) or cuff.vertex_groups.new(name=name)
                group.add([vertex.index],weight,"REPLACE")
        cuff_weight_revision[cuff.name]={"changedVertices":changed,"maximumDigitWeightMovedToWrist":maximum,
            "method":"Same source wrist-garment rule: transfer all digit influence to the same hand bone; keep geometry, materials and forearm weights"}
    shared_hand_frames={}
    for obj in bpy.context.scene.objects:
        if obj.type!="MESH" or obj in original_hands.values():continue
        changed_groups={group.index:group.name for group in obj.vertex_groups if group.name.startswith(hand_prefixes)}
        for vertex in obj.data.vertices:
            for group in vertex.groups:
                if group.group in changed_groups and group.weight>1e-6:
                    name=changed_groups[group.group];bone=original_rig.data.bones[name]
                    shared_hand_frames[name]={"matrix":bone.matrix_local.copy(),"length":bone.length}
    staging = original_rig.copy()
    staging.data = original_rig.data.copy()
    staging.name = "Hand revision staging rig"
    bpy.context.collection.objects.link(staging)
    source.RIG = staging
    source.active(staging)
    bpy.ops.object.mode_set(mode="EDIT")
    for bone in list(staging.data.edit_bones):
        if bone.name.startswith(digit_prefixes):
            staging.data.edit_bones.remove(bone)
    bpy.ops.object.mode_set(mode="OBJECT")
    source.SKIN = source.material("Revision base skin",(.52,.285,.185),.62)
    source.NAIL = source.material("Revision base nail",(.55,.325,.265),.34)
    hands,chains = {},{}
    for side,sign in (("l",-1),("r",1)):
        hands[side],chains[side] = source.make_hand(args.source,side,sign,extra_subdivision=1,preserve_wrist=True)
    errors={name:max(abs(a-b) for row,other in zip(staging.data.bones[name].matrix_local,frame)
        for a,b in zip(row,other)) for name,frame in fixed_frames.items()}
    if any(staging.data.bones[name].matrix_local!=frame or staging.data.bones[name].length!=fixed_lengths[name]
        for name,frame in fixed_frames.items()):
        raise RuntimeError("Non-hand rest frame changed in staging: "+str(max(errors,key=errors.get)))
    for name,item in shared_hand_frames.items():
        bone=staging.data.bones[name]
        if bone.matrix_local!=item["matrix"] or bone.length!=item["length"]:
            raise RuntimeError("Non-hand mesh would change with reconstructed joint: "+name)
    # Retain the original rig object and all non-hand rest frames. Reuse the
    # validated datablock directly; matrix-to-edit-bone conversion adds roll error.
    original_rig.data=staging.data
    for side,hand in hands.items():
        original = original_hands[side]
        object_name,mesh_name = original.name,original.data.name
        old_mesh = original.data
        bpy.data.objects.remove(original,do_unlink=True)
        if old_mesh.users == 0:
            bpy.data.meshes.remove(old_mesh)
        hand.name = object_name
        hand.data.name = mesh_name
        world = hand.matrix_world.copy()
        hand.parent = original_rig
        hand.matrix_world = world
        for modifier in hand.modifiers:
            if modifier.type == "ARMATURE":
                modifier.object = original_rig
                modifier.use_deform_preserve_volume = False
    bpy.data.objects.remove(staging,do_unlink=True)
    source.RIG = original_rig
    contacts = source.add_contact_markers(hands,chains,update_existing=True)
    foot_contacts = {name:{"pointBlender":[item["world"][0],-item["world"][2],item["world"][1]],
        "normalBlender":[item["normalWorld"][0],-item["normalWorld"][2],item["normalWorld"][1]],
        "sourceMesh":item["sourceMesh"]} for name,item in reference_metadata["feet"]["right"]["contacts"].items()}
    surfaces = load_module("performer_surfaces",Path(__file__).with_name("refine_performer_surfaces.py"))
    optics = surfaces.refine_hands(original_rig,hands)
    (output/"hand-optics.json").write_text(json.dumps(optics,indent=2)+"\n")
    validation = source.validate_skin_contacts(hands,contacts,foot_contacts)
    assert all(original_rig.data.bones[name].matrix_local == frame for name,frame in fixed_frames.items())
    assert all(original_rig.data.bones[name].length == length for name,length in fixed_lengths.items())
    objects = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    source.active(original_rig)
    for obj in objects:
        if obj in hands.values():source.ensure_weights(obj)
        obj.select_set(True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(output/"performer.blend"))
    glb = output/"performer.glb"
    bpy.ops.export_scene.gltf(filepath=str(glb),export_format="GLB",use_selection=True,
        export_yup=True,export_apply=False,export_animations=False,export_tangents=False,
        export_extras=True,export_morph=True,export_skins=True)
    metadata = source.export_metadata(glb,contacts,foot_contacts,objects,validation)
    metadata["mechanicalRevision"] = {
        "referenceSha256":hashlib.sha256((reference/"performer.glb").read_bytes()).hexdigest(),
        "sourceMultiresLevel":1,"extraCatmullClarkLevels":1,
        "fixedDeformingFramesAndLengths":False,"fixedNonHandFramesAndLengths":True,
        "referenceDigitFramesReused":False,"referenceWristFramesPreserved":True,
        "handSourceFrame":source.HAND_CALIBRATION_RECORD["handSourceFrame"],
        "nonHandMeshSharedJointsCheckedExactly":sorted(shared_hand_frames),
        "cuffWeightRevision":cuff_weight_revision,
        "stagingFrameMaxCoefficientError":max(errors.values()),
        "stagingFrameScope":"Rebuilt hand/digit frames stay in the staging datablock; every non-hand frame and length is checked exactly before assigning it to the original rig object",
        "preserved":"Body, garments, shoes, wrist and non-hand joint rest frames and lengths, uniform adult hand size",
        "changed":"Source hand anatomy basis, measured source wrist section, digit rest frames, hand skin weights, surface normals, dorsal optics, distal pad markers, and cuff digit weights transferred to the wrist",
        "validationScope":"Structural and basic pad/skin checks only; new trajectory and joint-domain review required",
    }
    (output/"performer-rig.json").write_text(json.dumps(metadata,indent=2)+"\n")
    print("HAND_SURFACE_REVISION "+json.dumps({"sha256":hashlib.sha256(glb.read_bytes()).hexdigest(),
        "stats":metadata["stats"],"revision":metadata["mechanicalRevision"],
        "subdivision":{side:source.HAND_FITS[side]["surfaceSubdivision"] for side in hands}}),flush=True)


if __name__ == "__main__":
    main()
