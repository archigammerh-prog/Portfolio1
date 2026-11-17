"""Retarget the exported Unreal mannequin clips (ue_anim_export.py) onto a Roblox R6 rig plus a sword.

  python -I ue_to_r6.py <export_dir> <out_dir> [clip_rel ...]     (no clip list = every clip)

Per clip it writes <out_dir>/<clip_rel>.r6.json:
  {name, fps, length, loop?, keys: [[time, {joint: [x,y,z, qx,qy,qz,qw]}]], rootMotion: [[t, x,y,z, yawDeg]],
   grip: {twoHandFrames, meanErr, maxErr}}
joints = Motor6D Transform for RootJoint ("Torso"), Neck ("Head"), shoulders/hips ("Right Arm"...), and the
sword Motor6D ("Handle": Part0 Right Arm, C0 = CFrame.new(0, -1, 0), C1 = identity, blade along Handle +Y).

Method
- Unreal (cm, X, Y forward, Z up, character right = -X) -> Roblox HRP space (studs, X right, Y up, -Z forward):
  r = S * A u + (0, -3, 0), A = [[-1,0,0],[0,0,1],[0,-1,0]], S from the hip height. Rotations: A M A^T.
- In place: every pose is taken relative to the Unreal root bone; the root's travel and yaw go to rootMotion.
- Torso: rotation = the pelvis/spine_03 rotation away from rest (slerp 0.6); position puts the torso's hip line
  on the pelvis.
- Head: head rotation away from rest, relative to the torso.
- Limbs (R6 limbs are straight): aim the limb from its R6 pivot so its end points along shoulder->palm or
  hip->ankle. Twist follows the elbow/knee bend. Planted feet are solved to touch the ground.
- Sword: the Handle Transform reproduces the weapon_r rotation exactly (blade = weapon_r +Y, grip at the
  right hand's end).
- Two hands: when the Unreal left palm is on the hilt (close to the blade axis, on the handle), the R6 left
  arm is aimed at a point of the R6 hilt that its fixed reach can touch; blended in and out by distance.
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from ue_anim_preview import pose, qmul, qrot  # noqa: E402

# ---------------------------------------------------------------- small linear algebra

def add(a, b): return [a[0] + b[0], a[1] + b[1], a[2] + b[2]]
def sub(a, b): return [a[0] - b[0], a[1] - b[1], a[2] - b[2]]
def mul(a, k): return [a[0] * k, a[1] * k, a[2] * k]
def dot(a, b): return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]
def cross(a, b): return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]
def norm(a): return math.sqrt(dot(a, a))


def unit(a):
    n = norm(a)
    return [a[0] / n, a[1] / n, a[2] / n] if n > 1e-9 else [0.0, 0.0, 0.0]


def mT(m): return [[m[j][i] for j in range(3)] for i in range(3)]
def mm(a, b): return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
def mv(m, v): return [dot(m[0], v), dot(m[1], v), dot(m[2], v)]
def cols(c0, c1, c2): return [[c0[i], c1[i], c2[i]] for i in range(3)]


def axis_angle(ax, ang):
    x, y, z = unit(ax)
    c, s, t = math.cos(ang), math.sin(ang), 1 - math.cos(ang)
    return [[t * x * x + c, t * x * y - s * z, t * x * z + s * y],
            [t * x * y + s * z, t * y * y + c, t * y * z - s * x],
            [t * x * z - s * y, t * y * z + s * x, t * z * z + c]]


def swing(a, b):
    """Smallest rotation taking direction a to direction b."""
    a, b = unit(a), unit(b)
    c = max(-1.0, min(1.0, dot(a, b)))
    ax = cross(a, b)
    if norm(ax) < 1e-8:
        if c > 0:
            return [[1, 0, 0], [0, 1, 0], [0, 0, 1]]
        ax = cross(a, [1, 0, 0]) if abs(a[0]) < 0.9 else cross(a, [0, 1, 0])
    return axis_angle(ax, math.acos(c))


def m2q(m):
    t = m[0][0] + m[1][1] + m[2][2]
    if t > 0:
        s = math.sqrt(t + 1) * 2
        q = [(m[2][1] - m[1][2]) / s, (m[0][2] - m[2][0]) / s, (m[1][0] - m[0][1]) / s, s / 4]
    elif m[0][0] > m[1][1] and m[0][0] > m[2][2]:
        s = math.sqrt(1 + m[0][0] - m[1][1] - m[2][2]) * 2
        q = [s / 4, (m[0][1] + m[1][0]) / s, (m[0][2] + m[2][0]) / s, (m[2][1] - m[1][2]) / s]
    elif m[1][1] > m[2][2]:
        s = math.sqrt(1 + m[1][1] - m[0][0] - m[2][2]) * 2
        q = [(m[0][1] + m[1][0]) / s, s / 4, (m[1][2] + m[2][1]) / s, (m[0][2] - m[2][0]) / s]
    else:
        s = math.sqrt(1 + m[2][2] - m[0][0] - m[1][1]) * 2
        q = [(m[0][2] + m[2][0]) / s, (m[1][2] + m[2][1]) / s, s / 4, (m[1][0] - m[0][1]) / s]
    n = math.sqrt(sum(v * v for v in q))
    return [v / n for v in q]


def qconj(q): return (-q[0], -q[1], -q[2], q[3])


def vslerp(a, b, t):
    """Direction a -> b along the great circle (no sweep through the origin, unlike lerp + normalise)."""
    c = max(-1.0, min(1.0, dot(a, b)))
    th = math.acos(c)
    if th < 1e-4:
        return unit(add(mul(a, 1 - t), mul(b, t)))
    if th > math.pi - 1e-3:  # opposite: turn about any perpendicular
        ax = unit(cross(a, [0, 1, 0])) if abs(a[1]) < 0.9 else unit(cross(a, [1, 0, 0]))
        return mv(axis_angle(ax, th * t), a)
    s0, s1 = math.sin((1 - t) * th) / math.sin(th), math.sin(t * th) / math.sin(th)
    return unit(add(mul(a, s0), mul(b, s1)))


def qslerp(a, b, t):
    d = sum(a[i] * b[i] for i in range(4))
    if d < 0:
        b, d = [-v for v in b], -d
    if d > 0.9995:
        r = [a[i] + (b[i] - a[i]) * t for i in range(4)]
    else:
        th = math.acos(d)
        s0, s1 = math.sin((1 - t) * th) / math.sin(th), math.sin(t * th) / math.sin(th)
        r = [a[i] * s0 + b[i] * s1 for i in range(4)]
    n = math.sqrt(sum(v * v for v in r))
    return [v / n for v in r]


def qmat(q):
    """Unreal quaternion -> 3x3 matrix (columns = rotated unit axes), via the validated qrot."""
    return cols(qrot(q, (1, 0, 0)), qrot(q, (0, 1, 0)), qrot(q, (0, 0, 1)))


A = [[-1, 0, 0], [0, 0, 1], [0, -1, 0]]
AT = mT(A)


def rb_rot(q):
    return mm(mm(A, qmat(q)), AT)


def smooth(x, lo, hi):
    if hi == lo:
        return 1.0 if x >= hi else 0.0
    t = max(0.0, min(1.0, (x - lo) / (hi - lo)))
    return t * t * (3 - 2 * t)


# ---------------------------------------------------------------- R6 constants (torso space, studs)

ROT_ROOT = [[-1, 0, 0], [0, 0, 1], [0, 1, 0]]
ROT_R = [[0, 0, 1], [0, 1, 0], [-1, 0, 0]]
ROT_L = [[0, 0, -1], [0, 1, 0], [1, 0, 0]]
LIMBS = {  # name: (pivot, rest end offset from pivot, C0 rotation)
    "Right Arm": ([1, 0.5, 0], [0.5, -1.5, 0], ROT_R),
    "Left Arm": ([-1, 0.5, 0], [-0.5, -1.5, 0], ROT_L),
    "Right Leg": ([1, -1, 0], [-0.5, -2, 0], ROT_R),
    "Left Leg": ([-1, -1, 0], [0.5, -2, 0], ROT_L),
}
HILT = (-41.6, 0.0)  # Unreal cm along the blade axis: pommel .. guard (Great_Sword ExtendedBounds)

# R6 body boxes: part -> (pivot in torso space or None for the torso, centre offset from the pivot, half size)
BOXES = {
    "Torso": (None, [0, 0, 0], [1, 1, 0.5]),
    "Head": ([0, 1, 0], [0, 0.5, 0], [0.62, 0.62, 0.62]),
    "Right Arm": ([1, 0.5, 0], [0.5, -0.5, 0], [0.5, 1, 0.5]),
    "Left Arm": ([-1, 0.5, 0], [-0.5, -0.5, 0], [0.5, 1, 0.5]),
    "Right Leg": ([1, -1, 0], [-0.5, -1, 0], [0.5, 1, 0.5]),
    "Left Leg": ([-1, -1, 0], [0.5, -1, 0], [0.5, 1, 0.5]),
}
# sword samples (studs from the grip along the blade, sideways along the flat, clearance radius):
# hilt -0.85..0 on the axis; blade 0.2..3.7 on the axis and both edges (blade 0.42 wide, 0.08 thick)
BLADE_SAMPLES = ([(-0.85 + 0.17 * k, 0.0, 0.08) for k in range(6)] +
                 [(0.2 + 0.125 * k, lat, 0.06) for k in range(29) for lat in (-0.18, 0.0, 0.18)])
# quick screen: centre line only, every 0.3 studs, radius wide enough to cover the edges
FAST_SAMPLES = [(-0.85 + 0.17 * k, 0.0, 0.08) for k in range(6)] + [(0.2 + 0.3 * k, 0.0, 0.25) for k in range(12)]
# hand-forward corrections tried (degrees of arm change); cost 1 per degree, same as turning the sword
PUSH_DEG = [0, 8, 16, 24, 32, 40]
# grip slides on the fist's bottom face (arm space x, z), cost in degree-equivalents
GOFFS = [(0.56 * math.cos(k * math.pi / 4), 0.56 * math.sin(k * math.pi / 4)) for k in range(8)]
GOFF_COST = 8
MAX_TURN = 40  # degrees of sword turn allowed for clearance (60 while two-handed: no grip slide then)
MAX_TURN_2H = 60
# head leans tried for head clashes: axes in torso space, degrees; cost 0.5 per degree
TILT_AXES = [[1, 0, 0], [-1, 0, 0], [0, 0, 1], [0, 0, -1], [0.7071, 0, 0.7071], [-0.7071, 0, 0.7071],
             [0.7071, 0, -0.7071], [-0.7071, 0, -0.7071]]
TILT_DEG = [10, 20, 30, 40, 50, 60]
# leg steps tried for leg clashes: torso-space axes (swing back, forward, out, in), degrees; cost 0.5 per degree
LEG_AXES = {"Right Leg": [[-1, 0, 0], [1, 0, 0], [0, 0, 1], [0, 0, -1]],
            "Left Leg": [[-1, 0, 0], [1, 0, 0], [0, 0, -1], [0, 0, 1]]}
LEG_DEG = [10, 20, 30, 40]
# body fit (torso space, studs): mannequin shoulders at x 0.371, y 0.138; R6 shoulder pivots at x 1, y 0.5
FIT_KY = 1.5 / 1.138
DROP_KEEP = 0.35
LIMB_MAX_STEP = 40.0  # degrees per 1/60 s a limb direction may turn  # share of a source crouch (pelvis drop) the R6 torso keeps
FIT_WX, FIT_DX = 0.371, 1.0 - 0.371
FIT_ZC, FIT_WZ, FIT_DZ = 0.1, 0.25, 0.25


class Retarget:
    def __init__(self, skel):
        self.sk = skel
        self.I = {b["name"]: i for i, b in enumerate(skel)}
        self.rest = pose(skel, {"bones": {}}, 0)
        hip_z = (self.rest[self.I["thigh_r"]][0][2] + self.rest[self.I["thigh_l"]][0][2]) / 2
        self.S = 2.0 / hip_z  # R6 hip pivots stand 2 studs above the ground
        self.pelvis_rest = self.pt(self.rest[self.I["pelvis"]][0])
        # the hand/foot axis that points forward in the rest pose: it gives each R6 limb its twist
        self.fwd_local = {b: qrot(qconj(self.rest[self.I[b]][1]), (0, 1, 0))
                          for b in ("hand_r", "hand_l", "foot_r", "foot_l")}

    def pt(self, u):
        r = mv(A, u)
        return [r[0] * self.S, r[1] * self.S - 3, r[2] * self.S]

    def frame(self, clip, f):
        P = pose(self.sk, clip, f)
        rp, rq = P[0][0], P[0][1]
        inv = qconj(rq)
        loc = []
        for (p, q, _s) in P:  # relative to the root bone: in place
            loc.append((qrot(inv, sub(p, rp)), qmul(inv, q)))
        yaw = math.degrees(math.atan2(qrot(rq, (0, 1, 0))[0], qrot(rq, (0, 1, 0))[1]))
        rm = mv(A, rp)
        return loc, [rm[0] * self.S, rm[1] * self.S, rm[2] * self.S, -yaw]

    def delta(self, loc, name):
        i = self.I[name]
        return qmul(loc[i][1], qconj(self.rest[i][1]))

    def P(self, loc, name):
        return self.pt(loc[self.I[name]][0])

    @staticmethod
    def palm(loc, I, side):
        h, m = loc[I["hand_" + side]][0], loc[I["middle_01_" + side]][0]
        return [(h[k] + m[k]) / 2 for k in range(3)]

    def fit(self, q, c, Rt):
        """Move a source hand point (HRP space) so it sits around the bulkier R6 torso the way it sat
        around the mannequin: lift to R6 shoulder height, push out by the extra half-width and depth."""
        l = mv(mT(Rt), sub(q, c))
        x, y, z = l
        if y > -1:
            y = -1 + (y + 1) * FIT_KY
        x = x + math.copysign(FIT_DX * smooth(abs(x), 0, FIT_WX), x)
        dz = z - FIT_ZC
        z = FIT_ZC + dz + math.copysign(FIT_DZ * smooth(abs(dz), 0, FIT_WZ), dz)
        return add(c, mv(Rt, [x, y, z]))

    def fk(self, clip, f):
        self._fps = clip.get("fps") or 60.0
        if getattr(self, "_fk_clip", None) is not clip:
            self._fk_clip, self._fk, self._pf, self._pr = clip, {}, {}, {}
        f = max(0, min(clip["keys"] - 1, f))
        if f not in self._fk:
            self._fk[f] = self.frame(clip, f)
        return self._fk[f]

    def front_s(self, clip, f, bone, half=3):
        """Hand/foot forward averaged over +-3 frames: fast wrist spins do not spin the R6 block limb."""
        acc = [0.0, 0.0, 0.0]
        for k in range(-half, half + 1):
            loc_k, _ = self.fk(clip, f + k)
            acc = add(acc, mul(self.front(loc_k, bone), 1.0 - abs(k) / (half + 1)))
        return unit(acc)

    def front(self, loc, bone):
        """Where the source hand/foot's rest-forward axis points now (HRP space): the R6 limb front."""
        return mv(A, qrot(loc[self.I[bone]][1], self.fwd_local[bone]))

    def aim(self, name, Rt, torso_c, target, bend=None, bend_sign=1.0, wlo=0.05, whi=0.25, f=None):
        """Rotation (torso space) of a straight R6 limb so its end points at target (HRP space).
        Twist: the limb front follows `bend` (a smoothed hand/foot forward, HRP space); where that is nearly
        parallel to the limb, the previous frame's front keeps the twist steady (no flips near straight up)."""
        piv, end0, _ = LIMBS[name]
        H = add(torso_c, mv(Rt, piv))
        d = mv(mT(Rt), sub(target, H))
        prevR = self._pr.get((name, f - 1)) if (f is not None and hasattr(self, "_pr")) else None
        if prevR is not None:  # carry last frame's limb rotation, turn it only by the change of direction
            Rp = mm(mT(Rt), prevR)
            pd = unit(mv(Rp, end0))
            lim = LIMB_MAX_STEP * (60.0 / getattr(self, "_fps", 60.0))
            ang = math.degrees(math.acos(max(-1.0, min(1.0, dot(pd, unit(d))))))
            if ang > lim:  # speed limit: no limb turns more than ~40 deg per 1/60 s (kills flips)
                d = mul(vslerp(pd, unit(d), lim / ang), norm(d))
            R = mm(swing(pd, d), Rp)
        else:
            R = swing(end0, d)
        dn = unit(d)
        want = [0.0, 0.0, 0.0]
        if bend is not None:
            e = mv(mT(Rt), bend)
            want = sub(e, mul(dn, dot(e, dn)))
        prev = self._pf.get((name, f - 1)) if (f is not None and hasattr(self, "_pf")) else None
        if prev is not None:
            pv = mv(mT(Rt), prev)
            pv = sub(pv, mul(dn, dot(pv, dn)))
            if norm(pv) > 1e-6:
                want = add(want, mul(unit(pv), 0.35))
        w = smooth(norm(want), wlo, whi)
        if w > 0:
            want = unit(mul(want, bend_sign))
            front = mv(R, [0, 0, -1])
            front = unit(sub(front, mul(dn, dot(front, dn))))
            ang = math.atan2(dot(cross(front, want), dn), dot(front, want))
            R = mm(axis_angle(dn, ang * w), R)
        if prevR is not None:  # the same speed limit on the whole limb rotation (direction + twist)
            Rp = mm(mT(Rt), prevR)
            lim2 = (LIMB_MAX_STEP + 10.0) * (60.0 / getattr(self, "_fps", 60.0))
            tot = mangle(Rp, R)
            if tot > lim2:
                R = qmat(qslerp(m2q(Rp), m2q(R), lim2 / tot))
        if f is not None:
            if not hasattr(self, "_pf"):
                self._pf = {}
            self._pf[(name, f)] = mv(Rt, mv(R, [0, 0, -1]))
            if not hasattr(self, "_pr"):
                self._pr = {}
            self._pr[(name, f)] = mm(Rt, R)
        return R, H

    def solve(self, clip, f, fix=None, push=0.0, w_over=None, goff=None, tilt=None, legmove=None):
        I = self.I
        loc, root = self.fk(clip, f)
        # torso
        Dt = qslerp(self.delta(loc, "pelvis"), self.delta(loc, "spine_03"), 0.6)
        Rt = rb_rot(Dt)
        dh = sub(self.P(loc, "pelvis"), self.pelvis_rest)
        lift = 0.0
        if dh[1] < 0:  # R6 legs cannot bend: keep only part of a crouch, lift the arms' targets by the rest
            lift = -dh[1] * (1 - DROP_KEEP)
            dh = [dh[0], dh[1] * DROP_KEEP, dh[2]]
        hip = add([0, -1, 0], dh)
        self.lift = lift
        c = add(hip, mv(Rt, [0, 1, 0]))
        out = {"Torso": (c, Rt)}
        # head
        Rh = mm(mT(Rt), rb_rot(self.delta(loc, "head")))
        if tilt:  # body-clearance correction: lean the head away from the blade (torso-space axis, angle)
            Rh = mm(axis_angle(*tilt), Rh)
        out["Head"] = ([0, 0, 0], Rh)
        # sword frame (HRP space): blade = weapon_r +Y, flat = +X, thickness = +Z (mirrored to stay right-handed)
        wq = loc[I["weapon_r"]][1]
        Ws = cols(mv(A, qrot(wq, (1, 0, 0))), mv(A, qrot(wq, (0, 1, 0))), mul(mv(A, qrot(wq, (0, 0, 1))), -1))
        Ws_src = Ws
        if fix is not None:  # body-clearance correction: rotate the sword about the grip
            Ws = mm(fix, Ws)
        # arms. Right: its end is the grip; aimed along the Unreal shoulder->grip direction.
        L = norm(LIMBS["Right Arm"][1])
        SR = add(c, mv(Rt, LIMBS["Right Arm"][0]))
        SL = add(c, mv(Rt, LIMBS["Left Arm"][0]))
        grip_ue = loc[I["weapon_r"]][0]
        d_r = unit(sub(self.fit(add(self.pt(grip_ue), [0, lift, 0]), c, Rt), SR))
        if push:  # body-clearance correction: bring the sword hand forward, away from the body
            d_r = unit(add(d_r, mul(mv(Rt, [0, 0, -1]), push)))
        E_r = add(SR, mul(d_r, L))
        # Left: free aim along the Unreal shoulder->palm direction ...
        pl = self.palm(loc, I, "l")
        E_l = add(SL, mul(unit(sub(self.fit(add(self.pt(pl), [0, lift, 0]), c, Rt), SL)), L))
        # ... unless the Unreal left palm is on the hilt: then solve both arms together so both
        # fixed-length R6 arms end on the hilt line (sword angle kept exactly; right hand may shift).
        y_ue = qrot(wq, (0, 1, 0))
        v = sub(pl, grip_ue)
        t_ue = dot(v, y_ue)
        off = norm(sub(v, mul(y_ue, t_ue)))
        w = (1 - smooth(off, 16, 26)) * (1 - smooth(t_ue, 8, 20)) * smooth(t_ue, HILT[0] - 20, HILT[0] - 8)
        self.w_raw = w
        if w_over is not None:  # grip weight eased over neighbouring frames
            w = w_over
        err = None
        E_l_free, t_sel = E_l, 0.0
        b = [Ws[0][1], Ws[1][1], Ws[2][1]]
        if w > 0.001:
            t_want = max(HILT[0], min(HILT[1], t_ue)) * self.S
            lo, hi = HILT[0] * self.S, HILT[1] * self.S + 0.15
            best = None
            for k in range(61):
                t = lo + (hi - lo) * k / 60
                C2 = sub(SL, mul(b, t))  # the right hand must sit on both spheres (SR, L) and (C2, L)
                d = norm(sub(C2, SR))
                n = unit(sub(C2, SR))
                M = mul(add(SR, C2), 0.5)
                rho = math.sqrt(max(L * L - (d / 2) ** 2, 0.0))
                q = sub(E_r, M)
                q = sub(q, mul(n, dot(q, n)))
                if norm(q) < 1e-6:
                    q = cross(n, [0, 1, 0]) if abs(n[1]) < 0.9 else cross(n, [1, 0, 0])
                X = add(M, mul(unit(q), rho))
                miss = abs(norm(sub(add(X, mul(b, t)), SL)) - L)
                cost = norm(sub(X, E_r)) + 0.3 * abs(t - t_want) + 10 * miss
                tprev = getattr(self, "_tp", {}).get(f - 1)
                if tprev is not None:  # stay near last frame's hilt point: never flip between two fits
                    cost += 0.3 * abs(t - tprev)
                if best is None or cost < best[0]:
                    best = (cost, t, X, miss)
            _, t, X, err = best
            t_sel = t
            if not hasattr(self, "_tp") or getattr(self, "_tp_clip", None) is not clip:
                self._tp, self._tp_clip = {}, clip
            self._tp[f] = t
            E_r = add(E_r, mul(sub(X, E_r), w))
            E_l = add(SL, mul(vslerp(unit(sub(E_l, SL)), unit(sub(add(E_r, mul(b, t)), SL)), w), L))
        Rr, Hr = self.aim("Right Arm", Rt, c, E_r, self.front_s(clip, f, "hand_r"), f=f)
        out["Right Arm"] = ([0, 0, 0], Rr)
        arm_w = mm(Rt, Rr)
        g = add(Hr, mv(Rt, mv(Rr, LIMBS["Right Arm"][1])))  # R6 grip point (HRP space)
        go = [goff[0], 0.0, goff[1]] if goff else [0.0, 0.0, 0.0]
        if goff:  # grip slid to the side of the fist so the blade lies alongside the arm
            g = add(g, mv(arm_w, go))
            if w > 0.001:  # keep the left hand on the shifted hilt
                hilt = add(g, mul(b, t_sel))
                E_l = add(SL, mul(vslerp(unit(sub(E_l_free, SL)), unit(sub(hilt, SL)), w), L))
        out["Handle"] = (go, mm(mT(arm_w), Ws))
        Rl, _ = self.aim("Left Arm", Rt, c, E_l, self.front_s(clip, f, "hand_l"), f=f)
        out["Left Arm"] = ([0, 0, 0], Rl)
        src = {
            "Right Arm": unit(sub(self.fit(add(self.pt(grip_ue), [0, lift, 0]), c, Rt), SR)),
            "Left Arm": unit(sub(self.fit(add(self.pt(pl), [0, lift, 0]), c, Rt), SL)),
        }
        if err is not None:  # measured after solving: left hand end vs the hilt line
            hl = add(SL, mv(Rt, mv(Rl, LIMBS["Left Arm"][1])))
            rel = sub(hl, g)
            along = dot(rel, b)
            err = norm(sub(rel, mul(b, along))) + max(0, lo - along) + max(0, along - hi)
        # legs
        for side, nm in (("r", "Right Leg"), ("l", "Left Leg")):
            ank = loc[I["foot_" + side]][0]
            sole = self.pt([ank[0], ank[1], ank[2] - 13.5])
            H = add(c, mv(Rt, LIMBS[nm][0]))
            L = norm(LIMBS[nm][1])
            h = H[1] + 3
            plant = 1 - smooth(ank[2], 16, 30)
            tgt = sole
            if plant > 0 and h < L:
                hz = [sole[0] - H[0], 0, sole[2] - H[2]]
                knee = sub(self.P(loc, "calf_" + side), H)
                u = add(hz, [knee[0], 0, knee[2]])
                if getattr(self, "_pu_clip", None) is not clip:
                    self._pu_clip, self._pu = clip, {}
                pu = self._pu.get((side, f - 1))
                if pu:  # inertia: the splay direction turns, never snaps
                    u = add(u, mul(pu, 0.6))
                u = unit(u) if norm(u) > 0.05 else (pu or [0, 0, -1])
                self._pu[(side, f)] = u
                r = math.sqrt(max(L * L - h * h, 0))
                G = [H[0] + u[0] * r, -3, H[2] + u[2] * r]
                ds, dg = sub(sole, H), sub(G, H)  # blend directions on an arc, lengths linearly
                tgt = add(H, mul(vslerp(unit(ds), unit(dg), plant), norm(ds) * (1 - plant) + norm(dg) * plant))
            Rg, _ = self.aim(nm, Rt, c, tgt, self.front_s(clip, f, "foot_" + side), f=f)
            if legmove and legmove[0] == nm:  # body-clearance correction: step this leg out of the blade's path
                Rg = mm(axis_angle(legmove[1], legmove[2]), Rg)
            out[nm] = ([0, 0, 0], Rg)
            src[nm] = unit(sub(sole, H))
        self.last = {"c": c, "Rt": Rt, "out": out, "g": g, "Ws": Ws, "Ws_src": Ws_src, "w": w, "src": src,
                     "t_sel": t_sel, "hl": add(SL, mv(Rt, mv(Rl, LIMBS["Left Arm"][1])))}
        return out, root, (w, err)

    # ------------------------------------------------------------ blade vs body
    def boxes(self, last):
        c, Rt, out = last["c"], last["Rt"], last["out"]
        res = []
        for name, (piv, off, half) in BOXES.items():
            if piv is None:
                res.append((name, c, Rt, half))
                continue
            R = mm(Rt, out[name][1])
            H = add(c, mv(Rt, piv))
            res.append((name, add(H, mv(R, off)), R, half))
        return res

    def penetration(self, last, Ws=None, boxes=None, fast=False):
        """Deepest blade/hilt penetration into the R6 body (studs) for this frame, and the part."""
        Ws = Ws or last["Ws"]
        boxes = boxes or self.boxes(last)
        g, w = last["g"], last["w"]
        b = [Ws[0][1], Ws[1][1], Ws[2][1]]
        x = [Ws[0][0], Ws[1][0], Ws[2][0]]
        a0 = add(g, mul(b, -0.85))
        worst, part = 0.0, None
        for name, C, R, half in boxes:
            rel = sub(C, a0)  # skip a box the whole sword segment stays clear of
            ts = max(0.0, min(4.55, dot(rel, b)))
            if norm(sub(rel, mul(b, ts))) > norm(half) + 0.35:
                continue
            RT = mT(R)
            arm = name in ("Right Arm", "Left Arm")
            for t, lat, rad in (FAST_SAMPLES if fast else BLADE_SAMPLES):
                if name == "Right Arm" and t < 0.6:
                    continue
                if name == "Left Arm" and "hl" in last:
                    pp = add(g, add(mul(b, t), mul(x, lat)))
                    if norm(sub(pp, last["hl"])) < 0.85:
                        continue
                p = add(g, add(mul(b, t), mul(x, lat)))
                q = mv(RT, sub(p, C))
                d0, d1, d2 = abs(q[0]) - half[0], abs(q[1]) - half[1], abs(q[2]) - half[2]
                if d0 > rad or d1 > rad or d2 > rad:
                    continue
                o = math.sqrt(max(d0, 0) ** 2 + max(d1, 0) ** 2 + max(d2, 0) ** 2)
                sd = o + min(max(d0, d1, d2), 0)
                pen = rad - sd
                if pen > worst:
                    worst, part = pen, name
        return worst, part

    def find_fix(self, last, prev_axis=None, max_deg=120):
        """Smallest rotation of the sword about the grip that clears the body: (axis, angle) or None."""
        boxes = self.boxes(last)
        Ws = last["Ws"]
        b = [Ws[0][1], Ws[1][1], Ws[2][1]]
        u = unit(cross(b, [0, 1, 0])) if abs(b[1]) < 0.95 else unit(cross(b, [1, 0, 0]))
        v = cross(b, u)
        best = None
        for deg in range(3, int(max_deg) + 1, 3):
            ang = math.radians(deg)
            cands = []
            for k in range(16):
                a = 2 * math.pi * k / 16
                axis = add(mul(u, math.cos(a)), mul(v, math.sin(a)))
                C = axis_angle(axis, ang)
                W2 = mm(C, Ws)
                if self.penetration(last, W2, boxes, fast=True)[0] > 0.0:
                    continue
                pen, _ = self.penetration(last, W2, boxes)
                if pen <= 0.0:
                    pref = -dot(axis, prev_axis) if prev_axis else 0.0
                    cands.append((pref, axis))
            if cands:
                cands.sort(key=lambda c: c[0])
                best = (cands[0][1], ang)
                break
        return best

    def _bend(self, loc, side):
        sh, el, wr = self.P(loc, "upperarm_" + side), self.P(loc, "lowerarm_" + side), self.P(loc, "hand_" + side)
        line = sub(wr, sh)
        ln = unit(line)
        e = sub(el, sh)
        return sub(e, mul(ln, dot(e, ln)))


