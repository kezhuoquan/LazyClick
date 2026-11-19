#!/bin/zsh
# Install the root feeder. Bluetooth drops once while HCI file traces turn on.
# Must run as root.
set -euo pipefail
root="$(cd "$(dirname "$0")" && pwd)"
support="/Library/Application Support/LazyClick"
mkdir -p "$support" /Library/LaunchDaemons
cp "$root/build/LazyClickMicFeed" "$support/LazyClickMicFeed"
chmod 755 "$support/LazyClickMicFeed"
cat > /Library/LaunchDaemons/com.kxq.LazyClick.micfeed.plist << 'EOF'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>Label</key>
	<string>com.kxq.LazyClick.micfeed</string>
	<key>ProgramArguments</key>
	<array>
		<string>/Library/Application Support/LazyClick/LazyClickMicFeed</string>
	</array>
	<key>RunAtLoad</key>
	<true/>
	<key>KeepAlive</key>
	<true/>
	<key>StandardOutPath</key>
	<string>/var/log/lazyclick-mic.log</string>
	<key>StandardErrorPath</key>
	<string>/var/log/lazyclick-mic.log</string>
</dict>
</plist>
EOF
launchctl bootout system/com.kxq.LazyClick.micfeed >/dev/null 2>&1 || true
launchctl bootstrap system /Library/LaunchDaemons/com.kxq.LazyClick.micfeed.plist
launchctl enable system/com.kxq.LazyClick.micfeed
launchctl kickstart -k system/com.kxq.LazyClick.micfeed
echo "feeder installed"
