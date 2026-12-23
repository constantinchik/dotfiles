#!/bin/bash
# Build monitor-switch and start it at login. Safe to re-run after editing the source.
set -euo pipefail

if [ "${1:-}" != "--force" ]; then
    echo "Not installed: monitor-switch is not intended to run on the Mac with the current desk setup."
    echo "The Windows PC does the switching (scripts/windows/monitor-switch)."
    echo "To install it here anyway: $0 --force"
    exit 1
fi

SRC=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
LABEL=com.local.monitor-switch
APP_DIR="$HOME/Library/Application Support/monitor-switch"
PLIST="$HOME/Library/LaunchAgents/$LABEL.plist"

# Only install apps that are missing: BetterDisplay may have been installed without Homebrew.
[ -d "/Applications/BetterDisplay.app" ] || brew install --cask betterdisplay
[ -d "/Library/Audio/Plug-Ins/HAL/ProxyAudioDevice.driver" ] || brew install --cask proxy-audio-device

mkdir -p "$APP_DIR" "$HOME/Library/LaunchAgents"
swiftc -O "$SRC/monitor-switch.swift" -o "$APP_DIR/monitor-switch.new"
mv "$APP_DIR/monitor-switch.new" "$APP_DIR/monitor-switch"

# launchd needs absolute paths, so the plist is generated instead of stowed.
cat > "$PLIST" <<PLIST_END
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$LABEL</string>
  <key>ProgramArguments</key><array><string>$APP_DIR/monitor-switch</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><true/>
  <key>StandardOutPath</key><string>$APP_DIR/log.txt</string>
  <key>StandardErrorPath</key><string>$APP_DIR/log.txt</string>
</dict></plist>
PLIST_END
plutil -lint -s "$PLIST"

launchctl bootout "gui/$UID/$LABEL" 2>/dev/null || true
launchctl enable "gui/$UID/$LABEL"  # it may have been turned off with "launchctl disable"
for _ in 1 2 3 4 5; do
    launchctl bootstrap "gui/$UID" "$PLIST" 2>/dev/null && break
    sleep 1
done
launchctl print "gui/$UID/$LABEL" >/dev/null && echo "monitor-switch is running and will start at login."
