#!/usr/bin/env bash
# Linux/CI twin of tools/health_check.ps1 (the "Health Bot").
#
#   GODOT=/path/to/godot bash tools/ci_godot_tests.sh [name-filter ...]
#
# 1. import  - `--headless --import` so every class_name / resource is known
# 2. scan    - `--headless --editor --quit-after 200`, fails on script errors
# 3. tests   - every scripts/tests/*_smoke.gd / *_test.gd + tools/test_*.gd,
#              run headless. A test FAILS on a non-zero exit, a timeout, or
#              any SCRIPT ERROR / Parse Error line in its log.
#
# Writes bot_reports/health_ci.md (also appended to the GitHub job summary)
# and one log per test under bot_reports/health_logs/. Exit code = problems.
set -u

GODOT="${GODOT:-godot}"
TIMEOUT="${TEST_TIMEOUT:-240}"
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
REPORTS="$ROOT/bot_reports"
LOGS="$REPORTS/health_logs"
REPORT="$REPORTS/health_ci.md"
mkdir -p "$LOGS"
rm -f "$LOGS"/*.log

# Keep in step with $Skip in tools/health_check.ps1: screenshot / preview
# tools that need a real GPU window (the _packer_pad_* ones also load a
# personal save), not real tests.
SKIP="gpu3d_capture_test lesson_screenshots _computer_pad_test _packer_pad_cursor_test _packer_pad_flow_test"
ERR_RE='SCRIPT ERROR|Parse Error|Failed to load script|Compile Error|Could not resolve|Invalid call|Nonexistent function|Trying to assign value|Cannot infer the type|ERROR: .*\.gd'

problems=0
: > "$REPORT"
say() { printf '%s\n' "$*" >> "$REPORT"; }

run_godot() {  # run_godot <log-name> <secs> <args...>
	local name="$1" secs="$2"; shift 2
	local log="$LOGS/$name.log"
	(cd "$ROOT" && timeout --kill-after=10 "$secs" "$GODOT" "$@") > "$log" 2>&1
	echo $?
}

say "# Health Bot (CI)"
say ""
say "Godot: \`$("$GODOT" --version 2>/dev/null | head -1)\`"
say ""

# -- 1. import ----------------------------------------------------------------
echo "[1/3] import..."
run_godot import 900 --headless --path . --import > /dev/null

# -- 2. editor scan -----------------------------------------------------------
echo "[2/3] editor scan..."
code=$(run_godot scan 600 --headless --path . --editor --quit-after 200)
say "## Editor scan"
scan_errs=$(grep -E "$ERR_RE" "$LOGS/scan.log" | sort -u)
if [ "$code" = "124" ]; then problems=$((problems + 1)); say "**TIMED OUT** after 600s."; fi
if [ -z "$scan_errs" ]; then
	say "Clean."
else
	n=$(printf '%s\n' "$scan_errs" | wc -l)
	problems=$((problems + n))
	say "**$n error line(s):**"
	say '```'
	printf '%s\n' "$scan_errs" | head -80 >> "$REPORT"
	say '```'
fi

# -- 3. tests -----------------------------------------------------------------
cd "$ROOT"
tests=$(ls scripts/tests/*_smoke.gd scripts/tests/*_test.gd tools/test_*.gd 2>/dev/null | sort)
total=0; passed=0; table=""; fails=""
for t in $tests; do
	base=$(basename "$t" .gd)
	case " $SKIP " in *" $base "*) continue ;; esac
	if [ "$#" -gt 0 ]; then
		keep=0
		for f in "$@"; do case "$base" in *"$f"*) keep=1 ;; esac; done
		[ "$keep" = 1 ] || continue
	fi
	total=$((total + 1))
	echo "[3/3] test $total  $base"
	t0=$(date +%s)
	code=$(run_godot "$base" "$TIMEOUT" --headless --path . --script "res://$t")
	secs=$(( $(date +%s) - t0 ))
	errs=$(grep -E "$ERR_RE" "$LOGS/$base.log" | sort -u | head -30)
	if [ "$code" = "0" ] && [ -z "$errs" ]; then
		passed=$((passed + 1)); table+="| ok | $base | $code | $secs |"$'\n'
	else
		problems=$((problems + 1))
		mark="**FAIL**"; [ "$code" = "124" ] && mark="**TIMEOUT**"
		table+="| $mark | $base | $code | $secs |"$'\n'
		echo "      $mark $base (exit $code, ${secs}s)"
		{ [ -n "$errs" ] && printf '%s\n' "$errs" || grep -E 'FAIL' "$LOGS/$base.log" || tail -5 "$LOGS/$base.log"; } | head -10
		fails+=$'\n'"### FAIL: $base"$'\n'"Rerun: \`godot --headless --path . --script res://$t\`"$'\n''```'$'\n'
		if [ "$code" = "124" ]; then fails+="timed out after ${TIMEOUT}s"$'\n'; fi
		if [ -n "$errs" ]; then fails+="$errs"$'\n'; else fails+="$(tail -25 "$LOGS/$base.log")"$'\n'; fi
		fails+='```'$'\n'
	fi
done

say ""
say "## Tests"
say "$passed / $total passed."
say ""
say "| | test | exit | secs |"
say "|---|---|---|---|"
printf '%s' "$table" >> "$REPORT"
printf '%s' "$fails" >> "$REPORT"
say ""
say "**Problems: $problems**"

if [ -n "${GITHUB_STEP_SUMMARY:-}" ]; then cat "$REPORT" >> "$GITHUB_STEP_SUMMARY"; fi
echo "Health Bot: $passed/$total tests passed, $problems problem(s). Report: bot_reports/health_ci.md"
[ "$problems" -gt 125 ] && problems=125
exit "$problems"
