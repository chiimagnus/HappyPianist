"""MaterialX graphs for the bounded opaque R1 performer GLB profile."""
from pxr import Gf, Sdf, Tf, UsdGeom, UsdShade
import recital_static_assets as common

def node(stage, path, kind, output_type):
    result = UsdShade.Shader.Define(stage, path)
    result.CreateIdAttr(kind)
    result.CreateOutput('out', output_type)
    return result

def image(stage, path, loaded, info, directory, common, color):
    source_texture = common.indexed(loaded[0]['textures'], info['index'], 'texture')
    source_image = common.indexed(loaded[0]['images'], source_texture['source'], 'texture image')
    sampler = common.indexed(loaded[0].get('samplers', []), source_texture['sampler'], 'sampler') if 'sampler' in source_texture else {}
    if source_texture.get('extensions') or source_image.get('extensions') or sampler.get('extensions'):
        raise ValueError('Unsupported performer image or sampler extension')
    transform = info.get('extensions', {}).get('KHR_texture_transform', {})
    if set(transform) - {'offset', 'rotation', 'scale', 'texCoord', 'extras'}:
        raise ValueError('Unsupported performer texture transform field')
    source = common.texture_source(loaded, info, directory)
    uv = node(stage, path.GetParentPath().AppendChild(path.name + '_UV'), 'ND_texcoord_vector2', Sdf.ValueTypeNames.Float2)
    uv.CreateInput('index', Sdf.ValueTypeNames.Int).Set(source['texCoord'])
    scaled = node(stage, path.GetParentPath().AppendChild(path.name + '_Scale'), 'ND_multiply_vector2', Sdf.ValueTypeNames.Float2)
    scaled.CreateInput('in1', Sdf.ValueTypeNames.Float2).ConnectToSource(uv.ConnectableAPI(), 'out')
    scaled.CreateInput('in2', Sdf.ValueTypeNames.Float2).Set(Gf.Vec2f(*source['scale']))
    rotated = node(stage, path.GetParentPath().AppendChild(path.name + '_Rotation'), 'ND_rotate2d_vector2', Sdf.ValueTypeNames.Float2)
    rotated.CreateInput('in', Sdf.ValueTypeNames.Float2).ConnectToSource(scaled.ConnectableAPI(), 'out')
    rotated.CreateInput('amount', Sdf.ValueTypeNames.Float).Set(source['rotationDegrees'])
    mapping = node(stage, path.GetParentPath().AppendChild(path.name + '_Mapping'), 'ND_add_vector2', Sdf.ValueTypeNames.Float2)
    mapping.CreateInput('in1', Sdf.ValueTypeNames.Float2).ConnectToSource(rotated.ConnectableAPI(), 'out')
    mapping.CreateInput('in2', Sdf.ValueTypeNames.Float2).Set(Gf.Vec2f(*source['translation']))
    kind = Sdf.ValueTypeNames.Color3f if color else Sdf.ValueTypeNames.Float3
    sampled = node(stage, path, 'ND_image_color3' if color else 'ND_image_vector3', kind)
    file_input = sampled.CreateInput('file', Sdf.ValueTypeNames.Asset)
    file_input.Set(Sdf.AssetPath(source['file']))
    file_input.GetAttr().SetColorSpace('sRGB' if color else 'raw')
    sampled.CreateInput('texcoord', Sdf.ValueTypeNames.Float2).ConnectToSource(mapping.ConnectableAPI(), 'out')
    wraps = {'repeat': 'periodic', 'clamp': 'clamp', 'mirror': 'mirror'}
    sampled.CreateInput('uaddressmode', Sdf.ValueTypeNames.String).Set(wraps[source['wrapS']])
    sampled.CreateInput('vaddressmode', Sdf.ValueTypeNames.String).Set(wraps[source['wrapT']])
    sampled.CreateInput('filtertype', Sdf.ValueTypeNames.String).Set('linear')
    return sampled, source

def multiply(stage, path, left, value, color):
    kind = Sdf.ValueTypeNames.Color3f if color else Sdf.ValueTypeNames.Float3
    result = node(stage, path, 'ND_multiply_color3' if color else 'ND_multiply_vector3', kind)
    result.CreateInput('in1', kind).ConnectToSource(left.ConnectableAPI(), 'out')
    if isinstance(value, UsdShade.Shader):
        result.CreateInput('in2', kind).ConnectToSource(value.ConnectableAPI(), 'out')
    else:
        result.CreateInput('in2', kind).Set(Gf.Vec3f(*value))
    return result

