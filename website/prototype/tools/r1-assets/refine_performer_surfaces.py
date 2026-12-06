"""Author optical detail on reviewed hand UVs; never alter geometry or skin data.

Relief amplitudes below are artistic choices in metres, not measured skin data.
They affect only shading; the mechanical contact surface remains unchanged.
"""
import json
import struct
import tempfile
import zlib
from pathlib import Path

import bpy
import numpy as np
from mathutils import Matrix, Vector


def smoothstep(low, high, value):
    value = np.clip((value-low)/(high-low), 0., 1.)
    return value*value*(3.-2.*value)


def packed_image(name, values, color_space):
    """Write explicit PNG bytes so Blender and glTF receive the same color space."""
    values = np.clip(values, 0, 1)
    if color_space == "sRGB":
        values = np.where(values <= .0031308, values*12.92, 1.055*values**(1/2.4)-.055)
    pixels = np.rint(values[::-1]*255).astype(np.uint8)
    height, width, _ = pixels.shape
    def chunk(kind, data):
        return struct.pack(">I", len(data))+kind+data+struct.pack(">I", zlib.crc32(kind+data)&0xffffffff)
    scanlines = b"".join(b"\0"+row.tobytes() for row in pixels)
    raw = b"\x89PNG\r\n\x1a\n"+chunk(b"IHDR", struct.pack(">IIBBBBB", width, height, 8, 2, 0, 0, 0))
    raw += chunk(b"IDAT", zlib.compress(scanlines, 9))+chunk(b"IEND", b"")
    with tempfile.TemporaryDirectory(prefix="hp-hand-surface-") as temporary:
        path = Path(temporary)/"surface.png"
        path.write_bytes(raw)
        image = bpy.data.images.load(str(path), check_existing=False)
        image.name = name
        image.colorspace_settings.name = color_space
        image.pack()
    return image


def surface_material(name, color_image, finish_image, normal_image, uv_name, uv_mapping):
    material = bpy.data.materials.new(name)
    material.use_nodes = True
    material.diffuse_color = (1, 1, 1, 1)
    nodes = material.node_tree.nodes
    nodes.clear()
    shader = nodes.new("ShaderNodeBsdfPrincipled")
    output = nodes.new("ShaderNodeOutputMaterial")
    shader.inputs["Metallic"].default_value = 0
    shader.inputs["Specular IOR Level"].default_value = .27
    material.node_tree.links.new(shader.outputs["BSDF"], output.inputs["Surface"])
    uv = nodes.new("ShaderNodeUVMap"); uv.uv_map = uv_name
    coordinate_output = uv.outputs[0]
    uv_offset, uv_span = np.array(uv_mapping["uvOffset"]), np.array(uv_mapping["uvSpan"])
    if np.any(uv_offset != 0) or np.any(uv_span != 1):
        mapping = nodes.new("ShaderNodeMapping"); mapping.vector_type = "POINT"
        mapping.inputs["Scale"].default_value = (*list(1/uv_span), 1)
        mapping.inputs["Location"].default_value = (*list(-uv_offset/uv_span), 0)
        material.node_tree.links.new(coordinate_output, mapping.inputs["Vector"])
        coordinate_output = mapping.outputs["Vector"]
    color = nodes.new("ShaderNodeTexImage"); color.image = color_image; color.extension = "EXTEND"
    finish = nodes.new("ShaderNodeTexImage"); finish.image = finish_image; finish.extension = "EXTEND"
    normal = nodes.new("ShaderNodeTexImage"); normal.image = normal_image; normal.extension = "EXTEND"
    separate = nodes.new("ShaderNodeSeparateColor")
    normal_map = nodes.new("ShaderNodeNormalMap"); normal_map.space = "TANGENT"; normal_map.uv_map = uv_name
    normal_map.name = "Authored metric relief"
    for texture in (color, finish, normal):
        material.node_tree.links.new(coordinate_output, texture.inputs["Vector"])
    material.node_tree.links.new(color.outputs["Color"], shader.inputs["Base Color"])
    material.node_tree.links.new(finish.outputs["Color"], separate.inputs[0])
    material.node_tree.links.new(separate.outputs[1], shader.inputs["Roughness"])
    material.node_tree.links.new(normal.outputs["Color"], normal_map.inputs["Color"])
    material.node_tree.links.new(normal_map.outputs["Normal"], shader.inputs["Normal"])
    return material


def transformed(points, normals, transform):
    local = points @ transform[:3, :3].T+transform[:3, 3]
    direction = normals @ transform[:3, :3].T
    direction /= np.maximum(np.linalg.norm(direction, axis=1, keepdims=True), 1e-10)
    return local, direction


