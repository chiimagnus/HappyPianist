"""Adapt the CC0 Baby Grand Piano to HappyPianist's calibrated action geometry.

The editable BlendSwap original is immutable. The keyboard/pedal/seat datum is
owned by piano-geometry.json, not by the donor's uncalibrated rest geometry.
The generated strings complete the donor's incomplete mechanism; this is an
adapted instrument, not a measured manufacturer replica.
"""
from __future__ import annotations
import argparse
import collections
import hashlib
import json
import math
from pathlib import Path
import re
import sys

import bpy
import numpy as np
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ROOT = Path(__file__).resolve().parents[3]
SOURCE = ROOT / 'Tools/RecitalAssets/sources/baby-grand.blend'
GEOMETRY = ROOT / 'Resources/Recital/Models/piano-geometry.json'
SOURCE_SHA = '779adaf320dc4b0f3182d4bb110ca8dd14c9d9fe16d989cd36cf3449b695eb42'


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def bl(point):
    x, y, z = point
    return np.array((x, -z, y), dtype=float)


def bounds(vertices):
    return vertices.min(axis=0), vertices.max(axis=0)


def fit(vertices, lo, hi):
    a, b = bounds(vertices)
    return (vertices-a)/(b-a)*(np.asarray(hi)-lo)+lo


def snapshot(obj, depsgraph):
    evaluated = obj.evaluated_get(depsgraph)
    mesh = evaluated.to_mesh()
    try:
        return (np.asarray([tuple(evaluated.matrix_world @ v.co) for v in mesh.vertices]),
                [tuple(p.vertices) for p in mesh.polygons],
                [tuple(e.vertices) for e in mesh.edges], [p.use_smooth for p in mesh.polygons])
    finally:
        evaluated.to_mesh_clear()


def components(data):
    vertices, faces, edges, smooth = data
    parents = list(range(len(vertices)))
    def root(i):
        while parents[i] != i:
            parents[i] = parents[parents[i]]
            i = parents[i]
        return i
    for a, b in edges:
        parents[root(a)] = root(b)
    groups = collections.defaultdict(list)
    for i, face in enumerate(faces):
        groups[root(face[0])].append(i)
    result = []
    for indices in groups.values():
        used = sorted({i for j in indices for i in faces[j]})
        remap = {k: i for i, k in enumerate(used)}
        result.append((vertices[used], [tuple(remap[i] for i in faces[j]) for j in indices],
                       [smooth[j] for j in indices]))
    return sorted(result, key=lambda p: p[0][:,0].mean())


def calibrated_keys(source, geometry):
    white = components(source['White Keys']); black = components(source['Black Keys'])
    if (len(white), len(black)) != (52, 36):
        raise ValueError('Expected the actual 52 white and 36 black key meshes')
    white, black = iter(white), iter(black)
    notes = {key['midi']: key for key in geometry['keys']}
    result = {}
    for key in geometry['keys']:
        midi, x, width = key['midi'], key['x'], key['width']
        v, faces, smooth = next(black if key['black'] else white)
        a, b = bounds(v)
        lo = np.array([x-width/2, -key['front'], key['visibleBounds']['min'][1]])
        hi = np.array([x+width/2, .004, key['top']])
        if key['black']:
            v = fit(v, lo, hi)
        else:
            # Preserve the donor cap and its rounded edges. Retarget the two
            # rear notch edges independently; scaling the entire cap collides.
            rear = v[v[:,1] > b[1]-.02]
            anchors = [(a[0], lo[0])]
            lower, upper = notes.get(midi-1), notes.get(midi+1)
            if lower and lower['black']:
                anchors.append((rear[:,0].min(), lower['x']+lower['width']/2+.00085))
            if upper and upper['black']:
                anchors.append((rear[:,0].max(), upper['x']-upper['width']/2-.00085))
            anchors.append((b[0], hi[0]))
            if not all(p[0] < q[0] and p[1] < q[1] for p,q in zip(anchors,anchors[1:])):
                raise ValueError(f'Invalid donor notch: {midi}')
            v[:,0] = np.interp(v[:,0], [p[0] for p in anchors], [p[1] for p in anchors])
            v[:,1] = np.interp(v[:,1], [a[1], a[1]+.345*(b[1]-a[1]), b[1]], [-.15,-.094,.004])
            v[:,2] = (v[:,2]-a[2])/(b[2]-a[2])*(hi[2]-lo[2])+lo[2]
        result[midi] = (v,faces,smooth)
    return result


def tree(v, faces):
    return BVHTree.FromPolygons([Vector(p) for p in v], faces, all_triangles=False)


