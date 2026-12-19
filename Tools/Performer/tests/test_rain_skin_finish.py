import sys
import unittest
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "native"))
from rain_skin_finish import FINISHES, skin_finish


class RainSkinFinish(unittest.TestCase):
    def test_mapped_face_zones_keep_anatomical_gloss(self):
        forehead, cheek, ear = (0, -.424, 1.198), (.068, -.426, 1.112), (.095, -.558, 1.120)
        points = np.array([forehead, cheek, ear])
        original = np.tile([.51, .40, .31], (3, 1))
        albedo, rough, masks = skin_finish(points, original, "warm-neutral", head=True)
        self.assertTrue(masks["forehead"][0] and masks["cheek"][1] and masks["ear"][2])
        self.assertGreater(rough[1] - rough[0], .07)
        self.assertGreater(np.mean(abs(albedo-original)), .018)
        self.assertGreater(albedo[2,0]-albedo[2,1], albedo[0,0]-albedo[0,1])

    def test_neck_and_both_hands_receive_surface_material(self):
        p = np.array([(0,-.48,.98),(.23,-.085,.79),(-.23,-.085,.79)])
        original = np.tile([.50,.40,.31], (3,1))
        for variant in FINISHES:
            a, r, zones = skin_finish(p, original, variant, head=False)
            self.assertTrue(zones["neck"][0] and zones["leftHand"][1] and zones["rightHand"][2])
            self.assertTrue((np.mean(abs(a-original),axis=1)>.014).all(), variant)
            self.assertAlmostEqual(r[1], r[2], delta=.025)
        self.assertGreater(np.linalg.norm(skin_finish(p, original, "warm-neutral", head=False)[0]
                          - skin_finish(p, original, "soft-matte", head=False)[0]), .07)

    def test_surface_channels_are_bounded_without_painting_over_lips(self):
        points = np.array([(0, -.425, 1.064), (.068, -.426, 1.112), (.05, -.52, 1.14)])
        original = np.array([[.40,.12,.14],[.40,.12,.14],[1,0,0]])
        a, r, _ = skin_finish(points, original, "warm-neutral", head=True)
        self.assertTrue(((a>=0)&(a<=1)).all() and ((r>=.40)&(r<=.82)).all())
        self.assertLess(np.linalg.norm(a[0]-original[0]), np.linalg.norm(a[1]-original[1]))


if __name__ == "__main__":
    unittest.main()
