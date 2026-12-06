"""Extract the licensed whole-body hand without deforming its source shape."""
from pathlib import Path
import hashlib, math
import bpy, bmesh
from mathutils import Matrix, Vector

SOURCE_BLEND_SHA256 = "660e245812ef56768bc71293bd4c8bc1fd19a63710e16aafc8258a7351cbc35e"

def validate_source(source_path):
    actual=hashlib.sha256(Path(source_path).resolve().read_bytes()).hexdigest()
    if actual!=SOURCE_BLEND_SHA256:
        raise RuntimeError("Whole-body hand requires the verified Human Base Meshes v1.0.0 blend: "+actual)
    return actual


def extract(source_path, calibration):
    source_path=Path(source_path).resolve()
    actual=validate_source(source_path)
    wrist=Vector(calibration["measurements"]["calibration"]["bodyWrist"]["center"])
    axis=(Vector((.403,.039,1.025))-Vector((.322,-.016,1.20))).normalized()
    oldx=axis.cross(Vector((0,1,0))).normalized();oldz=oldx.cross(axis).normalized()
    frame=Matrix(((oldx.x,axis.x,oldz.x,wrist.x),(oldx.y,axis.y,oldz.y,wrist.y),(oldx.z,axis.z,oldz.z,wrist.z),(0,0,0,1)))
    source_to_hand=Matrix(((0,0,-1,0),(0,1,0,0),(1,0,0,0),(0,0,0,1)))@frame.inverted()
    # Engineering landmarks on the actual sculpt, not internal bone imaging.
    landmarks={
        "thumb":[(-.024,.025,0),(-.058,.068,0),(-.078,.088,0),(-.091,.102,0)],
        "index":[(-.030,.090,0),(-.035,.135,0),(-.037,.159,0),(-.038,.173,0)],
        "middle":[(-.004,.093,0),(-.008,.142,0),(-.010,.164,0),(-.010,.180,0)],
        "ring":[(.019,.090,0),(.018,.135,0),(.022,.157,0),(.023,.168,0)],
        "little":[(.035,.080,0),(.037,.114,0),(.044,.131,0),(.045,.140,0)]}
    with bpy.data.libraries.load(str(source_path),link=False) as (_,target):
        target.objects=["GEO-body_male_realistic"]
    hand=target.objects[0]
    if hand is None:raise RuntimeError("Licensed source has no whole-body mesh")
    bpy.context.collection.objects.link(hand);hand.name="WholeBodySourceRightHand"
    hand.location=(0,0,0);hand.rotation_euler=(0,0,0);hand.scale=(1,1,1);hand.animation_data_clear()
    bpy.ops.object.select_all(action="DESELECT");hand.select_set(True);bpy.context.view_layer.objects.active=hand
    for modifier in list(hand.modifiers):bpy.ops.object.modifier_apply(modifier=modifier.name)
    hand.data.transform(Matrix.Rotation(math.pi,4,"Z"));hand.data.update()
    mesh=bmesh.new();mesh.from_mesh(hand.data);original_count=len(mesh.verts)
    bmesh.ops.delete(mesh,geom=[v for v in mesh.verts if v.co.x<.30 or (v.co-wrist).dot(axis)<-.045],context="VERTS")
    wire_before=[{"a":list(e.verts[0].co),"b":list(e.verts[1].co),"faces":len(e.link_faces)}
        for e in mesh.edges if not e.is_manifold and not e.is_boundary]
    bmesh.ops.bisect_plane(mesh,geom=list(mesh.verts)+list(mesh.edges)+list(mesh.faces),dist=1e-7,
        plane_co=wrist-axis*.025,plane_no=axis,clear_inner=True,clear_outer=False)
    loose=[e for e in mesh.edges if not e.link_faces]
    loose_coords=[[list(v.co) for v in e.verts] for e in loose]
    if loose:bmesh.ops.delete(mesh,geom=loose,context="EDGES")
    isolated=[v for v in mesh.verts if not v.link_edges]
    if isolated:bmesh.ops.delete(mesh,geom=isolated,context="VERTS")
    if any(not e.is_manifold and not e.is_boundary for e in mesh.edges):
        raise RuntimeError("Whole-body hand crop left nonmanifold edges")
    boundary=[e for e in mesh.edges if e.is_boundary]
    boundary_vertices={v for e in boundary for v in e.verts}
    if len(boundary)!=48 or not all(sum(e.is_boundary for e in v.link_edges)==2 for v in boundary_vertices):
        raise RuntimeError("Whole-body hand incision changed")
    if max(abs((v.co-wrist).dot(axis)+.025) for v in boundary_vertices)>=1e-6:
        raise RuntimeError("Whole-body hand incision is not at the calibrated plane")
    mesh.to_mesh(hand.data);mesh.free();hand.data.transform(source_to_hand);hand.data.update()
    alignment=Matrix.Rotation(math.radians(8),4,"X");hand.data.transform(alignment);hand.data.update()
    landmarks={k:[list(alignment@Vector(v)) for v in points] for k,points in landmarks.items()}
    report={"source":str(source_path),"sourceSHA256":actual,"sourceObject":"GEO-body_male_realistic","license":"CC0-1.0",
        "scope":"Source-only rigid calibration. Landmarks are engineering choices, not medically labelled joint centers.",
        "sourceVerticesBeforeCrop":original_count,"handVertices":len(hand.data.vertices),"handPolygons":len(hand.data.polygons),
        "landmarks":landmarks,"sourceToCanonical":[list(r) for r in alignment@source_to_hand@Matrix.Rotation(math.pi,4,"Z")],
        "palmAlignmentDegrees":8,"boundary":{"edges":len(boundary),"vertices":len(boundary_vertices),
            "planarAtProximalMM":25,"closedSurface":False,"degreeTwoRim":True,"nonManifoldEdges":0},
        "coarseCutNonManifold":wire_before,"removedWireEdges":loose_coords,"removedIsolatedVertices":len(isolated)}
    return hand,report
