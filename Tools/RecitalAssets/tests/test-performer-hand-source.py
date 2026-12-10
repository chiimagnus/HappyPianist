"""Blender regressions for the actual isolated hand-candidate entry.

Run with --source, --reference-dir and a new --work-dir. CLI failures use copied
tools and reference files so no test can overwrite a real reference or asset.
"""
from pathlib import Path
import argparse
import copy
import struct
import hashlib
import importlib.util
import json
import shutil
import subprocess
import sys
import unittest

import bpy
import bmesh
import numpy as np

ROOT = (Path(__file__).resolve().parents[1] / "performer")
MODEL_RESOURCES = ROOT.parents[2]/"Resources/Recital/Models"
CLI_RECORDS = []
REFERENCE_RECORDS = []
SOURCE_POINT_SHA256 = "d7ca8d75539630017e1348fe50e2e9b3303a5f5b224afd35a19dd93798a4a330"
SOURCE_EDGE_SHA256 = "5c9d776c85cefd857a222b54f102475368d2862de76c644dcedf1d27666a7393"


def digest(path):
    return hashlib.sha256(Path(path).read_bytes()).hexdigest()


def module(name, path):
    spec = importlib.util.spec_from_file_location(name, path)
    value = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(value)
    return value


class WholeBodyHandSourceTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        bpy.ops.wm.read_factory_settings(use_empty=True)
        cls.source = module("tested_performer_source", ROOT/"performer.py")
        cls.source.OUT = ARGS.work_dir/"source"
        cls.source.OUT.mkdir()
        cls.source.configure_whole_body_hand(ARGS.source)
        cls.repair = module("tested_source_fold_repair", ROOT/"source-fold-repair.py")
        cls.contract = json.loads((MODEL_RESOURCES/"source-fold-patch.json").read_text())

    def setUp(self):
        template = self.source.CALIBRATED_HAND_TEMPLATE
        self.hand = template.copy()
        self.hand.data = template.data.copy()
        bpy.context.collection.objects.link(self.hand)

    def tearDown(self):
        data = self.hand.data
        bpy.data.objects.remove(self.hand, do_unlink=True)
        if data.users == 0:
            bpy.data.meshes.remove(data)

    def points(self):
        return np.asarray([tuple(v.co) for v in self.hand.data.vertices], dtype="<f8")

    def test_official_source_recreates_exact_calibrated_points_and_edges(self):
        self.assertEqual(hashlib.sha256(self.points().tobytes()).hexdigest(), SOURCE_POINT_SHA256)
        edges = np.asarray([tuple(e.vertices) for e in self.hand.data.edges], dtype="<i8")
        self.assertEqual(hashlib.sha256(edges.tobytes()).hexdigest(), SOURCE_EDGE_SHA256)
        self.assertEqual(len(self.hand.data.vertices), 7504)

    def test_wrong_source_bundle_rejected_before_loading_any_object(self):
        extract = module("tested_whole_body_hand_source", ROOT/"whole_body_hand_source.py")
        bad = self.source.OUT/"invalid-source.blend"
        bad.write_bytes(b"invalid fixture")
        count = len(bpy.data.objects)
        with self.assertRaisesRegex(RuntimeError, "verified Human Base Meshes"):
            extract.extract(bad, {})
        self.assertEqual(len(bpy.data.objects), count)

    def test_second_configuration_rejected_before_mutation(self):
        count = len(bpy.data.objects)
        before = self.points()
        with self.assertRaisesRegex(RuntimeError, "already configured"):
            self.source.configure_whole_body_hand(ARGS.source)
        self.assertEqual(len(bpy.data.objects), count)
        self.assertTrue(np.array_equal(before, self.points()))


    def invariant_data(self):
     return {"edges":[tuple(e.vertices) for e in self.hand.data.edges],
      "polygons":[(tuple(p.vertices),p.material_index,p.use_smooth) for p in self.hand.data.polygons],
      "uv":{layer.name:[tuple(d.uv) for d in layer.data] for layer in self.hand.data.uv_layers},
      "weights":[[(g.group,g.weight) for g in v.groups] for v in self.hand.data.vertices],
      "matrix":[tuple(row) for row in self.hand.matrix_world]}

    def crossings(self):
     self.hand.data.calc_loop_triangles()
     return self.source.garment_crossings([v.co.copy() for v in self.hand.data.vertices],
      [tuple(t.vertices) for t in self.hand.data.loop_triangles])[0]

    def test_repair_keeps_topology_uv_weights_transform_and_all_exterior_vertices(self):
     before=self.points();fixed=self.invariant_data()
     report=self.repair.repair_source_nail_folds(self.hand);after=self.points()
     self.assertEqual(report["verticesChanged"],136);self.assertEqual(fixed,self.invariant_data())
     exterior=sorted(set(range(len(before)))-set(self.contract["sourceVertexIDs"]))
     self.assertTrue(np.array_equal(before[exterior],after[exterior]))
     self.assertEqual(hashlib.sha256(after.tobytes()).hexdigest(),self.contract["repairedPointSHA256"])

    def test_actual_nonadjacent_crossings_are_removed_before_and_after_subdivision(self):
     self.assertEqual(len(self.crossings()),167)
     self.repair.repair_source_nail_folds(self.hand);self.assertEqual(len(self.crossings()),0)
     self.source.active(self.hand)
     modifier=self.hand.modifiers.new("Actual one-level source refinement","SUBSURF")
     modifier.levels=1;modifier.render_levels=1
     bpy.ops.object.modifier_apply(modifier=modifier.name)
     self.assertEqual(len(self.crossings()),0)

    def test_real_pre_binding_loader_consumes_repair_and_closes_only_wrist(self):
     hand=self.source.load_calibrated_hand()
     try:
      points=np.asarray([tuple(v.co) for v in hand.data.vertices],dtype="<f8")
      self.assertEqual(hashlib.sha256(points.tobytes()).hexdigest(),self.contract["repairedPointSHA256"])
      self.assertEqual(sum(len(p.vertices)==48 for p in hand.data.polygons),1)
      mesh=bmesh.new();mesh.from_mesh(hand.data)
      try:self.assertTrue(all(e.is_manifold for e in mesh.edges))
      finally:mesh.free()
      record=json.loads((self.source.OUT/"source-fold-repair.json").read_text())
      self.assertEqual(record["verticesChanged"],136)
     finally:
      data=hand.data;bpy.data.objects.remove(hand,do_unlink=True)
      if data.users==0:bpy.data.meshes.remove(data)

    def test_changed_or_nonfinite_source_rejected_before_repair_writes(self):
     for value in (float(self.hand.data.vertices[0].co.x)+.0001,float("nan")):
      self.hand.data.vertices[0].co.x=value
      before=self.points().copy()
      with self.assertRaisesRegex(RuntimeError,"exact original calibrated CC0"):
       self.repair.repair_source_nail_folds(self.hand)
      self.assertTrue(np.array_equal(before,self.points(),equal_nan=True))

    def test_second_application_rejected_without_changing_repaired_source(self):
     self.repair.repair_source_nail_folds(self.hand);before=self.points()
     with self.assertRaisesRegex(RuntimeError,"exact original calibrated CC0"):
      self.repair.repair_source_nail_folds(self.hand)
     self.assertTrue(np.array_equal(before,self.points()))


