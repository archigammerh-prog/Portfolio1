"""Pack the 2x great sword renders (gs_vfx16.py) into Roblox 4x4 flipbooks.

  python -I gs_pack16.py <vfx dir>        (reads <dir>/ss2/gs_<name>_ss2_r0..3.png)

Writes per effect:
  <dir>/gs_<name>_4x4.png          1024x1024, 256 px frames (Grid4x4). Glow sheets: black background (LightEmission 1).
                                   Dust: RGBA, colours bled under transparent pixels (no dark fringe), LightEmission 0.
  <dir>/previews/gs_<name>.gif     30 fps loop on a dark background, for review
  <dir>/previews/overview.png      every sheet side by side
"""
import glob
import os
import sys

from PIL import Image, ImageChops

root = sys.argv[1]
os.makedirs(f'{root}/previews', exist_ok=True)
BG = (14, 17, 26)
BG_ALPHA = (128, 134, 146)   # mid grey: black ink and white smoke both read on it
ALPHA = {'dust_puff', 'impact_ink', 'ground_break', 'smoke_radial', 'smoke_dir'}


def premul_resize(im, size):
    """RGBA downsample without dark fringes: resize premultiplied colour, then divide by alpha"""
    r, g, b, a = im.split()
    rgb = Image.merge('RGB', (r, g, b))
    pm = ImageChops.multiply(rgb, Image.merge('RGB', (a, a, a)))
    pm = pm.resize(size, Image.LANCZOS)
    a2 = a.resize(size, Image.LANCZOS)
    px, pa = pm.load(), a2.load()
    out = Image.new('RGBA', size)
    po = out.load()
    for y in range(size[1]):
        for x in range(size[0]):
            al = pa[x, y]
            if al > 0:
                c = px[x, y]
                po[x, y] = (min(255, c[0] * 255 // al), min(255, c[1] * 255 // al), min(255, c[2] * 255 // al), al)
    return out


def bleed(im, passes=6):
    """fill colour under transparent pixels from opaque neighbours (alpha untouched)"""
    w, h = im.size
    px = im.load()
    for _ in range(passes):
        upd = []
        for y in range(h):
            for x in range(w):
                if px[x, y][3] == 0:
                    acc, n = [0, 0, 0], 0
                    for dx, dy in ((1, 0), (-1, 0), (0, 1), (0, -1)):
                        xx, yy = x + dx, y + dy
                        if 0 <= xx < w and 0 <= yy < h and (px[xx, yy][3] > 0 or px[xx, yy][:3] != (0, 0, 0)):
                            c = px[xx, yy]; acc[0] += c[0]; acc[1] += c[1]; acc[2] += c[2]; n += 1
                    if n:
                        upd.append((x, y, (acc[0] // n, acc[1] // n, acc[2] // n, 0)))
        for x, y, c in upd:
            px[x, y] = c
    return im


names = sorted({os.path.basename(f)[3:-len('_ss2_r0.png')] for f in glob.glob(f'{root}/ss2/gs_*_ss2_r0.png')})
thumbs = []
for name in names:
    rows = [Image.open(f'{root}/ss2/gs_{name}_ss2_r{r}.png') for r in range(4)]
    alpha = name in ALPHA
    mode = 'RGBA' if alpha else 'RGB'
    rows = [im.convert(mode) for im in rows]
    fs = rows[0].size[1]
    frames = []
    for k in range(16):
        cell = rows[k // 4].crop(((k % 4) * fs, 0, (k % 4) * fs + fs, fs))
        frames.append(premul_resize(cell, (256, 256)) if alpha else cell.resize((256, 256), Image.LANCZOS))
    sheet = Image.new(mode, (1024, 1024))
    for k, fr in enumerate(frames):
        sheet.paste(fr, ((k % 4) * 256, (k // 4) * 256))
    if alpha:
        sheet = bleed(sheet)
    sheet.save(f'{root}/gs_{name}_4x4.png')
    # border check: the 3 px frame border must stay dark/empty or the next frame shows a bleed
    border = 0
    for k, fr in enumerate(frames):
        g = fr.convert('L') if not alpha else fr.split()[3]
        px = g.load()
        for i in range(256):
            for j in (0, 1, 2, 253, 254, 255):
                border += (px[i, j] > 12) + (px[j, i] > 12)
    lit = []
    for fr in frames:
        g = fr.convert('L') if not alpha else fr.split()[3]
        lit.append(sum(1 for v in g.getdata() if v > 20))
    gif = []
    for fr in frames:
        bg = Image.new('RGB', (256, 256), BG_ALPHA if alpha else BG)
        if alpha:
            bg.paste(fr, (0, 0), fr)
        else:
            bg = ImageChops.add(bg, fr)
        gif.append(bg)
    gif[0].save(f'{root}/previews/gs_{name}.gif', save_all=True, append_images=gif[1:], duration=33, loop=0)
    th = Image.new('RGB', (1024, 1024), BG_ALPHA if alpha else BG)
    if alpha:
        th.paste(sheet, (0, 0), sheet)
    else:
        th = ImageChops.add(th, sheet)
    thumbs.append((name, th.resize((512, 512), Image.LANCZOS)))
    print(f'{name:14} border px {border:5}  lit/frame {lit}')

if thumbs:
    cols = 4
    ov = Image.new('RGB', (cols * 520, ((len(thumbs) + cols - 1) // cols) * 520), (30, 30, 30))
    for i, (n, t) in enumerate(thumbs):
        ov.paste(t, ((i % cols) * 520 + 4, (i // cols) * 520 + 4))
    ov.save(f'{root}/previews/overview.png')
