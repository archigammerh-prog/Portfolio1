"""Great sword VFX flipbooks: 4x4 sheets (16 frames, 256 px cells, 1024x1024) drawn in PhotoCraft (headless).

Built on the vault's Seer pipeline (Roblox 3D Vault/Tools/seer_vfx32.py): shapes are polygons per frame and per
intensity layer; PhotoCraft fills them (one path per frame), blurs the glow layers and maps intensity to ONE steel-blue
palette with a Gradient Map, so every sheet matches. Hot impact parts sit above the map in red-orange.
Dust is an alpha sheet (transparent background, real grey colours, LightEmission 0 in Roblox).
Drawn at 2x (512 px cells, one row of 4 frames per document), downsampled with gs_pack16.py.
Rules: vault notes "Sword slash shape rules", "Studio combat VFX style", "Getting 2D flipbooks into Roblox".

  python -I gs_vfx16.py <effect|all> <steps_dir> [rel_export_dir]
"""
import json
import math
import os
import random
import sys

sys.path.insert(0, r"C:\Users\Archi\Documents\Roblox 3D Vault\Tools")
from seer_vfx32 import (Arc, TAU, area, circle, clamp, crescent_pieces, ein, ellipse, eout, kite, lerp, pol,  # noqa: E402
                        prof, ramp, star4, stroke, zigzag)

N, COLS, ROWS, CELL = 16, 4, 4, 256
SS = int(os.environ.get('GS_SS', '4'))   # draw scale: 4 -> 1024 px per frame (packed to 512 px frames)
C = 128.0

# steel-blue great sword ramp: navy ink -> steel body -> white edge
MAP = [[0, '#000000'], [0.08, '#03120d'], [0.2, '#07281d'], [0.33, '#0c4632'], [0.45, '#136b4d'],   # jade ramp
       [0.57, '#1d9470'], [0.68, '#33c495'], [0.8, '#79ebbf'], [0.9, '#c3fbe2'], [1, '#f5fffa']]
GLOW_LAYERS = [  # name, fill, blur, opacity, above_map
    ('haze', '#ffffff', 22, 0.42, False), ('glow', '#ffffff', 11, 0.62, False), ('soft', '#ffffff', 5, 0.85, False),
    ('body', '#b8b8b8', 0, 1.0, False), ('core', '#ffffff', 0, 1.0, False),
    ('rglow', '#19d48e', 10, 0.8, True), ('rbody', '#9ff7cf', 0, 1.0, True), ('rcore', '#f6fffb', 0, 1.0, True)]
INK_LAYERS = [  # alpha: black impact-frame ink with a faint navy halo
    ('inkhalo', '#0b1020', 4, 0.55, False), ('ink', '#040508', 0, 1.0, False), ('inkhi', '#2a3346', 0, 1.0, False)]
GROUND_LAYERS = [  # alpha, top-down: shadowed crater, black fractures, lifted rock plates
    ('gshadow', '#000000', 7, 0.5, False), ('crack', '#030304', 0, 1.0, False), ('rockline', '#050608', 0, 1.0, False),
    ('rock', '#767b86', 0, 1.0, False), ('rockhi', '#a9aeb8', 0, 1.0, False)]
SMOKE_LAYERS = [  # alpha, toon smoke from the vault reference: flat white puffs, flat grey shadow lobes, hard edges
    ('swhite', '#f2f4f8', 0, 1.0, False), ('sgrey', '#9da3ae', 0, 1.0, False)]
DUST_LAYERS = [  # alpha sheet: real colours, no map
    ('dshadow', '#4b5060', 3, 1.0, False), ('dbody', '#8a90a0', 3, 1.0, False), ('dlight', '#cdd1db', 4, 0.85, False)]


def frame():
    return {}


def add(F, layer, poly):
    if poly:
        F.setdefault(layer, []).append(poly)


# ------------------------------------------------------------------ slashes
def _strand(F, arc, k, g_end, d0, d1, off, w, t0, t1, peak=0.65):
    """thin strand riding the slash: grows with the sweep, retreats from the tail while it fades"""
    g = eout(ramp(k, 0, g_end)); d = ramp(k, d0, d1)
    if d >= 1:
        return
    a = t0 + (t1 - t0) * d; b = t0 + (t1 - t0) * g
    if b - a > 0.03:
        add(F, 'body', arc.band(a, b, lambda u: w * (1 - d) * prof(u, peak, 1.1), off))
        add(F, 'glow', arc.band(a, b, lambda u: w * (1 - d) * prof(u, peak) + 4, off - 2))


def _chips(F, arc, k, seed, n, k0, k1, spread=40):
    jr = random.Random(seed)
    specs = [(jr.uniform(0.82, 1.0), jr.uniform(0.3, 1.0), jr.uniform(0, TAU), jr.uniform(-0.4, 0.4)) for _ in range(n)]
    for i, (t, v, rot0, side) in enumerate(specs):
        age = ramp(k, k0 + i * 0.4, k1)
        if not (0 < age < 1):
            continue
        p = arc.p(t, -6 - spread * v * eout(age))
        q = arc.p(min(1.0, t + 0.04), -6 - spread * v * eout(age))
        ang = math.atan2(q[1] - p[1], q[0] - p[0]) + side
        s = (6 * (1 - age) + 1) * (0.6 + 0.6 * v)
        add(F, 'body', kite(p[0], p[1], ang, -s, s * 1.6, s * 0.55 + 0.6, 0.4))
        add(F, 'glow', circle(p[0], p[1], s * 1.2 + 2))


def _edge_sheen(F, arc, k, sweep, hold, W, peak):
    """soft bright band along the outer edge: shades the body from the white edge into the steel"""
    if k > hold + 1:
        return
    g = eout((k + 1) / (sweep + 1)) if k <= sweep else 1.0
    sc = (0.55 + 0.45 * g) * (1 - 0.5 * ramp(k, hold, hold + 1))
    add(F, 'soft', arc.band(0.04, g, lambda u: W * 0.4 * sc * prof(u, peak, 1.1), 1.5))


def fx_slash_light(k, S):
    """M1 crescent: head on the right, arc convex upward, swing left -> right"""
    arc = Arc(C, C + 46, 110, math.radians(196), math.radians(348), sx=1.0, sy=0.84, tilt=math.radians(-8), drift=0.14)
    if 'cuts' not in S:
        r = random.Random(11); S['cuts'] = [0.0] + sorted(r.uniform(0.12, 0.9) for _ in range(5)) + [1.0]
    F = crescent_pieces(arc, k, 2, 6, 14, 50, S, peak=0.7, seed=11)
    F = {l: [p for p in v if p] for l, v in F.items()}
    _edge_sheen(F, arc, k, 2, 6, 50, 0.7)
    _strand(F, arc, k, 3, 5, 12, -11, 4.5, 0.18, 0.96)
    _strand(F, arc, k, 3, 4, 10, 30, 3.0, 0.35, 0.88)
    _chips(F, arc, k, 21, 6, 2, 11)
    if 1 <= k <= 4:   # glint at the head
        h = arc.p(0.985, 2); s = 16 * math.sin(math.pi * (k - 0.5) / 4)
        F.setdefault('core', []).extend(p for p in star4(h[0], h[1], s, 2.6, 0.35) if p)
        add(F, 'glow', circle(h[0], h[1], s * 0.9))
    return F


def fx_slash_heavy(k, S):
    """finisher crescent: thicker, outer shock filament, haze, debris"""
    arc = Arc(C, C + 50, 112, math.radians(180), math.radians(356), sx=1.0, sy=0.88, tilt=math.radians(-6), drift=0.16)
    if 'cuts' not in S:
        r = random.Random(37); S['cuts'] = [0.0] + sorted(r.uniform(0.12, 0.9) for _ in range(5)) + [1.0]
    F = crescent_pieces(arc, k, 2, 7, 14, 66, S, peak=0.68, seed=37)
    F = {l: [p for p in v if p] for l, v in F.items()}
    _edge_sheen(F, arc, k, 2, 7, 66, 0.68)
    push = 8 * ramp(k, 2, 10)   # the shock filament runs ahead outward
    _strand(F, arc, k, 3, 6, 13, -17 - push, 5.0, 0.12, 0.97)
    _strand(F, arc, k, 4, 6, 12, -31 - push * 1.4, 3.0, 0.3, 0.92)
    _strand(F, arc, k, 3, 5, 11, 46, 3.5, 0.4, 0.9)
    if k <= 9:
        g = eout(ramp(k, 0, 3)) * (1 - ramp(k, 5, 9))
        add(F, 'haze', arc.band(0.1, 1.0, lambda u: 70 * g * prof(u, 0.7), -10))
    _chips(F, arc, k, 53, 9, 2, 12, spread=58)
    if 1 <= k <= 5:
        h = arc.p(0.985, 3); s = 24 * math.sin(math.pi * (k - 0.5) / 5)
        F.setdefault('core', []).extend(p for p in star4(h[0], h[1], s, 3.4, 0.3) if p)
        add(F, 'glow', circle(h[0], h[1], s))
    return F