def nail_fields(points, normals, weights, frames):
    nail = np.zeros(len(points)); cuticle = nail.copy(); edge = nail.copy(); height = nail.copy(); counts = []
    for number, frame in enumerate(frames):
        local, normal = transformed(points, normals, frame["array"])
        cx, cy = frame["center"]
        x, y = local[:, 0]-cx, local[:, 1]-cy
        width, length = frame["halfWidth"], frame["halfLength"]
        corner = min(width, length)*.32
        plate_width = width*(.87+.13*smoothstep(-length, length, y))
        q = np.column_stack((np.abs(x)-plate_width+corner, np.abs(y)-length+corner))
        distance = np.linalg.norm(np.maximum(q, 0), axis=1)+np.minimum(np.max(q, axis=1), 0)-corner
        facing = smoothstep(.35, .75, normal[:, 2])*smoothstep(.55, .93, weights[:, number])
        mask = (1-smoothstep(-.00015, .00025, distance))*facing
        nail = np.maximum(nail, mask)
        rim = np.exp(-(distance/.00036)**2)*facing*(1-.7*smoothstep(length*.65, length, y))
        cuticle = np.maximum(cuticle, rim*.28)
        free_edge = mask*smoothstep(length-.00065, length-.00012, y)
        edge = np.maximum(edge, free_edge)
        arch = .00011*(1-.38*np.clip(x/width,-1,1)**2)*(1-.10*np.clip(y/length,-1,1)**2)
        height = np.maximum(height, arch*mask+.00003*rim)
        counts.append(int(np.count_nonzero(mask > .5)))
    return nail, cuticle, edge, height, counts


def skin_relief(points, normals, weights, context):
    """Sparse joint creases and broad tendon cues, all located on real rig axes."""
    local, normal = transformed(points, normals, context["palm"])
    dorsal = smoothstep(.25, .85, normal[:, 2])
    height = np.zeros(len(points)); creases = height.copy()
    for joint in context["joints"]:
        if joint["digit"] > 0 and joint["slot"] == 1:
            continue
        position, direction = transformed(points, normals, joint["array"])
        x, y = position[:, 0], position[:, 1]
        # MCP dorsal skin belongs mainly to the palm bone; deformation weights
        # are not a pigment boundary. The actual joint frame bounds this patch.
        influence = 1 if joint["slot"] == 1 and joint["digit"] > 0 else smoothstep(.10, .8, weights[:, 5+joint["digit"]])
        mask = smoothstep(.2, .82, direction[:, 2])*influence
        envelope = np.exp(-(x/(joint["width"]*.76))**4)*mask
        curve = .0009*(x/joint["width"])**2
        centers = (-.0016, .0003) if joint["slot"] < 3 else (-.0007, .0008)
        amplitude = (.000080, .000100, .000060)[joint["slot"]-1]
        spread = (.00050, .00042, .00035)[joint["slot"]-1]
        for index, center in enumerate(centers):
            offset = y-center-curve
            profile = np.exp(-(offset/spread)**2)*envelope*(1 if index == 0 else .65)
            height -= amplitude*profile
            height += amplitude*.18*np.exp(-((offset-.0006)/(spread*1.4))**2)*envelope
            creases = np.maximum(creases, profile)
    for knuckle in context["palmKnuckles"]:
        end = max(float(knuckle[1]), .035)
        t = np.clip((local[:, 1]-.012)/(end-.012), 0, 1)
        center = knuckle[0]*(.65+.35*t)
        width = .0022+.0012*(1-t)
        taper = smoothstep(.02, .22, t)*(1-smoothstep(.70, .98, t))
        height += .00018*np.exp(-((local[:, 0]-center)/width)**2)*taper*dorsal
    return height, creases


def relief_height(points, normals, weights, context):
    nail = nail_fields(points, normals, weights, context["nails"])[3]
    skin = skin_relief(points, normals, weights, context)[0]
    return skin+nail


