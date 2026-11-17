"""Joints the polish passes made turn faster than the pre-polish copy (>12 deg per 1/60 s over the source).
  python -I twin_snapdiff.py <dir> <pre-polish dir> [--fix]   (--fix: smooth_joint.py on each, lim 35, window 8)"""
import json, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import twin_r6  # noqa
import r6_polish as RP
def ang(a, b):
    d = abs(sum(x * y for x, y in zip(a[3:], b[3:]))); return 2 * math.degrees(math.acos(min(1.0, d)))
def steps(c):
    L = c["keys"][-1][0]; n = max(2, int(round(L * 60)) + 1)
    fr = [RP.interp_frame(c, L * i / (n - 1)) for i in range(n)]
    return fr
new, old = sys.argv[1], sys.argv[2]
FIX = "--fix" in sys.argv
out = []
for d, _, fs in os.walk(new):
    for f in fs:
        if not f.endswith(".r6.json"): continue
        a = json.load(open(os.path.join(d, f))); b = json.load(open(os.path.join(old, os.path.relpath(os.path.join(d, f), new))))
        fa, fb = steps(a), steps(b)
        worst = {}
        for i in range(1, min(len(fa), len(fb))):
            for j in fa[i]:
                if j in fb[i]:
                    ex = ang(fa[i - 1][j], fa[i][j]) - ang(fb[i - 1][j], fb[i][j])
                    if ex > 12: worst[j] = max(worst.get(j, 0), round(ex, 1))
        if worst: out.append((os.path.relpath(os.path.join(d, f), new), worst))
import subprocess
for p, js in out:
    if FIX:
        for j in js:
            subprocess.run([sys.executable, "-I", os.path.join(os.path.dirname(os.path.abspath(__file__)), "smooth_joint.py"), os.path.join(new, p), j, "35", "8"], capture_output=True)
    else:
        print((p, js))
