"""Prepare an editable Blender view of the standalone LinQiu hand asset."""

import sys
from pathlib import Path

import bpy
from mathutils import Vector


def prepare(directory):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.wm.usd_import(filepath=str(directory / "LinQiuHands.usdz"),
                          create_world_material=False)
    scene = bpy.context.scene
    rig = next(obj for obj in scene.objects if obj.type == "ARMATURE")
    rig.name = "LinQiuHandsRig"
    rig.data.display_type = "STICK"
    rig.show_in_front = True
    scene.unit_settings.system = "METRIC"

    target = Vector((0, -.224, .827))
    offset = Vector((.12, -.51, .61))
    direction = (-offset).to_track_quat("-Z", "Y")
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    for screen in bpy.data.screens:
        for area in screen.areas:
            if area.type == "VIEW_3D":
                view = area.spaces.active
                view.overlay.show_overlays = False
                view.shading.light = "STUDIO"
                view.shading.color_type = "TEXTURE"
                view.region_3d.view_perspective = "ORTHO"
                view.region_3d.view_distance = .82
                view.region_3d.view_location = target
                view.region_3d.view_rotation = direction
    bpy.ops.wm.save_as_mainfile(filepath=str(directory / "LinQiuHands.blend"))

    scene.render.engine = "BLENDER_WORKBENCH"
    scene.render.resolution_x, scene.render.resolution_y = 1100, 800
    scene.display.shading.light = "STUDIO"
    scene.display.shading.color_type = "TEXTURE"
    scene.display.shading.show_cavity = True
    camera_data = bpy.data.cameras.new("Hands")
    camera = bpy.data.objects.new("Hands", camera_data)
    scene.collection.objects.link(camera)
    camera.location = target + offset
    camera.rotation_euler = direction.to_euler()
    camera_data.type = "ORTHO"
    camera_data.ortho_scale = .69
    scene.camera = camera
    scene.render.filepath = str(directory / "Hands.png")
    bpy.ops.render.render(write_still=True)


if __name__ == "__main__":
    prepare(Path(sys.argv[sys.argv.index("--") + 1]).resolve())
