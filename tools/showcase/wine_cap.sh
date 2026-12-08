#!/bin/bash
# wine_cap.sh NAME PLAN (--movie SCENARIO | --save SHA --lockstep) [rml up args…] — the 2nd showcase's clips: a plan of
# tools/showcase/video run on the REAL exe under wine (the loader's tools/rml), 1920×1080, one BMP per tick, encoded to
# $OUT/NAME_<clip>.mkv (RGB x264, near lossless).  Lockstep is required: without it the game skips Presents when it
# falls behind and the dump drops frames.  Movies recorded without the sim rows replay differently with them on, so
# they are off unless SIMDEF=0 (the settings page from a save: SIMDEF=0, so the preset reads Rebalanced).
#   OUT=/mnt/ephemeral/rml-showcase2/clips tools/showcase/wine_cap.sh CREQ plan_req --movie request-refused-nothing --pace turbo
#   EXTRA_MODS=wide-backgrounds EXTRA_CFG=setup_trust=wide-backgrounds …: more mods (appended to --mods) / loader cfg
#   (appended to the one --cfg list); both default empty
#   scouting first (one frame every 30 ticks): video.plan=plan_scout video.step=30 video.stop=F (see README.md)
set -u
HERE=$(cd "$(dirname "$0")" && pwd); MODS_REPO=$(cd "$HERE/../.." && pwd); LOADER=$(cd "$MODS_REPO/../recettear-mod-loader" && pwd)
OUT=${OUT:-/mnt/ephemeral/rml-showcase2/clips}; N=$1 P=$2; shift 2
# rml finds mods in $RML_MODS/mods: a scratch repo = the real mods + the video tool mod
STAGE=$(mktemp -d); mkdir -p "$STAGE/mods"
for m in "$MODS_REPO"/mods/*; do ln -s "$m" "$STAGE/mods/"; done; ln -s "$HERE/video" "$STAGE/mods/video"
export RML_MODS=$STAGE LP_NUM_THREADS=4
MODCFG=${MODCFG:-}
[ "${SIMDEF:-1}" = 0 ] || MODCFG="rebalance.combo_keep=false rebalance.late_orders=false rebalance.gear_upgrades=false rebalance.skip_seen=false $MODCFG"
cd "$LOADER"
tools/rml up "$N" "$@" --mods display,first-person,free-camera,rebalance,unlock-menu,wardrobe,video,deal_log${EXTRA_MODS:+,$EXTRA_MODS} --screen 1920x1080 \
  --cfg width=1920 height=1080 aspect=fill display=borderless fps=60 ${EXTRA_CFG:-} \
  --modcfg display.fps=60 free-camera.help=off first-person.help=off video.plan="$P" $MODCFG >/dev/null || exit 1
D=/mnt/ephemeral/recettear-mod-loader/runs/$N
until [ -e "$D/mods/video/done.txt" ]; do sleep 10; done
sleep 3; mkdir -p "$OUT"
for c in $(ls "$D"/mods/video/*_00001.bmp | sed 's/_00001.bmp//'); do
  b=$(basename "$c"); ffmpeg -v error -y -framerate 60 -i "${c}_%05d.bmp" -c:v libx264rgb -crf 6 -preset fast "$OUT/${N}_$b.mkv" && rm "${c}"_*.bmp
done
cp "$D/rml.log" "$OUT/$N.log"; tools/rml down "$N"; rm -rf "$STAGE"; echo "$N done"
