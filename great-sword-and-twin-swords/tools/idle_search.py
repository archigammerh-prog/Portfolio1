"""Search the two-handed low-guard idle pose (gs_loco.py IDLE_A) so that the real claymore clears the body, the tip
rests just off the floor and the left hand sits on the hilt below the right fist.

  python idle_search.py [iterations]

Same maths as the Blender export: each joint's Transform = C0rot^T R C0rot with R = Ry Rx Rz (Roblox, degrees), the
Handle aimed by world direction like gs_loco.aim_handle. Prints the best pose as gs_loco values.
"""
import math
import os
import random
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import clay_samples  # noqa: E402,F401
import r6_preview as P  # noqa: E402
import r6_verify as V  # noqa: E402

C0 = {
    "Torso": [[-1, 0, 0], [0, 0, 1], [0, 1, 0]], "Head": [[-1, 0, 0], [0, 0, 1], [0, 1, 0]],
    "Right Arm": [[0, 0, 1], [0, 1, 0], [-1, 0, 0]], "Left Arm": [[0, 0, -1], [0, 1, 0], [1, 0, 0]],
    "Right Leg": [[0, 0, 1], [0, 1, 0], [-1, 0, 0]], "Left Leg": [[0, 0, -1], [0, 1, 0], [1, 0, 0]],
    "Handle": [[1, 0, 0], [0, 1, 0], [0, 0, 1]],
}
TIP = 3.75 * 1.25


def rx(a): c, s = math.cos(a), math.sin(a); return [[1, 0, 0], [0, c, -s], [0, s, c]]
def ry(a): c, s = math.cos(a), math.sin(a); return [[c, 0, s], [0, 1, 0], [-s, 0, c]]
def rz(a): c, s = math.cos(a), math.sin(a); return [[c, -s, 0], [s, c, 0], [0, 0, 1]]
def eul(p, y, r): return P.mm(ry(math.radians(y)), P.mm(rx(math.radians(p)), rz(math.radians(r))))
def norm(v): l = math.sqrt(sum(x * x for x in v)); return [x / l for x in v]
def cross(a, b): return [a[1] * b[2] - a[2] * b[1], a[2] * b[0] - a[0] * b[2], a[0] * b[1] - a[1] * b[0]]


def aim(pose, d, roll):
    y = norm(d); z = cross(y, [0, 1, 0]); z = norm(z); x = norm(cross(y, z))
    Raim = P.mm([[x[0], y[0], z[0]], [x[1], y[1], z[1]], [x[2], y[2], z[2]]], ry(math.radians(roll)))
    Rta = P.mm(eul(*pose["Torso"]), eul(*pose["Right Arm"]))
    return P.mm(P.mT(Rta), Raim)


def quat(m):
    t = m[0][0] + m[1][1] + m[2][2]
    if t > 0:
        s = math.sqrt(t + 1) * 2; return [(m[2][1] - m[1][2]) / s, (m[0][2] - m[2][0]) / s, (m[1][0] - m[0][1]) / s, s / 4]
    i = max(range(3), key=lambda k: m[k][k]); j, k = (i + 1) % 3, (i + 2) % 3
    s = math.sqrt(1 + m[i][i] - m[j][j] - m[k][k]) * 2
    q = [0, 0, 0, 0]; q[i] = s / 4; q[j] = (m[j][i] + m[i][j]) / s; q[k] = (m[k][i] + m[i][k]) / s; q[3] = (m[k][j] - m[j][k]) / s
    return q


def transforms(pose):
    tr = {}
    for j in ["Torso", "Head", "Right Arm", "Left Arm", "Right Leg", "Left Leg", "Handle"]:
        v = pose[j]
        R = aim(pose, v[1], v[2]) if v[0] == "aim" else eul(*v)
        c = C0[j]
        T = P.mm(P.mT(c), P.mm(R, c))
        pos = [0, 0, 0]
        if j == "Torso":
            pos = P.mv(P.mT(c), pose["o"])
        tr[j] = (pos, T)
    return tr


def score(pose):
    tr = {j: P.cf(p, T) for j, (p, T) in transforms(pose).items()}
    parts = P.solve_parts(tr)
    pen = V.penetration(parts)[0]
    g, R = parts["Handle"]
    b = [R[k][1] for k in range(3)]
    tip = g[1] + b[1] * TIP + 3.0
    pommel = [g[k] - b[k] * 0.55 for k in range(3)]
    lh = V.world(parts["Left Arm"], [0, -1, 0])
    hand = math.dist(lh, pommel)
    feet = min(V.world(parts[l], [0, -1, 0])[1] + 3 for l in ("Right Leg", "Left Leg"))
    s = pen * 40 + max(0, abs(tip - 0.15) - 0.1) * 6 + max(0, hand - 0.25) * 4 + max(0, -feet) * 20
    return s, pen, tip, hand


def main(n):
    base = {"Torso": (-10, 14, 0), "Head": (9, -12, 0), "Right Leg": (-6, -14, 9), "Left Leg": (26, -14, -6),
            "Right Arm": (62, -6, -44), "Left Arm": (70, 8, 62), "Handle": ("aim", (0.26, -0.55, -0.8), 12), "o": (0, -0.06, 0)}
    rng = random.Random(7)
    best = (score(base)[0], base)
    for it in range(n):
        p = dict(best[1])
        k = rng.choice(["Torso", "Right Arm", "Left Arm", "Handle", "Handle"])
        if k == "Handle":
            d = [x + rng.gauss(0, 0.06) for x in p["Handle"][1]]
            p["Handle"] = ("aim", tuple(norm(d)), p["Handle"][2])
        elif k == "Torso":
            t = p["Torso"]; p["Torso"] = (t[0] + rng.gauss(0, 2), t[1], t[2])
            p["Head"] = (-p["Torso"][0] * 0.8 + 1, -12, 0)
        else:
            t = p[k]; p[k] = (t[0] + rng.gauss(0, 3), t[1] + rng.gauss(0, 2), t[2] + rng.gauss(0, 3))
        sc = score(p)[0]
        if sc < best[0]:
            best = (sc, p)
    s, pen, tip, hand = score(best[1])
    print(f"score {s:.3f} pen {pen:.3f} tip {tip:.2f} lhand->pommel {hand:.2f}")
    for k, v in best[1].items():
        if v[0] == "aim":
            print(f'    "{k}": ("aim", ({v[1][0]:.3f}, {v[1][1]:.3f}, {v[1][2]:.3f}), {v[2]}),')
        else:
            print(f'    "{k}": ({v[0]:.1f}, {v[1]:.1f}, {v[2]:.1f}),')


if __name__ == "__main__":
    main(int(sys.argv[1]) if len(sys.argv) > 1 else 3000)
