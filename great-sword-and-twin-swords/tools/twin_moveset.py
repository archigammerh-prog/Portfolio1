"""Assemble the twin-sword gameplay moveset from the polished R6 clips (ue_to_r6_twin.py + polish passes).

  python -I twin_moveset.py            (paths are fixed below)

- Picks and renames the clips (assets/animations/twin-sword/r6 -> assets/animations/twin-sword/moveset/<cat>/TS_*).
- Attacks play 15% faster (key times, root motion and length scaled), for a snappier battlegrounds feel.
- Block: no block clip in the pack, so the crossed-swords guard is taken from the best attack frame (both grips in
  front of the chest, both blades pointing up and crossing at 50-120 deg, no clash) on the idle's stance.
- Jumps: the great sword's jump clips (legs, torso, head: blender/characters/gs_loco_v2.py) with the twin idle's arms
  and both swords.
- Hit windows from BOTH blade tips (Handle / HandleL * (0, 4.1, 0)) at 60 Hz: tip speed relative to the root above
  45% of the clip's peak, split into swings, padded a frame, swings closer than 0.06 s merged. Each window records
  the sword that leads it ("R" purple fire, "L" red ice, "B" both) for the VFX. Cancel = last window end + 0.15 s.
- Writes the MoveData "TwinSword" section to assets/animations/twin-sword/moveset/MoveData_twin.luau.
"""
import json
import math
TAB = chr(9)
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import twin_r6  # noqa: E402,F401
import r6_preview as P  # noqa: E402
import r6_verify as V  # noqa: E402
from r6_polish import interp_frame  # noqa: E402

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "animations")
SRC = os.path.join(ROOT, "twin-sword", "r6", "InPlace")
OUT = os.path.join(ROOT, "twin-sword", "moveset")
GS = os.path.join(ROOT, "bundle-moveset-v4")
TIP = 4.1 * twin_r6.SCALE   # blade tip along the Handle (studs), 2x swords since 2026-11-16
FAST = 1.15
# evades (2026-11-16 "make the dash and roll faster and longer ... no stop"): travel studs, travel time, clip length
DODGE_DIST, DODGE_TIME, DODGE_LEN = 18.0, 0.36, 0.5
ROLL_DIST, ROLL_TIME, ROLL_LEN = 22.0, 0.5, 0.75
DIRV = {"F_0": (0, -1), "F_L_45": (-0.7071, -0.7071), "F_R_45": (0.7071, -0.7071), "L_90": (-1, 0), "R_90": (1, 0),
        "B_180": (0, 1), "B_L_45": (-0.7071, 0.7071), "B_R_45": (0.7071, 0.7071)}

