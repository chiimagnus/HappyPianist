"""Rain skin atlas treatment in seated Blender world coordinates, in metres.

The donor base color carries identity (lips, freckles and skin details), so the
finish re-tones rather than paints over it. Regions follow the mesh, not the camera.
"""
import numpy as np

# Linear-light donor response (scale, lift), or a new pigment palette (scale=None).
FINISHES = {
    "warm-neutral": ((.99, .98, .97), (.080, .058, .052), .665, .14, 1.0),
    "soft-matte": ((.79, .82, .82), (.047, .028, .022), .64, .16, .66),
    "ivory-warm": (None, (.84, .71, .49), .665, .14, .69),
}


def gaussian(value, center, sigma):
    return np.exp(-0.5 * ((value-center)/sigma)**2)


def skin_finish(points, color, finish, *, head):
    """Return new linear albedo, perceptual roughness, and atlas witness masks."""
    scale, pigment, base, spread, warmth = FINISHES[finish]
    x, depth, height = points.T
    side = np.abs(x)
    # Smooth in world space so that lips, neck and UV seams do not gain painted
    # borders. Keep the source freckles and pores; no synthetic repeating grain.
    soft = np.sin(47*x+41*depth-29*height)*np.sin(38*x-27*depth+61*height)
    front = np.clip((depth+.538)/.088, 0, 1)
    if head:
        t_zone = np.maximum(gaussian(side, 0, .020)*gaussian(height, 1.126, .050),
                            .80*gaussian(side, 0, .053)*gaussian(height, 1.198, .028))*front
        cheek = gaussian(side, .068, .022)*gaussian(height, 1.112, .022)*front
        ears = gaussian(side, .095, .019)*gaussian(height, 1.120, .038)*(1-.88*front)
        nose = gaussian(side, 0, .019)*gaussian(height, 1.098, .018)*front
        lips = gaussian(side, 0, .023)*gaussian(height, 1.064, .009)*front
        pink = np.maximum.reduce((.55*cheek, .78*ears, .36*nose))
        # Preserve most of the donor lip color and avoid broad painted cheeks.
        preserve = .56*lips
        roughness = base + spread*(.63*cheek + .35*ears - .66*t_zone - .33*lips)
        masks = {"face": (front>.50)&(height>1.029), "ear": ears>.45,
                 "forehead": t_zone>.48, "cheek": cheek>.48}
    else:
        # Head and body share a base pigment response. The hands gain a small
        # local color/roughness change only forward of the wrists, not on clothes.
        hands = np.clip((depth+.294)/.155, 0, 1)*np.clip((height-.671)/.060, 0, 1)
        neck = (height>.912)&(np.abs(x)<.107)
        pink = .33*hands
        preserve = 0.
        roughness = base + spread*(.22 + .24*hands - .25*neck)
        masks = {"neck": neck, "leftHand": (hands>.55)&(x>0),
                 "rightHand": (hands>.55)&(x<0)}
    pigment = np.asarray(pigment, dtype=np.float32)
    if scale is None:
        # The donor skin has a dark warm-brown base texture. Regrade its
        # relative detail around a new ivory palette, rather than add a tint.
        luminance = color @ np.array([.2126, .7152, .0722], dtype=np.float32)
        shade = np.clip((luminance/.155)**.69, 0, 1.12)
        mix = shade[:, None]*pigment + .10*(color-luminance[:, None])
        if head:
            # A warm undertone concentrated under the cheeks and ear rims,
            # plus a clearly separate, subdued lip tint over the donor detail.
            mix += pink[:, None]*np.array([.027, -.080, -.042], dtype=np.float32)
            lip_tint = shade[:, None]*np.array([.69, .46, .40], dtype=np.float32)
            mix += (.77*lips**.77)[:, None]*(lip_tint-mix)
        else:
            # The rows run along the seated right/left PIP joints, and stay off
            # the wrists. Near the tips, retain the donor nail undertone.
            knuckles = hands*gaussian(depth, -.098, .012)*gaussian(height, .786, .014)
            tips = hands*gaussian(depth, -.048, .021)*gaussian(height, .777, .014)
            nail = np.clip((color[:,2]-.53*color[:,1])/.045, 0, 1)*tips
            mix += knuckles[:, None]*np.array([-.042, -.074, -.041], dtype=np.float32)
            mix += nail[:, None]*np.array([.018, -.065, -.029], dtype=np.float32)
    else:
        mix = color*np.asarray(scale, dtype=np.float32) + pigment
    mix += warmth*pink[:, None]*np.array([.035, -.010, -.018], dtype=np.float32)
    mix *= (1 + .009*soft)[:, None]
    mix = mix + (color-mix)*np.asarray(preserve)[..., None]
    return np.clip(mix, 0, 1), np.clip(roughness+.010*soft, .40, .82), masks


