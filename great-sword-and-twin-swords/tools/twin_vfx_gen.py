"""New twin-sword flipbooks drawn procedurally (numpy): the purple-fire pieces from the user's references.

  python twin_vfx_gen.py        (needs PIL + numpy)

- flame_pillar: a column of purple fire (reference: purple flame pillar on a magic circle): white-hot base, violet
  tongues licking up, ragged top. Tileable noise scrolled upward by exactly one period over the 16 frames, so the
  sheet LOOPS seamlessly (aura / pillar) and also works as a one-shot burst.
- fire_swirl: the purple swirl sheet (reference: 3x3 swirl): an open crescent spiral that winds tighter and turns,
  closes into a bright orb, then shrinks out.
Both are additive (RGB on black, LightEmission 1 in Roblox), 512 px frames packed 2x2 into four 1024 px sheets
(frames 4i..4i+3 row-major in sheet i), like the great sword HD sheets.
Out: assets/vfx/twinsword/hd/ts_<name>_p<k>.png and previews/ts_<name>_strip.png
"""
import math
import os

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "assets", "vfx", "twinsword", "hd")
F = 512
FIRE = [(0.0, (0, 0, 0)), (0.18, (40, 6, 92)), (0.4, (104, 28, 236)), (0.62, (170, 88, 255)), (0.82, (232, 186, 255)),
        (1.0, (255, 250, 255))]


def ramp(v, stops):
    out = np.zeros(v.shape + (3,), np.float32)
    v = np.clip(v, 0, 1)
    for (a, ca), (b, cb) in zip(stops[:-1], stops[1:]):
        m = (v >= a) & (v <= b)
        t = ((v - a) / max(b - a, 1e-6))[..., None]
        out[m] = (np.array(ca, np.float32) * (1 - t) + np.array(cb, np.float32) * t)[m]
    return out


def tile_noise(shape, period, octaves, seed):
    """fbm of periodic value noise: periodic in both axes (period cells at the base octave)"""
    rng = np.random.default_rng(seed)
    h, w = shape
    acc = np.zeros(shape, np.float32)
    amp, tot = 1.0, 0.0
    for o in range(octaves):
        p = period * (2 ** o)
        g = rng.random((p, p)).astype(np.float32)
        ys = np.arange(h) / h * p
        xs = np.arange(w) / w * p
        y0 = np.floor(ys).astype(int); x0 = np.floor(xs).astype(int)
        fy = (ys - y0)[:, None]; fx = (xs - x0)[None, :]
        fy = fy * fy * (3 - 2 * fy); fx = fx * fx * (3 - 2 * fx)
        y1, x1 = (y0 + 1) % p, (x0 + 1) % p
        y0, x0 = y0 % p, x0 % p
        v = (g[y0][:, x0] * (1 - fx) + g[y0][:, x1] * fx) * (1 - fy) + (g[y1][:, x0] * (1 - fx) + g[y1][:, x1] * fx) * fy
        acc += v * amp
        tot += amp
        amp *= 0.5
    return acc / tot


def flame_pillar():
    N = tile_noise((F * 2, F), 4, 5, 7)            # tall tile: scrolled vertically by its full height over 16 frames
    N2 = tile_noise((F * 2, F), 6, 4, 11)
    ys = np.linspace(0, 1, F)[:, None]               # 0 top .. 1 bottom
    xs = np.linspace(-1, 1, F)[None, :]
    frames = []
    for k in range(16):
        off = int(round(k / 16 * F * 2))
        n = np.roll(N, off, axis=0)[:F] * 0.65 + np.roll(N2, int(off * 1.5), axis=0)[:F] * 0.35
        up = 1 - ys                                   # 0 bottom .. 1 top
        width = 0.16 + 0.22 * (1 - up) ** 0.6 + 0.12 * (n - 0.5)
        sway = 0.08 * np.sin(up * 7 + k / 16 * 2 * math.pi) * up
        core = np.exp(-((xs - sway) / np.maximum(width, 0.04)) ** 2 * 2.2)
        height = np.clip((n * 1.15 - up * 1.05 + 0.45) * 1.6, 0, 1)   # ragged top: noise eats the column upward
        base = np.exp(-((ys - 0.93) / 0.09) ** 2) * np.exp(-(xs / 0.45) ** 2) * 0.8
        v = core * height * (0.55 + 0.6 * n) + base
        v *= np.clip((1 - ys) * 30, 0, 1) * np.clip(ys * 4, 0, 1)     # clean frame edges
        v *= np.clip((1 - np.abs(xs)) * 6, 0, 1)
        frames.append(ramp(v ** 0.9, FIRE))
    return frames


