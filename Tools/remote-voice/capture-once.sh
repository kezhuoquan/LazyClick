#!/bin/zsh
set -euo pipefail
packetlogger="/Applications/PacketLogger.app/Contents/Resources/packetlogger"
dest_dir="$(mktemp -d "${TMPDIR:-/tmp}/lazyclick-hci.XXXXXX")"
chmod 700 "$dest_dir"
out="$dest_dir/hci.pklg"
err="$dest_dir/hci.err"
"$packetlogger" convert -o "$out" >"$err" 2>&1 &
pid=$!
sleep 50
kill "$pid" >/dev/null 2>&1 || true
wait "$pid" >/dev/null 2>&1 || true
chmod 600 "$out" "$err" 2>/dev/null || true
ls -l "$out"
wc -c "$err"
echo "private capture: $out"
