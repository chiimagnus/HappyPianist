import bpy, sys, math, struct, json, hashlib
from pathlib import Path
from mathutils import Vector, Matrix, Quaternion
from mathutils.bvhtree import BVHTree
import numpy as np
from pxr import Usd, UsdSkel, UsdGeom, Gf, Sdf, UsdUtils
source,out,ref=map(Path,sys.argv[sys.argv.index('--')+1:])
out.mkdir(parents=True,exist_ok=False)
def sha(path):
    with path.open('rb') as f: return hashlib.file_digest(f,'sha256').hexdigest()
with source.open('rb') as f:
    h=f.read(12); assert h[:8]==b'glTF\2\0\0\0'
    n,t=struct.unpack('<I4s',f.read(8)); assert t==b'JSON'
    g=json.loads(f.read(n)); rest=f.read()
for mesh in g['meshes']:
    for p in mesh['primitives']:
        p['attributes']={k:v for k,v in p['attributes'].items() if not k.startswith('_')}
chunk=json.dumps(g,ensure_ascii=False,separators=(',',':')).encode()
chunk+=b' '*((-len(chunk))%4)
copy=out/'import-only.glb'
with copy.open('xb') as f:
    f.write(h[:8]+struct.pack('<II4s',20+len(chunk)+len(rest),len(chunk),b'JSON')+chunk+rest)
del rest,chunk,g
bpy.ops.wm.read_factory_settings(use_empty=True)
bpy.ops.import_scene.gltf(filepath=str(copy))
S=bpy.context.scene
from collections import defaultdict
from importlib.util import spec_from_file_location,module_from_spec
gspec=spec_from_file_location('fit_linqiu_groom',str(Path(__file__).with_name('fit_groom.py')))
module=module_from_spec(gspec);gspec.loader.exec_module(module)
module.fit_beanie_hair(bpy.data.objects['Baked hair cards'],bpy.data.objects['Ribbed beanie'])

source_rig=next(o for o in S.objects if o.type=='ARMATURE' and 'pinky_03_r' in o.pose.bones)
root=source_rig.parent
a=source_rig.pose.bones; u=bpy.context.view_layer.update
U=Vector((0,0,1)); F=Vector((0,-1,0)); X=Vector((1,0,0))
def pos(n): return source_rig.matrix_world @ a[n].head
def rot(n,q):
    p=a[n]; m=source_rig.matrix_world@p.matrix; w=q.to_matrix().to_4x4() @ m; w.translation=m.translation
    p.matrix=source_rig.matrix_world.inverted() @ w; u()
def turn(n,axis,degrees):rot(n,Quaternion(axis,math.radians(degrees)))
def aim(n,child,to):
    origin=pos(n); d=pos(child)-origin; v=to-origin
    if min(d.length,v.length)>1e-6:rot(n,d.rotation_difference(v))
def planted(upper,lower,end,goal,pole):
    p=pos(upper); l=(pos(lower)-p).length; r=(pos(end)-pos(lower)).length
    v=goal-p; d=v.length;t=v.normalized()
    if d>l+r+.005: print('LIMITED_REACH',end,d,l+r)
    d=max(abs(l-r)+.0001,min(d,l+r-.0002))
    off=(pole-t*pole.dot(t)).normalized();along=(l*l-r*r+d*d)/(2*d)
    aim(upper,lower,p+t*along+off*math.sqrt(max(0,l*l-along*along)))
    aim(lower,end,p+t*d)
def basis(f,t):
    f=f.normalized();t=(t-f*t.dot(f)).normalized()
    return Matrix((t,f,t.cross(f))).transposed()
