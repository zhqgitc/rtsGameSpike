#!/bin/sh
# Runs each scenario in its own Godot process, all in parallel (state does not carry
# over cleanly between scenarios inside one process).
# Usage: tools/balance.sh [set=...] [trials=N] [scale=N] a:b:n:m ...
G="${GODOT:-/d/Godot_v4.7.2/Godot_v4.7.2-stable_win64_console.exe}"
OPTS="scale=20"; SCEN=""
for a in "$@"; do case "$a" in *:*:*:*) SCEN="$SCEN $a";; *) OPTS="$OPTS $a";; esac; done
TMP=$(mktemp -d)
i=0
for s in $SCEN; do
  i=$((i+1))
  "$G" --headless --path . --script tools/balance.gd -- $s $OPTS 2>&1 | grep -E "wins" > "$TMP/$i" &
done
wait
cat "$TMP"/* ; rm -rf "$TMP"
