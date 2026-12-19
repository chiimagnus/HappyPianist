import sys
import unittest
from pathlib import Path

import numpy as np

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "native"))
from rain_skin_finish import FINISHES, skin_finish, skin_noise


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

    def test_ivory_palette_is_not_a_tint_of_donor_brown(self):
        points = np.array([(0,-.43,1.20),(.06,-.44,1.10),(.02,-.44,1.09)])
        original = np.array([[.27,.13,.05],[.18,.08,.04],[.05,.02,.01]])
        previous, _, _ = skin_finish(points, original, "warm-neutral", head=True)
        ivory, _, _ = skin_finish(points, original, "ivory-warm", head=True)
        self.assertTrue((ivory[0] - previous[0] > .34).all())
        self.assertGreater(ivory[0,0], ivory[0,1])
        self.assertGreater(ivory[0,1]-ivory[0,2], ivory[0,0]-ivory[0,1])
        self.assertGreater(ivory[0,1] - ivory[2,1], .39)

    def test_ivory_retains_lips_and_knuckle_tones_without_dyeing_the_wrist(self):
        color = np.tile([.27,.13,.05], (2,1))
        face = np.array([(0,-.43,1.064),(.05,-.43,1.04)])
        hands = np.array([(.22,-.098,.786),(.22,-.205,.786)])
        lips, _, _ = skin_finish(face, color, "ivory-warm", head=True)
        joints, _, _ = skin_finish(hands, color, "ivory-warm", head=False)
        self.assertGreater(lips[1,1]-lips[0,1], .16)
        self.assertGreater(joints[1,1]-joints[0,1], .036)
        self.assertGreater(joints[0,0]-joints[0,1], joints[1,0]-joints[1,1])

    def test_reference_finish_avoids_yellow_tint_and_periodic_pattern(self):
        color = np.tile([.27,.13,.05], (2,1))
        point = np.array([(0,-.43,1.201),(0,-.43001,1.201)])
        ivory, _, _ = skin_finish(point, color, "ivory-warm", head=True)
        original, _, _ = skin_finish(point, color, "warm-neutral", head=True)
        for finish in ("reference-neutral", "reference-soft"):
            skin, roughness, _ = skin_finish(point, color, finish, head=True)
            self.assertLess(skin[0,1] - skin[0,2], ivory[0,1] - ivory[0,2] - .08)
            self.assertGreater(skin[0,1] - original[0,1], .25)
            self.assertAlmostEqual(roughness[0], roughness[1], delta=.004)
        np.testing.assert_allclose(skin_noise(point, 560), skin_noise(point.copy(), 560))

    def test_surface_channels_are_bounded_without_painting_over_lips(self):
        points = np.array([(0, -.425, 1.064), (.068, -.426, 1.112), (.05, -.52, 1.14)])
        original = np.array([[.40,.12,.14],[.40,.12,.14],[1,0,0]])
        a, r, _ = skin_finish(points, original, "warm-neutral", head=True)
        self.assertTrue(((a>=0)&(a<=1)).all() and ((r>=.40)&(r<=.82)).all())
        self.assertLess(np.linalg.norm(a[0]-original[0]), np.linalg.norm(a[1]-original[1]))


if __name__ == "__main__":
    unittest.main()