def motor(name, pos, R):
    """Joint rotation/offset (Part0 space) -> Motor6D Transform as [x,y,z, qx,qy,qz,qw]."""
    if name == "Handle":
        T, p = R, pos
    else:
        C = ROT_ROOT if name in ("Torso", "Head") else (ROT_R if name.startswith("Right") else ROT_L)
        T = mm(mm(mT(C), R), C)
        p = mv(mT(C), pos)
    q = m2q(T)
    return [round(v, 4) for v in p] + [round(v, 5) for v in q]


JOINTS = ["Torso", "Head", "Right Arm", "Left Arm", "Right Leg", "Left Leg", "Handle"]


def qang(a, b):
    d = abs(sum(a[i] * b[i] for i in range(4)))
    return math.degrees(2 * math.acos(min(1.0, d)))


def thin(frames, tol=0.5):
    """Douglas-Peucker on slerp error over all joints (degrees; 0.01 stud = 0.5 deg)."""
    keep = {0, len(frames) - 1}

    def err(i, k, j):
        t = (k - i) / (j - i)
        worst = 0
        for jn in JOINTS:
            a, b, c = frames[i][jn], frames[k][jn], frames[j][jn]
            worst = max(worst, qang(qslerp(a[3:], c[3:], t), b[3:]))
            pi = [a[n] + (c[n] - a[n]) * t for n in range(3)]
            worst = max(worst, norm(sub(pi, b[:3])) * 50)
        return worst

    stack = [(0, len(frames) - 1)]
    while stack:
        i, j = stack.pop()
        if j - i < 2:
            continue
        best, at = 0, None
        for k in range(i + 1, j):
            e = err(i, k, j)
            if e > best:
                best, at = e, k
        if best > tol:
            keep.add(at)
            stack += [(i, at), (at, j)]
    return sorted(keep)


