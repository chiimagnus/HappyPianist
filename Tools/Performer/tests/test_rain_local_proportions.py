"""Run with Blender's Python and NumPy; the isolated candidate is not installed."""
import json
from pathlib import Path
import sys
import unittest

import numpy as np

HERE = Path(__file__).resolve()
sys.path.insert(0, str(HERE.parents[1] / "native"))

from rain_hand_proportions import HandFrame, SIDES, resized_joint
from rain_portrait import head_coordinates

CALIBRATION = HERE.parents[3] / "Resources/Performer/Rain/calibration.json"


class LocalProportionsTests(unittest.TestCase):
    def test_portrait_keeps_neck_profile_and_teeth(self):
        points = np.array([[0., -.46, .95], [0., -.62, 1.16], [.053, -.43, 1.168],
                           [.053, -.43, 1.126], [0., -.4, 1.13]])
        shaped = head_coordinates(points, "head")
        np.testing.assert_allclose(shaped[:2], points[:2], atol=.0005)
        np.testing.assert_array_equal(head_coordinates(points, "gums"), points)
        self.assertGreater(shaped[3, 2], points[3, 2])
        self.assertLess(shaped[2, 2], points[2, 2])
        self.assertLess(shaped[4, 1], points[4, 1])
        self.assertLess(float(np.linalg.norm(shaped - points, axis=1).max()), .012)

    def test_seated_gaze_lid_follow_does_not_fake_the_iris_direction(self):
        samples = np.array([[.052, -.43, 1.160], [.052, -.44, 1.130], [.125, -.43, 1.15],
                            [.052, -.47, .95]])
        lids = head_coordinates(samples, "eyelashes", forward_lids=True, portrait=False)
        self.assertLess(lids[0, 2] - samples[0, 2], -.004)
        self.assertLess(lids[1, 2] - samples[1, 2], -.003)
        np.testing.assert_allclose(lids[2:], samples[2:], atol=.0001)
        np.testing.assert_array_equal(head_coordinates(samples, "eyes", forward_lids=True, portrait=False), samples)

    def test_wider_hands_retain_wrist_floor_and_mirror_symmetry(self):
        seated = json.loads(CALIBRATION.read_text())["seatedJointPointsM"]
        joints = {name: (-x, z, y) for name, (x, y, z) in seated.items()}
        frames = {side: HandFrame.make(joints, side) for side in SIDES}
        changes=[]
        for side in SIDES:
            wrist = f"DEF-Hand.{side}"
            np.testing.assert_array_equal(resized_joint(wrist, joints[wrist], frames), joints[wrist])
            distal = [f"DEF-Thumb3.{side}", f"DEF-Pinky4.{side}"]
            before = np.array([joints[n] for n in distal])
            after = np.array([resized_joint(n, joints[n], frames) for n in distal])
            np.testing.assert_array_equal(after[:, 2], before[:, 2])
            gain = abs(after[0,0] - after[1,0]) - abs(before[0,0] - before[1,0])
            self.assertGreater(gain, .012)
            self.assertLess(gain, .027)
            changes.append(gain)
        self.assertAlmostEqual(*changes, delta=.00005)


if __name__ == "__main__":
    unittest.main()
