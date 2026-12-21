"""Export the current Blender skeleton's ready pose as an unskinned App display mesh."""

import sys
from pathlib import Path

import bpy
from mathutils import Matrix


def export(destination):
    bpy.context.scene.frame_set(1)
    rig = bpy.data.objects["PianoSkeleton"]
    depsgraph = bpy.context.evaluated_depsgraph_get()
    transform = Matrix.Translation((0, -.14, 0))
    preview = []
    for marker in rig.children:
        evaluated = marker.evaluated_get(depsgraph)
        mesh = bpy.data.meshes.new_from_object(evaluated)
        mesh.transform(transform @ evaluated.matrix_world)
        for material in mesh.materials:
            material.node_tree.nodes.get("Principled BSDF").inputs["Base Color"].default_value = material.diffuse_color
        visible = bpy.data.objects.new("Bone marker", mesh)
        bpy.context.scene.collection.objects.link(visible)
        preview.append(visible)

    bpy.ops.object.select_all(action="DESELECT")
    for marker in preview:
        marker.select_set(True)
    bpy.context.view_layer.objects.active = preview[0]
    bpy.ops.object.join()
    bpy.context.object.name = "PianoSkeletonPreview"
    destination.parent.mkdir(parents=True, exist_ok=True)
    bpy.ops.wm.usd_export(filepath=str(destination), selected_objects_only=True,
                          export_materials=True, convert_world_material=False,
                          export_cameras=False, export_lights=False, triangulate_meshes=True,
                          convert_orientation=True, export_global_forward_selection="NEGATIVE_Z",
                          export_global_up_selection="Y")


if __name__ == "__main__":
    export(Path(sys.argv[sys.argv.index("--") + 1]).resolve())