PEN_TOL = 0.02   # studs of blade inside the body that count as a clash
RAMP = 6         # frames over which a sword correction eases in and out


def mangle(Ra, Rb):
    """Angle in degrees between two rotation matrices."""
    t = (sum(Ra[i][k] * Rb[i][k] for i in range(3) for k in range(3)) - 1) / 2
    return math.degrees(math.acos(max(-1.0, min(1.0, t))))


def vangle(a, b):
    return math.degrees(math.acos(max(-1.0, min(1.0, dot(unit(a), unit(b))))))


def _qavg(qs, ws, ref):
    acc = [0.0, 0.0, 0.0, 0.0]
    for q, w in zip(qs, ws):
        sgn = 1.0 if sum(q[i] * ref[i] for i in range(4)) >= 0 else -1.0
        for i in range(4):
            acc[i] += q[i] * w * sgn
    n = math.sqrt(sum(v * v for v in acc)) or 1.0
    return [round(v / n, 5) for v in acc]


def smooth_leg_pops(frames, srcs, step, joints=("Right Leg", "Left Leg"), half=3, rounds=3):
    """Where a straight R6 leg turns much faster than the source leg, blur its rotation over +-3 frames."""
    n = len(frames)
    kern = [math.exp(-(k / 1.6) ** 2) for k in range(-half, half + 1)]
    for jn in joints:
        for _ in range(rounds):
            pops = [f for f in range(1, n)
                    if qang(frames[f - 1][jn][3:], frames[f][jn][3:]) - vangle(srcs[f - 1][jn], srcs[f][jn]) > 25 * step
                    and qang(frames[f - 1][jn][3:], frames[f][jn][3:]) > 20 * step]
            if not pops:
                break
            zone = sorted({g for f in pops for g in range(max(0, f - half - 1), min(n, f + half + 1))})
            new = {}
            for f in zone:
                qs, ws = [], []
                for k in range(-half, half + 1):
                    j = f + k
                    if 0 <= j < n:
                        qs.append(frames[j][jn][3:])
                        ws.append(kern[k + half])
                new[f] = _qavg(qs, ws, frames[f][jn][3:])
            for f, q in new.items():
                frames[f][jn] = frames[f][jn][:3] + q


