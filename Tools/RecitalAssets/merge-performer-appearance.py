"""Replace visual meshes while retaining a reviewed performer's mechanics.

Run Blender with the reviewed performer.blend already open:
  blender -b performer.blend --python merge-performer-appearance.py -- \
    --donor /path/to/visual-candidate --output-dir /path/to/merged-candidate

The source and donor directories are read-only. Validate the result with
verify-performer-mechanics.py before using earlier mechanical QA results.
"""
import argparse
import hashlib
import importlib.util
import json
import sys
from pathlib import Path

import bpy
import numpy as np

PROTECTED = {"Performer_Hand_l", "Performer_Hand_r", "Performer_Loafer_l", "Performer_Loafer_r"}
VISUAL = [
    "Performer_Brow_l", "Performer_Brow_r", "Performer_Collar",
    "Performer_Cuff_l", "Performer_Cuff_r", "Performer_Eye_l", "Performer_Eye_r",
    "Performer_Hair", "Performer_Skin", "Performer_Sweater", "Performer_Trousers",
]


def skin_source(asset, index, frames, reader):
    """Actual exported surface and four influences, shared by blend and USD."""
    document=asset[0];node=document["nodes"][index];mesh=document["meshes"][node["mesh"]]
    world=np.array(frames[index]);skin=document["skins"][node["skin"]]
    names=[document["nodes"][i]["name"] for i in skin["joints"]]
    points=[];ids=[];weights=[];colors=[]
    identity_presence=["_R1_AUTHOR_VERTEX" in p["attributes"] for p in mesh["primitives"]]
    if any(identity_presence) and not all(identity_presence):
        raise RuntimeError("Incomplete author vertex identities: "+node["name"])
    author_ids=[] if all(identity_presence) else None
    targets=mesh.get("extras",{}).get("targetNames",[])
    morphs={key:[] for key in targets}
    for primitive in mesh["primitives"]:
        attributes=primitive["attributes"]
        if "JOINTS_1" in attributes:raise RuntimeError("Expected one four-influence GLB set")
        p=np.array(reader.accessor(asset,attributes["POSITION"])[1]);points.extend(p)
        if author_ids is not None:
            attribute=attributes["_R1_AUTHOR_VERTEX"];descriptor=document["accessors"][attribute]
            if descriptor["type"]!="SCALAR" or descriptor["componentType"]!=5126 or descriptor.get("normalized",False) or descriptor["count"]!=len(p):
                raise RuntimeError("Invalid author vertex identity accessor: "+node["name"])
            values=np.array(reader.accessor(asset,attribute)[1]).reshape(-1)
            if np.any(values<0) or np.any(values>=2**24) or np.any(values!=np.floor(values)):
                raise RuntimeError("Invalid author vertex ID: "+node["name"])
            author_ids.extend(values.astype(np.int64))
        ids.extend(reader.accessor(asset,attributes["JOINTS_0"])[1])
        weights.extend(reader.accessor(asset,attributes["WEIGHTS_0"])[1])
        if "COLOR_0" in attributes:
            descriptor=document["accessors"][attributes["COLOR_0"]]
            value=np.array(reader.accessor(asset,attributes["COLOR_0"])[1],dtype=float)
            if descriptor.get("normalized"):value/={5121:255,5123:65535}[descriptor["componentType"]]
            colors.extend(value)
        for slot,key in enumerate(targets):
            target=primitive["targets"][slot]
            morphs[key].extend(reader.accessor(asset,target["POSITION"])[1] if "POSITION" in target else np.zeros_like(p))
    points=np.array(points);ids=np.array(ids,dtype=int);weights=np.array(weights)
    if not np.isfinite(weights).all() or np.min(weights)<0 or np.max(np.abs(weights.sum(axis=1)-1))>1e-6:
        raise RuntimeError("Invalid actual GLB weights")
    return {"name":node["name"],"world":world,"localPositions":points,"authorVertexIDs":np.array(author_ids,dtype=np.int64) if author_ids is not None else None,
        "positions":points@world[:3,:3].T+world[:3,3],"jointNames":names,"ids":ids,"weights":weights,
        "influences":[{names[j]:float(w) for j,w in zip(ii,ww) if w>0} for ii,ww in zip(ids,weights)],
        "colors":np.array(colors),"localMorphs":{k:np.array(v) for k,v in morphs.items()},
        "morphs":{k:np.array(v)@world[:3,:3].T for k,v in morphs.items()},
        "inverseBind":np.array(reader.accessor(asset,skin["inverseBindMatrices"])[1]).reshape(-1,4,4).transpose(0,2,1)}


