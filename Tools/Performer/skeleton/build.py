"""Build an independent, unskinned keyboard performer and its original demo."""

import argparse
import json
import math
import sys
import wave
from pathlib import Path

import bpy
import numpy as np
from mathutils import Quaternion, Vector

FPS = 48
DURATION = 7.80
RADIUS = .0035
AXIS = Vector((1, 0, 0))
SIDES = {"L": -1, "R": 1}
FINGERS = {
    "thumb": (.032, .022, (.031, .026)),
    "index": (.016, .043, (.033, .022, .020)),
    "middle": (0, .050, (.037, .025, .022)),
    "ring": (-.016, .047, (.033, .023, .021)),
    "little": (-.031, .040, (.026, .020, .018)),
}
EVENTS = {
    "L": [(0.58, .37, ((48, "little"),)), (1.37, .33, ((55, "index"),)),
          (2.13, .37, ((52, "middle"),)), (2.96, .34, ((53, "index"),)),
          (3.79, .36, ((54, "middle"),)), (4.62, .36, ((55, "index"),)),
          (5.48, .40, ((48, "little"),)), (6.38, .63, ((48, "little"), (53, "thumb")))],
    "R": [(0.58, .35, ((60, "thumb"), (64, "middle"))), (1.37, .35, ((67, "little"),)),
          (2.13, .38, ((66, "middle"),)), (2.96, .39, ((69, "little"),)),
          (3.79, .48, ((67, "middle"),)), (4.62, .40, ((64, "index"),)),
          (5.48, .46, ((61, "index"),)),
          (6.38, .63, ((60, "thumb"), (64, "middle"), (67, "little")))],
}
PEDAL = Vector((.108, .012, .033))


def smooth(value):
    value = min(max(value, 0), 1)
    return value * value * (3 - 2 * value)


def ramp(time, start, end):
    return smooth((time - start) / (end - start))


def keyboard():
    notes = list(range(21, 109))
    white = [note for note in notes if note % 12 not in (1, 3, 6, 8, 10)]
    centers = {note: (index - 25.5) * .0235 for index, note in enumerate(white)}
    return {note: {"black": note not in centers,
                   "x": centers[note] if note in centers else (centers[note - 1] + centers[note + 1]) / 2,
                   "top": .744 if note not in centers else .730,
                   "front": .063 if note not in centers else -.009,
                   "hit": .082 if note not in centers else .024,
                   "width": .0128 if note not in centers else .0228}
            for note in notes}


def heel_position(side):
    return Vector((PEDAL.x * SIDES[side], -.212, .016))


def toe_targets(side, angle):
    heel = heel_position(side)
    ankle = Vector((0, .019, .059))
    ball = Vector((0, .128, .012))
    toe = Vector((0, .151, .020))
    if side == "L":
        ball.z = .010 - heel.z
        toe.z = RADIUS - heel.z
        return heel + ankle, heel + ball, heel + toe

    def points(pitch):
        rotation = Quaternion(AXIS, pitch)
        return tuple(heel + rotation @ point for point in (ankle, ball, toe))

    low, high = -.4, .25
    deck = Quaternion(AXIS, angle).inverted()
    for _ in range(24):
        pitch = (low + high) / 2
        height = (deck @ (points(pitch)[2] - PEDAL)).z
        if height < RADIUS:
            low = pitch
        else:
            high = pitch
    return points((low + high) / 2)