def vertex_color(stage, path, factor):
    geometry = node(stage, path.AppendChild('GeometryColor'), 'ND_geomcolor_color3', Sdf.ValueTypeNames.Color3f)
    geometry.CreateInput('index', Sdf.ValueTypeNames.Int).Set(0)
    channels = UsdShade.Shader.Define(stage, path.AppendChild('VertexChannels'))
    channels.CreateIdAttr('ND_separate3_color3')
    channels.CreateInput('in', Sdf.ValueTypeNames.Color3f).ConnectToSource(geometry.ConnectableAPI(), 'out')
    terms = []
    # ponytail: GeometryColor 的缓冲数值未自动转换色域；让公开 Color3 常量转换三条基向量，避免硬编码当前渲染色域。
    for index, channel in enumerate(('r', 'g', 'b')):
        channels.CreateOutput('out' + channel, Sdf.ValueTypeNames.Float)
        term = node(stage, path.AppendChild('Vertex_' + channel), 'ND_multiply_color3FA', Sdf.ValueTypeNames.Color3f)
        basis = [0, 0, 0]; basis[index] = factor[index]
        term.CreateInput('in1', Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*basis))
        term.CreateInput('in2', Sdf.ValueTypeNames.Float).ConnectToSource(channels.ConnectableAPI(), 'out' + channel)
        terms.append(term)
    result = terms[0]
    for index, term in enumerate(terms[1:]):
        combined = node(stage, path.AppendChild('VertexSum' + str(index)), 'ND_add_color3', Sdf.ValueTypeNames.Color3f)
        combined.CreateInput('in1', Sdf.ValueTypeNames.Color3f).ConnectToSource(result.ConnectableAPI(), 'out')
        combined.CreateInput('in2', Sdf.ValueTypeNames.Color3f).ConnectToSource(term.ConnectableAPI(), 'out')
        result = combined
    return result


