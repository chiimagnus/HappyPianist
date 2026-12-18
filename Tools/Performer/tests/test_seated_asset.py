"""Seat verification must use the same rest surface the app can inspect."""
from pathlib import Path
import sys
import tempfile
import unittest

from pxr import Gf, Usd, UsdGeom, UsdSkel

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "native"))
from check_seated_asset import parts


class SeatedBindTests(unittest.TestCase):
    def fixture(self, path, rest_shift=0, animated=False, bind_shift=0):
        stage = Usd.Stage.CreateNew(str(path))
        root = UsdSkel.Root.Define(stage, "/Performer")
        stage.SetDefaultPrim(root.GetPrim())
        UsdGeom.SetStageUpAxis(stage, UsdGeom.Tokens.y)
        UsdGeom.SetStageMetersPerUnit(stage, 1)
        skeleton = UsdSkel.Skeleton.Define(stage, "/Performer/Rig")
        skeleton.CreateJointsAttr(["Body"])
        skeleton.CreateBindTransformsAttr([Gf.Matrix4d(1)])
        skeleton.CreateRestTransformsAttr([Gf.Matrix4d(1).SetTranslate(Gf.Vec3d(rest_shift, 0, 0))])
        mesh = UsdGeom.Mesh.Define(stage, "/Performer/Seat")
        mesh.CreateSubdivisionSchemeAttr(UsdGeom.Tokens.none)
        mesh.CreateFaceVertexCountsAttr([3])
        mesh.CreateFaceVertexIndicesAttr([0, 1, 2])
        mesh.CreatePointsAttr([(0, 0.45, 0.7), (0.1, 0.45, 0.7), (0, 0.45, 0.75)])
        mesh.CreateNormalsAttr([(0, 1, 0)] * 3)
        mesh.SetNormalsInterpolation(UsdGeom.Tokens.vertex)
        mesh.AddTranslateOp().Set(Gf.Vec3d(0, 0.01, 0))
        skin = UsdSkel.BindingAPI.Apply(mesh.GetPrim())
        skin.CreateSkeletonRel().SetTargets([skeleton.GetPath()])
        skin.CreateGeomBindTransformAttr(Gf.Matrix4d(1).SetTranslate(Gf.Vec3d(bind_shift, 0.01, 0)))
        skin.CreateJointIndicesPrimvar(False, 1).Set([0, 0, 0])
        skin.CreateJointWeightsPrimvar(False, 1).Set([1, 1, 1])
        if animated:
            animation = UsdSkel.Animation.Define(stage, "/Performer/Motion")
            animation.CreateJointsAttr(["Body"])
            UsdSkel.BindingAPI.Apply(skeleton.GetPrim()).CreateAnimationSourceRel().SetTargets([animation.GetPath()])
        stage.GetRootLayer().Save()

    def test_keeps_a_skinned_seated_rest_surface(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "performer.usda"
            self.fixture(path)
            surface, = parts(path)
            self.assertAlmostEqual(surface.lower[1], 0.46)

    def test_rejects_skinning_that_changes_the_verified_surface(self):
        for change in ({"rest_shift": 0.1}, {"bind_shift": 0.1}):
            with self.subTest(change=change), tempfile.TemporaryDirectory() as temp:
                path = Path(temp) / "performer.usda"
                self.fixture(path, **change)
                with self.assertRaisesRegex(ValueError, "Skin changes the seated bind surface"):
                    parts(path)

    def test_rejects_animation_even_if_the_authored_surface_is_seated(self):
        with tempfile.TemporaryDirectory() as temp:
            path = Path(temp) / "performer.usda"
            self.fixture(path, animated=True)
            with self.assertRaisesRegex(ValueError, "Expected an unanimated seated bind pose"):
                parts(path)
