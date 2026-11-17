"""Loop seam pop (deg) between the last and first frame of every looping clip in a folder."""
import json, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import r6_polish as RP  # noqa: E402

D = sys.argv[1]
for a, _, fs in os.walk(D):
    for f in sorted(fs):
        if not f.endswith(".r6.json") or not ("Loop" in f or f == "AS_Idle_Combat_Seq.r6.json"):
            continue
        c = json.load(open(os.path.join(a, f))); L = c["keys"][-1][0]
        x = RP.interp_frame(c, 0); y = RP.interp_frame(c, L)
        res = []
        for j in x:
            d = abs(sum(p * q for p, q in zip(x[j][3:], y[j][3:])))
            res.append((2 * math.degrees(math.acos(min(1.0, d))), j))
        w = max(res)
        print("%-42s %6.2f %s" % (f, w[0], w[1]))