def definition():
    bones = {}

    def add(name, parent, head, tail):
        bones[name] = (parent, Vector(head), Vector(tail))

    add("root", None, (0, -.51, 0), (0, -.51, .12))
    add("pelvis", "root", (0, -.51, .52), (0, -.51, .60))
    add("lumbar", "pelvis", (0, -.51, .60), (0, -.50, .77))
    add("chest", "lumbar", (0, -.50, .77), (0, -.482, .97))
    add("neck", "chest", (0, -.482, .97), (0, -.452, 1.05))
    add("head", "neck", (0, -.452, 1.05), (0, -.415, 1.195))
    for side, sign in SIDES.items():
        def limb(name, parent, head, tail):
            add(f"{name}.{side}", f"{parent}.{side}", head, tail)

        shoulder = Vector((sign * .165, -.471, .936))
        elbow = shoulder + Vector((sign * .094, .12, -.239))
        wrist = elbow + Vector((-sign * .051, .249, .113))
        palm = wrist + Vector((0, .057, -.003))
        add(f"clavicle.{side}", "chest", (0, -.482, .935), shoulder)
        limb("upper_arm", "clavicle", shoulder, elbow)
        limb("forearm", "upper_arm", elbow, wrist)
        limb("palm", "forearm", wrist, palm)
        for finger, (offset, length, phalanges) in FINGERS.items():
            knuckle = wrist + Vector((-sign * offset, length + .012, -.002))
            start = wrist + Vector((-sign * offset * .30, .006, -.001))
            limb(f"{finger}.base", "palm", start, knuckle)
            parent = f"{finger}.base"
            angles = (27, -46) if finger == "thumb" else (47, -54, -76)
            for index, (segment, angle) in enumerate(zip(phalanges, angles), 1):
                tip = knuckle + Quaternion(AXIS, math.radians(angle)) @ Vector((0, segment, 0))
                name = f"{finger}.{index:02}"
                limb(name, parent, knuckle, tip)
                parent, knuckle = name, tip
        hip = Vector((sign * .096, -.488, .535))
        knee = hip + Vector((sign * .030, .338, -.069))
        ankle, ball, toe = toe_targets(side, 0)
        add(f"thigh.{side}", "pelvis", hip, knee)
        limb("shin", "thigh", knee, ankle)
        limb("foot", "shin", ankle, ball)
        limb("toe", "foot", ball, toe)
    return bones


def two_bone(start, end, first, second, pole):
    delta = end - start
    distance = delta.length
    if not abs(first - second) < distance < first + second:
        raise ValueError(f"unreachable chain: {distance:.4f} not within {first:.4f}, {second:.4f}")
    axis = delta / distance
    normal = (pole - axis * pole.dot(axis)).normalized()
    projection = (first ** 2 - second ** 2 + distance ** 2) / (2 * distance)
    return start + axis * projection + normal * math.sqrt(first ** 2 - projection ** 2)


def create_rig(bones):
    data = bpy.data.armatures.new("PianoSkeleton")
    rig = bpy.data.objects.new("PianoSkeleton", data)
    bpy.context.scene.collection.objects.link(rig)
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    bpy.ops.object.mode_set(mode="EDIT")
    for name, (parent, head, tail) in bones.items():
        node = data.edit_bones.new(name)
        node.head, node.tail = head, tail
        if parent:
            node.parent = data.edit_bones[parent]
            node.use_connect = (node.head - node.parent.tail).length < 1e-6
    bpy.ops.object.mode_set(mode="OBJECT")
    data.display_type = "STICK"
    rig.show_in_front = True
    rig["asset_id"] = "piano_skeleton_v2"
    for name, bone in data.bones.items():
        palette = "THEME04" if name.endswith(".L") else "THEME03" if name.endswith(".R") else "THEME09"
        bone.color.palette = palette
        rig.pose.bones[name].rotation_mode = "QUATERNION"
    return rig


def fingertip(key, angle):
    turn = Quaternion(AXIS, angle)
    return Vector((key["x"], .165, key["top"])) + turn @ Vector((0, key["hit"] - .165, RADIUS))


def key_pitch(time, start, duration):
    return .069 * ramp(time, start, start + .075) * (1 - ramp(time, start + duration, start + duration + .09))


def wrist_for(side, chord, keys):
    sign = SIDES[side]
    horizontal = [keys[note]["x"] + sign * FINGERS[finger][0] for note, finger in chord]
    forward = max(keys[note]["hit"] for note, _ in chord)
    black = any(keys[note]["black"] for note, _ in chord)
    height = .790 if black else .775
    if any(finger == "thumb" for _, finger in chord):
        height -= .007
    return Vector((sum(horizontal) / len(horizontal), forward - (.082 if black else .065), height))


