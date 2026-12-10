"""Measure real wrist sections and uniform hand scale from the pinned CC0 source.
Run with Blender, never against a native USD output.
"""
import bpy,bmesh,json,math,argparse,sys,hashlib
from pathlib import Path
from mathutils import Vector,Matrix
parser=argparse.ArgumentParser()
parser.add_argument("--source",default="/tmp/happypianist-blender-assets/human_base_meshes_bundle.blend")
parser.add_argument("--output",default=str(Path(__file__).resolve().parents[3]/"Resources/Recital/Models/hand-calibration.json"))
args=parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
source=args.source
source_url="https://download.blender.org/demo/bundles/bundles-3.6/human-base-meshes-bundle-v1.0.0.zip"
source_sha="46a912c0524072ac3b78c35d5d2471df7b8df102394a050ca8cd7184e3393648"
archive=Path(source).with_name("human-base-meshes-bundle-v1.0.0.zip")
if archive.exists() and hashlib.sha256(archive.read_bytes()).hexdigest()!=source_sha:
    raise RuntimeError("Source archive hash mismatch")
def load(name):
    with bpy.data.libraries.load(source,link=False) as (_,dst):dst.objects=[name]
    obj=dst.objects[0];bpy.context.collection.objects.link(obj)
    obj.location=(0,0,0);obj.rotation_euler=(0,0,0);obj.scale=(1,1,1)
    obj.animation_data_clear();bpy.ops.object.select_all(action="DESELECT");obj.select_set(True);bpy.context.view_layer.objects.active=obj
    for m in list(obj.modifiers):bpy.ops.object.modifier_apply(modifier=m.name)
    return obj
body=load("GEO-body_male_realistic");body.data.transform(Matrix.Rotation(math.pi,4,"Z"));body.data.update()
# Exact signed permutation for Ry(pi) @ Rx(pi/2), without Float32 sine residue.
right_hand_rotation=Matrix(((-1,0,0,0),(0,0,-1,0),(0,-1,0,0),(0,0,0,1)))
hand=load("Hand  - Realistic");hand.data.transform(Matrix.Scale(.64,4)@right_hand_rotation);hand.data.update()
def section(obj,origin,axis,radius):
    result=[]
    for e in obj.data.edges:
        a,b=(obj.data.vertices[i].co for i in e.vertices)
        da=(a-origin).dot(axis);db=(b-origin).dot(axis)
        if da*db<0:
            p=a.lerp(b,da/(da-db))
            if (p-origin).length<radius:result.append(p)
    return result
wrist=Vector((.403,.039,1.025));elbow=Vector((.322,-.016,1.20));axis=(wrist-elbow).normalized()
u=axis.cross(Vector((0,1,0))).normalized();v=axis.cross(u).normalized()
bodyrows=[]
for along in [i*.005 for i in range(3,20)]:
    center=wrist+axis*along;points=section(body,center,axis,.075)
    coords=sorted([((p-center).dot(u),(p-center).dot(v)) for p in points],key=lambda p:math.atan2(p[1],p[0]))
    area=abs(sum(a[0]*b[1]-a[1]*b[0] for a,b in zip(coords,coords[1:]+coords[:1])))*.5
    bodyrows.append({"alongFromAuthoredWrist":along,"widths":[max((p-center).dot(d) for p in points)-min((p-center).dot(d) for p in points) for d in (u,v)],"area":area,"center":[sum(p[i] for p in points)/len(points) for i in range(3)],"count":len(points)})
finger_points=[x.co.copy() for x in body.data.vertices if x.co.x>.30 and x.co.z<1.05]
handrows=[]
for y in [i*.001 for i in range(-25,16)]:
    points=section(hand,Vector((0,y,0)),Vector((0,1,0)),.2)
    coords=sorted([(p.x,p.z) for p in points],key=lambda p:math.atan2(p[1],p[0]))
    area=abs(sum(a[0]*b[1]-a[1]*b[0] for a,b in zip(coords,coords[1:]+coords[:1])))*.5
    handrows.append({"y":y,"widthX":max(p.x for p in points)-min(p.x for p in points),"depthZ":max(p.z for p in points)-min(p.z for p in points),"area":area,"center":[sum(p[i] for p in points)/len(points) for i in range(3)]})
result={"fullBodyWristSections":bodyrows,"fullBodyFarthestFromAuthoredWrist":max((p-wrist).length for p in finger_points),"fullBodyMaximumAlongForearm":max((p-wrist).dot(axis) for p in finger_points),"handSectionsAtLegacyScale064":handrows}
body_wrist=min(bodyrows,key=lambda r:r["area"]);hand_wrist=min(handrows,key=lambda r:r["area"])
bp=Vector(body_wrist["center"]);hp=Vector(hand_wrist["center"])
body_length=max((p-bp).length for p in finger_points);hand_length=max((v.co-hp).length for v in hand.data.vertices)
result["calibration"]={"bodyWrist":body_wrist,"separateWrist":hand_wrist,"bodyWristToFarthestFingerM":body_length,"separateWristToFarthestFingerM":hand_length,"lengthScaleRatio":body_length/hand_length,"absoluteSourceScale":.64*body_length/hand_length}
calibration={
    "sourceScale":.64*body_length/hand_length,
    "legacySourceScale":.64,
    "legacyWristCenter":hand_wrist["center"],
    "method":"Minimum cross-sectional area near the wrist; uniform length match to the same CC0 full adult male body",
    "adultBodyWristToFarthestFingerM":body_length,
    "legacyHandWristToFarthestFingerM":hand_length,
    "uniformRatio":body_length/hand_length,
    "nonUniformMeshStretch":False,
}
payload={
    "version":2,
    "source":{"url":source_url,"zipSha256":source_sha,"license":"CC0-1.0","objects":["GEO-body_male_realistic","Hand  - Realistic"]},
    "sourceFrame":"Blender +Z up. Full body rotated pi around Z. The source hand is rotated pi/2 around X, then pi around Y for the right hand; mirror X for the left. Actual dorsal geometry is +Z, palm is -Z; thumb is -X on the right and +X on the left.",
    "handSourceFrame":{"id":"right-ry180-rx90-left-mirror-x","rightRotation":[list(row) for row in right_hand_rotation],"dorsal":"+Z","palm":"-Z"},
    "methodNotes":[
        "Intersect actual mesh edges with transverse wrist planes; choose the smallest section area in a bounded anatomical wrist region.",
        "The section center is the mean of actual edge-intersection samples; this is geometric calibration, not a clinical joint-center measurement.",
        "Body planes advance 15-95 mm in 5 mm steps from the former authored forearm point. Separate hand planes advance -25 to +15 mm in 1 mm steps.",
        "Uniformly scale the complete source hand so its measured wrist-to-farthest-finger distance matches the same adult male body.",
        "Finger landmarks remain in the measured source tubes. Do not move an MCP just to increase key reach."
    ],
    "calibration":calibration,
    "measurements":result,
}
Path(args.output).write_text(json.dumps(payload,indent=2)+"\n")
print(json.dumps(calibration,indent=2),flush=True)
