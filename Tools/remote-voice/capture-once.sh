#!/bin/zsh
set -euo pipefail
packetlogger="/Applications/PacketLogger.app/Contents/Resources/packetlogger"
out="/tmp/lazyclick-hci.pklg"
err="/tmp/lazyclick-hci.err"
rm -f "$out" "$err"
"$packetlogger" convert -o "$out" >"$err" 2>&1 &
pid=$!
sleep 50
kill "$pid" >/dev/null 2>&1 || true
wait "$pid" >/dev/null 2>&1 || true
ls -l "$out"
wc -c "$err"
