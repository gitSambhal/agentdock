#!/bin/zsh
# Makes the download for a release: a universal app in a DMG file, with its checksum, in dist/.
set -euo pipefail
cd "$(dirname "$0")/.."
UNIVERSAL=1 ./build.sh
rm -rf dist
mkdir -p dist/dmg
ditto build/AgentDock.app dist/dmg/AgentDock.app
ln -s /Applications dist/dmg/Applications
hdiutil create -quiet -volname "AgentDock" -srcfolder dist/dmg -format UDZO dist/AgentDock.dmg
rm -r dist/dmg
cd dist
shasum -a 256 AgentDock.dmg | tee AgentDock.dmg.sha256
