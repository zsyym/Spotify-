#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
folder=$(mktemp -d)
trap 'rm -rf "$folder"' EXIT
bundle="$folder/SCAudioCacheTests.xctest"
mkdir -p "$bundle/Contents/MacOS"
frameworks="$(xcrun --sdk macosx --show-sdk-platform-path)/Developer/Library/Frameworks"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict><key>CFBundleExecutable</key><string>SCAudioCacheTests</string><key>CFBundleIdentifier</key><string>local.spotify.audio.tests</string><key>CFBundlePackageType</key><string>BNDL</string></dict></plist>
PLIST
xcrun --sdk macosx clang -bundle -fobjc-arc -Wall -Wextra -Werror \
  -isysroot "$(xcrun --sdk macosx --show-sdk-path)" -F"$frameworks" -Wl,-rpath,"$frameworks" \
  -framework Foundation -framework AVFoundation -framework CoreMedia -framework XCTest -lsqlite3 \
  -ISpotify/Core/Cache/Audio -ISpotify/Core/Cache/Disk -ISpotify/Common/Services \
  -ISpotify/Player/Services Spotify/Player/Services/SCAVPlayerAudioEngine.m Spotify/Core/Cache/{Disk,Audio}/*.m Tests/Audio/SCAudioCacheTests.m \
  -o "$bundle/Contents/MacOS/SCAudioCacheTests"
xcrun xctest "$bundle"
