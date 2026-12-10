"""Blender/OpenUSD regressions for the sole native piano model."""
import json
from pathlib import Path
import shutil
import sys
import tempfile
import unittest

from pxr import Gf, Usd, UsdGeom
from mathutils import Vector
from mathutils.bvhtree import BVHTree

ROOT=Path(__file__).resolve().parents[3]
sys.path.insert(0,str(Path(__file__).resolve().parents[1]/"native"))
from piano_asset import bench_surface, digest, validate_piano
from export_recital_assets import piano

MODEL=ROOT/'Resources/Piano/piano.usdz'
GEOMETRY=ROOT/'Resources/Piano/piano-geometry.json'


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
