"""Recolour the great sword's jade HD flipbook sheets into the twin-sword elements: purple fire and red ice.

  python twin_recolor.py        (needs PIL + numpy)

The jade sheets come from one gradient map (tools/gs_vfx16.py), so every pixel is jade at some intensity and some
"whiteness" (min channel / max channel: pure jade ~0.27, the hot core 1.0). Keep both, swap the hue ramp:
  fire: deep violet -> violet -> lilac -> white      ice: crimson -> bright red -> pale pink -> white
Additive sheets (RGB on black) keep their intensity in the colour; alpha sheets (RGBA, colour normalised to max 255)
keep their alpha. In:  assets/vfx/greatsword/hd/gs_<name>_p<k>.png
Out: assets/vfx/twinsword/hd/ts_<name>_<fire|ice>_p<k>.png
"""
import os

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
SRC = os.path.join(HERE, "..", "assets", "vfx", "greatsword", "hd")
OUT = os.path.join(HERE, "..", "assets", "vfx", "twinsword", "hd")
RAMPS = {
    "fire": [(0.0, (104, 28, 236)), (0.45, (170, 88, 255)), (0.75, (232, 186, 255)), (1.0, (255, 248, 255))],
    "ice": [(0.0, (196, 0, 32)), (0.45, (255, 44, 72)), (0.75, (255, 150, 166)), (1.0, (255, 244, 247))],
}
BOTH = ["slash_light_a", "slash_light_m", "slash_heavy_a", "slash_heavy_m", "slash_wind_a", "slash_wind_m",
        "impact_star", "impact_ring", "spark_burst", "x_slash", "burst_sparks", "aoe_ring", "burst_rings",
        "buff_sigil", "spark_spray", "starburst"]
ONLY = {"fire": ["aura_loop", "uprush"], "ice": ["orb_shards", "crack_star"]}


def ramp(w, stops):
    out = np.zeros(w.shape + (3,), np.float32)
    for (a, ca), (b, cb) in zip(stops[:-1], stops[1:]):
        m = (w >= a) & (w <= b)
        t = ((w - a) / max(b - a, 1e-6))[..., None]
        out[m] = (np.array(ca, np.float32) * (1 - t) + np.array(cb, np.float32) * t)[m]
    return out


def recolor(arr, theme):
    rgb = arr[..., :3].astype(np.float32)
    mx = rgb.max(-1)
    mn = rgb.min(-1)
    w = np.clip((mn / np.maximum(mx, 1) - 0.27) / 0.73, 0, 1)
    col = ramp(w, RAMPS[theme])
    if arr.shape[-1] == 4:   # alpha sheet: colour normalised, alpha carries the shape
        return np.dstack([np.clip(col, 0, 255), arr[..., 3]]).astype(np.uint8)
    return np.clip(col * (mx / 255.0)[..., None], 0, 255).astype(np.uint8)   # additive: intensity in the colour


def main():
    os.makedirs(OUT, exist_ok=True)
    jobs = [(n, t) for n in BOTH for t in ("fire", "ice")] + [(n, t) for t, ns in ONLY.items() for n in ns]
    made = 0
    for name, theme in jobs:
        for k in range(4):
            im = Image.open(os.path.join(SRC, "gs_%s_p%d.png" % (name, k)))
            arr = np.asarray(im.convert("RGBA" if im.mode == "RGBA" else "RGB"))
            Image.fromarray(recolor(arr, theme)).save(os.path.join(OUT, "ts_%s_%s_p%d.png" % (name, theme, k)), optimize=True)
            made += 1
    print("sheets", made)


if __name__ == "__main__":
    main()
