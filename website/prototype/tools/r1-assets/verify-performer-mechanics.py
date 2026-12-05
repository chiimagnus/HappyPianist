"""Compare reviewed hand, shoe and skeletal glTF data after visual-only edits.

Usage: python3 verify-performer-mechanics.py REFERENCE_DIR CANDIDATE_DIR [--allow-hand-optics]
The default scope freezes hands, shoes and all bones. --allow-surface-optics
checks every mesh and morph, exempting only face color and named materials.
Embedded texture bytes are resolved before comparing materials.
No third-party packages are required.
"""
import argparse
import hashlib
import json
import struct
from pathlib import Path

PROTECTED = ("Performer_Hand_l", "Performer_Hand_r", "Performer_Loafer_l", "Performer_Loafer_r")
FORMATS = {5121: ("B", 1), 5123: ("H", 2), 5125: ("I", 4), 5126: ("f", 4)}
WIDTHS = {"SCALAR": 1, "VEC2": 2, "VEC3": 3, "VEC4": 4, "MAT4": 16}
TRANSFORMS = ("translation", "rotation", "scale", "matrix")


def load_glb(path):
    raw = path.read_bytes()
    length = struct.unpack_from("<I", raw, 12)[0]
    return json.loads(raw[20:20+length]), raw[28+length:]


def accessor(asset, index):
    document, binary = asset
    item = document["accessors"][index]
    fmt, size = FORMATS[item["componentType"]]
    width = WIDTHS[item["type"]]
    span = size * width
    if "bufferView" in item:
        view = document["bufferViews"][item["bufferView"]]
        start = view.get("byteOffset", 0) + item.get("byteOffset", 0)
        stride = view.get("byteStride", span)
        raw = bytearray(b"".join(binary[start+i*stride:start+i*stride+span] for i in range(item["count"])))
    else:
        raw = bytearray(item["count"] * span)
    if "sparse" in item:
        sparse = item["sparse"]
        indices, values = sparse["indices"], sparse["values"]
        index_fmt, index_size = FORMATS[indices["componentType"]]
        index_start = document["bufferViews"][indices["bufferView"]].get("byteOffset", 0) + indices.get("byteOffset", 0)
        value_start = document["bufferViews"][values["bufferView"]].get("byteOffset", 0) + values.get("byteOffset", 0)
        for i in range(sparse["count"]):
            vertex = struct.unpack_from("<"+index_fmt, binary, index_start+i*index_size)[0]
            raw[vertex*span:(vertex+1)*span] = binary[value_start+i*span:value_start+(i+1)*span]
    raw = bytes(raw)
    return raw, [struct.unpack_from("<"+fmt*width, raw, i*span) for i in range(item["count"])]


def parents(document):
    return {document["nodes"][child]["name"]: node.get("name")
            for node in document["nodes"] for child in node.get("children", [])}


def material_signature(asset, material):
    """Ignore authoring names, resolve embedded texture bytes instead of indices."""
    if material is None:
        return None
    document,binary=asset
    def convert(value):
        if isinstance(value,list):return [convert(item) for item in value]
        if not isinstance(value,dict):return value
        result={}
        for key,item in value.items():
            if key=="name":continue
            if key.endswith("Texture") and isinstance(item,dict) and "index" in item:
                texture=document["textures"][item["index"]]
                image=document["images"][texture["source"]]
                if "bufferView" in image:
                    view=document["bufferViews"][image["bufferView"]];start=view.get("byteOffset",0)
                    source={"mimeType":image["mimeType"],"sha256":hashlib.sha256(binary[start:start+view["byteLength"]]).hexdigest()}
                else:source={"uri":image.get("uri")}
                result[key]={k:convert(v) for k,v in item.items() if k!="index"}
                result[key]["source"]=source
                result[key]["sampler"]=document.get("samplers",[])[texture["sampler"]] if "sampler" in texture else {}
            else:result[key]=convert(item)
        return result
    return convert(material)


