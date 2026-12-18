"""Check the installed Rain asset, not the Blender controls that produced it."""
import importlib.util
import json
from pathlib import Path
import sys
import tempfile
import unittest

ROOT = Path(__file__).resolve().parents[3]
sys.path.insert(0, str(ROOT / "Tools/Performer/native"))
from rain_stage_fit import verify_exported_seating

spec = importlib.util.spec_from_file_location("stage_installer", ROOT / "Tools/Build/install-recital-stage.py")
installer = importlib.util.module_from_spec(spec)
spec.loader.exec_module(installer)


class RainSeatingTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        temporary = tempfile.TemporaryDirectory(prefix="rain-seating-")
        cls.addClassCleanup(temporary.cleanup)
        root = Path(temporary.name) / "HappyPianist.app"
        installer.install(ROOT, root, "Release")
        stage = root / "R1Stage.bundle"
        config = json.loads((stage / "configuration.json").read_text())
        cls.model = stage / config["performer"]["model"]["file"]
        piano = config["piano"]
        cls.piano = stage / piano["model"]["file"]
        cls.geometry = stage / piano["geometry"]["file"]
        cls.fit = json.loads((stage / config["performer"]["calibration"]["file"]).read_text())["staticFit"]
        if cls.fit["seating"] != config["performer"]["seating"]:
            raise ValueError("Packaged seat does not match the baked model calibration")

    def test_packaged_bind_pose_and_contact_surfaces(self):
        report = verify_exported_seating(self.model, self.piano, self.geometry, self.fit)
        self.assertLess(abs(report["torsoDegrees"]), 1)
        self.assertEqual(set(report["supports"]), {"L", "R"})
        self.assertEqual(set(report["handClearanceM"]), {"L", "R"})

    def test_rejects_old_bench_and_unbacked_measurements(self):
        for change, message in (
            ({"seating": {"depthOffsetMM": 0, "seatHeightMM": 480}}, "Rain intersects|seating band|cushion"),
            ({"torsoDegrees": 20}, "torso pitch"),
            ({"posteriorSupport": dict.fromkeys(("L", "R"), {"pointM": [0, 0, 0]})}, "posterior surface"),
        ):
            with self.subTest(change=change), self.assertRaisesRegex(ValueError, message):
                verify_exported_seating(self.model, self.piano, self.geometry, self.fit | change)


if __name__ == "__main__":
    unittest.main(argv=[__file__], verbosity=2)