def authoring_skin_records(glb, align=False):
    """Map every exported vertex to the editable surface, optionally align weights."""
    from mathutils import Matrix, Vector
    from mathutils.kdtree import KDTree
    def load(name,filename):
        spec=importlib.util.spec_from_file_location(name,Path(__file__).with_name(filename))
        module=importlib.util.module_from_spec(spec);spec.loader.exec_module(module);return module
    reader=load("performer_skin_reader","verify-performer-mechanics.py")
    generator=load("performer_skin_generator","performer.py")
    asset=reader.load_glb(glb);frames,_=generator.gltf_world_matrices(asset[0])
    to_gltf=Matrix(((1,0,0,0),(0,0,1,0),(0,-1,0,0),(0,0,0,1)))
    bones={b.name for b in bpy.data.objects["PerformerRig"].data.bones}
    records=[];proof={}
    for index,node in enumerate(asset[0]["nodes"]):
        if "mesh" not in node:continue
        row=skin_source(asset,index,frames,reader);obj=bpy.data.objects[row["name"]]
        source=obj.data.shape_keys.key_blocks["Basis"].data if obj.data.shape_keys else obj.data.vertices
        rest=np.array([list(to_gltf@(obj.matrix_world@v.co)) for v in source])
        explicit=row["authorVertexIDs"]
        if explicit is None and obj.data.attributes.get("_R1_AUTHOR_VERTEX") is not None:
            raise RuntimeError("GLB omitted declared author vertex identities: "+row["name"])
        tree=None
        if explicit is not None:
            source_identity=obj.data.attributes.get("_R1_AUTHOR_VERTEX")
            if source_identity is None or source_identity.domain!="POINT" or source_identity.data_type!="FLOAT" or len(source_identity.data)!=len(rest):
                raise RuntimeError("Source author vertex identity layout differs: "+row["name"])
            source_ids=np.empty(len(rest),dtype=np.float32)
            source_identity.data.foreach_get("value",source_ids)
            if not np.array_equal(source_ids,np.arange(len(rest),dtype=np.float32)):
                raise RuntimeError("Source author vertex identity values differ: "+row["name"])
            if np.any(explicit>=len(rest)):
                raise RuntimeError("Author vertex ID is outside source mesh: "+row["name"])
            local=np.c_[rest,np.ones(len(rest))]@np.linalg.inv(row["world"]).T
            if not np.array_equal(local[explicit,:3].astype(np.float32),row["localPositions"].astype(np.float32)):
                raise RuntimeError("Author vertex ID/raw POSITION mismatch: "+row["name"])
        else:
            tree=KDTree(len(rest))
            for i,p in enumerate(rest):tree.insert(Vector(p),i)
            tree.balance()
        names={g.index:g.name for g in obj.vertex_groups}
        old=[{names[g.group]:float(g.weight) for g in v.groups if names[g.group] in bones and g.weight>0} for v in obj.data.vertices]
        mapping=[];canonical={};max_rest=0.;max_weight=0.
        for i,p in enumerate(row["positions"]):
            actual=row["influences"][i]
            if explicit is None:
                options=tree.find_range(Vector(p),.000002)
            else:
                vertex=int(explicit[i]);distance=float(np.linalg.norm(p-rest[vertex]))
                options=[(None,vertex,distance)] if distance<=.000002 else []
            if not options:raise RuntimeError("No authoring correspondence: "+row["name"]+"/"+str(i))
            def difference(hit):
                previous=old[hit[1]]
                return max(abs(previous.get(k,0)-actual.get(k,0)) for k in previous.keys()|actual.keys())
            match=min(options,key=difference);vertex=match[1]
            if vertex in canonical and canonical[vertex]!=actual:
                raise RuntimeError("Split GLB vertex has conflicting skin weights: "+row["name"]+"/"+str(vertex))
            canonical[vertex]=actual;mapping.append(vertex)
            max_rest=max(max_rest,match[2]);max_weight=max(max_weight,difference(match))
        if len(canonical)!=len(rest):raise RuntimeError("Incomplete authoring surface coverage: "+row["name"])
        changed=sum(old[i]!=weights for i,weights in canonical.items())
        if align:
            # glTF drops influences below its export threshold. Save its actual
            # coefficients in blend as well; never change the exported GLB.
            for vertex,weights in canonical.items():
                if old[vertex]==weights:continue
                for name in old[vertex].keys()-weights.keys():obj.vertex_groups[name].remove([vertex])
                for name,value in weights.items():obj.vertex_groups[name].add([vertex],value,"REPLACE")
            for vertex,expected in canonical.items():
                actual={names[g.group]:float(g.weight) for g in obj.data.vertices[vertex].groups if names[g.group] in bones and g.weight>0}
                if actual!=expected:raise RuntimeError("Authoring four-weight alignment failed: "+row["name"])
        row["object"]=obj;row["mapping"]=np.array(mapping);records.append(row)
        proof[row["name"]]={"sourceVertices":len(rest),"exportedVerticesIncludingUVSeams":len(mapping),
            "maxNonzeroAuthoringInfluencesBefore":max(map(len,old)),"maxWeightDifferenceBefore":max_weight,
            "maxRestPositionErrorM":max_rest,"changedVertices":changed if align else 0,
            "weightsAligned":bool(align),"mappingMethod":"explicit author vertex ID" if explicit is not None else "legacy surface and skin weights"}
    if len(records)!=15:raise RuntimeError("Incomplete performer mesh set")
    bpy.context.view_layer.update()
    return records,proof