def fire_swirl():
    frames = []
    ys, xs = np.mgrid[-1:1:F * 1j, -1:1:F * 1j]
    r = np.sqrt(xs ** 2 + ys ** 2)
    th = np.arctan2(ys, xs)
    for k in range(16):
        u = k / 15
        if u < 0.62:       # spiral arm winding tighter and turning
            s = u / 0.62
            rot = s * 4.2
            r_out = 0.82 - 0.38 * s
            arms = []
            for a0 in (0.0, math.pi):
                phase = (th - rot - a0) % (2 * math.pi)                      # 0..2pi along the arm
                rr = r_out * (1 - phase / (2 * math.pi) * (0.75 + 0.2 * s))  # spiral radius along the arm
                width = (0.045 + 0.05 * (1 - phase / (2 * math.pi))) * (1 - 0.35 * s)
                arm = np.exp(-((r - rr) / width) ** 2) * (0.35 + 0.65 * (1 - phase / (2 * math.pi)))
                arm *= np.clip(phase / 0.45, 0, 1) ** 1.5   # rounded head: no hard cut where the arm starts
                arms.append(arm * (1.0 if a0 == 0 else 0.55))
            v = np.maximum(arms[0], arms[1])
            v += np.exp(-(r / (0.12 + 0.1 * s)) ** 2) * (0.35 + 0.5 * s)
        else:              # the orb: bright, then shrinking out
            s = (u - 0.62) / 0.38
            rad = 0.34 * (1 - 0.75 * s) + 0.04
            v = np.exp(-(r / rad) ** 2 * 1.6) * (1.25 - 0.55 * s) + np.exp(-(r / (rad * 2.4)) ** 2) * 0.35 * (1 - s)
        v *= np.clip((1 - r) * 8, 0, 1)
        frames.append(ramp(np.clip(v, 0, 1.2) ** 0.85 * 0.95, FIRE))
    return frames


