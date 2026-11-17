"""Pack the seer-lab Rojo tree (default.project.json mapping) plus the Blender animation pack into one text
bundle that Studio can import without Rojo: tools/install_bundle.luau reads it through
StudioService:PromptImportFile and creates every script where Rojo would.

Bundle format: blocks starting with a line "@@@ <ClassName> <Dot.Path>" followed by the source text. Paths use "/" (names may contain dots).
ClassName "AnimPack" = animation pack text (vfx-video-rebuild AnimPackLoader format).
"""
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MAP = [
    ("src/shared", "ReplicatedStorage.Shared"),
    ("src/server", "ServerScriptService.Server"),
    ("src/client", "StarterPlayer.StarterPlayerScripts.Client"),
    ("src/character", "StarterPlayer.StarterCharacterScripts"),
    ("tests", "ServerStorage.Tests"),
]
OUT = os.path.join(ROOT, "build", "SeerLab.bundle.txt")


def classify(fn):
    for suffix, cls in ((".server.luau", "Script"), (".client.luau", "LocalScript"), (".luau", "ModuleScript")):
        if fn.endswith(suffix):
            return fn[: -len(suffix)], cls
    return None, None


def main():
    blocks = []
    for rel, dest in MAP:
        base = os.path.join(ROOT, rel)
        for dirpath, _, files in os.walk(base):
            for fn in sorted(files):
                name, cls = classify(fn)
                if not cls:
                    continue
                sub = os.path.relpath(dirpath, base)
                parts = [] if sub == "." else sub.replace("\\", "/").split("/")
                path = "/".join(dest.split(".") + parts + [name])
                src = open(os.path.join(dirpath, fn), encoding="utf-8").read().replace("\r\n", "\n")
                assert "\n@@@ " not in src
                blocks.append(f"@@@ {cls} {path}\n{src}")
    anims = os.path.join(ROOT, "assets", "animations", "Seer.anims.txt")
    blocks.append("@@@ AnimPack ServerStorage/SeerAnimPack\n" + open(anims, encoding="utf-8").read())
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    text = "\n".join(blocks)
    with open(OUT, "w", encoding="utf-8", newline="\n") as fh:
        fh.write(text)
    print(f"{len(blocks)} blocks, {len(text)} chars -> {OUT}")


if __name__ == "__main__":
    main()