def compare(reference, candidate, allow_hand_optics=False, allow_surface_optics=False, allow_limit_metadata_relabel=False, allow_sweater_surface=False, allow_footwear_uv_normalization=False):
    a, b = load_glb(reference / "performer.glb"), load_glb(candidate / "performer.glb")
    old = {node.get("name"): node for node in a[0]["nodes"]}
    new = {node.get("name"): node for node in b[0]["nodes"]}
    old_meta = json.loads((reference / "performer-rig.json").read_text())
    new_meta = json.loads((candidate / "performer-rig.json").read_text())
    full_check=allow_surface_optics or allow_sweater_surface or allow_footwear_uv_normalization
    protected = tuple(name for name,node in old.items() if "mesh" in node) if full_check else PROTECTED
    allowed_materials = {"Performer_Hand_l", "Performer_Hand_r"} if allow_hand_optics else set()
    if allow_surface_optics:
        allowed_materials |= {"Performer_Skin", "Performer_Sweater", "Performer_Trousers", "Performer_Collar", "Performer_Cuff_l", "Performer_Cuff_r"}
    if allow_sweater_surface:allowed_materials.add("Performer_Sweater")
    if full_check:
        if set(protected) != {name for name,node in new.items() if "mesh" in node}:
            raise ValueError("Full candidate mesh set changed")
    report = {
        "referenceSha256": hashlib.sha256((reference / "performer.glb").read_bytes()).hexdigest(),
        "referenceRigSha256": hashlib.sha256((reference / "performer-rig.json").read_bytes()).hexdigest(),
        "candidateRigSha256": hashlib.sha256((candidate / "performer-rig.json").read_bytes()).hexdigest(),
        "candidateSha256": hashlib.sha256((candidate / "performer.glb").read_bytes()).hexdigest(),
        "allowedOpticalChanges": {"materials":sorted(allowed_materials), "attributes":(["Performer_Skin/COLOR_0"] if allow_surface_optics else [])+(["Performer_Loafer_l/TEXCOORD_n","Performer_Loafer_r/TEXCOORD_n"] if allow_footwear_uv_normalization else [])},
        "allMeshesChecked":full_check,
        "allowedGarmentSurfaceChanges":{"Performer_Sweater":["POSITION","NORMAL","shape-dependent triangle diagonals"]} if allow_sweater_surface else {},
        "meshes": {},
    }
    for name in protected:
        left, right = old[name], new[name]
        source = a[0]["meshes"][left["mesh"]]["primitives"]
        target = b[0]["meshes"][right["mesh"]]["primitives"]
        source_skin, target_skin = a[0]["skins"][left["skin"]], b[0]["skins"][right["skin"]]
        source_joints = [a[0]["nodes"][index]["name"] for index in source_skin["joints"]]
        target_joints = [b[0]["nodes"][index]["name"] for index in target_skin["joints"]]
        differences, optical_differences, material_differences, garment_differences = [], [], [], []
        max_position_difference = 0.
        if len(source) != len(target):
            differences.append("primitive count")
        for number, (x, y) in enumerate(zip(source, target)):
            if accessor(a, x["indices"])[0] != accessor(b, y["indices"])[0]:
                old_index,new_index=a[0]["accessors"][x["indices"]],b[0]["accessors"][y["indices"]]
                garment_indices=allow_sweater_surface and name=="Performer_Sweater" and all(old_index.get(k)==new_index.get(k) for k in ("count","componentType","type"))
                (garment_differences if garment_indices else differences).append(f"{number}/indices")
            for attribute in x["attributes"].keys() | y["attributes"].keys():
                garment_surface=allow_sweater_surface and name=="Performer_Sweater" and attribute in ("POSITION","NORMAL")
                footwear_uv=allow_footwear_uv_normalization and name in ("Performer_Loafer_l","Performer_Loafer_r") and attribute.startswith("TEXCOORD_")
                target_list = garment_differences if garment_surface else optical_differences if footwear_uv or (allow_surface_optics and name == "Performer_Skin" and attribute == "COLOR_0") else differences
                if attribute not in x["attributes"] or attribute not in y["attributes"]:
                    (differences if garment_surface else target_list).append(f"{number}/{attribute} added or removed")
                    continue
                sx, sy = accessor(a, x["attributes"][attribute]), accessor(b, y["attributes"][attribute])
                schema = ("componentType", "type", "count", "normalized")
                ax, ay = a[0]["accessors"][x["attributes"][attribute]], b[0]["accessors"][y["attributes"][attribute]]
                schema_changed=any(ax.get(key) != ay.get(key) for key in schema)
                if sx[0] != sy[0] or schema_changed:
                    (differences if garment_surface and schema_changed else target_list).append(f"{number}/{attribute}")
                if attribute == "POSITION" and len(sx[1]) == len(sy[1]):
                    max_position_difference = max(max_position_difference,
                        max(abs(v-w) for row, other in zip(sx[1], sy[1]) for v, w in zip(row, other)))
            old_targets,new_targets=x.get("targets",[]),y.get("targets",[])
            if len(old_targets)!=len(new_targets): differences.append(f"{number}/morph count")
            for target_index,(u,v) in enumerate(zip(old_targets,new_targets)):
                for attribute in u.keys()|v.keys():
                    if attribute not in u or attribute not in v or accessor(a,u[attribute])[0]!=accessor(b,v[attribute])[0]:
                        differences.append(f"{number}/morph {target_index}/{attribute}")
            source_material = a[0].get("materials", [])[x["material"]] if "material" in x else None
            target_material = b[0].get("materials", [])[y["material"]] if "material" in y else None
            if material_signature(a,source_material) != material_signature(b,target_material):
                material_differences.append(f"{number}/material")
            if allow_footwear_uv_normalization and name in ("Performer_Loafer_l","Performer_Loafer_r"):
                if "Texture" in json.dumps(material_signature(a,source_material)) or "Texture" in json.dumps(material_signature(b,target_material)):
                    differences.append(f"{number}/UV normalization requires constant, untextured footwear materials")
        inverse_a = dict(zip(source_joints, accessor(a, source_skin["inverseBindMatrices"])[1]))
        inverse_b = dict(zip(target_joints, accessor(b, target_skin["inverseBindMatrices"])[1]))
        inverse_difference = max(abs(v-w) for name_, matrix in inverse_a.items()
                                 for v, w in zip(matrix, inverse_b[name_]))
        report["meshes"][name] = {
            "differentAccessors": differences,
            "opticalAccessorChanges": optical_differences,
            "garmentSurfaceAccessorChanges": garment_differences,
            "materialChanges": material_differences,
            "jointOrderIdentical": source_joints == target_joints,
            "maxPositionDifferenceM": max_position_difference,
            "maxInverseBindCoefficientDifference": inverse_difference,
        }
    names = set(old_meta["bones"]) | set(protected) | {"PerformerRig"}
    report["actualNodeTransformsIdentical"] = all(
        {key: old[name].get(key) for key in TRANSFORMS} == {key: new[name].get(key) for key in TRANSFORMS}
        for name in names)
    parent_a, parent_b = parents(a[0]), parents(b[0])
    report["actualNodeParentsIdentical"] = all(parent_a.get(name) == parent_b.get(name) for name in names)
    report["boneMetadataIdentical"] = old_meta["bones"] == new_meta["bones"]
    report["handMetadataIdentical"] = old_meta["hands"] == new_meta["hands"]
    def canonical_hands(value):
        result=json.loads(json.dumps(value))
        for hand in result.values():
            for finger in hand["fingers"].values():
                old=finger.pop("engineeringLimitsRelativeToBind",None)
                historical=finger.pop("historicalIsolatedSkinTestEnvelope",None)
                if old is not None and historical is not None:
                    raise ValueError("Both old and historical limit labels exist")
                envelope=old if old is not None else historical
                if envelope is not None:
                    envelope.pop("scope",None)
                    finger["historicalIsolatedSkinTestEnvelope"]=envelope
        return result
    report["handMechanicalMetadataIdentical"] = report["handMetadataIdentical"] or (
        allow_limit_metadata_relabel and canonical_hands(old_meta["hands"])==canonical_hands(new_meta["hands"]))
    report["allowedMetadataRelabel"] = allow_limit_metadata_relabel
    report["motionValidationDocumentationChanged"] = old_meta.get("motionValidation") != new_meta.get("motionValidation")
    report["footMetadataIdentical"] = old_meta["feet"] == new_meta["feet"]
    report["protectedMechanicalContractIdentical"] = (
        all(not row["differentAccessors"] and row["jointOrderIdentical"]
            and row["maxInverseBindCoefficientDifference"] == 0 for row in report["meshes"].values())
        and all(report[key] for key in (
            "actualNodeTransformsIdentical", "actualNodeParentsIdentical",
            "boneMetadataIdentical", "handMechanicalMetadataIdentical", "footMetadataIdentical"))
    )
    report["mechanicallyIdentical"] = report["protectedMechanicalContractIdentical"] and all(not row["garmentSurfaceAccessorChanges"] for row in report["meshes"].values())
    report["approvedDifferencesOnly"] = report["protectedMechanicalContractIdentical"] and all(
        not row["materialChanges"] or name in allowed_materials
        for name, row in report["meshes"].items())
    report["identical"] = report["mechanicallyIdentical"] and report["handMetadataIdentical"] and not report["motionValidationDocumentationChanged"] and all(
        not row["opticalAccessorChanges"] and not row["materialChanges"]
        for row in report["meshes"].values())
    return report


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("reference", type=Path)
    parser.add_argument("candidate", type=Path)
    parser.add_argument("--allow-hand-optics", action="store_true")
    parser.add_argument("--allow-surface-optics", action="store_true", help="Check all meshes and morphs, allowing only face color and garment/face materials")
    parser.add_argument("--allow-limit-metadata-relabel", action="store_true", help="Allow only the historical joint-envelope key/scope relabel, retaining every numeric value and all mechanical metadata")
    parser.add_argument("--allow-sweater-surface", action="store_true", help="Check every mesh; permit sweater POSITION/NORMAL, same-count exported triangle diagonals and material; keep its UV/weights and all other mesh mechanics")
    parser.add_argument("--allow-footwear-uv-normalization", action="store_true", help="Allow only UV layer differences on unchanged, untextured shoes; all other footwear accessors and materials remain protected")
    args = parser.parse_args()
    report = compare(args.reference.resolve(), args.candidate.resolve(), args.allow_hand_optics, args.allow_surface_optics, args.allow_limit_metadata_relabel, args.allow_sweater_surface, args.allow_footwear_uv_normalization)
    (args.candidate / "mechanical-identity.json").write_text(json.dumps(report, indent=2) + "\n")
    print(json.dumps(report, indent=2))
    if not report["approvedDifferencesOnly"]:
        raise SystemExit("Asset identity failed; inspect the accessor and material differences before reusing QA")


if __name__ == "__main__":
    main()