def verify_authoring_skin_pose(records, bone_worlds=None):
    """Compare all evaluated Blender vertices with the actual GLB four-weight LBS."""
    from mathutils import Matrix
    to_gltf=Matrix(((1,0,0,0),(0,0,1,0),(0,-1,0,0),(0,0,0,1)))
    rig=bpy.data.objects["PerformerRig"];result={}
    if bone_worlds is None:
        bone_worlds={b.name:np.array(to_gltf@rig.matrix_world@b.matrix) for b in rig.pose.bones}
    for row in records:
        obj=row["object"];positions=row["localPositions"].copy()
        for name,delta in row["localMorphs"].items():
            positions+=delta*obj.data.shape_keys.key_blocks[name].value
        points=np.c_[positions,np.ones(len(positions))]
        skin=np.array([bone_worlds[name] for name in row["jointNames"]])@row["inverseBind"]
        expected=np.zeros((len(points),4))
        for slot in range(4):
            expected+=np.einsum("nij,nj->ni",skin[row["ids"][:,slot]],points)*row["weights"][:,slot,None]
        evaluated=obj.evaluated_get(bpy.context.evaluated_depsgraph_get());mesh=evaluated.to_mesh()
        actual=np.array([list(to_gltf@(obj.matrix_world@v.co)) for v in mesh.vertices])[row["mapping"]]
        evaluated.to_mesh_clear();errors=np.linalg.norm(actual-expected[:,:3],axis=1)
        result[row["name"]]={"vertices":len(errors),"maxErrorM":float(np.max(errors)),
            "p99ErrorM":float(np.quantile(errors,.99)),"worstGLBIndex":int(np.argmax(errors))}
    if max(row["maxErrorM"] for row in result.values())>.00001:
        raise RuntimeError("Complete editable skin differs from actual GLB: "+json.dumps(result))
    return result


