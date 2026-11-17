#!/bin/sh
# Twin-sword bundle: the twin moveset clips (installed into ServerStorage.TwinSwordR6.Clips) + every combat script,
# packed into a PNG for ServerStorage.GSBundleInstaller. Usage: sh tools/build_twin_bundle.sh <out.png>
set -e
cd "$(dirname "$0")/.."
BUNDLE_ROOT=TwinSwordR6 python -I tools/make_r6_bundle.py assets/animations/twin-sword/moveset assets/animations/TwinSwordR6.bundle.txt \
  "ModuleScript|ReplicatedStorage/GreatSwordShared/MoveData|src/shared/GreatSword/MoveData.luau" \
  "ModuleScript|ReplicatedStorage/GreatSwordShared/SwingArcs|src/shared/GreatSword/SwingArcs.luau" \
  "ModuleScript|ReplicatedStorage/GreatSwordShared/GreatSwordVFX|src/shared/GreatSword/GreatSwordVFX.luau" \
  "LocalScript|StarterPlayer/StarterPlayerScripts/GreatSwordClient|src/client/GreatSword/CombatClient.client.luau" \
  "Script|ServerScriptService/GreatSwordCombat|src/server/GreatSword/CombatServer.server.luau" \
  "ModuleScript|ReplicatedStorage/GSTestRunner|tools/gs_test_runner.luau"
python - "$1" <<'PY'
import math, struct, sys, zlib
from PIL import Image
data = open("assets/animations/TwinSwordR6.bundle.txt", "rb").read()
blob = struct.pack(">II", len(data), zlib.crc32(data)) + data
W = 1024; H = math.ceil(len(blob) / 3 / W); blob += b"\0" * (W * H * 3 - len(blob))
Image.frombytes("RGB", (W, H), blob).save(sys.argv[1], optimize=True)
back = Image.open(sys.argv[1]).tobytes(); n, c = struct.unpack(">II", back[:8]); assert back[8:8 + n] == data
print("packed", W, H, len(data))
PY
