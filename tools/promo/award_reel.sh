#!/bin/sh
# award_reel.sh <work dir> [python]  -> <work dir>/award_reel.mp4  (needs godot, xvfb-run, ffmpeg, numpy)
D="$1"; PY="${2:-python3}"; cd "$(dirname "$0")/../.." || exit 1; mkdir -p "$D/fr"
part() { LP_NUM_THREADS=1 xvfb-run -a -s "-screen 0 1080x1920x24" godot --path . --resolution 1080x1920 -s res://tools/promo/award_reel.gd -- "$D/fr" "$1" "$2" 2>&1 | grep -E "REEL|SCRIPT|ERROR.*gd"; }
part 0 226 & part 226 452 & part 452 670 & part 670 864 & wait
"$PY" tools/promo/award_reel_audio.py "$D/reel.wav"
ffmpeg -v error -y -framerate 30 -i "$D/fr/f%04d.jpg" -i "$D/reel.wav" -af loudnorm=I=-14:TP=-1.5:LRA=9 -ar 48000 -c:v libx264 -preset fast -crf 18 -maxrate 12M -bufsize 24M \
  -vf scale=out_color_matrix=bt709:out_range=tv,format=yuv420p -colorspace bt709 -color_primaries bt709 -color_trc bt709 -c:a aac -b:a 192k -shortest -movflags +faststart "$D/award_reel.mp4"