class CandidateEntryTests(unittest.TestCase):
    def test_real_cli_rejects_invalid_inputs_without_changing_reference_or_assets(self):
        work = ARGS.work_dir/"entry-boundaries"
        tools = work/"workspace/Tools/RecitalAssets/performer"
        tools.mkdir(parents=True)
        names = ("performer.py", "subdivide-performer-hands.py", "whole_body_hand_source.py",
                 "refine_performer_surfaces.py", "hand-calibration.json", "cmc_source_correctives.py",
                 "source-fold-repair.py", "source-fold-patch.json",
                 "verify-performer-mechanics.py", "merge-performer-appearance.py")
        protected = work/"workspace/Resources/Recital/Models"
        protected.mkdir(parents=True)
        asset_inputs = ("hand-calibration.json", "source-fold-patch.json")
        for name in names:
            if name in asset_inputs:
                shutil.copyfile(MODEL_RESOURCES/name, protected/name)
            else:
                shutil.copyfile(ROOT/name, tools/name)
        expected_assets = {name: digest(protected/name) for name in asset_inputs}
        reference = work/"reference"
        reference.mkdir()
        ref_names = ("performer.blend", "performer.glb", "performer-rig.json")
        for name in ref_names:
            shutil.copyfile(ARGS.reference_dir/name, reference/name)
        expected_reference = {name: digest(reference/name) for name in ref_names}
        existing = work/"existing-output"
        existing.mkdir()
        (existing/"sentinel.txt").write_text("must remain unchanged\n")
        empty = work/"incomplete-reference"
        empty.mkdir()
        malformed = work/"malformed-reference"
        malformed.mkdir()
        for name in ref_names:
            (malformed/name).write_text("{invalid json")
        bad_source = work/"invalid-source.blend"
        bad_source.write_bytes(b"invalid fixture")
        alias = work/"default-alias"
        alias.symlink_to(protected, target_is_directory=True)
        invalid_glb=work/"invalid-glb-reference"
        shutil.copytree(reference,invalid_glb)
        (invalid_glb/"performer.glb").write_bytes(b"invalid GLB reference")
        mismatched=work/"mismatched-reference"
        shutil.copytree(reference,mismatched)
        changed=json.loads((mismatched/"performer-rig.json").read_text())
        changed["feet"]["right"]["contacts"]["heel_r"]["localOffset"][0]+=.002
        (mismatched/"performer-rig.json").write_text(json.dumps(changed))
        wrong_glb=work/"wrong-GLB-facts"
        shutil.copytree(reference,wrong_glb)
        reader=module("fixture_glb_reader",ROOT/"verify-performer-mechanics.py")
        document,binary=reader.load_glb(wrong_glb/"performer.glb")
        joint=next(n for n in document["nodes"] if n.get("name")=="hand_l")
        assert "matrix" not in joint
        joint.setdefault("translation",[0,0,0])[0]+=.002
        encoded=json.dumps(document,separators=(",",":")).encode()
        encoded+=b" "*((-len(encoded))%4)
        (wrong_glb/"performer.glb").write_bytes(struct.pack("<4sII",b"glTF",2,28+len(encoded)+len(binary))+
            struct.pack("<I4s",len(encoded),b"JSON")+encoded+
            struct.pack("<I4s",len(binary),b"BIN\x00")+binary)
        cases = [
            ("existing-output", ARGS.source, reference, existing, "must be a new directory"),
            ("reference-output", ARGS.source, reference, reference, "must not replace reference"),
            ("default-output", ARGS.source, reference, protected, "must not replace reference"),
            ("default-child", ARGS.source, reference, protected/"child", "must not replace reference"),
            ("default-alias", ARGS.source, reference, alias, "must not replace reference"),
            ("missing-reference", ARGS.source, empty, work/"missing-out", "Complete reference"),
            ("malformed-reference", ARGS.source, malformed, work/"malformed-out", "JSONDecodeError"),
            ("missing-source", work/"absent.blend", reference, work/"missing-source-out", "FileNotFoundError"),
            ("wrong-source", bad_source, reference, work/"wrong-source-out", "verified Human Base Meshes"),
            ("invalid-glb", ARGS.source, invalid_glb, work/"invalid-glb-out", "Invalid GLB header"),
            ("mismatched-foot", ARGS.source, mismatched, work/"mismatched-foot-out", "foot local offset"),
            ("mismatched-glb", ARGS.source, wrong_glb, work/"mismatched-glb-out", "metadata GLB rest"),
        ]
        for label, source, ref, output, message in cases:
            with self.subTest(case=label):
                existed = output.exists()
                argv = [bpy.app.binary_path, "-b", "--threads", "1", "--disable-autoexec",
                        "--python-exit-code", "1", "--python", str(tools/"subdivide-performer-hands.py"), "--",
                        "--source", str(source), "--reference-dir", str(ref), "--output-dir", str(output)]
                result = subprocess.run(argv, capture_output=True, text=True, timeout=90)
                log = work/(label+".log")
                log.write_text(result.stdout+result.stderr)
                record = {"case": label, "argv": argv, "returncode": result.returncode,
                          "expectedMessage": message, "messageObserved": message in log.read_text(),
                          "logSHA256": digest(log)}
                CLI_RECORDS.append(record)
                self.assertNotEqual(result.returncode, 0)
                self.assertIn(message, log.read_text())
                if not existed:
                    self.assertFalse(output.exists())
                self.assertEqual(expected_reference, {name: digest(reference/name) for name in ref_names})
                self.assertEqual((existing/"sentinel.txt").read_text(), "must remain unchanged\n")
                self.assertEqual(expected_assets, {p.name: digest(p) for p in protected.iterdir()})


class ReferenceConsistencyTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.entry=module("tested_reference_entry",ROOT/"subdivide-performer-hands.py")
        cls.generator=module("tested_reference_generator",ROOT/"performer.py")
        cls.reader=module("tested_reference_reader",ROOT/"verify-performer-mechanics.py")
        cls.reference=ARGS.work_dir/"reference-consistency"
        cls.reference.mkdir()
        for name in ("performer.blend","performer.glb","performer-rig.json"):
            shutil.copyfile(ARGS.reference_dir/name,cls.reference/name)
        cls.metadata=json.loads((cls.reference/"performer-rig.json").read_text())

    def setUp(self):
        bpy.ops.wm.open_mainfile(filepath=str(self.reference/"performer.blend"))
        (self.reference/"performer-rig.json").write_text(json.dumps(self.metadata))

    def verify(self,metadata=None):
        value=self.metadata if metadata is None else metadata
        (self.reference/"performer-rig.json").write_text(json.dumps(value))
        return self.entry.validate_reference(self.reference,value,self.generator,ARGS.work_dir)

    def reject(self,label,metadata=None):
        with self.assertRaises((RuntimeError,ValueError)) as caught:
            self.verify(metadata)
        REFERENCE_RECORDS.append({"case":label,"rejected":True,"message":str(caught.exception)})

    def test_reference_bone_and_foot_metadata_facts(self):
        changes=[
            ("bone-rest",("bones","hand_l","restWorldMatrix",12),.002),
            ("bone-head",("bones","hand_l","headWorld",0),.002),
            ("bone-tail",("bones","hand_l","tailWorld",0),.002),
            ("foot-world",("feet","right","contacts","heel_r","world",0),.002),
            ("foot-offset",("feet","right","contacts","heel_r","localOffset",0),.002),
            ("foot-world-normal",("feet","right","contacts","heel_r","normalWorld",0),.2),
            ("foot-local-normal",("feet","right","contacts","heel_r","normalLocal",0),.2),
        ]
        for label,path,change in changes:
            with self.subTest(case=label):
                value=copy.deepcopy(self.metadata);target=value
                for key in path[:-1]:target=target[key]
                target[path[-1]]+=change
                self.reject(label,value)
        value=copy.deepcopy(self.metadata)
        value["feet"]["right"]["contacts"]["heel_r"]["sourceMesh"]="Performer_Loafer_l"
        self.reject("foot-source-mesh",value)
        value=copy.deepcopy(self.metadata);value["bones"]["hand_l"]["headWorld"][0]=float("nan")
        self.reject("nonfinite-metadata",value)

    def test_reference_preserved_blend_bone_and_foot_marker(self):
        for name in ("hand_l","heel_r"):
            with self.subTest(bone=name):
                bpy.ops.wm.open_mainfile(filepath=str(self.reference/"performer.blend"))
                rig=bpy.data.objects["PerformerRig"]
                self.generator.active(rig);bpy.ops.object.mode_set(mode="EDIT")
                bone=rig.data.edit_bones[name];bone.head.x+=.002;bone.tail.x+=.002
                bpy.ops.object.mode_set(mode="OBJECT")
                self.reject("blend-rest/"+name)

    def test_reference_blend_geometry_weight_and_morph(self):
        for label in ("position","weight","morph"):
            with self.subTest(fact=label):
                bpy.ops.wm.open_mainfile(filepath=str(self.reference/"performer.blend"))
                obj=bpy.data.objects["Performer_Skin"]
                if label=="position":
                    # Shape-key meshes are authored from Basis, not the evaluated mesh cache.
                    basis=obj.data.shape_keys.key_blocks["Basis"].data[0]
                    previous=tuple(basis.co);basis.co.x+=.003
                    self.assertNotEqual(previous,tuple(basis.co))
                    REFERENCE_RECORDS.append({"case":"position-fixture",
                        "beforeBasis":previous,"afterBasis":tuple(basis.co)})
                elif label=="weight":
                    vertex=obj.data.vertices[0];group=vertex.groups[0]
                    obj.vertex_groups[group.group].add([0],max(.01,group.weight*.5),"REPLACE")
                else:obj.data.shape_keys.key_blocks["blink_l"].data[0].co.x+=.003
                obj.data.update();bpy.context.view_layer.update()
                self.reject("blend-"+label)

    def test_reference_actual_positive(self):
        result=self.verify()
        self.assertTrue(result["exportedReferenceIdentity"]["identical"])
        self.assertEqual(result["bones"],len(self.metadata["bones"]))
        REFERENCE_RECORDS.append({"case":"actual-reference-positive","accepted":True,
            "maximumFactCoefficientDifference":result["maximumFactCoefficientDifference"]})

    def test_shared_reader_rejects_invalid_container_and_accessor(self):
        path=self.reference/"performer.glb";raw=path.read_bytes()
        mutations={"magic":b"FAIL"+raw[4:],"truncated":raw[:-1],
            "version":raw[:4]+struct.pack("<I",3)+raw[8:],
            "total-length":raw[:8]+struct.pack("<I",len(raw)-4)+raw[12:],
            "first-chunk":raw[:16]+b"BIN\x00"+raw[20:],
            "truncated-chunk-header":raw[:12]+b"bad"}
        for label,data in mutations.items():
            bad=ARGS.work_dir/("invalid-"+label+".glb");bad.write_bytes(data)
            with self.subTest(container=label),self.assertRaises(ValueError):
                self.reader.load_glb(bad)
        asset=self.reader.load_glb(path)
        for label in ("bounds","sparse-bounds","nonfinite"):
            document=copy.deepcopy(asset[0]);binary=bytearray(asset[1])
            index=next(p["attributes"]["POSITION"] for m in document["meshes"] for p in m["primitives"])
            item=document["accessors"][index];view=document["bufferViews"][item["bufferView"]]
            if label=="bounds":item["byteOffset"]=view["byteLength"]
            elif label=="sparse-bounds":
                item["sparse"]={"count":item["count"]+1,
                    "indices":{"bufferView":item["bufferView"],"componentType":5123},
                    "values":{"bufferView":item["bufferView"]}}
            else:struct.pack_into("<f",binary,view.get("byteOffset",0)+item.get("byteOffset",0),float("nan"))
            with self.subTest(accessor=label),self.assertRaises(ValueError):
                self.reader.accessor((document,binary),index)



