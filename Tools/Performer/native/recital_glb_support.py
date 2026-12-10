"""Shared GLB validation and material inputs for the remaining performer exporter."""
from pathlib import Path
import hashlib
import math
from pxr import Sdf, Usd, UsdUtils


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def indexed(items, index, label):
    if type(index) is not int or not 0 <= index < len(items):
        raise ValueError('Invalid ' + label + ' index: ' + repr(index))
    return items[index]


def scalar(value, label, minimum=None, maximum=None):
    if type(value) not in (int, float) or not math.isfinite(value):
        raise ValueError('Nonfinite or nonnumeric ' + label)
    if minimum is not None and value < minimum or maximum is not None and value > maximum:
        raise ValueError('Out-of-range ' + label)
    return value


def color(value, count, label):
    if not isinstance(value, list) or len(value) != count:
        raise ValueError('Invalid ' + label)
    for component in value:
        scalar(component, label, 0, 1)


def coordinate_set(info):
    transform = info.get('extensions', {}).get('KHR_texture_transform', {})
    coordinate = transform.get('texCoord', info.get('texCoord', 0))
    if type(coordinate) is not int or coordinate not in (0, 1):
        raise ValueError('Static texture profile supports UV0 and UV1 only')
    return coordinate


def material_coordinates(source):
    pbr = source.get('pbrMetallicRoughness', {})
    infos = [pbr.get('baseColorTexture')]
    if 'KHR_materials_unlit' not in source.get('extensions', {}):
        infos += [pbr.get('metallicRoughnessTexture'), source.get('normalTexture')]
    return {coordinate_set(info) for info in infos if info is not None}


def texture_source(loaded, info, directory):
    """Extract original image bytes and sampling coordinates without shader nodes.

    The returned file is relative to directory. The transform maps already
    flipped USD UVs; rotation is in degrees and wrapping uses USD token names.
    """
    asset, binary = loaded
    extensions = info.get('extensions', {})
    if set(extensions) - {'KHR_texture_transform'}:
        raise ValueError('Unsupported static texture extension')
    transform = extensions.get('KHR_texture_transform', {})
    coordinate = coordinate_set(info)
    source = indexed(asset['textures'], info['index'], 'texture')
    image = indexed(asset['images'], source['source'], 'texture image')
    suffix = {'image/png': '.png', 'image/jpeg': '.jpg'}.get(image.get('mimeType'))
    if suffix is None or 'bufferView' not in image or 'uri' in image:
        raise ValueError('Static textures must be embedded PNG or JPEG')
    view = indexed(asset['bufferViews'], image['bufferView'], 'image buffer view')
    offset, length = view.get('byteOffset', 0), view['byteLength']
    if view.get('buffer', 0) != 0 or offset < 0 or length <= 0 or offset + length > len(binary):
        raise ValueError('Invalid embedded texture range')
    pixels = binary[offset:offset + length]
    name = hashlib.sha256(pixels).hexdigest() + suffix
    folder = directory / 'textures'
    folder.mkdir(exist_ok=True)
    destination = folder / name
    if destination.exists() and destination.read_bytes() != pixels:
        raise ValueError('Static texture identity collision')
    destination.write_bytes(pixels)
    sampler = indexed(asset.get('samplers', []), source['sampler'], 'sampler') if 'sampler' in source else {}
    if sampler.get('magFilter', 9729) != 9729 or sampler.get('minFilter', 9987) != 9987:
        raise ValueError('Static profile requires linear / trilinear source filtering')
    wraps = {10497: 'repeat', 33071: 'clamp', 33648: 'mirror'}
    sx, sy = transform.get('scale', [1, 1]); ox, oy = transform.get('offset', [0, 0])
    rotation = transform.get('rotation', 0)
    for component in [sx, sy, ox, oy, rotation]:
        scalar(component, 'texture transform')
    # F * (T R S) * F with F(u,v)=(u,1-v): preserve glTF's top-left convention.
    return {
        'file': './textures/' + name, 'texCoord': coordinate,
        'wrapS': wraps[sampler.get('wrapS', 10497)],
        'wrapT': wraps[sampler.get('wrapT', 10497)],
        'scale': (sx, sy), 'rotationDegrees': -math.degrees(rotation),
        'translation': (ox - math.sin(rotation) * sy, 1 - oy - math.cos(rotation) * sy),
    }


def package(stage_path):
    destination = stage_path.with_suffix('.usdz')
    if not UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(str(stage_path)), str(destination)):
        raise RuntimeError('USDZ packaging failed: ' + str(stage_path))
    if not Usd.Stage.Open(str(destination)):
        raise RuntimeError('Packaged USD cannot be reopened')
    return destination
