"""Swap r6_verify's blade samples for the real claymore (from the Blender mesh), so verify/polish test the real
silhouette: import this before running r6_verify / r6_polish. CLAY_SCALE picks the shown size (default 2.5: the sword
is shown 2.5x since 2026-11-15; blade_samples_x250 = the 1.25x samples doubled)."""
import json
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import r6_verify as V  # noqa: E402

if os.environ.get("TWIN") == "1":   # twin-sword style: both dancer swords instead of the claymore (twin_r6.py)
    import twin_r6  # noqa: E402,F401
    SCALE = None
else:
    SCALE = os.environ.get("CLAY_SCALE", "2.5")
if SCALE is not None:
    SRC = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "assets", "models", "claymore",
                       "blade_samples_x%s.json" % {"1.25": "125", "2.5": "250"}[SCALE])
    V.SAMPLES = [tuple(s) for s in json.load(open(SRC))]
    V.RA_EXEMPT = 1.2 * float(SCALE) / 1.25   # claymore: grip + spiked guard reach 1.15 studs per 1.25x above the grip point