def build_materials(stage, loaded, directory):
    asset = loaded[0]
    uses = {i: set() for i in range(len(asset['materials']))}
    for mesh in asset['meshes']:
        for primitive in mesh['primitives']:
            common.indexed(asset['materials'], primitive['material'], 'material')
            uses[primitive['material']].add('COLOR_0' in primitive['attributes'])
    result = []
    report = []
    names = set()
    UsdGeom.Scope.Define(stage, '/root/Materials')
    for index, source in enumerate(asset['materials']):
        name = Tf.MakeValidIdentifier(source.get('name', 'Material_' + str(index)))
        if name in names or len(uses[index]) != 1:
            raise ValueError('Ambiguous performer material or vertex-color use')
        names.add(name)
        if source.get('alphaMode', 'OPAQUE') != 'OPAQUE':
            raise ValueError('Performer material profile requires opaque surfaces')
        extensions = source.get('extensions', {})
        if set(extensions) - {'KHR_materials_clearcoat', 'KHR_materials_specular'}:
            raise ValueError('Unsupported performer material extension')
        coat = extensions.get('KHR_materials_clearcoat', {})
        specular = extensions.get('KHR_materials_specular', {})
        if set(coat) - {'clearcoatFactor', 'clearcoatRoughnessFactor'}:
            raise ValueError('Unsupported performer clearcoat texture')
        if set(specular) - {'specularFactor'}:
            raise ValueError('Colored or textured specular requires a validated material profile')
        if 'occlusionTexture' in source or 'emissiveTexture' in source:
            raise ValueError('Unsupported performer auxiliary texture')
        pbr = source.get('pbrMetallicRoughness', {})
        base = pbr.get('baseColorFactor', [1, 1, 1, 1])
        common.color(base, 4, 'performer base color')
        emission = source.get('emissiveFactor', [0, 0, 0])
        common.color(emission, 3, 'performer emission')
        metallic = common.scalar(pbr.get('metallicFactor', 1), 'performer metallic', 0, 1)
        roughness = common.scalar(pbr.get('roughnessFactor', 1), 'performer roughness', 0, 1)
        specular_factor = common.scalar(specular.get('specularFactor', 1), 'performer specular', 0, 1)
        coat_factor = common.scalar(coat.get('clearcoatFactor', 0), 'performer clearcoat', 0, 1)
        coat_roughness = common.scalar(coat.get('clearcoatRoughnessFactor', 0), 'performer clearcoat roughness', 0, 1)
        material = UsdShade.Material.Define(stage, '/root/Materials/' + name)
        surface = node(stage, material.GetPath().AppendChild('Surface'), 'ND_realitykit_pbr_surfaceshader', Sdf.ValueTypeNames.Token)
        for key, value in {'metallic': metallic, 'roughness': roughness, 'opacity': 1,
                           'specular': .5 * specular_factor, 'clearcoat': coat_factor,
                           'clearcoatRoughness': coat_roughness}.items():
            surface.CreateInput(key, Sdf.ValueTypeNames.Float).Set(value)
        surface.CreateInput('emissiveColor', Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*emission))
        surface.CreateInput('baseColor', Sdf.ValueTypeNames.Color3f).Set(Gf.Vec3f(*base[:3]))
        textures = {}
        color_node = None
        if 'baseColorTexture' in pbr:
            # ponytail: 当前源贴图只用白倍率；非中性色必须在源线性色域相乘，不能分别变换色域后相乘。
            if not base[0] == base[1] == base[2]:
                raise ValueError('Colored texture factors require source-linear multiplication before native color conversion')
            color_node, textures['baseColor'] = image(stage, material.GetPath().AppendChild('BaseImage'), loaded, pbr['baseColorTexture'], directory, common, True)
            if base[:3] != [1, 1, 1]:
                color_node = multiply(stage, material.GetPath().AppendChild('BaseFactor'), color_node, base[:3], True)
        if uses[index] == {True}:
            if color_node:
                raise ValueError('Combined textured and vertex base color requires source-linear color multiplication')
            color_node = vertex_color(stage, material.GetPath(), base[:3])
        if color_node:
            surface.GetInput('baseColor').ConnectToSource(color_node.ConnectableAPI(), 'out')
        if 'metallicRoughnessTexture' in pbr:
            values, textures['metallicRoughness'] = image(stage, material.GetPath().AppendChild('MetallicRoughnessImage'), loaded, pbr['metallicRoughnessTexture'], directory, common, False)
            values = multiply(stage, material.GetPath().AppendChild('MetallicRoughnessFactors'), values, [1, roughness, metallic], False)
            separate = UsdShade.Shader.Define(stage, material.GetPath().AppendChild('MetallicRoughnessChannels'))
            separate.CreateIdAttr('ND_separate3_vector3')
            separate.CreateInput('in', Sdf.ValueTypeNames.Float3).ConnectToSource(values.ConnectableAPI(), 'out')
            for key, channel in [('roughness', 'outy'), ('metallic', 'outz')]:
                separate.CreateOutput(channel, Sdf.ValueTypeNames.Float)
                surface.GetInput(key).ConnectToSource(separate.ConnectableAPI(), channel)
        if 'normalTexture' in source:
            normal_info = source['normalTexture']
            strength = common.scalar(normal_info.get('scale', 1), 'performer normal scale')
            normal_transform = normal_info.get('extensions', {}).get('KHR_texture_transform', {})
            axis_scale = normal_transform.get('scale', [1, 1])
            if not isinstance(axis_scale, list) or len(axis_scale) != 2:
                raise ValueError('Invalid normal texture axis scale')
            for value in axis_scale:
                common.scalar(value, 'normal texture axis scale')
            rotation = common.scalar(normal_transform.get('rotation', 0), 'normal texture rotation')
            if common.coordinate_set(normal_info) != 0 or rotation != 0 or min(axis_scale) <= 0:
                raise ValueError('Performer normal basis requires UV0 with positive axis-aligned scaling; UV1, rotated or mirrored normal frames are not accepted')
            values, textures['normal'] = image(stage, material.GetPath().AppendChild('NormalImage'), loaded, normal_info, directory, common, False)
            values = multiply(stage, material.GetPath().AppendChild('NormalScale'), values, [2 * strength, 2 * strength, 2], False)
            bias = node(stage, material.GetPath().AppendChild('NormalBias'), 'ND_add_vector3', Sdf.ValueTypeNames.Float3)
            bias.CreateInput('in1', Sdf.ValueTypeNames.Float3).ConnectToSource(values.ConnectableAPI(), 'out')
            bias.CreateInput('in2', Sdf.ValueTypeNames.Float3).Set(Gf.Vec3f(-strength, -strength, -1))
            surface.CreateInput('normal', Sdf.ValueTypeNames.Float3).ConnectToSource(bias.ConnectableAPI(), 'out')
        material.CreateSurfaceOutput('mtlx').ConnectToSource(surface.ConnectableAPI(), 'out')
        material.GetPrim().SetCustomDataByKey('r1SourceMaterial', index)
        material.GetPrim().SetCustomDataByKey('r1SourceSpecularFactor', specular_factor)
        result.append(material)
        report.append({'material': source.get('name', name), 'sourceIndex': index, 'vertexColors': uses[index] == {True},
                       'sourceSpecularFactor': specular_factor, 'nativeSpecular': .5 * specular_factor,
                       'textures': textures})
    return result, {'materials': report, 'specularScope': 'Maps native specular to .5*KHR_specularFactor using the conventional .08 reflectance relationship; Apple documents highlight intensity, not the exact F0 formula. KHR specular also scales grazing-angle F90. Exact native BRDF equivalence is not established.', 'rendererScope': 'MaterialX PBR surface 1.0. Literal texture bytes; explicit scale/rotate/translate; raw data textures; native-managed linear RGB basis for vertex colors. Simulator GPU comparisons cover current source sampling and UV0 normal basis; full rendering and device acceptance remain required.'}
