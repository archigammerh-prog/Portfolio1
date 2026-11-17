#!/bin/sh
# Twin-sword clearance loop (vault: "Twin swords from UE 5.4 Control Rig clips"): head + leg leans, per-frame arm and
# blade paths for each sword, then smooth any joint the solvers made faster than the pre-polish copy.
#   sh tools/twin_polish.sh <clip dir> <pre-polish copy dir> [rounds=3]
set -e
cd "$(dirname "$0")/.."
R=$1; PRE=$2; N=${3:-3}
L=$(find "$R" -name "*.r6.json")
i=1
while [ $i -le $N ]; do
  TWIN=1 HEAD_MAX_DEG=60 python -I tools/polish_head.py "$R" 8 >/dev/null 2>&1 || true
  for P in "Left Leg" "Right Leg"; do TWIN=1 POLISH_PART="$P" HEAD_MAX_DEG=54 python -I tools/polish_head.py "$R" 8 >/dev/null 2>&1 || true; done
  for S in L R; do
    if [ $S = L ]; then J=HandleL; A="Left Arm"; else J=Handle; A="Right Arm"; fi
    TWIN=1 TWIN_SIDE=$S TRACK_JOINT="$A" TRACK_MAX_DEG=48 python -I tools/polish_clay_track.py $L >/dev/null 2>&1 || true
    TWIN=1 TWIN_SIDE=$S TRACK_JOINT=$J TRACK_MAX_DEG=90 python -I tools/polish_clay_track.py $L >/dev/null 2>&1 || true
  done
  python -I tools/twin_snapdiff.py "$R" "$PRE" --fix
  echo "round $i: $(TWIN=1 python -I tools/verify_all.py "$R" 8 2>&1 | tail -1) | slower-than-source joints: $(python -I tools/twin_snapdiff.py "$R" "$PRE" | wc -l)"
  i=$((i+1))
done