def shade_surface(points, normals, weights, tangents, signs, context):
    local, palm_normal = transformed(points, normals, context["palm"])
    warm = smoothstep(0, .8, -palm_normal[:, 2])
    color = np.tile((.46, .245, .165), (len(points), 1))
    color += warm[:, None]*np.array((.045, .010, .004))
    warmth = np.zeros(len(points))
    for joint in context["joints"]:
        position, direction = transformed(points, normals, joint["array"])
        patch = np.exp(-.5*(position[:, 1]/.0075)**2-.5*(position[:, 0]/(joint["width"]*.9))**4)
        influence = 1 if joint["slot"] == 1 and joint["digit"] > 0 else smoothstep(.10, .75, weights[:, 5+joint["digit"]])
        patch *= influence*smoothstep(.05, .7, direction[:, 2])
        warmth = np.maximum(warmth, patch)
    distal = np.max(weights[:, :5], axis=1)
    color += warmth[:, None]*np.array((.060, -.012, -.012))
    color += distal[:, None]*np.array((.023, -.007, -.004))
    nail, cuticle, edge, nail_height, counts = nail_fields(points, normals, weights, context["nails"])
    skin_height, crease = skin_relief(points, normals, weights, context)
    # A small authored cavity tint keeps the sparse folds legible under broad fill.
    # It follows the same joint field as the relief, never a full-surface noise map.
    color *= 1-.11*crease[:, None]
    color = color*(1-cuticle[:, None])+np.array((.33, .145, .115))*cuticle[:, None]
    color = color*(1-nail[:, None])+np.array((.49, .275, .230))*nail[:, None]
    lunula = np.zeros(len(points))
    for number, frame in enumerate(context["nails"]):
        position, direction = transformed(points, normals, frame["array"])
        x = (position[:, 0]-frame["center"][0])/(frame["halfWidth"]*.68)
        y = (position[:, 1]-frame["center"][1]+frame["halfLength"]*.99)/.0018
        moon = (1-smoothstep(.75, 1.2, x*x+y*y))*smoothstep(.45,.85,direction[:,2])*smoothstep(.55,.93,weights[:,number])
        lunula = np.maximum(lunula, moon)
    lunula *= nail*.24
    color = color*(1-lunula[:,None])+np.array((.64,.47,.395))*lunula[:,None]
    color = color*(1-edge[:, None]*.75)+np.array((.66, .52, .435))*edge[:, None]*.75
    roughness = np.clip(.58-.28*nail+.035*crease+.055*warmth-.035*distal, .29, .70)
    normals = normals/np.maximum(np.linalg.norm(normals, axis=1, keepdims=True), 1e-10)
    tangent = tangents-normals*np.sum(normals*tangents, axis=1, keepdims=True)
    tangent /= np.maximum(np.linalg.norm(tangent, axis=1, keepdims=True), 1e-10)
    bitangent = np.cross(normals, tangent)*signs[:, None]
    step = .00005  # A physical 0.05 mm sampling step, independent of UV scale.
    dx = (relief_height(points+tangent*step, normals, weights, context)-relief_height(points-tangent*step, normals, weights, context))/(2*step)
    dy = (relief_height(points+bitangent*step, normals, weights, context)-relief_height(points-bitangent*step, normals, weights, context))/(2*step)
    slope = np.sqrt(dx*dx+dy*dy)
    limit = np.tan(np.radians(20))
    factor = np.minimum(1, limit/np.maximum(slope, 1e-10))
    encoded = np.column_stack((-dx*factor, -dy*factor, np.ones(len(points))))
    encoded /= np.linalg.norm(encoded, axis=1, keepdims=True)
    angles = np.degrees(np.arccos(np.clip(encoded[:, 2], -1, 1)))
    detail = {"authoredNotMeasured": True, "finiteDifferenceStepMm": step*1000,
              "jointCreaseAmplitudesMm": [.080, .100, .060], "tendonAmplitudeMm": .18,
              "pigmentZones": "Actual joint frames; MCP dorsal patches use geometry, not finger deformation weights. Warm knuckles, distal skin, palm, cuticle, nail bed and lunula",
              "nailArchAmplitudeMm": .11, "cuticleRimAmplitudeMm": .03,
              "heightRangeMm": [float((skin_height+nail_height).min()*1000), float((skin_height+nail_height).max()*1000)],
              "normalDeviationDegrees": {"p50":float(np.quantile(angles,.5)),"p95":float(np.quantile(angles,.95)),"max":float(angles.max())},
              "slopeClampedTexels": int((slope > limit).sum())}
    return np.clip(color, 0, 1), roughness, encoded*.5+.5, counts, detail


