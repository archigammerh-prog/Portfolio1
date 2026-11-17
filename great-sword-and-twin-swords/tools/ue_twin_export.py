"""Export the BCD "Cool Twin Sword Anims" pack (.uasset, extracted to assets/animations/twin-sword/source) to JSON.

  python -I ue_twin_export.py <source_dir> <out_dir>

Same output as ue_anim_export.py (skeleton.json + clips/<rel>.json + index.json). That script only picks up clips
under "/Animations/Sequence/"; this pack keeps them under "Animations/CoolTwinSwordAnims/InPlace/...", so this
wrapper walks the folder itself and calls the same readers. The pack is UE 5.4: its clips keep their keys as Control
Rig channels, read by ue54_ctrlrig.py when the raw-track reader finds nothing.
"""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ue_anim_export as UE  # noqa: E402
import ue54_ctrlrig as CR  # noqa: E402


def main(src, out):
    os.makedirs(out, exist_ok=True)
    index, failed = [], []
    for dirpath, _, files in os.walk(src):
        for fn in files:
            if not fn.endswith(".uasset"):
                continue
            path = os.path.join(dirpath, fn)
            rel = os.path.relpath(path, src).replace("\\", "/")
            b = open(path, "rb").read()
            try:
                if fn.endswith("_Skeleton_TwinSword.uasset") or fn.endswith("_Skeleton.uasset"):
                    bones = UE.read_skeleton(b)
                    with open(os.path.join(out, "skeleton.json"), "w") as fh:
                        json.dump({"bones": bones}, fh)
                    print("skeleton:", len(bones), "bones")
                    continue
                if "/CoolTwinSwordAnims/" not in "/" + rel or b"AnimSequence" not in b:
                    continue
                base = os.path.splitext(rel.split("CoolTwinSwordAnims/", 1)[1])[0]
                try:
                    clip = UE.read_clip(b)
                except AssertionError:
                    clip = CR.read_clip(b)   # UE 5.2+ sequencer data model (Control Rig channels)
                clip["name"] = os.path.basename(base)
                dst = os.path.join(out, "clips", base + ".json")
                os.makedirs(os.path.dirname(dst), exist_ok=True)
                with open(dst, "w") as fh:
                    json.dump(clip, fh, separators=(",", ":"))
                index.append({"clip": base, "fps": clip["fps"], "frames": clip["frames"],
                              "length": clip["length"], "bones": len(clip["bones"])})
            except Exception as ex:  # keep going, report at the end
                failed.append((rel, repr(ex)))
    with open(os.path.join(out, "index.json"), "w") as fh:
        json.dump({"clips": index, "failed": failed}, fh, indent=1)
    print("clips:", len(index), "failed:", len(failed))
    for f in failed[:20]:
        print("  FAIL", f)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