# ------------------------------------------------------------------ impacts
def fx_impact_star(k, S):
    """hit: white-hot centre, red-orange star spikes, needle cross flare, embers"""
    r0 = random.Random(101)
    if 'sp' not in S:
        S['sp'] = [(i * TAU / 9 + r0.uniform(-0.25, 0.25), r0.uniform(62, 88) * (1.35 if i in (1, 5) else 1), r0.uniform(13, 21)) for i in range(9)]
        S['deb'] = [(r0.uniform(0, TAU), r0.uniform(0.7, 1.3), r0.uniform(2, 4)) for _ in range(16)]
    F = {}
    g = eout(ramp(k, 0, 3)); d = ramp(k, 5, 14); jr = random.Random(k)
    rc = (12 + 17 * g) * (1 - d) ** 1.6
    add(F, 'core', circle(C, C, rc))
    if rc > 0.5:
        add(F, 'glow', circle(C, C, rc * 1.8 + 4))
    if k < 5:
        add(F, 'haze', circle(C, C, 56 * g * (1 - ramp(k, 2, 5))))
    for i, (a, L, w) in enumerate(S['sp']):
        if d >= 1:
            break
        a += jr.uniform(-0.03, 0.03)
        b0 = 5 + 50 * d ** 1.2; b1 = 10 + L * g * (1 + 0.3 * d)
        ww = w * (1 - d) ** 1.3
        add(F, 'rbody', kite(C, C, a, b0, b1, ww)); add(F, 'rglow', kite(C, C, a, b0 - 4, b1 + 7, ww * 1.8 + 4))
        if d < 0.55:
            add(F, 'rcore', kite(C, C, a, b0, b0 + (b1 - b0) * 0.6, ww * 0.4))
    if k <= 4:   # needle cross flare
        s = 118 * eout(ramp(k, 0, 1.5)) * (1 - ramp(k, 2, 5))
        for p in star4(C, C, s, 4.5 * (1 - ramp(k, 2, 5)) + 1, math.radians(18), 0.55):
            add(F, 'core', p)
    for a, v, w in S['deb']:
        age = ramp(k, 1, 13)
        if 0 < age < 1:
            rr = 22 + 92 * v * eout(age); ln = 13 * (1 - age)
            add(F, 'rbody', kite(C, C, a, rr, rr + ln, w * (1 - age) + 0.8, 0.5))
    return F


def fx_impact_ring(k, S):
    """shock ring with gaps + radial speed lines (blue-white)"""
    F = {}
    if k <= 2:
        add(F, 'soft', circle(C, C, 28 * (1 - k / 3) + 6)); add(F, 'haze', circle(C, C, 52 * (1 - k / 3)))
    for j, (delay, wmax, gapseed) in enumerate(((0, 9, 3), (2, 5, 8))):
        age = (k - delay) / 11.0
        if not (0 <= age < 1):
            continue
        R = 14 + 102 * eout(age); w = wmax * (1 - age) ** 1.2 + 1.0
        jr = random.Random(gapseed); cuts = sorted(jr.uniform(0, 1) for _ in range(3))
        gap = 0.02 + 0.09 * age; spin = jr.uniform(0, TAU)
        bounds = cuts + [cuts[0] + 1]
        for s in range(3):
            arc = Arc(C, C, R, TAU * (bounds[s] + gap / 2) + spin, TAU * (bounds[s + 1] - gap / 2) + spin)
            add(F, 'body', arc.band(0, 1, lambda u: w * prof(u, 0.5, 0.35)))
            add(F, 'glow', arc.band(0, 1, lambda u: w * 1.6 + 4, -3))
            if age < 0.45:
                add(F, 'core', arc.band(0.1, 0.9, lambda u: w * 0.32 * prof(u, 0.5, 0.5), w * 0.35))
    r = random.Random(404)
    for i in range(16):
        a = r.uniform(0, TAU); st = r.uniform(0, 3); life = r.uniform(6, 9); v = r.uniform(0.7, 1.2)
        age = (k - st) / life
        if 0 <= age < 1:
            rr = 30 + 90 * v * eout(age); ln = 34 * (1 - age) * v + 4
            add(F, 'body', kite(C, C, a, rr - ln, rr, 2.6 * (1 - age) + 0.6, 0.7))
            add(F, 'glow', kite(C, C, a, rr - ln, rr + 3, 5 * (1 - age) + 2, 0.7))
    return F


def fx_spark_burst(k, S):
    """clash sparks: flare star, sparks, zigzag crackles, twinkles"""
    if 'p' not in S:
        r = random.Random(606)
        S['p'] = [(r.uniform(0, TAU), r.uniform(55, 112), r.uniform(0, 3), r.uniform(6, 11), r.choice('dssszs'), r.uniform(2.2, 4.4), r.random()) for _ in range(30)]
    F = {}
    if k <= 4:
        s = 70 * eout(ramp(k, 0, 1.2)) * (1 - ramp(k, 1.5, 4.5))
        for p in star4(C, C, s, 5 * (1 - ramp(k, 1.5, 4.5)) + 1, 0.0, 1.0):
            add(F, 'core', p)
        add(F, 'glow', circle(C, C, s * 0.45 + 4)); add(F, 'haze', circle(C, C, 46 * (1 - ramp(k, 0, 4))))
    for a, v, st, life, kind, sz, ph in S['p']:
        age = (k - st) / life
        if not (0 <= age < 1):
            continue
        rr = 10 + v * eout(age); x, y = pol(C, C, rr, a); f = (1 - age)
        if kind == 'd':
            add(F, 'core', circle(x, y, sz * f * 0.55 + 0.4)); add(F, 'glow', circle(x, y, sz * f * 1.8 + 2))
        elif kind == 's':
            add(F, 'core', kite(C, C, a, rr - 26 * f, rr, sz * f + 0.6, 0.65)); add(F, 'glow', kite(C, C, a, rr - 20 * f, rr + 2, sz * f * 2 + 2, 0.6))
        else:
            jr = random.Random(int(ph * 1e6) + k)
            p0 = pol(C, C, rr - 16 * f, a); p1 = pol(C, C, rr + 2, a)
            path = zigzag(p0[0], p0[1], p1[0], p1[1], 4, 4 * f + 1, jr)
            add(F, 'body', stroke(path, [0, 2.4 * f + 0.6, 2.4 * f + 0.6, 1.6 * f + 0.4, 0]))
            add(F, 'glow', stroke(path, [3, 5, 5, 4, 3]))
    for i in range(4):
        t = (k - 2 - 2 * i) / 6
        if 0 <= t < 1:
            x, y = pol(C, C, 44 + 14 * i, i * 2.3 + 0.6); s = 10 * math.sin(math.pi * t)
            for p in star4(x, y, s, 2.0, 0.2):
                add(F, 'core', p)
            add(F, 'glow', circle(x, y, s * 0.8))
    return F


# ------------------------------------------------------------------ ground (top-down cards, laid flat)
def fx_ground_crack(k, S):
    """slam: glowing cracks race out, a shock ring, a crater flash; then the cracks cool and close"""
    if 'cr' not in S:
        r = random.Random(707); cr = []
        for i in range(9):
            a = i * TAU / 9 + r.uniform(-0.2, 0.2); L = r.uniform(62, 112)
            pts = [(C + math.cos(a) * 8, C + math.sin(a) * 8)]
            n = 6
            for j in range(1, n + 1):
                rr = 8 + (L - 8) * j / n; aa = a + r.uniform(-0.22, 0.22)
                pts.append((C + math.cos(aa) * rr, C + math.sin(aa) * rr))
            br = []
            for _ in range(2):
                j = r.randint(2, 4); ba = a + r.choice((-1, 1)) * r.uniform(0.45, 0.8); bl = r.uniform(16, 32)
                p = pts[j]; br.append((j, [p, (p[0] + math.cos(ba) * bl * 0.5 + r.uniform(-3, 3), p[1] + math.sin(ba) * bl * 0.5 + r.uniform(-3, 3)),
                                          (p[0] + math.cos(ba) * bl, p[1] + math.sin(ba) * bl)]))
            cr.append((pts, br, r.uniform(3.5, 5.5)))
        S['cr'] = cr
    F = {}
    grow = eout(ramp(k, 0, 3)); cool = ramp(k, 8, 15)
    if cool >= 1:
        return F
    for pts, br, w0 in S['cr']:
        n = max(2, int(round(len(pts) * grow)))
        path = pts[:n]
        if len(path) >= 2:
            ws = [w0 * (1 - cool) * (1 - 0.8 * i / (len(path) - 1)) for i in range(len(path))]
            ws[-1] = 0
            add(F, 'body', stroke(path, ws))
            add(F, 'glow', stroke(path, [w * 2.2 + 3 * (1 - cool) for w in ws]))
            if k <= 7:
                add(F, 'core', stroke(path, [w * 0.35 for w in ws]))
        for j, b in br:
            if j < n - 1 and k >= 2:
                bw = w0 * 0.55 * (1 - cool)
                add(F, 'body', stroke(b, [bw, bw * 0.6, 0])); add(F, 'glow', stroke(b, [bw * 2 + 2, bw + 2, 1]))
    if k <= 9:   # shock ring
        age = ramp(k, 0, 9); R = 20 + 100 * eout(age); w = 7 * (1 - age) + 1
        arc = Arc(C, C, R, 0, TAU * 0.999)
        add(F, 'body', arc.band(0, 1, lambda u: w))
        add(F, 'glow', arc.band(0, 1, lambda u: w * 1.8 + 4, -3))
    if k <= 6:
        g = 1 - ramp(k, 1, 6)
        add(F, 'soft', circle(C, C, 22 * g + 4)); add(F, 'haze', circle(C, C, 50 * g))
        add(F, 'core', circle(C, C, 9 * g))
    return F


