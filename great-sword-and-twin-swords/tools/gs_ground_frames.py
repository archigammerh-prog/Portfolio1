"""Full-resolution (1024 px) single-frame alpha textures for the ground decals (GreatSwordVFX "decals").

  python gs_ground_frames.py            (needs PIL + numpy: run without -I)

Ground effects were particle cards with 512 px frames from the 2x2 sheets, up to 22 studs wide: from above they looked
soft/pixelated, and the flat card at 0.05 studs over the floor was partly cut off at low angles. The decals show each
frame on its own 1024 px texture on a thin plate raised off the floor (SurfaceGui), so they stay sharp and whole.
Glow sheets (black background) become alpha with a soft haze cut (keeps more of the glow than the panel cut); alpha
sheets are copied. Empty frames are skipped (the decal shows nothing for them).
Out: assets/vfx/greatsword/ground1k/gs_<name>_fNN.png
"""
import os

import numpy as np
from PIL import Image



class PK:  # bleed() from gs_pack2x2.py (importing that script would run the packer)
    @staticmethod
    def bleed(arr, passes=8):
        rgb = arr[..., :3].astype(np.float32); a = arr[..., 3]
        filled = a > 0
        for _ in range(passes):
            acc = np.zeros_like(rgb); cnt = np.zeros(a.shape, np.float32)
            for dy, dx in ((0, 1), (0, -1), (1, 0), (-1, 0)):
                sh = np.roll(np.roll(rgb, dy, 0), dx, 1); fm = np.roll(np.roll(filled, dy, 0), dx, 1)
                acc += sh * fm[..., None]; cnt += fm
            new = (~filled) & (cnt > 0)
            rgb[new] = acc[new] / cnt[new][:, None]
            filled = filled | new
        return np.dstack([rgb, a]).astype(np.uint8)

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "vfx", "greatsword")
SRC, OUT = os.path.join(ROOT, "hi"), os.path.join(ROOT, "ground1k")
GLOW = ["aoe_ring", "lightning_ring", "whirl_ring", "buff_sigil", "burst_rings"]
ALPHA = ["ground_scorch"]


def glow_alpha(rgb):
    c = rgb.astype(np.float32); m = c.max(axis=2)
    k = np.clip((m - 20) / 180, 0, 1) ** 0.8
    col = np.where(m[..., None] > 0, np.clip(c * 255 / np.maximum(m[..., None], 1), 0, 255), 0)
    return PK.bleed(np.dstack([col, k * 255]).astype(np.uint8))


def main():
    os.makedirs(OUT, exist_ok=True)
    made = 0
    for name in GLOW + ALPHA:
        for k in range(16):
            im = Image.open(os.path.join(SRC, "gs_%s_c%02d.png" % (name, k)))
            if name in GLOW:
                arr = glow_alpha(np.asarray(im.convert("RGB")))
            else:
                arr = PK.bleed(np.asarray(im.convert("RGBA")))
            if arr[..., 3].max() < 6:
                continue
            Image.fromarray(arr, "RGBA").save(os.path.join(OUT, "gs_%s_f%02d.png" % (name, k)), optimize=True)
            made += 1
    print("frames", made)


if __name__ == "__main__":
    main()
