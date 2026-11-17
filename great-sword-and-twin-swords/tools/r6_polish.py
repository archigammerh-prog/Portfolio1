"""Last pass on exported R6 clips: clear any blade-in-body moment left after the retarget, on the final data.

  python -I r6_polish.py <dir with .r6.json> [list of relative clip paths]

For every 60 Hz sample where r6_verify finds the sword inside the body (> 0.02 studs), find the smallest turn of
the sword about its grip (in Handle space, axis perpendicular to the blade) that clears it. Runs of such samples
take the largest turn, eased in and out over 4 frames on each side, written back as keyframes at every sample in
the run (all joints keep their interpolated values; only the Handle rotation changes). Files are rewritten in place.
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import r6_preview as P  # noqa: E402
import r6_verify as V  # noqa: E402

TOL = 0.02
EASE = 4


def axis_angle_q(ax, ang):
    s = math.sin(ang / 2)
    return [ax[0] * s, ax[1] * s, ax[2] * s, math.cos(ang / 2)]


def qmul(a, b):
    ax, ay, az, aw = a
    bx, by, bz, bw = b
    return [aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx,
            aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz]


def interp_frame(clip, t):
    """All joints at time t as stored values [x,y,z,qx,qy,qz,qw]."""
    keys = clip["keys"]
    if t <= keys[0][0]:
        return {j: list(v) for j, v in keys[0][1].items()}
    if t >= keys[-1][0]:
        return {j: list(v) for j, v in keys[-1][1].items()}
    for i in range(1, len(keys)):
        if keys[i][0] >= t:
            a, b = keys[i - 1], keys[i]
            k = (t - a[0]) / max(1e-6, b[0] - a[0])
            out = {}
            for j in a[1]:
                va, vb = a[1][j], b[1][j]
                out[j] = [va[n] + (vb[n] - va[n]) * k for n in range(3)] + P.qslerp(va[3:], vb[3:], k)
            return out


def tr_of(frame):
    return {j: P.cf(v[:3], P.qmat(*v[3:])) for j, v in frame.items()}


def pen_with(frame, turn=None):
    f = dict(frame)
    if turn:
        h = f["Handle"]
        f["Handle"] = h[:3] + qmul(h[3:], axis_angle_q(*turn))
    return V.penetration(P.solve_parts(tr_of(f)))[0]


def find_turn(frame, cap_deg=90):
    for deg in range(3, cap_deg + 1, 3):
        best = None
        for k in range(16):
            a = 2 * math.pi * k / 16
            ax = [math.cos(a), 0.0, math.sin(a)]  # Handle space, perpendicular to the blade (+Y)
            p = pen_with(frame, (ax, math.radians(deg)))
            if p <= TOL and (best is None or p < best[0]):
                best = (p, ax)
        if best:
            return best[1], math.radians(deg)
    return None


def polish(clip):
    L = clip["keys"][-1][0]
    n = max(2, int(round(L * 60)) + 1)
    times = [L * i / (n - 1) for i in range(n)]
    frames = [interp_frame(clip, t) for t in times]
    bad = [i for i, fr in enumerate(frames) if pen_with(fr) > TOL]
    if not bad:
        return 0, 0
    runs, cur = [], [bad[0]]
    for i in bad[1:]:
        if i - cur[-1] <= 2:
            cur.append(i)
        else:
            runs.append(cur)
            cur = [i]
    runs.append(cur)
    changed = {}
    fixed = 0
    for run in runs:
        region = list(range(max(0, run[0] - EASE), min(n, run[-1] + EASE + 1)))

        def ramp(i):
            if run[0] <= i <= run[-1]:
                return 1.0
            dist = run[0] - i if i < run[0] else i - run[-1]
            k = 1.0 - dist / (EASE + 1)
            return k * k * (3 - 2 * k)

        best = None  # smallest turn that keeps the WHOLE eased region clear
        for deg in range(3, 121, 3):
            for kk in range(16):
                a = 2 * math.pi * kk / 16
                ax = [math.cos(a), 0.0, math.sin(a)]
                ok = all(pen_with(frames[i], (ax, math.radians(deg) * ramp(i))) <= TOL for i in region)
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
            fr["Handle"] = fr["Handle"][:3] + qmul(fr["Handle"][3:], axis_angle_q(ax, ang * k))
        fixed += len(run)
    # write: keep original keys outside the touched samples, add every touched sample as a key
    touched = sorted(changed)
    tset = {round(times[i], 4) for i in touched}
    lo, hi = (times[touched[0]], times[touched[-1]]) if touched else (None, None)
    keys = [k for k in clip["keys"] if not any(abs(k[0] - times[i]) < 1e-4 for i in touched)
            and not (lo is not None and lo - 1e-4 < k[0] < hi + 1e-4 and _inside(k[0], touched, times))]
    for i in touched:
        keys.append([round(times[i], 4), {j: [round(v, 5) for v in val] for j, val in frames[i].items()}])
    keys.sort(key=lambda k: k[0])
    clip["keys"] = keys
    left = sum(1 for i in range(n) if pen_with(interp_frame(clip, times[i])) > TOL)
    return fixed, left


def _inside(t, touched, times):
    """True when t falls between two consecutive touched samples (its key would fight the new ones)."""
    for a, b in zip(touched, touched[1:]):
        if b - a == 1 and times[a] < t < times[b]:
            return True
    return False


def main(d, rels=None):
    if not rels:
        rels = [os.path.relpath(os.path.join(a, f), d).replace("\\", "/")[:-len(".r6.json")]
                for a, _, fs in os.walk(d) for f in fs if f.endswith(".r6.json")]
    for rel in sorted(rels):
        path = os.path.join(d, rel + ".r6.json")
        clip = json.load(open(path))
        fixed, left, total = 0, 0, 0
        for _ in range(4):  # repeat until nothing is left
            fixed, left = polish(clip)
            total += fixed
            if not left:
                break
        fixed = total
        if fixed or left:
            json.dump(clip, open(path, "w"), separators=(",", ":"))
            print(f"{rel.split('/')[-1]:38} polished {fixed} samples, left {left}")


if __name__ == "__main__":
    lst = None
    if len(sys.argv) > 2:
        lst = [l.strip()[:-5] if l.strip().endswith(".json") else l.strip() for l in open(sys.argv[2]) if l.strip()]
    main(sys.argv[1], lst)
