"""Read Unreal Engine 5.0/5.1 editor .uasset animation packs without Unreal.

Reads AnimSequence packages (raw AnimDataModel bone tracks: every bone, every frame, uncompressed)
and the Skeleton package (bone names, parents, reference pose), straight from a .zip or a folder.

Usage:
  python -I ue_anim_export.py <pack.zip> <out_dir>

Output:
  <out_dir>/skeleton.json                 bones [{name, parent, ref: {pos, rot, scale}}]
  <out_dir>/clips/<relative path>.json    {name, fps, frames, length, bones: {bone: {pos, rot, scale}}}
     pos = [[x,y,z] per frame] (cm), rot = [[x,y,z,w] per frame], scale = [[x,y,z] per frame].
     A track with a single key is constant over the clip. Unreal axes: X forward, Y right, Z up,
     values in the bone's parent space (local), exactly as stored in the asset.
"""
import json
import os
import struct
import sys
import zipfile


class Reader:
    def __init__(self, b, o=0):
        self.b, self.o = b, o

    def i32(self):
        v = struct.unpack_from("<i", self.b, self.o)[0]; self.o += 4; return v

    def u32(self):
        v = struct.unpack_from("<I", self.b, self.o)[0]; self.o += 4; return v

    def i64(self):
        v = struct.unpack_from("<q", self.b, self.o)[0]; self.o += 8; return v

    def u8(self):
        v = self.b[self.o]; self.o += 1; return v

    def f32(self, n):
        v = struct.unpack_from("<%df" % n, self.b, self.o); self.o += 4 * n; return list(v)

    def f64(self, n):
        v = struct.unpack_from("<%dd" % n, self.b, self.o); self.o += 8 * n; return list(v)

    def fstr(self):
        n = self.i32()
        if n == 0:
            return ""
        if n > 0:
            s = self.b[self.o:self.o + n - 1].decode("latin1"); self.o += n; return s
        n = -n
        s = self.b[self.o:self.o + 2 * n - 2].decode("utf-16le"); self.o += 2 * n; return s


class Package:
    def __init__(self, b):
        self.b = b
        r = Reader(b)
        assert r.u32() == 0x9E2A83C1, "not a uasset"
        self.legacy = r.i32()
        if self.legacy != -4:
            r.i32()
        self.ue4 = r.i32()
        self.ue5 = r.i32() if self.legacy <= -8 else 0
        r.i32()  # licensee
        for _ in range(r.i32()):
            r.o += 20  # custom versions
        self.header_size = r.i32()
        r.fstr()  # folder
        self.flags = r.u32()
        name_count, name_off = r.i32(), r.i32()
        if self.ue5 >= 1008:
            r.i32(); r.i32()
        if not (self.flags & 0x80000000):
            r.fstr()  # localization id
        r.i32(); r.i32()  # gatherable text
        exp_count, exp_off = r.i32(), r.i32()
        imp_count, imp_off = r.i32(), r.i32()

        r.o = name_off
        self.names = []
        for _ in range(name_count):
            self.names.append(r.fstr())
            r.o += 4  # hashes

        r.o = imp_off
        self.imports = []
        for _ in range(imp_count):
            class_pkg, class_name = self.fname(r), self.fname(r)
            outer = r.i32()
            obj = self.fname(r)
            if self.ue4 >= 520:
                self.fname(r)  # package name
            if self.ue5 >= 1003:
                r.i32()  # import optional
            self.imports.append({"class": class_name, "name": obj, "outer": outer})

        r.o = exp_off
        self.exports = []
        for _ in range(exp_count):
            cls, sup, tmpl, outer = r.i32(), r.i32(), r.i32(), r.i32()
            name = self.fname(r)
            r.u32()
            size, off = r.i64(), r.i64()
            r.o += 12  # forced export, not for client, not for server
            if self.ue5 < 1005:
                r.o += 16  # package guid
            if self.ue5 >= 1006:
                r.o += 4
            r.o += 4  # package flags
            r.o += 8  # not always loaded for editor game, is asset
            if self.ue5 >= 1003:
                r.o += 4  # generate public hash
            r.o += 20  # dependency header
            self.exports.append({"class": self.class_name(cls), "name": name, "size": size, "off": off})

    def fname(self, r):
        i, n = r.i32(), r.i32()
        s = self.names[i]
        return s if n == 0 else "%s_%d" % (s, n - 1)

    def class_name(self, idx):
        if idx < 0:
            return self.imports[-idx - 1]["name"]
        if idx > 0:
            return self.exports[idx - 1]["name"]
        return "Class"

    def export(self, cls):
        return [e for e in self.exports if e["class"] == cls]

    # ------------------------------------------------------------ tagged properties
    NATIVE = {"Vector3f": ("f32", 3), "Quat4f": ("f32", 4), "Vector": ("f64", 3), "Quat": ("f64", 4),
              "Guid": ("raw", 16), "LinearColor": ("f32", 4), "Vector2D": ("f64", 2)}

    def read_tag(self, r):
        name = self.fname(r)
        if name == "None":
            return None
        tag = {"name": name, "type": self.fname(r)}
        tag["size"], tag["index"] = r.i32(), r.i32()
        t = tag["type"]
        if t == "StructProperty":
            tag["struct"] = self.fname(r); r.o += 16
        elif t == "BoolProperty":
            tag["bool"] = r.u8()
        elif t in ("ByteProperty", "EnumProperty"):
            tag["enum"] = self.fname(r)
        elif t in ("ArrayProperty", "SetProperty"):
            tag["inner"] = self.fname(r)
        elif t == "MapProperty":
            tag["inner"], tag["value"] = self.fname(r), self.fname(r)
        if r.u8():
            r.o += 16
        return tag

    def read_struct(self, r, struct_name, end=None):
        if struct_name in self.NATIVE:
            kind, n = self.NATIVE[struct_name]
            if kind == "raw":
                r.o += n; return None
            return getattr(r, kind)(n)
        return self.read_props(r)

    def read_props(self, r):
        out = {}
        while True:
            tag = self.read_tag(r)
            if tag is None:
                return out
            start = r.o
            try:
                out[tag["name"]] = self.read_value(r, tag)
            except Exception:
                out[tag["name"]] = None
            r.o = start + tag["size"]

    def read_value(self, r, tag):
        t = tag["type"]
        if t == "IntProperty":
            return r.i32()
        if t == "FloatProperty":
            return r.f32(1)[0]
        if t == "DoubleProperty":
            return r.f64(1)[0]
        if t == "NameProperty":
            return self.fname(r)
        if t == "StrProperty":
            return r.fstr()
        if t == "BoolProperty":
            return bool(tag["bool"])
        if t == "ObjectProperty":
            i = r.i32()
            return self.imports[-i - 1]["name"] if i < 0 else (self.exports[i - 1]["name"] if i > 0 else None)
        if t == "StructProperty":
            return self.read_struct(r, tag["struct"])
        if t == "ArrayProperty":
            n = r.i32()
            inner = tag["inner"]
            if inner == "StructProperty":
                itag = self.read_tag(r)
                return [self.read_struct(r, itag["struct"]) for _ in range(n)]
            if inner == "IntProperty":
                return [r.i32() for _ in range(n)]
            if inner == "FloatProperty":
                return r.f32(n)
            if inner == "NameProperty":
                return [self.fname(r) for _ in range(n)]
            return None
        return None


