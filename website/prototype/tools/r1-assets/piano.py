"""Build HappyPianist's original, animation-ready concert grand.

Run with Blender 5.1+ from the repository root:
  /Applications/Blender.app/Contents/MacOS/Blender --background --python \
    website/prototype/tools/r1-assets/piano.py -- --preview

Piano and bench geometry and materials are original. The optional fixed paper
uses the reference score’s existing CC0 engraving.
The exported GLB and keyboard JSON use metres, +Y up, +Z towards the pianist.
Blender is authored with +Z up and -Y towards the pianist, then exports Y-up.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import math
from pathlib import Path
import struct
import sys
import tempfile

import bpy
from mathutils import Matrix, Vector
import numpy as np

ROOT = Path(__file__).resolve().parents[2]
OUTPUT = ROOT / "public" / "assets" / "r1"
PREVIEWS = Path(tempfile.gettempdir()) / "happypianist-r1-piano"
PITCH = .0235
# Conventional-layout candidate. Original C3 (1985) measurements in the
# background table of US20160155430A1: top 10.10 mm, white-plane width
# 11.80 mm, black-side gaps 15.78/17.34 mm. Symmetric centre offsets are
# derived from those gaps; this is not the patent's proposed key shape.
BLACK_OFFSETS = {1: -.00282, 3: .00282, 6: -.00408, 8: 0, 10: .00408}
BLACK_TOP_WIDTH = .0107  # export must confirm 10.1 mm flat after bevel
BLACK_WHITE_PLANE_WIDTH = .0118
BLACK_BOTTOM_WIDTH = BLACK_WHITE_PLANE_WIDTH + (BLACK_WHITE_PLANE_WIDTH-BLACK_TOP_WIDTH)*5/12
BLACK_SIDE_CLEARANCE = .00055
HALF_WIDTH = PITCH * 52 / 2
PIVOT_Y, PIVOT_Z = .720, -.310
LID_ANGLE = .52
PEDAL_PIVOT = (.079, .073, -.242)
PEDAL_CONTACT = (.079, .075, -.057)
PEDAL_ANGLE = .13
DAMPER_COUNT = 69
DAMPER_LIFT = .008
ASSETS: list[bpy.types.Object] = []
MATERIALS: dict[str, bpy.types.Material] = {}
ROOT_NODE = None


def world(point):
    """Product / glTF XYZ to Blender XYZ."""
    x, y, z = point
    return Vector((x, -z, y))


def attach(obj, parent=None):
    parent = parent or ROOT_NODE
    if parent is not None:
        if parent is ROOT_NODE:
            # The product root stays identity; thousands of static strings need no dependency refresh.
            obj.parent = parent
            obj.matrix_parent_inverse = Matrix.Identity(4)
        else:
            bpy.context.view_layer.update()
            obj.parent = parent
            obj.matrix_parent_inverse = parent.matrix_world.inverted()
    ASSETS.append(obj)
    return obj


def empty(name, position=(0, 0, 0), parent=None):
    obj = bpy.data.objects.new(name, None)
    bpy.context.collection.objects.link(obj)
    obj.location = world(position)
    attach(obj, parent)
    return obj


def srgb(value):
    return value / 12.92 if value <= .04045 else ((value + .055) / 1.055) ** 2.4


def rgba(color):
    color = color.lstrip("#")
    return tuple(srgb(int(color[index:index+2], 16) / 255) for index in (0, 2, 4)) + (1,)


def image(name, pixels):
    height, width, _ = pixels.shape
    result = bpy.data.images.new(name, width=width, height=height, alpha=True)
    result.pixels.foreach_set(pixels.astype(np.float32).ravel())
    result.file_format = "PNG"
    result.filepath_raw = str(PREVIEWS / f"{name}.png")
    result.save()
    result.pack()
    return result


def material(name, color, roughness=.3, metalness=0, coat=0, texture=None):
    result = bpy.data.materials.new(name)
    result.use_nodes = True
    result.diffuse_color = rgba(color)
    bsdf = result.node_tree.nodes.get("Principled BSDF")
    bsdf.inputs["Base Color"].default_value = rgba(color)
    bsdf.inputs["Roughness"].default_value = roughness
    bsdf.inputs["Metallic"].default_value = metalness
    bsdf.inputs["Coat Weight"].default_value = coat
    bsdf.inputs["Coat Roughness"].default_value = .11
    if texture:
        node = result.node_tree.nodes.new("ShaderNodeTexImage")
        node.image = texture
        result.node_tree.links.new(node.outputs["Color"], bsdf.inputs["Base Color"])
    MATERIALS[name] = result
    return result


def make_materials():
    size = 512
    u, v = np.meshgrid(np.linspace(0, 1, size), np.linspace(0, 1, size))
    rng = np.random.default_rng(52088)
    fibres = .035 * np.sin(u * 780 + 4 * np.sin(v * 5) + 1.2 * np.sin(u * 30))
    fibres += .025 * np.sin(u * 2100 + np.sin(v * 17))
    fibres += rng.normal(0, .006, (size, size))
    timber = np.ones((size, size, 4), dtype=np.float32)
    base = np.array((.58, .37, .16))
    timber[:, :, :3] = np.clip(base + fibres[:, :, None], 0, 1)
    soundboard = image("soundboard-grain", timber)
    material("Lacquer", "#18191c", .18, .0, .9)
    material("LidUnderside", "#17171a", .25, .0, .55)
    material("Ebony", "#1b1918", .34, .0, .18)
    material("Ivory", "#eeeae1", .24, .0, .20)
    material("CastPlate", "#aa8d58", .38, .64)
    material("Brass", "#bba67b", .28, .73)
    material("Steel", "#a5a49b", .25, .88)
    material("BassCopper", "#985d36", .36, .78)
    material("Spruce", "#c6a56b", .43, .0, .11, soundboard)
    material("Maple", "#65503a", .53)
    material("DamperFelt", "#c5b9a0", .96)
    material("RedFelt", "#4b181c", .97)
    material("Leather", "#252327", .37, .0, .19)
    material("Rubber", "#151612", .88)


def finish(obj, mat, bevel=0, smooth=True, parent=None):
    obj.data.materials.append(MATERIALS[mat])
    if bevel:
        modifier = obj.modifiers.new("Crafted edge", "BEVEL")
        modifier.width = bevel
        modifier.segments = 3
        modifier.limit_method = "ANGLE"
        modifier.affect = "EDGES"
        modifier.harden_normals = True
    if smooth:
        for face in obj.data.polygons:
            face.use_smooth = True
        modifier = obj.modifiers.new("Face-weighted normals", "WEIGHTED_NORMAL")
        modifier.keep_sharp = True
        modifier.weight = 40
    return attach(obj, parent)


def mesh(name, vertices, faces, mat, bevel=0, parent=None, smooth=True):
    data = bpy.data.meshes.new(name)
    data.from_pydata([world(vertex) for vertex in vertices], [], faces)
    data.update()
    uv = data.uv_layers.new(name="Surface")
    for face in data.polygons:
        dominant = max(range(3), key=lambda index: abs(face.normal[index]))
        for loop_index in face.loop_indices:
            position = data.vertices[data.loops[loop_index].vertex_index].co
            uv.data[loop_index].uv = ((position.x, position.y) if dominant == 2
                                     else (position.x, position.z) if dominant == 1
                                     else (position.y, position.z))
    obj = bpy.data.objects.new(name, data)
    bpy.context.collection.objects.link(obj)
    return finish(obj, mat, bevel, smooth, parent)


def box(name, center, dimensions, mat, bevel=.003, parent=None):
    bpy.ops.mesh.primitive_cube_add(size=1, location=world(center))
    obj = bpy.context.object
    obj.name = name
    x, y, z = dimensions
    obj.dimensions = (x, z, y)
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    return finish(obj, mat, bevel, True, parent)


def cylinder(name, start, end, radius, mat, segments=12, radius_end=None, parent=None, bevel=0):
    start, end = world(start), world(end)
    direction = end - start
    bpy.ops.mesh.primitive_cone_add(vertices=segments, radius1=radius,
        radius2=radius if radius_end is None else radius_end,
        depth=direction.length, location=(start + end) / 2)
    obj = bpy.context.object
    obj.name = name
    obj.rotation_euler = direction.to_track_quat("Z", "Y").to_euler()
    return finish(obj, mat, bevel, True, parent)


def beam(name, start, end, width, height, mat, bevel=.005, parent=None):
    start_bl, end_bl = world(start), world(end)
    direction = end_bl - start_bl
    obj = box(name, (0, 0, 0), (width, height, direction.length), mat, bevel, parent)
    obj.location = (start_bl + end_bl) / 2
    obj.rotation_euler = direction.to_track_quat("Y", "Z").to_euler()
    return obj


def bezier(a, b, c, d, count=26):
    points = []
    for i in range(count):
        t = i / count
        points.append(tuple((1-t)**3*a[k] + 3*(1-t)**2*t*b[k]
                     + 3*(1-t)*t*t*c[k] + t**3*d[k] for k in range(2)))
    return points


def outline():
    curves = [
        ((-.76, -.11), (.0, -.11), (.42, -.11), (.76, -.11)),
        ((.76, -.11), (.76, -.4), (.75, -.61), (.59, -.82)),
        ((.59, -.82), (.38, -1.08), (.28, -1.2), (.27, -1.51)),
        ((.27, -1.51), (.27, -1.91), (.0, -2.16), (-.43, -2.15)),
        ((-.43, -2.15), (-.67, -2.15), (-.76, -2.03), (-.76, -1.83)),
        ((-.76, -1.83), (-.76, -1.1), (-.76, -.6), (-.76, -.11)),
    ]
    return [point for curve in curves for point in bezier(*curve)]


def inset(points, amount):
    center = (-.1, -1.05)
    return [(center[0] + (x-center[0])*(1-amount),
             center[1] + (z-center[1])*(1-amount*.5)) for x, z in points]


def slab(name, points, bottom, top, mat, bevel=.003, parent=None):
    points = [point for i, point in enumerate(points) if i == 0 or point != points[i-1]]
    # In the product X/Z plane, negative signed area gives an upward (+Y) top face.
    signed_area = sum(a[0]*b[1]-b[0]*a[1] for a, b in zip(points, points[1:]+points[:1]))
    if signed_area > 0:
        points.reverse()
    count = len(points)
    vertices = [(x, y, z) for y in (bottom, top) for x, z in points]
    faces = [tuple(reversed(range(count))), tuple(range(count, count*2))]
    faces += [(i, (i+1) % count, (i+1) % count + count, i+count) for i in range(count)]
    return mesh(name, vertices, faces, mat, bevel, parent)


def ring(name, outer, inner, bottom, top, mat, bevel=.003, parent=None):
    count = len(outer)
    vertices = [(x, y, z) for y in (bottom, top) for border in (outer, inner) for x, z in border]
    faces = []
    for i in range(count):
        j = (i+1) % count
        faces += [(i, j, j+2*count, i+2*count),
                  (i+count, i+3*count, j+3*count, j+count),
                  (i+2*count, j+2*count, j+3*count, i+3*count),
                  (i, i+count, j+count, j)]
    return mesh(name, vertices, faces, mat, bevel, parent)


def surface_curve(name, points, radius, mat, parent=None, resolution=3):
    curve = bpy.data.curves.new(name, "CURVE")
    curve.dimensions = "3D"
    curve.resolution_u = 2
    curve.bevel_depth = radius
    curve.bevel_resolution = resolution
    spline = curve.splines.new("POLY")
    spline.points.add(len(points)-1)
    for destination, source in zip(spline.points, points):
        destination.co = (*world(source), 1)
    obj = bpy.data.objects.new(name, curve)
    bpy.context.collection.objects.link(obj)
    curve.materials.append(MATERIALS[mat])
    attach(obj, parent)
    return obj


def build_case():
    outer = outline()
    inner = inset(outer, .072)
    ring("Bent laminated rim", outer, inner, .655, .958, "Lacquer", .008)
    ring("Inner rim maple lining", inset(outer, .071), inset(outer, .089), .80, .953, "Maple", .001)
    slab("Spruce soundboard", inset(outer, .08), .795, .804, "Spruce", .002)
    ring("Cast plate perimeter", inset(outer, .12), inset(outer, .18), .823, .850, "CastPlate", .004)
    for i, z in enumerate((-.42, -.72, -1.02, -1.32, -1.62, -1.88)):
        width = 1.27 if z > -.8 else .95 if z > -1.4 else .68
        box(f"Soundboard rib {i}", (-.19, .779, z), (width, .025, .027), "Spruce", .004)
    box("Keyboard bed", (0, .650, -.055), (1.52, .085, .49), "Lacquer", .007)
    box("Keyslip", (0, .699, .175), (1.52, .064, .038), "Lacquer", .004)
    box("Closed fallboard behind keys", (0, .824, -.025), (1.32, .164, .047), "Lacquer", .006)
    box("Fallboard lower lip", (0, .748, -.003), (1.25, .008, .014), "Lacquer", .002)
    box("Back rail red felt", (0, .744, -.002), (1.225, .003, .003), "RedFelt", .0003)
    # Shape the cheek into the side of the cabinet rather than stacking a
    # rectangular block above the keys. Its inner wall stays outside A0/C8.
    profile = [(.685, .18)] + bezier((.767, .18), (.766, .063),
                                    (.854, .020), (.854, -.055), 18)
    profile += [(.854, -.11), (.685, -.11)]
    count = len(profile)
    for side in (-1, 1):
        vertices = [(side*x, y, z) for x in (.622, .748) for y, z in profile]
        faces = [tuple(range(count)), tuple(reversed(range(count, 2*count)))]
        faces += [(i, i+count, ((i+1)%count)+count, (i+1)%count) for i in range(count)]
        if side < 0:
            faces = [tuple(reversed(face)) for face in faces]
        mesh(f"Swept keyboard cheek {side}", vertices, faces, "Lacquer", .005)

    lid = empty("lid", (-.762, .967, 0))
    slab("Grand lid", outer, .967, .993, "Lacquer", .006, lid)
    slab("Grand lid underside", inset(outer, .025), .9655, .967, "LidUnderside", .001, lid)
    for z in (-.36, -1.1, -1.82):
        box("Lid hinge leaf", (-.734, .969, z), (.046, .003, .054), "Brass", .001, lid)
        cylinder("Lid hinge pin", (-.759, .969, z-.036), (-.759, .969, z+.036), .004, "Brass", 12)
    lid.rotation_euler.y = -LID_ANGLE
    support_x = .52
    support_y = .967 + (support_x+.762)*math.tan(LID_ANGLE) - .002/math.cos(LID_ANGLE)
    beam("Lid prop", (.714, .948, -.48), (support_x, support_y, -.48), .019, .015, "Lacquer", .002)
    box("Lid prop foot", (.714, .950, -.48), (.034, .008, .045), "Brass", .002)

    box("Music desk rail", (0, .974, -.18), (.95, .023, .14), "Lacquer", .004)
    desk = empty("music_desk", (0, .985, -.19))
    # In the open grand the left edge of the full-width panel entered the
    # raised lid. Keep a symmetric .66 m panel with room for the .415 m spread.
    box("Music desk panel", (0, 1.09, -.19), (.66, .21, .014), "Lacquer", .007, desk)
    box("Music desk lip", (0, .984, -.165), (.83, .014, .060), "Lacquer", .003, desk)
    desk.rotation_euler.x = math.radians(-12)
    return desk


def damper_spec(index):
    """Original action geometry; high treble above F6 has no dampers."""
    t = index / 87
    x = -.603 + t * 1.206
    length = .11 + 1.67 * (1-t)**1.52
    bass = index < 27
    end_x = .01-index*.013 if bass else x-.035
    end_z = -.38-length
    z = -.44-.08*(1-t)
    fraction = (z+.352)/(end_z+.352)
    x_on_string = x + (end_x-x)*fraction
    wire_top = (.877 + .00073) if bass else (.865 + .00031)
    return {"midi": index+21, "node": f"damper_{index+21}",
            "restPosition": [x_on_string, wire_top+.0035, z],
            "rotationY": math.atan2(x-end_x, -.352-end_z), "stringTop": wire_top,
            "feltWidth": .007 if bass else .012, "headWidth": .0078 if bass else .0128}


def build_strings():
    box("Tuning plate", (0, .844, -.275), (1.265, .036, .155), "CastPlate", .016)
    supports = [((-.63, .854, -.35), (-.63, .854, -1.93)),
                ((-.30, .854, -.35), (-.42, .854, -1.88)),
                ((.10, .854, -.35), (-.02, .854, -1.62)),
                ((.51, .854, -.35), (.18, .854, -1.12))]
    for i, (start, end) in enumerate(supports):
        beam(f"Cast plate strut {i}", start, end, .048, .031, "CastPlate", .007)
    dampers = empty("dampers")
    bridge_points = []
    string_count = 0
    for index in range(88):
        t = index/87
        x = -.603 + t*1.206
        length = .11 + 1.67*(1-t)**1.52
        bass = index < 27
        count = 1 if index < 8 else 2 if bass else 3
        end_x = .01-index*.013 if bass else x-.035
        end_z = -.38-length
        if index % 5 == 0:
            bridge_points.append((end_x, .833, end_z+.028))
        for strand in range(count):
            offset = (strand-(count-1)/2)*.0023
            pin_z = -.26-strand*.025
            pin_x = x+offset
            cylinder("Tuning pin", (pin_x, .862, pin_z), (pin_x, .886, pin_z), .0019, "Steel", 8)
            cylinder("Pin collar", (pin_x, .861, pin_z), (pin_x, .867, pin_z), .003, "Brass", 8)
            y = .877 if bass else .865
            cylinder("Bass winding" if bass else "Music wire", (pin_x, y, -.352),
                     (end_x+offset, y, end_z), .00073 if bass else .00031,
                     "BassCopper" if bass else "Steel", 6)
            cylinder("Hitch pin", (end_x+offset, .839, end_z),
                     (end_x+offset, y+.005, end_z), .0015, "Steel", 6)
            string_count += 1
        if index < DAMPER_COUNT:
            spec = damper_spec(index)
            dx, felt_y, damper_z = spec["restPosition"]
            damper = empty(spec["node"], spec["restPosition"], dampers)
            box("Damper felt", (dx, felt_y, damper_z),
                (spec["feltWidth"], .007, .057), "DamperFelt", .001, damper)
            box("Damper head", (dx, felt_y+.01, damper_z),
                (spec["headWidth"], .014, .064), "Ebony", .002, damper)
            cylinder("Damper stem", (dx, .836, damper_z),
                     (dx, felt_y+.001, damper_z), .0012, "Steel", 6, parent=damper)
            damper.rotation_euler.z = spec["rotationY"]
    # Curved bridges transmit string energy to the spruce soundboard.
    surface_curve("Bass bridge", bridge_points[:6], .012, "Maple", resolution=2)
    surface_curve("Treble bridge", bridge_points[6:], .011, "Maple", resolution=2)
    for x, z in ((-.62, -.22), (.62, -.22), (-.66, -1.94), (-.09, -1.81), (.16, -1.36)):
        cylinder("Plate bolt", (x, .845, z), (x, .859, z), .009, "Brass", 12)
        box("Bolt slot", (x, .860, z), (.009, .0005, .0015), "Ebony", .0002)
    return string_count


def press_angle(top, front, travel):
    lo, hi = 0.0, .1
    for _ in range(48):
        angle = (lo+hi)/2
        drop = top-(PIVOT_Y+(top-PIVOT_Y)*math.cos(angle)-(front-PIVOT_Z)*math.sin(angle))
        if drop < travel:
            lo = angle
        else:
            hi = angle
    return (lo+hi)/2


def contact_pressed(x, top, z, angle):
    y, forward = top-PIVOT_Y, z-PIVOT_Z
    return [x, PIVOT_Y+y*math.cos(angle)-forward*math.sin(angle),
            PIVOT_Z+y*math.sin(angle)+forward*math.cos(angle)]


def build_keyboard():
    keys = []
    white_index = 0
    positions = {}
    for midi in range(21, 109):
        black = midi % 12 in (1, 3, 6, 8, 10)
        x = -HALF_WIDTH + (white_index if black else white_index+.5)*PITCH
        if black:
            x += BLACK_OFFSETS[midi % 12]
        positions[midi] = (x, black)
        if not black:
            white_index += 1
    for midi, (x, black) in positions.items():
        top, front, width = (.752, .09, BLACK_BOTTOM_WIDTH) if black else (.740, .15, .0227)
        # Contact stays inside the cap, with 35 mm clearance from the black-key front.
        contact_z = .045 if black else .125
        travel = .009 if black else .0095
        angle = press_angle(top, front, travel)
        key = empty(f"key_{midi}", (x, PIVOT_Y, PIVOT_Z))
        key["midi"] = midi
        if black:
            # Black caps taper towards their top; their bevel catches a thin, natural reflection.
            bottom = .735
            vertices = [(x+sx*w/2, y, z) for y, w in ((bottom, width), (top, BLACK_TOP_WIDTH))
                        for sx, z in ((-1, -.004), (1, -.004), (1, front), (-1, front))]
            faces = [(0,1,2,3), (7,6,5,4), (4,5,1,0), (5,6,2,1), (6,7,3,2), (7,4,0,3)]
            mesh(f"Black key {midi}", vertices, faces, "Ebony", .0003, key)
            box(f"Hidden lever {midi}", (x, .724, -.152), (.010, .018, .316), "Ebony", .0005, key)
        else:
            left, right = x-width/2, x+width/2
            back_left, back_right = left, right
            if midi-1 in positions and positions[midi-1][1]:
                back_left = positions[midi-1][0]+BLACK_WHITE_PLANE_WIDTH/2+BLACK_SIDE_CLEARANCE
            if midi+1 in positions and positions[midi+1][1]:
                back_right = positions[midi+1][0]-BLACK_WHITE_PLANE_WIDTH/2-BLACK_SIDE_CLEARANCE
            cap = [(left, front), (right, front), (right, .091), (back_right, .091),
                   (back_right, -.004), (back_left, -.004), (back_left, .091), (left, .091)]
            slab(f"White key {midi}", cap, .721, top, "Ivory", .00065, key)
            box(f"Hidden lever {midi}", (x, .725, -.157), (.011, .019, .306), "Ivory", .0004, key)
        keys.append({
            "midi": midi, "node": key.name, "black": black,
            "x": round(x, 7), "width": width,
            "top": top, "front": front, "back": 0,
            "mechanicalBack": PIVOT_Z,
            "visibleBounds": {"min": [round(x-width/2, 7), .735 if black else .721, 0], "max": [round(x+width/2, 7), top, front]},
            "pivot": [round(x, 7), PIVOT_Y, PIVOT_Z],
            "rotationAxis": [1, 0, 0], "maxAngle": angle, "travel": travel,
            "contactRest": [round(x, 7), top, contact_z],
            "contactPressed": contact_pressed(round(x, 7), top, contact_z, angle),
        })
    assert len(keys) == 88 and sum(not key["black"] for key in keys) == 52
    return keys


def build_legs_and_pedals():
    for i, (x, z) in enumerate(((-.652, -.045), (.652, -.045), (-.48, -1.92))):
        box(f"Leg capital {i}", (x, .607, z), (.12, .09, .12), "Lacquer", .009)
        # Four-sided tapered legs with softened corners; no cylinder primitives left visible.
        vertices = [(x+sx*w, y, z+sz*w) for y, w in ((.072, .025), (.602, .047))
                    for sx, sz in ((-1,-1),(1,-1),(1,1),(-1,1))]
        mesh(f"Tapered leg {i}", vertices, [(0,1,2,3),(7,6,5,4),(4,5,1,0),
             (5,6,2,1),(6,7,3,2),(7,4,0,3)], "Lacquer", .005)
        box(f"Brass ferrule {i}", (x, .072, z), (.055, .035, .055), "Brass", .005)
        cylinder(f"Caster swivel {i}", (x,.035,z), (x,.069,z), .018, "Brass", 16)
        for side in (-1, 1):
            cylinder(f"Caster wheel {i}", (x+side*.017-.005,.022,z),
                     (x+side*.017+.005,.022,z), .022, "Brass", 20)
    for x in (-.085, .085):
        beam("Pedal lyre post", (x, .626, -.305), (x*.85, .094, -.233), .028, .027, "Lacquer", .004)
    box("Pedal lyre cap", (0, .119, -.230), (.275, .054, .095), "Lacquer", .007)
    box("Pedal lyre brass trim", (0, .088, -.230), (.278, .005, .1), "Brass", .0015)
    for x, name in ((-.079,"pedal_soft"),(0,"pedal_sostenuto"),(.079,"pedal_sustain")):
        node = empty(name, (x, PEDAL_PIVOT[1], PEDAL_PIVOT[2]))
        pedal = [(x-.012, -.009),(x+.012, -.009),(x+.015,.132),(x+.019,.17),
                 (x+.016,.192),(x-.016,.192),(x-.019,.17),(x-.015,.132)]
        pedal = [(px, pz-.245) for px, pz in pedal]
        slab(f"Pedal leaf {name}", pedal, .064, .075, "Brass", .004, node)
        cylinder(f"Pedal rod {name}", (x,.095,-.227), (x,.592,-.275), .0038, "Brass", 10)


def build_bench():
    bench = empty("bench")
    box("Bench apron", (0, .418, .72), (.663, .042, .352), "Lacquer", .009, bench)
    # One closed upholstered shell. Preserve the contact-bearing top samples;
    # the skirt meets its outer border instead of intersecting a second bevelled box.
    nx, nz = 40, 24
    vertices, faces = [], []
    corner = .024
    for iz in range(nz+1):
        z = -.17 + .34*iz/nz
        for ix in range(nx+1):
            x = -.325 + .65*ix/nx
            edge = min((.325-abs(x))/.025, (.17-abs(z))/.025, 1)
            crown = .012*math.sin(max(0, edge)*math.pi/2)
            dimples = sum(.0042*math.exp(-((x-bx)**2+(z-bz)**2)/.00011)
                          for bx in (-.21,0,.21) for bz in (-.075,.075))
            cx = max(abs(x)-(.325-corner), 0)
            cz = max(abs(z)-(.17-corner), 0)
            radius = math.hypot(cx, cz)
            if radius > corner:
                x_trim = math.copysign(cx*(1-corner/radius), x)
                z_trim = math.copysign(cz*(1-corner/radius), z)
            else:
                x_trim = z_trim = 0
            vertices.append((x-x_trim, .468+crown-dimples, .72+z-z_trim))
    for iz in range(nz):
        for ix in range(nx):
            a = iz*(nx+1)+ix
            faces.append((a+nx+1,a+nx+2,a+1,a))
    rim = ([ix for ix in range(nx+1)] +
           [iz*(nx+1)+nx for iz in range(1,nz+1)] +
           [nz*(nx+1)+ix for ix in range(nx-1,-1,-1)] +
           [iz*(nx+1) for iz in range(nz-1,0,-1)])
    for height, shrink in ((.461, 1.009), (.445, 1.003), (.431, .972)):
        previous = rim
        rim = []
        for i in previous:
            x, _, z = vertices[i]
            # The scale values are cumulative and affect only the skirt.
            rim.append(len(vertices))
            vertices.append((x*shrink, height, .72+(z-.72)*shrink))
        for i in range(len(rim)):
            j = (i+1) % len(rim)
            faces.append((previous[i],previous[j],rim[j],rim[i]))
    faces.append(tuple(rim))
    mesh("Bench upholstery", vertices, faces, "Leather", 0, bench)
    for x in (-.21,0,.21):
        for z in (-.075,.075):
            # The tuft seats just inside its depression.
            cylinder("Tuft button", (x,.475,.72+z), (x,.4765,.72+z), .0036, "Leather", 12, parent=bench)
    for x in (-.278,.278):
        for z in (.589,.851):
            beam("Bench tapered leg", (x,.402,z), (x*1.05,.019,.72+(z-.72)*1.05),
                 .039,.034,"Lacquer",.004,bench)
            box("Bench foot", (x*1.05,.012,.72+(z-.72)*1.05), (.042,.024,.042), "Rubber", .003, bench)
    for x in (-.340,.340):
        cylinder("Bench adjustment wheel", (x-.009,.417,.72), (x+.009,.417,.72), .023, "Ebony", 32, parent=bench)
        cylinder("Bench adjustment axle", (x-.012,.417,.72), (x+.012,.417,.72), .0055, "Brass", 16, parent=bench)

def convert_and_merge():
    # Keep semantic animated nodes; consolidate their static children by material.
    meshes = [obj for obj in ASSETS if obj.type in {"MESH", "CURVE"}]
    bpy.ops.object.select_all(action="DESELECT")
    for obj in meshes:
        obj.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.convert(target="MESH")
    groups = {}
    for obj in ASSETS:
        if obj.type == "MESH":
            groups.setdefault((obj.parent, obj.data.materials[0].name), []).append(obj)
    for (parent, name), objects in groups.items():
        if len(objects) < 2:
            continue
        bpy.ops.object.select_all(action="DESELECT")
        for obj in objects:
            obj.select_set(True)
        bpy.context.view_layer.objects.active = objects[0]
        bpy.ops.object.join()
        objects[0].name = f"{parent.name if parent else 'piano'}_{name}"
    bpy.context.view_layer.update()
    for obj in list(bpy.context.scene.objects):
        if obj.type == "MESH" and obj.parent:
            obj.data.transform(obj.matrix_local)
            obj.matrix_parent_inverse = Matrix.Identity(4)
            obj.matrix_basis = Matrix.Identity(4)
            obj.data.update()
    bpy.ops.object.select_all(action="DESELECT")


def add_fixed_score(desk):
    """A still, physical paper spread for the display-only native stage.

    The browser already displays pages on the same desk at runtime, so its
    normal export deliberately has no baked paper.
    """
    assets = ROOT / "public/assets/score/satie-gymnopedie-1"
    provenance = json.loads((assets / "provenance.json").read_text())
    deck = music_desk_contract()
    first, second = provenance["pages"]
    assert provenance["license"] == "CC0 1.0"
    bpy.context.view_layer.update()
    # Use the approved original engraving, not an approximation of notes.
    material("ScorePaper", "#f3eddf", .83, 0)
    half_width, half_height = deck["paperWidth"]/2, deck["paperHeight"]/2
    for index, (filename, (x, y, z)) in enumerate(zip((first, second), deck["paperCentersLocal"]), 1):
        texture = bpy.data.images.load(str(assets / filename), check_existing=False)
        texture.name = f"Gymnopedie1-Page-{index}"
        texture.pack()
        material(f"ScorePrint{index}", "#ffffff", .82, 0, texture=texture)
        # Work in the tilted desk's local frame, then supply world coordinates
        # because mesh() and attach() preserve an object's initial world transform.
        def point(u, v, w):
            p = desk.matrix_world @ world((u, v, w))
            return (p.x, p.z, -p.y)
        thickness = .00035
        outline = ((x-half_width, y-half_height), (x+half_width, y-half_height),
                   (x+half_width, y+half_height), (x-half_width, y+half_height))
        plane = [point(u, v, z+thickness/2) for u, v in outline]
        print_face = mesh(f"Fixed printed score {index}", plane, [(0,1,2,3)],
                          f"ScorePrint{index}", parent=desk, smooth=False)
        uv = print_face.data.uv_layers.active
        for loop in print_face.data.loops:
            uv.data[loop.index].uv = ((0,0),(1,0),(1,1),(0,1))[loop.vertex_index]
        backing = [point(u, v, z-thickness/2) for u, v in outline]
        mesh(f"Fixed paper edges and reverse {index}", plane+backing,
             [(7,6,5,4),(1,0,4,5),(2,1,5,6),(3,2,6,7),(0,3,7,4)],
             "ScorePaper", parent=desk, smooth=False)
    return {"source": provenance["url"], "edition": provenance["edition"],
            "license": provenance["license"], "sourcePdfSha256": provenance["sha256"],
            "pageSha256": {name: hashlib.sha256((assets / name).read_bytes()).hexdigest()
                           for name in (first, second)},
            "purpose": "Fixed score at the R1 reference display; not notation for an arbitrary selected piece."}


def music_desk_contract():
    return {"node": "music_desk", "pivot": [0,.985,-.19],
        "restRotationEuler": [-math.pi/15,0,0], "paperWidth": .205, "paperHeight": .290,
        "paperCentersLocal": [[-.105,.152,.0085],[.105,.152,.0085]],
        "paperRotationLocal": [0,0,0], "paperNormalLocal": [0,0,1]}


def write_contract(keys):
    OUTPUT.mkdir(parents=True, exist_ok=True)
    geometry = {
        "version": 1, "units": "metres", "upAxis": "Y", "pianistDirection": "+Z",
        "keyboardWidth": PITCH*52, "whiteKeyPitch": PITCH,
        "modelBoundsApprox": {"width": 1.52, "bodyFront": .196, "bodyBack": -2.15},
        "bench": {"node": "bench", "center": [0,.48,.72], "seatHeight": .48},
        "lid": {"node": "lid", "restAngle": LID_ANGLE, "axis": [0,0,1]},
        "sustain": {"node": "pedal_sustain", "axis": [1,0,0], "maxAngle": PEDAL_ANGLE,
            "pivot": list(PEDAL_PIVOT), "contactRest": list(PEDAL_CONTACT),
            "contactPressed": [PEDAL_CONTACT[0],
                PEDAL_PIVOT[1]+(PEDAL_CONTACT[1]-PEDAL_PIVOT[1])*math.cos(PEDAL_ANGLE)
                    -(PEDAL_CONTACT[2]-PEDAL_PIVOT[2])*math.sin(PEDAL_ANGLE),
                PEDAL_PIVOT[2]+(PEDAL_CONTACT[1]-PEDAL_PIVOT[1])*math.sin(PEDAL_ANGLE)
                    +(PEDAL_CONTACT[2]-PEDAL_PIVOT[2])*math.cos(PEDAL_ANGLE)]},
        "musicDesk": music_desk_contract(),
        "dampers": {"node": "dampers", "lift": DAMPER_LIFT,
            "keyLiftStart": .5, "pedalLiftStart": .12, "pedalLiftEnd": .92,
            "action": [damper_spec(index) for index in range(DAMPER_COUNT)],
            "scope": "Original geometric action: individual key lift and common sustain lift. Thresholds are authored regulation, not measured manufacturer specifications."},
        "keys": keys,
    }
    (OUTPUT/"piano-geometry.json").write_text(json.dumps(geometry, indent=2)+"\n")


def export(keys, string_count, fixed_score=None):
    write_contract(keys)
    bpy.ops.object.select_all(action="DESELECT")
    for obj in bpy.context.scene.objects:
        if obj == ROOT_NODE or obj.parent:
            obj.select_set(True)
    glb_path = OUTPUT/"piano.glb"
    bpy.ops.export_scene.gltf(filepath=str(glb_path), export_format="GLB", use_selection=True,
        export_yup=True, export_apply=True, export_animations=False, export_extras=True,
        export_cameras=False, export_lights=False, export_materials="EXPORT")
    # Read the actual exported nodes, not just the authored Blender scene.
    raw = glb_path.read_bytes()
    length, chunk_type = struct.unpack_from("<II", raw, 12)
    assert chunk_type == 0x4e4f534a
    gltf = json.loads(raw[20:20+length])
    nodes = {node["name"]: node for node in gltf["nodes"] if "name" in node}
    for key in keys:
        node = nodes[key["node"]]
        assert np.allclose(node.get("translation", [0,0,0]), key["pivot"], atol=1e-6), (key["node"], node)
        assert np.allclose(node.get("rotation", [0,0,0,1]), [0,0,0,1], atol=1e-6)
        bounds = []
        for child_index in node["children"]:
            child = gltf["nodes"][child_index]
            assert "matrix" not in child
            assert np.allclose(child.get("translation", [0,0,0]), [0,0,0], atol=1e-6)
            assert np.allclose(child.get("rotation", [0,0,0,1]), [0,0,0,1], atol=1e-6)
            for primitive in gltf["meshes"][child["mesh"]]["primitives"]:
                bounds.append(gltf["accessors"][primitive["attributes"]["POSITION"]]["max"])
        assert abs(max(bound[1] for bound in bounds)+key["pivot"][1]-key["top"]) < 1e-5
        assert abs(max(bound[2] for bound in bounds)+key["pivot"][2]-key["front"]) < 1e-5
    damper_gaps = {}
    assert {name for name in nodes if name.startswith("damper_")} == {damper_spec(i)["node"] for i in range(DAMPER_COUNT)}
    for i in range(DAMPER_COUNT):
        spec = damper_spec(i)
        node = nodes[spec["node"]]
        assert np.allclose(node.get("translation", [0,0,0]), spec["restPosition"], atol=1e-6)
        expected_rotation = [0, math.sin(spec["rotationY"]/2), 0, math.cos(spec["rotationY"]/2)]
        assert np.allclose(node.get("rotation", [0,0,0,1]), expected_rotation, atol=1e-6)
        felt_bounds = [gltf["accessors"][primitive["attributes"]["POSITION"]]["min"][1]
            for child_index in node["children"]
            for primitive in gltf["meshes"][gltf["nodes"][child_index]["mesh"]]["primitives"]
            if gltf["materials"][primitive["material"]]["name"] == "DamperFelt"]
        assert len(felt_bounds) == 1, (spec["node"], "missing distinct felt")
        gap = node["translation"][1] + min(felt_bounds) - spec["stringTop"]
        assert abs(gap) < 1e-6, (spec["node"], "felt misses authored string envelope", gap)
        damper_gaps[spec["node"]] = gap
    binary_start = 28 + length
    def accessor_values(index):
        accessor = gltf["accessors"][index]
        view = gltf["bufferViews"][accessor["bufferView"]]
        components = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4}[accessor["type"]]
        dtype = np.dtype({5121: "<u1", 5123: "<u2", 5125: "<u4", 5126: "<f4"}[accessor["componentType"]])
        stride = view.get("byteStride", dtype.itemsize*components)
        return np.ndarray((accessor["count"], components), dtype=dtype, buffer=raw,
            offset=binary_start+view.get("byteOffset", 0)+accessor.get("byteOffset", 0),
            strides=(stride, dtype.itemsize))

    top_face_checks = {}
    cap_nodes = [(key["node"], key["top"]-key["pivot"][1]) for key in keys]
    cap_nodes += [(name, .002) for name in ("pedal_soft", "pedal_sostenuto", "pedal_sustain")]
    for name, local_top in cap_nodes:
        checked = 0
        for child_index in nodes[name]["children"]:
            child = gltf["nodes"][child_index]
            for primitive in gltf["meshes"][child["mesh"]]["primitives"]:
                positions = accessor_values(primitive["attributes"]["POSITION"])
                normals = accessor_values(primitive["attributes"]["NORMAL"])
                indices = accessor_values(primitive["indices"]).reshape(-1, 3)
                for face in indices:
                    vertices = positions[face]
                    if not np.all(np.abs(vertices[:, 1]-local_top) < 1e-6):
                        continue
                    cross = np.cross(vertices[1]-vertices[0], vertices[2]-vertices[0])
                    if np.linalg.norm(cross) < 1e-12:
                        continue
                    assert cross[1] > 0, (name, "downward top triangle", face.tolist())
                    assert np.all(normals[face, 1] > .5), (name, "downward exported shading normal")
                    checked += 1
        assert checked > 0, (name, "missing exported top-face evidence")
        top_face_checks[name] = checked
    ground_contacts = {}
    for name in ("piano_Brass", "bench_Rubber"):
        node = nodes[name]
        minimum = min(gltf["accessors"][primitive["attributes"]["POSITION"]]["min"][1]
                      for primitive in gltf["meshes"][node["mesh"]]["primitives"])
        ground_contacts[name] = minimum + node.get("translation", [0,0,0])[1]
        assert abs(ground_contacts[name]) < 1e-6, (name, ground_contacts[name])
    triangle_count = 0
    for gltf_mesh in gltf["meshes"]:
        for primitive in gltf_mesh["primitives"]:
            accessor = gltf["accessors"][primitive.get("indices", primitive["attributes"]["POSITION"])]
            triangle_count += accessor["count"] // 3
    manifest = {
        "generator": "website/prototype/tools/r1-assets/piano.py",
        "blender": bpy.app.version_string, "licensing": "Original project asset; repository LICENSE.APGLv3 applies. No third-party mesh or trademark. Any separately licensed engraving is listed below.",
        "externalAssetResearch": [
            {"url":"https://blendswap.com/blend/29080", "author":"Roy_1508348", "declaredLicense":"CC0", "used":False, "reason":"Account-gated download; keyboard/pivot quality unverified. Original asset authored instead."},
            {"url":"https://blendswap.com/blend/14121", "author":"Bey987", "declaredLicense":"CC0", "used":False, "reason":"Account-gated download; Blender 2.7 asset and separate action geometry unverified."},
            {"url":"https://sketchfab.com/3d-models/grand-piano-159b0bd1ef114b32888d9d39885cac68", "author":"Amatsukast", "declaredLicense":"CC BY-NC-SA", "used":False, "reason":"Non-commercial restriction incompatible with product asset."}
        ],
        "proportionReferences": ["https://www.kawai-global.com/product/gx-3/", "https://www.steinway.com/steinway.com-japan/en/pianos/steinway/grand/model-b"],
        "notAReplica": True, "keyDimensions": "Prototype geometry contract, not a claim of manufacturer measurements.",
        "pedalCalibration": {
            "surfaceHeightM": .075, "frontSetbackFromCaseM": .249,
            "contactTravelM": PEDAL_CONTACT[1]-(PEDAL_PIVOT[1]
                +(PEDAL_CONTACT[1]-PEDAL_PIVOT[1])*math.cos(PEDAL_ANGLE)
                -(PEDAL_CONTACT[2]-PEDAL_PIVOT[2])*math.sin(PEDAL_ANGLE)),
            "scope": "Original model ergonomic calibration; not a measured replica or a universal piano standard.",
            "references": [
                {"url": "https://my.ptg.org/discussion/sustain-pedal-height-and-travel",
                 "evidence": "Floyd Gadd RPT, 2025-06-13: nine older instruments; observed pedal surface heights about 46-87 mm and shortest travel about 20.6 mm. Author notes factory setups may no longer be intact."},
            ],
        },
        "groundContactsM": ground_contacts,
        "maxDamperFeltStringEnvelopeGapM": max(map(abs, damper_gaps.values())),
        "exportedUpwardTopTriangles": top_face_checks,
        "triangles": triangle_count, "meshCount": len(gltf["meshes"]),
        "nodeCount": len(gltf["nodes"]), "keyCount": len(keys), "whiteKeys": 52, "blackKeys": 36,
        "strings": string_count, "dampers": DAMPER_COUNT,
        "damperMechanism": {"keyLiftStart": .5, "pedalLiftStart": .12, "pedalLiftEnd": .92,
            "liftMeters": DAMPER_LIFT, "undampedHighTreble": [90, 108],
            "references": ["https://www.yamaha.com/en/musical_instrument_guide/piano/mechanism/mechanism003.html",
                "https://hub.yamaha.com/pianos/p-acoustic/whats-the-difference-between-a-grand-piano-and-an-upright-piano/"],
            "scope": "Key and sustain operation follows the cited acoustic mechanism; dimensions and regulation are this original model, not a replica."},
        "fileBytes": len(raw), "sha256": hashlib.sha256(raw).hexdigest(),
        "validated": ["88 independent key pivots", "52 natural and 36 accidental keys", "MIDI 21 through 108", "Y-up metre translations in exported GLB", "identity local rest rotations for keys", "key child meshes baked in pivot-local space", "exported cap top/front bounds match geometry contract", "separate lid, sustain pedal and 69 independent damper heads"],
    }
    if fixed_score:
        manifest["fixedScorePaper"] = fixed_score
    (OUTPUT/"piano-manifest.json").write_text(json.dumps(manifest, ensure_ascii=False, indent=2)+"\n")
    print("PIANO_EXPORTED", json.dumps(manifest, ensure_ascii=False))
    return manifest


def preview():
    scene = bpy.context.scene
    stage_mat = material("PreviewStone", "#585b56", .63)
    bpy.ops.mesh.primitive_plane_add(size=200)
    floor = bpy.context.object
    floor.data.materials.append(stage_mat)
    scene.world = bpy.data.worlds.new("Studio")
    scene.world.use_nodes = True
    background = scene.world.node_tree.nodes.get("Background")
    background.inputs[0].default_value = rgba("#888f96")
    background.inputs[1].default_value = .32
    for name, position, power, size, color in (
        ("Key", (-2,4,2.4), 700, 3.6, (1,.88,.72)),
        ("Rim", (2.8,3,-2.5), 1000, 2.8, (.79,.88,1)),
        ("Front reflection", (1.0,2.0,3.7), 250, 2.5, (1,.98,.93)),
        ("Lid ribbon", (-2.8,2.3,-.4), 600, 2.2, (1,1,1)),
    ):
        data = bpy.data.lights.new(name, "AREA")
        data.energy, data.shape, data.size, data.color = power, "RECTANGLE", size, color
        data.size_y = size*.4
        obj = bpy.data.objects.new(name, data)
        scene.collection.objects.link(obj)
        obj.location = world(position)
        obj.rotation_euler = (world((0,.65,-.65))-obj.location).to_track_quat("-Z","Y").to_euler()
    data = bpy.data.cameras.new("Preview camera")
    camera = bpy.data.objects.new("Preview camera", data)
    scene.collection.objects.link(camera)
    scene.camera = camera
    scene.render.engine = "CYCLES"
    scene.cycles.samples = 32
    scene.cycles.use_denoising = True
    scene.render.resolution_x = 1500
    scene.render.resolution_y = 1125
    scene.render.resolution_percentage = 100
    scene.render.image_settings.file_format = "PNG"
    scene.view_settings.view_transform = "AgX"
    scene.view_settings.look = "AgX - Medium High Contrast"
    views = [
        ("three-quarter", (2.8,2.0,3.4), (0,.75,-.75), 54),
        ("keyboard", (.8,1.1,1.05), (0,.74,.015), 64),
        ("interior", (1.3,2.65,.8), (-.1,.8,-.88), 58),
    ]
    camera.location = world(views[0][1])
    camera.rotation_euler = (world(views[0][2])-camera.location).to_track_quat("-Z","Y").to_euler()
    data.lens = views[0][3]
    bpy.ops.wm.save_as_mainfile(filepath=str(PREVIEWS/"piano.blend"))
    for name, position, target, lens in views:
        camera.location = world(position)
        camera.rotation_euler = (world(target)-camera.location).to_track_quat("-Z","Y").to_euler()
        data.lens = lens
        scene.render.filepath = str(PREVIEWS/f"piano-{name}.png")
        bpy.ops.render.render(write_still=True)
        print("PIANO_PREVIEW", scene.render.filepath)


def main():
    global ROOT_NODE, OUTPUT, PREVIEWS
    parser = argparse.ArgumentParser()
    parser.add_argument("--preview", action="store_true")
    parser.add_argument("--fixed-score-paper", action="store_true", help="Bake a reference score spread into an isolated native stage export")
    parser.add_argument("--contract-only", action="store_true")
    parser.add_argument("--output", type=Path, help="Isolated candidate asset directory; preserves the project assets")
    args = parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    if args.fixed_score_paper and (args.output is None or args.output.resolve() == OUTPUT.resolve() or args.contract_only):
        parser.error("--fixed-score-paper requires an isolated model output; the web stage supplies its own pages")
    if args.output is not None:
        OUTPUT = args.output.resolve()
        PREVIEWS = OUTPUT / "previews"
    bpy.ops.wm.read_factory_settings(use_empty=True)
    PREVIEWS.mkdir(parents=True, exist_ok=True)
    bpy.context.scene.unit_settings.system = "METRIC"
    bpy.context.scene.unit_settings.scale_length = 1
    ROOT_NODE = empty("piano")
    make_materials()
    if args.contract_only:
        write_contract(build_keyboard())
        print("PIANO_CONTRACT", OUTPUT/"piano-geometry.json")
        return
    print("PIANO_STAGE case", flush=True)
    desk = build_case()
    fixed_score = add_fixed_score(desk) if args.fixed_score_paper else None
    print("PIANO_STAGE strings", flush=True)
    string_count = build_strings()
    print("PIANO_STAGE keyboard", flush=True)
    keys = build_keyboard()
    build_legs_and_pedals()
    build_bench()
    print("PIANO_STAGE consolidate", flush=True)
    convert_and_merge()
    print("PIANO_STAGE export", flush=True)
    export(keys, string_count, fixed_score)
    if args.preview:
        preview()


if __name__ == "__main__":
    try:
        main()
    except Exception:
        import traceback
        traceback.print_exc()
        sys.exit(1)
