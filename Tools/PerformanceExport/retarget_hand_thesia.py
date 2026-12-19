#!/usr/bin/env python3
"""Retarget the fixed Hand-thesia landmarks to Rain's existing native binding.

Offline research only. Preserve anatomical lengths, music, source time knots
and the actual captured rest TRS. This is a visual candidate, not skin-contact
or whole-body acceptance.
"""
import argparse
import hashlib
import importlib.util
import json
from pathlib import Path

import numpy as np

from hand_thesia_candidate import recital_identities

ROOT = Path(__file__).resolve().parents[2]
spec = importlib.util.spec_from_file_location("stage", ROOT / "Tools/Build/install-recital-stage.py")
stage = importlib.util.module_from_spec(spec)
spec.loader.exec_module(stage)


def read(path):
    return json.loads(path.read_text())


def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


def unit(v):
    length = np.linalg.norm(v)
    if not np.isfinite(length) or length < 1e-9:
        raise ValueError("Degenerate anatomical direction")
    return v / length


def rotation(q):
    x, y, z, w = q
    return np.array([[1-2*(y*y+z*z), 2*(x*y-z*w), 2*(x*z+y*w)],
                     [2*(x*y+z*w), 1-2*(x*x+z*z), 2*(y*z-x*w)],
                     [2*(x*z-y*w), 2*(y*z+x*w), 1-2*(x*x+y*y)]])


def quaternion(m):
    # Stable matrix-to-quaternion conversion using the largest component.
    a, b, c = m[0]
    d, e, f = m[1]
    g, h, i = m[2]
    values = [1+a-e-i, 1-a+e-i, 1-a-e+i, 1+a+e+i]
    k = int(np.argmax(values))
    q = ([values[0], b+d, c+g, h-f],
         [b+d, values[1], f+h, c-g],
         [c+g, f+h, values[2], d-b],
         [h-f, c-g, d-b, values[3]])[k]
    return unit(np.asarray(q))


def align(a, b):
    a, b = unit(a), unit(b)
    cross = np.cross(a, b)
    c = float(np.clip(a @ b, -1, 1))
    if c < -1+1e-9:
        axis = unit(np.cross(a, np.eye(3)[np.argmin(abs(a))]))
        return 2*np.outer(axis, axis)-np.eye(3)
    x,y,z = cross
    k = np.array([[0,-z,y],[z,0,-x],[-y,x,0]])
    return np.eye(3) + k + k@k/(1+c)


def palm(wrist, index, middle, little):
    x = unit(little-index)
    y = unit(middle-wrist - x*((middle-wrist)@x))
    return np.column_stack((x,y,np.cross(x,y)))


def arm(shoulder, elbow_rest, wrist_rest, target):
    a, b = np.linalg.norm(elbow_rest-shoulder), np.linalg.norm(wrist_rest-elbow_rest)
    d = unit(target-shoulder)
    distance = np.clip(np.linalg.norm(target-shoulder), abs(a-b)+1e-6, a+b-1e-6)
    wrist = shoulder + d*distance
    pole = elbow_rest-shoulder
    pole = unit(pole - d*(pole@d))
    along = (a*a-b*b+distance*distance)/(2*distance)
    elbow = shoulder+d*along+pole*np.sqrt(max(0,a*a-along*along))
    return elbow, wrist


def finger(anchor, target, lengths, directions):
    # Use the actual source segment directions as the shape prior, not a
    # hand-authored interpolation. FABRIK adapts that shape to native lengths.
    points = np.vstack([anchor, anchor + np.cumsum(lengths[:,None]*directions, axis=0)])
    if np.linalg.norm(target-anchor) >= sum(lengths):
        return np.vstack([anchor, anchor+np.cumsum(lengths[:,None]*unit(target-anchor),axis=0)])
    for _ in range(8):
        points[-1] = target
        for j in reversed(range(len(lengths))):
            points[j] = points[j+1]+lengths[j]*unit(points[j]-points[j+1])
        points[0] = anchor
        for j in range(len(lengths)):
            points[j+1] = points[j]+lengths[j]*unit(points[j+1]-points[j])
        if np.linalg.norm(points[-1]-target) < .00025:
            break
    return points