# ---------------------------------------------------------------- clips

def _keys(arr, nd):
    out = [[round(v, nd) + 0.0 for v in k] for k in arr or []]
    return out[:1] if out and all(k == out[0] for k in out) else out  # constant -> one key


def read_clip_ue4(pkg, b):
    """UE4.2x editor AnimSequence: tagged props, then (after a short header) the native
    RawAnimationData array: per track PosKeys/RotKeys/ScaleKeys, each BulkSerialized
    as (int32 element size, int32 count, raw floats)."""
    e = pkg.export("AnimSequence")[0]
    r = Reader(b, e["off"])
    props = pkg.read_props(r)
    names = props.get("AnimationTrackNames") or []
    maps = props.get("TrackToSkeletonMapTable") or []
    n = len(names)
    start = None
    for o in range(r.o, r.o + 128):
        c, es = struct.unpack_from("<ii", b, o)
        if c == n and es == 12:
            start = o
            break
    assert start is not None, "raw track array not found"
    r.o = start + 4
    tracks = {}

    def bulk(expect):
        es, cnt = r.i32(), r.i32()
        assert es == expect, "element size %d != %d" % (es, expect)
        vals = r.f32(cnt * es // 4)
        k = es // 4
        return [vals[i:i + k] for i in range(0, len(vals), k)]

    for i in range(n):
        pos, rot, scl = bulk(12), bulk(16), bulk(12)
        tracks[names[i]] = {"pos": _keys(pos, 4) or [[0.0, 0.0, 0.0]], "rot": _keys(rot, 6) or [[0.0, 0.0, 0.0, 1.0]],
                            "scale": _keys(scl, 5) or [[1.0, 1.0, 1.0]],  # empty track = identity
                            "boneTreeIndex": maps[i].get("BoneTreeIndex") if i < len(maps) else None}
    frames = props.get("NumFrames")
    length = props.get("SequenceLength")
    fps = round((frames - 1) / length, 3) if frames and length else 30.0
    return {"fps": fps, "frames": frames, "keys": frames, "length": length,
            "notifies": [t.get("TrackName") for t in props.get("AnimNotifyTracks") or [] if isinstance(t, dict)],
            "bones": tracks, "source": "UE4 RawAnimationData"}


def read_clip(b):
    pkg = Package(b)
    model = pkg.export("AnimDataModel")
    if not model:
        return read_clip_ue4(pkg, b)
    e = model[0]
    props = pkg.read_props(Reader(b, e["off"]))
    seq = pkg.export("AnimSequence")
    seq_props = pkg.read_props(Reader(b, seq[0]["off"])) if seq else {}
    rate = props.get("FrameRate") or {}
    fps = (rate.get("Numerator") or 30) / (rate.get("Denominator") or 1)
    keys = _keys
    bones = {}
    for tr in props.get("BoneAnimationTracks") or []:
        data = tr.get("InternalTrackData") or {}
        bones[tr["Name"]] = {
            "pos": keys(data.get("PosKeys"), 4),
            "rot": keys(data.get("RotKeys"), 6),
            "scale": keys(data.get("ScaleKeys"), 5),
            "boneTreeIndex": tr.get("BoneTreeIndex"),
        }
    return {
        "fps": fps,
        "frames": props.get("NumberOfFrames"),
        "keys": props.get("NumberOfKeys"),
        "length": props.get("PlayLength"),
        "notifies": [n.get("TrackName") for n in seq_props.get("AnimNotifyTracks") or [] if isinstance(n, dict)],
        "bones": bones,
    }


# ---------------------------------------------------------------- skeleton

def read_skeleton(b):
    """USkeleton: tagged props, then the native FReferenceSkeleton."""
    pkg = Package(b)
    e = pkg.export("Skeleton")[0]
    r = Reader(b, e["off"])
    props = pkg.read_props(r)
    end = e["off"] + e["size"]
    # after the tags: optional object guid (int32 bool), then BoneTree is already a tagged array;
    # the reference skeleton follows natively.
    if r.i32():
        r.o += 16
    n = r.i32()
    infos = []
    for _ in range(n):
        name = pkg.fname(r)
        parent = r.i32()
        infos.append((name, parent))
        r.fstr()  # export name (editor)
    m = r.i32()
    assert m == n, "bone pose count %d != bone count %d" % (m, n)
    poses = []
    for _ in range(m):
        if pkg.ue5 >= 1004:
            rot, pos, scl = r.f64(4), r.f64(3), r.f64(3)
        else:
            rot, pos, scl = r.f32(4), r.f32(3), r.f32(3)
        poses.append((rot, pos, scl))
    assert r.o <= end
    return [{"name": nm, "parent": par, "ref": {"rot": [round(v, 6) for v in p[0]],
                                                   "pos": [round(v, 4) for v in p[1]],
                                                   "scale": [round(v, 5) for v in p[2]]}}
            for (nm, par), p in zip(infos, poses)]


# ---------------------------------------------------------------- main

def iter_files(src):
    if src.lower().endswith(".zip"):
        z = zipfile.ZipFile(src)
        for i in z.infolist():
            if i.filename.endswith(".uasset"):
                yield i.filename, (lambda i=i: z.read(i))
    else:
        for d, _, fs in os.walk(src):
            for f in fs:
                if f.endswith(".uasset"):
                    p = os.path.join(d, f)
                    yield os.path.relpath(p, src).replace("\\", "/"), (lambda p=p: open(p, "rb").read())


def main(src, out):
    os.makedirs(out, exist_ok=True)
    index, failed = [], []
    for path, load in iter_files(src):
        b = load()
        base = os.path.splitext(path.split("/Animations/Sequence/")[-1])[0] if "/Animations/Sequence/" in path else None
        try:
            if path.endswith("_Skeleton.uasset"):
                bones = read_skeleton(b)
                with open(os.path.join(out, "skeleton.json"), "w") as fh:
                    json.dump({"bones": bones}, fh)
                print("skeleton:", len(bones), "bones")
                continue
            if base is None or b"AnimSequence" not in b:
                continue
            clip = read_clip(b)
            clip["name"] = os.path.basename(base)
            dst = os.path.join(out, "clips", base + ".json")
            os.makedirs(os.path.dirname(dst), exist_ok=True)
            with open(dst, "w") as fh:
                json.dump(clip, fh, separators=(",", ":"))
            index.append({"clip": base, "fps": clip["fps"], "frames": clip["frames"],
                          "length": clip["length"], "bones": len(clip["bones"])})
        except Exception as ex:  # keep going, report at the end
            failed.append((path, repr(ex)))
    with open(os.path.join(out, "index.json"), "w") as fh:
        json.dump({"clips": index, "failed": failed}, fh, indent=1)
    print("clips:", len(index), "failed:", len(failed))
    for f in failed[:20]:
        print("  FAIL", f)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