def retarget_clip(rt, clip):
    n = clip["keys"]
    fps = clip["fps"]
    # pass 1: raw retarget, find the clashes and the smallest clearing rotation per frame
    raw = []
    w_raw = []
    prev_axis = None
    for f in range(n):
        rt.solve(clip, f)
        w_raw.append(rt.w_raw)
        pen, part = rt.penetration(rt.last)
        best = (0.0, 0.0, None, None)  # (cost deg, push, fix, grip slide)
        if pen > PEN_TOL:
            best = None
            tried = []
            for pdeg in PUSH_DEG:
                push = math.tan(math.radians(pdeg))
                for go in ([None] + GOFFS if rt.w_raw < 0.2 else [None]):  # no slide while two-handed
                    base = pdeg + (GOFF_COST if go else 0)
                    if best is not None and base >= best[0]:
                        continue
                    rt.solve(clip, f, None, push, None, go)
                    pp = rt.penetration(rt.last)[0]
                    if pp <= PEN_TOL:
                        best = (base, push, None, go)
                    else:
                        tried.append((pp, base, push, go))
            if (best is None or best[0] > 12) and part in LEG_AXES:
                done = False
                for ldeg in LEG_DEG:
                    if best is not None and ldeg * 0.5 >= best[0]:
                        break
                    for ax in LEG_AXES[part]:
                        lm = (part, ax, math.radians(ldeg))
                        rt.solve(clip, f, None, 0.0, None, None, None, lm)
                        if rt.penetration(rt.last)[0] <= PEN_TOL:
                            best = (ldeg * 0.5, 0.0, None, None, None, lm)
                            done = True
                            break
                    if done:
                        break
            if (best is None or best[0] > 12) and part == "Head":
                for tdeg in TILT_DEG:
                    if best is not None and tdeg * 0.5 >= best[0]:
                        break
                    for ax in TILT_AXES:
                        tl = (ax, math.radians(tdeg))
                        rt.solve(clip, f, None, 0.0, None, None, tl)
                        if rt.penetration(rt.last)[0] <= PEN_TOL:
                            best = (tdeg * 0.5, 0.0, None, None, tl)
                            break
                    if best is not None and len(best) == 5:
                        break
            if best is None or best[0] > 12:
                tried.sort(key=lambda x: x[0])  # sword turn on top of the three least-clashing set-ups
                two = rt.w_raw >= 0.2
                for pp, base, push, go in tried[:3]:
                    cap = min((best[0] - base - 3) if best else 999, MAX_TURN_2H if two else MAX_TURN)
                    if cap < 3:
                        continue
                    rt.solve(clip, f, None, push, None, go)
                    fx = rt.find_fix(rt.last, prev_axis, cap)
                    if fx:
                        cost = base + math.degrees(fx[1])
                        if best is None or cost < best[0]:
                            best = (cost, push, fx, go)
            if best is None:
                best = (0.0, 0.0, None, None)
            if best[2]:
                prev_axis = best[2][0]
        raw.append((pen, part, best[2], best[1], best[3], best[4] if len(best) > 4 else None,
                    best[5] if len(best) > 5 else None))
    # ease every correction in and out: envelope of nearby corrections, axis from the strongest
    fixes = [None] * n
    pushes = [0.0] * n
    goffs = [None] * n
    tilts = [None] * n
    legmoves = [None] * n
    GR = 8  # grab/release eased over 8 frames
    w_s = [max(w_raw[j] * (1 - abs(j - f) / (GR + 1)) for j in range(max(0, f - GR), min(n, f + GR + 1)))
           for f in range(n)]
    for f in range(n):
        best = None
        for k in range(-RAMP, RAMP + 1):
            j = f + k
            if not 0 <= j < n:
                continue
            ramp = 1 - abs(k) / (RAMP + 1)
            pushes[f] = max(pushes[f], raw[j][3] * ramp)
            if raw[j][6] and (legmoves[f] is None or raw[j][6][2] * ramp > legmoves[f][2]):
                legmoves[f] = (raw[j][6][0], raw[j][6][1], raw[j][6][2] * ramp)
            if raw[j][5] and (tilts[f] is None or raw[j][5][1] * ramp > tilts[f][1]):
                tilts[f] = (raw[j][5][0], raw[j][5][1] * ramp)
            if raw[j][4]:
                gx, gz = raw[j][4][0] * ramp, raw[j][4][1] * ramp
                if goffs[f] is None or gx * gx + gz * gz > goffs[f][0] ** 2 + goffs[f][1] ** 2:
                    goffs[f] = (gx, gz)
            if raw[j][2]:
                axis, ang = raw[j][2]
                a = ang * ramp
                if best is None or a > best[1]:
                    best = (axis, a)
        if best:
            fixes[f] = best
    # pass 2 (+ up to 2 repair rounds for frames still clashing)
    for _round in range(3):
        bad = 0
        results = []
        for f in range(n):
            F = axis_angle(*fixes[f]) if fixes[f] else None
            go = (goffs[f][0] * (1 - w_s[f]), goffs[f][1] * (1 - w_s[f])) if goffs[f] else None
            out, root, (w, err) = rt.solve(clip, f, F, pushes[f], w_s[f], go, tilts[f], legmoves[f])
            pen, part = rt.penetration(rt.last)
            results.append((out, root, w, err, pen, part, rt.last))
            if pen > PEN_TOL and part in LEG_AXES and not legmoves[f]:
                stepped = False
                for ldeg in LEG_DEG:
                    for ax in LEG_AXES[part]:
                        lm = (part, ax, math.radians(ldeg))
                        rt.solve(clip, f, F, pushes[f], w_s[f], go, tilts[f], lm)
                        if rt.penetration(rt.last)[1] != part:  # this leg is clear now
                            legmoves[f] = lm
                            stepped = True
                            break
                    if stepped:
                        break
                if stepped:
                    bad += 1
                    continue
            if pen > PEN_TOL:
                more = rt.find_fix(rt.last, None, 45 if w_s[f] >= 0.2 else 30)
                if more:
                    Fm = axis_angle(*more)
                    comb = mm(Fm, F) if F else Fm
                    q = m2q(comb)
                    ang = 2 * math.acos(max(-1.0, min(1.0, q[3])))
                    s = math.sqrt(max(1e-12, 1 - q[3] * q[3]))
                    fixes[f] = ([q[0] / s, q[1] / s, q[2] / s], ang) if ang > 1e-6 else None
                    bad += 1
        if bad == 0:
            break
    # validation of every frame + output
    frames, roots, grips = [], [], []
    stats = {"clashFramesBefore": sum(1 for r in raw if r[0] > PEN_TOL),
             "worstPenBefore": round(max((r[0] for r in raw), default=0), 3),
             "clashFramesAfter": 0, "worstPenAfter": 0.0, "fixedFrames": 0, "maxFixDeg": 0.0,
             "pops": 0, "worstPopDeg": 0.0, "feetBelow": 0}
    srcs = []
    step = 60.0 / fps  # thresholds are per 60 fps frame
    for f, (out, root, w, err, pen, part, last) in enumerate(results):
        frames.append({jn: motor(jn, *out[jn]) for jn in JOINTS})
        roots.append([round(f / fps, 4)] + [round(v, 3) for v in root])
        if w > 0.5:
            grips.append(err or 0.0)
        if w >= 0.99 and err is not None:
            stats["heldMaxErr"] = max(stats.get("heldMaxErr", 0.0), round(err, 3))
        if pen > PEN_TOL:
            stats["clashFramesAfter"] += 1
        stats["worstPenAfter"] = max(stats["worstPenAfter"], round(pen, 3))
        if goffs[f]:
            stats["slidFrames"] = stats.get("slidFrames", 0) + 1
        if fixes[f] or pushes[f] > 0:
            stats["fixedFrames"] += 1
            stats["maxPushDeg"] = max(stats.get("maxPushDeg", 0.0), round(math.degrees(math.atan(pushes[f])), 1))
        if fixes[f]:
            stats["maxFixDeg"] = max(stats["maxFixDeg"], round(math.degrees(fixes[f][1]), 1))
        Rt = last["Rt"]
        world = {nm: mm(Rt, out[nm][1]) for nm in ("Right Arm", "Left Arm", "Right Leg", "Left Leg")}
        srcs.append({nm: mv(mT(Rt), d) for nm, d in last["src"].items()})
        for nm in ("Right Leg", "Left Leg"):
            piv, end0, _ = LIMBS[nm]
            foot = add(add(last["c"], mv(Rt, piv)), mv(world[nm], end0))
            if foot[1] < -3.25:
                stats["feetBelow"] += 1
                break
    smooth_leg_pops(frames, srcs, step)
    for f in range(1, len(frames)):
        for nm in ("Right Arm", "Left Arm", "Right Leg", "Left Leg"):
            r6 = qang(frames[f - 1][nm][3:], frames[f][nm][3:])
            sdeg = vangle(srcs[f - 1][nm], srcs[f][nm])
            if r6 - sdeg > 25 * step and r6 > 20 * step:
                stats["pops"] += 1
                stats["worstPopDeg"] = max(stats["worstPopDeg"], round(r6 - sdeg, 1))
                stats.setdefault("popJoints", {})
                stats["popJoints"][nm] = stats["popJoints"].get(nm, 0) + 1
    kept = thin(frames)
    return {
        "name": clip.get("name"), "fps": fps, "length": clip.get("length"),
        "keys": [[round(i / fps, 4), frames[i]] for i in kept],
        "rootMotion": roots,
        "grip": {"twoHandFrames": len(grips), "meanErr": round(sum(grips) / len(grips), 3) if grips else 0,
                 "maxErr": round(max(grips), 3) if grips else 0},
        "check": stats,
        "frames": n, "keptKeys": len(kept),
    }


