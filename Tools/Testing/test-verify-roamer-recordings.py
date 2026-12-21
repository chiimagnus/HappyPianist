#!/usr/bin/env python3
"""Test only local file/receipt validation; never starts a Simulator."""
import importlib.util
import json
import plistlib
import tempfile
import unittest
from pathlib import Path

spec = importlib.util.spec_from_file_location(
    "verify_roamer_recordings", Path(__file__).with_name("verify-roamer-recordings.py"))
verify = importlib.util.module_from_spec(spec)
spec.loader.exec_module(verify)


class LinkedRecordingInputs(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.score = self.root / "score.musicxml"
        self.score.write_text("<score-partwise/>")
        self.performance = self.root / "choice.hpperformance"
        self.keyboard = self.root / "keyboard.json"
        self.keyboard.write_text('{"keys":[]}')
        self.stage = self.root / "configuration.json"
        self.stage.write_text(json.dumps({"piano": {"geometry": {
            "file": self.keyboard.name, "sha256": verify.digest(self.keyboard)}}}))
        self.plan = json.dumps({
            "sourceScoreIdentity": {"scoreRevision": verify.digest(self.score)},
            "physicalKeyPlan": {"planning": {"configuration": {"keyboardSHA256": verify.digest(self.keyboard)}}},
        })
        self.write_performance("A")

    def write_performance(self, title, motion=None):
        contents = {"version": 1, "title": title, "planJSON": self.plan}
        if motion is not None:
            contents["motion"] = motion
        self.performance.write_text(json.dumps(contents))

    def preferences(self, score, version):
        preferences = self.root / "app.plist"
        preferences.write_bytes(plistlib.dumps({"recital.lastLibrarySelection": plistlib.dumps({
            "scoreHash": score, "archiveID": version,
        })}))
        return preferences

    def test_current_pair_needs_the_requested_receipt(self):
        a = verify.linked_inputs(self.score, self.performance)
        self.write_performance("B", {
            "title": "B character", "identities": {"score": a["scoreSHA256"], "plan": a["planSHA256"]},
        })
        b = verify.linked_inputs(self.score, self.performance)
        self.assertEqual(a["planSHA256"], b["planSHA256"])
        self.assertNotEqual(a["performanceSHA256"], b["performanceSHA256"])
        self.assertEqual(b["motionTitle"], "B character")
        alias = self.root / "alias.hpperformance"
        alias.symlink_to(self.performance)
        with self.assertRaisesRegex(ValueError, "symbolic"):
            verify.linked_inputs(self.score, alias)
        stale = self.preferences(a["scoreSHA256"], a["performanceSHA256"])
        with self.assertRaisesRegex(ValueError, "did not prepare"):
            verify.verify_selection(b, stale, self.stage)
        selected = self.preferences(b["scoreSHA256"], b["performanceSHA256"])
        stage, receipt = verify.verify_selection(b, selected, self.stage)
        self.assertEqual(stage, verify.digest(self.stage))
        self.assertEqual(receipt["performanceSHA256"], b["performanceSHA256"])

    def test_wrong_source_bytes_and_embedded_plan_are_rejected(self):
        a = verify.linked_inputs(self.score, self.performance)
        self.plan += " "  # Valid JSON, but the embedded track is for different exact bytes.
        self.write_performance("A", {"title": "A", "identities": {
            "score": a["scoreSHA256"], "plan": a["planSHA256"],
        }})
        with self.assertRaisesRegex(ValueError, "embedded motion"):
            verify.linked_inputs(self.score, self.performance)
        self.score.write_text("<score-partwise version='4.0'/>")
        with self.assertRaisesRegex(ValueError, "different score"):
            verify.linked_inputs(self.score, self.performance)

    def test_selected_version_is_not_evidence_of_the_wrong_stage(self):
        a = verify.linked_inputs(self.score, self.performance)
        selected = self.preferences(a["scoreSHA256"], a["performanceSHA256"])
        self.keyboard.write_text('{"keys":[1]}')
        with self.assertRaisesRegex(ValueError, "built stage"):
            verify.verify_selection(a, selected, self.stage)

    def test_a_valid_pair_must_be_beside_each_other(self):
        elsewhere = self.root / "elsewhere"
        elsewhere.mkdir()
        moved = self.performance.rename(elsewhere / self.performance.name)
        with self.assertRaisesRegex(ValueError, "beside"):
            verify.linked_inputs(self.score, moved)


if __name__ == "__main__":
    unittest.main()
