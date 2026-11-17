"""Read UE 5.2+ editor AnimSequences that keep their keys in an AnimationSequencerDataModel (Control Rig FK channels).

UE 5.2+ no longer stores raw bone tracks in the AnimSequence: the editor data model is a MovieScene with one
MovieSceneControlRigParameterSection whose TransformParameterNamesAndCurves hold, per bone "<bone>_CONTROL",
9 MovieSceneFloatChannels: Translation X Y Z (cm), Rotation X Y Z (Euler degrees: Roll, Pitch, Yaw) and Scale X Y Z,
in the bone's parent space (FK rig, Direct mode). UE 5.4 also changed the property-tag layout, so instead of parsing
tags this reader finds the channels by their binary shape (tested on the BCD "Cool Twin Sword Anims" pack,
package UE5 version 1009):

  keyed channel:    int32 4, int32 N, N x int32 frame times (ascending) | int32 28, int32 N, N x 28-byte values
                    (the float value first) | float default, int32 hasDefault
  constant channel: int32 4, int32 0, int32 28, int32 0 | float default, int32 1

Channels follow each bone's "ParameterName" FName in order (9 per bone). Bone name = the FName ending in
"_CONTROL" 25 bytes after the ParameterName FName. Length = float 25 bytes after the "SequenceLength" FName.

Output dict like ue_anim_export.read_clip: {fps, frames, keys, length, notifies, bones: {bone: {pos, rot, scale}}} with pos in cm,
rot as quaternions [x, y, z, w] (FRotator -> FQuat exactly as Unreal does it), one entry per frame (frames 0..N-1).
"""
import math
import os
import struct
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import ue_anim_export as UE  # noqa: E402


def rotator_quat(roll, pitch, yaw):
    """FRotator(Pitch, Yaw, Roll).Quaternion() (degrees in)"""
    d = math.pi / 360.0
    sp, cp = math.sin(pitch * d), math.cos(pitch * d)
    sy, cy = math.sin(yaw * d), math.cos(yaw * d)
    sr, cr = math.sin(roll * d), math.cos(roll * d)
    return [cr * sp * sy - sr * cp * cy, -cr * sp * cy - sr * cp * sy, cr * cp * sy - sr * sp * cy, cr * cp * cy + sr * sp * sy]


def _channels(blob, start, end):
    """the float channels in blob[start:end], in order: list of (times, values) or ('const', default)"""
    out = []
    i = start
    while i < end - 16 and len(out) < 9:
        es, n = struct.unpack_from("<ii", blob, i)
        if es == 4 and 0 <= n < 100000:
            j = i + 8 + 4 * n
            if j + 8 <= len(blob):
                es2, n2 = struct.unpack_from("<ii", blob, j)
                if es2 == 28 and n2 == n:
                    ok = True
                    if n > 1:
                        t = struct.unpack_from("<%di" % n, blob, i + 8)
                        ok = all(t[k] < t[k + 1] for k in range(n - 1))
                    if ok:
                        vals_off = j + 8
                        if n == 0:
                            dv = struct.unpack_from("<f", blob, vals_off)[0]
                            out.append(("const", dv))
                        else:
                            t = struct.unpack_from("<%di" % n, blob, i + 8)
                            v = [struct.unpack_from("<f", blob, vals_off + 28 * k)[0] for k in range(n)]
                            out.append((list(t), v))
                        i = vals_off + 28 * n + 8
                        continue
        i += 1
    return out


def _sample(ch, f):
    if ch[0] == "const":
        return ch[1]
    t, v = ch
    if f <= t[0]:
        return v[0]
    if f >= t[-1]:
        return v[-1]
    for k in range(1, len(t)):
        if t[k] >= f:
            u = (f - t[k - 1]) / (t[k] - t[k - 1])
            return v[k - 1] + (v[k] - v[k - 1]) * u
    return v[-1]


def read_clip(b):
    pk = UE.Package(b)
    names = pk.names
    idx = {n: i for i, n in enumerate(names)}
    sec = [e for e in pk.exports if e["class"] == "MovieSceneControlRigParameterSection"]
    assert sec, "no control rig section (not a UE 5.2+ sequencer data model clip)"
    e = sec[0]
    blob = b[e["off"]:e["off"] + e["size"]]
    pn = idx["ParameterName"]
    hits = [i for i in range(len(blob) - 8) if struct.unpack_from("<ii", blob, i) == (pn, 0)]
    bones = {}
    nframes = 0
    chans_by_bone = {}
    for hi, h in enumerate(hits):
        ni = struct.unpack_from("<i", blob, h + 25)[0]
        nm = names[ni] if 0 <= ni < len(names) else ""
        if not nm.endswith("_CONTROL"):
            continue
        end = hits[hi + 1] if hi + 1 < len(hits) else len(blob)
        ch = _channels(blob, h, end)
        if len(ch) != 9:
            raise AssertionError("bone %s: %d channels" % (nm, len(ch)))
        chans_by_bone[nm[:-len("_CONTROL")]] = ch
        for c in ch:
            if c[0] != "const":
                nframes = max(nframes, c[0][-1] + 1)
    # length
    an = [x for x in pk.exports if x["class"] == "AnimSequence"][0]
    ab = b[an["off"]:an["off"] + an["size"]]
    sl = idx["SequenceLength"]
    length = None
    for k in range(len(ab) - 8):
        if struct.unpack_from("<ii", ab, k) == (sl, 0):
            length = struct.unpack_from("<f", ab, k + 25)[0]
            break
    nframes = max(nframes, 1)
    fps = (nframes - 1) / length if length and nframes > 1 else 30.0
    for bone, ch in chans_by_bone.items():
        pos, rot, scl = [], [], []
        for f in range(nframes):
            s = [_sample(c, f) for c in ch]
            pos.append(s[0:3])
            rot.append(rotator_quat(s[3], s[4], s[5]))
            scl.append(s[6:9])
        bones[bone] = {"pos": pos, "rot": rot, "scale": scl}
    return {"fps": fps, "frames": nframes, "keys": nframes, "length": length if length else (nframes - 1) / fps,
            "notifies": [], "bones": bones}