_RT = None


def _work(args):
    global _RT
    export_dir, out_dir, rel = args
    if _RT is None:
        _RT = Retarget(json.load(open(os.path.join(export_dir, "skeleton.json")))["bones"])
    clip = json.load(open(os.path.join(export_dir, "clips", rel)))
    res = retarget_clip(_RT, clip)
    dst = os.path.join(out_dir, rel[:-5] + ".r6.json")
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    with open(dst, "w") as fh:
        json.dump(res, fh, separators=(",", ":"))
    return {"clip": rel[:-5], "frames": res["frames"], "keys": res["keptKeys"], **res["grip"], **res["check"]}


def main(export_dir, out_dir, only=None):
    import multiprocessing as mp
    skel = json.load(open(os.path.join(export_dir, "skeleton.json")))["bones"]
    S = Retarget(skel).S
    root = os.path.join(export_dir, "clips")
    todo = only or [os.path.relpath(os.path.join(d, f), root).replace("\\", "/")
                    for d, _, fs in os.walk(root) for f in fs if f.endswith(".json")]
    jobs = [(export_dir, out_dir, rel) for rel in sorted(todo)]
    with mp.Pool(max(1, (os.cpu_count() or 2) - 1)) as pool:
        summary = sorted(pool.map(_work, jobs, chunksize=1), key=lambda x: x["clip"])
    for x in summary:
        print(f'{x["clip"]}: {x["frames"]} fr -> {x["keys"]} keys | clash {x["clashFramesBefore"]} -> {x["clashFramesAfter"]} '
              f'(push max {x.get("maxPushDeg", 0)}, turn max {x["maxFixDeg"]} deg) slid {x.get("slidFrames", 0)} | grip {x["twoHandFrames"]} fr max {x["maxErr"]} | pops {x["pops"]} | feet {x["feetBelow"]}')
    os.makedirs(out_dir, exist_ok=True)
    with open(os.path.join(out_dir, "index.json"), "w") as fh:
        json.dump({"scale_studs_per_cm": S, "clips": summary}, fh, indent=1)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3:] or None)
