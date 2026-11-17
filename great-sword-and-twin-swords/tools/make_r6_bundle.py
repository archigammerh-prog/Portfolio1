"""Pack every retargeted R6 clip (ue_to_r6.py output) into one text bundle for the Studio installer.

  python -I make_r6_bundle.py <r6_dir> <bundle.txt>

Block per clip:
  @@@ <category/.../ClipName>|<loop 0/1>|<priority>|<length s>|<fps>
  k <t>;<torso x,y,z,qx,qy,qz,qw>;<head q>;<right arm q>;<left arm q>;<right leg q>;<left leg q>;<handle q>[;<handleL q>]
     (handleL: the twin-sword style's left sword, Motor6D "HandleL" on the Left Arm; only when the clip has it)
  @@@ROOT <ServerStorage folder>   optional first line: install into that folder's Clips (default GreatSwordR6)
  ...
  r <t,x,y,z,yawDeg>;...      root motion (studs, HRP space at the clip start), every 2nd frame
"""
import json
import os
import sys

J = ["Torso", "Head", "Right Arm", "Left Arm", "Right Leg", "Left Leg", "Handle"]


def f(v):
    s = ("%.3f" % v).rstrip("0").rstrip(".")
    return "0" if s in ("-0", "", "-") else s


def priority(rel):
    top = rel.split("/")[0]
    if top == "01_Idle":
        return "Idle"
    if top in ("03_Walk", "04_Run", "05_Jump", "09_Turn"):
        return "Movement"
    return "Action"


def main(r6_dir, out, scripts=None):
    lines = []
    root = os.environ.get("BUNDLE_ROOT")
    if root:
        lines.append("@@@ROOT " + root)
    n = 0
    for d, _, fs in os.walk(r6_dir):
        for fn in sorted(fs):
            if not fn.endswith(".r6.json"):
                continue
            path = os.path.join(d, fn)
            rel = os.path.relpath(path, r6_dir).replace("\\", "/")[:-len(".r6.json")]
            clip = json.load(open(path))
            name = rel.split("/")[-1]
            loop = 1 if ("_Loop" in name or "Idle_Combat" in name or name == "AS_Idle_Seq") else 0
            lines.append("@@@ %s|%d|%s|%s|%s" % (rel, loop, priority(rel), f(clip["length"] or 0), f(clip["fps"])))
            for t, fr in clip["keys"]:
                # Torso and Handle carry a position (torso offset; grip slide on the fist), the rest rotation only
                parts = [f(t)] + [",".join(f(x) for x in (fr[j] if j in ("Torso", "Handle") else fr[j][3:])) for j in J]
                if "HandleL" in fr:
                    parts.append(",".join(f(x) for x in fr["HandleL"]))
                lines.append("k " + ";".join(parts))
            rm = clip["rootMotion"]
            base = rm[0]
            pts = []
            for i, r in enumerate(rm):
                if i % 2 == 0 or i == len(rm) - 1:
                    pts.append(",".join(f(v) for v in [r[0], r[1] - base[1], r[2] - base[2], r[3] - base[3], r[4] - base[4]]))
            lines.append("r " + ";".join(pts))
            n += 1
    for spec in scripts or []:  # "<ClassName>|<Service/Path/Name>|<source file>"
        cls, path, src = spec.split("|")
        body = open(src, encoding="utf-8").read().replace("\r\n", "\n")
        assert "\n@@@" not in body, src
        lines.append("@@@SRC %s %s" % (cls, path))
        lines.append(body.rstrip("\n"))
    with open(out, "w", encoding="utf-8", newline="\n") as fh:  # LF only: Studio keeps a stray CR in names
        fh.write("\n".join(lines) + "\n")
    print(n, "clips +", len(scripts or []), "scripts ->", out, os.path.getsize(out) // 1024, "KB")


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2], sys.argv[3:])