def bake_uv(hand, context, size=1024):
    mesh = hand.data
    if not mesh.uv_layers:
        raise RuntimeError("Reviewed CC0 hand is missing its original UV map")
    uv = mesh.uv_layers[0]
    uv_points = np.array([tuple(item.uv) for item in uv.data])
    if not np.isfinite(uv_points).all():
        raise RuntimeError("Source hand UV is nonfinite")
    # Same original-UV transform already used by assign_roughness_texture.
    uv_offset = np.minimum(np.floor(uv_points.min(axis=0)), 0) if np.all(uv_points.max(axis=0) <= 1) else np.floor(uv_points.min(axis=0))
    uv_span = np.maximum(1, np.ceil(uv_points.max(axis=0))-uv_offset)
    uv_mapping = {"uvOffset": uv_offset.tolist(), "uvSpan": uv_span.tolist(), "originalUVUnchanged": True}
    mesh.calc_loop_triangles()
    vertices = np.array([tuple(vertex.co) for vertex in mesh.vertices])
    normals = np.array([tuple(vertex.normal) for vertex in mesh.vertices])
    influences = np.zeros((len(vertices), 10))
    for number, frame in enumerate(context["nails"]):
        for vertex in mesh.vertices:
            influences[vertex.index, number] = sum(g.weight for g in vertex.groups if g.group == frame["group"])
            influences[vertex.index, 5+number] = sum(g.weight for g in vertex.groups if g.group in frame["digitGroups"])
    position_map = np.zeros((size, size, 3), dtype=np.float32)
    normal_map = np.zeros_like(position_map)
    tangent_map = np.zeros((size, size, 4), dtype=np.float32)
    weight_map = np.zeros((size, size, 10), dtype=np.float32)
    valid = np.zeros((size, size), dtype=bool)
    overlap = 0
    for triangle in mesh.loop_triangles:
        tex = (np.array([tuple(uv.data[index].uv) for index in triangle.loops])-uv_offset)/uv_span*size-.5
        minimum = np.maximum(np.ceil(tex.min(axis=0)).astype(int), 0)
        maximum = np.minimum(np.floor(tex.max(axis=0)).astype(int), size-1)
        if np.any(maximum < minimum):
            continue
        xx, yy = np.meshgrid(np.arange(minimum[0], maximum[0]+1), np.arange(minimum[1], maximum[1]+1))
        q = np.stack((xx.ravel(), yy.ravel()), axis=1)
        a, b, c = tex
        denominator = (b[1]-c[1])*(a[0]-c[0])+(c[0]-b[0])*(a[1]-c[1])
        if abs(denominator) < 1e-10:
            continue
        wa = ((b[1]-c[1])*(q[:, 0]-c[0])+(c[0]-b[0])*(q[:, 1]-c[1]))/denominator
        wb = ((c[1]-a[1])*(q[:, 0]-c[0])+(a[0]-c[0])*(q[:, 1]-c[1]))/denominator
        bary = np.stack((wa, wb, 1-wa-wb), axis=1)
        inside = np.min(bary, axis=1) >= -1e-7
        if not np.any(inside):
            continue
        q = q[inside]; bary = bary[inside]
        x, y = q[:, 0], q[:, 1]
        indices = list(triangle.vertices)
        positions = bary @ vertices[indices]
        occupied = valid[y, x]
        overlap += int(np.count_nonzero(occupied & (np.linalg.norm(position_map[y, x]-positions, axis=1) > .001)))
        position_map[y, x] = positions
        normal_map[y, x] = bary @ normals[indices]
        weight_map[y, x] = bary @ influences[indices]
        edge1, edge2 = vertices[indices[1]]-vertices[indices[0]], vertices[indices[2]]-vertices[indices[0]]
        du1, du2 = (b-a)/size, (c-a)/size
        determinant = du1[0]*du2[1]-du2[0]*du1[1]
        tangent = (edge1*du2[1]-edge2*du1[1])/determinant
        bitangent = (edge2*du1[0]-edge1*du2[0])/determinant
        tangent_map[y, x, :3] = tangent
        tangent_map[y, x, 3] = np.where(np.sum(np.cross(normal_map[y,x],tangent)*bitangent,axis=1)<0,-1,1)
        valid[y, x] = True
    if overlap:
        raise RuntimeError("Original hand UV has conflicting surfaces at " + str(overlap) + " texels")
    if not valid.any():
        raise RuntimeError("Original hand UV has no rasterizable surface: "+hand.name)
    color = np.empty((size, size, 3), dtype=np.float32); color[:] = (.52, .285, .185)
    roughness = np.full((size, size), .62, dtype=np.float32)
    optical_normal = np.empty_like(color); optical_normal[:] = (.5,.5,1)
    shaded, finish, encoded, counts, detail = shade_surface(position_map[valid], normal_map[valid], weight_map[valid],
        tangent_map[valid,:3], tangent_map[valid,3], context)
    color[valid] = shaded; roughness[valid] = finish; optical_normal[valid] = encoded
    packed = np.dstack((color, roughness, optical_normal))
    filled = valid.copy()
    for _ in range(8):
        total = np.zeros_like(packed); count = np.zeros_like(filled, dtype=np.uint8)
        for target, source in [((slice(1,None),slice(None)),(slice(None,-1),slice(None))),
                               ((slice(None,-1),slice(None)),(slice(1,None),slice(None))),
                               ((slice(None),slice(1,None)),(slice(None),slice(None,-1))),
                               ((slice(None),slice(None,-1)),(slice(None),slice(1,None)))]:
            total[target] += packed[source]*filled[source][..., None]
            count[target] += filled[source]
        added = ~filled & (count > 0)
        packed[added] = total[added]/count[added, None]
        filled |= added
    orm = np.ones((size, size, 3)); orm[:, :, 1] = packed[:, :, 3]; orm[:, :, 2] = 0
    return packed[:, :, :3], orm, packed[:,:,4:7], uv.name, counts, int(valid.sum()), detail, uv_mapping


