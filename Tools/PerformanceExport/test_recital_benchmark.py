"""Mechanical windows for comparing motion candidates on the same score."""

import json
from pathlib import Path
import tempfile
import unittest

from prepare_recital_assets import REPO, benchmark, selected_archives

GEOMETRY = json.loads((REPO / "Resources/Piano/piano-geometry.json").read_text())


def key(event, time, release, midi, hand="left", finger=1):
    return dict(id=event, hand=hand, finger=finger, midi=midi, tick=round(time * 1000),
                attackStart=time - .035, time=time, release=release,
                releaseEnd=release + .045, soundOff=20)


def windows(*notes, geometry=GEOMETRY):
    piece = dict(notes=notes, logicalNotes=notes, leadInSeconds=1,
                 duration=21, measures=[], pedals=[])
    plan = dict(physicalKeyPlan=dict(strokes=notes), noteEvents=notes)
    return {w["kind"]: w for w in benchmark(piece, plan, geometry)["windows"]}


class RecitalBenchmarkTests(unittest.TestCase):
    def test_held_window_measures_the_common_overlap_not_just_remaining_duration(self):
        result = windows(key("held", 1, 7, 48), key("short", 2, 2.2, 50),
                         key("long", 3, 6, 52))["new-attack-during-held-note"]
        self.assertEqual(result["physicalEventIDs"], ["held", "long"])
        self.assertEqual(result["measurements"]["overlapSeconds"], 3)

    def test_restrike_in_two_chords_is_one_key_and_includes_chord_context(self):
        result = windows(key("a", 1, 1.2, 48), key("b", 1, 1.2, 53),
                         key("c", 1.5, 2, 53, finger=3), key("d", 1.5, 2, 55),
                         key("e", 4, 5, 55))["repeated-key"]
        self.assertEqual(result["physicalEventIDs"], ["a", "b", "c", "d"])
        self.assertEqual(result["measurements"]["midi"], 53)
        self.assertEqual(result["measurements"]["intervalSeconds"], .5)
        self.assertAlmostEqual(result["measurements"]["freeSeconds"], .22)

    def test_rest_starts_when_the_last_finger_releases_not_when_sound_ends(self):
        result = windows(key("sustain", 1, 4, 48), key("short", 2, 2.2, 50),
                         key("opposite", 3, 5, 65, "right"), key("return", 6, 6.5, 55))
        gap = result["one-hand-rest"]
        self.assertEqual(gap["physicalEventIDs"], ["sustain", "opposite", "return"])
        self.assertAlmostEqual(gap["measurements"]["freeSeconds"], 1.92)
        self.assertEqual(gap["measurements"]["hand"], "left")

    def test_other_hand_needs_to_play_during_the_gap_and_no_finger_may_be_busy(self):
        for notes in [
            [key("a", 1, 2, 48), key("b", 4, 5, 50), key("c", 1, 2, 64, "right")],
            [key("a", 1, 5, 48), key("b", 2, 2.5, 50),
             key("c", 4, 5, 52), key("d", 3, 4, 64, "right")],
            [key("a", 1, 2, 48), key("b", 2.05, 3, 50), key("c", 1, 3, 64, "right")],
        ]:
            with self.subTest(notes=notes):
                result = windows(*notes)
                self.assertNotIn("one-hand-rest", result)
                self.assertNotIn("repeated-key", result)

    def test_same_finger_jump_is_ranked_on_actual_free_time_and_finite_key_bounds(self):
        events = [key("old", 1, 1.9, 48), key("new", 2, 2.75, 64),
                  key("again", 4, 4.1, 48), key("other", 4.2, 4.3, 64, "right")]
        piece = dict(notes=events, logicalNotes=events, leadInSeconds=1,
                     duration=5, measures=[], pedals=[])
        plan = dict(physicalKeyPlan=dict(strokes=events), noteEvents=events)
        result = benchmark(piece, plan, GEOMETRY)
        jump = next(w for w in result["windows"] if w["kind"] == "same-finger-transfer")
        self.assertEqual(jump["physicalEventIDs"], ["old", "new"])
        self.assertAlmostEqual(jump["measurements"]["freeSeconds"], .02)
        self.assertAlmostEqual(jump["measurements"]["keyGapMeters"], .1888)
        self.assertEqual(jump["measurements"]["hand"], "left")

    def test_nominal_key_edges_do_not_require_a_render_mesh(self):
        layout = {"keys": [dict(midi=48, x=-.10, width=.022), dict(midi=64, x=.12, width=.012)]}
        jump = windows(key("a", 1, 1.2, 48), key("b", 1.8, 2.1, 64), geometry=layout)
        self.assertAlmostEqual(jump["same-finger-transfer"]["measurements"]["keyGapMeters"], .203)

    def test_earlier_attack_start_wins_over_note_on_order(self):
        earlier = key("early", 3.01, 3.11, 53, finger=3)
        later = key("late", 3, 3.1, 50, finger=2)
        later["attackStart"] = 2.997
        gap = windows(key("first", 1, 1.2, 48), later, earlier, key("other", 2, 3, 67, "right"))
        self.assertAlmostEqual(gap["one-hand-rest"]["measurements"]["freeSeconds"], 1.73)

    def test_repeat_does_not_skip_an_intervening_hand_change(self):
        result = windows(key("a", 1, 1.2, 48), key("b", 2, 2.2, 48, "right"), key("c", 3, 3.2, 48))
        self.assertNotIn("repeated-key", result)

    def test_research_export_needs_an_explicit_study_root(self):
        with tempfile.TemporaryDirectory() as directory:
            study = Path(directory)
            archive = study / "private-piece/research-recital/manifest.json"
            archive.parent.mkdir(parents=True)
            archive.write_text("{}")
            with self.assertRaisesRegex(ValueError, "reviewed recital"):
                selected_archives(REPO / "Resources/Music", None, ["private-piece"])
            self.assertEqual(selected_archives(REPO / "Resources/Music", study, ["private-piece"]), [archive])
            self.assertEqual(len(selected_archives(REPO / "Resources/Music", None, [])), 4)
            self.assertEqual(len(selected_archives(REPO / "Resources/Music", study, [])), 5)

    def test_public_corpus_uses_native_attacks_and_never_claims_motion(self):
        for directory in ("satie-gymnopedie-1", "bach-prelude-bwv846",
                          "burgmuller-op100-2", "mozart-menuet-k2"):
            with self.subTest(directory=directory):
                root = REPO / "Resources/Music" / directory / "recital"
                piece = json.loads((root / "performance.json").read_text())
                plan = json.loads((root / "plan.json").read_text())
                result = benchmark(piece, plan, GEOMETRY)
                by_id = {n["id"]: n for n in piece["notes"]}
                self.assertFalse(result["motionProvided"])
                self.assertTrue({"one-hand-rest", "repeated-key", "same-finger-transfer"} <=
                                {w["kind"] for w in result["windows"]})
                for w in result["windows"]:
                    selected = [by_id[event] for event in w["physicalEventIDs"]]
                    self.assertEqual(w["startSeconds"], min(n["attackStart"] for n in selected))
                    self.assertEqual(w["endSeconds"], max(n["releaseEnd"] for n in selected))


if __name__ == "__main__":
    unittest.main()
