"""Clear the jade claymore (1.25x, real silhouette from the Blender mesh) out of the owner's body on every 60 Hz frame.

  python -I polish_clay.py <dir with .r6.json> [workers]

Same idea as r6_polish.py, made stronger for a wide blade with a spiked guard:
  - turn axes cover the whole sphere (26 directions in Handle space), so the sword can also roll about its own length
    and turn its flat away from the head or torso, not only swing across its plane;
  - turns up to 120 deg, eased in and out over EASE frames, and the WHOLE eased region must end up clear;
  - each clip is repeated until nothing is left (max 8 rounds); clips run in parallel.
The fist may overlap its own grip and guard (clay_samples sets RA_EXEMPT = 1.2).
"""
import json
import math
import os
import sys
from multiprocessing import Pool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import clay_samples  # noqa: E402,F401  (real blade samples + fist exemption)
import r6_polish as RP  # noqa: E402
import r6_verify as V  # noqa: E402

TOL = 0.02
EASE = int(os.environ.get("CLAY_EASE", "5"))
MAX_RUN = int(os.environ.get("CLAY_MAX_RUN", "999"))   # split longer clash runs into pieces with their own turn
MAX_DEG = int(os.environ.get("CLAY_MAX_DEG", "120"))
DENSE = os.environ.get("CLAY_DENSE") == "1"   # 98 axes (a 5x5x5 lattice) instead of 26
AXES = []
R = (-2, -1, 0, 1, 2) if DENSE else (-1, 0, 1)
for x in R:
    for y in R:
        for z in R:
            if (x, y, z) != (0, 0, 0) and math.gcd(math.gcd(abs(x), abs(y)), abs(z)) == 1:
                n = math.sqrt(x * x + y * y + z * z)
                AXES.append([x / n, y / n, z / n])


def pen(frame, turn=None):
    return RP.pen_with(frame, turn)


def polish_once(clip):
    L = clip["keys"][-1][0]
    n = max(2, int(round(L * 60)) + 1)
    times = [L * i / (n - 1) for i in range(n)]
    frames = [RP.interp_frame(clip, t) for t in times]
    pens = [pen(fr) for fr in frames]
    bad = [i for i, p in enumerate(pens) if p > TOL]
    if not bad:
        return 0, 0
    runs, cur = [], [bad[0]]
    for i in bad[1:]:
        if i - cur[-1] <= 3:
            cur.append(i)
        else:
            runs.append(cur); cur = [i]
    runs.append(cur)
    runs = [r[i:i + MAX_RUN] for r in runs for i in range(0, len(r), MAX_RUN)]
    changed, fixed = {}, 0
    for run in runs:
        region = list(range(max(0, run[0] - EASE), min(n, run[-1] + EASE + 1)))
        worst = max(run, key=lambda i: pens[i])
        order = [worst] + [i for i in region if i != worst]   # test the worst frame first: most candidates die there

        def ramp(i):
            if run[0] <= i <= run[-1]:
                return 1.0
            dist = run[0] - i if i < run[0] else i - run[-1]
            k = 1.0 - dist / (EASE + 1)
            return k * k * (3 - 2 * k)

        best = None
        for deg in range(3, MAX_DEG + 1, 3):
            for ax in AXES:
                ok = True
                for i in order:
                    if pen(frames[i], (ax, math.radians(deg) * ramp(i))) > TOL:
                        ok = False
                        break
                if ok:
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
            fr = frames[i]
            fr["Handle"] = fr["Handle"][:3] + RP.qmul(fr["Handle"][3:], RP.axis_angle_q(ax, ang * k))
        fixed += len(run)
    touched = sorted(changed)
    keys = [k for k in clip["keys"] if not any(abs(k[0] - times[i]) < 1e-4 for i in touched)
            and not (touched and times[touched[0]] - 1e-4 < k[0] < times[touched[-1]] + 1e-4 and RP._inside(k[0], touched, times))]
    for i in touched:
        keys.append([round(times[i], 4), {j: [round(v, 5) for v in val] for j, val in frames[i].items()}])
    keys.sort(key=lambda k: k[0])
    clip["keys"] = keys
    left = sum(1 for i in range(n) if pen(RP.interp_frame(clip, times[i])) > TOL)
    return fixed, left


def work(path):
    only = os.environ.get("CLAY_ONLY")
    if only and not any(o in path for o in only.split(",")):
        return os.path.basename(path), 0, None
    clip = json.load(open(path))
    total, left = 0, None
    for _ in range(8):
        fixed, left = polish_once(clip)
        total += fixed
        if not left or not fixed:
            break
    if total:
        json.dump(clip, open(path, "w"), separators=(",", ":"))
    return os.path.basename(path), total, left


if __name__ == "__main__":
    d = sys.argv[1]
    workers = int(sys.argv[2]) if len(sys.argv) > 2 else 8
    paths = sorted(os.path.join(a, f) for a, _, fs in os.walk(d) for f in fs if f.endswith(".r6.json"))
    with Pool(workers) as pool:
        for name, total, left in pool.imap_unordered(work, paths):
            print(f"{name:42} fixed {total:4} left {left}", flush=True)