def export_usd(output, glb):
    """Export the same reviewed four-influence skin, then read the USD contract."""
    import numpy as np
    import tempfile
    from mathutils import Vector
    from mathutils.kdtree import KDTree
    from pxr import Sdf, Tf, Usd, UsdGeom, UsdShade, UsdSkel, Vt
    def load(name, filename):
        spec = importlib.util.spec_from_file_location(name, Path(__file__).with_name(filename))
        module = importlib.util.module_from_spec(spec); spec.loader.exec_module(module)
        return module
    reader = load("performer_glb_reader", "verify-performer-mechanics.py")
    source = load("performer_generator", "performer.py")
    asset = reader.load_glb(glb); document = asset[0]
    frames, _ = source.gltf_world_matrices(document)
    named = {node.get("name"): (index,node) for index,node in enumerate(document["nodes"])}
    usd = output / "performer.usdc"
    # Packed images may share a temporary basename. USD copies by basename;
    # assign unique export names without altering the saved blend or GLB.
    images=set()
    for obj in bpy.context.selected_objects:
        if obj.type!="MESH":continue
        for material in obj.data.materials:
            if not material.use_nodes:continue
            pending=[n for n in material.node_tree.nodes if n.type=="OUTPUT_MATERIAL" and n.is_active_output];seen=set()
            while pending:
                node=pending.pop()
                if node in seen:continue
                seen.add(node)
                if node.type=="TEX_IMAGE" and node.image:images.add(node.image)
                for socket in node.inputs:
                    pending.extend(link.from_node for link in socket.links)
    old_paths={image:image.filepath_raw for image in images};expected_textures={};texture_bytes={}
    temporary=tempfile.TemporaryDirectory(prefix="hp-performer-usd-")
    try:
        for image in images:
            label="".join(c if c.isalnum() or c in "-_" else "_" for c in image.name)
            packed=image.packed_file
            digest=hashlib.sha256(bytes(packed.data) if packed else image.name.encode()).hexdigest()[:12]
            extension=".exr" if image.file_format=="OPEN_EXR" else ".png"
            filename=label+"-"+digest+extension
            source_path=Path(temporary.name)/filename
            if not packed:raise RuntimeError("USD source image must be packed in the reviewed blend: "+image.name)
            source_path.write_bytes(bytes(packed.data))
            image.filepath_raw=str(source_path)
            expected_textures[filename]=image.name
            texture_bytes[filename]=bytes(packed.data)
        bpy.ops.wm.usd_export(filepath=str(usd), selected_objects_only=True,
            export_animation=False, export_materials=True, generate_preview_surface=True,
            export_armatures=True, export_shapekeys=True, convert_scene_units="METERS",
            meters_per_unit=1, relative_paths=True, convert_orientation=True,
            export_global_up_selection="Y", export_global_forward_selection="NEGATIVE_Z",
            overwrite_textures=True)
        # The USD writer can keep the old packed-file name when copying bytes.
        # Material paths above use the unique names; write those exact packed
        # PNG sources explicitly and verify their content after reopening USD.
        (output/"textures").mkdir(exist_ok=True)
        for filename,data in texture_bytes.items():(output/"textures"/filename).write_bytes(data)
    finally:
        for image,filepath in old_paths.items():image.filepath_raw=filepath
        temporary.cleanup()
    stage = Usd.Stage.Open(str(usd)); xforms = UsdGeom.XformCache()
    assert UsdGeom.GetStageUpAxis(stage) == "Y" and UsdGeom.GetStageMetersPerUnit(stage) == 1
    skeletons = [UsdSkel.Skeleton(p) for p in stage.Traverse() if p.IsA(UsdSkel.Skeleton)]
    assert len(skeletons) == 1
    skeleton = skeletons[0]; joints = list(skeleton.GetJointsAttr().Get())
    joint_names = [str(name).split("/")[-1] for name in joints]
    assert len(joints) == 61 and len(set(joint_names)) == 61
    assert UsdSkel.Topology(joints).Validate()[0]
    skeleton_world = np.array(xforms.GetLocalToWorldTransform(skeleton.GetPrim()))
    bind = np.array(skeleton.GetBindTransformsAttr().Get())
    joint_error = max(float(np.max(np.abs((matrix @ skeleton_world).T - np.array(frames[named[name][0]]))))
        for name,matrix in zip(joint_names,bind))
    if joint_error > .00001: raise RuntimeError("USD joint world frame differs from actual GLB: "+str(joint_error))
    report = {"sourceGlbSha256":hashlib.sha256(glb.read_bytes()).hexdigest(),
        "upAxis":"Y","metresPerUnit":1,"joints":joints,"maxJointWorldCoefficientError":joint_error,
        "weightPolicy":"Actual exported GLB four-influence weights, remapped by joint name and corresponding world surface",
        "meshes":{},"blendShapeChannels":{},"vertexColors":{}}
    mesh_records = []
    for prim in stage.Traverse():
        if not prim.IsA(UsdGeom.Mesh): continue
        name = str(prim.GetParent().GetName())
        if name not in named: raise RuntimeError("Unmatched USD mesh: "+str(prim.GetPath()))
        index,node = named[name]
        source_skin=skin_source(asset,index,frames,reader)
        positions=source_skin["positions"];influences=source_skin["influences"]
        colors=source_skin["colors"];morphs=source_skin["morphs"]
        search=KDTree(len(positions))
        for i,p in enumerate(positions): search.insert(Vector(p),i)
        search.balance()
        geometry=UsdGeom.Mesh(prim); binding=UsdSkel.BindingAPI(prim)
        mesh_world=np.array(xforms.GetLocalToWorldTransform(prim))
        points=np.array(geometry.GetPointsAttr().Get())
        world=points@mesh_world[:3,:3]+mesh_world[3,:3]
        old_indices=binding.GetJointIndicesPrimvar();old_weights=binding.GetJointWeightsPrimvar()
        slots=old_indices.GetElementSize()
        old_i=np.array(old_indices.Get()).reshape(len(points),slots)
        old_w=np.array(old_weights.Get()).reshape(len(points),slots)
        local_joints=list(binding.GetJointsAttr().Get() or joints)
        local_names=[str(j).split("/")[-1] for j in local_joints]
        explicit=source_skin["authorVertexIDs"]
        identity=UsdGeom.PrimvarsAPI(prim).GetPrimvar("_R1_AUTHOR_VERTEX")
        if bool(identity)!=(explicit is not None):
            raise RuntimeError("USD/GLB author vertex identity presence differs: "+name)
        source_by_id={};usd_ids=None
        if explicit is not None:
            usd_ids=np.array(identity.ComputeFlattened(),dtype=float)
            source_object=bpy.data.objects[name]
            author=source_object.data.shape_keys.key_blocks["Basis"].data if source_object.data.shape_keys else source_object.data.vertices
            if identity.GetInterpolation()!="vertex" or usd_ids.shape!=(len(points),) or not np.isfinite(usd_ids).all() or np.any(usd_ids!=np.floor(usd_ids)) or np.any(usd_ids<0) or np.any(usd_ids>=len(author)):
                raise RuntimeError("Invalid USD author vertex identities: "+name)
            usd_ids=usd_ids.astype(np.int64)
            if set(usd_ids)!=set(explicit):
                raise RuntimeError("USD author vertex identity coverage differs: "+name)
            author_points=np.array([list(v.co)for v in author])
            if not np.array_equal(points.astype(np.float32),author_points[usd_ids].astype(np.float32)):
                raise RuntimeError("USD author vertex ID/raw point mismatch: "+name)
            for source_index,author_id in enumerate(explicit):
                if author_id in source_by_id:
                    previous=source_by_id[author_id]
                    if not np.array_equal(positions[previous],positions[source_index]) or influences[previous]!=influences[source_index] or any(not np.array_equal(values[previous],values[source_index])for values in morphs.values()) or (len(colors) and not np.array_equal(colors[previous],colors[source_index])):
                        raise RuntimeError("Split GLB author vertex has conflicting copied data: "+name)
                else:source_by_id[author_id]=source_index
        mapped=[];new_i=[];new_w=[];max_position=0.;max_weight=0.
        for vertex,position in enumerate(world):
            if usd_ids is None:
                candidates=search.find_range(Vector(position),.000002)
            else:
                source_index=source_by_id[usd_ids[vertex]];distance=float(np.linalg.norm(position-positions[source_index]))
                candidates=[(None,source_index,distance)] if distance<=.000002 else []
            if not candidates: raise RuntimeError("USD surface differs from GLB: "+name+"/"+str(vertex))
            retained=sorted(zip(old_i[vertex],old_w[vertex]),key=lambda pair:-pair[1])[:4]
            total=sum(w for _,w in retained)
            old={local_names[int(j)]:float(w/total) for j,w in retained if w>0}
            def mismatch(candidate):
                actual=influences[candidate[1]]
                return max(abs(old.get(j,0)-actual.get(j,0)) for j in old.keys()|actual.keys())
            match=min(candidates,key=mismatch);error=mismatch(match)
            if error>.001: raise RuntimeError("USD/GLB surface correspondence has different skin assignment: "+name+"/"+str(vertex)+" "+str(error))
            mapped.append(match[1]);max_position=max(max_position,match[2]);max_weight=max(max_weight,error)
            actual=list(influences[match[1]].items())
            new_i.extend([joint_names.index(j) for j,w in actual]+[0]*(4-len(actual)))
            new_w.extend([w for j,w in actual]+[0.]*(4-len(actual)))
        # Blender exports the Tint primvar, but may omit its VERTEX_COLOR shader
        # connection. Author the actual GLB linear RGB as standard displayColor
        # and connect only the materials whose reviewed base color uses it.
        color_bindings=[]
        for material in bpy.data.objects[name].data.materials:
            if not material.use_nodes:continue
            principled=next((n for n in material.node_tree.nodes if n.type=="BSDF_PRINCIPLED"),None)
            links=list(principled.inputs["Base Color"].links) if principled else []
            if links and links[0].from_node.type=="VERTEX_COLOR":
                color_bindings.append((Tf.MakeValidIdentifier(material.name),links[0].from_node.layer_name))
        if color_bindings:
            if len(colors)!=len(positions):raise RuntimeError("Incomplete GLB vertex color surface: "+name)
            actual_color=np.array(colors)[mapped,:3]
            primvars=UsdGeom.PrimvarsAPI(prim)
            source_layers={layer for _,layer in color_bindings}
            for layer in source_layers:
                source_color=primvars.GetPrimvar(layer)
                if not source_color or source_color.GetInterpolation()!="vertex":
                    raise RuntimeError("Reviewed vertex-color layer was not exported: "+name+"/"+layer)
                difference=float(np.max(np.abs(np.array(source_color.ComputeFlattened())[:,:3]-actual_color)))
                if difference>1/65535+.000002:raise RuntimeError("USD vertex colors disagree with GLB: "+name)
            color_var=primvars.CreatePrimvar("displayColor",Sdf.ValueTypeNames.Color3fArray,UsdGeom.Tokens.vertex)
            color_var.Set(Vt.Vec3fArray.FromNumpy(actual_color.astype(np.float32)))
            bound={}
            for owner in [prim,*[p for p in prim.GetChildren() if p.IsA(UsdGeom.Subset)]]:
                material,_=UsdShade.MaterialBindingAPI(owner).ComputeBoundMaterial()
                if material:bound[str(material.GetPrim().GetName())]=material
            linked=[]
            for material_name,_ in color_bindings:
                if material_name not in bound:raise RuntimeError("Missing USD colored material binding: "+material_name)
                material=bound[material_name];surface=material.ComputeSurfaceSource()[0]
                if not surface or surface.GetIdAttr().Get()!="UsdPreviewSurface":
                    raise RuntimeError("USD colored material lacks PreviewSurface: "+material_name)
                color_reader=UsdShade.Shader.Define(stage,material.GetPath().AppendChild("ReviewedVertexColor"))
                color_reader.CreateIdAttr("UsdPrimvarReader_float3")
                color_reader.CreateInput("varname",Sdf.ValueTypeNames.Token).Set("displayColor")
                color_reader.CreateOutput("result",Sdf.ValueTypeNames.Float3)
                surface.CreateInput("diffuseColor",Sdf.ValueTypeNames.Color3f).ConnectToSource(color_reader.ConnectableAPI(),"result")
                linked.append(str(surface.GetPath()))
            report["vertexColors"][name]={"vertices":len(actual_color),"primvar":"displayColor",
                "sourceLayers":sorted(source_layers),"sourceGlbMaxDifference":difference,"materials":linked}
        binding.GetJointsAttr().Set(joints)
        old_indices.SetElementSize(4);old_weights.SetElementSize(4)
        old_indices.Set(Vt.IntArray(new_i));old_weights.Set(Vt.FloatArray(new_w))
        shapes={}
        for channel,path in zip(binding.GetBlendShapesAttr().Get() or [],binding.GetBlendShapeTargetsRel().GetTargets()):
            shape=UsdSkel.BlendShape(stage.GetPrimAtPath(path));canonical=str(path).split("/")[-1]
            if canonical not in morphs: raise RuntimeError("Unknown USD blend shape: "+str(path))
            offsets=np.zeros_like(points);ids=shape.GetPointIndicesAttr().Get()
            values=np.array(shape.GetOffsetsAttr().Get())
            if ids is None or not len(ids):offsets[:]=values
            else:offsets[np.array(ids,dtype=int)]=values
            target=np.array(morphs[canonical])[mapped]
            error=float(np.max(np.linalg.norm(offsets@mesh_world[:3,:3]-target,axis=1)))
            if error>.000002:raise RuntimeError("USD blend-shape geometry differs: "+str(path))
            shapes[str(channel)]={"canonical":canonical,"path":str(path),"maxWorldOffsetErrorM":error}
        report["meshes"][name]={"path":str(prim.GetPath()),"vertices":len(points),"sourceInfluencesPerVertex":slots,
            "exportedInfluencesPerVertex":4,"maxWorldRestSurfaceErrorM":max_position,
            "mappingMethod":"explicit author vertex ID" if explicit is not None else "legacy surface and skin weights",
            "maxPreAlignmentTopFourWeightDifference":max_weight,"blendShapes":shapes}
        report["blendShapeChannels"][name]={channel:entry["canonical"] for channel,entry in shapes.items()}
        mesh_records.append((prim.GetPath(),world,np.array(new_i),np.array(new_w),actual_color if color_bindings else None))
    if len(mesh_records)!=15:raise RuntimeError("Incomplete USD performer mesh set")
    stage.GetRootLayer().Save()
    # Reopen the saved file and exercise the actual UsdSkel evaluation path.
    stage=Usd.Stage.Open(str(usd));cache=UsdSkel.Cache()
    skeleton=UsdSkel.Skeleton.Get(stage,skeleton.GetPath())
    root=UsdSkel.Root.Find(skeleton.GetPrim());cache.Populate(root,Usd.PrimDefaultPredicate)
    query=cache.GetSkelQuery(skeleton)
    transforms=query.ComputeSkinningTransforms(Usd.TimeCode.Default())
    if not transforms:raise RuntimeError("USD skeleton has no evaluable rest transforms")
    max_skinned=0.
    for path,expected,expected_indices,expected_weights,expected_color in mesh_records:
        prim=stage.GetPrimAtPath(path);points=UsdGeom.Mesh(prim).GetPointsAttr().Get()
        binding=UsdSkel.BindingAPI(prim)
        if expected_color is not None:
            actual_color=np.array(UsdGeom.PrimvarsAPI(prim).GetPrimvar("displayColor").Get())
            if not np.array_equal(actual_color,expected_color.astype(np.float32)):
                raise RuntimeError("Saved USD displayColor differs from actual GLB: "+str(path))
            name=str(prim.GetParent().GetName())
            for material_path in report["vertexColors"][name]["materials"]:
                surface=UsdShade.Shader.Get(stage,material_path)
                connection=surface.GetInput("diffuseColor").GetConnectedSource()
                if not connection or UsdShade.Shader(connection[0].GetPrim()).GetInput("varname").Get()!="displayColor":
                    raise RuntimeError("Saved USD vertex-color shader is disconnected: "+material_path)
        if not np.array_equal(binding.GetJointIndicesPrimvar().Get(),expected_indices) or not np.array_equal(binding.GetJointWeightsPrimvar().Get(),expected_weights):
            raise RuntimeError("Saved USD skin differs from exact GLB weight mapping: "+str(path))
        if not cache.GetSkinningQuery(prim).ComputeSkinnedPoints(transforms,points):
            raise RuntimeError("USD skinning evaluation failed: "+str(path))
        actual=np.array(points)@skeleton_world[:3,:3]+skeleton_world[3,:3]
        error=float(np.max(np.linalg.norm(actual-expected,axis=1)));max_skinned=max(max_skinned,error)
        if error>.00001:raise RuntimeError("USD neutral skin surface changed: "+str(path)+" "+str(error))
    textures={}
    for prim in stage.Traverse():
        for attribute in prim.GetAttributes():
            if str(attribute.GetTypeName())!="asset":continue
            value=attribute.Get()
            if value and value.path:
                path=Path(value.resolvedPath) if value.resolvedPath else output/value.path
                if not path.is_file():raise RuntimeError("Missing USD texture: "+str(path))
                textures[value.path]=hashlib.sha256(path.read_bytes()).hexdigest()
    report["maxActualUsdSkelNeutralSurfaceErrorM"]=max_skinned
    report["savedJointIndicesAndWeightsExactlyMatchGlb"]=True
    absent=set(expected_textures)-{Path(path).name for path in textures}
    if absent:raise RuntimeError("USD omitted connected material textures: "+str(sorted(absent)))
    for filename,data in texture_bytes.items():
        actual=next(value for path,value in textures.items() if Path(path).name==filename)
        if actual!=hashlib.sha256(data).hexdigest():raise RuntimeError("USD texture bytes differ from reviewed packed image: "+filename)
    report["textures"]=textures
    report["connectedImageSources"]=expected_textures
    report["usdSha256"]=hashlib.sha256(usd.read_bytes()).hexdigest()
    report["scope"]="Actual USD skeleton, all mesh weights, rest skin evaluation, morph offsets and connected vertex colors compared to GLB; referenced texture bytes checked against the reviewed blend. Animation playback and rendering in RealityKit remain separate."
    (output/"performer-usd-validation.json").write_text(json.dumps(report,indent=2)+"\n")
    return report


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--donor", required=True)
    parser.add_argument("--output-dir", required=True)
    parser.add_argument("--refine-hands", action="store_true",
                        help="Bake hand optical materials on the original reviewed UV map")
    parser.add_argument("--refine-surfaces", action="store_true", help="Refine reviewed facial zones and matte woven cloth, without geometry changes")
    parser.add_argument("--usd", action="store_true", help="Export and validate the matching USD skeleton, skin and blend shapes")
    args = parser.parse_args(sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else [])
    reference = Path(bpy.data.filepath).resolve().parent
    donor = Path(args.donor).expanduser().resolve()
    output = Path(args.output_dir).expanduser().resolve()
    if output in (reference, donor):
        raise RuntimeError("Output must be separate from the reviewed source and visual donor")
    metadata = json.loads((reference / "performer-rig.json").read_text())
    reference_records, _ = authoring_skin_records(reference / "performer.glb", align=False)
    identity_presence = [row["authorVertexIDs"] is not None for row in reference_records]
    del reference_records
    if any(identity_presence) and not all(identity_presence):
        raise RuntimeError("Incomplete reference author vertex identities")
    has_author_ids = bool(identity_presence) and all(identity_presence)
    declared_identity = metadata.get("authorVertexAttribute")
    if declared_identity is not None and (declared_identity != "_R1_AUTHOR_VERTEX" or not has_author_ids):
        raise RuntimeError("Reference metadata does not match its author vertex identities")
    spec=importlib.util.spec_from_file_location("performer_metadata",Path(__file__).with_name("performer.py"))
    generator=importlib.util.module_from_spec(spec);spec.loader.exec_module(generator)
    generator.label_motion_contract(metadata)
    donor_metadata = json.loads((donor / "performer-rig.json").read_text())
    if metadata["coordinateSystem"] != donor_metadata["coordinateSystem"]:
        raise RuntimeError("Visual donor uses a different coordinate system")
    for side in ("left", "right"):
        if metadata["hands"][side]["calibration"] != donor_metadata["hands"][side]["calibration"]:
            raise RuntimeError("Visual donor uses a different hand calibration")
    for name, bone in metadata["bones"].items():
        other = donor_metadata["bones"][name]
        error = max(abs(a-b) for key in ("headWorld", "tailWorld")
                    for a, b in zip(bone[key], other[key]))
        matrix_error = max(abs(a-b) for a, b in zip(bone["restWorldMatrix"], other["restWorldMatrix"]))
        if error > .00001 or matrix_error > .0001:
            raise RuntimeError("Visual donor has a different joint frame: " + name)
    rig = bpy.data.objects["PerformerRig"]
    if donor == reference:
        if not set(VISUAL).issubset({obj.name for obj in bpy.context.scene.objects if obj.type == "MESH"}):
            raise RuntimeError("Visual donor is incomplete")
    else:
        for obj in list(bpy.context.scene.objects):
            if obj.type == "MESH" and obj.name not in PROTECTED:
                bpy.data.objects.remove(obj, do_unlink=True)
        with bpy.data.libraries.load(str(donor / "performer.blend"), link=False) as (source, target):
            if not set(VISUAL).issubset(source.objects):
                raise RuntimeError("Visual donor is incomplete")
            target.objects = VISUAL
        for obj in target.objects:
            if obj is None:
                raise RuntimeError("Unable to load visual donor")
            bpy.context.collection.objects.link(obj)
            matrix = obj.matrix_world.copy()
            obj.parent = rig
            obj.matrix_world = matrix
            for modifier in obj.modifiers:
                if modifier.type == "ARMATURE":
                    modifier.object = rig
        # Appended visual objects may bring their donor armature as a dependency.
        for obj in list(bpy.data.objects):
            if obj.type == "ARMATURE" and obj != rig:
                bpy.data.objects.remove(obj, do_unlink=True)
    hand_optics = None
    surface_optics = None
    if args.refine_hands or args.refine_surfaces:
        spec = importlib.util.spec_from_file_location("performer_surfaces", Path(__file__).with_name("refine_performer_surfaces.py"))
        surfaces = importlib.util.module_from_spec(spec)
        spec.loader.exec_module(surfaces)
        if args.refine_hands:
            hand_optics = surfaces.refine_hands(rig, {
                side: bpy.data.objects["Performer_Hand_" + side] for side in ("l", "r")})
        if args.refine_surfaces:
            surface_optics = surfaces.refine_face_and_cloth(rig)
    objects = [obj for obj in bpy.context.scene.objects if obj.type == "MESH"]
    if has_author_ids:
        metadata["authorVertexAttribute"] = generator.stamp_author_vertex_ids(objects)
    else:
        for obj in objects:
            attribute = obj.data.attributes.get("_R1_AUTHOR_VERTEX")
            if attribute is not None:
                obj.data.attributes.remove(attribute)
        metadata.pop("authorVertexAttribute", None)
    bpy.ops.object.select_all(action="DESELECT")
    rig.select_set(True)
    bpy.context.view_layer.objects.active = rig
    for obj in objects:
        obj.select_set(True)
    output.mkdir(parents=True, exist_ok=True)
    bpy.context.preferences.filepaths.save_version = 0
    glb = output / "performer.glb"
    bpy.ops.export_scene.gltf(
        filepath=str(glb), export_format="GLB", use_selection=True,
        export_yup=True, export_apply=False, export_animations=False, export_tangents=False,
        export_extras=True, export_attributes=has_author_ids, export_morph=True, export_skins=True,
    )
    glb_digest=hashlib.sha256(glb.read_bytes()).hexdigest()
    # Preserve the source coefficients that produced this GLB. Persisting its
    # normalized export weights would normalize them again on the next export.
    bpy.ops.wm.save_as_mainfile(filepath=str(output / "performer.blend"))
    skin_records,skin_alignment=authoring_skin_records(glb,align=True)
    neutral_skin=verify_authoring_skin_pose(skin_records)
    if hashlib.sha256(glb.read_bytes()).hexdigest()!=glb_digest:
        raise RuntimeError("Authoring skin alignment changed the actual GLB")
    (output/"performer-blend-skin-validation.json").write_text(json.dumps({
        "sourceGlbSha256":glb_digest,"blendSha256":hashlib.sha256((output/"performer.blend").read_bytes()).hexdigest(),
        "scope":"Saved editable blend retains its source coefficients for exact GLB regeneration; the alignment below exists only in this validation and optional USD-export process. All source and exported vertices are mapped. Nonneutral motion is checked separately.",
        "alignment":skin_alignment,"neutral":neutral_skin},indent=2)+"\n")
    if args.usd:
        export_usd(output, glb)
    metadata["stats"] = {
        "meshObjects": len(objects),
        "vertices": sum(len(obj.data.vertices) for obj in objects),
        "triangles": sum(sum(len(face.vertices)-2 for face in obj.data.polygons) for obj in objects),
        "glbBytes": glb.stat().st_size,
    }
    metadata["appearance"] = {
        "source": "Authored Blender CC0 face, garments and short hair",
        "mechanicalReferenceSha256": hashlib.sha256((reference / "performer.glb").read_bytes()).hexdigest(),
        "donorSha256": hashlib.sha256((donor / "performer.glb").read_bytes()).hexdigest(),
        "preserved": ["all bones", "hand POSITION/NORMAL/JOINTS/WEIGHTS/indices", "both shoe meshes and skins", "contact markers"],
        "handOpticalChanges": ["original-UV baseColorTexture", "metallicRoughnessTexture", "normalTexture", "hand materials"] if hand_optics else [],
        "surfaceOpticalChanges": ["face COLOR_0 and original-UV roughness", "matte fabric materials and original-UV woven normal/roughness"] if surface_optics else [],
    }
    (output / "performer-rig.json").write_text(json.dumps(metadata, indent=2) + "\n")
    if hand_optics:
        (output / "hand-optics.json").write_text(json.dumps(hand_optics, indent=2) + "\n")
    if surface_optics:
        (output / "surface-optics.json").write_text(json.dumps(surface_optics, indent=2) + "\n")
    print("APPEARANCE_MERGE " + json.dumps({
        "sha256": hashlib.sha256(glb.read_bytes()).hexdigest(), "stats": metadata["stats"],
    }), flush=True)


if __name__ == "__main__":
    main()
