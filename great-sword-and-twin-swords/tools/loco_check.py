"""Check the locomotion clips from blender/characters/gs_loco.py: blade tip height and real-silhouette clearance.

  python loco_check.py <clip.r6.json> [...]

Per 60 Hz frame: the blade tip's height above the floor (feet at y = -3 in HRP space) and the clearance of the real
1.25x claymore samples against the body (clay_samples + r6_verify.penetration, fist exempt on its own grip).
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import clay_samples  # noqa: E402,F401
import r6_polish as RP  # noqa: E402
import r6_preview as P  # noqa: E402
import r6_verify as V  # noqa: E402

TIP = 3.75 * 1.25

for path in sys.argv[1:]:
    clip = json.load(open(path))
    L = clip["keys"][-1][0]
    n = int(round(L * 60)) + 1
    tips, bad, worst, feet = [], 0, 0.0, []
    for i in range(n):
        t = L * i / (n - 1)
        fr = RP.interp_frame(clip, t)
        parts = P.solve_parts(RP.tr_of(fr))
        p, R = parts["Handle"]
        tip = [p[k] + R[k][1] * TIP for k in range(3)]
        tips.append(tip[1] + 3.0)
        for leg in ("Right Leg", "Left Leg"):
            lp, lr = parts[leg]
            feet.append(lp[1] - lr[1][1] * 1.0 + 3.0)
        pen = V.penetration(parts)[0]
        worst = max(worst, pen)
        if pen > 0.02:
            bad += 1
    print(f"{os.path.basename(path):42} tip height {min(tips):5.2f}..{max(tips):5.2f}  lowest foot {min(feet):5.2f}  "
          f"clash {bad}/{n} worst {worst:.3f}")
