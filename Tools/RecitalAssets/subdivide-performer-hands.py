"""Rebuild isolated anatomical hands while keeping a reviewed actor's body.

Pass the reviewed actor directory through --reference-dir. Hands are fitted
and skinned from the currently calibrated raw CC0 source, with one additional
Catmull-Clark step before rest flexion. Old digit frames are never reused.
Wrists and non-digit bones stay exact. Original cuffs and their sleeve seam
are retained for review; clearance against the new wrist is not accepted.
Contact markers and dorsal optical detail are rebuilt from the new surface.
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


def validate_reference(reference, metadata, generator, workspace):
    """Validate the actual reference facts before creating a candidate output."""
    import numpy as np
    import tempfile
    from mathutils import Matrix, Vector
    from mathutils.bvhtree import BVHTree
    from io_scene_gltf2.io.imp.gltf2_io_gltf import glTFImporter

    reader=load_module("reference_glb_reader",Path(__file__).with_name("verify-performer-mechanics.py"))
    glb=reference/"performer.glb"
    asset=reader.load_glb(glb)
    native=glTFImporter(str(glb),{"import_user_extensions":[]})
    try:native.read();native.checks()
    finally:native.log.flush()
    document=asset[0]
    # Decode every declared attribute/morph/index/inverse-bind accessor, including
    # ones outside the two replaced hands. The shared reader owns byte bounds.
    for index in range(len(document.get("accessors",[]))):reader.accessor(asset,index)
    frames,parents=generator.gltf_world_matrices(document)
    names={node.get("name"):index for index,node in enumerate(document["nodes"])}
    if len(names)!=len(document["nodes"]):raise RuntimeError("Reference GLB node names are not unique")
    rig=bpy.data.objects.get("PerformerRig")
    if rig is None or rig.type!="ARMATURE":raise RuntimeError("Reference blend has no performer rig")
    if metadata.get("root")!="PerformerRig" or set(metadata["bones"])!={b.name for b in rig.data.bones}:
        raise RuntimeError("Reference metadata/blend bone identity mismatch")
    to_gltf=Matrix(((1,0,0,0),(0,0,1,0),(0,-1,0,0),(0,0,0,1)))
    maximum=0.
    def close(left,right,label,tolerance=2e-6):
        nonlocal maximum
        a,b=np.asarray(left,dtype=float),np.asarray(right,dtype=float)
        if a.shape!=b.shape or not np.isfinite(a).all() or not np.isfinite(b).all():
            raise RuntimeError("Reference invalid numeric fact: "+label)
        error=float(np.max(np.abs(a-b)));maximum=max(maximum,error)
        if error>tolerance:raise RuntimeError("Reference fact mismatch: "+label+" / "+str(error))
    for name,item in metadata["bones"].items():
        if name not in names:raise RuntimeError("Reference GLB omitted bone: "+name)
        index=names[name];world=frames[index];bone=rig.data.bones[name]
        close(np.asarray(item["restWorldMatrix"]).reshape(4,4).T,world,"metadata GLB rest/"+name)
        close(item["headWorld"],world.translation,"metadata GLB head/"+name)
        close(to_gltf@rig.matrix_world@bone.matrix_local,world,"blend GLB rest/"+name)
        close(to_gltf@(rig.matrix_world@bone.tail_local),item["tailWorld"],"blend metadata tail/"+name)
        close(rig.pose.bones[name].matrix,bone.matrix_local,"blend neutral pose/"+name)
        gltf_parent=document["nodes"][parents[index]].get("name") if index in parents else None
        blend_parent=bone.parent.name if bone.parent else rig.name
        if item["parent"]!=gltf_parent or blend_parent!=gltf_parent:
            raise RuntimeError("Reference bone parent mismatch: "+name)
    merge=load_module("reference_authoring_skin",Path(__file__).with_name("merge-performer-appearance.py"))
    records,surfaces=merge.authoring_skin_records(glb)
    for row in records:
        name=row["name"];obj=row["object"]
        source_keys=obj.data.shape_keys
        keys={key.name:key for key in source_keys.key_blocks if key.name!="Basis"} if source_keys else {}
        if set(keys)!=set(row["morphs"]):raise RuntimeError("Reference blend GLB morph identity mismatch: "+name)
        basis=source_keys.key_blocks["Basis"].data if source_keys else obj.data.vertices
        rest=np.asarray([tuple(v.co) for v in basis])
        linear=np.asarray((to_gltf@obj.matrix_world).to_3x3())
        for key,shape in keys.items():
            delta=(np.asarray([tuple(v.co) for v in shape.data])-rest)@linear.T
            close(delta[row["mapping"]],row["morphs"][key],"blend GLB morph/"+name+"/"+key)
        # Compare inverse-bind facts, not only a neutral surface where weights cancel.
        for joint,inverse in zip(row["jointNames"],row["inverseBind"]):
            if joint not in metadata["bones"]:raise RuntimeError("Reference skin uses an undeclared joint")
            close(frames[names[joint]],np.linalg.inv(inverse),"GLB inverse bind/"+joint)
    # The glTF exporter drops/re-normalizes tiny source influences. Compare its
    # actual output through the existing all-mesh checker; never loosen a raw
    # weight threshold or silently align a corrupted reference before checking.
    workspace.mkdir(parents=True,exist_ok=True)
    selected=list(bpy.context.selected_objects);active=bpy.context.view_layer.objects.active
    try:
        bpy.ops.object.select_all(action="DESELECT");rig.select_set(True)
        bpy.context.view_layer.objects.active=rig
        for obj in bpy.context.scene.objects:
            if obj.type=="MESH":obj.select_set(True)
        with tempfile.TemporaryDirectory(prefix="reference-check-",dir=workspace) as directory:
            check=Path(directory)
            bpy.ops.export_scene.gltf(filepath=str(check/"performer.glb"),export_format="GLB",use_selection=True,
                export_yup=True,export_apply=False,export_animations=False,export_tangents=False,
                export_extras=True,export_attributes=any("_R1_AUTHOR_VERTEX" in primitive["attributes"]
                    for mesh in document["meshes"] for primitive in mesh["primitives"]),
                export_morph=True,export_skins=True)
            (check/"performer-rig.json").write_text(json.dumps(metadata))
            roundtrip=reader.compare(reference,check,allow_surface_optics=True)
            if not roundtrip["identical"]:
                raise RuntimeError("Reference blend GLB exported mechanical/material mismatch: "+json.dumps(roundtrip))
    finally:
        bpy.ops.object.select_all(action="DESELECT")
        for obj in selected:obj.select_set(True)
        bpy.context.view_layer.objects.active=active
    skin=merge.verify_authoring_skin_pose(records)
    foot=metadata["feet"]["right"]
    if foot["bone"]!="foot_r" or set(foot["contacts"])!={"heel_r","pedal_contact_r"}:
        raise RuntimeError("Reference right foot identity mismatch")
    foot_world=frames[names[foot["bone"]]]
    meshes={row["name"]:row for row in records}
    foot_report={}
    for name,item in foot["contacts"].items():
        close(item["world"],frames[names[name]].translation,"foot marker/"+name)
        close(foot_world@Vector(item["localOffset"]),item["world"],"foot local offset/"+name)
        normal=Vector(item["normalWorld"]);local=Vector(item["normalLocal"])
        close([normal.length,local.length],[1.,1.],"foot unit normal/"+name)
        close(foot_world.to_3x3()@local,normal,"foot local normal/"+name)
        if item["sourceMesh"]!="Performer_Loafer_r" or item["sourceMesh"] not in meshes:
            raise RuntimeError("Reference foot source mesh mismatch")
        row=meshes[item["sourceMesh"]];node=document["nodes"][names[row["name"]]]
        triangles=[];offset=0
        for primitive in document["meshes"][node["mesh"]]["primitives"]:
            if primitive.get("mode",4)!=4:raise RuntimeError("Reference foot requires actual triangles")
            ids=[v[0] for v in reader.accessor(asset,primitive["indices"])[1]]
            count=document["accessors"][primitive["attributes"]["POSITION"]]["count"]
            if len(ids)%3 or any(v<0 or v>=count for v in ids):raise RuntimeError("Reference invalid foot indices")
            triangles.extend(tuple(offset+ids[j+k] for k in range(3)) for j in range(0,len(ids),3));offset+=count
        tree=BVHTree.FromPolygons([Vector(p) for p in row["positions"]],triangles,all_triangles=True)
        position,surface_normal,_,distance=tree.find_nearest(Vector(item["world"]))
        if position is None or distance>2e-6 or surface_normal.dot(normal)<1-2e-5:
            raise RuntimeError("Reference foot contact differs from actual GLB outsole: "+name)
        foot_report[name]={"surfaceDistanceM":float(distance),"normalDot":float(surface_normal.dot(normal))}
    return {"container":"Shared GLB reader plus installed Blender glTF schema/checks",
        "sourceReaderSHA256":hashlib.sha256(Path(__file__).with_name("verify-performer-mechanics.py").read_bytes()).hexdigest(),
        "sourceSkinVerifierSHA256":hashlib.sha256(Path(__file__).with_name("merge-performer-appearance.py").read_bytes()).hexdigest(),
        "bones":len(metadata["bones"]),"maximumFactCoefficientDifference":maximum,
        "authoringSurfaces":surfaces,"exportedReferenceIdentity":roundtrip,"neutralSkin":skin,"footContacts":foot_report,
        "scope":"Input consistency for the actual generated performer subset; not anatomy, motion or full glTF-conformance certification."}


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True, help="Verified Human Base Meshes v1.0.0 blend")
    parser.add_argument("--reference-dir", type=Path, required=True, help="Reviewed performer.blend, performer.glb and performer-rig.json")
    parser.add_argument("--cmc-source-correctives", action="store_true", help="Reproduce the unaccepted 27-shape research control; not a native acceptance")
    parser.add_argument("--output-dir", type=Path, required=True)
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    reference=args.reference_dir.resolve()
    output=args.output_dir.resolve()
    source=load_module("performer_source",Path(__file__).with_name("performer.py"))
    protected=source.MODEL_RESOURCES
    if output==reference or output==protected or output.is_relative_to(protected):
        raise RuntimeError("Candidate output must not replace reference or default assets")
    if output.exists():raise RuntimeError("Candidate output must be a new directory")
    required=[reference/name for name in ("performer.blend","performer.glb","performer-rig.json")]
    if not all(p.is_file() for p in required):raise RuntimeError("Complete reference performer input is required")
    reference_metadata=json.loads((reference/"performer-rig.json").read_text())
    inputs={str(p):hashlib.sha256(p.read_bytes()).hexdigest() for p in [*required,args.source.resolve()]}
    source_module=load_module("validated_hand_source",Path(__file__).with_name("whole_body_hand_source.py"))
    source_module.validate_source(args.source)
    bpy.ops.wm.open_mainfile(filepath=str(reference/"performer.blend"))
    reference_validation=validate_reference(reference,reference_metadata,source,output.parent)
    output.mkdir(parents=True)
    (output/"reference-validation.json").write_text(json.dumps(reference_validation,indent=2)+"\n")
    source.OUT=output
    source.configure_whole_body_hand(args.source)

    original_rig = bpy.data.objects["PerformerRig"]
    original_hands = {side:bpy.data.objects["Performer_Hand_"+side] for side in ("l","r")}
    original_cuffs = {side:bpy.data.objects["Performer_Cuff_"+side] for side in ("l","r")}
    digit_prefixes=("thumb_","index_","middle_","ring_","little_")
    hand_prefixes=("hand_",*digit_prefixes)
    fixed_frames = {bone.name:bone.matrix_local.copy() for bone in original_rig.data.bones if not bone.name.startswith(digit_prefixes)}
    fixed_lengths = {bone.name:bone.length for bone in original_rig.data.bones if not bone.name.startswith(digit_prefixes)}
    shared_hand_frames={}
    for obj in bpy.context.scene.objects:
        if obj.type!="MESH" or obj in original_hands.values() or obj in original_cuffs.values():continue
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
    # This control changes only the two hand bindings. Keep reviewed cuffs and
    # sweater bytes; actual new hand/cuff clearance must be measured separately.
    cuffs=list(original_cuffs.values())
    contacts = source.add_contact_markers(hands,chains,update_existing=True)
    foot_contacts = {name:{"pointBlender":[item["world"][0],-item["world"][2],item["world"][1]],
        "normalBlender":[item["normalWorld"][0],-item["normalWorld"][2],item["normalWorld"][1]],
        "sourceMesh":item["sourceMesh"]} for name,item in reference_metadata["feet"]["right"]["contacts"].items()}
    surfaces = load_module("performer_surfaces",Path(__file__).with_name("refine_performer_surfaces.py"))
    optics = surfaces.refine_hands(original_rig,hands)
    (output/"hand-optics.json").write_text(json.dumps(optics,indent=2)+"\n")
    validation = source.validate_skin_contacts(hands,contacts,foot_contacts)
    if args.cmc_source_correctives:
        corrective_module=load_module("cmc_source_correctives",Path(__file__).with_name("cmc_source_correctives.py"))
        corrective_module.build(original_rig,hands,contacts,output)
    assert all(original_rig.data.bones[name].matrix_local == frame for name,frame in fixed_frames.items())
    assert all(original_rig.data.bones[name].length == length for name,length in fixed_lengths.items())
    objects = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    source.stamp_author_vertex_ids(objects)
    source.active(original_rig)
    for obj in objects:
        if obj in hands.values() or obj in cuffs:source.ensure_weights(obj)
        obj.select_set(True)
    bpy.context.preferences.filepaths.save_version = 0
    bpy.ops.wm.save_as_mainfile(filepath=str(output/"performer.blend"))
    glb = output/"performer.glb"
    bpy.ops.export_scene.gltf(filepath=str(glb),export_format="GLB",use_selection=True,
        export_yup=True,export_apply=False,export_animations=False,export_tangents=False,
        export_extras=True,export_attributes=True,export_morph=True,export_skins=True)
    metadata = source.export_metadata(glb,contacts,foot_contacts,objects,validation)
    if args.cmc_source_correctives:
        metadata["poseCorrectives"]={"contract":"pose-correctives.json","shapeKeysPerHand":27,"driver":"CMC source-relative rotation vector; continuous tensor quadratic field","fullPerformanceAccepted":False}
    metadata["mechanicalRevision"] = {
        "referenceSha256":hashlib.sha256((reference/"performer.glb").read_bytes()).hexdigest(),
        "sourceMultiresLevel":1,"extraCatmullClarkLevels":1,
        "bindingMethod":"Blender native automatic heat weights, current four-influence surface/export contract",
        "fixedDeformingFramesAndLengths":False,"fixedNonHandFramesAndLengths":True,
        "referenceDigitFramesReused":False,"rebuiltDigitFramesRequiredExactlyEqual":False,
        "referenceWristFramesPreserved":True,"contactMarkersRecalibrated":True,
        "handSourceFrame":source.HAND_CALIBRATION_RECORD["handSourceFrame"],
        "nonHandMeshSharedJointsCheckedExactly":sorted(shared_hand_frames),
        "cuffReconstruction":False,"referenceCuffsAndSleevePreserved":True,
        "stagingFrameMaxCoefficientError":max(errors.values()),
        "preserved":"All non-digit bone frames/lengths and non-hand meshes/materials/morphs; original cuffs and sweater retained pending new clearance review",
        "changed":"Whole-body sculpted source replaces separate hands; newly calibrated digit frames, native heat bindings, rest-baked surface, remeasured skin contacts, source UV material mapping and cap UV",
        "validationScope":"Structural and isolated actual pad/skin checks only; new complete trajectory and actual cuff/hand clearance review required",
    }
    metadata["wristGarments"]={side:{
        "status":"Reference cuff and full sleeve retained; new hand clearance requires independent review",
        "referencePerformerSha256":metadata["mechanicalRevision"]["referenceSha256"],
        "referenceFit":reference_metadata["wristGarments"][side],
        "requiredReview":"Actual new GLB cuff/hand clearance through wrist and forearm motion"}
        for side in ("l","r")}
    metadata["version"]=2
    metadata["source"]["objects"]=[n for n in metadata["source"]["objects"] if n!="Hand  - Realistic"]
    metadata["source"]["wholeBodyHandCalibration"]=source.SOURCE_CALIBRATION
    metadata["mechanicalRevision"].update(candidateIdentity=output.name,fullPerformanceAccepted=False,
        anatomyAccepted=False,defaultPromotionAllowed=False)
    for hand in metadata["hands"].values():
        thumb=hand["fingers"]["thumb"]
        thumb["anatomicalJointNames"]=["CMC orientation proxy","MCP","IP"]
        thumb["motionBasisVersion"]="J-thumb-distal-and-palm-frame-v2"
        thumb["motionBasisScope"]="CMC is a wrist-referenced orientation proxy; MCP/IP follow actual distal source section. Not measured physiological axes."
        thumb["defaultRest"]="Original calibrated whole-body CC0 thumb source posture"
    metadata["motionValidation"]["fullTrajectoryStatus"]="pending same-version contact model and complete performance"
    metadata["generationInputs"]=inputs
    metadata["referenceValidation"]=reference_validation
    metadata["candidateStatus"]={"anatomyAccepted":False,"fullPerformanceAccepted":False,
        "defaultPromotionAllowed":False,"completeNativeCharacterValidated":False,
        "formalContactSolverSupportsCorrectives":False}
    sources=["performer.py","subdivide-performer-hands.py","whole_body_hand_source.py",
        "refine_performer_surfaces.py","hand-calibration.json","source-fold-repair.py","source-fold-patch.json"]
    sources.extend(("verify-performer-mechanics.py","merge-performer-appearance.py"))
    if args.cmc_source_correctives:sources.append("cmc_source_correctives.py")
    metadata["generationSources"]={n:hashlib.sha256(
        (source.MODEL_RESOURCES/n if n in ("hand-calibration.json","source-fold-patch.json") else Path(__file__).with_name(n)).read_bytes()
    ).hexdigest() for n in sources}
    for path,digest in inputs.items():
        if hashlib.sha256(Path(path).read_bytes()).hexdigest()!=digest:raise RuntimeError("Reference input changed during candidate generation")
    (output/"performer-rig.json").write_text(json.dumps(metadata,indent=2)+"\n")
    print("HAND_SURFACE_REVISION "+json.dumps({"sha256":hashlib.sha256(glb.read_bytes()).hexdigest(),
        "stats":metadata["stats"],"revision":metadata["mechanicalRevision"],
        "subdivision":{side:source.HAND_FITS[side]["surfaceSubdivision"] for side in hands}}),flush=True)


if __name__ == "__main__":
    main()
