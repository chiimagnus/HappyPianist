"""Continuous in-plane resize of the existing Rain hands, in seated rig metres."""
from dataclasses import dataclass
import re

import numpy as np


DIGIT = re.compile(
    r"^(?:DEF-(?:Thumb|Index|Middle|Ring|Pinky)[1-4]|DEF-COR-(?:HLP-)?Thumb_?[1-3]|CTR-COR-Thumb_[1-3])\.([LR])$"
)
SIDES = ("L", "R")


def _smoothstep(t):
    t = np.clip(t, 0, 1)
    return t*t*(3 - 2*t)


@dataclass(frozen=True)
class HandFrame:
    wrist: np.ndarray
    forward: np.ndarray
    outward: np.ndarray

    @classmethod
    def make(cls, joints, side):
        wrist = np.asarray(joints[f"DEF-Hand.{side}"])[:2]
        forward = np.asarray(joints[f"DEF-Middle2.{side}"])[:2] - wrist
        forward /= np.linalg.norm(forward)
        reference = (np.asarray(joints[f"DEF-Pinky2.{side}"]) - joints[f"DEF-Index2.{side}"])[:2]
        outward = reference - (reference @ forward) * forward
        outward /= np.linalg.norm(outward)
        return cls(wrist, forward, outward)

    def resized(self, points):
        """Leave the wrist, body proportions, and relaxed fingertips' heights unchanged."""
        result = np.asarray(points, dtype=np.float64).copy()
        xy = result[..., :2]
        local = xy - self.wrist
        reach, width = local @ self.forward, local @ self.outward
        # Radial enlargement is phased in across the palm, not the forearm.
        width_gain = .22 * width * _smoothstep((reach - .008)/.042)
        length_gain = .09 * np.maximum(0, reach - .018) * _smoothstep((reach - .018)/.045)
        xy += width_gain[..., None]*self.outward + length_gain[..., None]*self.forward
        return result


def resized_joint(name, coordinates, frames):
    if match := DIGIT.fullmatch(name):
        return frames[match[1]].resized(coordinates)
    return coordinates


def weights_for_side(name, side):
    return name == f"DEF-Hand.{side}" or bool((match := DIGIT.fullmatch(name)) and match[1] == side)