def rotated(v, pivot, angle):
    c, s = math.cos(angle), math.sin(angle)
    return (v-pivot) @ np.array([[1,0,0],[0,c,-s],[0,s,c]]).T+pivot


def check_keys(keys, geometry):
    depths = np.linspace(0,1,7)
    trees = {}; error = 0.; count = 0
    for k in geometry['keys']:
        midi = k['midi']; v,f,_ = keys[midi]; pivot = bl(k['pivot']); contact = bl(k['contactRest'])
        samples = []
        for depth in depths:
            angle = k['maxAngle']*depth
            sample = tree(rotated(v,pivot,angle),f)
            p = rotated(contact,pivot,angle)
            hit = sample.ray_cast(Vector(p)+Vector((0,0,.03)),Vector((0,0,-1)),.06)[0]
            if hit is None: raise ValueError(f'Missing contact: {midi}/{depth}')
            error = max(error,abs(hit.z-p[2])); samples.append(sample)
        trees[midi] = samples
    for a in trees:
        for b in range(a+1,min(a+4,109)):
            for ta in trees[a]:
                for tb in trees[b]:
                    count += 1
                    if ta.overlap(tb): raise ValueError(f'Key intersection: {a}/{b}')
    if error > .0001: raise ValueError(f'Key contact error {error}')
    return {'sampleDepths':len(depths),'neighborPosePairs':count,'intersections':0,'maximumContactErrorM':error}


def piecewise(values, source, target):
    # np.interp clamps endpoints; extend the end segments for lid/fixture geometry.
    result = np.interp(values,source,target)
    for i,j in ((0,1),(-1,-2)):
        mask = values < source[i] if i == 0 else values > source[i]
        result[mask] = target[i]+(values[mask]-source[i])*(target[j]-target[i])/(source[j]-source[i])
    return result


def normalized_body(vertices, source):
    v = vertices.copy(); wlo,whi=bounds(source['White Keys'][0]); blo,bhi=bounds(source['Piano Outer Body'][0]);
    v[:,0]=piecewise(v[:,0],[blo[0],wlo[0],whi[0],bhi[0]],[-.76,-.6106,.6106,.76])
    v[:,1]=piecewise(v[:,1],[blo[1],wlo[1],whi[1],bhi[1]],[-.196,-.15,.004,2.15])
    v[:,2]=piecewise(v[:,2],[0,.6426,.6736,.733134,.9784,1.7869],[0,.6075,.655,.740,.967,1.704])
    return v


def normalized_interior(vertices, source):
    v=normalized_body(vertices,source)
    v[:,2]=piecewise(vertices[:,2],[.6756,.8362,.842,.9172],[.655,.795,.804,.853])
    return v


def normalized_bench(vertices, source, geometry):
    lo,hi=bounds(source['Seat Cushion'][0]); center=(lo+hi)/2
    c=bl(geometry['bench']['center']); c[2]=0
    scale=np.array([.70/(hi[0]-lo[0]),.34/(hi[1]-lo[1]),geometry['bench']['seatHeight']/hi[2]])
    return (vertices-np.array([center[0],center[1],0]))*scale+c


def normalized_lyre(vertices, source, geometry):
    lo,hi=bounds(source['Right Sustain Pedal'][0]); center=(lo+hi)/2
    mid=(source['Middle Sustain Pedal'][0][:,0].min()+source['Middle Sustain Pedal'][0][:,0].max())/2
    v=vertices.copy(); p=bl(geometry['sustain']['pivot']); contact=bl(geometry['sustain']['contactRest'])
    v[:,0]=(v[:,0]-mid)*p[0]/(center[0]-mid)
    v[:,1]=piecewise(v[:,1],[lo[1],hi[1]],[contact[1]-.004,p[1]+.003])
    v[:,2]=piecewise(v[:,2],[lo[2],hi[2],.647],[.064,.075,.6075])
    return v