# key -> (source rel, out category, out name, damage total, reach, kind, travel studs forward)
MOVES = {
    "M1_1": ("Attack/ComboAttack/Anim_TS_ComboAttack_Attack01_inplace", "02_Attack", "TS_M1_1_Seq", 9, 12, "light", 6.0),
    "M1_2": ("Attack/ComboAttack/Anim_TS_ComboAttack_Attack02_inplace", "02_Attack", "TS_M1_2_Seq", 9, 12, "light", 6.0),
    "M1_3": ("Attack/NormalAttack/Anim_TS_Slash02_inplace", "02_Attack", "TS_M1_3_Seq", 9, 12, "light", 6.0),
    "M1_4": ("Attack/ComboAttack/Anim_TS_ComboAttack_Attack03_inplace", "02_Attack", "TS_M1_4_Seq", 15, 13, "heavy", 6.0),
    "RunAttack": ("Attack/NormalAttack/Anim_TS_Stab01_inplace", "02_Attack", "TS_RunAttack_Seq", 10, 13, "heavy", 14.0),
    "Launcher": ("Attack/NormalAttack/Anim_TS_Slash01_inplace", "02_Attack", "TS_Launcher_Seq", 10, 13, "heavy", 3.0),
    "TornadoStart": ("Attack/NormalAttack/Anim_TS_JumpAttack_inplace", "02_Attack", "TS_Special_Seq", 22, 14, "heavy", 8.0),
    "Buff": ("Buff/Anim_TS_Shout_inplace", "02_Attack", "TS_Buff_Seq", 0, 0, "none", 0.0),
}
LOOPS = {   # key -> (source rel, category, name, speed studs/s the clip matches, playback scale)
    "Idle": ("Locomotion/Anim_TS_Idle", "01_Idle", "TS_Idle_Combat_Seq", 0.0),
    "Walk": ("Locomotion/Anim_TS_Walk_Front_inplace", "03_Walk", "TS_Walk_Loop_Seq", 6.0),
    "Run": ("Locomotion/Run/Anim_TS_Run_F_IP", "04_Run", "TS_Run_Loop_Seq", 13.0),
    "Sprint": ("Locomotion/Anim_TS_RunFront_inplace", "04_Run", "TS_Sprint_Loop_Seq", 18.0),
}
ONESHOTS = {
    "HitF": ("Hit/Anim_TS_Hit_Front_Small_inplace", "07_Hit", "TS_Hit_F_Seq"),
    "HitB": ("Hit/Anim_TS_Hit_Back_inplace", "07_Hit", "TS_Hit_B_Seq"),
    "HitL": ("Hit/Anim_TS_Hit_Front_Small_Middle_inplace", "07_Hit", "TS_Hit_L_Seq"),
    "HitR": ("Hit/Anim_TS_Hit_Front_Small_Middle_inplace", "07_Hit", "TS_Hit_R_Seq"),
    "KnockStart": ("Hit/Anim_TS_Hit_Front_Big_inplace", "07_Hit", "TS_Knock_Start_Seq"),
}
DODGE_SRC = {"F_0": "Run_F_IP", "F_L_45": "Run_FL_IP", "F_R_45": "Run_FR_IP", "L_90": "Run_L_IP", "R_90": "Run_R_IP",
             "B_180": "Run_B_IP", "B_L_45": "Run_BL_IP", "B_R_45": "Run_BR_IP"}
GS_DODGE_SPEED = {"F_0": 31.25, "F_L_45": 30.4, "F_R_45": 30.4, "L_90": 27.5, "R_90": 27.5, "B_180": 26.25,
                  "B_L_45": 26.88, "B_R_45": 26.88}
GS_ROLL_SPEED = {"F_0": 8.22, "F_L_45": 11.03, "F_R_45": 11.03, "L_90": 8.37, "R_90": 8.22, "B_180": 8.22,
                 "B_L_45": 11.27, "B_R_45": 11.27}


def load(rel):
    return json.load(open(os.path.join(SRC, rel + ".r6.json")))


def save(clip, cat, name):
    clip = dict(clip)
    clip["name"] = name
    d = os.path.join(OUT, cat)
    os.makedirs(d, exist_ok=True)
    json.dump(clip, open(os.path.join(d, name + ".r6.json"), "w"), separators=(",", ":"))
    return clip


def scaled(clip, k):
    c = dict(clip)
    c["keys"] = [[round(t / k, 4), fr] for t, fr in clip["keys"]]
    c["rootMotion"] = [[round(r[0] / k, 4)] + r[1:] for r in clip["rootMotion"]]
    c["length"] = clip["keys"][-1][0] / k
    return c


def with_root(clip, vx, vz, tmove):
    """synthetic root motion (the source clips are in place): eased travel (fast start, soft stop) over tmove seconds"""
    c = dict(clip)
    L = length(c)
    rm = []
    n = max(2, int(round(L * 60)) + 1)
    for i in range(n):
        t = L * i / (n - 1)
        u = min(1.0, t / tmove)
        k = 1 - (1 - u) ** 1.6   # start speed = 1.6 x average (2.6 started at ~146 studs/s: the harness flagged a fling)
        rm.append([round(t, 4), round(vx * k, 3), 0.0, round(vz * k, 3), 0.0])
    c["rootMotion"] = rm
    return c


