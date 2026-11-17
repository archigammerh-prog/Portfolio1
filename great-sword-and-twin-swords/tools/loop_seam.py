"""Make a looping clip seamless: blend each joint over the last N frames (60 Hz) toward frame 0 so the wrap has no pop.
  python -I loop_seam.py <clip.r6.json> [frames=10]"""
import json, math, os, sys
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import r6_polish as RP  # noqa: E402
from smooth_joint import slerp  # noqa: E402

path = sys.argv[1]; N = int(sys.argv[2]) if len(sys.argv) > 2 else 10
c = json.load(open(path)); L = c["keys"][-1][0]; n = int(round(L * 60)) + 1
times = [L * i / (n - 1) for i in range(n)]
fr = [RP.interp_frame(c, t) for t in times]
first = fr[0]
def _gap(j):
    d = abs(sum(p * q for p, q in zip(fr[0][j][3:], fr[-1][j][3:])))
    return 2 * math.degrees(math.acos(min(1.0, d)))
# only joints that actually pop at the wrap (a spinning torso already lines up after its full turn: blending it
# toward frame 0 would fight the spin)
joints = [j for j in first if _gap(j) > 1.0]
for i in range(n - N, n):
    w = (i - (n - N - 1)) / N; w = w * w * (3 - 2 * w)
    for j in joints:
        a, b = fr[i][j], first[j]
        pos = [a[k] + (b[k] - a[k]) * w for k in range(3)]
        fr[i][j] = pos + slerp(a[3:], b[3:], w)
c["keys"] = [[round(times[i], 4), {j: [round(v, 5) for v in val] for j, val in fr[i].items()}] for i in range(n)]
json.dump(c, open(path, "w"), separators=(",", ":"))
print(os.path.basename(path), "seam blended over", N, "frames for", joints)