MATERIAL_SPECS = {
    'Lacquer': ((.0035,.0038,.0045),.24,0.,.45),
    'Ebony': ((.0055,.0048,.0042),.43,0.,.06),
    'Ivory': ((.83,.80,.72),.24,0.,.2),
    'Rubber': ((.012,.012,.012),.79,0.,0.),
    'Brass': ((.63,.43,.17),.28,.85,0.),
    'CastPlate': ((.42,.24,.071),.34,.68,0.),
    'Steel': ((.43,.46,.48),.26,.9,0.),
    'BassCopper': ((.61,.25,.12),.36,.78,0.),
    'Spruce': ((.52,.33,.15),.52,0.,.15),
    'Maple': ((.31,.17,.073),.45,0.,.15),
    'DamperFelt': ((.50,.46,.39),.94,0.,0.),
    'Leather': ((.007,.006,.006),.55,0.,0.),
    'RedFelt': ((.15,.016,.015),.94,0.,0.),
}
DONOR_MATERIALS = {
    'sy_dark_shiny':'Lacquer', 'sy_dark_matte':'Rubber', 'sy_lite_shiny':'Ivory',
    'sy_lite_matte':'DamperFelt', 'sy_battlehsip_matte':'Steel', '0A_Steel_mqm':'Steel',
    '0C_Copper_mqm':'BassCopper', '0I_Gold_mqm':'Brass', '0T_Brass_mqm':'Brass',
    '2B_Wood_Beech_mqm':'Maple', 'CW-Plastic-Dapple':'Leather',
}
BENCH = {'Seat Cushion','Seat Frame','Leg-01','Leg-02','Leg-03','Leg-04'}
PEDALS = {'Left SustainPedal':'pedal_soft','Middle Sustain Pedal':'pedal_sostenuto','Right Sustain Pedal':'pedal_sustain'}
INTERIOR = {'Inside Rim Case','Soundboard','String Supports-01','String Supports-02','Brass_Sound_Works.002','Brass_Sound_Works.001'}
OMIT = {'Floor','White Keys','Black Keys','Strings','String Pins','Dampers Tops','Dampers Bottoms','Curve','Curve.001'}
LID = {'Small Lid Section','Large Lid Section','Large Lid Rubber Cushions','Small Lid Rubber Cushions',
       'Lid Butt Hinge','Lid Butt Hinge.001','Long Continous Hinge ROD','Long Continuos Hinge TOP',
       'Long Continuos Hinge BOTTOM','Long Continous Hinge Screws','Lid Support Cup'}
RACK = {'Music Rack','Sheet Music Page Holder'}


def material(name, color, roughness, metallic=0., coat=0.):
    m=bpy.data.materials.new(name); m.use_nodes=True; m.diffuse_color=(*color,1.)
    shader=m.node_tree.nodes.get('Principled BSDF')
    for key,value in [('Base Color',(*color,1.)),('Roughness',roughness),('Metallic',metallic),('Coat Weight',coat),('Coat Roughness',.12)]:
        shader.inputs[key].default_value=value
    return m


