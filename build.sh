#!/bin/zsh
# Build AgentDock.app. Pass "install" to copy it to ~/Applications and start it.
set -euo pipefail
cd "$(dirname "$0")"
swift build -c release
BIN="$(swift build -c release --show-bin-path)"
APP="build/AgentDock.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp "$BIN/AgentDock" "$APP/Contents/MacOS/AgentDock"
cp "$BIN/AgentDockHook" "$APP/Contents/MacOS/agentdock-hook"
cp Info.plist "$APP/Contents/Info.plist"
codesign --force --sign - "$APP/Contents/MacOS/agentdock-hook"
codesign --force --sign - "$APP"
echo "Built $APP"
if [[ "${1:-}" == "install" ]]; then
  pkill -x AgentDock 2>/dev/null && sleep 1 || true
  mkdir -p ~/Applications
  rm -rf ~/Applications/AgentDock.app
  cp -R "$APP" ~/Applications/AgentDock.app
  open ~/Applications/AgentDock.app
  echo "Installed to ~/Applications/AgentDock.app"
fi
