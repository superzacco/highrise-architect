#!/bin/bash
# Tests a private copy of the project, so it never disturbs an open Godot editor or another agent.
# Usage: dev/check.sh <your-name>      Example: dev/check.sh sim
# Runs the import, then every test and the smoke test at the same time.
set -u
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
GODOT="$ROOT/../Godot_v4.8-beta2_win64.exe"
COPY="${TEMP:-/tmp}/highrise-check/${1:?give a name for your private copy}"
mkdir -p "$COPY"
find "$COPY" -mindepth 1 -maxdepth 1 ! -name .godot -exec rm -rf {} +
tar -C "$ROOT" --exclude=./.godot --exclude=./.git --exclude=./.claude --exclude=./docs -cf - . | tar -C "$COPY" -xf -
cd "$COPY" || exit 1

# run <label> <arguments>: starts Godot in the background, logging to <label>.log
LABELS=(); PIDS=()
run() {
	local label="$1"; shift
	timeout -s KILL 60 "$GODOT" --headless --fixed-fps 60 --path . "$@" > "$label.log" 2>&1 &
	LABELS+=("$label"); PIDS+=($!)
}

timeout -s KILL 60 "$GODOT" --headless --path . --import > import.log 2>&1
IMPORTED=$SECONDS
for part in 1 2 3 4 5 6; do run "sim$part" --script res://tests/run_tests.gd -- --part=$part/6; done
run movement res://view/player/movement_test.tscn
for part in 1 2 3; do run "building$part" res://tools/build_tool_test.tscn -- --part=$part/3; done
run hands res://view/player/hands_test.tscn
run till res://view/till_test.tscn
run computer res://ui/computer/computer_test.tscn
run computer_game res://ui/computer/computer_game_test.tscn
run smoke --quit-after 300

FAIL=0
for i in "${!PIDS[@]}"; do
	label="${LABELS[$i]}"
	if wait "${PIDS[$i]}"; then echo "ok    $label"; else echo "FAIL  $label"; tail -30 "$label.log"; FAIL=1; fi
	grep -E '^FAIL|passed' "$label.log" | head -20
done
if grep -HE 'ERROR|Parse Error|WARNING: .*leaked' ./*.log | sort | uniq -c | head -30 | grep .; then FAIL=1; fi
echo "import ${IMPORTED}s, all ${SECONDS}s"
[ "$FAIL" = 0 ] && echo "ALL OK" || echo "PROBLEMS FOUND (logs in $COPY)"
exit $FAIL
