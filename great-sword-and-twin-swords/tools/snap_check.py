"""Per-frame joint rotation jumps (60 Hz) for every clip: flags snaps the polish passes may have added.
  python -I snap_check.py <dir> [deg_per_frame=20]"""
import json, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import r6_polish as RP  # noqa: E402

def ang(a, b):
    d = abs(sum(x * y for x, y in zip(a[3:], b[3:])))
    return 2 * math.degrees(math.acos(min(1.0, d)))

d = sys.argv[1]; lim = float(sys.argv[2]) if len(sys.argv) > 2 else 20
tot = 0
for a, _, fs in os.walk(d):
    for f in sorted(fs):
        if not f.endswith(".r6.json"):
            continue
        c = json.load(open(os.path.join(a, f))); L = c["keys"][-1][0]; n = max(2, int(round(L * 60)) + 1)
        fr = [RP.interp_frame(c, L * i / (n - 1)) for i in range(n)]
        worst = {}
        for i in range(1, n):
            for j in fr[i]:
                v = ang(fr[i - 1][j], fr[i][j])
                if v > lim:
                    worst[j] = max(worst.get(j, 0), round(v, 1))
        if worst:
            tot += 1
            print(f"{f:42} {worst}")
print("clips with snaps >", lim, "deg/frame:", tot)
