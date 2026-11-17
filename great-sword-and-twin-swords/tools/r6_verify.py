"""Independent check of exported R6 clips, played back the way Roblox plays them.

  python -I r6_verify.py <dir with .r6.json files> [list of relative clip paths]

For every clip, samples the exported keyframes at 60 Hz (linear blend between keys, like Linear poses in Roblox),
rebuilds the R6 parts + sword from the Motor6D Transforms (r6_preview.solve_parts) and reports:
  - blade/hilt inside the body (studs, worst part), ignoring the blade inside the hand(s) holding it
  - joint snaps: a limb joint turning more than 30 degrees in 1/60 s
  - feet below the ground (more than 0.25 studs)
"""
import json
import math
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import r6_preview as P  # noqa: E402

BOX = {"Torso": (1, 1, 0.5), "Head": (0.62, 0.62, 0.62), "Right Arm": (0.5, 1, 0.5), "Left Arm": (0.5, 1, 0.5),
       "Right Leg": (0.5, 1, 0.5), "Left Leg": (0.5, 1, 0.5)}
RA_EXEMPT = 0.6   # the holding (right) arm may overlap the hilt + guard up to this far along the blade
SAMPLES = ([(-0.85 + 0.17 * k, 0.0, 0.08) for k in range(6)] +
           [(0.2 + 0.125 * k, lat, 0.06) for k in range(29) for lat in (-0.18, 0.0, 0.18)])


def world(c, v):
    return [c[0][i] + P.mv(c[1], v)[i] for i in range(3)]


def penetration(parts):
    h = parts["Handle"]
    g = h[0]
    b = P.mv(h[1], [0, 1, 0])
    x = P.mv(h[1], [1, 0, 0])
    lhand = world(parts["Left Arm"], [0, -1, 0])
    worst, part = 0.0, None
    for name, half in BOX.items():
        C, Rm = parts[name]
        RT = P.mT(Rm)
        for t, lat, rad in SAMPLES:
            p = [g[i] + b[i] * t + x[i] * lat for i in range(3)]
            if name == "Right Arm" and t < RA_EXEMPT:
                continue
            if name == "Left Arm" and math.dist(p, lhand) < 0.85:
                continue  # the blade/hilt inside the hand that holds it
            q = P.mv(RT, [p[i] - C[i] for i in range(3)])
            d = [abs(q[i]) - half[i] for i in range(3)]
            if max(d) > rad:
                continue
            o = math.sqrt(sum(max(v, 0) ** 2 for v in d))
            pen = rad - (o + min(max(d), 0))
            if pen > worst:
                worst, part = pen, name
    return worst, part


def angle(Ra, Rb):
    t = (sum(Ra[i][k] * Rb[i][k] for i in range(3) for k in range(3)) - 1) / 2
    return math.degrees(math.acos(max(-1.0, min(1.0, t))))


def verify(clip):
    L = clip["keys"][-1][0]
    n = max(2, int(round(L * 60)) + 1)
    res = {"samples": n, "clash": 0, "worst": 0.0, "worstPart": None, "worstAt": None, "snaps": 0, "worstSnap": 0.0,
           "snapAt": [], "feet": 0}
    prev = None
    for i in range(n):
        t = L * i / (n - 1)
        tr = P.pose_at(clip, t)
        parts = P.solve_parts(tr)
        pen, part = penetration(parts)
        if pen > 0.02:
            res["clash"] += 1
        if pen > res["worst"]:
            res["worst"], res["worstPart"], res["worstAt"] = round(pen, 3), part, round(t, 3)
        for leg in ("Right Leg", "Left Leg"):
            if world(parts[leg], [0, -1, 0])[1] < -3.25:
                res["feet"] += 1
                break
        if prev:
            for j in ("Right Arm", "Left Arm", "Right Leg", "Left Leg"):
                a = angle(prev[j][1], tr[j][1])
                if a > 30:
                    res["snaps"] += 1
                    res["worstSnap"] = max(res["worstSnap"], round(a, 1))
                    if len(res["snapAt"]) < 6:
                        res["snapAt"].append((round(t, 3), j, round(a)))
        prev = tr
    return res


def main(d, rels=None):
    if not rels:
        rels = [os.path.relpath(os.path.join(a, f), d).replace("\\", "/")[:-len(".r6.json")]
                for a, _, fs in os.walk(d) for f in fs if f.endswith(".r6.json")]
    tot = {"clash": 0, "snaps": 0, "feet": 0, "samples": 0}
    for rel in sorted(rels):
        r = verify(json.load(open(os.path.join(d, rel + ".r6.json"))))
        for k in tot:
            tot[k] += r[k]
        flag = "  " if not (r["clash"] or r["snaps"]) else "!!"
        print(f'{flag} {rel.split("/")[-1]:38} clash {r["clash"]:3} worst {r["worst"]:.2f} {r["worstPart"] or ""} @{r["worstAt"]} | '
              f'snaps {r["snaps"]} (max {r["worstSnap"]}) {r["snapAt"]} | feet {r["feet"]}')
    print("TOTAL", tot)


if __name__ == "__main__":
    lst = None
    if len(sys.argv) > 2:
        lst = [l.strip()[:-5] if l.strip().endswith(".json") else l.strip() for l in open(sys.argv[2]) if l.strip()]
    main(sys.argv[1], lst)
