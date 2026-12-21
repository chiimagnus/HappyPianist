import bpy
import numpy as np


def bake_base_color_factors(materials):
    for material in materials:
        if not material.use_nodes:
            continue
        nodes = material.node_tree
        for shader in nodes.nodes:
            if shader.type != "BSDF_PRINCIPLED":
                continue
            color = shader.inputs["Base Color"]
            if not color.is_linked:
                continue
            mix = color.links[0].from_node
            if mix.type != "MIX" or mix.data_type != "RGBA" or mix.blend_type != "MULTIPLY":
                continue
            inputs = {socket.identifier: socket for socket in mix.inputs}
            texture = inputs["A_Color"].links[0].from_node
            if texture.type != "TEX_IMAGE":
                continue
            source = texture.image
            factor = np.array(inputs["B_Color"].default_value[:3], dtype=np.float32)
            width, height = source.size
            pixels = np.empty(width * height * 4, dtype=np.float32)
            source.pixels.foreach_get(pixels)
            rgb = pixels.reshape(-1, 4)[:, :3]
            linear = np.where(rgb <= 0.04045, rgb / 12.92, ((rgb + 0.055) / 1.055) ** 2.4)
            linear *= factor
            rgb[:] = np.where(linear <= 0.0031308, 12.92 * linear, 1.055 * linear ** (1 / 2.4) - 0.055)
            baked = bpy.data.images.new(source.name + " base color", width, height, alpha=True)
            baked.pixels.foreach_set(pixels)
            baked.pack()
            texture.image = baked
            nodes.links.new(texture.outputs["Color"], color)
