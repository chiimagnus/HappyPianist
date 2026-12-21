"""Place the actual sock sole on the piano's finite pedal. Reads and writes only scratch assets."""
from pathlib import Path
import json,sys,math
import numpy as np
from pxr import Usd,UsdGeom

root=Path(sys.argv[1])
native=json.loads((root/'native-capture.json').read_text())['models'][0]
asset=np.array(native['modelToAsset']).reshape(4,4,order='F')
skeleton=native['skeleton']
short={j['path'].rsplit('/',1)[-1]:i for i,j in enumerate(skeleton)}
world=[asset@np.linalg.inv(np.array(j['inverseBindWords'],dtype='<u4').view('<f4').reshape(4,4,order='F').astype(float)) for j in skeleton]
def part(name):
    return next(p for p in native['parts'] if p['modelID']=='Mesh_19_001' and p['partID']==name)
def data(p):
    b=p['buffers'];raw=np.array(b['influenceWords'],dtype='<u4').reshape(-1,p['skinInfluencesPerVertex'],2)
    xyz=np.array(b['positionWords'],dtype='<u4').view('<f4').reshape(-1,3)@asset[:3,:3].T+asset[:3,3]
    return xyz, np.array(b['indices']).reshape(-1,3),raw[:,:,0],raw[:,:,1].view('<f4')
v,t,_,_=data(part('MeshPart[3]'))
assert tuple(t[4152])==(2386,2389,2388)
toe=np.array([.7567584,.0186962,.2245453])@v[t[4152]]
v,_,_,_=data(part('MeshPart[2]'))
heel=v[853];floor=np.array([heel[0],0,heel[2]-.004])
geo=json.loads((root/'piano-geometry.json').read_text())['sustain']
pivot=np.array(geo['pivot']); maxAngle=geo['maxAngle']
assert geo['axis']==[1,0,0]
stage=Usd.Stage.Open(str(root/'piano.usdz')); cache=UsdGeom.XformCache()
meshes=[UsdGeom.Mesh(x) for x in stage.Traverse()
        if x.IsA(UsdGeom.Mesh) and '/pedal_sustain/' in str(x.GetPath())]
tris=[]
for m in meshes:
    mat=np.array(cache.GetLocalToWorldTransform(m.GetPrim()))
    verts=np.array(m.GetPointsAttr().Get())@mat[:3,:3]+mat[3,:3]
    ind=list(m.GetFaceVertexIndicesAttr().Get()); cursor=0
    for n in m.GetFaceVertexCountsAttr().Get():
        for i in range(1,n-1):tris.append(verts[[ind[cursor],ind[cursor+i],ind[cursor+i+1]]])
        cursor+=n
tris=np.array(tris)
a,b,c=tris[:,0],tris[:,1],tris[:,2]
ab=b-a; ac=c-a
det=ab[:,0]*ac[:,2]-ac[:,0]*ab[:,2]
valid=abs(det)>1e-12
a,ab,ac,det=a[valid],ab[valid],ac[valid],det[valid]
def surface(query):
    u=(query[...,0,None]-a[:,0]); v=(query[...,2,None]-a[:,2])
    i=(u*ac[:,2]-v*ac[:,0])/det
    j=(v*ab[:,0]-u*ab[:,2])/det
    inside=(i>=-1e-9)&(j>=-1e-9)&(i+j<=1+1e-9)
    return np.where(inside,a[:,1]+i*ab[:,1]+j*ac[:,1],-np.inf).max(axis=-1)
def rx(theta):
    co,si=math.cos(theta),math.sin(theta)
    return np.array([[1,0,0],[0,co,-si],[0,si,co]])
def unit(v):
    return v/np.linalg.norm(v)
def rotation(a,b):
    a,b=unit(a),unit(b); x,y,z=np.cross(a,b)
    k=np.array([[0,-z,y],[z,0,-x],[-y,x,0]])
    return np.eye(3)+k+k@k/(1+a@b)
def pure(m):
    u,_,v=np.linalg.svd(m[:3,:3])
    return u@v
def quat(a):
    trace=np.trace(a)
    assert trace>0
    t=math.sqrt(trace+1)*2
    q=np.array([a[2,1]-a[1,2],a[0,2]-a[2,0],a[1,0]-a[0,1],.25*t*t])/t
    return (q/np.linalg.norm(q)).tolist()
T,C,F,R=[short[x+'_r'] for x in ('thigh','calf','foot','calf_correctiveRoot')]
P=skeleton[T]['parent']
origin,knee0,ankle0=(world[x][:3,3] for x in (T,C,F))
upper,lower=np.linalg.norm(knee0-origin),np.linalg.norm(ankle0-knee0)
pole=knee0-origin
def solve(depth):
    turn=rx(maxAngle*depth)
    def evaluate(angle):
        point=floor+rx(angle)@(toe-heel)
        p=pivot+turn.T@(point-pivot)
        return p[1]-float(surface(p)),p
    angles=np.linspace(-.34,.20,101)
    candidates=[(a,evaluate(a)[0]) for a in angles]
    lo,hi=next((a,b) for (a,val),(b,nextval) in zip(candidates,candidates[1:])
               if np.isfinite(val) and np.isfinite(nextval) and val*nextval<=0)
    for _ in range(38):
        mid=(lo+hi)*.5
        if evaluate(lo)[0]*evaluate(mid)[0]<=0:hi=mid
        else:lo=mid
    angle=(lo+hi)*.5; error,point=evaluate(angle)
    actual=rx(angle)
    ankle=floor+actual@(ankle0-heel)
    direction=ankle-origin; distance=np.linalg.norm(direction)
    direction=direction/distance
    ahead=(upper*upper-lower*lower+distance*distance)/(2*distance)
    knee=origin+direction*ahead+unit(pole-direction*(direction@pole))*math.sqrt(upper*upper-ahead*ahead)
    th=rotation(knee0-origin,knee-origin)
    ca=rotation(th@(ankle0-knee0),ankle-knee)@th
    t,c,f=(r@pure(world[j]) for r,j in ((th,T),(ca,C),(actual,F)))
    # Reuse the calibrated rest corrective shape, travelling with the calf during the small pedal sweep.
    local=[pure(world[P]).T@t,t.T@c,c.T@f]
    return [quat(r) for r in local],error,point,knee,ankle,angle
samples=[solve(n/40) for n in range(41)]
for n in (0,20,40):
    _,gap,point,knee,ankle,angle=samples[n]
    print(f'd={n/40:.2f} gap={1000*gap:.8f}mm local={1000*(point-pivot)}mm knee={1000*knee}mm ankle={1000*ankle}mm angle={math.degrees(angle):.4f}°')
calibration=json.loads((root/'calibration.json').read_text())
calibration['sustainFoot']={'joints':[skeleton[i]['path'] for i in (T,C,F)],'depthRotations':[f[0] for f in samples]}
output=root/'calibration-with-sustain.json'
output.write_text(json.dumps(calibration,ensure_ascii=False,indent=2)+'\n')
print(output)