def hand_state(time, side, keys):
    events = EVENTS[side]
    start, duration, chord = events[0]
    wrist = wrist_for(side, chord, keys)
    for previous, following in zip(events, events[1:]):
        previous_start, previous_length, previous_chord = previous
        next_start, _, next_chord = following
        progress = ramp(time, previous_start + previous_length + .12, next_start - .15)
        if progress <= 0:
            break
        wrist = wrist_for(side, previous_chord, keys).lerp(wrist_for(side, next_chord, keys), progress)
        lift = 4 * progress * (1 - progress)
        wrist += Vector((0, -.013 * lift, .019 * lift))
    for start, duration, chord in events:
        if start - .12 <= time <= start + duration + .21:
            return wrist, (start, duration, chord)
    return wrist, None


def sample(rig, keys, time):
    data = rig.data.bones
    poses = {}
    targets = {}
    pressed = {}

    def point(name, head, tail):
        rest = data[name].matrix_local
        swing = (rest.to_3x3() @ Vector((0, 1, 0))).rotation_difference(tail - head)
        pose = (swing.to_matrix() @ rest.to_3x3()).to_4x4()
        pose.translation = head
        poses[name] = pose

    def inherit(bone):
        if bone.parent:
            return poses[bone.parent.name] @ bone.parent.matrix_local.inverted() @ bone.matrix_local
        return bone.matrix_local.copy()

    for name in ("root", "pelvis", "lumbar", "chest", "neck", "head"):
        poses[name] = inherit(data[name])
    pedal = math.radians(13) * (span(time, 1.6, 1.94, 3.52, 3.84)
                                + span(time, 5.66, 6.02, 6.97, 7.48))
    for side, sign in SIDES.items():
        wrist, action = hand_state(time, side, keys)
        shoulder = data[f"upper_arm.{side}"].head_local
        elbow = two_bone(shoulder, wrist, data[f"upper_arm.{side}"].length,
                         data[f"forearm.{side}"].length, Vector((sign * .37, -.02, -1)))
        poses[f"clavicle.{side}"] = inherit(data[f"clavicle.{side}"])
        point(f"upper_arm.{side}", shoulder, elbow)
        point(f"forearm.{side}", elbow, wrist)
        point(f"palm.{side}", wrist, wrist + Vector((0, 1, -.065)))
        for finger, (_, _, segments) in FINGERS.items():
            base = data[f"{finger}.base.{side}"]
            poses[base.name] = inherit(base)
            chain = [data[f"{finger}.{index:02}.{side}"] for index in range(1, len(segments) + 1)]
            hit = next((note for note, digit in action[2] if digit == finger), None) if action else None
            if hit is None:
                for bone in chain:
                    poses[bone.name] = inherit(bone)
                continue
            start, duration, _ = action
            amount = span(time, start - .12, start, start + duration + .09, start + duration + .21)
            angle = key_pitch(time, start, duration)
            pressed[hit] = angle
            contact = fingertip(keys[hit], angle)
            tip = poses[base.name] @ base.matrix_local.inverted() @ chain[-1].tail_local
            goal = tip.lerp(contact, amount)
            anchor = inherit(chain[0]).translation
            if len(chain) == 3:
                bend = math.sqrt(segments[1]**2 + segments[2]**2 +
                                 2 * segments[1] * segments[2] * math.cos(math.radians(28)))
                bend = min(segments[1] + segments[2] - .00005,
                           max(bend, (goal - anchor).length - segments[0] + .0005))
                hinge = two_bone(anchor, goal, segments[0], bend, Vector((0, 1, .75)))
                last_hinge = two_bone(hinge, goal, segments[1], segments[2], Vector((0, 1, .65)))
                nodes = (anchor, hinge, last_hinge, goal)
            else:
                hinge = two_bone(anchor, goal, *segments, Vector((-sign * .4, 1, .4)))
                nodes = (anchor, hinge, goal)
            for bone, first, last in zip(chain, nodes, nodes[1:]):
                start_pose = inherit(bone)
                point(bone.name, first, last)
                if amount < 1:
                    rotation = start_pose.to_quaternion().slerp(poses[bone.name].to_quaternion(), amount)
                    poses[bone.name] = rotation.to_matrix().to_4x4()
                    poses[bone.name].translation = start_pose.translation
            if amount == 1:
                targets[chain[-1].name] = list(contact)

        hip = data[f"thigh.{side}"].head_local
        ankle, ball, toe = toe_targets(side, pedal)
        knee = two_bone(hip, ankle, data[f"thigh.{side}"].length,
                        data[f"shin.{side}"].length, Vector((sign * .19, 1, .26)))
        for name, first, last in (("thigh", hip, knee), ("shin", knee, ankle),
                                  ("foot", ankle, ball), ("toe", ball, toe)):
            point(f"{name}.{side}", first, last)
    return poses, pressed, pedal, targets


