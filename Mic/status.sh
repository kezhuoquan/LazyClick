#!/bin/zsh
echo "==== lsof ===="
pid=$(pgrep -f LazyClickMicFeed | head -1)
echo "pid=$pid"
lsof -p "$pid" 2>/dev/null | awk 'NR==1 || /pklg|Bluetooth|REG/'
echo "==== dir ===="
ls -li /var/root/Library/Logs/Bluetooth/
echo "==== log ===="
wc -c /var/log/lazyclick-mic.log
tail -20 /var/log/lazyclick-mic.log
