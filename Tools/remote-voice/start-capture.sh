#!/bin/zsh
set -euo pipefail
packetlogger="/Applications/PacketLogger.app/Contents/Resources/packetlogger"
rm -f /tmp/lazyclick-hci.pklg /tmp/lazyclick-hci.err /tmp/lazyclick-hci.pid
nohup "$packetlogger" convert -o /tmp/lazyclick-hci.pklg >/tmp/lazyclick-hci.err 2>&1 &
echo $! >/tmp/lazyclick-hci.pid
echo "started $(cat /tmp/lazyclick-hci.pid)"
