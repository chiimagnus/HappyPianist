"""Blender/OpenUSD regressions for the sole native piano model."""
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

import numpy as np
from pxr import Gf, Usd, UsdGeom, Vt
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(ROOT/'Tools/RecitalAssets/piano'))
from piano_usd import BASIS, bench_surface, digest, normalize, validate_piano
sys.path.insert(0,str(ROOT/'Packages/RealityKitContent'))
from export_recital_assets import piano

MODEL=ROOT/'Resources/App/R1StageAssets.bundle/piano.usdz'
GEOMETRY=ROOT/'Resources/Recital/Models/piano-geometry.json'


class PianoUSDTests(unittest.TestCase):
    def test_actual_packaged_stage_and_copy(self):
        geometry=json.loads(GEOMETRY.read_text()); report=validate_piano(MODEL,geometry)
        self.assertEqual(report['actionNodes'],158)
        self.assertLess(report['maximumActionMatrixError'],1e-6)
        manifest=json.loads((GEOMETRY.parent/'piano-manifest.json').read_text())
        self.assertEqual(report['sha256'],manifest['sha256'])
        self.assertEqual(report['triangles'],manifest['triangles'])
        with tempfile.TemporaryDirectory() as temp:
            source=Path(temp)/'source'; output=Path(temp)/'output';source.mkdir();output.mkdir()
            shutil.copyfile(MODEL,source/'piano.usdz');shutil.copyfile(GEOMETRY,source/'piano-geometry.json')
            artifact, proof=piano(source,output)
            self.assertEqual(digest(artifact),digest(MODEL));self.assertEqual(proof['geometrySha256'],digest(GEOMETRY))

    def test_actual_cushion_support(self):
        points, triangles=bench_surface(MODEL)
        tree=BVHTree.FromPolygons([Vector(p) for p in points],triangles,all_triangles=True)
        hit,_,_,_=tree.ray_cast(Vector((.068,-.706,.60)),Vector((0,0,-1)),.2)
        self.assertIsNotNone(hit);self.assertLess(abs(hit.z-.48),.001)

    def test_basis_and_exact_corner_normal_compaction(self):
        stage=Usd.Stage.CreateInMemory();root=UsdGeom.Xform.Define(stage,'/root');stage.SetDefaultPrim(root.GetPrim())
        root.AddTransformOp().Set(Gf.Matrix4d(1).SetTranslate(Gf.Vec3d(.2,.3,.4)))
        mesh=UsdGeom.Mesh.Define(stage,'/root/mesh');mesh.CreateSubdivisionSchemeAttr('none')
        points=np.array([[0,0,0],[1,0,0],[0,1,0],[0,0,1]],dtype=np.float32)
        indices=np.array([0,1,2,0,3,1],dtype=np.int64)
        normals=np.array([[0,0,1]]*3+[[0,1,0]]*3,dtype=np.float32)
        mesh.CreatePointsAttr(Vt.Vec3fArray.FromNumpy(points));mesh.CreateFaceVertexCountsAttr([3,3]);mesh.CreateFaceVertexIndicesAttr(indices.tolist());mesh.CreateNormalsAttr(Vt.Vec3fArray.FromNumpy(normals));mesh.SetNormalsInterpolation('faceVarying')
        original=np.asarray(UsdGeom.XformCache().GetLocalToWorldTransform(mesh.GetPrim()))
        normalize(stage)
        actual=np.asarray(mesh.GetPointsAttr().Get());normal=np.asarray(mesh.GetNormalsAttr().Get());remap=np.asarray(mesh.GetFaceVertexIndicesAttr().Get())
        np.testing.assert_array_equal(actual[remap],points[indices]@BASIS[:3,:3]);np.testing.assert_array_equal(normal[remap],normals@BASIS[:3,:3])
        np.testing.assert_allclose(np.asarray(UsdGeom.XformCache().GetLocalToWorldTransform(mesh.GetPrim())),BASIS.T@original@BASIS,atol=1e-10,rtol=0)
        self.assertEqual(mesh.GetNormalsInterpolation(),'vertex')

    def test_rejects_wrong_action_rotation_even_with_correct_pivot(self):
        geometry=json.loads(GEOMETRY.read_text())
        with tempfile.TemporaryDirectory() as temp:
            path=Path(temp)/'invalid.usda'; stage=Usd.Stage.Open(str(MODEL))
            self.assertTrue(stage.GetRootLayer().Export(str(path)))
            stage=Usd.Stage.Open(str(path));key=next(p for p in stage.Traverse() if p.GetName()=='key_21')
            x=UsdGeom.Xformable(key);m=x.GetLocalTransformation();m.SetRotateOnly(Gf.Rotation(Gf.Vec3d(0,1,0),90))
            x.MakeMatrixXform().Set(m);stage.GetRootLayer().Save()
            with self.assertRaisesRegex(ValueError,'Piano action matrix differs'):validate_piano(path,geometry)


if __name__=='__main__':unittest.main(argv=[__file__],verbosity=2)