def bake_skin_finish(obj, image, bake_uv, finish, out, *, bpy):
    """Bake a temporary world-position image, then convert to two native atlases."""
    w, h = image.size
    position = bpy.data.images.new(obj.name+"-position-bake", width=w, height=h,
                                   alpha=False, float_buffer=True)
    position.colorspace_settings.name = "Non-Color"
    for material in obj.data.materials:
        tree = material.node_tree
        nodes = tree.nodes
        output = next(n for n in nodes if n.type == "OUTPUT_MATERIAL" and n.is_active_output)
        emission = output.inputs["Surface"].links[0].from_node
        source = nodes.new("ShaderNodeNewGeometry")
        bias = nodes.new("ShaderNodeVectorMath")
        bias.operation = "ADD"
        bias.inputs[1].default_value = (2, 2, 2)
        tree.links.new(source.outputs["Position"], bias.inputs[0])
        tree.links.new(bias.outputs["Vector"], emission.inputs["Color"])
        target = next(n for n in nodes if n.type == "TEX_IMAGE" and n.image == image)
        target.image = position
        nodes.active = target
    bpy.ops.object.bake(type="EMIT", uv_layer=bake_uv.name)
    rgba = np.empty((h*w, 4), dtype=np.float32)
    position.pixels.foreach_get(rgba.ravel())
    valid = np.min(rgba[:, :3], axis=1) > .25
    points = rgba[valid, :3]-2
    bpy.data.images.remove(position)
    assert len(points) > h*w//9, (obj.name, "empty skin atlas")
    image.pixels.foreach_get(rgba.ravel())
    original = rgba[valid, :3]
    result, values, masks = skin_finish(points, original, finish, head=obj.name == "Rain-head")
    delta = np.abs(result-original)
    rgba[valid, :3] = result
    image.pixels.foreach_set(rgba.ravel())
    image.update()
    # Roughness contains broad anatomical gradients; one quarter as many
    # texels as the albedo preserves the finish and avoids extra full atlases.
    full = np.full((h*w,), np.median(values), dtype=np.float32)
    full[valid] = values
    downsampled = full.reshape(h//2, 2, w//2, 2).mean(axis=(1, 3))
    rough = bpy.data.images.new(obj.name+"-roughness", width=w//2, height=h//2, alpha=False)
    rough.colorspace_settings.name = "Non-Color"
    rgba_rough = np.ones((h//2, w//2, 4), dtype=np.float32)
    rgba_rough[:, :, :3] = downsampled[:, :, None]
    rough.pixels.foreach_set(rgba_rough.ravel())
    rough.filepath_raw = str(out / (rough.name+".png"))
    rough.file_format = "PNG"
    rough.save()
    witnesses = {}
    for label, mask in masks.items():
        assert np.count_nonzero(mask) > 40, (obj.name, label, "no mapped skin")
        witnesses[label] = {"texels": int(np.count_nonzero(mask)),
                            "meanLinearRGBDelta": round(float(np.mean(delta[mask])), 5),
                            "medianRoughness": round(float(np.median(values[mask])), 4)}
    return rough, witnesses


def verify_skin_bindings(meshes, usd_shade):
    """Require that both baked channels survive USDZ export with correct transfer."""
    bindings = {}
    for part in ("head", "body"):
        mesh, = [p for p in meshes if p.GetName() == "GEO_rain_"+part+"_001"]
        material, _ = usd_shade.MaterialBindingAPI(mesh).ComputeBoundMaterial()
        surface, _, _ = material.ComputeSurfaceSource()
        assert surface.GetIdAttr().Get() == "UsdPreviewSurface", (part, material.GetPath())
        channels = {}
        for field, kind, transfer in (("diffuseColor", "base", "sRGB"), ("roughness", "roughness", "raw")):
            source, = surface.GetInput(field).GetConnectedSources()[0]
            texture = usd_shade.Shader(source.source.GetPrim())
            file = texture.GetInput("file").Get()
            assert texture.GetIdAttr().Get() == "UsdUVTexture"
            assert file.path.endswith(f"/Rain-{part}-{kind}.png") and file.resolvedPath, (part,field,file)
            assert texture.GetInput("sourceColorSpace").Get() == transfer, (part,field)
            channels[field] = {"texture": file.path, "colorSpace": transfer}
        bindings[part] = channels
    return bindings
