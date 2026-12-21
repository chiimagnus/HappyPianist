"""Cold-load acceptance for the independent skeleton study."""

import argparse
import json
import math
import sys
from pathlib import Path

import bpy
from mathutils import Vector


def verify(folder, render):
    scene = bpy.context.scene
    meta = json.loads((folder / "rig.json").read_text())
    rig = bpy.data.objects["PianoSkeleton"]
    pedal = bpy.data.objects["Sustain pedal"]
    frames = meta["frames"]
    keyboard = {int(note): value for note, value in meta["keyboard"].items()}
    keys = {note: bpy.data.objects[f"Key/{note}"] for note in keyboard}
    assert rig["asset_id"] == meta["id"]
    assert len(keys) == meta["key_count"] == 88
    assert scene.render.fps == meta["fps"] and scene.frame_end == len(frames)
    assert set(meta["joints"]) == set(rig.data.bones.keys())
    assert not bpy.data.libraries
    assert not any(obj.vertex_groups or any(modifier.type == "ARMATURE" for modifier in obj.modifiers)
                   for obj in scene.objects if obj.type == "MESH")
    assert len(bpy.data.sounds) == 1 and bpy.data.sounds[0].packed_file
    fingers = {"thumb", "index", "middle", "ring", "little"}
    tips = [bone.name for bone in rig.pose.bones if bone.name.split(".")[0] in fingers and
            bone.name.split(".")[1] == ("02" if bone.name.startswith("thumb.") else "03")]
    assert len(tips) == 10
    radius = meta["fingertip_radius_m"]
    for name, record in meta["joints"].items():
        bone = rig.data.bones[name]
        assert (bone.parent.name if bone.parent else None) == record["parent"]
        assert (bone.head_local - Vector(record["head"])).length < 1e-6
        assert (bone.tail_local - Vector(record["tail"])).length < 1e-6
    lowest_gap = math.inf
    max_contact = max_pedal = max_step = 0.0
    previous = {}
    contact_count = 0
    worst = None
    fastest = None
    max_heel = 0.0
    for sample in range(2 * len(frames) - 1):
        index, subframe = sample // 2 + 1, (sample % 2) / 2
        scene.frame_set(index, subframe=subframe)
        expected = frames[index - 1]
        local_toe = pedal.matrix_world.inverted() @ rig.pose.bones["toe.R"].tail
        assert abs(local_toe.x) < .022 and -.124 < local_toe.y < 0
        max_pedal = max(max_pedal, abs(local_toe.z - radius))
        for side, position in meta["heel_m"].items():
            heel = bpy.data.objects[f"Heel/{side}"].matrix_world.translation
            max_heel = max(max_heel, (heel - Vector(position)).length)
        if subframe == 0:
            assert abs(pedal.rotation_euler.x - expected["pedal"]) < 1e-5
            for note, key in keys.items():
                assert abs(key.rotation_euler.x - expected["keys"].get(str(note), 0)) < 1e-5
            for name, position in expected["contact"].items():
                contact_count += 1
                max_contact = max(max_contact, (rig.pose.bones[name].tail - Vector(position)).length)
        for bone in rig.pose.bones:
            assert abs((bone.tail - bone.head).length - bone.bone.length) < 2e-6
            if bone.bone.use_connect:
                assert (bone.head - bone.parent.tail).length < 2e-6
            if bone.name in previous:
                step = (bone.tail - previous[bone.name]).length
                if step > max_step:
                    max_step, fastest = step, (index + subframe, bone.name)
            previous[bone.name] = bone.tail.copy()
        for name in tips:
            tip = rig.pose.bones[name].tail
            for note, shape in keyboard.items():
                if abs(tip.x - shape["x"]) > shape["width"] * .5 + radius:
                    continue
                local = keys[note].matrix_world.inverted() @ tip
                limits = ((-shape["width"] / 2, shape["width"] / 2),
                          (shape["front"] - .165, -.001), (-.012, 0))
                distance = math.sqrt(sum(max(low - value, value - high, 0)**2
                                         for value, (low, high) in zip(local, limits)))
                gap = distance - radius
                if gap < lowest_gap:
                    lowest_gap, worst = gap, (index + subframe, name, note, list(tip))
    summary = {"bones": len(rig.data.bones), "keys": len(keys), "frames": len(frames),
               "contact_samples": contact_count, "max_contact_error_mm": max_contact * 1000,
               "max_sustain_error_mm": max_pedal * 1000, "max_bone_step_mm": max_step * 1000,
               "max_heel_error_mm": max_heel * 1000, "subframe_samples": len(frames) - 1,
               "min_fingertip_clearance_mm": lowest_gap * 1000, "lowest_clearance": worst,
               "fastest_bone": fastest}
    print(json.dumps(summary, ensure_ascii=False), flush=True)
    assert contact_count > 500 and max_contact < .0001 and max_pedal < .0004 and max_heel < .0004
    assert lowest_gap > -.001 and max_step < .019, summary
    (folder / "Verification.json").write_text(json.dumps(summary, indent=2) + "\n")
    if render:
        for camera, time, filename in [("Stage", .66, "01-Stage.png"), ("Hands", 2.23, "02-Hands.png"),
                                       ("Pedal", 2.10, "03-Pedal.png")]:
            scene.frame_set(round(time * scene.render.fps) + 1)
            scene.camera = bpy.data.objects[camera]
            scene.render.filepath = str(folder / filename)
            bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("--render", action="store_true")
    arguments = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    verify(Path(bpy.data.filepath).parent, options.parse_args(arguments).render)
