"""Bake continuous CMC-driven source-detail reconstruction into standard shape keys."""
from pathlib import Path
import bpy,numpy as np,json,hashlib,itertools,time
from mathutils import Vector,Quaternion
HALF_EXTENT=.8
ITERATIONS=400
def smoothstep(a,b,x):
    t=np.clip((x-a)/(b-a),0.,1.);return t*t*(3-2*t)
def build(rig,hands,contacts,output):
    started=time.perf_counter()
    report={'version':2,'method':'Neutral-source Corrective Smooth response, sampled in CMC rotation-vector coordinates and represented by a centered tensor quadratic Bernstein field.',
        'tissueScope':'Thenar, first web and MC1/carpal transition. Gradual wrist anchorage and taper before thumb MCP; terminal pad tissue is fixed. This is a geometric soft-tissue model, not subject-specific measured muscle mechanics.',
        'authoring':{'blender':bpy.app.version_string,'modifier':'CORRECTIVE_SMOOTH','iterations':ITERATIONS,'factor':.5,'smoothType':'LENGTH_WEIGHTED','scale':1.},
        'driver':{'joint':'thumb_1_<side>','coordinate':'Rotation vector of inverse(restLocalQuaternion) * currentLocalQuaternion, choosing quaternion w >= 0. Left canonicalizes y and z signs.',
            'domainComponentsRadians':[-HALF_EXTENT,HALF_EXTENT],'domainIsPhysiologicalLimit':False,
            'interpolation':'t=(canonicalRotationVector+0.8)/1.6. Per-axis quadratic Bernstein basis [(1-t)^2,2t(1-t),t^2]; each shape weight is its tensor-product basis minus the same basis at rotation vector zero.',
            'shapeWeightsNonnegative':False,'shapeWeightsSum':0.,'neutralShapeWeightsAllZero':True,
            'exactGlobalShapeWeightRange':[-.125,.984375],
            'nativeSignedWeightRenderingVerified':False,'outOfDomain':'Explicit unsupported pose; do not silently clamp or reuse an old acceptance.',
            'continuity':'Polynomial throughout the documented cube; no static-pose switch, image-space sculpt, clock or animation loop.',
            'validationBoundary':'Bone/skin collisions can exist within this approximation domain. The cube is not an accepted motion feasibility domain.'},
        'hands':{},'allPerformanceAccepted':False,'sourceSHA256':hashlib.sha256(Path(__file__).read_bytes()).hexdigest()}
    for pose in rig.pose.bones:
        pose.rotation_mode='QUATERNION';pose.rotation_quaternion=(1,0,0,0)
    bpy.context.view_layer.update()
    for side,hand in hands.items():
        assert hand.data.shape_keys is None
        n=len(hand.data.vertices);points=np.array([tuple(v.co) for v in hand.data.vertices])
        names=[g.name for g in hand.vertex_groups]
        weights=np.zeros((n,len(names)))
        for v in hand.data.vertices:
            for g in v.groups:weights[v.index,g.group]=g.weight
        assert np.max(abs(weights.sum(axis=1)-1))<2e-6
        weights/=weights.sum(axis=1)[:,None]
        rest_inverse={name:rig.data.bones[name].matrix_local.inverted() for name in names}
        object_world=hand.matrix_world.copy();world_object=object_world.inverted()
        rig_world=rig.matrix_world.copy();world_rig=rig_world.inverted()
        hand_inverse=rig.data.bones['hand_'+side].matrix_local.inverted()
        source_to_wrist=hand_inverse@world_rig@object_world
        source_points=np.array([tuple(source_to_wrist@Vector(v)) for v in points])
        cmc=np.array(hand_inverse@rig.data.bones['thumb_1_'+side].head_local)
        mcp=np.array(hand_inverse@rig.data.bones['thumb_2_'+side].head_local)
        axis=mcp-cmc;fraction=(source_points-cmc)@axis/np.dot(axis,axis)
        # ponytail: 这是可复测的组织区域近似；内部骨/肌测量到位后替换区域，不将此包络当人体事实。
        mask=(1-smoothstep(.65,1.05,fraction))*smoothstep(0.,cmc[1],source_points[:,1])
        terminal=sum(weights[:,names.index(f+'_3_'+side)] for f in ('thumb','index','middle','ring','little'))
        mask*=np.maximum(0.,1-terminal)
        bpy.context.view_layer.objects.active=hand
        bpy.ops.object.select_all(action='DESELECT');hand.select_set(True)
        modifier=hand.modifiers.new('Thenar source-detail reconstruction','CORRECTIVE_SMOOTH')
        modifier.rest_source='BIND';modifier.smooth_type='LENGTH_WEIGHTED'
        modifier.factor=.5;modifier.iterations=ITERATIONS;modifier.scale=1.;modifier.use_pin_boundary=True
        bpy.context.view_layer.update();bpy.ops.object.correctivesmooth_bind(modifier=modifier.name)
        assert modifier.is_bind
        records=[];targets=np.zeros((3,3,3,n,3),dtype=np.float64)
        for index in itertools.product(range(3),repeat=3):
            canonical=np.array([(i-1)*HALF_EXTENT for i in index])
            rotation=canonical*np.array([1.,-1. if side=='l' else 1.,-1. if side=='l' else 1.])
            angle=np.linalg.norm(rotation);bone=rig.pose.bones['thumb_1_'+side]
            bone.rotation_quaternion=Quaternion(Vector(rotation/angle),angle) if angle else Quaternion()
            bpy.context.view_layer.update()
            palette=np.array([np.array(world_object@rig_world@rig.pose.bones[name].matrix@rest_inverse[name]@world_rig@object_world) for name in names])
            skin=np.einsum('nj,jab->nab',weights,palette)
            posed=np.einsum('nij,nj->ni',skin,np.c_[points,np.ones(n)])[:,:3]
            evaluated=hand.evaluated_get(bpy.context.evaluated_depsgraph_get())
            corrected=np.empty((n,3),np.float32);evaluated.data.vertices.foreach_get('co',corrected.ravel())
            difference=(corrected-posed)*mask[:,None]
            if index==(1,1,1):difference[:]=0.
            linear=skin[:,:3,:3];determinant=np.linalg.det(linear)
            if determinant.min()<.1:raise RuntimeError('Ill-conditioned corrective inverse LBS')
            local=np.linalg.solve(linear,difference[...,None])[...,0]
            targets[index]=local
            records.append({'index':index,'canonicalRotationVectorRadians':canonical.tolist(),
                'maximumCorrectionMM':float(np.linalg.norm(difference,axis=1).max()*1000),
                'minimumSkinDeterminant':float(determinant.min())})
        bone.rotation_quaternion=Quaternion();hand.modifiers.remove(modifier);bpy.context.view_layer.update()
        bernstein=np.array([[1.,0,0],[.25,.5,.25],[0,0,1.]])
        transform=np.linalg.inv(bernstein)
        controls=np.einsum('ia,jb,kc,abcnd->ijknd',transform,transform,transform,targets,optimize=True)
        reconstruction=np.einsum('ai,bj,ck,ijknd->abcnd',bernstein,bernstein,bernstein,controls,optimize=True)
        assert np.max(np.abs(reconstruction-targets))<1e-12
        hand.shape_key_add(name='Basis')
        keys=[];neutral_basis=(.25,.5,.25)
        for index in itertools.product(range(3),repeat=3):
            name='CMC_SourceDetail_'+''.join(str(i) for i in index)
            key=hand.shape_key_add(name=name);key.slider_min=-1.;key.slider_max=1.
            key.data.foreach_set('co',(points+controls[index]).astype(np.float32).ravel())
            key.value=0.
            center=float(np.prod([neutral_basis[i] for i in index]))
            maximum=float(np.prod([.5 if i==1 else 1. for i in index]))-center
            keys.append({'name':name,'index':list(index),'neutralWeight':0.,
                'centerBasisWeight':center,'exactWeightRange':[-center,maximum]})
        bpy.context.view_layer.update()
        evaluated=hand.evaluated_get(bpy.context.evaluated_depsgraph_get())
        neutral=np.empty((n,3),np.float32);evaluated.data.vertices.foreach_get('co',neutral.ravel())
        neutral_error=float(np.linalg.norm(neutral-points,axis=1).max()*1000)
        if neutral_error>.001:raise RuntimeError('Neutral source surface drifted')
        np.savez_compressed(output/('corrective-field-'+side+'.npz'),mask=mask,anchorLocalDeltas=targets.astype(np.float32),controlLocalDeltas=controls.astype(np.float32))
        report['hands'][side]={'mesh':hand.name,'driverBone':'thumb_1_'+side,'shapeKeys':keys,
            'vertices':n,'maskNonzeroVertices':int(np.count_nonzero(mask)),'neutralMaximumDifferenceMM':neutral_error,
            'maskDefinition':{'longitudinalMC1Taper':[.65,1.05],'wristAnchorRangeMetres':[0.,float(cmc[1])],
                'terminalBoneWeightsSuppressed':True,'scope':'Source tissue region approximation; no physiological material parameters.'},
            'anchors':records,'fieldSHA256':hashlib.sha256((output/('corrective-field-'+side+'.npz')).read_bytes()).hexdigest()}
    report['elapsedSeconds']=time.perf_counter()-started
    (output/'pose-correctives.json').write_text(json.dumps(report,indent=2)+'\n')
    print('CONTINUOUS_CMC_CORRECTIVES_GENERATED '+json.dumps({'seconds':report['elapsedSeconds'],'hands':{s:len(v['shapeKeys']) for s,v in report['hands'].items()}}),flush=True)
    return report
