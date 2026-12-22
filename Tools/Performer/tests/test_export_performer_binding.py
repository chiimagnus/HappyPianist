import json
from pathlib import Path
import sys
import tempfile
import unittest

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "native"))
from export_performer_binding import export, sha


class PerformerBindingInputsTests(unittest.TestCase):
    def fixture(self, root):
        references = []
        for name in ("performer.usdz", "rig.json", "piano.usdz", "piano-geometry.json"):
            path = root / name
            path.write_text(name)
            references.append({"file": name, "sha256": sha(path)})
        model, rig, piano, geometry = references
        return {"performer": {"model": model, "rig": rig}, "piano": {"model": piano, "geometry": geometry}}

    def export_fixture(self, root, profile):
        source = root / "source.json"
        source.write_text(json.dumps(profile))
        capture = root / "capture.json"
        capture.write_text(json.dumps({"version": 2, "performerSHA256": "0" * 64}))
        export(root, capture, root / "contract.json", root / "stage.json", root / "receipt.json", source)

    def test_missing_calibration_reaches_independent_capture_identity_check(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            with self.assertRaisesRegex(ValueError, "capture belongs to another performer"):
                self.export_fixture(root, self.fixture(root))
            self.assertFalse((root / "contract.json").exists())

    def test_declared_calibration_remains_identity_checked(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            profile = self.fixture(root)
            calibration = root / "calibration.json"
            calibration.write_text("{}")
            profile["performer"]["calibration"] = {"file": calibration.name, "sha256": sha(calibration)}
            with self.assertRaisesRegex(ValueError, "capture belongs to another performer"):
                self.export_fixture(root, profile)
            calibration.write_text('{"updated": true}')
            with self.assertRaisesRegex(ValueError, "source profile identity mismatch"):
                self.export_fixture(root, profile)
            self.assertFalse((root / "contract.json").exists())

    def test_foot_calibration_does_not_require_a_hand_rig(self):
        with tempfile.TemporaryDirectory() as temp:
            root = Path(temp)
            profile = self.fixture(root)
            profile["performer"].pop("rig")
            with self.assertRaisesRegex(ValueError, "native binding needs rig or calibration"):
                self.export_fixture(root, profile)
            calibration = root / "calibration.json"
            calibration.write_text("{}")
            profile["performer"]["calibration"] = {"file": calibration.name, "sha256": sha(calibration)}
            with self.assertRaisesRegex(ValueError, "capture belongs to another performer"):
                self.export_fixture(root, profile)
            self.assertFalse((root / "contract.json").exists())
