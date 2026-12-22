#!/usr/bin/env bash
# Does every menu fit on the screen? Runs tools/menu_vis_bot.gd the way CI does.
#
#   GODOT=/path/to/godot bash tools/ci_menu_check.sh [only=name] [shots=before|shots=after]
#
# shots= needs a window (CI wraps it in xvfb-run); everything else runs headless.
# Exit 0 = every menu fits. Report: bot_reports/menu_vis_latest.md
set -u

GODOT="${GODOT:-godot}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPORT="$ROOT/bot_reports/menu_vis_latest.md"
LOG="$ROOT/bot_reports/menu_vis.log"
cd "$ROOT" || exit 1
mkdir -p bot_reports
rm -f "$REPORT"

if [ ! -d .godot/imported ]; then
	echo "First run: importing the game's art (a few minutes)..."
	timeout 1200 "$GODOT" --headless --path . --import > bot_reports/import.log 2>&1
fi

display=(--headless)
case " $* " in *" shots="*) display=(--rendering-driver opengl3 --audio-driver Dummy --resolution 1280x720) ;; esac

timeout --kill-after=10 1800 "$GODOT" "${display[@]}" --path . -s res://tools/menu_vis_bot.gd -- nopress gateonly "$@" > "$LOG" 2>&1
code=$?

# No report means the bot itself broke: never let that pass as "all menus fit".
if [ ! -s "$REPORT" ]; then
	echo "The menu bot did not finish (exit $code):"
	tail -30 "$LOG"
	exit 1
fi
if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then cat "$REPORT" >> "$GITHUB_STEP_SUMMARY"; fi
grep '^HIT' "$LOG" | grep -v 'canary'
grep '^=== Menu Visibility Bot' "$LOG"
[ "$code" -eq 0 ] || exit 1
