"""Head-avoidance pass for a big sword resting by the head: turn/tilt the HEAD (not the sword) out of the blade.

  python -I polish_head.py <dir with .r6.json> [workers]

Keeps the sword hold exactly as authored. For each run of 60 Hz frames where the blade is inside the head, find the
smallest head turn (26 axes in head space, 3..MAX deg) that clears the head on the whole eased region (EASE frames
each side), write the region back as keys. Repeats up to 6 rounds per clip. Uses the real claymore (clay_samples).
Other parts (torso, limbs) are left to polish_clay.py, which turns the sword.
"""
import json
import math
import os
import sys
from multiprocessing import Pool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import clay_samples  # noqa: E402,F401
import r6_polish as RP  # noqa: E402
import r6_preview as P  # noqa: E402
import r6_verify as V  # noqa: E402

TOL = 0.02
EASE = 6
MAX_DEG = int(os.environ.get("HEAD_MAX_DEG", "40"))
PART = os.environ.get("POLISH_PART", "Head")   # also "Left Leg", "Right Leg", "Left Arm": move that limb out of the blade
AXES = []
for x in (-1, 0, 1):
    for y in (-1, 0, 1):
        for z in (-1, 0, 1):
            if (x, y, z) != (0, 0, 0):
                n = math.sqrt(x * x + y * y + z * z)
                AXES.append([x / n, y / n, z / n])
HEAD_ONLY = dict(V.BOX) if PART == "Right Arm" else {PART: V.BOX[PART]}   # the sword arm moves the blade: check the whole body


def head_pen(frame, turn=None):
    f = dict(frame)
    if turn:
        ax, ang = turn
        h = f[PART]
        f[PART] = h[:3] + RP.qmul(h[3:], RP.axis_angle_q(ax, ang))
    parts = P.solve_parts(RP.tr_of(f))
    saved = V.BOX
    V.BOX = HEAD_ONLY
    try:
        return V.penetration(parts)[0]
    finally:
        V.BOX = saved


def polish_once(clip):
    L = clip["keys"][-1][0]
    n = max(2, int(round(L * 60)) + 1)
    times = [L * i / (n - 1) for i in range(n)]
    frames = [RP.interp_frame(clip, t) for t in times]
    pens = [head_pen(fr) for fr in frames]
    bad = [i for i, p in enumerate(pens) if p > TOL]
    if not bad:
        return 0, 0
    runs, cur = [], [bad[0]]
    for i in bad[1:]:
        if i - cur[-1] <= 4:
            cur.append(i)
        else:
            runs.append(cur); cur = [i]
    runs.append(cur)
    changed, fixed = {}, 0
    for run in runs:
        region = list(range(max(0, run[0] - EASE), min(n, run[-1] + EASE + 1)))
        worst = max(run, key=lambda i: pens[i])
        order = [worst] + [i for i in region if i != worst]

        def ramp(i):
            if run[0] <= i <= run[-1]:
                return 1.0
            dist = run[0] - i if i < run[0] else i - run[-1]
            k = 1.0 - dist / (EASE + 1)
            return k * k * (3 - 2 * k)

        best = None
        for deg in range(3, MAX_DEG + 1, 3):
            for ax in AXES:
                if all(head_pen(frames[i], (ax, math.radians(deg) * ramp(i))) <= TOL for i in order):
                    best = (ax, math.radians(deg))
                    break
            if best:
                break
        if not best:
            continue
        ax, ang = best
        for i in region:
            k = ramp(i)
            changed[i] = k
            h = frames[i][PART]
            frames[i][PART] = h[:3] + RP.qmul(h[3:], RP.axis_angle_q(ax, ang * k))
        fixed += len(run)
    touched = sorted(changed)
    if touched:
        keys = [k for k in clip["keys"] if not (times[touched[0]] - 1e-4 < k[0] < times[touched[-1]] + 1e-4 and RP._inside(k[0], touched, times))
                and not any(abs(k[0] - times[i]) < 1e-4 for i in touched)]
        for i in touched:
            keys.append([round(times[i], 4), {j: [round(v, 5) for v in val] for j, val in frames[i].items()}])
        keys.sort(key=lambda k: k[0])
        clip["keys"] = keys
    left = sum(1 for i in range(n) if head_pen(RP.interp_frame(clip, times[i])) > TOL)
    return fixed, left


def work(path):
    clip = json.load(open(path))
    total, left = 0, None
    for _ in range(6):
        fixed, left = polish_once(clip)
        total += fixed
        if not left or not fixed:
            break
    if total:
        json.dump(clip, open(path, "w"), separators=(",", ":"))
    return os.path.basename(path), total, left


if __name__ == "__main__":
    d = sys.argv[1]
    paths = sorted(os.path.join(a, f) for a, _, fs in os.walk(d) for f in fs if f.endswith(".r6.json"))
    with Pool(int(sys.argv[2]) if len(sys.argv) > 2 else 8) as pool:
        for name, total, left in pool.imap_unordered(work, paths):
            if total or left:
                print(f"{name:42} {PART} fixed {total:4} left {left}", flush=True)
