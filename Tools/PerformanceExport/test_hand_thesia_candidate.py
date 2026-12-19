import copy
import hashlib
import json
import unittest
from hand_thesia_candidate import compare, fixed_input, measure_landmark_contacts, validate_motion, validate_source, recital_identities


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
            "pedals": [[.3, 64, 127]], "performanceMode": "fixed", "fps": 30, "t0": 0, "frames": 31,
            "keyboard": {"keys": [{"pitch": i} for i in range(21, 109)]},
            "hands": {"L": {"frames": [[0.] * 81 for _ in range(31)],
                            "arch": [[0.] * 3 for _ in range(31)]}}}


class CandidateTests(unittest.TestCase):
    def test_retarget_requires_exact_embedded_score_plan_and_stage(self):
        performance = fixture()
        plan = {"sourceScoreIdentity": {"scoreRevision": "score-hash"},
                "physicalKeyPlan": {"planning": {"configuration": {"keyboardSHA256": "fixture"}}}}
        text = json.dumps(plan, indent=2)
        digest = hashlib.sha256(text.encode()).hexdigest()
        performance["source"].update(sha256="score-hash", planSHA256=digest)
        document = {"version": 1, "title": "Example", "planJSON": text}
        self.assertEqual(recital_identities(document, performance, "fixture"), ("score-hash", digest))
        for other in ({**document, "planJSON": text + "\n"},
                      {**document, "planJSON": text.replace("score-hash", "other")}):
            with self.assertRaisesRegex(ValueError, "different recital"):
                recital_identities(other, performance, "fixture")
        with self.assertRaisesRegex(ValueError, "different recital"):
            recital_identities(document, performance, "other")
        with self.assertRaisesRegex(ValueError, "native recital performance"):
            recital_identities({"version": 4, "score": {}, "plan": {}}, performance, "fixture")
        del performance["source"]["planSHA256"]
        with self.assertRaisesRegex(ValueError, "different recital"):
            recital_identities(document, performance, "fixture")

    def test_matches_native_source(self):
        validate_source(fixture(), "fixture")
        validate_motion(fixture(), candidate(), 30)
        self.assertTrue(compare(fixture(), candidate())["musicalFactsMatch"])

    def test_exact_times_and_redundant_pedals(self):
        data = fixture()
        data["notes"][0].update(time=.23456789, release=.83456789)
        data["pedals"].insert(0, {"time": 0., "value": 0})
        projected = fixed_input(data)
        self.assertEqual(projected["notes"][0]["start"], .23456789)
        self.assertEqual(projected["notes"][0]["end"], .83456789)
        self.assertEqual(projected["pedals"], [[0., 64, 0], [.3, 64, 127]])
        result = candidate()
        result["notes"][0].update(start=.23456789, press=.23456789, end=.83456789, release=.83456789)
        result["pedals"] = projected["pedals"]
        self.assertTrue(compare(data, result)["musicalFactsMatch"])
        result["notes"][0]["release"] += 1e-8
        self.assertFalse(compare(data, result)["musicalFactsMatch"])

    def test_contact_uses_real_landmarks_not_declared_events(self):
        result = candidate()
        result["keyboard"].update(white_length=.13, travel=.01, black_rise=.013)
        result["keyboard"]["keys"] = [
            {"pitch": 60, "black": False, "x0": .5, "x1": .524, "length": .13}]
        # Finger 2's distal landmark (index 8) is initially outside the key.
        report = measure_landmark_contacts(fixture(), result)
        self.assertEqual(report["notesWithNoHit"], 1)
        for row in result["hands"]["L"]["frames"]:
            row[24:27] = [.512, .05, -.006]
        report = measure_landmark_contacts(fixture(), result)
        self.assertEqual(report["notesWithAllHits"], 1)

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