class Retarget:
    def __init__(self, configuration):
        self.configuration = configuration
        for ref in (configuration["performer"]["nativeImportContract"], configuration["performer"]["rig"],
                    configuration["performer"]["calibration"], configuration["piano"]["geometry"]):
            if digest(ROOT / ref["file"]) != ref["sha256"]:
                raise ValueError("Stage asset identity mismatch")
        performer = configuration["performer"]
        self.contract = read(ROOT/performer["nativeImportContract"]["file"])
        self.rig = read(ROOT/performer["rig"]["file"])
        self.calibration = read(ROOT/performer["calibration"]["file"])
        self.geometry = read(ROOT/configuration["piano"]["geometry"]["file"])
        self.joints = self.contract["sourceJoints"]
        self.indices = {j["name"]: i for i,j in enumerate(self.joints)}
        self.rest = {}
        self.world_rotation = {}
        self.asset = np.array(self.contract["models"][0]["modelToAsset"]).reshape(4,4).T
        for name in self.indices:
            self.rest_world(name)
        for name,matrix in self.rest.items():
            u, _, vt = np.linalg.svd(matrix[:3,:3])
            self.world_rotation[name] = u@vt
        self.sides = {}
        animated = set()
        for side, letter in (("left","L"),("right","R")):
            rig = self.rig[side]
            arm_names = [p.split("/")[-1] for p in rig["arm"]]
            digits = [[p.split("/")[-1] for p in chain] for chain in rig["digits"]]
            pad = self.calibration["staticFit"]["hands"][letter]["digits"]
            tips = [np.array(pad[d]["pointM"]) for d in ("Thumb","Index","Middle","Ring","Pinky")]
            rest_points = [np.vstack([self.position(n) for n in chain]+[tip]) for chain,tip in zip(digits,tips)]
            wrist = self.position(arm_names[-1])
            base = palm(wrist,*[rest_points[i][1] for i in (1,2,4)])
            self.sides[letter] = (arm_names,digits,rest_points,base)
            animated.update(arm_names)
            for i,chain in enumerate(digits):
                animated.update(chain if i == 0 else chain[1:])
        self.animated = sorted(animated,key=self.indices.__getitem__)

    def rest_world(self,name):
        if name not in self.rest:
            j = self.joints[self.indices[name]]
            m = np.eye(4)
            m[:3,:3] = rotation(j["rotation"])@np.diag(j["scale"])
            m[:3,3] = j["translation"]
            parent = self.rest_world(j["parent"]) if j["parent"] else self.asset
            self.rest[name] = parent@m
        return self.rest[name]

    def position(self,name):
        return self.rest[name][:3,3]

    def frame(self, rows, keyboard):
        desired = {}
        tip_errors, wrist_errors = [], []
        for side,(arm_names,digits,rest_points,base) in self.sides.items():
            points = np.asarray(rows[side]).reshape(27,3)
            # Native keyboard is centred, Y-up; +Z is toward the player.
            # The source has x from low edge, z up, y away from player.
            p = np.column_stack((
                (points[:,0]/keyboard["width"]-.5)*self.geometry["keyboardWidth"],
                .74+points[:,2]*.0095/keyboard["travel"],
                .15-points[:,1]*.15/keyboard["white_length"]))
            source_wrist = (p[24]+p[25])/2
            hand_delta = palm(source_wrist,p[5],p[10],p[20])@base.T
            upper,lower,hand = arm_names
            shoulder,elbow_rest,wrist_rest = [self.position(n) for n in arm_names]
            target_wrist = p[10]-hand_delta@(rest_points[2][1]-wrist_rest)
            elbow,wrist = arm(shoulder,elbow_rest,wrist_rest,target_wrist)
            wrist_errors.append(float(np.linalg.norm(wrist-target_wrist)))
            desired[upper] = align(elbow_rest-shoulder,elbow-shoulder)@self.world_rotation[upper]
            desired[lower] = align(wrist_rest-elbow_rest,wrist-elbow)@self.world_rotation[lower]
            desired[hand] = hand_delta@self.world_rotation[hand]
            for f,(chain,rest) in enumerate(zip(digits,rest_points)):
                first = 0 if f==0 else 1
                source = p[:4] if f==0 else p[5*f:5*f+4]
                anchors = wrist+((rest-wrist_rest)@hand_delta.T)
                lengths = np.linalg.norm(np.diff(rest[first:],axis=0),axis=1)
                dirs = np.array([unit(v) for v in np.diff(source,axis=0)])
                solved = finger(anchors[first],source[-1],lengths,dirs)
                tip_errors.append(float(np.linalg.norm(solved[-1]-source[-1])))
                for j,name in enumerate(chain[first:]):
                    baseline = hand_delta@(rest[first+j+1]-rest[first+j])
                    desired[name] = align(baseline,solved[j+1]-solved[j])@hand_delta@self.world_rotation[name]
        # Convert the intended world orientations into the actual imported
        # hierarchy. Static intermediate metacarpals follow the palm.
        cache = {}
        def orientation(name):
            if name in desired:
                return desired[name]
            if name not in cache:
                j = self.joints[self.indices[name]]
                parent = j["parent"]
                cache[name] = (orientation(parent) if parent else self.asset[:3,:3])@rotation(j["rotation"])
            return cache[name]
        values = []
        for name in self.animated:
            parent = self.joints[self.indices[name]]["parent"]
            local = orientation(parent).T@desired[name]
            values.append([round(float(v),8) for v in quaternion(local)])
        return values,tip_errors,wrist_errors

    def binding(self):
        return {"joints":[{"name":j["name"],"parent":j["parent"],
                           "rest":{"position":j["translation"],"rotation":j["rotation"],"scale":j["scale"]},
                           **({"anatomicalParent":j["anatomicalParent"]} if j.get("anatomicalParent") else {})}
                          for j in self.joints],
                "morphs":[{"mesh":m["name"],"source":m["source"],
                           "names":[v["name"] for v in m["morphChannels"]]}
                          for m in self.contract["sourceMeshes"] if m["morphChannels"]]}


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--landmarks",type=Path,required=True)
    ap.add_argument("--recital", type=Path, required=True, help="Native .hpperformance file with the exact plan")
    ap.add_argument("--projection", type=Path, required=True, help="Exact separate seconds projection used for comparison")
    ap.add_argument("--comparison",type=Path,required=True)
    ap.add_argument("--output",type=Path,required=True)
    args=ap.parse_args()
    source,comparison = read(args.landmarks),read(args.comparison)
    if args.recital.suffix.lower() != ".hpperformance" or args.output.suffix.lower() == ".hpperformance":
        raise ValueError("Retargeting reads a .hpperformance and emits raw research motion, not a recital file")
    perf=read(args.projection)
    document=read(args.recital)
    if (not comparison["musicalFactsMatch"] or digest(args.landmarks)!=comparison["landmarksSHA256"]
            or digest(args.projection)!=comparison["performanceSHA256"]
            or source["performanceMode"]!="fixed"):
        raise ValueError("Expected the exact fixed performance landmarks")
    config=read(ROOT/"Tools/Build/stage-rain-research.json")
    keyboard_hash=config["piano"]["geometry"]["sha256"]
    if comparison["nativeKeyboardSHA256"]!=keyboard_hash:
        raise ValueError("Wrong keyboard")
    score_hash,plan_hash=recital_identities(document, perf, keyboard_hash)
    solver=Retarget(config)
    fps,count=source["fps"],source["frames"]
    if source["t0"]!=0 or not 2<=count<=30000 or set(source["hands"])!={"L","R"}:
        raise ValueError("Invalid source coverage")
    result={"version":2,"kind":"research-local-trs/v2",
            "interpolation":stage.MOTION_INTERPOLATION,"title":"Hand-thesia · Rain 动作预览",
            "identities":{"score":score_hash,"plan":plan_hash,
                          "physicalConfiguration":stage.physical_identity(config)},
            "provenance":{"sourceMotionSHA256":digest(args.landmarks),
                          "method":"fixed landmarks; native-length arm IK and finger direction retarget",
                          "morphs":"No source facial or body motion; retained rest",
                          "limitations":["Local visual research; no Rain skin-contact or collision acceptance",
                                         "Body, facial expression and foot are static",
                                         "Original 30 Hz frame coverage, no extrapolation"]},
            "maximumFrameInterval":1/fps+1e-9,"binding":solver.binding(),
            "animatedJoints":solver.animated,"rotationFrames":[]}
    if result["binding"]["morphs"]:
        raise ValueError("The current compact candidate has no animated morphs")
    tips,wrists=[],[]
    for i in range(count):
        time=i/fps
        if time>perf["duration"]: raise ValueError("Source exceeds music")
        rotations,t,w=solver.frame({s:source["hands"][s]["frames"][i] for s in ("L","R")},source["keyboard"])
        tips.extend(t);wrists.extend(w)
        result["rotationFrames"].append({"time":time,"rotations":rotations})
        if i%1000==0:print("Retargeted",i,"/",count,flush=True)
    with args.output.open("x") as f: json.dump(result,f,separators=(",",":"),allow_nan=False)
    print(json.dumps({"frames":count,"animatedJoints":len(solver.animated),
                      "fileBytes":args.output.stat().st_size,
                      "kinematicTipErrorMmMedian":float(np.median(tips)*1000),
                      "kinematicTipErrorMmMax":max(tips)*1000,
                      "wristReachErrorMmMax":max(wrists)*1000}))
if __name__=="__main__":
    main()