def span(time, start, bottom, release, finish):
    return ramp(time, start, bottom) * (1 - ramp(time, release, finish))


def color(name, rgb):
    material = bpy.data.materials.new(name)
    material.diffuse_color = (*rgb, 1)
    return material


def cube(name, size, center, material, collection, pivot=(0, 0, 0)):
    bpy.ops.mesh.primitive_cube_add(size=1)
    obj = bpy.context.object
    obj.name = name
    if collection not in obj.users_collection:
        for old in list(obj.users_collection):
            old.objects.unlink(obj)
        collection.objects.link(obj)
    for vertex in obj.data.vertices:
        vertex.co = Vector(size) * vertex.co + Vector(center) - Vector(pivot)
    obj.location = pivot
    obj.data.materials.append(material)
    bevel = obj.modifiers.new("Edge", "BEVEL")
    bevel.width = .0012
    bevel.segments = 2
    return obj


def markers(rig, colors):
    for bone in rig.data.bones:
        if bone.name == "root":
            continue
        side = bone.name.rsplit(".", 1)[-1]
        digit = bone.name.split(".")[0] in FINGERS
        radius = RADIUS if digit else .010
        bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=radius*.61, depth=bone.length)
        bar = bpy.context.object
        bar.name = "Link/" + bone.name
        bar.rotation_euler.x = math.pi / 2
        bar.parent, bar.parent_type, bar.parent_bone = rig, "BONE", bone.name
        bar.location.y = -bone.length / 2
        bar.data.materials.append(colors.get(side, colors["Body"]))
        for label, distance in [("Joint", -bone.length), ("Tip", 0)]:
            bead_radius = RADIUS if label == "Tip" and bone.name.startswith("toe.") else radius
            bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, radius=bead_radius)
            bead = bpy.context.object
            bead.name = f"{label}/{bone.name}"
            bead.parent, bead.parent_type, bead.parent_bone = rig, "BONE", bone.name
            bead.location.y = distance
            bead.data.materials.append(colors.get(side, colors["Body"]))
            for face in bead.data.polygons:
                face.use_smooth = True
    pelvis = rig.data.bones["pelvis"]
    first, last = [pelvis.matrix_local.inverted() @ rig.data.bones[f"thigh.{side}"].head_local
                   for side in SIDES]
    bpy.ops.mesh.primitive_cylinder_add(vertices=16, radius=.009, depth=(last - first).length)
    link = bpy.context.object
    link.name = "Hip girdle"
    link.parent, link.parent_type, link.parent_bone = rig, "BONE", pelvis.name
    link.location = (first + last) / 2 - Vector((0, pelvis.length, 0))
    link.rotation_euler = (last - first).to_track_quat("Z", "Y").to_euler()
    link.data.materials.append(colors["Body"])
    for side in SIDES:
        foot = rig.data.bones[f"foot.{side}"]
        heel = foot.matrix_local.inverted() @ heel_position(side)
        bpy.ops.mesh.primitive_cylinder_add(vertices=12, radius=.006, depth=heel.length)
        bar = bpy.context.object
        bar.name = f"Heel link/{side}"
        bar.parent, bar.parent_type, bar.parent_bone = rig, "BONE", foot.name
        bar.location = heel / 2 - Vector((0, foot.length, 0))
        bar.rotation_euler = heel.to_track_quat("Z", "Y").to_euler()
        bar.data.materials.append(colors[side])
        bpy.ops.mesh.primitive_uv_sphere_add(segments=16, ring_count=10, radius=.016)
        marker = bpy.context.object
        marker.name = f"Heel/{side}"
        marker.parent, marker.parent_type, marker.parent_bone = rig, "BONE", foot.name
        marker.location = heel - Vector((0, foot.length, 0))
        marker.data.materials.append(colors[side])
        for face in marker.data.polygons:
            face.use_smooth = True
    bpy.ops.object.select_all(action="DESELECT")