root.location.z += .555-pos('pelvis').z;u()
turn('spine_01',X,8)
turn('neck_01',X,7)
depth=.556
for s,side in [('r',-1),('l',1)]:
    pedal=json.loads((ref/'Resources/Piano/piano-geometry.json').read_text())['sustain']['contactRest']
    thigh, calf,foot,ball=(name+'_'+s for name in ('thigh','calf','foot','ball'))
    if s=='r':
        # Position the right forefoot over the real sustain pedal, flat left foot otherwise.
        goal=Vector((-pedal[0],pedal[2]+.134-depth,pedal[1]+.013))
        fdir=F+U*.06
    else:
        goal=Vector((side*.129,.205-depth,.082))
        fdir=F-U*.22
    planted(thigh,calf,foot,goal,F+U*.09)
    aim(foot,ball,pos(foot)+fdir)
    # Corrective bones with existing skin weights must not follow the bent shin rigidly.
    # The fraction is a pose-specific compromise between the femur and tibia frames, not a new source rig.
    bend=(pos(calf)-pos(thigh)).rotation_difference(pos(foot)-pos(calf))
    rot('calf_correctiveRoot_'+s, Quaternion().slerp(bend.inverted(),.48))
    for ob in S.objects:
        if ob.type=='MESH':
            for m in ob.modifiers:
                if m.type=='ARMATURE': m.use_deform_preserve_volume=True

    n='hand_'+s
    planted('upperarm_'+s,'lowerarm_'+s,n,Vector((side*.172,.180-depth,.829)),Vector((side*.62,.2,-.9)))
    f=Vector((side*.085,-1,-.054))
    t=Vector((-side,.05,side*.031))
    f0=pos('middle_01_'+s)-pos(n);t0=pos('index_01_'+s)-pos('pinky_01_'+s)
    hand_correction=(basis(f,t)@basis(f0,t0).transposed()).to_quaternion()
    # The source forearm belongs to the same anatomical twist chain, not a
    # rigid predecessor piece which ends abruptly where the hand rotates.
    forearm=(pos(n)-pos('lowerarm_'+s)).normalized()
    projection=forearm*forearm.dot(Vector(hand_correction[1:]))
    twist=Quaternion((hand_correction.w,*projection)).normalized()
    rot('lowerarm_twist_02_'+s,Quaternion().slerp(twist,.36))
    rot('lowerarm_twist_01_'+s,Quaternion().slerp(twist,.79))
    rot(n,hand_correction)
    for d,spread,bends in [
      ('thumb',9,(2,3,4)),('index',2,(2,4,5)),('middle',0,(2,5,5)),('ring',-3,(3,5,5)),('pinky',-5,(4,6,5))]:
        turn(d+'_01_'+s,U,spread*(-side))
        for j,b in enumerate(bends,1):
            n1=f'{d}_{j:02d}_{s}'; n2=f'{d}_{j+1:02d}_{s}'
            ax=Vector((-side,0,0));di=pos(n2)-pos(n1) if n2 in a else f
            turn(n1,ax,b if ax.cross(di).dot(-U)>0 else -b)
# Local stage is source Blender Z-up, faces +Y, sitting at Y -depth.
stage=Matrix.Translation((0,-depth,0))@Matrix.Rotation(math.pi,4,'Z')
world={b.name:stage@source_rig.matrix_world@b.matrix for b in a}
original=list(S.objects)
meshes=[o for o in original if o.type=='MESH' and o.name!='Icosphere']
armdata=bpy.data.armatures.new('LinQiuSkeleton')
rig=bpy.data.objects.new('LinQiuSkeleton',armdata);S.collection.objects.link(rig)
bpy.ops.object.select_all(action='DESELECT');rig.select_set(True);bpy.context.view_layer.objects.active=rig
bpy.ops.object.mode_set(mode='EDIT')
for bone in source_rig.data.bones:
    mat=world[bone.name]; b=armdata.edit_bones.new(bone.name);b.head=mat.translation
    b.tail=b.head+(mat.to_3x3()@Vector((0,1,0))).normalized()*max(.001,bone.length)
    b.align_roll(mat.to_3x3()@Vector((0,0,1)))
for bone in source_rig.data.bones:
    if bone.parent: armdata.edit_bones[bone.name].parent=armdata.edit_bones[bone.parent.name]
bpy.ops.object.mode_set(mode='OBJECT')
dg=bpy.context.evaluated_depsgraph_get()
body=bpy.data.objects['Fitted body']
body_pose=body.evaluated_get(dg)
body_surface=body_pose.data
body_surface.calc_loop_triangles()
body_points=[body.matrix_world @ vertex.co for vertex in body_surface.vertices]
body_triangles=[tuple(triangle.vertices) for triangle in body_surface.loop_triangles]
body_tree=BVHTree.FromPolygons(body_points,body_triangles,all_triangles=True)
body_groups=[group.name for group in body.vertex_groups]