def fx_whirl_ring(k, S):
    """tornado wind ring seen from above: four comma arcs spinning, strands, inner haze"""
    F = {}
    spin = math.radians(-26 * k)
    g = eout(ramp(k, 0, 3)); d = ramp(k, 9, 15)
    if d >= 1:
        return F
    for i in range(4):
        a0 = spin + i * TAU / 4
        R = 86 + 6 * math.sin(i * 1.7) + 10 * d
        arc = Arc(C, C, R, a0, a0 + math.radians(78 * g + 6), drift=-0.18)
        wmax = 17 * (1 - d) ** 1.2
        add(F, 'body', arc.band(0, 1, lambda u: wmax * prof(u, 0.8, 1.1)))
        add(F, 'glow', arc.band(0, 1, lambda u: wmax * prof(u, 0.8) * 1.3 + 4, -3))
        if d < 0.5:
            add(F, 'core', arc.band(0.25, 1, lambda u: wmax * 0.24 * prof(u, 0.8), 0.6))
        inner = Arc(C, C, R * 0.62, a0 + 0.9, a0 + 0.9 + math.radians(60 * g + 4))
        add(F, 'body', inner.band(0, 1, lambda u: 5 * (1 - d) * prof(u, 0.75, 1.1)))
        add(F, 'glow', inner.band(0, 1, lambda u: 5 * (1 - d) * prof(u, 0.75) + 3, -2))
    add(F, 'haze', circle(C, C, 64 * g * (1 - d)))
    return F


def fx_buff_sigil(k, S):
    """buff circle on the ground: rings draw in, ticks + hexagram, flash, then breaks outward"""
    F = {}
    g = eout(ramp(k, -1, 5)); d = ramp(k, 10, 15); flash = 1 + 0.6 * math.exp(-((k - 7.5) ** 2) / 1.2)
    if d >= 1:
        return F
    rot = math.radians(3 * k)
    if d <= 0:
        outer = Arc(C, C, 108, rot, rot + TAU * 0.999 * g)
        add(F, 'body', outer.band(0, 1, lambda u: 4.5 * flash))
        add(F, 'glow', outer.band(0, 1, lambda u: 9 * flash + 3, -3))
        add(F, 'core', outer.band(0, 1, lambda u: 1.4 * flash, 1.6))
        inner = Arc(C, C, 84, -rot * 2, -rot * 2 - TAU * 0.999 * eout(ramp(k, 1, 6)))
        add(F, 'body', inner.band(0, 1, lambda u: 2.6 * flash)); add(F, 'glow', inner.band(0, 1, lambda u: 6 * flash + 2, -2))
        nt = int(24 * eout(ramp(k, 2, 6)))
        for i in range(nt):
            a = rot + i * TAU / 24
            add(F, 'body', kite(C, C, a, 88, 102 if i % 3 else 106, 2.4 * flash, 0.5))
        h = eout(ramp(k, 3, 7))
        if h > 0:
            for tri in (0, 1):
                pts = [pol(C, C, 78, -math.pi / 2 + tri * math.pi / 3 + j * TAU / 3 - rot) for j in range(3)]
                for a, b in zip(pts, pts[1:] + pts[:1]):
                    m = (lerp(a[0], b[0], h), lerp(a[1], b[1], h))
                    add(F, 'body', stroke([a, m], [2.4 * flash, 2.4 * flash])); add(F, 'glow', stroke([a, m], [6, 6]))
        add(F, 'soft', circle(C, C, 20 * g * flash)); add(F, 'haze', circle(C, C, 70 * g * (flash - 0.6)))
    else:   # break into arcs drifting outward
        for i in range(8):
            life = 0.55 + 0.45 * ((i * 5) % 8) / 8
            if d >= life:
                continue
            a0 = rot + i * TAU / 8 + 0.06
            arc = Arc(C, C, 108 + 14 * d, a0, a0 + TAU / 8 - 0.12)
            w = 4.5 * (1 - d / life)
            add(F, 'body', arc.band(0, 1, lambda u: w * prof(u, 0.5, 0.5))); add(F, 'glow', arc.band(0, 1, lambda u: w * 2 + 3, -3))
    return F


# ------------------------------------------------------------------ motion
def fx_uprush(k, S):
    """launcher / buff cast: streaks shooting up from a ground flash"""
    F = {}
    if k <= 4:
        g = 1 - ramp(k, 1, 4)
        add(F, 'soft', ellipse(C, C + 96, 54 * g + 8, 12 * g + 3)); add(F, 'haze', ellipse(C, C + 90, 80 * g, 26 * g))
        add(F, 'core', ellipse(C, C + 96, 30 * g + 2, 4 * g + 1))
    r = random.Random(808)
    for i in range(22):
        x = C + r.uniform(-78, 78) * (0.35 + 0.65 * abs(math.sin(i * 1.3))); st = r.uniform(0, 4); life = r.uniform(5, 9)
        age = (k - st) / life
        if 0 <= age < 1:
            y = C + 96 - 190 * eout(age); ln = min(64 * (1 - age) + 10, max(4.0, C + 102 - y)); w = 6.5 * (1 - age) + 1
            add(F, 'body', kite(x, y, math.pi / 2, 0, ln, w, 0.12))
            add(F, 'glow', kite(x, y, math.pi / 2, -4, ln + 6, w * 2 + 3, 0.12))
            if age < 0.4:
                add(F, 'core', kite(x, y, math.pi / 2, 0, ln * 0.5, w * 0.4, 0.12))
    for i in range(10):
        st = r.uniform(1, 8); age = (k - st) / 6
        if 0 <= age < 1:
            x = C + r.uniform(-70, 70); y = C + 90 - 160 * eout(age) * r.uniform(0.6, 1)
            add(F, 'core', circle(x, y, 2.4 * (1 - age) + 0.6)); add(F, 'glow', circle(x, y, 6 * (1 - age) + 2))
    return F


def fx_dash_lines(k, S):
    """dodge / roll speed lines streaming backward (to the left)"""
    F = {}
    r = random.Random(909)
    for i in range(22):
        y = C + r.uniform(-80, 80) * (0.3 + 0.7 * abs(math.sin(i * 2.7))); st = r.uniform(-1, 6); life = r.uniform(5, 8)
        L = r.uniform(50, 110); w = r.uniform(2.4, 7)
        age = (k - st) / life
        if 0 <= age < 1:
            x = C + 10 - 95 * eout(age)   # head runs left, tail trails to the right
            f = math.sin(math.pi * clamp(age * 1.2)) ** 0.7
            add(F, 'body', kite(x, y, 0.0, -6 * f, L * f, w * (1 - age * 0.5), 0.15))
            add(F, 'glow', kite(x, y, 0.0, -10 * f, L * f + 8, w * 2.2 + 3, 0.15))
            if age < 0.55 and w > 4:
                add(F, 'core', kite(x, y, 0.0, -4 * f, L * f * 0.55, w * 0.38, 0.15))
    return F


