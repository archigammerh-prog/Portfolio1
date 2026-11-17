"""Last-resort clearance for clash runs a single eased turn can't fix (a long blade wrapped round the body).

  python -I polish_clay_track.py <clip.r6.json> [<clip.r6.json> ...]

Per 60 Hz frame of each remaining run (plus EASE frames either side), choose the sword turn (Handle space, 98 axes x up to
165 deg) that clears the body and stays closest to the previous frame's turn (cost = angle + 1.5 x change), so the
fix is a smooth path rather than per-frame jitter. The turn path is then smoothed (3-tap quaternion average, twice),
eased to zero at both ends, re-checked, and every frame of the region is written as a key.
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import clay_samples  # noqa: E402,F401
import r6_polish as RP  # noqa: E402

TOL = 0.015
JOINT = os.environ.get("TRACK_JOINT", "Handle")   # "Right Arm": move the sword arm when the hand itself is in the body
MAXD = int(os.environ.get("TRACK_MAX_DEG", "165"))
EASE = 4
AXES = []
for x in (-2, -1, 0, 1, 2):
    for y in (-2, -1, 0, 1, 2):
        for z in (-2, -1, 0, 1, 2):
            if (x, y, z) != (0, 0, 0) and math.gcd(math.gcd(abs(x), abs(y)), abs(z)) == 1:
                n = math.sqrt(x * x + y * y + z * z)
                AXES.append([x / n, y / n, z / n])
CANDS = [[0.0, 0.0, 0.0, 1.0]] + [RP.axis_angle_q(a, math.radians(d)) for d in range(6, MAXD + 1, 6) for a in AXES]


def qdot(a, b):
    return abs(sum(x * y for x, y in zip(a, b)))


def qang(a, b):
    return 2 * math.degrees(math.acos(min(1.0, qdot(a, b))))


def qnorm(q):
    n = math.sqrt(sum(x * x for x in q))
    return [x / n for x in q]


def qslerp(a, b, t):
    if sum(x * y for x, y in zip(a, b)) < 0:
        b = [-x for x in b]
    return qnorm([a[i] + (b[i] - a[i]) * t for i in range(4)])


def turned(frame, q):
    f = dict(frame)
    h = f[JOINT]
    f[JOINT] = h[:3] + RP.qmul(h[3:], q)
    return f


def pen_q(frame, q):
    return RP.V.penetration(RP.P.solve_parts(RP.tr_of(turned(frame, q))))[0]


def solve(path):
    clip = json.load(open(path))
    L = clip["keys"][-1][0]
    n = max(2, int(round(L * 60)) + 1)
    times = [L * i / (n - 1) for i in range(n)]
    frames = [RP.interp_frame(clip, t) for t in times]
    bad = [i for i, fr in enumerate(frames) if pen_q(fr, CANDS[0]) > TOL]
    if not bad:
        return 0, 0
    runs, cur = [], [bad[0]]
    for i in bad[1:]:
        if i - cur[-1] <= 6:
            cur.append(i)
        else:
            runs.append(cur); cur = [i]
    runs.append(cur)
    qs = {}
    for run in runs:
        prev = CANDS[0]
        path_q = {}
        for i in range(run[0], run[-1] + 1):
            best, bc = None, 1e9
            for q in CANDS:
                cost = qang(CANDS[0], q) + 1.5 * qang(prev, q)
                if cost >= bc:
                    continue
                if pen_q(frames[i], q) <= TOL:
                    best, bc = q, cost
            path_q[i] = best or prev
            prev = path_q[i]
        idx = sorted(path_q)
        for _ in range(2):   # smooth the turn path
            sm = {}
            for k, i in enumerate(idx):
                a = path_q[idx[max(0, k - 1)]]; b = path_q[i]; c = path_q[idx[min(len(idx) - 1, k + 1)]]
                sm[i] = qslerp(qslerp(a, c, 0.5), b, 0.5)
            path_q = sm
        for i in idx:
            qs[i] = path_q[i]
        for d in range(1, EASE + 1):   # ease in and out to no turn
            k = 1 - d / (EASE + 1); k = k * k * (3 - 2 * k)
            if run[0] - d >= 0 and run[0] - d not in qs:
                qs[run[0] - d] = qslerp(CANDS[0], path_q[run[0]], k)
            if run[-1] + d < n and run[-1] + d not in qs:
                qs[run[-1] + d] = qslerp(CANDS[0], path_q[run[-1]], k)
    touched = sorted(qs)
    tset = set(touched)
    keys = [k for k in clip["keys"] if not (times[touched[0]] - 1e-4 <= k[0] <= times[touched[-1]] + 1e-4)]
    for i in touched:
        keys.append([round(times[i], 4), {j: [round(v, 5) for v in val] for j, val in turned(frames[i], qs[i]).items()}])
    keys.sort(key=lambda k: k[0])
    clip["keys"] = keys
    json.dump(clip, open(path, "w"), separators=(",", ":"))
    left = sum(1 for i in range(n) if pen_q(RP.interp_frame(clip, times[i]), CANDS[0]) > 0.02)
    return len(bad), left


if __name__ == "__main__":
    for p in sys.argv[1:]:
        print(os.path.basename(p), solve(p), flush=True)
