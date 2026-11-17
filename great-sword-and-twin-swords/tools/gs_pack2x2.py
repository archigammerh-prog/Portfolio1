"""Pack the 1024 px great sword frames (gs_vfx16.py, GS_SS=4) into sharp Roblox flipbooks.

  python gs_pack2x2.py <vfx dir>          (reads <dir>/hi/gs_<name>_cNN.png; needs PIL + numpy, so no -I)

Roblox caps a texture at 1024 px, so 16 frames of 512 px are split into four 2x2 sheets played back to back
(4 chained emitters / 4 panel images): <dir>/hd/gs_<name>_p0..p3.png. Glow sheets are black-background
(LightEmission 1); ALPHA sheets are real RGBA (premultiplied downsample, colour bled under empty pixels).
PANEL sheets also get alpha versions for SurfaceGui panels (alpha = brightest channel with the low haze cut) and
per-frame mirrors for the panel's back face: gs_<name>_a_p*.png, gs_<name>_m_p*.png.
Previews: <dir>/hd/previews/gs_<name>.gif and overview.png.
"""
import glob
import os
import sys

import numpy as np
from PIL import Image

root = sys.argv[1]
src, out = f"{root}/hi", f"{root}/hd"
os.makedirs(f"{out}/previews", exist_ok=True)
ALPHA = {'impact_ink', 'ground_break', 'smoke_radial', 'smoke_dir', 'ground_scorch', 'rsmoke_radial', 'rsmoke_dir'}
PANEL = {'slash_light', 'slash_heavy', 'slash_wind'}
SKIP = {'dust_puff'}
BG, BG_ALPHA = (12, 16, 20), (128, 134, 146)


def down_alpha(im):
    a = np.asarray(im.convert("RGBA")).astype(np.float32) / 255
    pm = a[..., :3] * a[..., 3:4]
    pm_img = Image.fromarray((pm * 255).astype(np.uint8)).resize((512, 512), Image.LANCZOS)
    al = Image.fromarray((a[..., 3] * 255).astype(np.uint8)).resize((512, 512), Image.LANCZOS)
    pmv = np.asarray(pm_img).astype(np.float32); av = np.asarray(al).astype(np.float32)
    rgb = np.where(av[..., None] > 0, np.clip(pmv * 255 / np.maximum(av[..., None], 1), 0, 255), 0)
    return np.dstack([rgb, av]).astype(np.uint8)


def bleed(arr, passes=8):
    """fill colour under transparent pixels from neighbours (alpha untouched), avoids dark fringes"""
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


def to_panel_alpha(rgb):
    """black-background glow -> alpha: alpha = brightest channel with the low haze cut, colour divided by it"""
    c = rgb.astype(np.float32); m = c.max(axis=2)
    k = np.clip((m - 34) / 190, 0, 1) ** 0.85
    col = np.where(m[..., None] > 0, np.clip(c * 255 / np.maximum(m[..., None], 1), 0, 255), 0)
    return bleed(np.dstack([col, k * 255]).astype(np.uint8))


def sheets(frames, mode):
    res = []
    for p in range(4):
        sh = Image.new(mode, (1024, 1024))
        for j in range(4):
            fr = frames[p * 4 + j]
            sh.paste(Image.fromarray(fr, mode), ((j % 2) * 512, (j // 2) * 512))
        res.append(sh)
    return res


names = sorted({os.path.basename(f)[3:-len('_c00.png')] for f in glob.glob(f"{src}/gs_*_c00.png")} - SKIP)
thumbs = []
for name in names:
    cells = [Image.open(f"{src}/gs_{name}_c{k:02d}.png") for k in range(16)]
    alpha = name in ALPHA
    if alpha:
        frames = [bleed(down_alpha(c)) for c in cells]
        mode = "RGBA"
    else:
        frames = [np.asarray(c.convert("RGB").resize((512, 512), Image.LANCZOS)) for c in cells]
        mode = "RGB"
    for p, sh in enumerate(sheets(frames, mode)):
        sh.save(f"{out}/gs_{name}_p{p}.png")
    if name in PANEL:
        af = [to_panel_alpha(f) for f in frames]
        mf = [np.ascontiguousarray(f[:, ::-1]) for f in af]
        for p, sh in enumerate(sheets(af, "RGBA")):
            sh.save(f"{out}/gs_{name}_a_p{p}.png")
        for p, sh in enumerate(sheets(mf, "RGBA")):
            sh.save(f"{out}/gs_{name}_m_p{p}.png")
    # checks: lit pixels on the 4 px frame border must be 0 (no bleed into the next frame)
    border = 0
    for f in frames:
        v = f[..., 3] if alpha else f.max(axis=2)
        border += int((v[:4] > 12).sum() + (v[-4:] > 12).sum() + (v[:, :4] > 12).sum() + (v[:, -4:] > 12).sum())
    gif = []
    for f in frames:
        bg = Image.new("RGB", (512, 512), BG_ALPHA if alpha else BG)
        if alpha:
            im = Image.fromarray(f, "RGBA"); bg.paste(im, (0, 0), im)
        else:
            bg = Image.fromarray(np.clip(np.asarray(bg).astype(np.int32) + f.astype(np.int32), 0, 255).astype(np.uint8))
        gif.append(bg.resize((256, 256), Image.LANCZOS))
    gif[0].save(f"{out}/previews/gs_{name}.gif", save_all=True, append_images=gif[1:], duration=33, loop=0)
    thumbs.append((name, gif[5]))
    print(f"{name:14} border {border}")

cols = 6
ov = Image.new("RGB", (cols * 260, ((len(thumbs) + cols - 1) // cols) * 260), (30, 30, 30))
for i, (n, t) in enumerate(thumbs):
    ov.paste(t, ((i % cols) * 260 + 2, (i // cols) * 260 + 2))
ov.save(f"{out}/previews/overview.png")
