"""Render retargeted R6 clips (ue_to_r6.py output) as shaded block figures with the sword, pure Python.

  python -I r6_preview.py <clip.r6.json> <out.png> [n_frames=8] [views=front,side,quarter]

Rebuilds every R6 part from the Motor6D Transforms exactly like Roblox (Part1 = Part0 * C0 * T * C1^-1), so what
you see is what Studio plays. Rows = views, columns = evenly spaced frames. Ground line at the feet height.
Colours: torso slate, head pale, right limbs orange, left limbs blue, sword silver, grip brown.
"""
import json
import math
import os
import struct
import sys
import zlib

# ---------------------------------------------------------------- CFrame helpers (3x3 + position)

def mm(a, b): return [[sum(a[i][k] * b[k][j] for k in range(3)) for j in range(3)] for i in range(3)]
def mv(m, v): return [m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2], m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2],
                      m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2]]
def mT(m): return [[m[j][i] for j in range(3)] for i in range(3)]
I3 = [[1, 0, 0], [0, 1, 0], [0, 0, 1]]


def cf(p=(0, 0, 0), r=I3): return (list(p), r)
def cmul(a, b): return ([a[0][i] + mv(a[1], b[0])[i] for i in range(3)], mm(a[1], b[1]))
def cinv(a):
    rt = mT(a[1])
    p = mv(rt, a[0])
    return ([-p[0], -p[1], -p[2]], rt)


def qmat(x, y, z, w):
    return [[1 - 2 * (y * y + z * z), 2 * (x * y - z * w), 2 * (x * z + y * w)],
            [2 * (x * y + z * w), 1 - 2 * (x * x + z * z), 2 * (y * z - x * w)],
            [2 * (x * z - y * w), 2 * (y * z + x * w), 1 - 2 * (x * x + y * y)]]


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


ROT_ROOT = [[-1, 0, 0], [0, 0, 1], [0, 1, 0]]
ROT_R = [[0, 0, 1], [0, 1, 0], [-1, 0, 0]]
ROT_L = [[0, 0, -1], [0, 1, 0], [1, 0, 0]]
# joint: (part0, part1, C0, C1)
JOINTS = {
    "Torso": ("HRP", "Torso", cf((0, 0, 0), ROT_ROOT), cf((0, 0, 0), ROT_ROOT)),
    "Head": ("Torso", "Head", cf((0, 1, 0), ROT_ROOT), cf((0, -0.5, 0), ROT_ROOT)),
    "Right Arm": ("Torso", "Right Arm", cf((1, 0.5, 0), ROT_R), cf((-0.5, 0.5, 0), ROT_R)),
    "Left Arm": ("Torso", "Left Arm", cf((-1, 0.5, 0), ROT_L), cf((0.5, 0.5, 0), ROT_L)),
    "Right Leg": ("Torso", "Right Leg", cf((1, -1, 0), ROT_R), cf((0.5, 1, 0), ROT_R)),
    "Left Leg": ("Torso", "Left Leg", cf((-1, -1, 0), ROT_L), cf((-0.5, 1, 0), ROT_L)),
    "Handle": ("Right Arm", "Handle", cf((0, -1, 0)), cf()),
}
ORDER = ["Torso", "Head", "Right Arm", "Left Arm", "Right Leg", "Left Leg", "Handle"]
# part: list of (box centre in part space, size, colour)
SHAPES = {
    "Torso": [((0, 0, 0), (2, 2, 1), (84, 96, 120))],
    "Head": [((0, 0, 0), (1.2, 1.2, 1.2), (226, 214, 196)), ((0, 0.1, -0.61), (0.7, 0.12, 0.02), (40, 40, 40))],
    "Right Arm": [((0, 0, 0), (1, 2, 1), (232, 140, 60))],
    "Left Arm": [((0, 0, 0), (1, 2, 1), (80, 140, 235))],
    "Right Leg": [((0, 0, 0), (1, 2, 1), (190, 110, 50))],
    "Left Leg": [((0, 0, 0), (1, 2, 1), (60, 105, 190))],
    "Handle": [((0, -0.38, 0), (0.18, 0.87, 0.18), (90, 60, 40)), ((0, 0.12, 0), (0.82, 0.14, 0.22), (170, 150, 90)),
               ((0, 1.98, 0), (0.42, 3.55, 0.08), (215, 220, 230))],
}


