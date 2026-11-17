"""Retarget the BCD "Cool Twin Sword Anims" clips (ue_twin_export.py) onto R6 with a sword in EACH hand.

  python -I ue_to_r6_twin.py <export_dir> <out_dir> [clip_rel ...]

Builds on ue_to_r6.py (same body solve, body fit, foot planting, pop limits, thinning and clearance search), changed:
- No weapon_r bone in this skeleton: the swords hang on the sockets S_SwordR (hand_r) and S_SwordL (hand_l)
  (export_dir/sockets.json, read from the skeleton asset). Each sword frame = hand * socket; the twin sword's blade
  runs along the socket's +Z, so it is turned onto the +Y that the R6 Handle uses (+90 deg about X).
- Two sword joints: "Handle" (Part0 Right Arm, C0 = (0,-1,0)) and "HandleL" (Part0 Left Arm, C0 = (0,-1,0)), both
  with C1 = identity and the blade along +Y. Pose "HandleL" goes under the "Left Arm" pose.
- No two-handed grip: the left arm aims at the left sword's grip (the socket origin) like the right arm does.
- Clearance uses the real dancer-sword silhouette (assets/models/dancer-swords/roblox/blade_samples.json, studs,
  grip at 0, 4.6 studs pommel..tip). The right blade is cleared by ue_to_r6's per-frame search (push, grip slide,
  head lean, leg step, sword turn). The left blade gets its own pass: per clashing frame the smallest turn of the
  left sword about its grip that clears the body (or the least-clashing turn up to 60 deg), eased in and out over
  6 frames, then the whole clip is solved again with those turns.
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ue_to_r6 as U  # noqa: E402
from ue54_ctrlrig import rotator_quat  # noqa: E402
from ue_anim_preview import qmul, qrot  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
SAMPLES = [tuple(s) for s in json.load(open(os.path.join(HERE, "..", "assets", "models", "dancer-swords", "roblox",
                                                       "blade_samples.json")))]
U.BLADE_SAMPLES = SAMPLES
U.FAST_SAMPLES = [s for s in SAMPLES if abs(s[1] - sum(x[1] for x in SAMPLES if abs(x[0] - s[0]) < 1e-6) /
                                             max(1, sum(1 for x in SAMPLES if abs(x[0] - s[0]) < 1e-6))) < 1e-3][::2]
U.FAST_SAMPLES = [(t, lat, 0.16) for t, lat, _ in U.FAST_SAMPLES]
U.HILT = (1e6, 1e6)   # never two-handed
U.MAX_TURN = 50
if "HandleL" not in U.JOINTS:
    U.JOINTS.append("HandleL")
_motor = U.motor


def motor(name, pos, R):
    return _motor("Handle" if name == "HandleL" else name, pos, R)


U.motor = motor
ALIGN = (math.sin(math.pi / 4), 0.0, 0.0, math.cos(math.pi / 4))   # local +Y -> +Z
EXEMPT = 0.6   # hilt + guard inside the holding fist


class TwinRetarget(U.Retarget):
    def __init__(self, skel, sockets):
        super().__init__(skel)
        n = len(skel)
        self.I["weapon_r"], self.I["weapon_l"] = n, n + 1
        self.sock = {}
        for key, side in (("S_SwordR", "r"), ("S_SwordL", "l")):
            s = sockets[key]
            p, y, r = s["RelativeRotation"]   # FRotator memory order: Pitch, Yaw, Roll
            self.sock[side] = (s["BoneName"], s["RelativeLocation"], qmul(rotator_quat(r, p, y), ALIGN))
        self.lfix = {}

    def frame(self, clip, f):
        loc, root = super().frame(clip, f)
        loc = list(loc)
        for side in ("r", "l"):
            bone, sp, sq = self.sock[side]
            hp, hq = loc[self.I[bone]]
            loc.append(([hp[k] + v for k, v in enumerate(qrot(hq, sp))], qmul(hq, sq)))
        return loc, root

    def palm(self, loc, I, side):
        if side == "l":
            return loc[I["weapon_l"]][0]
        return U.Retarget.palm(loc, I, side)

    def solve(self, clip, f, fix=None, push=0.0, w_over=None, goff=None, tilt=None, legmove=None):
        out, root, wr = super().solve(clip, f, fix, push, 0.0, goff, tilt, legmove)
        last = self.last
        last.pop("hl", None)   # no two-hand exemption for the right blade
        loc, _ = self.fk(clip, f)
        wq = loc[self.I["weapon_l"]][1]
        A = U.A
        WsL = U.cols(U.mv(A, qrot(wq, (1, 0, 0))), U.mv(A, qrot(wq, (0, 1, 0))), U.mul(U.mv(A, qrot(wq, (0, 0, 1))), -1))
        lf = self.lfix.get(f)
        if lf:
            WsL = U.mm(U.axis_angle(*lf), WsL)
        Rt = last["c"], last["Rt"]
        c, Rt = Rt
        Rl = out["Left Arm"][1]
        arm_w = U.mm(Rt, Rl)
        H = U.add(c, U.mv(Rt, U.LIMBS["Left Arm"][0]))
        gL = U.add(H, U.mv(arm_w, U.LIMBS["Left Arm"][1]))
        out["HandleL"] = ([0.0, 0.0, 0.0], U.mm(U.mT(arm_w), WsL))
        last["gL"], last["WsL"] = gL, WsL
        return out, root, wr

    def pen(self, last, g, Ws, hold, boxes=None, fast=False):
        """deepest penetration of one sword (grip g, frame Ws) into the R6 body, skipping its own fist"""
        boxes = boxes or self.boxes(last)
        b = [Ws[0][1], Ws[1][1], Ws[2][1]]
        x = [Ws[0][0], Ws[1][0], Ws[2][0]]
        worst, part = 0.0, None
        for name, C, R, half in boxes:
            RT = U.mT(R)
            for t, lat, rad in (U.FAST_SAMPLES if fast else SAMPLES):
                if name == hold and t < EXEMPT:
                    continue
                p = U.add(g, U.add(U.mul(b, t), U.mul(x, lat)))
                q = U.mv(RT, U.sub(p, C))
                d0, d1, d2 = abs(q[0]) - half[0], abs(q[1]) - half[1], abs(q[2]) - half[2]
                if d0 > rad or d1 > rad or d2 > rad:
                    continue
                o = math.sqrt(max(d0, 0) ** 2 + max(d1, 0) ** 2 + max(d2, 0) ** 2)
                pe = rad - (o + min(max(d0, d1, d2), 0))
                if pe > worst:
                    worst, part = pe, name
        return worst, part

    def left_fix(self, last, prev_axis=None, max_deg=60):
        """smallest turn of the left sword about its grip that clears the body; else the least-clashing one"""
        boxes = self.boxes(last)
        Ws = last["WsL"]
        b = [Ws[0][1], Ws[1][1], Ws[2][1]]
        u = U.unit(U.cross(b, [0, 1, 0])) if abs(b[1]) < 0.95 else U.unit(U.cross(b, [1, 0, 0]))
        v = U.cross(b, u)
        base = self.pen(last, last["gL"], Ws, "Left Arm", boxes)[0]
        least = (base, None)
        for deg in range(3, max_deg + 1, 3):
            ang = math.radians(deg)
            cands = []
            for k in range(16):
                a = 2 * math.pi * k / 16
                axis = U.add(U.mul(u, math.cos(a)), U.mul(v, math.sin(a)))
                W2 = U.mm(U.axis_angle(axis, ang), Ws)
                pe = self.pen(last, last["gL"], W2, "Left Arm", boxes)[0]
                if pe < least[0] - 1e-4:
                    least = (pe, (axis, ang))
                if pe <= 0.0:
                    cands.append((-U.dot(axis, prev_axis) if prev_axis else 0.0, axis))
            if cands:
                cands.sort(key=lambda c: c[0])
                return (cands[0][1], ang)
        return least[1]


def retarget_twin(rt, clip):
    rt.lfix = {}
    U.retarget_clip(rt, clip)   # pass 1: body + right blade; records the left blade per frame in rt.last
    n = clip["keys"]
    raw = [None] * n
    prev = None
    for f in range(n):
        rt.solve(clip, f)
        last = rt.last
        if rt.pen(last, last["gL"], last["WsL"], "Left Arm")[0] > U.PEN_TOL:
            fx = rt.left_fix(last, prev)
            raw[f] = fx
            if fx:
                prev = fx[0]
    eased = {}
    for f in range(n):
        best = None
        for k in range(-U.RAMP, U.RAMP + 1):
            j = f + k
            if 0 <= j < n and raw[j]:
                a = raw[j][1] * (1 - abs(k) / (U.RAMP + 1))
                if best is None or a > best[1]:
                    best = (raw[j][0], a)
        if best:
            eased[f] = best
    rt.lfix = eased
    res = U.retarget_clip(rt, clip)   # pass 2: everything again, with the left sword turns in
    # left blade check after the fixes
    bad, worst = 0, 0.0
    for f in range(n):
        rt.solve(clip, f)
        pe = rt.pen(rt.last, rt.last["gL"], rt.last["WsL"], "Left Arm")[0]
        if pe > U.PEN_TOL:
            bad += 1
        worst = max(worst, pe)
    res["check"]["leftClashBefore"] = sum(1 for r in raw if r is not None)
    res["check"]["leftClashAfter"] = bad
    res["check"]["leftWorst"] = round(worst, 3)
    res["check"]["leftMaxFixDeg"] = round(max((math.degrees(v[1]) for v in eased.values()), default=0), 1)
    return res


_RT = None


def _work(args):
    global _RT
    export_dir, out_dir, rel = args
    if _RT is None:
        skel = json.load(open(os.path.join(export_dir, "skeleton.json")))["bones"]
        _RT = TwinRetarget(skel, json.load(open(os.path.join(export_dir, "sockets.json"))))
    clip = json.load(open(os.path.join(export_dir, "clips", rel)))
    res = retarget_twin(_RT, clip)
    dst = os.path.join(out_dir, rel[:-5] + ".r6.json")
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with open(dst, "w") as fh:
        json.dump(res, fh, separators=(",", ":"))
    return {"clip": rel[:-5], "frames": res["frames"], "keys": res["keptKeys"], **res["check"]}


def main(export_dir, out_dir, only=None):
    import multiprocessing as mp
    root = os.path.join(export_dir, "clips")
    todo = only or [os.path.relpath(os.path.join(d, f), root).replace("\\", "/")
                    for d, _, fs in os.walk(root) for f in fs if f.endswith(".json")]
    jobs = [(export_dir, out_dir, rel) for rel in sorted(todo)]
    with mp.Pool(max(1, (os.cpu_count() or 2) - 1)) as pool:
        summary = sorted(pool.map(_work, jobs, chunksize=1), key=lambda x: x["clip"])
    for x in summary:
        print(f'{x["clip"].split("/")[-1]:42s} {x["frames"]:4d} fr -> {x["keys"]:4d} keys | R clash {x["clashFramesBefore"]:3d} -> '
              f'{x["clashFramesAfter"]:3d} (turn {x["maxFixDeg"]}) | L clash {x["leftClashBefore"]:3d} -> {x["leftClashAfter"]:3d} '
              f'(turn {x["leftMaxFixDeg"]}, worst {x["leftWorst"]}) | pops {x["pops"]} | feet {x["feetBelow"]}')
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "index.json"), "w") as fh:
        json.dump({"clips": summary}, fh, indent=1)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3:] or None)
