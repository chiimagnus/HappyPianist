import bpy,sys,math
import numpy as np
from pathlib import Path
from mathutils import Vector
from mathutils.bvhtree import BVHTree

def fit_beanie_hair(hair, cap, center=(0,-.005,1.623), brim=(.00069844,-.709279,1.58006562)):
    DG=bpy.context.evaluated_depsgraph_get()
    backing=cap.evaluated_get(DG)
    shell=backing.to_mesh()
    shell.calc_loop_triangles()
    cap_dw=[backing.matrix_world@v.co for v in shell.vertices]
    cap_tr=[tuple(t.vertices) for t in shell.loop_triangles]
    backing.to_mesh_clear()
    cap_tree=BVHTree.FromPolygons(cap_dw,cap_tr,all_triangles=True)
    body=bpy.data.objects['Fitted body'].evaluated_get(DG)
    skin=body.to_mesh()
    skin.calc_loop_triangles()
    skin_pos=[body.matrix_world@v.co for v in skin.vertices]
    skin_tri=[tuple(t.vertices) for t in skin.loop_triangles if max(skin_pos[i].z for i in t.vertices)>1.48]
    skin_tree=BVHTree.FromPolygons(skin_pos,skin_tri,all_triangles=True)
    body.to_mesh_clear()
    hair_to_world=hair.matrix_world.copy(); world_to_hair=hair_to_world.inverted()
    def hair_points(): return [hair_to_world@v.co for v in hair.data.vertices]
    hair.data.calc_loop_triangles(); tr=[tuple(t.vertices) for t in hair.data.loop_triangles]
    origin=Vector(center)
    def h(p): return p.z - (brim[0]*p.x+brim[1]*p.y+brim[2])
    def intersecting(pts):
        overlap=BVHTree.FromPolygons(pts,tr,all_triangles=True).overlap(cap_tree)
        rows=set(i for i,j in overlap)
        high=sum(min(h(pts[v]) for v in tr[i])>.010 for i in rows)
        above=sum(sum(h(pts[v]) for v in tr[i])/3>.006 for i in rows)
        return len(rows), high, above
    old=hair_points()
    before=intersecting(old)
    shifts=[]; skipped=[]
    for v,p in zip(hair.data.vertices,old):
        # Important: permit the original strands to leave under the actual cuff.
        rise=h(p)
        if rise<=-.016: continue
        t=max(0.0,min(1.0,(rise+.016)/.015))
        weight=t*t*(3-2*t)
        d=p-origin;r=d.length
        if r<=.001: continue
        ray=d/r
        loc,n,idx,dist=cap_tree.ray_cast(origin,ray,.25)
        # The two beanie skins overlap in some cuff directions; the inside hit is intentional.
        skin_point,_,_,skin_radius=skin_tree.ray_cast(origin,ray,.25)
        if loc is None and skin_point is None:
            if rise>.008: skipped.append(tuple(p))
            continue
        # Hide behind the knitted fabric even at valleys or a folded seam.
        # When the open rim has no exact ray hit, use the underlying scalp.
        goal=dist-.011 if loc is not None else skin_radius+.0025
        if skin_point is not None:
            goal=max(goal,skin_radius+.0015)
        push=max(0.0,r-goal)*weight
        if push<1e-7: continue
        q=p-ray*push; v.co=world_to_hair@q
        shifts.append((push,rise))
    hair.data.update()
    new=hair_points()
    after=intersecting(new)
    print("GROOM_FIT", {"before_crossed_faces/above_10mm_all_verts/above_6mm_centroid":before,"after":after,
        "sources":len(old),"moved":len(shifts),"above_rim_missed":len(skipped),
        "max_shift_mm":1000*max([a for a,b in shifts],default=0),
        "protected_vertices":sum(h(p)<=-.016 for p in old),
        "protected_vertices_identical":all(tuple(p)==tuple(q) for p,q in zip(old,new) if h(p)<=-.016)})
    return before,after