def pose_at(clip, t):
    keys = clip["keys"]
    if t <= keys[0][0]:
        a, b, k = keys[0], keys[0], 0.0
    elif t >= keys[-1][0]:
        a, b, k = keys[-1], keys[-1], 0.0
    else:
        for i in range(1, len(keys)):
            if keys[i][0] >= t:
                a, b = keys[i - 1], keys[i]
                k = (t - a[0]) / max(1e-6, b[0] - a[0])
                break
    out = {}
    for j in ORDER:
        va, vb = a[1][j], b[1][j]
        p = [va[i] + (vb[i] - va[i]) * k for i in range(3)]
        q = qslerp(va[3:], vb[3:], k)
        out[j] = cf(p, qmat(*q))
    return out


def solve_parts(transforms):
    parts = {"HRP": cf()}
    for j in ORDER:
        p0, p1, C0, C1 = JOINTS[j]
        parts[p1] = cmul(cmul(cmul(parts[p0], C0), transforms[j]), cinv(C1))
    return parts


def faces_of(parts):
    """World-space quads with colour: (points[4], colour, normal)."""
    out = []
    for name, shapes in SHAPES.items():
        P = parts[name]
        for centre, size, col in shapes:
            hx, hy, hz = size[0] / 2, size[1] / 2, size[2] / 2
            c = cmul(P, cf(centre))
            corner = lambda sx, sy, sz: [c[0][i] + mv(c[1], [sx * hx, sy * hy, sz * hz])[i] for i in range(3)]
            for axis in range(3):
                for sgn in (-1, 1):
                    pts = []
                    for u, v in ((-1, -1), (1, -1), (1, 1), (-1, 1)):
                        s = [0, 0, 0]
                        s[axis] = sgn
                        o = [a for a in range(3) if a != axis]
                        s[o[0]], s[o[1]] = u, v
                        pts.append(corner(*s))
                    n = [0, 0, 0]
                    n[axis] = sgn
                    out.append((pts, col, mv(c[1], n)))
    return out


# ---------------------------------------------------------------- tiny rasteriser

class Canvas:
    def __init__(self, w, h, bg=(28, 30, 36)):
        self.w, self.h = w, h
        self.px = bytearray(bytes(bg) * (w * h))

    def poly(self, pts, col):
        xs = [p[0] for p in pts]
        ys = [p[1] for p in pts]
        x0, x1 = max(0, int(min(xs))), min(self.w - 1, int(max(xs)) + 1)
        y0, y1 = max(0, int(min(ys))), min(self.h - 1, int(max(ys)) + 1)
        n = len(pts)
        for y in range(y0, y1 + 1):
            yy = y + 0.5
            xs_cross = []
            for i in range(n):
                ax, ay = pts[i]
                bx, by = pts[(i + 1) % n]
                if (ay <= yy < by) or (by <= yy < ay):
                    xs_cross.append(ax + (yy - ay) * (bx - ax) / (by - ay))
            xs_cross.sort()
            for k in range(0, len(xs_cross) - 1, 2):
                xa, xb = max(x0, int(xs_cross[k] + 0.5)), min(x1, int(xs_cross[k + 1] + 0.5))
                if xb >= xa:
                    i0 = 3 * (y * self.w + xa)
                    self.px[i0:i0 + 3 * (xb - xa + 1)] = bytes(col) * (xb - xa + 1)

    def line(self, a, b, col):
        n = int(max(abs(b[0] - a[0]), abs(b[1] - a[1]))) + 1
        for i in range(n + 1):
            t = i / n
            x, y = int(a[0] + (b[0] - a[0]) * t), int(a[1] + (b[1] - a[1]) * t)
            if 0 <= x < self.w and 0 <= y < self.h:
                j = 3 * (y * self.w + x)
                self.px[j:j + 3] = bytes(col)

    def png(self, path):
        raw = b"".join(b"\x00" + bytes(self.px[3 * y * self.w:3 * (y + 1) * self.w]) for y in range(self.h))
        chunk = lambda t, d: struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
        with open(path, "wb") as fh:
            fh.write(b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", self.w, self.h, 8, 2, 0, 0, 0))
                     + chunk(b"IDAT", zlib.compress(raw, 6)) + chunk(b"IEND", b""))


VIEWS = {  # (right vector, up vector, toward-camera vector) in HRP space
    "front": ([-1, 0, 0], [0, 1, 0], [0, 0, -1]),
    "side": ([0, 0, -1], [0, 1, 0], [1, 0, 0]),
    "quarter": ([-0.7071, 0, -0.7071], [0, 1, 0], [0.7071, 0, -0.7071]),
    "back": ([1, 0, 0], [0, 1, 0], [0, 0, 1]),
}
LIGHT = [0.35, 0.8, -0.45]


