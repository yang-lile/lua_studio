#!/usr/bin/env sh
# Builds the release APK of player/ (arm64) into
# assets/player/lua_player.apk, the template Lua Studio packages apps from.
# Run it before building Lua Studio. Set FLUTTER_CMD, for example
# FLUTTER_CMD="fvm flutter".
set -eu
studio=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
flutter_cmd=${FLUTTER_CMD:-flutter}
cd "$studio/../player"
$flutter_cmd build apk --release --target-platform android-arm64
cp build/app/outputs/flutter-apk/app-release.apk "$studio/assets/player/lua_player.apk"
echo "Template: $studio/assets/player/lua_player.apk"