def fx_aura_loop(k, S):
    """buff blade aura (loop): flame wisps and motes rising; every motion repeats exactly over 16 frames"""
    F = {}
    for i in range(8):
        ph = (i * 0.618) % 1
        age = (k / N + ph) % 1
        x0 = C + (i - 3.5) * 21
        sway = 12 * math.sin(TAU * (age + i * 0.37))
        y = C + 104 - 150 * age
        h = 92 * math.sin(math.pi * age) + 8; w = 22 * math.sin(math.pi * age) ** 0.8 + 1.5
        path = [(x0 + sway * (1 - j / 6) + 5 * math.sin(TAU * age + j * 0.6), y - h * j / 6) for j in range(7)]
        ws = [w * prof(1 - j / 6, 0.35, 0.9) for j in range(7)]
        ws[0] = w * 0.5
        add(F, 'body', stroke(path, ws))
        add(F, 'glow', stroke(path, [x * 1.8 + 4 for x in ws]))
        if 0.15 < age < 0.7:
            add(F, 'core', stroke(path[:4], [x * 0.3 for x in ws[:4]]))
    for i in range(10):
        age = (k / N + i * 0.29) % 1
        x = C + 70 * math.sin(i * 2.1) + 6 * math.sin(TAU * age * 2 + i)
        y = C + 96 - 210 * age
        s = 3 * math.sin(math.pi * age) + 0.4
        add(F, 'core', circle(x, y, s)); add(F, 'glow', circle(x, y, s * 2.6 + 2))
    add(F, 'haze', ellipse(C, C + 20, 76, 96))
    return F


# ------------------------------------------------------------------ dust (alpha sheet)
def fx_dust_puff(k, S):
    """toon dust: shaded puffs pushed out and up, then eaten by growing holes"""
    if 'p' not in S:
        r = random.Random(1001)
        S['p'] = [(r.uniform(-2.6, -0.5), r.uniform(28, 74), r.uniform(18, 32), r.uniform(0, 1.5)) for _ in range(9)]
        S['h'] = [(r.randrange(9), r.uniform(-0.6, 0.6), r.uniform(-0.6, 0.6), r.uniform(5, 9)) for _ in range(16)]
    F = {}
    d = ramp(k, 5, 15)
    if d >= 1:
        return F
    cs = []
    for a, v, R, st in S['p']:
        age = ramp(k, st, 13)
        x = C + math.cos(a) * v * (0.25 + 0.75 * eout(age)) * 1.3
        y = C + 30 + math.sin(a) * v * (0.25 + 0.75 * eout(age)) - 18 * age
        rr = R * (0.45 + 0.75 * eout(ramp(k, st, st + 5))) * (1 - 0.35 * d)
        cs.append((x, y, rr))
        add(F, 'dshadow', circle(x, y + rr * 0.16, rr))
        add(F, 'dbody', circle(x, y - rr * 0.05, rr * 0.9))
        add(F, 'dlight', circle(x - rr * 0.28, y - rr * 0.32, rr * 0.48))
    for j, ox, oy, h0 in S['h']:   # holes grow from inside the puffs
        x, y, rr = cs[j]
        hr = rr * (0.15 + 1.0 * ein(d)) * (h0 / 9)
        if d > 0 and hr > 1:
            add(F, 'sub', circle(x + ox * rr, y + oy * rr, hr))
    return F


# ------------------------------------------------------------------ black ground-breaking pieces (alpha sheets)
def _jag(cx, cy, r, n, rough, rng, rot=0.0):
    """irregular blob: n points at radius r * (1 +- rough)"""
    return [pol(cx, cy, r * (1 + rng.uniform(-rough, rough)), rot + TAU * i / n) for i in range(n)]


def fx_impact_ink(k, S):
    """impact-frame ink: a black blot with jagged spikes, breaking into flying shards (reads as the hit breaking things)"""
    r0 = random.Random(1201)
    if 'sp' not in S:
        S['sp'] = [(i * TAU / 11 + r0.uniform(-0.2, 0.2), r0.uniform(64, 112) * (1.25 if i % 4 == 1 else 1), r0.uniform(9, 16)) for i in range(11)]
        S['sh'] = [(r0.uniform(0, TAU), r0.uniform(0.6, 1.25), r0.uniform(4, 9), r0.uniform(0, TAU)) for _ in range(18)]
    F = {}
    g = eout(ramp(k, 0, 2)); d = ramp(k, 6, 13)
    if d < 1:
        rng = random.Random(1300 + min(k, 6))   # the blot boils for a few frames, then holds its shape
        blot = _jag(C, C, (16 + 16 * g) * (1 - 0.6 * d), 18, 0.28, rng)
        add(F, 'ink', blot); add(F, 'inkhalo', _jag(C, C, (22 + 20 * g) * (1 - 0.6 * d), 18, 0.2, rng))
        if d > 0:   # eaten from the inside out
            add(F, 'sub', circle(C + 3, C - 2, 30 * ein(d) + 2))
    for a, L, w in S['sp']:
        if d >= 1:
            break
        b0 = 6 + 46 * d ** 1.3; b1 = 12 + L * g * (1 + 0.25 * d)
        ww = w * (1 - d) ** 1.2
        add(F, 'ink', kite(C, C, a, b0, b1, ww, 0.22)); add(F, 'inkhalo', kite(C, C, a, b0 - 3, b1 + 5, ww * 1.6 + 3, 0.22))
        if k <= 4:
            add(F, 'inkhi', kite(C, C, a + 0.05, b0 + 6, b0 + (b1 - b0) * 0.55, ww * 0.18, 0.3))
    for a, v, sz, rot0 in S['sh']:   # shards
        age = ramp(k, 1, 14)
        if 0 < age < 1:
            rr = 26 + 96 * v * eout(age); x, y = pol(C, C, rr, a); f = (1 - age) ** 0.8
            tri = [pol(x, y, sz * f, rot0 + age * 3), pol(x, y, sz * f * 0.55, rot0 + 2.2 + age * 3), pol(x, y, sz * f * 0.8, rot0 + 4.1 + age * 3)]
            add(F, 'ink', tri)
    return F


def fx_ground_break(k, S):
    """top-down ground fracture: a black crater, fractures racing out, rock plates lifted at the rim; lingers, then
    crumbles (16 frames meant for about 1.5 s)"""
    if 'cr' not in S:
        r = random.Random(1401); cr = []
        for i in range(11):
            a = i * TAU / 11 + r.uniform(-0.18, 0.18); L = r.uniform(70, 116)
            pts = [pol(C, C, 14, a)]
            for j in range(1, 7):
                rr = 14 + (L - 14) * j / 6; aa = a + r.uniform(-0.2, 0.2)
                pts.append(pol(C, C, rr, aa))
            br = []
            for _ in range(r.choice((1, 2, 2, 3))):
                j = r.randint(2, 5); ba = a + r.choice((-1, 1)) * r.uniform(0.5, 0.9); bl = r.uniform(14, 30); q = pts[j]
                br.append((j, [q, (q[0] + math.cos(ba) * bl * 0.55 + r.uniform(-3, 3), q[1] + math.sin(ba) * bl * 0.55 + r.uniform(-3, 3)),
                               (q[0] + math.cos(ba) * bl, q[1] + math.sin(ba) * bl)]))
            cr.append((pts, br, r.uniform(5.5, 8.5)))
        plates = []
        for i in range(9):   # rock plates between the fractures, lifted around the crater rim
            a = i * TAU / 9 + r.uniform(-0.15, 0.15); rr = r.uniform(30, 52); sz = r.uniform(11, 18)
            plates.append((pol(C, C, rr, a), sz, r.uniform(0, TAU), r.randint(0, 10 ** 6)))
        S['cr'], S['pl'] = cr, plates
    F = {}
    grow = eout(ramp(k, 0, 2)); d = ramp(k, 11, 15)
    if d >= 1:
        return F
    rng = random.Random(1500)
    crater = _jag(C, C, 24 * (0.5 + 0.5 * grow), 16, 0.3, rng)
    add(F, 'gshadow', _jag(C, C, 40 * grow + 6, 16, 0.25, random.Random(1501)))
    add(F, 'crack', crater)
    for pts, br, w0 in S['cr']:
        n = max(2, int(round(len(pts) * grow)))
        path = pts[:n]
        ws = [w0 * (1 - 0.85 * i / (len(path) - 1)) * (1 - 0.7 * d) for i in range(len(path))]
        ws[-1] = 0
        add(F, 'crack', stroke(path, ws))
        add(F, 'gshadow', stroke(path, [w * 2.4 + 2 for w in ws]))
        for j, b in br:
            if j < n - 1:
                bw = w0 * 0.5 * (1 - 0.7 * d)
                add(F, 'crack', stroke(b, [bw, bw * 0.6, 0]))
    for (cx, cy), sz, rot0, seed in S['pl']:
        pop = eout(ramp(k, 0.5, 2.5)) * (1 - 0.6 * d)
        if pop <= 0:
            continue
        pr = random.Random(seed)
        plate = _jag(cx, cy, sz * pop, 5, 0.3, pr, rot0)
        add(F, 'rockline', _jag(cx, cy, sz * pop + 2.2, 5, 0.0, random.Random(seed), rot0) if False else [(x + (x - cx) * 0.16, y + (y - cy) * 0.16) for x, y in plate])
        add(F, 'rock', plate)
        hi = [(x + (cx - x) * 0.45 - 2, y + (cy - y) * 0.45 - 2) for x, y in plate[:3]] + [(cx - 2, cy - 2)]
        add(F, 'rockhi', hi)
    if d > 0:   # crumble: holes open everywhere
        hr = random.Random(1600)
        for _ in range(26):
            x, y = pol(C, C, hr.uniform(0, 110), hr.uniform(0, TAU))
            add(F, 'sub', circle(x, y, (4 + hr.uniform(2, 12)) * ein(d) * 2.2 + 0.5))
    return F