def cuff_weights(point):
    nearest,_,face_index,_=body_tree.find_nearest(point)
    corners=body_triangles[face_index]
    origin,second,third=(body_points[corner] for corner in corners)
    along,across=second-origin,third-origin
    offset=nearest-origin
    aa,ab,bb=along.dot(along),along.dot(across),across.dot(across)
    determinant=aa*bb-ab*ab
    second_weight=(bb*offset.dot(along)-ab*offset.dot(across))/determinant
    third_weight=(aa*offset.dot(across)-ab*offset.dot(along))/determinant
    combined=defaultdict(float)
    for corner,weight in zip(corners,(1-second_weight-third_weight,second_weight,third_weight)):
        for group in body.data.vertices[corner].groups:
            combined[body_groups[group.group]]+=max(0,weight)*group.weight
    return [(name,weight) for name,weight in combined.items() if weight>0.000001]

rows=[]; out_meshes=[]
for ob in meshes:
    dg.update()
    mesh=bpy.data.meshes.new_from_object(ob.evaluated_get(dg),preserve_all_data_layers=True,depsgraph=dg)
    new=bpy.data.objects.new('LQ_'+ob.name,mesh);S.collection.objects.link(new)
    names=[g.name for g in ob.vertex_groups]
    if any(m.type=='ARMATURE' for m in ob.modifiers):
        assert len(ob.data.vertices)==len(mesh.vertices),(ob.name,len(ob.data.vertices),len(mesh.vertices))
        rows_weights=[[(names[g.group],g.weight) for g in v.groups if g.weight>0] for v in ob.data.vertices]
    else:
        attach=ob.parent_bone if ob.parent_type=='BONE' else 'head'
        rows_weights=[[(attach,1.0)]]*len(mesh.vertices)
    assert all(row for row in rows_weights),ob.name
    if ob.name=='Foldover sweater':
        cuffs={v for poly in mesh.polygons if mesh.materials[poly.material_index].name=='cuffs' for v in poly.vertices}
        for i in cuffs:
            rows_weights[i]=cuff_weights(ob.matrix_world @ mesh.vertices[i].co)
        assert len(cuffs)>100
        print('CUFF_CARRIERS',len(cuffs))
    # Mesh and bind joints start in the identical stage frame; identity instance transform.
    mesh.transform(stage@ob.matrix_world)
    remove=set(new.vertex_groups.keys())
    for n in remove: new.vertex_groups.remove(new.vertex_groups[n])
    gs={n:new.vertex_groups.new(name=n) for n in sorted({n for row in rows_weights for n,_ in row})}
    for i,row in enumerate(rows_weights):
        total=sum(w for _,w in row)
        for n,w in row:gs[n].add([i],w/total,'REPLACE')
    # glTF brow color is a material input; keep color layers unless RealityKit rejects.
    for layer in list(mesh.uv_layers)[1:]:mesh.uv_layers.remove(layer)
    if mesh.uv_layers:
        mesh.uv_layers[0].name='UVMap';mesh.uv_layers[0].active_render=True
    for at in list(mesh.attributes):
        if not at.is_required and not at.name.startswith('.') and at.name not in (
            'UVMap','material_index','sharp_edge','sharp_face','Color','COLOR_0'):
            mesh.attributes.remove(at)
    mod=new.modifiers.new('LinQiu Skin','ARMATURE');mod.object=rig
    new.parent=rig
    rows.append(dict(name=new.name,source=ob.name,vertices=len(mesh.vertices),polygons=len(mesh.polygons),
        maxNonzeroInfluences=max(map(len,rows_weights))))
    out_meshes.append(new)
for ob in original:
    bpy.data.objects.remove(ob,do_unlink=True)
u()
for o in S.objects:
    o.select_set(True)
bpy.context.view_layer.objects.active=rig
layer=out/'performer.usdc';model=out/'performer.usdz'
bpy.ops.wm.usd_export(filepath=str(layer),selected_objects_only=True,
    export_animation=False,export_armatures=True,only_deform_bones=True,
    export_shapekeys=False,export_materials=True,export_mesh_colors=True,generate_preview_surface=True,
    export_lights=False,export_cameras=False,export_custom_properties=False,
    export_subdivision='IGNORE',triangulate_meshes=True,convert_orientation=True,
    export_global_forward_selection='NEGATIVE_Z',export_global_up_selection='Y')
