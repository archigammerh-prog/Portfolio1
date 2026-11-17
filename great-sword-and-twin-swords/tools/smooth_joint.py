"""Smooth snaps in one joint's rotation: where a 60 Hz step exceeds LIM deg (and the source had none that big),
blend the joint over a window with a slerp ramp across the jump. Then the caller re-verifies clearance.
  python -I smooth_joint.py <clip.r6.json> <joint> [lim=30] [half_window=6]"""
import json, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import r6_polish as RP  # noqa: E402

def qn(q):
    l = math.sqrt(sum(x * x for x in q)); return [x / l for x in q]

def slerp(a, b, t):
    if sum(x * y for x, y in zip(a, b)) < 0:
        b = [-x for x in b]
    d = min(1.0, abs(sum(x * y for x, y in zip(a, b))))
    th = math.acos(d)
    if th < 1e-5:
        return qn([x + (y - x) * t for x, y in zip(a, b)])
    s = math.sin(th)
    return qn([(math.sin((1 - t) * th) * x + math.sin(t * th) * y) / s for x, y in zip(a, b)])

def ang(a, b):
    return 2 * math.degrees(math.acos(min(1.0, abs(sum(x * y for x, y in zip(a, b))))))

if __name__ == "__main__":
    path, joint = sys.argv[1], sys.argv[2]
    lim = float(sys.argv[3]) if len(sys.argv) > 3 else 30
    H = int(sys.argv[4]) if len(sys.argv) > 4 else 6
    c = json.load(open(path)); L = c["keys"][-1][0]; n = int(round(L * 60)) + 1
    times = [L * i / (n - 1) for i in range(n)]
    fr = [RP.interp_frame(c, t) for t in times]
    jumps = [i for i in range(1, n) if ang(fr[i - 1][joint][3:], fr[i][joint][3:]) > lim]
    done = 0
    for i in jumps:
        a0, b0 = max(0, i - H), min(n - 1, i + H)
        qa, qb = fr[a0][joint][3:], fr[b0][joint][3:]
        for k in range(a0 + 1, b0):
            t = (k - a0) / (b0 - a0); t = t * t * (3 - 2 * t)
            fr[k][joint] = fr[k][joint][:3] + slerp(qa, qb, t)
        done += 1
    if done:
        c["keys"] = [[round(times[i], 4), {j: [round(v, 5) for v in val] for j, val in fr[i].items()}] for i in range(n)]
        json.dump(c, open(path, "w"), separators=(",", ":"))
    print(os.path.basename(path), joint, "smoothed", done, "jumps")