def length(clip):
    return clip["keys"][-1][0]


def tips(clip):
    L = length(clip)
    n = max(2, int(round(L * 60)) + 1)
    out = []
    for i in range(n):
        t = L * i / (n - 1)
        parts = P.solve_parts(P.pose_at(clip, t))
        pr = [parts["Handle"][0][k] + P.mv(parts["Handle"][1], [0, TIP, 0])[k] for k in range(3)]
        pl = [parts["HandleL"][0][k] + P.mv(parts["HandleL"][1], [0, TIP, 0])[k] for k in range(3)]
        out.append((t, pr, pl))
    return out


def windows(clip):
    T = tips(clip)
    sp = []
    for i in range(1, len(T)):
        dt = T[i][0] - T[i - 1][0]
        sr = math.dist(T[i][1], T[i - 1][1]) / dt
        sl = math.dist(T[i][2], T[i - 1][2]) / dt
        sp.append((T[i][0], sr, sl))
    peak = max(max(s[1], s[2]) for s in sp)
    thr = 0.45 * peak
    wins = []
    cur = None
    for t, sr, sl in sp:
        on = max(sr, sl) > thr
        if on:
            if cur is None:
                cur = [t - 1 / 60, t, 0.0, 0.0]
            cur[1] = t
            cur[2] += sr
            cur[3] += sl
        elif cur is not None:
            wins.append(cur)
            cur = None
    if cur is not None:
        wins.append(cur)
    merged = []
    for w in wins:
        if merged and w[0] - merged[-1][1] < 0.06:
            m = merged[-1]
            m[1], m[2], m[3] = w[1], m[2] + w[2], m[3] + w[3]
        else:
            merged.append(list(w))
    res = []
    for a, b, r, l in merged:
        if b - a < 2 / 60 or b < 0.1:   # a blip at the very start = the swords settling out of idle
            continue
        side = "B" if 0.6 < (r / max(l, 1e-6)) < 1.6 else ("R" if r > l else "L")
        res.append((round(max(0.0, a), 3), round(min(length(clip), b + 1 / 60), 3), side))
    return res


def block_pose():
    """crossed-swords guard: the best frame over all attack clips, on the idle stance"""
    idle = load(LOOPS["Idle"][0])
    stance = idle["keys"][0][1]
    best = None
    for rel in [m[0] for m in MOVES.values()]:
        c = load(rel)
        L = length(c)
        for i in range(0, int(L * 60) + 1, 2):
            fr = interp_frame(c, L * i / (L * 60) * L if False else i / 60)
            fr = dict(fr)
            for j in ("Torso", "Head", "Right Leg", "Left Leg"):
                fr[j] = stance[j]
            parts = P.solve_parts(P.pose_at({"keys": [[0, fr], [1, fr]]}, 0))
            T = parts["Torso"]
            RT = P.mT(T[1])
            score = 0
            dirs = []
            ok = True
            for hn in ("Handle", "HandleL"):
                g = P.mv(RT, [parts[hn][0][k] - T[0][k] for k in range(3)])
                b = P.mv(RT, P.mv(parts[hn][1], [0, 1, 0]))
                if g[2] > -0.6 or b[1] < 0.35:   # grip in front of the chest (torso -Z), blade pointing up
                    ok = False
                dirs.append(b)
                score += -g[2] + b[1]
            if not ok:
                continue
            ang = math.degrees(math.acos(max(-1, min(1, sum(dirs[0][k] * dirs[1][k] for k in range(3))))))
            if not 50 <= ang <= 120:
                continue
            if V.penetration(parts)[0] > 0.0:
                continue
            score -= abs(ang - 85) / 40
            if best is None or score > best[0]:
                best = (score, fr, rel, i / 60, round(ang))
    return best


