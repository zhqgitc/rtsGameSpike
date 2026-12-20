#!/bin/sh
# Runs each scenario in its own Godot process, all in parallel (state does not carry
# over cleanly between scenarios inside one process).
# Usage: tools/balance.sh [set=...] [trials=N] [scale=N] a:b:n:m ...
# Exits non-zero if any scenario fails or prints no result; its full log is then kept.
G="${GODOT:-/d/Godot_v4.7.2/Godot_v4.7.2-stable_win64_console.exe}"
OPTS="scale=20"; SCEN=""
for a in "$@"; do case "$a" in *:*:*:*) SCEN="$SCEN $a";; *) OPTS="$OPTS $a";; esac; done
if [ -z "$SCEN" ]; then echo "no scenarios given (a:b:n:m)" >&2; exit 2; fi
TMP=$(mktemp -d)
i=0; PIDS=""
for s in $SCEN; do
  i=$((i+1))
  echo "$s" > "$TMP/$i.name"
  "$G" --headless --path . --script tools/balance.gd -- $s $OPTS > "$TMP/$i.log" 2>&1 &
  PIDS="$PIDS $!"
done
i=0; FAILED=0
for pid in $PIDS; do
  i=$((i+1))
  wait "$pid"; code=$?
  if [ "$code" -ne 0 ] || ! grep -q "wins" "$TMP/$i.log" || grep -q "WATCHDOG" "$TMP/$i.log"; then
    echo "FAILED: $(cat "$TMP/$i.name") (exit $code), log: $TMP/$i.log" >&2
    FAILED=1
  else
    grep -E "wins" "$TMP/$i.log"
  fi
done
if [ "$FAILED" -ne 0 ]; then exit 1; fi
rm -rf "$TMP"