if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True)
    parser.add_argument("--reference-dir", type=Path, required=True)
    parser.add_argument("--work-dir", type=Path, required=True)
    ARGS = parser.parse_args(sys.argv[sys.argv.index("--")+1:] if "--" in sys.argv else [])
    ARGS.source = ARGS.source.resolve()
    ARGS.reference_dir = ARGS.reference_dir.resolve()
    ARGS.work_dir = ARGS.work_dir.resolve()
    ARGS.work_dir.mkdir(parents=True)
    suite = unittest.TestSuite(unittest.defaultTestLoader.loadTestsFromTestCase(cls)
                               for cls in (WholeBodyHandSourceTests, CandidateEntryTests, ReferenceConsistencyTests))
    result = unittest.TextTestRunner(verbosity=2).run(suite)
    names = ("performer.py", "subdivide-performer-hands.py", "whole_body_hand_source.py",
             "source-fold-repair.py", "source-fold-patch.json", "test-performer-hand-source.py",
             "verify-performer-mechanics.py","merge-performer-appearance.py")
    record = {"testsRun": result.testsRun, "failures": len(result.failures), "errors": len(result.errors),
              "success": result.wasSuccessful(), "blender": bpy.app.version_string,
              "buildHash": bpy.app.build_hash.decode(),
              "sources": {name: digest(MODEL_RESOURCES/name if name == "source-fold-patch.json" else Path(__file__) if name == Path(__file__).name else ROOT/name) for name in names},
              "entryFailures": CLI_RECORDS, "referenceConsistency": REFERENCE_RECORDS,
              "scope": "Static source and real input-boundary regressions. No anatomical, native-character or full-performance acceptance."}
    (ARGS.work_dir/"source-tests-result.json").write_text(json.dumps(record, indent=2)+"\n")
    if not result.wasSuccessful():
        raise RuntimeError("Whole-body hand source regressions failed")