def render(clip, times, views, out, cell=170, scale=21):
    cv = Canvas(cell * len(times), cell * len(views))
    ln = math.sqrt(sum(v * v for v in LIGHT))
    light = [v / ln for v in LIGHT]
    for row, vname in enumerate(views):
        R, U, F = VIEWS[vname]
        for col, t in enumerate(times):
            parts = solve_parts(pose_at(clip, t))
            ox, oy = col * cell + cell / 2, row * cell + cell * 0.82
            proj = lambda p: (ox + (p[0] * R[0] + p[1] * R[1] + p[2] * R[2]) * scale,
                              oy - (p[0] * U[0] + p[1] * U[1] + p[2] * U[2] + 3) * scale)
            gy = oy
            cv.line((col * cell + 4, gy), ((col + 1) * cell - 4, gy), (70, 74, 86))
            faces = []
            for pts, colr, n in faces_of(parts):
                if n[0] * F[0] + n[1] * F[1] + n[2] * F[2] <= 0:
                    continue  # back face
                depth = sum(sum(p[i] * F[i] for i in range(3)) for p in pts) / 4
                lum = 0.45 + 0.55 * max(0.0, n[0] * light[0] + n[1] * light[1] + n[2] * light[2])
                faces.append((depth, [proj(p) for p in pts], tuple(min(255, int(c * lum)) for c in colr)))
            faces.sort(key=lambda f: f[0])
            for _, pts, colr in faces:
                cv.poly(pts, colr)
                for i in range(4):
                    cv.line(pts[i], pts[(i + 1) % 4], tuple(int(c * 0.55) for c in colr))
            # frame index ticks
            for k in range(col + 1):
                cv.line((col * cell + 5 + k * 4, row * cell + 5), (col * cell + 5 + k * 4, row * cell + 9), (120, 120, 130))
    cv.png(out)


def main(path, out, n=8, views="front,side,quarter"):
    clip = json.load(open(path))
    length = clip["keys"][-1][0]
    times = [length * i / (n - 1) for i in range(n)]
    render(clip, times, views.split(","), out)
    print("frames", [round(t, 2) for t in times], "->", out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], int(sys.argv[3]) if len(sys.argv) > 3 else 8,
         sys.argv[4] if len(sys.argv) > 4 else "front,side,quarter")


def sheet(paths, out, n=8, view="quarter", cell=150):
    """Many clips on one image: one row per clip, n evenly spaced frames, one view."""
    clips = [json.load(open(p)) for p in paths]
    cv = Canvas(cell * n, cell * len(clips))
    R, U, F = VIEWS[view]
    ln = math.sqrt(sum(v * v for v in LIGHT))
    light = [v / ln for v in LIGHT]
    scale = cell / 8.2
    for row, clip in enumerate(clips):
        length = clip["keys"][-1][0]
        for col in range(n):
            t = length * col / (n - 1)
            parts = solve_parts(pose_at(clip, t))
            ox, oy = col * cell + cell / 2, row * cell + cell * 0.8
            proj = lambda p: (ox + (p[0] * R[0] + p[1] * R[1] + p[2] * R[2]) * scale,
                              oy - (p[0] * U[0] + p[1] * U[1] + p[2] * U[2] + 3) * scale)
            cv.line((col * cell + 4, oy), ((col + 1) * cell - 4, oy), (70, 74, 86))
            faces = []
            for pts, colr, nrm in faces_of(parts):
                if nrm[0] * F[0] + nrm[1] * F[1] + nrm[2] * F[2] <= 0:
                    continue
                depth = sum(sum(p[i] * F[i] for i in range(3)) for p in pts) / 4
                lum = 0.45 + 0.55 * max(0.0, nrm[0] * light[0] + nrm[1] * light[1] + nrm[2] * light[2])
                faces.append((depth, [proj(p) for p in pts], tuple(min(255, int(c * lum)) for c in colr)))
            faces.sort(key=lambda f: f[0])
            for _, pts, colr in faces:
                cv.poly(pts, colr)
                for i in range(4):
                    cv.line(pts[i], pts[(i + 1) % 4], tuple(int(c * 0.55) for c in colr))
        for k in range(row + 1):  # row index ticks at the left
            cv.line((3, row * cell + 6 + k * 3), (9, row * cell + 6 + k * 3), (150, 150, 160))
    cv.png(out)