def assign_roughness_texture(obj, material, values, name, size=1024, cloth_relief=False):
    """Bake finish zones, optionally a restrained metric weave, on the original UV."""
    mesh = obj.data
    if not mesh.uv_layers:
        raise RuntimeError("Optical finish requires the source mesh's original UV")
    uv = mesh.uv_layers[0]; mesh.calc_loop_triangles()
    uv_points=np.array([tuple(item.uv) for item in uv.data])
    uv_offset=np.minimum(np.floor(uv_points.min(axis=0)),0) if np.all(uv_points.max(axis=0)<=1) else np.floor(uv_points.min(axis=0))
    uv_span=np.maximum(1,np.ceil(uv_points.max(axis=0))-uv_offset)
    values = np.asarray(values)
    finish = np.full((size,size), .68, dtype=np.float32)
    optical_normal = np.full((size,size,3), (.5,.5,1), dtype=np.float32) if cloth_relief else None
    points = np.array([tuple(v.co) for v in mesh.vertices]) if cloth_relief else None
    normals = np.array([tuple(v.normal) for v in mesh.vertices]) if cloth_relief else None
    valid = np.zeros((size,size), dtype=bool)
    conflicts = 0
    for triangle in mesh.loop_triangles:
        tex = (np.array([tuple(uv.data[i].uv) for i in triangle.loops])-uv_offset)/uv_span*size-.5
        low = np.maximum(np.ceil(tex.min(axis=0)).astype(int),0)
        high = np.minimum(np.floor(tex.max(axis=0)).astype(int),size-1)
        if np.any(high<low):
            continue
        xx,yy = np.meshgrid(np.arange(low[0],high[0]+1),np.arange(low[1],high[1]+1))
        q=np.stack((xx.ravel(),yy.ravel()),axis=1); a,b,c=tex
        denominator=(b[1]-c[1])*(a[0]-c[0])+(c[0]-b[0])*(a[1]-c[1])
        if abs(denominator)<1e-10:
            continue
        wa=((b[1]-c[1])*(q[:,0]-c[0])+(c[0]-b[0])*(q[:,1]-c[1]))/denominator
        wb=((c[1]-a[1])*(q[:,0]-c[0])+(a[0]-c[0])*(q[:,1]-c[1]))/denominator
        bary=np.stack((wa,wb,1-wa-wb),axis=1);inside=np.min(bary,axis=1)>=-1e-7
        q=q[inside];bary=bary[inside]
        if not len(q):
            continue
        x,y=q[:,0],q[:,1];shaded=bary@values[list(triangle.vertices)]
        conflicts+=int(np.count_nonzero(valid[y,x]&(np.abs(finish[y,x]-shaded)>.02)))
        finish[y,x]=shaded;valid[y,x]=True
        if cloth_relief:
            ids=list(triangle.vertices); position=bary@points[ids]; normal=bary@normals[ids]
            normal/=np.maximum(np.linalg.norm(normal,axis=1,keepdims=True),1e-10)
            edge1,edge2=points[ids[1]]-points[ids[0]],points[ids[2]]-points[ids[0]]
            du1,du2=(b-a)/size,(c-a)/size;det=du1[0]*du2[1]-du2[0]*du1[1]
            tangent=(edge1*du2[1]-edge2*du1[1])/det
            bitangent=(edge2*du1[0]-edge1*du2[0])/det
            sign=np.where(np.sum(np.cross(normal,tangent)*bitangent,axis=1)<0,-1,1)
            tangent=tangent-normal*np.sum(normal*tangent,axis=1,keepdims=True)
            tangent/=np.maximum(np.linalg.norm(tangent,axis=1,keepdims=True),1e-10)
            bitangent=np.cross(normal,tangent)*sign[:,None]
            frequency=2*np.pi/.00095
            a_wave=frequency*(position[:,0]+position[:,2]);b_wave=frequency*(position[:,1]+position[:,2])
            # Six microns is an authored shading amplitude, not displaced cloth.
            gradient=.000003*frequency*np.column_stack((np.cos(a_wave),np.cos(b_wave),np.cos(a_wave)+np.cos(b_wave)))
            encoded=np.column_stack((-np.sum(gradient*tangent,axis=1),-np.sum(gradient*bitangent,axis=1),np.ones(len(q))))
            encoded/=np.linalg.norm(encoded,axis=1,keepdims=True)
            optical_normal[y,x]=encoded*.5+.5
            finish[y,x]+= .012*np.sin(a_wave)*np.sin(b_wave)
    if conflicts:
        raise RuntimeError("Original UV contains conflicting roughness zones: "+str(conflicts))
    if not valid.any():
        raise RuntimeError("Original UV has no rasterizable surface: "+obj.name)
    filled=valid.copy()
    for _ in range(8):
        total=np.zeros_like(finish);count=np.zeros_like(valid,dtype=np.uint8)
        normal_total=np.zeros_like(optical_normal) if cloth_relief else None
        for target,source in [((slice(1,None),slice(None)),(slice(None,-1),slice(None))),
                              ((slice(None,-1),slice(None)),(slice(1,None),slice(None))),
                              ((slice(None),slice(1,None)),(slice(None),slice(None,-1))),
                              ((slice(None),slice(None,-1)),(slice(None),slice(1,None)))]:
            total[target]+=finish[source]*filled[source];count[target]+=filled[source]
            if cloth_relief:normal_total[target]+=optical_normal[source]*filled[source][...,None]
        added=~filled&(count>0);finish[added]=total[added]/count[added]
        if cloth_relief:optical_normal[added]=normal_total[added]/count[added,None]
        filled|=added
    image=packed_image(name,np.stack((np.ones_like(finish),finish,np.zeros_like(finish)),axis=2),"Non-Color")
    nodes=material.node_tree.nodes; shader=next(n for n in nodes if n.type=="BSDF_PRINCIPLED")
    coordinate=nodes.new("ShaderNodeUVMap");coordinate.uv_map=uv.name
    coordinate_output=coordinate.outputs[0]
    if np.any(uv_offset!=0) or np.any(uv_span!=1):
        mapping=nodes.new("ShaderNodeMapping");mapping.vector_type="POINT"
        mapping.inputs["Scale"].default_value=(*list(1/uv_span),1)
        mapping.inputs["Location"].default_value=(*list(-uv_offset/uv_span),0)
        material.node_tree.links.new(coordinate_output,mapping.inputs["Vector"])
        coordinate_output=mapping.outputs["Vector"]
    texture=nodes.new("ShaderNodeTexImage");texture.image=image;texture.extension="EXTEND"
    separate=nodes.new("ShaderNodeSeparateColor")
    material.node_tree.links.new(coordinate_output,texture.inputs["Vector"])
    material.node_tree.links.new(texture.outputs["Color"],separate.inputs[0])
    material.node_tree.links.new(separate.outputs[1],shader.inputs["Roughness"])
    if cloth_relief:
        normal_image=packed_image(name+" woven normal",optical_normal,"Non-Color")
        texture_normal=nodes.new("ShaderNodeTexImage");texture_normal.image=normal_image;texture_normal.extension="EXTEND"
        normal_map=nodes.new("ShaderNodeNormalMap");normal_map.space="TANGENT";normal_map.uv_map=uv.name
        material.node_tree.links.new(coordinate_output,texture_normal.inputs["Vector"])
        material.node_tree.links.new(texture_normal.outputs["Color"],normal_map.inputs["Color"])
        material.node_tree.links.new(normal_map.outputs["Normal"],shader.inputs["Normal"])
    return {"clothRelief": {"pitchMm":.95,"amplitudeMm":.006,"authoredNotMeasured":True} if cloth_relief else None,
            "textureSize":[size,size],"uvMap":uv.name,"uvOffset":uv_offset.tolist(),"uvSpan":uv_span.tolist(),"conflictingTexels":conflicts,
            "roughnessRange":[float(finish[valid].min()),float(finish[valid].max())],"authoredNotMeasured":True}