def make_camera(scene, name, point, offset, size):
    camera = bpy.data.objects.new(name, bpy.data.cameras.new(name))
    scene.collection.objects.link(camera)
    camera.location = Vector(point) + Vector(offset)
    camera.rotation_euler = (-Vector(offset)).to_track_quat("-Z", "Y").to_euler()
    camera.data.type, camera.data.ortho_scale = "ORTHO", size
    return camera


def soundtrack(output):
    rate = 32000
    audio = np.zeros(round(rate * DURATION))
    for start, duration, chord in sorted(EVENTS["L"] + EVENTS["R"]):
        onset = round(rate * (start + .075))
        time = np.arange(min(len(audio) - onset, round(rate * (duration + .8)))) / rate
        envelope = np.minimum(time * 220, 1) * np.exp(-time * 3.4 - np.maximum(0, time - duration) * 9)
        for note, _ in chord:
            pitch = 440 * 2 ** ((note - 69) / 12)
            phase = 2 * np.pi * pitch * time
            audio[onset:onset + len(time)] += envelope * (np.sin(phase) + .24 * np.sin(phase * 2.003) +
                                                         .09 * np.sin(phase * 3.015))
    with wave.open(str(output / "Demo.wav"), "wb") as voice:
        voice.setparams((1, 2, rate, 0, "NONE", "not compressed"))
        voice.writeframes(np.rint(audio * 26000 / np.max(np.abs(audio))).astype("<i2").tobytes())


