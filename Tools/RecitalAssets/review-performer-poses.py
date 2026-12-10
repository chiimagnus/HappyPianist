"""Replay supplied Three.js skeletal poses in Blender, verify real skin, and render.

Open the candidate performer.blend and pass --poses frozen world matrices,
actual skinned samples and asset hashes. Packets with pianoKeys use the actual
piano GLB; isolated optical studies keep their declared reference background.
This tool never saves or edits the candidate asset.
"""
import argparse
import hashlib
import importlib.util
import json
import sys
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector


def matrix(values):
    array = np.asarray(values, dtype=float)
    if array.shape != (16,) or not np.isfinite(array).all():
        raise RuntimeError('Pose matrices require 16 finite column-major coefficients')
    result = Matrix([[values[column*4+row] for column in range(4)] for row in range(4)])
    if max(abs(result[3][i] - (1 if i == 3 else 0)) for i in range(4)) > 1e-6 or abs(result.determinant()) < 1e-10:
        raise RuntimeError('Pose matrices must be nonsingular affine transforms')
    return result


def main():
    parser = argparse.ArgumentParser()
    input_group = parser.add_mutually_exclusive_group(required=True)
    input_group.add_argument("--poses", type=Path)
    input_group.add_argument("--neutral-only", action="store_true", help="Render a new geometry candidate without making captured-motion verification claims")
    parser.add_argument("--prefix", default="captured")
    parser.add_argument("--piano", type=Path, help="Actual piano GLB; automatically uses the project asset for pianoKeys packets")
    parser.add_argument("--verify-only", action="store_true")
    parser.add_argument("--render-frame", type=int, action="append", help="Render only these zero-based frame indices; still verify every supplied pose")
    parser.add_argument("--optics-only", action="store_true", help="Render only neutral details after pose verification")
    parser.add_argument("--details", default="hands,face,side", help="Comma-separated neutral views: hands,hand-detail,face,side,body,body-side,forearms,shoulder; empty skips neutral views")
    parser.add_argument("--posed-details", default="", help="Render supplied poses from face,side,body,body-side,forearms,shoulder views instead of the hand views")
    parser.add_argument("--normal-comparison", action="store_true", help="Also render the same hand detail with optical normal strength set to zero")
    parser.add_argument("--lighting", choices=("studio","side-key"), default="studio", help="Preserved studio baseline or a lower-fill directional reference")
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    if not args.prefix or any(c not in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-_" for c in args.prefix):
        raise RuntimeError("Prefix must be a plain filename component")
    details = set(filter(None, args.details.split(",")))
    posed_details = set(filter(None, args.posed_details.split(",")))
    if not details.issubset({"hands", "hand-detail", "face", "side", "body", "body-side", "forearms", "shoulder"}) or not posed_details.issubset({"face", "side", "body", "body-side", "forearms", "shoulder"}):
        raise RuntimeError("Unknown detail view")
    if posed_details and (args.neutral_only or args.optics_only):
        raise RuntimeError("Posed details require a captured pose packet")
    root = Path(bpy.data.filepath).resolve().parent
    packet = {"frames": [], "hashes": {}} if args.neutral_only else json.loads(args.poses.read_text())
    render_indices = set(range(len(packet["frames"]))) if args.render_frame is None else set(args.render_frame)
    if any(index < 0 or index >= len(packet["frames"]) for index in render_indices):
        raise RuntimeError("Render frame index is outside the supplied pose packet")
    candidate = root/"performer.glb"
    candidate_sha = hashlib.sha256(candidate.read_bytes()).hexdigest()
    renderer_sha = hashlib.sha256(Path(__file__).read_bytes()).hexdigest()
    if args.neutral_only:
        args.optics_only = True
    else:
        if not packet["frames"]:
            raise RuntimeError("A pose packet must contain actual pose rows")
        # Frozen historical pose packets use the original asset keys.
        declared = [value for key, value in packet["hashes"].items()
                    if key == "public/assets/r1/performer.glb" or
                    (Path(key).is_absolute() and Path(key).resolve() == candidate)]
        if not declared or any(value != candidate_sha for value in declared):
            raise RuntimeError("Pose packet performer identity does not match the opened candidate")
    rig = bpy.data.objects["PerformerRig"]
    skin_module_path=Path(__file__).with_name("merge-performer-appearance.py")
    skin_spec=importlib.util.spec_from_file_location("reviewed_performer_skin",skin_module_path)
    skin_module=importlib.util.module_from_spec(skin_spec);skin_spec.loader.exec_module(skin_module)
    skin_records,skin_contract=skin_module.authoring_skin_records(candidate)
    to_blender = Matrix(((1,0,0,0), (0,0,-1,0), (0,1,0,0), (0,0,0,1)))
    to_gltf = to_blender.inverted()
    piano_nodes, piano_rest, piano_keys = {}, {}, {}
    piano_proof = {"mode": "isolated optical reference only; no piano contact verification"}
    use_piano = args.piano is not None or any("pianoKeys" in frame for frame in packet["frames"])
    if use_piano:
        piano_path = (args.piano or Path(__file__).resolve().parents[2]/"Resources/Recital/Models/piano.glb").resolve()
        geometry_path = piano_path.with_name("piano-geometry.json")
        piano_sha = hashlib.sha256(piano_path.read_bytes()).hexdigest()
        geometry_sha = hashlib.sha256(geometry_path.read_bytes()).hexdigest()
        if packet["frames"]:
            for name, digest in [("piano.glb", piano_sha), ("piano-geometry.json", geometry_sha)]:
                if packet["hashes"].get("public/assets/r1/"+name) != digest:
                    raise RuntimeError("Pose packet piano identity mismatch: " + name)
        geometry = json.loads(geometry_path.read_text())
        piano_keys = {key["node"]: key for key in geometry["keys"]}
        if len(piano_keys) != 88 or {key["midi"] for key in piano_keys.values()} != set(range(21,109)):
            raise RuntimeError("Actual piano geometry must cover A0-C8 exactly once")
        pedal = geometry["sustain"]
        has_pedal = any("pianoPedal" in frame for frame in packet["frames"])
        if has_pedal and not all("pianoPedal" in frame for frame in packet["frames"]):
            raise RuntimeError("Pedal replay requires a complete pedal pose for every frame")
        for frame in packet["frames"]:
            rows = frame.get("pianoKeys", [])
            if len(rows) != 88 or {row["node"] for row in rows} != set(piano_keys):
                raise RuntimeError("Actual piano pose requires all 88 recorded key matrices")
            for row in rows:
                key = piano_keys[row["node"]]
                depth, angle = row["depth"], row["rotationX"]
                if row["midi"] != key["midi"] or not np.isfinite([depth,angle]).all() or not 0 <= depth <= 1 or abs(angle-key["maxAngle"]*depth) > 1e-6:
                    raise RuntimeError("Recorded key identity or angle violates the actual geometry")
                expected = Matrix.Translation(Vector(key["pivot"])) @ Matrix.Rotation(angle,4,"X")
                if np.max(np.abs(np.array(matrix(row["worldMatrix"]))-np.array(expected))) > 2e-6:
                    raise RuntimeError("Recorded key matrix violates its actual pivot and depth")
            if has_pedal:
                row = frame["pianoPedal"]
                depth, angle = row["depth"], row["rotationX"]
                if row["node"] != pedal["node"] or not np.isfinite([depth,angle]).all() or not 0 <= depth <= 1 or abs(angle-pedal["maxAngle"]*depth) > 1e-6:
                    raise RuntimeError("Recorded pedal identity or angle violates the actual geometry")
                expected = Matrix.Translation(Vector(pedal["pivot"])) @ Matrix.Rotation(angle,4,"X")
                if np.max(np.abs(np.array(matrix(row["worldMatrix"]))-np.array(expected))) > 2e-6:
                    raise RuntimeError("Recorded pedal matrix violates its actual pivot and depth")
        before = set(bpy.data.objects)
        bpy.ops.import_scene.gltf(filepath=str(piano_path))
        imported = {obj.name:obj for obj in set(bpy.data.objects)-before}
        if {name for name in imported if name.startswith("key_") and name[4:].isdigit()} != set(piano_keys):
            raise RuntimeError("Imported piano GLB does not contain exactly the recorded key pivots")
        for name,key in piano_keys.items():
            obj = imported[name]
            expected = to_blender @ Matrix.Translation(Vector(key["pivot"])) @ to_gltf
            if np.max(np.abs(np.array(obj.matrix_world)-np.array(expected))) > 2e-6:
                raise RuntimeError("Imported piano rest axes disagree with the actual keyboard: " + name)
            piano_nodes[name], piano_rest[name] = obj, obj.matrix_world.copy()
        if has_pedal:
            obj = imported.get(pedal["node"])
            expected = to_blender @ Matrix.Translation(Vector(pedal["pivot"])) @ to_gltf
            if obj is None or np.max(np.abs(np.array(obj.matrix_world)-np.array(expected))) > 2e-6:
                raise RuntimeError("Imported pedal rest frame disagrees with the actual contract")
            piano_nodes[pedal["node"]], piano_rest[pedal["node"]] = obj, obj.matrix_world.copy()
        piano_proof = {"mode":"actual piano GLB and all 88 supplied key matrices" if packet["frames"] else "actual piano GLB at rest; no captured playing key matrices", "pedalPoseSupplied":has_pedal, "path":str(piano_path),
                       "sha256":piano_sha, "geometrySha256":geometry_sha, "importedObjects":len(imported)}
    saved = {bone.name: bone.matrix_basis.copy() for bone in rig.pose.bones}
    saved_world = rig.matrix_world.copy()
    order = sorted(rig.pose.bones, key=lambda bone: len(bone.parent_recursive))
    shapes = {obj.name: {key.name: key.value for key in obj.data.shape_keys.key_blocks if key.name != "Basis"}
              for obj in bpy.context.scene.objects if obj.type == "MESH" and obj.data.shape_keys}
    if any(set(frame["bind"]) != set(saved) or set(frame["bones"]) != set(saved) for frame in packet["frames"]):
        raise RuntimeError("Every pose must contain the complete candidate bone set")
    bind_error = max(max(abs(a-b) for left, right in zip(rig.data.bones[name].matrix_local,
                     to_blender @ matrix(item["worldMatrix"])) for a, b in zip(left, right))
                     for name, item in packet["frames"][0]["bind"].items()) if packet["frames"] else None
    if bind_error is not None and bind_error > .00002:
        raise RuntimeError("Captured GLB and Blender rest frames disagree: " + str(bind_error))

    def apply_frame(frame):
        rig.matrix_world = saved_world
        desired_keys = {}
        supplied_transforms = list(frame.get("pianoKeys", []))
        if "pianoPedal" in frame:
            supplied_transforms.append(frame["pianoPedal"])
        for row in supplied_transforms:
            desired = to_blender @ matrix(row["worldMatrix"]) @ to_gltf
            piano_nodes[row["node"]].matrix_world = desired
            desired_keys[row["node"]] = desired
        for bone in order:
            bone.matrix = saved_world.inverted() @ to_blender @ matrix(frame["bones"][bone.name]["worldMatrix"])
            bpy.context.view_layer.update()
        for name, keys in shapes.items():
            target = frame.get("morphs", {}).get(name, {})
            for key, neutral in keys.items():
                bpy.data.objects[name].data.shape_keys.key_blocks[key].value = target.get(key, neutral)
        bpy.context.view_layer.update()
        bone_error = max((bone.head-(saved_world.inverted() @ to_blender @
            matrix(frame["bones"][bone.name]["worldMatrix"])).translation).length for bone in order)
        rows = []
        for source in frame["meshes"]:
            obj = bpy.data.objects[source["object"]]
            basis = obj.data.shape_keys.key_blocks["Basis"].data if obj.data.shape_keys else obj.data.vertices
            rest = np.array([list(vertex.co) for vertex in basis])
            evaluated = obj.evaluated_get(bpy.context.evaluated_depsgraph_get())
            mesh = evaluated.to_mesh()
            errors, mappings = [], []
            for sample in source["samples"]:
                point = to_blender @ Vector(sample["rest"])
                distances = np.linalg.norm(rest-np.array(point), axis=1)
                index = int(np.argmin(distances))
                actual = to_gltf @ (obj.matrix_world @ mesh.vertices[index].co)
                errors.append((actual-Vector(sample["posed"])).length)
                mappings.append(float(distances[index]))
            evaluated.to_mesh_clear()
            rows.append({"mesh": source["name"], "samples": len(errors),
                         "maxRestMappingErrorM": max(mappings), "maxActualSkinErrorM": max(errors)})
        if bone_error > .00001 or any(row["maxRestMappingErrorM"] > .000002 or
                                     row["maxActualSkinErrorM"] > .00001 for row in rows):
            raise RuntimeError("Captured pose reconstruction failed: " + str({"bones": bone_error, "skin": rows}))
        whole_skin=skin_module.verify_authoring_skin_pose(skin_records,
            {name:np.array(matrix(item["worldMatrix"])) for name,item in frame["bones"].items()})
        piano_error = max((float(np.max(np.abs(np.array(piano_nodes[name].matrix_world)-np.array(desired))))
                           for name,desired in desired_keys.items()), default=0)
        if piano_error > 2e-6:
            raise RuntimeError("Actual piano key world-matrix replay diverged")
        return {"time": frame["time"], "label":frame.get("label"), "maxBoneHeadErrorM": bone_error,
                "skin": rows, "wholeSkin":whole_skin, "pianoKeys":len(frame.get("pianoKeys", [])), "pianoPedal":"pianoPedal" in frame,
                "maxPianoMatrixCoefficientDifference":piano_error}

    proof = {"mode": "neutral geometry only" if args.neutral_only else "reconstruction from supplied pose matrices",
             "sourcePosePacket": None if args.neutral_only else str(args.poses.resolve()), "sourceHashes": packet["hashes"],
             "sourceDescription":packet.get("source"), "sourceScope":packet.get("scope"),
             "candidateSha256":candidate_sha, "blendSha256":hashlib.sha256(Path(bpy.data.filepath).read_bytes()).hexdigest(),
             "rendererSha256":renderer_sha, "skinVerifierSha256":hashlib.sha256(skin_module_path.read_bytes()).hexdigest(),
             "wholeSkinContract":skin_contract,"piano":piano_proof, "requestedRenderFrames":sorted(render_indices),
             "maxBindFrameCoefficientDifference": bind_error, "lighting": args.lighting,
             "floorPlaneZ": 0, "seating": "actual piano GLB bench" if use_piano else "optical reference bench",
             "renderedViews": [], "frames": [apply_frame(frame) for frame in packet["frames"]]}
    manifest = "neutral-render-manifest.json" if args.neutral_only else args.prefix+"-pose-verification.json"
    (root/manifest).write_text(json.dumps(proof, indent=2)+"\n")
    print(("NEUTRAL_RENDER_INPUT " if args.neutral_only else "POSE_PROOF ") + json.dumps(proof), flush=True)
    if args.verify_only:
        return

    def material(name, color, roughness=.8):
        result = bpy.data.materials.new(name)
        result.use_nodes = True
        result.node_tree.nodes.clear()
        shader = result.node_tree.nodes.new("ShaderNodeBsdfPrincipled")
        output = result.node_tree.nodes.new("ShaderNodeOutputMaterial")
        shader.inputs["Base Color"].default_value = (*color, 1)
        shader.inputs["Roughness"].default_value = roughness
        result.node_tree.links.new(shader.outputs["BSDF"], output.inputs["Surface"])
        return result

    scene = bpy.context.scene
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 24
    scene.cycles.device = "CPU"
    scene.cycles.use_denoising = True
    scene.world.color = (.18, .18, .18)
    scene.render.resolution_percentage = 100
    lights = [((1,1.5,2.6),200,2,(1,.82,.68)), ((-1.7,.5,1.6),100,2,(.68,.8,1)),
              ((0,-2,2.5),220,1.5,(1,.9,.78))]
    if args.lighting == "side-key":
        lights = [((-1,.35,1.4),100,.65,(1,.93,.86)), ((1.3,.8,1.7),24,1.5,(.78,.86,1)),
                  ((.7,-1.2,1.6),55,.8,(1,.87,.74))]
        world = bpy.data.worlds.new("Directional reference environment")
        world.use_nodes = True
        world.node_tree.nodes.clear()
        background = world.node_tree.nodes.new("ShaderNodeBackground")
        output = world.node_tree.nodes.new("ShaderNodeOutputWorld")
        background.inputs["Color"].default_value = (.05,.05,.05,1)
        background.inputs["Strength"].default_value = .15
        world.node_tree.links.new(background.outputs[0], output.inputs["Surface"])
        scene.world = world
    for location, power, size, color in lights:
        bpy.ops.object.light_add(type="AREA", location=location)
        light = bpy.context.object
        light.data.energy, light.data.size, light.data.color = power, size, color
        light.rotation_euler = (Vector((0,-.5,.9))-light.location).to_track_quat("-Z","Y").to_euler()
    bpy.ops.mesh.primitive_plane_add(size=200)
    bpy.context.object.data.materials.append(material("Preview floor", (.08,.095,.1), .9))
    if not use_piano:
        bpy.ops.mesh.primitive_cube_add(size=1, location=(0,-.72,.455))
        bench = bpy.context.object
        bench.scale = (.62,.36,.05)
        bench.data.materials.append(material("Optical reference bench", (.018,.024,.028), .7))
        bpy.ops.mesh.primitive_cube_add(size=1, location=(0,.02,.715))
        key = bpy.context.object
        key.scale = (1.22,.25,.045)
        key.data.materials.append(material("Optical reference plane; not actual keys", (.6,.61,.58), .5))
    bpy.ops.object.camera_add()
    camera = bpy.context.object
    scene.camera = camera

    def shot(name, location, target, lens, width=1300, height=1000):
        camera.location = location
        camera.rotation_euler = (Vector(target)-camera.location).to_track_quat("-Z","Y").to_euler()
        camera.data.lens = lens
        scene.render.resolution_x, scene.render.resolution_y = width, height
        output_name = (args.lighting+"-"+name) if args.lighting != "studio" else name
        scene.render.filepath = str(root/output_name)
        bpy.ops.render.render(write_still=True)
        proof["renderedViews"].append({"file": scene.render.filepath, "location": list(location),
                                      "target": list(target), "lensMm": lens, "width": width, "height": height,
                                      "cameraWorldMatrix": [list(row) for row in camera.matrix_world]})
        (root/manifest).write_text(json.dumps(proof, indent=2)+"\n")

    def body_shots(prefix, selected):
        if "body" in selected:
            shot(prefix+"body.png", (1.65,.65,1.35), (0,-.52,.69), 48, 1200, 1200)
        if "body-side" in selected:
            shot(prefix+"body-side.png", (2.4,-.50,1.15), (0,-.52,.68), 52, 1200, 1200)
        if "forearms" in selected:
            shot(prefix+"forearms.png", (.90,-.05,1.35), (.03,-.36,.88), 46, 1400, 1000)
        if "shoulder" in selected:
            shot(prefix+"shoulder.png", (.80,-1.15,1.25), (.15,-.60,.98), 55, 1100, 1000)

    def evaluated_eye_center():
        centers = []
        for side in ("l", "r"):
            eye = bpy.data.objects["Performer_Eye_" + side].evaluated_get(bpy.context.evaluated_depsgraph_get())
            mesh = eye.to_mesh()
            centers.append(sum((eye.matrix_world @ v.co for v in mesh.vertices), Vector()) / len(mesh.vertices))
            eye.to_mesh_clear()
        return sum(centers, Vector()) * .5

    if not args.optics_only:
        for index, frame in enumerate(packet["frames"]):
            if index not in render_indices:
                continue
            apply_frame(frame)
            tag = str(frame["time"]).replace(".", "-")
            if not posed_details:
                if use_piano:
                    shot(args.prefix+"-"+tag+"-front.png", (.65,-.30,1.03), (.04,-.07,.78), 55)
                    shot(args.prefix+"-"+tag+"-overhead.png", (.13,-.25,1.28), (.04,-.07,.78), 55)
                else:
                    shot(args.prefix+"-"+tag+"-front.png", (.12,.40,1.16), (0,-.13,.80), 45)
                    shot(args.prefix+"-"+tag+"-overhead.png", (.44,-.66,1.43), (0,-.11,.77), 40)
            else:
                eye = evaluated_eye_center()
                if "face" in posed_details:
                    shot(args.prefix+"-"+tag+"-face.png", eye+Vector((.21,.55,.065)), eye+Vector((0,0,.025)), 65, 1000, 1000)
                if "side" in posed_details:
                    shot(args.prefix+"-"+tag+"-side.png", eye+Vector((.65,.15,.06)), eye+Vector((0,-.025,.012)), 66, 1000, 1000)
                body_shots(args.prefix+"-"+tag+"-", posed_details)
    for name, value in saved.items():
        rig.pose.bones[name].matrix_basis = value
    for name, keys in shapes.items():
        for key, value in keys.items():
            bpy.data.objects[name].data.shape_keys.key_blocks[key].value = value
    rig.matrix_world = saved_world
    for name,value in piano_rest.items():
        piano_nodes[name].matrix_world = value
    bpy.context.view_layer.update()
    if "hands" in details:
        shot("hands-neutral.png", (0,.36,1.24), (0,-.14,.80), 48, 1400, 1000)
    if details & {"hands", "hand-detail"}:
        shot("hand-detail.png", (-.16,.07,1.04), (-.16,-.13,.79), 60, 1100, 1100)
        if args.normal_comparison:
            normals = [(node, node.inputs["Strength"].default_value)
                       for side in ("l", "r") for mat in bpy.data.objects["Performer_Hand_"+side].data.materials
                       for node in mat.node_tree.nodes if node.type == "NORMAL_MAP"]
            if not normals:
                raise RuntimeError("Normal comparison requested, but the hands have no normal-map nodes")
            for node, value in normals:
                node.inputs["Strength"].default_value = 0
            shot("hand-detail-normal-off.png", (-.16,.07,1.04), (-.16,-.13,.79), 60, 1100, 1100)
            for node, value in normals:
                node.inputs["Strength"].default_value = value
    # Frame the unchanged neutral eye surfaces, so pivot calibration does not move this comparison camera.
    eye = sum((sum((obj.matrix_world@v.co for v in obj.data.vertices), Vector())/len(obj.data.vertices)
               for obj in (bpy.data.objects["Performer_Eye_l"], bpy.data.objects["Performer_Eye_r"])), Vector())*.5
    if "face" in details:
        shot("face.png", eye+Vector((.21,.55,.065)), eye+Vector((0,0,.025)), 65, 1000, 1000)
    if "side" in details:
        shot("side.png", eye+Vector((.65,.15,.06)), eye+Vector((0,-.025,.012)), 66, 1000, 1000)
    body_shots("", details)
    print("POSE_RENDER complete; candidate asset unchanged", flush=True)


if __name__ == "__main__":
    main()