def make_materials():
    result={name:material(name,*spec) for name,spec in MATERIAL_SPECS.items()}
    # A small embedded, deterministic grain map; no source shader groups or missing file dependencies.
    rng=np.random.default_rng(52088); u,v=np.meshgrid(np.linspace(0,1,512),np.linspace(0,1,512))
    grain=.045*np.sin(u*650+2.4*np.sin(v*7))+.025*np.sin(u*1700+2*np.sin(v*21))+rng.normal(0,.008,u.shape)
    pixels=np.ones((512,512,4),dtype=np.float32)
    pixels[:,:,:3]=np.clip(np.array([.70,.52,.31])+grain[:,:,None],0,1)
    im=bpy.data.images.new('Soundboard grain',width=512,height=512,alpha=True)
    im.pixels.foreach_set(pixels.ravel()); im.pack(); im.colorspace_settings.name='sRGB'
    m=result['Spruce']; n=m.node_tree.nodes.new('ShaderNodeTexImage'); n.image=im
    m.node_tree.links.new(n.outputs['Color'],m.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
    return result


def empty(name,parent=None,point=(0,0,0),rotation=(0,0,0)):
    obj=bpy.data.objects.new(name,None); bpy.context.collection.objects.link(obj)
    obj.parent=parent; obj.location=point; obj.rotation_euler=rotation
    return obj


def mesh_object(name,v,faces,smooth,mat,parent,world=True,uv=False):
    m=bpy.data.meshes.new(name); vertices=np.asarray(v,dtype=float)
    if world:
        bpy.context.view_layer.update(); inv=parent.matrix_world.inverted()
        local=[inv@Vector(p) for p in vertices]
    else: local=vertices.tolist()
    m.from_pydata(local,[],faces); m.update()
    for p,flag in zip(m.polygons,smooth):p.use_smooth=flag
    m.validate(verbose=False);m.materials.append(mat)
    if uv:
        layer=m.uv_layers.new(name='Surface')
        for poly in m.polygons:
            for i in poly.loop_indices:
                vtx=m.loops[i].vertex_index; p=vertices[vtx]
                layer.data[i].uv=(float(p[0]),float(p[1])*.7)
    obj=bpy.data.objects.new(name,m);bpy.context.collection.objects.link(obj);obj.parent=parent
    return obj


def box_data(lo,hi):
    v=[(x,y,z) for z in (lo[2],hi[2]) for x,y in ((lo[0],lo[1]),(hi[0],lo[1]),(hi[0],hi[1]),(lo[0],hi[1]))]
    f=[(3,2,1,0),(4,5,6,7),(0,1,5,4),(1,2,6,5),(2,3,7,6),(3,0,4,7)]
    return np.asarray(v),f,[False]*6


def box(name,lo,hi,mat,parent,world=False):
    v,f,s=box_data(lo,hi);return mesh_object(name,v,f,s,mat,parent,world)


def tube(batch,a,b,radius,segments=8):
    vertices,faces=batch; a,b=Vector(a),Vector(b); direction=(b-a).normalized()
    u=direction.cross(Vector((0,0,1)))
    if u.length<.01: u=direction.cross(Vector((1,0,0)))
    u.normalize(); v=direction.cross(u); offset=len(vertices)
    for center in (a,b):
        vertices.extend(tuple(center+radius*(math.cos(j*math.tau/segments)*u+math.sin(j*math.tau/segments)*v)) for j in range(segments))
    for j in range(segments):
        k=(j+1)%segments;faces.append((offset+j,offset+k,offset+k+segments,offset+j+segments))
    faces.extend((tuple(offset+j for j in reversed(range(segments))),tuple(offset+segments+j for j in range(segments))))


def interpolate(array,q):
    i=min(int(q),len(array)-2);t=q-i;return array[i]*(1-t)+array[i+1]*t


def string_paths(source):
    paths=[]
    for v,_,_ in components(source['Strings']):
        center=v.mean(axis=0);u=np.linalg.svd(v-center,full_matrices=False)[2][0];q=(v-center)@u
        a=v[q<=q.min()+.001].mean(axis=0);b=v[q>=q.max()-.001].mean(axis=0)
        paths.append(sorted((a,b),key=lambda p:p[1]))
    if len(paths)!=51:raise ValueError('Unexpected donor string course count')
    return np.asarray(sorted(paths,key=lambda p:p[0][0]))


def source_geometry(path):
    # Keep the original on disk and never execute its scripts or legacy drivers.
    if not path.is_file():
        raise FileNotFoundError(f'Download Baby Grand Piano from https://blendswap.com/blend/29080 and save it as {path}')
    if digest(path)!=SOURCE_SHA:raise ValueError('Incorrect CC0 source identity')
    bpy.ops.wm.open_mainfile(filepath=str(path),load_ui=False,use_scripts=False)
    seat=bpy.context.scene.objects['Seat Cushion']
    for modifier in seat.modifiers:
        if modifier.type=='SUBSURF':modifier.levels=min(modifier.levels,2);modifier.render_levels=modifier.levels
    bpy.context.view_layer.update(); dg=bpy.context.evaluated_depsgraph_get()
    source={}; materials={}
    for o in bpy.context.scene.objects:
        if o.type=='MESH' and not o.hide_render:
            source[o.name]=snapshot(o,dg)
            if len(o.data.materials):materials[o.name]=o.data.materials[0].name
    return source,materials


def model_parts(source,source_materials,geometry):
    result={}
    for name,(v,f,_,smooth) in source.items():
        if name in OMIT:continue
        group='piano';mat=DONOR_MATERIALS[source_materials[name]]
        if name in BENCH:
            v=normalized_bench(v,source,geometry);group='bench'
        elif name in PEDALS or 'Pedal' in name:
            v=normalized_lyre(v,source,geometry);group=PEDALS.get(name,'piano')
        elif name in INTERIOR:
            v=normalized_interior(v,source)
            if name=='Soundboard':mat='Spruce'
            if name.startswith('Brass_Sound_Works'):mat='CastPlate'
        else:
            v=normalized_body(v,source)
            if name in LID:group='lid'
            if name in RACK:group='music_desk'
            if name=='Fall Board':v[:,1]+=.010-v[:,1].min()
        result[name]=(v,f,smooth,mat,group)
    return result


def check_key_clearance(keys,parts,geometry):
    names=('Piano Outer Body','Piano Base','Fall Board','Key Slip','Key Block Left','Key Block Right')
    obstacles={n:tree(parts[n][0],parts[n][1]) for n in names}
    hits=[]
    for k in geometry['keys']:
        v,f,_=keys[k['midi']]
        for d in np.linspace(0,1,7):
            t=tree(rotated(v,bl(k['pivot']),k['maxAngle']*d),f)
            for name,other in obstacles.items():
                if t.overlap(other):hits.append((k['midi'],float(d),name))
    if hits:raise ValueError(f'Key/case intersections ({len(hits)}): {hits[:12]}')
    return len(keys)*7*len(names)


def calibrate_supports(parts, geometry):
    # The actor's measured support point is retained. Flatten the compressed
    # upper cushion locally in height, keeping its overall width and crown.
    v,f,sm,mat,group=parts['Seat Cushion']; v=v.copy()
    point=bl([.068,.48,.706]); hit=tree(v,f).ray_cast(Vector(point)+Vector((0,0,.1)),Vector((0,0,-1)),.2)[0]
    if hit is None: raise ValueError('Donor seat has no support at calibrated point')
    v[:,2]=piecewise(v[:,2],[v[:,2].min(),.45,hit.z,.48],[v[:,2].min(),.465,.4795,.48])
    parts['Seat Cushion']=(v,f,sm,mat,group)
    hit=tree(v,f).ray_cast(Vector(point)+Vector((0,0,.1)),Vector((0,0,-1)),.2)[0]
    seat_gap=point[2]-hit.z
    # Calibrate the actual pedal surface, not its bounding box.
    name='Right Sustain Pedal';v,f,sm,mat,group=parts[name];v=v.copy();k=geometry['sustain'];contact=bl(k['contactRest']);pivot=bl(k['pivot'])
    hit=tree(v,f).ray_cast(Vector(contact)+Vector((0,0,.05)),Vector((0,0,-1)),.1)[0]
    if hit is None: raise ValueError('Missing sustain contact surface')
    v[:,2]+=contact[2]-hit.z
    parts[name]=(v,f,sm,mat,group);error=0.
    for depth in np.linspace(0,1,7):
        angle=k['maxAngle']*depth;p=rotated(contact,pivot,angle);t=tree(rotated(v,pivot,angle),f)
        hit=t.ray_cast(Vector(p)+Vector((0,0,.05)),Vector((0,0,-1)),.1)[0]
        if hit is None:raise ValueError('Missing pressed pedal surface')
        error=max(error,abs(hit.z-p[2]))
    if abs(seat_gap)>.001 or error>.0001:raise ValueError((seat_gap,error))
    return {'seatSupportPointGapM':float(seat_gap),'maximumPedalContactErrorM':float(error)}


def local_damper_head(v):
    center=v.mean(axis=0); xy=v[:,:2]-center[:2]; direction=np.linalg.svd(xy,full_matrices=False)[2][0]
    if direction[1]<0:direction=-direction
    transverse=np.array([direction[1],-direction[0]])
    return np.column_stack((xy@transverse,xy@direction,v[:,2]-center[2]))


def complete_action(source,parts,geometry,root,materials):
    # Complete the 51 donor courses using the calibrated note/damper layout.
    # Source string endpoints supply the visible length contour; the retained
    # damper datum fixes the string line and height at the actual contact.
    original=string_paths(source); paths=normalized_interior(original.reshape(-1,3),source).reshape(-1,2,3)
    board=tree(parts['Soundboard'][0],parts['Soundboard'][1]); heads=components(source['Dampers Tops'])
    assert len(heads)==51
    specs={s['midi']:s for s in geometry['dampers']['action']}; batch=collections.defaultdict(lambda:([],[])); count=0; lengths=[]
    dampers=empty('dampers',root)
    for midi in range(21,109):
        i=midi-21;q=i*50/87;sample=interpolate(paths,q);s=specs.get(midi)
        radius=.00073 if i<27 else .00031; n=1 if i<8 else 2 if i<27 else 3
        if s:
            center=bl(s['restPosition']); angle=s['rotationY'];z=s['stringTop']-radius
        else:
            length=.11+1.67*(1-i/87)**1.52;angle=math.atan2(.035,.028+length)
            center=np.array([-.603+i*1.206/87,.352,.865]);z=.865
        direction=np.array([-math.sin(angle),math.cos(angle),0.]);perp=np.array([direction[1],-direction[0],0.])
        start=min(float(sample[0,1]),center[1]-.045) if s else float(sample[0,1]);end=max(float(sample[1,1]),center[1]+.045) if s else float(sample[1,1]);
        # All strands of a course must lie above the actual donor soundboard.
        offsets=[(j-(n-1)/2)*(.0023 if i<27 else .0020) for j in range(n)]
        def point(y,offset):
            p=center+direction*((y-center[1])/direction[1])+perp*offset;p[2]=z;return p
        def on_board(y):
            for off in offsets:
                p=point(y,off); hit=board.ray_cast(Vector((p[0],p[1],2.1)),Vector((0,0,-1)),1.6)[0]
                if hit is None:return False
            return True
        samples=np.linspace(start,end,max(3,int((end-start)/.004)+1)); valid=[on_board(y) for y in samples]
        ranges=[];first=None
        for j,ok in enumerate(valid+[False]):
            if ok and first is None:first=j
            if not ok and first is not None:ranges.append((samples[first],samples[j-1]));first=None
        if s:ranges=[(a,b) for a,b in ranges if a<center[1]-.028 and b>center[1]+.028]
        if not ranges:raise ValueError(f'No donor soundboard corridor for course {midi}')
        a,b=max(ranges,key=lambda ab:ab[1]-ab[0]);a+=.005;b-=.005
        if b-a<.055:raise ValueError(f'String course too short {midi}')
        lengths.append(float(b-a))
        for off in offsets:
            pa,pb=point(a,off),point(b,off);tube(batch['BassCopper' if i<27 else 'Steel'],pa,pb,radius); count+=1
            for p in (pa,pb):tube(batch['Brass'],p-np.array([0,0,.021]),p+np.array([0,0,.004]),.00135)
        if s:
            node=empty(s['node'],dampers,bl(s['restPosition']),(0,0,angle));w=s['feltWidth'];h=s['headWidth'];l=.052
            box('felt_'+str(midi),(-w/2,-l/2,-.0035),(w/2,l/2,.0035),materials['DamperFelt'],node)
            v,f,sm=heads[round(q)];v=fit(local_damper_head(v),[-h/2,-.029,.0035],[h/2,.029,.0175])
            o=mesh_object('head_'+str(midi),v,f,sm,materials['Ebony'],node,False);mod=o.modifiers.new('Reduce small damper detail','DECIMATE');mod.ratio=.28
    for mat,(v,f) in batch.items():mesh_object('stringwork_'+mat,v,f,[True]*len(f),materials[mat],root,False)
    if count!=229:raise ValueError(f'Incomplete stringwork: {count}')
    return {'strings':count,'dampers':len(specs),'donorCourses':len(paths),'shortestCourseDepthM':min(lengths),'longestCourseDepthM':max(lengths)}


def build_rack(parts, geometry):
    # Retain the donor rack's actual profile, aligning it to the score datum.
    d=geometry['musicDesk']; pivot=bl(d['pivot']); angle=d['restRotationEuler'][0]; c,s=math.cos(angle),math.sin(angle)
    matrix=np.array([[1,0,0],[0,c,-s],[0,s,c]])
    v,f,sm,mat,group=parts['Music Rack']; vv=v.copy(); yz=vv[:,1:]-vv[:,1:].mean(axis=0)
    direction=np.linalg.svd(yz,full_matrices=False)[2][0]
    if direction[1]<0:direction=-direction
    normal=np.array([direction[1],-direction[0]])
    local=np.column_stack((vv[:,0],yz@normal,yz@direction));lo,hi=bounds(local)
    # Leave room behind the paper and extend down to the existing shelf.
    local=fit(local,[-.38,.002,-.022],[.38,.025,.205]);v=local@matrix.T+pivot
    parts['Music Rack']=(v,f,sm,mat,group)
    v,f,sm,mat,group=parts['Sheet Music Page Holder'];v=fit(v,[-.31,-.027,-.006],[.31,.008,.008]);parts['Sheet Music Page Holder']=(v@matrix.T+pivot,f,sm,mat,group)


def fixed_score(desk, geometry):
    folder=ROOT/'Resources/Recital/Scores/satie-gymnopedie-1';meta=json.loads((folder/'provenance.json').read_text());d=geometry['musicDesk']
    group=empty('reference_score_paper',desk);paper=material('ScorePaper',(.90,.86,.76),.82)
    for index,(name,center) in enumerate(zip(meta['pages'],d['paperCentersLocal']),1):
        im=bpy.data.images.load(str(folder/name),check_existing=False);im.pack();m=material('ScorePage_'+str(index),(1,1,1),.82)
        t=m.node_tree.nodes.new('ShaderNodeTexImage');t.image=im;m.node_tree.links.new(t.outputs['Color'],m.node_tree.nodes.get('Principled BSDF').inputs['Base Color'])
        x,y,z=bl(center); w,h=d['paperWidth']/2,d['paperHeight']/2;th=.00035
        box('paper_'+str(index),(x-w,y-th/2,z-h),(x+w,y+th/2,z+h),paper,group)
        v=[(x-w,y-th/2-.00001,z-h),(x+w,y-th/2-.00001,z-h),(x+w,y-th/2-.00001,z+h),(x-w,y-th/2-.00001,z+h)]
        o=mesh_object('print_'+str(index),v,[(0,1,2,3)],[False],m,group,False);uv=o.data.uv_layers.new(name='Print')
        for loop in o.data.loops:uv.data[loop.index].uv=((0,0),(1,0),(1,1),(0,1))[loop.vertex_index]
    return {'source':meta['url'],'license':meta['license'],'scoreSHA256':'9afe4269324911fbfafa691633b8cb7f99aa43bc6aa4b82ece5be582bd4ab085','pages':{n:digest(folder/n) for n in meta['pages']}}


def render_previews(out):
    scene=bpy.context.scene
    scene.world=bpy.data.worlds.new('Studio');scene.world.use_nodes=True
    bg=scene.world.node_tree.nodes.get('Background');bg.inputs['Color'].default_value=(.10,.12,.15,1);bg.inputs['Strength'].default_value=.22
    floor=material('Preview floor',(.045,.052,.062),.72)
    bpy.ops.mesh.primitive_plane_add(size=200);bpy.context.object.data.materials.append(floor)
    def aim(obj,target):obj.rotation_euler=(Vector(target)-obj.location).to_track_quat('-Z','Y').to_euler()
    for name,p,power,size,width,color in (
        ('Key',(-2.4,-2.7,3.8),540,3.0,1.7,(1,.91,.79)),
        ('Fill',(2.6,-1.7,2.8),280,2.6,1.5,(.86,.92,1)),
        ('Rim',(1.5,3.4,3.5),780,3.0,.9,(.86,.93,1)),
        ('Lid strip',(-2.8,1.0,2.7),300,2.7,.7,(1,1,1)),
    ):
        d=bpy.data.lights.new(name,'AREA');d.energy=power;d.shape='RECTANGLE';d.size=size;d.size_y=width;d.color=color
        o=bpy.data.objects.new(name,d);scene.collection.objects.link(o);o.location=p;aim(o,(0,.7,.75))
    camera=bpy.data.objects.new('Inspection camera',bpy.data.cameras.new('Inspection camera'));scene.collection.objects.link(camera);scene.camera=camera
    camera.data.type='PERSP';scene.render.engine='CYCLES';scene.cycles.samples=16;scene.cycles.use_denoising=True
    scene.render.resolution_x=1100;scene.render.resolution_y=825;scene.render.resolution_percentage=100;scene.render.image_settings.file_format='PNG'
    scene.view_settings.view_transform='AgX'
    for name,p,target,lens in (
        ('three-quarter',(3.25,-3.8,2.35),(0,.65,.8),46),
        ('other-side',(-3.3,2.9,2.4),(0,.65,.75),46),
        ('keyboard',(.65,-1.25,1.42),(0,.02,.74),55),
        ('interior',(1.75,.5,3.4),(-.05,1.0,.82),47),
    ):
        camera.location=p;aim(camera,target);camera.data.lens=lens
        scene.render.filepath=str(out/(name+'.png'));bpy.ops.render.render(write_still=True)


def native_export(out):
    import importlib.util
    path=ROOT/'Packages/RealityKitContent/export_recital_assets.py'
    spec=importlib.util.spec_from_file_location('r1_piano_native_export',path);entry=importlib.util.module_from_spec(spec);spec.loader.exec_module(entry)
    reader=entry.module('r1_piano_reader',ROOT/'Tools/RecitalAssets/performer/verify-performer-mechanics.py')
    target=out/'native';target.mkdir();entry.piano(out,target,reader)
    return json.loads((target/'piano-usd-validation.json').read_text())


def main():
    p=argparse.ArgumentParser(description=__doc__);p.add_argument('--source',type=Path,default=SOURCE);p.add_argument('--geometry',type=Path,default=GEOMETRY);p.add_argument('--output',type=Path,required=True);p.add_argument('--preview',action='store_true');p.add_argument('--fixed-score-paper',action='store_true');p.add_argument('--native',action='store_true')
    a=p.parse_args(sys.argv[sys.argv.index('--')+1:] if '--' in sys.argv else [])
    source=a.source.resolve(); geometry_path=a.geometry.resolve();out=a.output.resolve()
    if out.exists():raise FileExistsError(out)
    if out==geometry_path.parent or out==source.parent:raise ValueError('Use a new isolated output directory')
    geometry_bytes=geometry_path.read_bytes();geometry=json.loads(geometry_bytes)
    raw,source_materials=source_geometry(source);keys=calibrated_keys(raw,geometry);report=check_keys(keys,geometry);parts=model_parts(raw,source_materials,geometry)
    report['keyCasePosePairs']=check_key_clearance(keys,parts,geometry);report.update(calibrate_supports(parts,geometry));build_rack(parts,geometry)
    print('KEY_AND_SUPPORT_VALIDATION',json.dumps(report),flush=True)
    bpy.ops.wm.read_factory_settings(use_empty=True);bpy.context.scene.unit_settings.system='METRIC';bpy.context.scene.unit_settings.scale_length=1
    materials=make_materials();root=empty('piano');bench=empty('bench',root)
    lid=empty('lid',root,bl([-.762,.967,0]),(0,-geometry['lid']['restAngle'],0))
    desk=empty('music_desk',root,bl(geometry['musicDesk']['pivot']),(geometry['musicDesk']['restRotationEuler'][0],0,0))
    groups={'piano':root,'bench':bench,'lid':lid,'music_desk':desk}
    for x,n in ((-.079,'pedal_soft'),(0,'pedal_sostenuto'),(.079,'pedal_sustain')):
        pivot=list(geometry['sustain']['pivot']);pivot[0]=x;groups[n]=empty(n,root,bl(pivot))
    for name,(v,f,sm,mat,group) in parts.items():
        label='bench_Leather' if name=='Seat Cushion' else 'donor_'+re.sub(r'[^A-Za-z0-9_]+','_',name)
        o=mesh_object(label,v,f,sm,materials[mat],groups[group],uv=mat=='Spruce')
        triangles=sum(len(face)-2 for face in f)
        target=(6000 if name.startswith('Wheel') or 'Pedal Post' in name else
                3500 if 'Hinge' in name else 12000 if name in INTERIOR else triangles)
        if triangles>target:
            m=o.modifiers.new('Optimize small hardware','DECIMATE');m.ratio=target/triangles
    for k in geometry['keys']:
        midi=k['midi'];node=empty(k['node'],root,bl(k['pivot']));node['midi']=midi;v,f,sm=keys[midi]
        mesh_object('donor_cap_'+str(midi),v,f,sm,materials['Ebony' if k['black'] else 'Ivory'],node)
    report.update(complete_action(raw,parts,geometry,root,materials));paper=fixed_score(desk,geometry) if a.fixed_score_paper else None
    out.mkdir(parents=True);(out/'piano-geometry.json').write_bytes(geometry_bytes)
    bpy.ops.object.select_all(action='DESELECT');
    for o in bpy.context.scene.objects:o.select_set(True)
    bpy.context.view_layer.objects.active=root
    bpy.ops.export_scene.gltf(filepath=str(out/'piano.glb'),export_format='GLB',use_selection=True,export_yup=True,export_apply=True,export_animations=False,export_extras=True,export_cameras=False,export_lights=False,export_materials='EXPORT')
    import struct
    glb=out/'piano.glb';raw_bytes=glb.read_bytes();n,kind=struct.unpack_from('<II',raw_bytes,12);assert kind==0x4e4f534a;gltf=json.loads(raw_bytes[20:20+n]);nodes={n['name']:n for n in gltf['nodes']}
    for record in geometry['keys']+[geometry['sustain']]+geometry['dampers']['action']:
        node=nodes[record['node']];pivot=record.get('pivot',record.get('restPosition'));assert np.allclose(node.get('translation',[0,0,0]),pivot,atol=1e-6),(record['node'],node,pivot)
    triangles=sum(gltf['accessors'][p.get('indices',p['attributes']['POSITION'])]['count']//3 for mesh in gltf['meshes'] for p in mesh['primitives'])
    manifest={'generator':'Tools/RecitalAssets/piano/piano.py','blender':bpy.app.version_string,'source':{'url':'https://blendswap.com/blend/29080','author':'Roy_1508348','license':'CC0 1.0','sha256':SOURCE_SHA},'licensing':'CC0 donor geometry; project-created calibration, material and mechanism adaptations follow the repository license.','geometrySha256':hashlib.sha256(geometry_bytes).hexdigest(),'notAReplica':True,'scope':'Donor cabinet, lid, legs, rack, hardware, key caps and bench fitted to existing concert-stage coordinates. Added complete illustrative stringwork and damper mechanisms; not a manufacturer stringing plan.','keyCount':88,'whiteKeys':52,'blackKeys':36,'triangles':triangles,'meshCount':len(gltf['meshes']),'nodeCount':len(gltf['nodes']),'fileBytes':len(raw_bytes),'sha256':digest(glb),**report}
    if paper:manifest['fixedScorePaper']=paper
    (out/'piano-manifest.json').write_text(json.dumps(manifest,ensure_ascii=False,indent=2)+'\n')
    if a.native:print('NATIVE_VALIDATION',json.dumps(native_export(out)),flush=True)
    if a.preview:
        bpy.ops.wm.save_as_mainfile(filepath=str(out/'piano.blend'));render_previews(out)
    if geometry_path.read_bytes()!=geometry_bytes or digest(source)!=SOURCE_SHA:raise ValueError('Source changed during generation')
    print('PIANO_EXPORTED',json.dumps(manifest,ensure_ascii=False),flush=True)


if __name__=='__main__':main()