def _smoke(F, lobes, k, d, seed):
    """toon puffs: white lobes with flat grey shadow lobes inside them; dissolves from the inside out"""
    for x, y, r in lobes:
        if r < 0.6:
            continue
        add(F, 'swhite', circle(x, y, r))
        add(F, 'sgrey', circle(x, y, r))
        add(F, 'sub_sgrey', circle(x - r * 0.24, y - r * 0.3, r * 0.98))
    if d > 0:
        hr = random.Random(seed)
        for x, y, r in lobes:
            ox, oy = hr.uniform(-0.25, 0.25) * r, hr.uniform(-0.25, 0.25) * r
            add(F, 'sub', circle(x + ox, y + oy, r * (0.2 + 1.05 * ein(d))))


def fx_smoke_radial(k, S):
    """radial toon smoke: a clover of lobes blooming from the centre"""
    r = random.Random(1701)
    if 'l' not in S:
        S['l'] = [(i * TAU / 6 + r.uniform(-0.25, 0.25), r.uniform(26, 40), r.uniform(20, 30)) for i in range(6)] + [(0, 0, 26)]
    F = {}
    g = eout(ramp(k, 0, 4)); d = ramp(k, 7, 15)
    if d >= 1:
        return F
    lobes = []
    for a, dist, R in S['l']:
        dd = dist * (0.35 + 0.65 * g) * (1 + 0.25 * d)
        lobes.append((C + math.cos(a) * dd, C + math.sin(a) * dd - 6 * d, R * (0.45 + 0.55 * g) * (1 - 0.3 * d)))
    _smoke(F, lobes, k, d, 1702 + k)
    return F


def fx_smoke_dir(k, S):
    """directional toon smoke: a comet of puffs pushed to the right (tail on the left)"""
    r = random.Random(1801)
    if 'l' not in S:
        S['l'] = [(-40 + 18 * i + r.uniform(-4, 4), r.uniform(-10, 10), 13 + 3.2 * i + r.uniform(-2, 2)) for i in range(6)]
    F = {}
    g = eout(ramp(k, 0, 4)); d = ramp(k, 7, 15)
    if d >= 1:
        return F
    lobes = []
    for x, y, R in S['l']:
        push = 26 * g + 14 * d
        lobes.append((C + x * (0.5 + 0.5 * g) + push, C + y - 8 * d, R * (0.4 + 0.6 * g) * (1 - 0.25 * d)))
    _smoke(F, lobes, k, d, 1802 + k)
    return F


# ------------------------------------------------------------------ vault reference effects, redrawn sharp and in jade
import seer_vfx32 as SEER  # noqa: E402


def fx_aoe_ring(k, S):   # Seer "h3_aoe_ring" (32 frames) at 16 frames
    return SEER.fx_aoe_ring(k * 2 * 28 / 30, S)


def fx_burst_rings(k, S):   # Seer "burst_rings"
    return SEER.fx_burst_rings(k * 2 * 26 / 30, S)


def _bolt(x0, y0, x1, y1, rng, rough=0.22, depth=4):
    """midpoint-displacement lightning path"""
    pts = [(x0, y0), (x1, y1)]
    amp = math.hypot(x1 - x0, y1 - y0) * rough
    for _ in range(depth):
        out = [pts[0]]
        for a, b in zip(pts, pts[1:]):
            nx, ny = -(b[1] - a[1]), b[0] - a[0]; l = math.hypot(nx, ny) or 1
            o = rng.uniform(-amp, amp)
            out += [((a[0] + b[0]) / 2 + nx / l * o, (a[1] + b[1]) / 2 + ny / l * o), b]
        pts = out; amp *= 0.5
    return pts