def build(output):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    scene = bpy.context.scene
    reference = bpy.data.collections.new("Keyboard · bench · sustain (reference)")
    scene.collection.children.link(reference)
    joints, geometry = definition(), keyboard()
    rig = create_rig(joints)
    colors = {name: color(name, rgb) for name, rgb in
              {"L": (.05, .67, .87), "R": (1.0, .44, .16), "Body": (.70, .82, .92),
               "Dark": (.05, .075, .12), "Ivory": (.83, .87, .94), "Frame": (.15, .20, .29)}.items()}
    markers(rig, colors)
    keys = {}
    for note, key in geometry.items():
        front, top, center = key["front"], key["top"], key["x"]
        keys[note] = cube(f"Key/{note}", (key["width"], .164 - front, .012),
                          (center, (.164 + front) / 2, top - .006),
                          colors["Dark" if key["black"] else "Ivory"], reference, (center, .165, top))
    cube("Key bed", (1.26, .21, .037), (0, .078, .698), colors["Frame"], reference)
    cube("Bench", (.46, .29, .034), (0, -.538, .486), colors["Frame"], reference)
    for side in (-1, 1):
        cube("Bench leg", (.039, .17, .455), (side*.18, -.538, .228), colors["Frame"], reference)
        cube("Keyboard leg", (.040, .075, .68), (side*.54, .145, .34), colors["Frame"], reference)
    cube("Pedal block", (.17, .09, .050), (.075, .049, .025), colors["Frame"], reference)
    pedal = cube("Sustain pedal", (.044, .124, .011), (PEDAL.x, PEDAL.y - .062, PEDAL.z - .0055),
                 colors["R"], reference, PEDAL)
    cube("Floor", (1.88, 1.31, .025), (0, -.33, -.014), colors["Dark"], reference)
    scene.render.engine = "BLENDER_WORKBENCH"
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "MATERIAL"
    scene.display.shading.show_cavity = True
    scene.display.shading.cavity_type = "BOTH"
    scene.world = bpy.data.worlds.new("Studio")
    scene.world.color = (.035, .045, .075)
    scene.display.shading.background_type = "WORLD"
    scene.view_settings.view_transform = "Standard"
    scene.unit_settings.system = "METRIC"
    scene.render.resolution_x, scene.render.resolution_y = 1280, 850
    scene.render.resolution_percentage = 100
    scene.render.fps = FPS
    scene.frame_end = round(DURATION * FPS) + 1
    scene.camera = make_camera(scene, "Stage", (0, -.29, .60), (1.11, -.92, .53), 2.02)
    make_camera(scene, "Hands", (0, -.04, .75), (.42, -.67, .73), .77)
    make_camera(scene, "Pedal", (.09, -.11, .09), (.66, -.28, .23), .42)
    for time, name in [(0, "Ready"), (.66, "Both hands"), (1.94, "Pedal down"), (2.23, "Black key"),
                       (3.84, "Pedal release"), (6.46, "Final chord"), (7.50, "Pedal up")]:
        scene.timeline_markers.new(name, frame=round(time * FPS) + 1)
    witnesses = []
    previous = {}
    driven = {note for events in EVENTS.values() for _, _, chord in events for note, _ in chord}
    for frame in range(1, scene.frame_end + 1):
        time = (frame - 1) / FPS
        try:
            poses, pressed, pitch, targets = sample(rig, geometry, time)
        except ValueError as error:
            raise ValueError(f"frame {frame} ({time:.3f} s): {error}") from error
        for name, matrix in poses.items():
            bone = rig.pose.bones[name]
            rest = bone.bone.matrix_local
            parent = bone.bone.parent
            inherited = poses[parent.name] @ parent.matrix_local.inverted() @ rest if parent else rest
            rotation = (inherited.inverted() @ matrix).to_quaternion()
            if name in previous and previous[name].dot(rotation) < 0:
                rotation.negate()
            bone.rotation_quaternion = rotation
            bone.keyframe_insert("rotation_quaternion", frame=frame, group=name)
            previous[name] = rotation
        for note in driven:
            keys[note].rotation_euler.x = pressed.get(note, 0)
            keys[note].keyframe_insert("rotation_euler", index=0, frame=frame)
        pedal.rotation_euler.x = pitch
        pedal.keyframe_insert("rotation_euler", index=0, frame=frame)
        witnesses.append({"contact": targets, "keys": pressed, "pedal": pitch})
    soundtrack(output)
    editor = scene.sequence_editor_create()
    sound = editor.strips.new_sound("Original study", str(output / "Demo.wav"), channel=1, frame_start=1)
    sound.sound.pack()
    scene.sync_mode = "AUDIO_SYNC"
    scene.frame_set(round(.67 * FPS) + 1)
    bpy.context.view_layer.objects.active = rig
    rig.select_set(True)
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type == "VIEW_3D":
                area.spaces.active.region_3d.view_perspective = "CAMERA"
                area.spaces.active.overlay.show_overlays = False
                area.spaces.active.shading.color_type = "MATERIAL"
    meta = {"id": rig["asset_id"], "fps": FPS, "key_count": len(keys), "fingertip_radius_m": RADIUS,
            "coordinates": "+X treble, +Y away from player, +Z up (metres)",
            "joints": {name: {"parent": parent, "head": list(head), "tail": list(tail)}
                       for name, (parent, head, tail) in joints.items()},
            "keyboard": geometry, "heel_m": {side: list(heel_position(side)) for side in SIDES},
            "frames": witnesses}
    (output / "rig.json").write_text(json.dumps(meta, separators=(",", ":")) + "\n")
    bpy.ops.wm.save_as_mainfile(filepath=str(output / "PianoSkeleton.blend"))


if __name__ == "__main__":
    options = argparse.ArgumentParser(description=__doc__)
    options.add_argument("output", type=Path)
    destination = options.parse_args(sys.argv[sys.argv.index("--") + 1:]).output.resolve()
    destination.mkdir(parents=True, exist_ok=False)
    build(destination)
