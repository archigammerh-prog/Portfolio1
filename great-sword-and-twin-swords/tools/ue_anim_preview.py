"""Stick-figure contact sheet of an exported Unreal clip (from ue_anim_export.py), pure Python.

  python -I ue_anim_preview.py <export_dir> <clip json, relative to clips/> <out.png> [frames=8]

Two rows: Unreal X across (the front view for the UE4 mannequin, which faces +Y) and
Unreal Y across (side view), Z up.
Spine/head white, character's left limbs blue, right limbs orange, weapon_r and sword_holder red dots.
"""
import json
import math
import os
import struct
import sys
import zlib

SKIP = ("index", "middle", "ring", "pinky", "thumb", "ik_", "twist")


def qmul(a, b):
    ax, ay, az, aw = a; bx, by, bz, bw = b
    return (aw * bx + ax * bw + ay * bz - az * by, aw * by - ax * bz + ay * bw + az * bx,
            aw * bz + ax * by - ay * bx + az * bw, aw * bw - ax * bx - ay * by - az * bz)


def qrot(q, v):
    x, y, z, w = q
    vx, vy, vz = v
    tx, ty, tz = 2 * (y * vz - z * vy), 2 * (z * vx - x * vz), 2 * (x * vy - y * vx)
    return (vx + w * tx + (y * tz - z * ty), vy + w * ty + (z * tx - x * tz), vz + w * tz + (x * ty - y * tx))


def pose(skel, clip, f):
    out = []
    for i, b in enumerate(skel):
        t = clip["bones"].get(b["name"])
        if t:
            k = lambda arr: arr[min(f, len(arr) - 1)]
            p, q, s = k(t["pos"]), k(t["rot"]), k(t["scale"])
        else:
            p, q, s = b["ref"]["pos"], b["ref"]["rot"], b["ref"]["scale"]
        if b["parent"] < 0:
            out.append((tuple(p), tuple(q), tuple(s)))
        else:
            pp, pq, ps = out[b["parent"]]
            wp = qrot(pq, (p[0] * ps[0], p[1] * ps[1], p[2] * ps[2]))
            out.append(((pp[0] + wp[0], pp[1] + wp[1], pp[2] + wp[2]), qmul(pq, q),
                        (ps[0] * s[0], ps[1] * s[1], ps[2] * s[2])))
    return out


class Canvas:
    def __init__(self, w, h, bg=(24, 26, 32)):
        self.w, self.h = w, h
        self.px = bytearray(bytes(bg) * (w * h))

    def dot(self, x, y, c, r=1):
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                X, Y = int(x) + dx, int(y) + dy
                if 0 <= X < self.w and 0 <= Y < self.h and dx * dx + dy * dy <= r * r + 1:
                    i = 3 * (Y * self.w + X)
                    self.px[i:i + 3] = bytes(c)

    def line(self, a, b, c, r=1):
        n = int(max(abs(b[0] - a[0]), abs(b[1] - a[1]))) + 1
        for i in range(n + 1):
            t = i / n
            self.dot(a[0] + (b[0] - a[0]) * t, a[1] + (b[1] - a[1]) * t, c, r)

    def png(self, path):
        raw = b"".join(b"\x00" + bytes(self.px[3 * y * self.w:3 * (y + 1) * self.w]) for y in range(self.h))

        def chunk(t, d):
            return struct.pack(">I", len(d)) + t + d + struct.pack(">I", zlib.crc32(t + d) & 0xFFFFFFFF)
        data = (b"\x89PNG\r\n\x1a\n" + chunk(b"IHDR", struct.pack(">IIBBBBB", self.w, self.h, 8, 2, 0, 0, 0))
                + chunk(b"IDAT", zlib.compress(raw, 9)) + chunk(b"IEND", b""))
        with open(path, "wb") as fh:
            fh.write(data)


def colour(name):
    if name.endswith("_l"):
        return (80, 150, 255)
    if name.endswith("_r"):
        return (255, 150, 60)
    return (235, 235, 235)


def main(export_dir, clip_rel, out, nframes=8):
    skel = json.load(open(os.path.join(export_dir, "skeleton.json")))["bones"]
    clip = json.load(open(os.path.join(export_dir, "clips", clip_rel)))
    n = clip["keys"]
    frames = [round(i * (n - 1) / (nframes - 1)) for i in range(nframes)]
    poses = [pose(skel, clip, f) for f in frames]
    allp = [p[0] for ps in poses for p in ps]
    cw, ch, pad = 190, 230, 14
    cv = Canvas(cw * nframes, ch * 2)
    for row, (ax, sign) in enumerate(((0, 1), (1, 1))):
        xs = [p[ax] for p in allp]; zs = [p[2] for p in allp]
        span = max(max(xs) - min(xs), max(zs) - min(zs), 1)
        scale = (min(cw, ch) - 2 * pad) / span
        cx = (max(xs) + min(xs)) / 2
        for col, ps in enumerate(poses):
            ox, oy = col * cw + cw / 2, row * ch + ch - pad
            proj = lambda p: (ox + (p[ax] - cx) * scale * sign, oy - (p[2] - min(zs)) * scale)
            cv.line((col * cw, oy + 1), ((col + 1) * cw - 2, oy + 1), (60, 64, 74))
            for i, b in enumerate(skel):
                if b["parent"] < 1 or any(s in b["name"] for s in SKIP):
                    continue
                cv.line(proj(ps[b["parent"]][0]), proj(ps[i][0]), colour(b["name"]), 1)
            for i, b in enumerate(skel):
                if b["name"] in ("weapon_r", "sword_holder"):
                    x, y = proj(ps[i][0]); cv.dot(x, y, (255, 50, 50), 3)
            # frame marker: small ticks, one per sheet column
            for t in range(col + 1):
                cv.dot(col * cw + 6 + t * 5, row * ch + 6, (120, 120, 130), 1)
    cv.png(out)
    print("frames", frames, "of", n, "->", out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3], int(sys.argv[4]) if len(sys.argv) > 4 else 8)
