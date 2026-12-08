#!/bin/bash
# summ_cap.sh NAME ARG [WxH] — the 3rd showcase's summoners clips: video/plan_summ.lua (video.arg = ARG: arche | sana |
# stella | camp) on the REAL exe under wine (the loader's tools/rml), movie guild-roster-8 cut at f1330, mods summoners
# + wide-backgrounds, one BMP per tick → $OUT/NAME_<clip>.mkv (RGB x264, near lossless).  WxH: 1920x1080 (default) or
# a small size + STEP=N (video.step: every Nth tick) for scouting.  SOTES = the Fortune Summoners folder (wine path).
set -u
HERE=$(cd "$(dirname "$0")" && pwd); MODS_REPO=$(cd "$HERE/../.." && pwd); LOADER=$(cd "$MODS_REPO/../recettear-mod-loader" && pwd)
OUT=${OUT:-/mnt/ephemeral/rml-showcase3/clips}; N=$1 ARG=$2; SIZE=${3:-1920x1080}; W=${SIZE%x*}; H=${SIZE#*x}
SOTES=${SOTES:-'Z:\mnt\ephemeral\opensummoners\game\ense\'}
STAGE=$(mktemp -d); mkdir -p "$STAGE/mods"
for m in "$MODS_REPO"/mods/*; do ln -s "$m" "$STAGE/mods/"; done; ln -s "$HERE/video" "$STAGE/mods/video"
export RML_MODS=$STAGE LP_NUM_THREADS=4
cd "$LOADER"
tools/rml down "$N" >/dev/null 2>&1
tools/rml up "$N" --movie guild-roster-8 --cut 1330 --pace turbo --mods summoners,wide-backgrounds,display,video --screen "$SIZE" --timeout 400 \
  --cfg width=$W height=$H aspect=fill display=borderless fps=60 setup_trust=summoners,wide-backgrounds \
  --modcfg display.fps=60 video.plan=plan_summ video.arg="$ARG" video.step=${STEP:-1} "summoners.sotes_dir=$SOTES" >/dev/null || { echo "$N: up failed"; exit 1; }
D=/mnt/ephemeral/recettear-mod-loader/runs/$N
until [ -e "$D/mods/video/done.txt" ]; do sleep 10; done
sleep 3; mkdir -p "$OUT"
for c in $(ls "$D"/mods/video/*_00001.bmp | sed 's/_00001.bmp//'); do
  b=$(basename "$c"); ffmpeg -v error -y -framerate 60 -i "${c}_%05d.bmp" -c:v libx264rgb -crf 6 -preset fast "$OUT/${N}_$b.mkv" && rm "${c}"_*.bmp
done
cp "$D/rml.log" "$OUT/$N.log"; tools/rml down "$N"; rm -rf "$STAGE"; echo "$N done"
