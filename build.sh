#!/bin/zsh
# Build AgentDock.app. Pass "install" to copy it to ~/Applications and start it.
# UNIVERSAL=1 builds for Apple silicon and Intel.
set -euo pipefail
cd "$(dirname "$0")"
FLAGS=(-c release)
[[ "${UNIVERSAL:-0}" == 1 ]] && FLAGS+=(--arch arm64 --arch x86_64)
swift build "${FLAGS[@]}"
BIN="$(swift build "${FLAGS[@]}" --show-bin-path)"
APP="build/AgentDock.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/AgentDock" "$APP/Contents/MacOS/AgentDock"
cp "$BIN/AgentDockHook" "$APP/Contents/MacOS/agentdock-hook"
cp Info.plist "$APP/Contents/Info.plist"
swift scripts/make_icon.swift build/AppIcon.iconset
iconutil -c icns build/AppIcon.iconset -o "$APP/Contents/Resources/AppIcon.icns"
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