def pack(name, frames):
    os.makedirs(os.path.join(OUT, "previews"), exist_ok=True)
    for i in range(4):
        sheet = np.zeros((F * 2, F * 2, 3), np.uint8)
        for j in range(4):
            fr = frames[i * 4 + j]
            y, x = (j // 2) * F, (j % 2) * F
            sheet[y:y + F, x:x + F] = np.clip(fr, 0, 255).astype(np.uint8)
        Image.fromarray(sheet).save(os.path.join(OUT, "ts_%s_p%d.png" % (name, i)), optimize=True)
    strip = np.concatenate([np.clip(f, 0, 255).astype(np.uint8)[::4, ::4] for f in frames], axis=1)
    Image.fromarray(strip).save(os.path.join(OUT, "previews", "ts_%s_strip.png" % name))


if __name__ == "__main__":
    pack("flame_pillar", flame_pillar())
    pack("fire_swirl", fire_swirl())
    print("ok")


# ---------------------------------------------------------------- v2 (2026-11-16): pieces from the 2nd reference set
ICE = [(0.0, (0, 0, 0)), (0.2, (70, 0, 12)), (0.42, (196, 0, 32)), (0.62, (255, 44, 72)), (0.82, (255, 150, 166)),
       (1.0, (255, 246, 248))]


def fire_ring():
    """a ring of purple flames (reference: cartoon fire rings): expands, flames lick outward along it, burns out"""
    N = tile_noise((F, F), 8, 4, 21)
    ys, xs = np.mgrid[-1:1:F * 1j, -1:1:F * 1j]
    r = np.sqrt(xs ** 2 + ys ** 2)
    th = np.arctan2(ys, xs)
    frames = []
    for k in range(16):
        u = k / 15
        R = 0.28 + 0.5 * (1 - (1 - u) ** 2)
        lick = (np.roll(N, int(k * F / 16), axis=1)[(np.clip((th + np.pi) / (2 * np.pi), 0, 0.999) * F).astype(int),
                (np.clip(r, 0, 0.999) * F).astype(int)])
        w = 0.035 + 0.09 * lick ** 1.5
        ring = np.exp(-((r - R) / w) ** 2)
        tongues = np.exp(-((r - R - 0.16 * lick ** 2) / (w * 1.4)) ** 2) * np.clip((r - R) * 10, 0, 1) * lick ** 1.5   # flame licks outward
        v = (ring * (0.8 + 0.6 * lick) + tongues * 0.7) * (1 - u ** 1.6)
        frames.append(ramp(np.clip(v, 0, 1.2) ** 0.9, FIRE))
    return frames


def fire_burst():
    """an explosion of purple flame tongues from a white-hot core (reference: fire bursts / fireball hits)"""
    N = tile_noise((F, F), 6, 5, 33)
    ys, xs = np.mgrid[-1:1:F * 1j, -1:1:F * 1j]
    r = np.sqrt(xs ** 2 + ys ** 2)
    th = np.arctan2(ys, xs)
    ang = (np.clip((th + np.pi) / (2 * np.pi), 0, 0.999) * F).astype(int)
    rays = N[ang, 7] ** 2.2 * 1.8                     # per-direction tongue length
    frames = []
    for k in range(16):
        u = k / 15
        reach = (0.25 + 0.65 * (1 - (1 - u) ** 2.2)) * (0.55 + rays)
        body = np.clip(1 - r / np.maximum(reach, 1e-3), 0, 1) ** 0.7
        core = np.exp(-(r / (0.2 * (1 - u) + 0.02)) ** 2) * (1 - u)
        holes = np.clip(np.roll(N, int(u * 90), axis=0) * 1.6 - u * 1.3, 0, 1)   # breaks into licks as it fades
        v = body * holes * (1.1 - u * 0.7) + core
        frames.append(ramp(np.clip(v, 0, 1.2) ** 0.85, FIRE))
    return frames


def ice_burst():
    """a fan of jagged red ice crystals bursting up from the bottom (reference: anime ice burst / crystal clusters)"""
    from PIL import ImageDraw, ImageFilter
    rng = np.random.default_rng(5)
    spikes = []
    for i in range(15):
        a = rng.uniform(-1.15, 1.15)
        L = rng.uniform(0.45, 0.95) * (1 - 0.35 * abs(a))
        w = rng.uniform(0.04, 0.09)
        spikes.append((a, L, w, rng.uniform(0, 0.25)))
    frames = []
    for k in range(16):
        u = k / 15
        img = Image.new("L", (F, F), 0)
        d = ImageDraw.Draw(img)
        base = (F * 0.5, F * 0.95)
        for a, L, w, t0 in sorted(spikes, key=lambda s: -s[1]):
            g = np.clip((u - t0) / 0.18, 0, 1)
            if g <= 0:
                continue
            g = 1 - (1 - g) ** 3
            ln = L * g * F * 0.95
            dx, dy = math.sin(a), -math.cos(a)
            px, py = -dy, dx
            tip = (base[0] + dx * ln, base[1] + dy * ln)
            mid = (base[0] + dx * ln * 0.55, base[1] + dy * ln * 0.55)
            hw = w * F
            body = [(base[0] + px * hw, base[1] + py * hw), (mid[0] + px * hw * 0.8, mid[1] + py * hw * 0.8), tip,
                    (mid[0] - px * hw * 0.6, mid[1] - py * hw * 0.6), (base[0] - px * hw, base[1] - py * hw)]
            d.polygon(body, fill=128)
            d.polygon([(base[0] + px * hw * 0.25, base[1] + py * hw * 0.25), tip, (mid[0] + px * hw * 0.15, mid[1] + py * hw * 0.15)], fill=255)
            d.line([base, tip], fill=230, width=2)                       # facet edge
        fade = 1 - np.clip((u - 0.65) / 0.35, 0, 1)
        arr = np.asarray(img).astype(np.float32) / 255
        glow = np.asarray(img.filter(ImageFilter.GaussianBlur(14))).astype(np.float32) / 255
        v = (arr * 0.72 + glow * 0.3) * fade   # keep the body red; only the facet edges reach white
        if u > 0.6:   # crack lines through the crystals as they break
            v *= 1 - 0.5 * (tile_noise((F, F), 12, 2, 41) > 0.62) * ((u - 0.6) / 0.4)
        frames.append(ramp(np.clip(v, 0, 1), ICE))
    return frames


if __name__ == "__main__" and os.environ.get("TS_V2"):
    pack("fire_ring", fire_ring())
    pack("fire_burst", fire_burst())
    pack("ice_burst", ice_burst())
    print("v2 ok")