def fx_crack_star(k, S):
    """electric crack star (from the vault electric sheets): branching bolts grow out, flicker (re-drawn every frame),
    then cool and thin"""
    r0 = random.Random(1901)
    if 'b' not in S:
        S['b'] = [(i * TAU / 5 + r0.uniform(-0.3, 0.3), r0.uniform(70, 112)) for i in range(5)]
    F = {}
    g = eout(ramp(k, 0, 3)); d = ramp(k, 11, 15)
    if d >= 1:
        return F
    rng = random.Random(2000 + k)
    for a, L in S['b']:
        L2 = L * g
        if L2 < 4:
            continue
        x1, y1 = pol(C, C, L2, a)
        path = _bolt(C, C, x1, y1, rng)
        n = len(path)
        w = (4.6 * (1 - d) + 0.6)
        ws = [w * (1 - 0.75 * i / (n - 1)) for i in range(n)]; ws[-1] = 0
        add(F, 'body', stroke(path, ws)); add(F, 'glow', stroke(path, [x * 2.6 + 4 for x in ws]))
        if d < 0.4:
            add(F, 'core', stroke(path, [x * 0.35 for x in ws]))
        for _ in range(2):   # side branches
            j = rng.randint(n // 4, 3 * n // 4); q = path[j]
            ba = a + rng.choice((-1, 1)) * rng.uniform(0.4, 0.9); bl = L2 * rng.uniform(0.2, 0.38)
            bp = _bolt(q[0], q[1], q[0] + math.cos(ba) * bl, q[1] + math.sin(ba) * bl, rng, depth=3)
            bw = [w * 0.55 * (1 - i / (len(bp) - 1)) for i in range(len(bp))]
            add(F, 'body', stroke(bp, bw)); add(F, 'glow', stroke(bp, [x * 2.4 + 3 for x in bw]))
    fl = (1 - ramp(k, 1, 6))
    if fl > 0:
        add(F, 'core', circle(C, C, 12 * fl + 2)); add(F, 'soft', circle(C, C, 26 * fl + 4)); add(F, 'haze', circle(C, C, 50 * fl))
    return F


def fx_x_slash(k, S):
    """electric X slash (from the vault electric sheets): two crossing needle blades, then four claws flying out"""
    F = {}
    g = eout(ramp(k, 0, 2.5)); d = ramp(k, 10, 15)
    if d >= 1:
        return F
    angs = (math.radians(35), math.radians(145))
    if k < 10:
        for a in angs:
            L = 112 * g
            add(F, 'body', kite(C, C, a, -L, L, 11 * g + 1, 0.5)); add(F, 'glow', kite(C, C, a, -L - 6, L + 6, 24 * g + 4, 0.5))
            add(F, 'core', kite(C, C, a, -L * 0.85, L * 0.85, 3.6 * g + 0.5, 0.5))
        add(F, 'haze', circle(C, C, 46 * g * (1 - ramp(k, 3, 9))))
    else:
        for a in angs:
            for sgn in (-1, 1):
                aa = a + (0 if sgn > 0 else math.pi)
                r0 = 20 + 70 * d; L = 60 * (1 - d) + 8
                arc = Arc(C, C, r0 + L / 2, aa - 0.35, aa + 0.35)
                add(F, 'body', arc.band(0, 1, lambda u: 9 * (1 - d) * prof(u, 0.6, 1.1)))
                add(F, 'glow', arc.band(0, 1, lambda u: 9 * (1 - d) * prof(u, 0.6) * 1.8 + 4, -3))
    return F


def fx_slash_wind(k, S):
    """depth layer behind the slash: thin wind strands on the same arc as slash_light, at other radii, lagging"""
    arc = Arc(C, C + 46, 110, math.radians(196), math.radians(348), sx=1.0, sy=0.84, tilt=math.radians(-8), drift=0.14)
    F = {}
    specs = ((-24, 3.4, 0.08, 0.98, 0.0), (18, 2.4, 0.2, 0.92, 0.6), (44, 2.8, 0.1, 0.85, 1.0), (-44, 1.8, 0.3, 0.95, 1.4), (70, 1.6, 0.35, 0.8, 0.8))
    for off, w, t0, t1, lag in specs:
        g = eout(ramp(k - lag, 0, 3.5)); dd = ramp(k - lag, 5, 13)
        if dd >= 1 or g <= 0:
            continue
        a = t0 + (t1 - t0) * dd; b = t0 + (t1 - t0) * g
        if b - a > 0.03:
            add(F, 'body', arc.band(a, b, lambda u, w=w: w * (1 - dd) * prof(u, 0.7, 1.1), off))
            add(F, 'glow', arc.band(a, b, lambda u, w=w: w * (1 - dd) * prof(u, 0.7) * 2.2 + 4, off - 2))
    return F


# ------------------------------------------------------------------ v4 (2026-11-15): more vault sheets, old impact, real smoke
# The v1 steel + red-orange impact star, redrawn sharp: hits layer it with the jade one (user: "jade impact plus the old")
MAP_V1 = [[0, '#000000'], [0.08, '#060c18'], [0.2, '#0e1c38'], [0.33, '#1b3463'], [0.45, '#2c5091'], [0.57, '#4570ba'],
          [0.68, '#6898e2'], [0.8, '#9cbcf2'], [0.9, '#cfe0ff'], [1, '#f7fbff']]
GLOW_V1_LAYERS = GLOW_LAYERS[:5] + [('rglow', '#ff4a14', 10, 0.8, True), ('rbody', '#ff8a3a', 0, 1.0, True), ('rcore', '#fff2e0', 0, 1.0, True)]
SCORCH_LAYERS = [  # alpha, top-down: black only (no rocks): soot halo, crater, fractures
    ('soot', '#000000', 14, 0.55, False), ('gshadow', '#000000', 6, 0.7, False), ('crack', '#020203', 0, 1.0, False)]
RSMOKE_LAYERS = [  # alpha, realistic smoke: soft density mask, clouds texture clipped to it, shade + light volumes
    ('den', '#ffffff', 3, 1.0, False), ('shade', '#0d0e10', 9, 0.65, False), ('light', '#f6f7f9', 8, 0.45, False)]


def fx_ground_scorch(k, S):
    """ground_break without the rock plates: black crater, fractures and a soot halo; lingers, then crumbles"""
    F = fx_ground_break(k, S)
    for l in ('rock', 'rockhi', 'rockline'):
        F.pop(l, None)
    grow = eout(ramp(k, 0, 2)); d = ramp(k, 11, 15)
    if d < 1 and F:
        add(F, 'soot', _jag(C, C, 64 * grow + 8, 20, 0.22, random.Random(1502)))
        hr = random.Random(1503)
        for i in range(14):   # hairline cracks between the big fractures
            a = i * TAU / 14 + hr.uniform(-0.2, 0.2); L = hr.uniform(40, 80) * grow
            if L > 6:
                p0 = pol(C, C, 20, a); p1 = pol(C, C, 20 + L, a)
                path = _bolt(p0[0], p0[1], p1[0], p1[1], random.Random(1504 + i), rough=0.18, depth=3)
                w = 2.2 * (1 - 0.7 * d)
                add(F, 'crack', stroke(path, [w * (1 - j / (len(path) - 1)) for j in range(len(path))]))
    return F


def _billow(F, lobes, d, seed):
    for x, y, r in lobes:
        if r < 0.8:
            continue
        add(F, 'den', circle(x, y, r))
        add(F, 'shade', circle(x + r * 0.18, y + r * 0.34, r * 0.82))
        add(F, 'light', circle(x - r * 0.2, y - r * 0.3, r * 0.55))
    hr = random.Random(seed)
    n = int(4 + 26 * d)
    for _ in range(n):   # erosion: soft tears open in the cloud from inside and from the rim
        x, y, r = hr.choice(lobes)
        a = hr.uniform(0, TAU); rr = r * hr.uniform(0.2, 1.1)
        add(F, 'sub', ellipse(x + math.cos(a) * rr, y + math.sin(a) * rr, r * (0.1 + 0.75 * ein(d)) * hr.uniform(0.6, 1.3),
                              r * (0.06 + 0.4 * ein(d)) * hr.uniform(0.5, 1.0), hr.uniform(0, math.pi)))


def fx_rsmoke_radial(k, S):
    """realistic smoke burst: dense billowing cluster that swells, rises a little, thins and tears apart"""
    if 'l' not in S:
        r = random.Random(2101)
        S['l'] = ([(r.uniform(0, TAU), r.uniform(0, 1) ** 0.7 * 44, r.uniform(24, 40), r.uniform(0.7, 1.3)) for _ in range(14)] +
                  [(r.uniform(0, TAU), r.uniform(50, 84), r.uniform(9, 19), r.uniform(1.0, 1.8)) for _ in range(16)])
        S['alpha'] = {}
    F = {}
    g = eout(ramp(k, 0, 5)); d = ramp(k, 5, 15)
    S['alpha'][k] = 1 - ein(ramp(k, 6, 15)) * 0.92
    if d >= 1:
        return F
    lobes = []
    for a, dist, R, v in S['l']:
        dd = dist * (0.3 + 0.7 * g) * (1 + 0.45 * d * v)
        lobes.append((C + math.cos(a) * dd, C + math.sin(a) * dd * 0.8 - 14 * d, R * (0.4 + 0.6 * g) * (1 + 0.35 * d)))
    _billow(F, lobes, d, 2102 + k)
    return F


def fx_rsmoke_dir(k, S):
    """realistic directional smoke: a plume shoved to the RIGHT (tail left), curling and thinning"""
    if 'l' not in S:
        r = random.Random(2201)
        S['l'] = ([(-70 + 9 * i + r.uniform(-5, 5), r.uniform(-14, 14), 11 + 2.0 * i + r.uniform(-3, 3), r.uniform(0.6, 1.4)) for i in range(15)] +
                  [(-60 + 10 * i + r.uniform(-8, 8), r.choice((-1, 1)) * r.uniform(20, 38), 6 + 1.2 * i, r.uniform(0.8, 1.6)) for i in range(12)])
        S['alpha'] = {}
    F = {}
    g = eout(ramp(k, 0, 4)); d = ramp(k, 5, 15)
    S['alpha'][k] = 1 - ein(ramp(k, 6, 15)) * 0.92
    if d >= 1:
        return F
    lobes = []
    for x, y, R, v in S['l']:
        push = (30 * g + 26 * d) * v
        lobes.append((C + x * (0.45 + 0.55 * g) + push, C + y * (1 + d) - 10 * d * v, R * (0.4 + 0.6 * g) * (1 + 0.4 * d)))
    _billow(F, lobes, d, 2202 + k)
    return F


# electric reference sheets ([[Electric flipbook sheets]]) not used before, redrawn in jade
def fx_spark_spray(k, S):
    """A2 s4: big white flash + needle pairs shooting out, slowing, thinning"""
    if 'n' not in S:
        r = random.Random(2301)
        S['n'] = [(i * TAU / 16 + r.uniform(-0.12, 0.12), r.uniform(70, 118), r.uniform(4, 7.5)) for i in range(16)]
    F = {}
    fl = 1 - ramp(k, 1, 5)
    if fl > 0:
        add(F, 'core', circle(C, C, 16 * fl + 2)); add(F, 'soft', circle(C, C, 30 * fl + 4)); add(F, 'haze', circle(C, C, 60 * fl))
    for a, L, w in S['n']:
        age = ramp(k, 0, 14)
        if age >= 1:
            continue
        head = 14 + L * eout(age); ln = 34 * (1 - age) ** 1.4 + 4
        ww = w * (1 - age) + 0.5
        add(F, 'body', kite(C, C, a, head - ln, head, ww, 0.7)); add(F, 'glow', kite(C, C, a, head - ln - 3, head + 3, ww * 2 + 3, 0.7))
        if age < 0.5:
            add(F, 'core', kite(C, C, a, head - ln * 0.6, head, ww * 0.4, 0.7))
    return F


def fx_twinkle(k, S):
    """A s7: 4-point star (horizontal arm longer), radial ticks, scattered dots"""
    F = {}
    s = eout(ramp(k, 0, 3)) * (1 - ramp(k, 4, 14))
    if s <= 0.01:
        return F
    for p in star4(C, C, 70 * s, 7 * s + 1, 0.0, 1.6):
        add(F, 'core', p)
    for p in star4(C, C, 76 * s, 18 * s + 3, 0.0, 1.6):
        add(F, 'glow', p)
    add(F, 'soft', circle(C, C, 22 * s)); add(F, 'haze', circle(C, C, 48 * s))
    for i in range(8):
        a = i * TAU / 8 + TAU / 16
        add(F, 'body', kite(C, C, a, 26 + 10 * s, 40 + 18 * s, 3 * s + 0.4, 0.5))
    r = random.Random(2401)
    for i in range(10):
        x, y = pol(C, C, r.uniform(40, 100), r.uniform(0, TAU)); t = ramp(k, 1 + i % 4, 12)
        if 0 < t < 1:
            add(F, 'core', circle(x, y, 3.2 * math.sin(math.pi * t) + 0.3))
    return F


def fx_starburst(k, S):
    """B s2: flash core, uneven spikes with bolt wisps; then a hollow ring opens and spikes pull back into dots"""
    if 'sp' not in S:
        r = random.Random(2501)
        S['sp'] = [(i * TAU / 12 + r.uniform(-0.15, 0.15), r.uniform(60, 108), r.uniform(7, 12)) for i in range(12)]
    F = {}
    g = eout(ramp(k, 0, 3)); d = ramp(k, 10, 15)
    if d >= 1:
        return F
    jr = random.Random(2600 + k)
    hole = 30 * ein(ramp(k, 9, 13)) + 50 * d
    for a, L, w in S['sp']:
        r1 = (14 + L * g) * (1 - 0.45 * d)
        r0 = max(6, hole)
        if r1 - r0 > 3:
            add(F, 'body', kite(C, C, a, r0, r1, w * (1 - d), 0.25)); add(F, 'glow', kite(C, C, a, r0 - 4, r1 + 6, w * 2 * (1 - d) + 4, 0.25))
            add(F, 'core', kite(C, C, a, r0, r0 + (r1 - r0) * 0.55, w * 0.4 * (1 - d) + 0.3, 0.25))
            if k < 10 and jr.random() < 0.6:   # lightning wisp riding the spike
                p0 = pol(C, C, r0 + (r1 - r0) * 0.3, a); p1 = pol(C, C, r1 * 1.05, a + jr.uniform(-0.15, 0.15))
                path = _bolt(p0[0], p0[1], p1[0], p1[1], jr, 0.25, 3)
                add(F, 'body', stroke(path, [1.6] * (len(path) - 1) + [0]))
        if d > 0:
            add(F, 'core', circle(*pol(C, C, r1 + 6, a), 3.5 * (1 - d) + 0.4))
    fl = 1 - ramp(k, 2, 9)
    if fl > 0 and hole < 8:
        add(F, 'core', circle(C, C, 18 * fl + 3)); add(F, 'soft', circle(C, C, 34 * fl + 5))
    if hole > 2:
        ring = Arc(C, C, hole + 4, 0, TAU)
        add(F, 'body', ring.band(0, 1, lambda u: 3.2 * (1 - d) + 0.4))
    add(F, 'haze', circle(C, C, 62 * g * (1 - ramp(k, 3, 10))))
    return F


def fx_spark_fan(k, S):
    """B1 s7: flash with burst lines, then a fan of short streaks drifting to the RIGHT"""
    if 's' not in S:
        r = random.Random(2701)
        S['s'] = [(r.uniform(-0.7, 0.7), r.uniform(60, 125), r.randint(0, 3), r.uniform(2.5, 5)) for _ in range(22)]
    F = {}
    fl = 1 - ramp(k, 1, 5)
    cx = C - 70
    if fl > 0:
        add(F, 'core', circle(cx, C, 13 * fl + 2)); add(F, 'soft', circle(cx, C, 26 * fl + 3)); add(F, 'haze', circle(cx, C, 46 * fl))
        for i in range(6):
            a = i * TAU / 6 + 0.3
            add(F, 'body', kite(cx, C, a, 12, 12 + 34 * fl, 3 * fl + 0.4, 0.4))
    for a, v, st, w in S['s']:
        age = ramp(k, st, 15)
        if not (0 < age < 1):
            continue
        rr = 10 + v * eout(age) * 1.2; ln = 26 * (1 - age) + 4
        add(F, 'body', kite(cx, C, a, rr - ln, rr, w * (1 - age) + 0.4, 0.75))
        add(F, 'glow', kite(cx, C, a, rr - ln - 2, rr + 2, w * 2 * (1 - age) + 3, 0.75))
    return F


def fx_lightning_ring(k, S):
    """B s3: crackling clumps on a circle grow and join into a jagged ring, then thin out arc by arc"""
    F = {}
    g = eout(ramp(k, 0, 5)); R = 40 + 62 * g
    jr = random.Random(2800 + k)
    for i in range(5):
        a0 = i * TAU / 5
        span = 0.25 + 0.95 * g * TAU / 5 / 1.26
        dead = ramp(k, 8 + i * 0.8, 11 + i * 0.8)
        if dead >= 1:
            continue
        pts = [pol(C, C, R + jr.uniform(-6, 6), a0 + span * (j / 10 - 0.5)) for j in range(11)]
        w = 4 * (1 - dead) + 0.6
        ws = [0] + [w] * 9 + [0]
        add(F, 'body', stroke(pts, ws)); add(F, 'glow', stroke(pts, [x * 2.5 + 4 for x in ws]))
        add(F, 'core', stroke(pts, [x * 0.35 for x in ws]))
    add(F, 'haze', circle(C, C, R * 0.7 * (1 - ramp(k, 2, 10))))
    return F


def fx_orb_shards(k, S):
    """A2 s1: hot orb with a crackling rim grows and holds, then bursts into rhombus shards"""
    F = {}
    if k < 10:
        g = eout(ramp(k, 0, 4)); rr = 28 + 18 * g + 2 * math.sin(k * 1.7)
        add(F, 'body', circle(C, C, rr)); add(F, 'core', circle(C, C, rr * 0.55)); add(F, 'glow', circle(C, C, rr * 1.35 + 6))
        add(F, 'haze', circle(C, C, rr * 2))
        jr = random.Random(2900 + k)
        for i in range(4):
            a = jr.uniform(0, TAU)
            p0 = pol(C, C, rr, a); p1 = pol(C, C, rr + jr.uniform(8, 16), a + jr.uniform(0.3, 0.6))
            path = _bolt(p0[0], p0[1], p1[0], p1[1], jr, 0.3, 2)
            add(F, 'body', stroke(path, [2.4 * (1 - j / (len(path) - 1)) for j in range(len(path))]))
    else:
        d = ramp(k, 10, 15)
        if d >= 1:
            return F
        for i in range(10):
            a = i * TAU / 10 + 0.2
            r0 = 30 + 80 * eout(d); L = 22 * (1 - d) + 3
            add(F, 'body', kite(C, C, a, r0, r0 + L, 9 * (1 - d) + 0.5, 0.5)); add(F, 'glow', kite(C, C, a, r0 - 3, r0 + L + 3, 18 * (1 - d) + 3, 0.5))
        if d < 0.4:
            add(F, 'soft', circle(C, C, 50 * (1 - d / 0.4)))
    return F


# Seer sheets ([[Seer VFX flipbooks]]) not used before, redrawn sharp in jade at 16 frames
def _seer(fn, scale=2.0):
    def f(k, S):
        G = getattr(SEER, fn)(k * scale, S) or {}
        return {l: [p for p in v if p] for l, v in G.items()}
    return f


fx_palm_impact = _seer('fx_palm_impact')
fx_kick_swoosh = _seer('fx_kick_swoosh')
fx_cane_crescent = _seer('fx_cane_crescent')
fx_burst_sparks = _seer('fx_burst_sparks')
fx_sprint_trail = _seer('fx_sprint_trail')
fx_ethereal_trails = _seer('fx_ethereal_trails')
fx_slash_shader = _seer('fx_slash_shader')
fx_spirit_motes = _seer('fx_spirit_particles')
fx_glow_orb = _seer('fx_glow_map')


EFFECTS = {
    'slash_light': (fx_slash_light, 'glow'), 'slash_heavy': (fx_slash_heavy, 'glow'),
    'impact_star': (fx_impact_star, 'glow'), 'impact_ring': (fx_impact_ring, 'glow'), 'spark_burst': (fx_spark_burst, 'glow'),
    'ground_crack': (fx_ground_crack, 'glow'), 'whirl_ring': (fx_whirl_ring, 'glow'), 'buff_sigil': (fx_buff_sigil, 'glow'),
    'uprush': (fx_uprush, 'glow'), 'dash_lines': (fx_dash_lines, 'glow'), 'aura_loop': (fx_aura_loop, 'glow'),
    'dust_puff': (fx_dust_puff, 'dust'),
    'impact_ink': (fx_impact_ink, 'ink'), 'ground_break': (fx_ground_break, 'ground'),
    'smoke_radial': (fx_smoke_radial, 'smoke'), 'smoke_dir': (fx_smoke_dir, 'smoke'),
    'aoe_ring': (fx_aoe_ring, 'glow'), 'burst_rings': (fx_burst_rings, 'glow'), 'crack_star': (fx_crack_star, 'glow'),
    'x_slash': (fx_x_slash, 'glow'), 'slash_wind': (fx_slash_wind, 'glow'),
    # v4
    'impact_star_old': (fx_impact_star, 'glow_v1'), 'ground_scorch': (fx_ground_scorch, 'scorch'),
    'rsmoke_radial': (fx_rsmoke_radial, 'rsmoke'), 'rsmoke_dir': (fx_rsmoke_dir, 'rsmoke'),
    'spark_spray': (fx_spark_spray, 'glow'), 'twinkle': (fx_twinkle, 'glow'), 'starburst': (fx_starburst, 'glow'),
    'spark_fan': (fx_spark_fan, 'glow'), 'lightning_ring': (fx_lightning_ring, 'glow'), 'orb_shards': (fx_orb_shards, 'glow'),
    'palm_impact': (fx_palm_impact, 'glow'), 'kick_swoosh': (fx_kick_swoosh, 'glow'), 'cane_crescent': (fx_cane_crescent, 'glow'),
    'burst_sparks': (fx_burst_sparks, 'glow'), 'sprint_trail': (fx_sprint_trail, 'glow'), 'ethereal_trails': (fx_ethereal_trails, 'glow'),
    'slash_shader': (fx_slash_shader, 'glow'), 'spirit_motes': (fx_spirit_motes, 'glow'), 'glow_orb': (fx_glow_orb, 'glow'),
}
NO_FIT = {'twinkle', 'starburst', 'lightning_ring', 'orb_shards', 'spark_spray', 'palm_impact', 'burst_sparks', 'glow_orb', 'spirit_motes', 'aura_loop', 'buff_sigil', 'whirl_ring', 'dash_lines', 'uprush', 'aoe_ring', 'burst_rings', 'crack_star', 'x_slash'}
SUB_LAYERS = {'glow': ('body', 'glow', 'core'), 'dust': ('dshadow', 'dbody', 'dlight'), 'ink': ('ink', 'inkhalo', 'inkhi'),
              'ground': ('gshadow', 'crack', 'rock', 'rockhi', 'rockline'), 'smoke': ('swhite', 'sgrey'),
              'glow_v1': ('body', 'glow', 'core'), 'scorch': ('soot', 'gshadow', 'crack'), 'rsmoke': ('den',)}
LAYER_SETS = {'glow': GLOW_LAYERS, 'dust': DUST_LAYERS, 'ink': INK_LAYERS, 'ground': GROUND_LAYERS, 'smoke': SMOKE_LAYERS,
              'glow_v1': GLOW_V1_LAYERS, 'scorch': SCORCH_LAYERS, 'rsmoke': RSMOKE_LAYERS}
MAPS = {'glow_v1': MAP_V1}
SMOKE_SEED = {'rsmoke_radial': 31, 'rsmoke_dir': 47}


BUILT_S = {}


def build(name):
    fn, kind = EFFECTS[name]
    layers = LAYER_SETS[kind]
    blur = {n: b for n, _, b, _, _ in layers}
    S = {}
    frames = [fn(k, S) for k in range(N)]
    frames = [{l: [p for p in v if p and len(p) >= 3] for l, v in F.items()} for F in frames]
    used = {l for F in frames for l, v in F.items() if l != 'sub' and v}
    margin = 10 + max(blur.get(l, 0) for l in used)
    pts = [p for F in frames for l, v in F.items() if l != 'sub' for poly in v for p in poly]
    x0, x1 = min(p[0] for p in pts), max(p[0] for p in pts); y0, y1 = min(p[1] for p in pts), max(p[1] for p in pts)
    if name in NO_FIT:
        cx, cy = C, C
        s = min(1.0, (C - margin) / max(1, max(abs(x0 - C), abs(x1 - C))), (C - margin) / max(1, max(abs(y0 - C), abs(y1 - C))))
    else:
        cx, cy = (x0 + x1) / 2, (y0 + y1) / 2
        s = min(1.0, (C - margin) / max(1, (x1 - x0) / 2), (C - margin) / max(1, (y1 - y0) / 2))
    out = {}
    for k, F in enumerate(frames):
        ox, oy = (k % COLS) * CELL, (k // COLS) * CELL
        for l, v in F.items():
            for poly in v:
                q = [[round((ox + C + (p[0] - cx) * s) * SS, 2), round((oy + C + (p[1] - cy) * s) * SS, 2)] for p in poly]
                if abs(area(q)) < 0.6:
                    continue
                if area(q) < 0:
                    q = q[::-1]
                out.setdefault(l, {}).setdefault(k, []).append(q)
    BUILT_S[name] = S
    return out, s, kind


def steps_for(name, exp_dir, cell):
    data, s, kind = build(name)
    layers = LAYER_SETS[kind]
    ox, oy = (cell % COLS) * CELL * SS, (cell // COLS) * CELL * SS
    data = {l: {k: [[[x - ox, y - oy] for x, y in poly] for poly in v] for k, v in fr.items() if k == cell} for l, fr in data.items()}
    data = {l: fr for l, fr in data.items() if fr}
    st = [['doc_new', {'width': CELL * SS, 'height': CELL * SS, 'background': 'black' if kind.startswith('glow') else 'transparent',
                       'name': f'gs_{name}_c{cell}'}]]

    def run(i, **p):
        st.append(['command_run', {'id': i, 'params': p}])

    def draw(layer, fill):
        first = True
        for k in sorted(data.get(layer, {})):
            run('path.set', path={'subpaths': [{'closed': True, 'knots': poly} for poly in data[layer][k]], 'fillRule': 'nonzero'})
            run('path.toSelection', mode='replace' if first else 'add'); first = False
        if first:
            return False
        subs = data.get('sub', {})
        if layer in SUB_LAYERS[kind]:
            for k in sorted(subs):
                run('path.set', path={'subpaths': [{'closed': True, 'knots': poly} for poly in subs[k]], 'fillRule': 'nonzero'})
                run('path.toSelection', mode='subtract')
        own = data.get('sub_' + layer, {})
        for k in sorted(own):
            run('path.set', path={'subpaths': [{'closed': True, 'knots': poly} for poly in own[k]], 'fillRule': 'nonzero'})
            run('path.toSelection', mode='subtract')
        run('edit.fill', contents='color', color=fill); run('select.deselect')
        return True

    if kind == 'rsmoke':   # realistic smoke: clouds texture + shade/light volumes clipped to a soft density mask
        alpha = BUILT_S[name].get('alpha', {}).get(cell, 1.0)
        for lname, fill, blur, op, above in layers:
            if lname not in data:
                continue
            if lname == 'den':
                run('layer.new.layer', name='Density', opacity=round(alpha, 3))
                draw('den', fill)
                run('filter.blur.gaussianBlur', radius=blur * SS)
                # turbulent edges: a slow wave warp breaks the round lobes into curling billows (same seed every frame)
                run('filter.distort.wave', generators=5, wavelengthMin=30, wavelengthMax=150, amplitudeMin=4, amplitudeMax=22,
                    type='sine', undefinedAreas='repeat', seed=SMOKE_SEED.get(name, 7) + 3)
                run('filter.blur.gaussianBlur', radius=1.5 * SS)
                run('layer.new.layer', name='Clouds', clipToPrevious=True)
                run('filter.render.clouds', seed=SMOKE_SEED.get(name, 7), foreground='#2c2f34', background='#d6d9de')
                run('layer.new.layer', name='Detail', clipToPrevious=True, mode='Overlay', opacity=0.6)
                run('filter.render.clouds', seed=SMOKE_SEED.get(name, 7) + 11, foreground='#000000', background='#ffffff')
                run('filter.distort.wave', generators=3, wavelengthMin=10, wavelengthMax=60, amplitudeMin=2, amplitudeMax=10,
                    type='sine', undefinedAreas='repeat', seed=SMOKE_SEED.get(name, 7) + 5)
            else:
                run('layer.new.layer', name=lname.title(), opacity=op, clipToPrevious=True)
                if draw(lname, fill):
                    run('filter.blur.gaussianBlur', radius=blur * SS)
        st.extend([['doc_export', {'path': f'{exp_dir}/gs_{name}_c{cell:02d}.png'}], ['doc_close', {}]])
        return st, s
    pmap = MAPS.get(kind, MAP)
    mapped = not kind.startswith('glow')
    for lname, fill, blur, op, above in layers:
        if lname not in data:
            continue
        if above and not mapped:
            run('layer.newAdjustmentLayer.gradientMap', stops=pmap, name='Palette Map'); mapped = True
        run('layer.new.layer', name=lname.title(), opacity=op)
        if draw(lname, fill) and blur:
            run('filter.blur.gaussianBlur', radius=blur * SS)
    if not mapped:
        run('layer.newAdjustmentLayer.gradientMap', stops=pmap, name='Palette Map')
    st += [['doc_export', {'path': f'{exp_dir}/gs_{name}_c{cell:02d}.png'}], ['doc_close', {}]]
    return st, s


if __name__ == '__main__':
    which = sys.argv[1]; outdir = sys.argv[2]
    exp = sys.argv[3] if len(sys.argv) > 3 else 'projects/asset-lab/assets/vfx/greatsword/hi'
    os.makedirs(outdir, exist_ok=True)
    for name in (EFFECTS if which == 'all' else which.split(',')):
        steps = []
        for cell in range(N):
            st, s = steps_for(name, exp, cell)
            steps += st
        json.dump(steps, open(f'{outdir}/{name}.json', 'w'))
        print(f'{name}: fit scale {s:.2f}')