def refine_face_and_cloth(rig):
    """A final optical pass; all positions, weights, UVs and morphs are retained."""
    body = bpy.data.objects["Performer_Skin"]
    evidence = json.loads(bpy.data.objects["Performer_Eye_l"]["rotationPivotEvidence"])
    head = Matrix(evidence["sourceToBlenderMatrix"]) @ Matrix(evidence["sourceToCanonicalBodyMatrix"]).inverted()
    points = np.array([tuple(head.inverted() @ v.co) for v in body.data.vertices])
    x,y,z = points.T
    landmarks = json.loads(body["lipLandmarks"]); profiles = np.array(landmarks["profiles"])
    slit,lower,upper = (np.interp(x,profiles[:,0],profiles[:,slot]) for slot in (1,2,3))
    frontal = smoothstep(.112,.125,y)
    width = (1-smoothstep(.018,.027,np.abs(x)))*frontal
    upper_lip = np.exp(-.5*((z-upper)/.00225)**2)*width
    lower_lip = np.exp(-.5*((z-lower)/.0028)**2)*width
    def gaussian(cx,cy,cz,sx,sy,sz):
        return np.exp(-.5*((x-cx)/sx)**2-.5*((y-cy)/sy)**2-.5*((z-cz)/sz)**2)
    cheeks = gaussian(-.046,.105,1.665,.024,.04,.022)+gaussian(.046,.105,1.665,.024,.04,.022)
    ears = gaussian(-.079,.019,1.671,.016,.04,.038)+gaussian(.079,.019,1.671,.016,.04,.038)
    centers=[head.inverted() @ rig.data.bones["eye_"+side].head_local for side in ("l","r")]
    eyes=sum(gaussian(p.x,p.y+.012,p.z,.022,.024,.010) for p in centers)
    nose=np.array(landmarks["nose"])
    nose_patch=gaussian(*nose,.016,.024,.016)
    forehead=gaussian(0,.099,1.740,.040,.045,.030)
    layer=body.data.color_attributes["Tint"]
    colors=np.array([item.color[:3] for item in layer.data])
    colors+=cheeks[:,None]*np.array((.015,-.006,-.003))+ears[:,None]*np.array((.020,-.006,-.003))
    colors-=upper_lip[:,None]*np.array((.025,.016,.010))+lower_lip[:,None]*np.array((.010,.014,.010))
    colors-=eyes[:,None]*np.array((.010,.007,.002))
    for item,color in zip(layer.data,colors):item.color=(*np.clip(color,0,1),1)
    finish=np.clip(.69-.09*nose_patch-.055*forehead-.17*np.maximum(upper_lip,lower_lip)-.02*eyes,.46,.72)
    face=assign_roughness_texture(body,body.data.materials[0],finish,"Final facial finish")
    face["visibleLipVertices"]=int(np.count_nonzero(np.maximum(upper_lip,lower_lip)>.1))
    face["source"]="Existing actual frontal lip intersections and exact source eye coordinates"
    cloth={}
    for name in ("Performer_Sweater","Performer_Trousers","Performer_Collar","Performer_Cuff_l","Performer_Cuff_r"):
        obj=bpy.data.objects[name]
        material=obj.data.materials[0].copy();material.name="Matte woven "+name
        obj.data.materials[0]=material
        shader=next(n for n in material.node_tree.nodes if n.type=="BSDF_PRINCIPLED")
        shader.inputs["Specular IOR Level"].default_value=.18
        shader.inputs["Roughness"].default_value=.93
        if obj.data.uv_layers:
            cloth[name]=assign_roughness_texture(obj,material,np.full(len(obj.data.vertices),.93),
                "Subtle weave "+name,cloth_relief=True)
        else:
            # The sewn trim already has actual rib geometry; do not add UVs merely for texture.
            cloth[name]={"constantRoughness":.93,"specularIORLevel":.18,"normal":"Existing geometric ribbing; no source UV"}
    return {"face":face,"cloth":cloth,"mechanicalEdits":False}


