"""Inspect a neutral performer against the current piano, without editing the source."""
import argparse
import hashlib
import importlib.util
import json
import sys
from pathlib import Path

import bpy
from mathutils import Vector


ROOT = Path(__file__).resolve().parents[3]
VIEWS = {"hands", "hand-detail", "face", "side", "body", "body-side", "forearms", "shoulder"}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--output-dir", type=Path, required=True)
    parser.add_argument("--piano", type=Path, default=ROOT / "Resources/App/R1StageAssets.bundle/piano.usdz")
    parser.add_argument("--geometry", type=Path, default=ROOT / "Resources/Recital/Models/piano-geometry.json")
    parser.add_argument("--details", default="hands,face,side", help="Comma-separated views: " + ",".join(sorted(VIEWS)))
    parser.add_argument("--verify-only", action="store_true")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    details = set(filter(None, args.details.split(",")))
    if not details.issubset(VIEWS):
        parser.error("Unknown detail view")
    root = args.output_dir.resolve()
    root.mkdir(parents=True, exist_ok=False)
    blend = Path(bpy.data.filepath).resolve()
    candidate = blend.with_name("performer.glb")
    piano = args.piano.resolve()
    geometry_path = args.geometry.resolve()
    geometry = json.loads(geometry_path.read_text())
    key_names = {key["node"] for key in geometry["keys"]}
    if len(key_names) != 88 or {key["midi"] for key in geometry["keys"]} != set(range(21,109)):
        raise RuntimeError("Expected all 88 calibrated piano keys")

    skin_module_path = Path(__file__).with_name("merge-performer-appearance.py")
    skin_spec = importlib.util.spec_from_file_location("reviewed_performer_skin", skin_module_path)
    skin_module = importlib.util.module_from_spec(skin_spec)
    skin_spec.loader.exec_module(skin_module)
    _, skin_contract = skin_module.authoring_skin_records(candidate)
    before = set(bpy.data.objects)
    bpy.ops.wm.usd_import(filepath=str(piano))
    imported = {obj.name for obj in set(bpy.data.objects) - before}
    if not key_names.issubset(imported):
        raise RuntimeError("Piano preview is missing calibrated keys")

    def digest(path):
        return hashlib.sha256(path.read_bytes()).hexdigest()

    proof = {"mode": "neutral geometry only", "candidateSha256": digest(candidate),
             "blendSha256": digest(blend), "rendererSha256": digest(Path(__file__)),
             "skinVerifierSha256": digest(skin_module_path), "wholeSkinContract": skin_contract,
             "pianoSha256": digest(piano), "geometrySha256": digest(geometry_path),
             "renderedViews": []}
    manifest = root / "neutral-render-manifest.json"
    manifest.write_text(json.dumps(proof, indent=2) + "\n")
    print("NEUTRAL_RENDER_INPUT " + json.dumps(proof), flush=True)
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
    for location, power, size, color in lights:
        bpy.ops.object.light_add(type="AREA", location=location)
        light = bpy.context.object
        light.data.energy, light.data.size, light.data.color = power, size, color
        light.rotation_euler = (Vector((0,-.5,.9))-light.location).to_track_quat("-Z","Y").to_euler()
    bpy.ops.mesh.primitive_plane_add(size=200)
    bpy.context.object.data.materials.append(material("Preview floor", (.08,.095,.1), .9))
    bpy.ops.object.camera_add()
    camera = bpy.context.object
    scene.camera = camera

    def shot(name, location, target, lens, width=1300, height=1000):
        camera.location = location
        camera.rotation_euler = (Vector(target)-camera.location).to_track_quat("-Z","Y").to_euler()
        camera.data.lens = lens
        scene.render.resolution_x, scene.render.resolution_y = width, height
        scene.render.filepath = str(root / name)
        bpy.ops.render.render(write_still=True)
        proof["renderedViews"].append({"file": scene.render.filepath, "location": list(location),
                                      "target": list(target), "lensMm": lens, "width": width, "height": height,
                                      "cameraWorldMatrix": [list(row) for row in camera.matrix_world]})
        manifest.write_text(json.dumps(proof, indent=2)+"\n")

    def body_shots(prefix, selected):
        if "body" in selected:
            shot(prefix+"body.png", (1.65,.65,1.35), (0,-.52,.69), 48, 1200, 1200)
        if "body-side" in selected:
            shot(prefix+"body-side.png", (2.4,-.50,1.15), (0,-.52,.68), 52, 1200, 1200)
        if "forearms" in selected:
            shot(prefix+"forearms.png", (.90,-.05,1.35), (.03,-.36,.88), 46, 1400, 1000)
        if "shoulder" in selected:
            shot(prefix+"shoulder.png", (.80,-1.15,1.25), (.15,-.60,.98), 55, 1100, 1000)

    if "hands" in details:
        shot("hands-neutral.png", (0,.36,1.24), (0,-.14,.80), 48, 1400, 1000)
    if details & {"hands", "hand-detail"}:
        shot("hand-detail.png", (-.16,.07,1.04), (-.16,-.13,.79), 60, 1100, 1100)
    # Frame the unchanged neutral eye surfaces, so pivot calibration does not move this comparison camera.
    eye = sum((sum((obj.matrix_world@v.co for v in obj.data.vertices), Vector())/len(obj.data.vertices)
               for obj in (bpy.data.objects["Performer_Eye_l"], bpy.data.objects["Performer_Eye_r"])), Vector())*.5
    if "face" in details:
        shot("face.png", eye+Vector((.21,.55,.065)), eye+Vector((0,0,.025)), 65, 1000, 1000)
    if "side" in details:
        shot("side.png", eye+Vector((.65,.15,.06)), eye+Vector((0,-.025,.012)), 66, 1000, 1000)
    body_shots("", details)
    print("NEUTRAL_RENDER complete; candidate asset unchanged", flush=True)


if __name__ == "__main__":
    main()
