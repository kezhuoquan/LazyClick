#!/bin/zsh
set -euo pipefail
packetlogger="/Applications/PacketLogger.app/Contents/Resources/packetlogger"
dest_dir="$(mktemp -d "${TMPDIR:-/tmp}/lazyclick-hci.XXXXXX")"
chmod 700 "$dest_dir"
out="$dest_dir/hci.pklg"
err="$dest_dir/hci.err"
pidfile="$dest_dir/hci.pid"
nohup "$packetlogger" convert -o "$out" >"$err" 2>&1 &
echo $! >"$pidfile"
chmod 600 "$out" "$err" "$pidfile" 2>/dev/null || true
echo "started $(cat "$pidfile")"
echo "private capture: $out"