def main():
    os.makedirs(OUT, exist_ok=True)
    lua = ["-- twin-sword style (tools/twin_moveset.py; clips from assets/animations/twin-sword/moveset). Do not edit by hand.",
           "local TwinMoves = {"]
    for key, (rel, cat, name, dmg, reach, kind, travel) in MOVES.items():
        c = scaled(load(rel), FAST)
        if key == "Buff":
            c = scaled(load(rel), 1.0)
        ws = windows(c) if dmg > 0 else [(0.3, 0.5, "B")]
        if travel > 0:   # the forward lunge, done by the end of the first hit window
            c = with_root(c, 0.0, -travel, max(0.15, ws[0][1] + 0.05))
        save(c, cat, name)
        L = length(c)
        cancel = min(L, ws[-1][1] + 0.15) if dmg > 0 else L
        per = round(dmg / max(1, len(ws)), 1) if dmg > 0 else 0
        hits = ", ".join("{ %s, %s }" % (a, b) for a, b, _ in ws)
        sides = ", ".join('"%s"' % s for _, _, s in ws)
        lua.append('\t%s = { clip = "%s", length = %s, hits = { %s }, sides = { %s }, cancel = %s, damage = %s, reach = %s, kind = "%s", travel = Vector2.new(0.0, %s) },'
                   % (key, name, round(L, 3), hits, sides, round(cancel, 3), per, reach, kind, -travel))
        print("%-12s %-18s %.2fs windows %s" % (key, name, L, ws))
    # the special is one clip here: Loop/End point at it too (the client plays only the start for this style)
    lua.append('\tTornadoLoop = { clip = "TS_Special_Seq", length = 0.333, hits = { { 0.0, 0.333 } }, sides = { "B" }, cancel = 0.333, damage = 0, reach = 11, kind = "light", travel = Vector2.new(0.0, 0.0) },')
    lua.append('\tTornadoEnd = { clip = "TS_Special_Seq", length = 0.333, hits = { { 0.0, 0.333 } }, sides = { "B" }, cancel = 0.333, damage = 0, reach = 11, kind = "light", travel = Vector2.new(0.0, 0.0) },')
    lua.append("}")
    lua.append("local TwinClips = {")
    for key, (rel, cat, name, speed) in LOOPS.items():
        c = load(rel)
        save(c, cat, name)
        lua.append('\t%s = { clip = "%s", length = %s, speed = %s },' % (key, name, round(length(c), 3), speed))
    for key, (rel, cat, name) in ONESHOTS.items():
        c = save(load(rel), cat, name)
        lua.append('\t%s = { clip = "%s", length = %s, speed = 0.0 },' % (key, name, round(length(c), 3)))
    # knocked down: hold the big hit's last frame, then get up through its reverse
    kn = load(ONESHOTS["KnockStart"][0])
    last = kn["keys"][-1][1]
    loop = dict(kn); loop["keys"] = [[0.0, last], [1.0, last]]; loop["rootMotion"] = [[0.0, 0, 0, 0, 0], [1.0, 0, 0, 0, 0]]
    save(loop, "07_Hit", "TS_Knock_Loop_Seq")
    idle0 = load(LOOPS["Idle"][0])["keys"][0][1]
    end = dict(kn); end["keys"] = [[0.0, last], [0.6, idle0]]; end["rootMotion"] = [[0.0, 0, 0, 0, 0], [0.6, 0, 0, 0, 0]]
    save(end, "07_Hit", "TS_Knock_End_Seq")
    lua.append('\tKnockLoop = { clip = "TS_Knock_Loop_Seq", length = 1.0, speed = 0.0 },')
    lua.append('\tKnockEnd = { clip = "TS_Knock_End_Seq", length = 0.6, speed = 0.0 },')
    # block from the best guard frame
    bp = block_pose()
    assert bp, "no guard frame found"
    print("block guard from", bp[2], "t", bp[3], "cross", bp[4], "deg")
    g = bp[1]
    for nm, keys, L in (("TS_Block_Start_Seq", [[0.0, idle0], [0.15, g]], 0.15), ("TS_Block_Loop_Seq", [[0.0, g], [1.0, g]], 1.0),
                        ("TS_Block_End_Seq", [[0.0, g], [0.3, idle0]], 0.3), ("TS_Block_Hit_Seq", [[0.0, g], [0.08, g], [0.4, g]], 0.4)):
        save({"fps": 60, "length": L, "keys": keys, "rootMotion": [[0.0, 0, 0, 0, 0], [L, 0, 0, 0, 0]]}, "08_Block", nm)
    for k, nm, L in (("BlockStart", "TS_Block_Start_Seq", 0.15), ("BlockLoop", "TS_Block_Loop_Seq", 10.0),
                     ("BlockEnd", "TS_Block_End_Seq", 0.3), ("BlockHit", "TS_Block_Hit_Seq", 0.4)):
        lua.append('\t%s = { clip = "%s", length = %s, speed = 0.0 },' % (k, nm, L))
    # jumps: great sword legs/torso/head, twin idle arms + swords
    for k, gsn, nm in (("JumpStart", "AS_Jump_Combat_Start_0_Seq", "TS_Jump_Start_Seq"), ("JumpLoop", "AS_Jump_Combat_Loop_0_Seq", "TS_Jump_Loop_Seq"),
                       ("JumpEnd", "AS_Jump_Combat_End_0_Seq", "TS_Jump_End_Seq")):
        src = json.load(open(os.path.join(GS, "05_Jump", "02_Jump_Combat", "01_Jump_Combat_0", gsn + ".r6.json")))
        keys = []
        for t, fr in src["keys"]:
            fr = dict(fr)
            for j in ("Right Arm", "Left Arm", "Handle", "HandleL"):
                fr[j] = idle0[j]
            keys.append([t, fr])
        c = dict(src); c["keys"] = keys
        cat = "05_Jump"
        save(c, cat, nm)
        lua.append('\t%s = { clip = "%s", length = %s, speed = 0.0 },' % (k, nm, round(length(c), 3)))
    # dodges = the directional runs, fast; rolls = the aerial evade
    for d, src in DODGE_SRC.items():   # dodges: the directional run, fast, with a real dash (root motion)
        c = load("Locomotion/Run/Anim_TS_" + src)
        c = scaled(c, length(c) / DODGE_LEN)
        vx, vz = DIRV[d]
        c = with_root(c, vx * DODGE_DIST, vz * DODGE_DIST, DODGE_TIME)
        save(c, "06_Dodge", "TS_Dodge_%s_Seq" % d)
        lua.append(TAB + 'Dodge_%s = { clip = "TS_Dodge_%s_Seq", length = %s, speed = %s, cancel = %s },' % (d, d, DODGE_LEN, round(DODGE_DIST / DODGE_TIME, 2), round(DODGE_TIME - 0.02, 2)))
    ev0 = load("Evade/Anim_TS_Evade_inplace")
    for d in DODGE_SRC:   # rolls: the aerial evade, faster, carried along the roll direction
        ev = scaled(ev0, length(ev0) / ROLL_LEN)
        vx, vz = DIRV[d]
        ev = with_root(ev, vx * ROLL_DIST, vz * ROLL_DIST, ROLL_TIME)
        save(ev, "06_Dodge", "TS_Roll_%s_Seq" % d)
        lua.append(TAB + 'Roll_%s = { clip = "TS_Roll_%s_Seq", length = %s, speed = %s, cancel = %s },' % (d, d, ROLL_LEN, round(ROLL_DIST / ROLL_TIME, 2), round(ROLL_TIME - 0.03, 2)))
    lua.append("}")
    lua.append("local TwinCooldowns = { Tornado = 6, Launcher = 3, Buff = 12, Dodge = 0.7, Roll = 1.1, RunAttack = 1.2 }")
    open(os.path.join(OUT, "MoveData_twin.luau"), "w", encoding="utf-8", newline="\n").write("\n".join(lua) + "\n")
    print("written", os.path.join(OUT, "MoveData_twin.luau"))


if __name__ == "__main__":
    main()
