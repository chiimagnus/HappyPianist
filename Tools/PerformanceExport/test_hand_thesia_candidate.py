import copy
import unittest
from hand_thesia_candidate import compare, validate_motion, validate_source


def fixture():
    return {
        "performanceSchemaVersion": 2,
        "source": {"physicalKeyPlanSchemaVersion": 3,
                   "interpretationProfile": "r1-piano-physical-ownership-v6",
                   "jointPlanning": {"keyboardSHA256": "fixture"}},
        "duration": 1,
        "notes": [{"id": "a", "midi": 60, "time": .2, "release": .8,
                   "velocity": 64/127, "hand": "left", "finger": 2}],
        "pedals": [{"time": .3, "value": 1}],
    }


def candidate():
    return {"notes": [{"pitch": 60, "start": .2, "end": .8, "press": .2,
                       "release": .8, "hand": "L", "finger": 2, "velocity": 64}],
            "pedals": [[.3, 64, 127]], "fps": 30, "t0": 0, "frames": 31,
            "keyboard": {"keys": [{"pitch": i} for i in range(21, 109)]},
            "hands": {"L": {"frames": [[0.] * 81 for _ in range(31)],
                            "arch": [[0.] * 3 for _ in range(31)]}}}


class CandidateTests(unittest.TestCase):
    def test_matches_native_source(self):
        validate_source(fixture(), "fixture")
        validate_motion(fixture(), candidate(), 30)
        self.assertTrue(compare(fixture(), candidate())["musicalFactsMatch"])

    def test_changed_facts(self):
        result = candidate()
        result["notes"][0].update(press=.25, release=.7, finger=3)
        result["pedals"].clear()
        report = compare(fixture(), result)
        self.assertFalse(report["musicalFactsMatch"])
        for key in ("changedAttacks", "changedReleases", "changedFingers"):
            self.assertEqual(report["counts"][key], 1)
        self.assertFalse(report["pedalEvents"]["matches"])

    def test_missing_duplicate_and_foreign_attacks(self):
        for change, key in (("missing", "missingNotes"), ("duplicate", "ambiguousNotes"),
                            ("foreign", "extraNotes")):
            with self.subTest(change=change):
                result = candidate()
                if change == "missing":
                    result["notes"].clear()
                else:
                    note = copy.copy(result["notes"][0])
                    if change == "foreign":
                        note["pitch"] = 61
                    result["notes"].append(note)
                report = compare(fixture(), result)
                self.assertFalse(report["musicalFactsMatch"])
                self.assertGreater(report["counts"][key], 0)

    def test_mismatched_keyboard_and_overlapping_notes_rejected(self):
        with self.assertRaises(ValueError):
            validate_source(fixture(), "other")
        data = fixture()
        data["notes"].append(dict(data["notes"][0], id="b", time=.4))
        with self.assertRaises(ValueError):
            validate_source(data, "fixture")

    def test_missing_and_nonfinite_frames_rejected(self):
        for change in ("missing", "nonfinite"):
            result = candidate()
            if change == "missing":
                result["hands"]["L"]["frames"].pop()
            else:
                result["hands"]["L"]["frames"][0][0] = float("nan")
            with self.assertRaises(ValueError):
                validate_motion(fixture(), result, 30)


if __name__ == "__main__":
    unittest.main()