def refine_hands(rig, hands):
    report = {}
    fingers = ("thumb", "index", "middle", "ring", "little")
    for side, hand in hands.items():
        if hand.get("anatomicalSourceFrame") not in ("right-ry180-rx90-left-mirror-x", "whole-body-source-original-nails-dorsal-right-left-mirror-x"):
            raise RuntimeError("Hand optics require the corrected raw-source anatomy: "+side)
        frames, joints = [], []
        to_hand = hand.matrix_world.inverted() @ rig.matrix_world
        for digit, finger in enumerate(fingers):
            groups = {hand.vertex_groups[finger+"_"+str(slot)+"_"+side].index for slot in (1,2,3)}
            for slot in (1,2,3):
                name = finger+"_"+str(slot)+"_"+side
                bone = rig.data.bones[name]
                transform = bone.matrix_local.inverted() @ rig.matrix_world.inverted() @ hand.matrix_world
                rotation = transform.to_3x3(); samples = []
                for vertex in hand.data.vertices:
                    weight = sum(g.weight for g in vertex.groups if g.group in groups)
                    local = transform @ vertex.co; normal = (rotation @ vertex.normal).normalized()
                    accepted = weight > .5 or (slot == 1 and digit > 0 and abs(local.x) < .012)
                    if accepted and normal.z > .3 and abs(local.y) < .008:
                        samples.append(abs(local.x))
                width = max(.004, min(.010, float(np.percentile(samples,85)))) if samples else .006
                joints.append({"array":np.array(transform),"digit":digit,"slot":slot,"width":width})
            name = finger+"_3_"+side
            bone = rig.data.bones[name]
            transform = bone.matrix_local.inverted() @ rig.matrix_world.inverted() @ hand.matrix_world
            rotation = transform.to_3x3(); group = hand.vertex_groups[name]
            samples = []
            for vertex in hand.data.vertices:
                weight = sum(g.weight for g in vertex.groups if g.group == group.index)
                local = transform @ vertex.co; normal = (rotation @ vertex.normal).normalized()
                if weight > .95 and normal.z > .45 and local.y > 0:
                    samples.append(tuple(local))
            if len(samples) < 8:
                raise RuntimeError("Insufficient actual dorsal surface for "+name)
            samples = np.asarray(samples)
            low, high = np.percentile(samples[:, 1], [10, 94])
            center_y = low+(high-low)*.55
            half_length = (high-low)*.43
            middle = samples[np.abs(samples[:, 1]-center_y) < half_length]
            center_x = float(np.median(middle[:, 0]))
            half_width = float(np.percentile(np.abs(middle[:, 0]-center_x), 88))*.73
            frames.append({"name": name, "array": np.array(transform), "group": group.index,"digitGroups":groups,
                           "center": (center_x, float(center_y)), "halfWidth": max(.0032, min(.0070, half_width)),
                           "halfLength": float(half_length),
                           "dorsalSurfaceSamples":len(samples),
                           "dorsalAxisBlender":list((rig.matrix_world.to_3x3() @ bone.matrix_local.to_3x3() @ Vector((0,0,1))).normalized())})
        palm = rig.data.bones["hand_"+side].matrix_local.inverted() @ rig.matrix_world.inverted() @ hand.matrix_world
        knuckles = np.array([tuple(to_hand @ rig.data.bones[finger+"_1_"+side].head_local) for finger in fingers[1:]])
        context = {"nails":frames,"joints":joints,"palm":np.array(palm),"knuckles":knuckles,
                   "palmKnuckles":np.array([tuple(palm @ Vector(point)) for point in knuckles])}
        color, finish, normal, uv_name, counts, texels, detail, uv_mapping = bake_uv(hand, context)
        color_image = packed_image("Authored hand color "+side, color, "sRGB")
        finish_image = packed_image("Authored hand finish "+side, finish, "Non-Color")
        normal_image = packed_image("Authored hand relief "+side, normal, "Non-Color")
        tint = hand.data.color_attributes.get("Tint")
        if tint:
            hand.data.color_attributes.remove(tint)
        optical_uv = hand.data.uv_layers.get("HandSurfaceOptics")
        if optical_uv:
            hand.data.uv_layers.remove(optical_uv)
        for index in range(len(hand.data.materials)):
            hand.data.materials[index] = surface_material("Hand surface "+side+" partition "+str(index), color_image, finish_image, normal_image, uv_name, uv_mapping)
        report[side] = {"anatomicalSourceFrame":hand["anatomicalSourceFrame"],
                        "textureSize": [1024,1024], "surfaceTexels":texels,"uvMap":uv_name,"uvMapping":uv_mapping,"relief":detail,
                        "nails":[{key:value for key,value in frame.items() if key not in ("array","group","digitGroups")} |
                                 {"nailTexels":count} for frame,count in zip(frames,counts)]}
        hand["opticalDetail"] = "Authored original-UV nail, joint and tendon PBR shading; unchanged mechanical surface"
    return report
