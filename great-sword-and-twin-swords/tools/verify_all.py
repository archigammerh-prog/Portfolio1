"""Every 60 Hz frame of every clip in a moveset folder against the real claymore (clay_samples, CLAY_SCALE).

  python -I verify_all.py <dir> [workers]

Prints clash frames / frames and the worst penetration per clip, then the totals.
"""
import json
import os
import sys
from multiprocessing import Pool

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import clay_samples  # noqa: E402,F401
import r6_polish as RP  # noqa: E402
import r6_preview as P  # noqa: E402
import r6_verify as V  # noqa: E402


def check(path):
    clip = json.load(open(path))
    L = clip["keys"][-1][0]
    n = max(2, int(round(L * 60)) + 1)
    bad, worst, parts = 0, 0.0, {}
    for i in range(n):
        pen, part = V.penetration(P.solve_parts(RP.tr_of(RP.interp_frame(clip, L * i / (n - 1)))))
        if pen > 0.02:
            bad += 1
            parts[part] = parts.get(part, 0) + 1
        worst = max(worst, pen)
    return os.path.basename(path), bad, n, worst, parts


if __name__ == "__main__":
    d = sys.argv[1]
    paths = sorted(os.path.join(a, f) for a, _, fs in os.walk(d) for f in fs if f.endswith(".r6.json"))
    tb = tn = 0
    with Pool(int(sys.argv[2]) if len(sys.argv) > 2 else 8) as pool:
        for name, bad, n, worst, parts in pool.imap(check, paths):
            tb += bad; tn += n
            if bad:
                print(f"{name:42} clash {bad:4}/{n:4} worst {worst:.3f} {parts}")
    print(f"TOTAL clash {tb}/{tn} frames in {len(paths)} clips")
