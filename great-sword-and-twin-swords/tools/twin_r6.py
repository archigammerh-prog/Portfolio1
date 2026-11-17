"""Twin-sword patch for r6_preview / r6_verify (import it first, like clay_samples.py for the great sword).

- r6_preview: adds the "HandleL" joint (Part0 Left Arm, C0 = (0, -1, 0)) and draws both dancer swords (grip,
  guard, a curved blade from the real silhouette).
- r6_verify: penetration() checks BOTH blades against the R6 body with the real dancer-sword samples
  (assets/models/dancer-swords/roblox/blade_samples.json), each skipping the hilt inside its own fist.
Returns the worst of the two, and r6_verify.LAST_SIDE says which sword ("R" / "L").
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import r6_preview as P  # noqa: E402
import r6_verify as V  # noqa: E402

HERE = os.path.dirname(os.path.abspath(__file__))
# TWIN_SCALE: the swords are shown 2x since 2026-11-16 ("make the sword 2x bigger"): samples scale about the grip
SCALE = float(os.environ.get("TWIN_SCALE", "2"))
SAMPLES = [(t * SCALE, lat * SCALE, rad * (1 + 0.3 * (SCALE - 1))) for t, lat, rad in
           json.load(open(os.path.join(HERE, "..", "assets", "models", "dancer-swords", "roblox", "blade_samples.json")))]
EXEMPT = 0.6 * SCALE   # hilt + guard inside the holding fist
SIDE = os.environ.get("TWIN_SIDE")   # "R" / "L": check only that sword (the per-frame tracker turning one of them)

P.JOINTS["HandleL"] = ("Left Arm", "HandleL", P.cf((0, -1, 0)), P.cf())
if "HandleL" not in P.ORDER:
    P.ORDER.append("HandleL")


def _sword(col):
    shapes = [((0, -0.2, 0), (0.12, 0.5, 0.12), (60, 50, 60)), ((0, 0.32, 0), (0.42, 0.1, 0.14), (90, 90, 100))]
    by_t = {}
    for t, lat, _ in SAMPLES:
        by_t.setdefault(t, []).append(lat)
    for t, lats in sorted(by_t.items()):
        if t < 0.45:
            continue
        w = max(0.06, max(lats) - min(lats) + 0.06)
        shapes.append(((sum(lats) / len(lats), t, 0), (w, 0.13, 0.06), col))
    return shapes


P.SHAPES["Handle"] = _sword((190, 120, 255))
P.SHAPES["HandleL"] = _sword((255, 70, 90))
LAST_SIDE = None


def penetration(parts):
    global LAST_SIDE
    worst, wpart, wside = 0.0, None, None
    for side, hn, hold in (("R", "Handle", "Right Arm"), ("L", "HandleL", "Left Arm")):
        if SIDE and side != SIDE:
            continue
        h = parts.get(hn)
        if not h:
            continue
        g = h[0]
        b = P.mv(h[1], [0, 1, 0])
        x = P.mv(h[1], [1, 0, 0])
        for name, half in V.BOX.items():
            C, Rm = parts[name]
            RT = P.mT(Rm)
            for t, lat, rad in SAMPLES:
                if name == hold and t < EXEMPT:
                    continue
                p = [g[i] + b[i] * t + x[i] * lat for i in range(3)]
                q = P.mv(RT, [p[i] - C[i] for i in range(3)])
                d = [abs(q[i]) - half[i] for i in range(3)]
                if max(d) > rad:
                    continue
                o = math.sqrt(sum(max(v, 0) ** 2 for v in d))
                pen = rad - (o + min(max(d), 0))
                if pen > worst:
                    worst, wpart, wside = pen, name, side
    LAST_SIDE = wside
    return worst, (wpart + "/" + wside) if wpart else None


V.penetration = penetration
V.SAMPLES = SAMPLES