usd=Usd.Stage.Open(str(layer))
skeleton,=(UsdSkel.Skeleton(p) for p in usd.Traverse() if p.IsA(UsdSkel.Skeleton))
joints=skeleton.GetJointsAttr().Get()
bind=np.asarray(skeleton.GetBindTransformsAttr().Get()).copy()
linear=bind[:,:3,:3];l,_,r=np.linalg.svd(linear);q=l@r
assert np.min(np.linalg.det(q))>0 and np.max(abs(q-linear))<1e-4
bind[:,:3,:3]=q
mat=[Gf.Matrix4d(m.tolist()) for m in bind]
skeleton.GetBindTransformsAttr().Set(mat)
skeleton.GetRestTransformsAttr().Set(UsdSkel.ComputeJointLocalTransforms(UsdSkel.Topology(joints),mat))
# Canonicalize sub-ppm skin rounding on exactly coincident surface seams.
# Keep seam vertices, UVs, normals, material faces, and vertex positions unchanged.
from collections import defaultdict
corrections=0
for prim in usd.Traverse():
    if not prim.IsA(UsdGeom.Mesh): continue
    mesh=UsdGeom.Mesh(prim)
    binding=UsdSkel.BindingAPI(prim)
    indices=binding.GetJointIndicesPrimvar()
    weights=binding.GetJointWeightsPrimvar()
    width=indices.GetElementSize()
    ii=indices.ComputeFlattened(); ww=weights.ComputeFlattened()
    clusters=defaultdict(list)
    def row(i):
        return {ii[j]:ww[j] for j in range(i*width,(i+1)*width) if ww[j]>0}
    count=0
    for i,pt in enumerate(mesh.GetPointsAttr().Get()):
        points=clusters[tuple(pt)]
        now=row(i)
        if not points:
            points.append((i,now))
            continue
        near=[j for j,prior in points if max((abs(prior.get(k,0)-now.get(k,0)) for k in prior.keys()|now.keys()),default=0) <= 0.000001]
        if not near:
            points.append((i,now))
            continue
        j=near[0]
        if now!=row(j):
            count+=1
            for k in range(width):
                ii[i*width+k]=ii[j*width+k]; ww[i*width+k]=ww[j*width+k]
    if count:
        corrections+=count
        indices.Set(ii); weights.Set(ww)
        print('SEAM_INFLUENCE_ROUNDING',prim.GetName(),count)
print('TOTAL_SEAM_ROUNDING',corrections)

usd.GetRootLayer().Save();usd=None
assert UsdUtils.CreateNewUsdzPackage(Sdf.AssetPath(str(layer)),str(model))
usd=Usd.Stage.Open(str(model)); paths={p.rsplit('/',1)[-1]:str(p) for p in joints}
def chain(side):
    arm=[paths[f'{name}_{side}'] for name in ['upperarm','lowerarm','hand']]
    digits=[([paths[f'{name}_metacarpal_{side}']] if name!='thumb' else [])
        +[paths[f'{name}_{joint:02d}_{side}'] for joint in (1,2,3)]
        for name in ('thumb','index','middle','ring','pinky')]
    return dict(arm=arm,digits=digits)
# Goal is a real A/B reference on current physical stage, not inherited motion.
skin_ids=[str(o.GetName()) for o in usd.Traverse() if o.IsA(UsdGeom.Mesh)
          and 'LQ_Fitted_body' in str(o.GetPath())]
assert len(skin_ids)==1
rigspec=dict(version=1,modelSHA256=sha(model),left=chain('l'),right=chain('r'),
             geometry=dict(bridges={},contactModelIDs=skin_ids))
cal=dict(version=1,modelSHA256=sha(model),sourceSHA256=sha(source),stage=dict(units='metres',upAxis='Y',pianistDirection='+Z'),
    meshRecords=rows,sourceBones=len(world),nativeJointCount=len(joints),
    notes='Locally seated from the current user-authored GLB. Mesh geometry, original influences and bone lengths retained. Not a proof of played notes.')
(out/'rig.json').write_text(json.dumps(rigspec,indent=2)+'\n')
(out/'calibration.json').write_text(json.dumps(cal,indent=2)+'\n')
print('ASSET',model.stat().st_size,len(joints),len(rows),sha(model),flush=True)
copy.unlink()
