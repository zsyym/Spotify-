#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
folder=$(mktemp -d /tmp/spotify-queue-tests.XXXXXX)
trap 'rm -rf "$folder"' EXIT
frameworks=/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Frameworks
bundle="$folder/QueueTests.xctest"
mkdir -p "$bundle/Contents/MacOS"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.spotify.QueueTests</string><key>CFBundleExecutable</key><string>QueueTests</string><key>CFBundlePackageType</key><string>BNDL</string></dict></plist>
PLIST
models=Spotify/Common/Models
library=Spotify/Library/Models
yy=Spotify/Pods/YYModel/YYModel
xcrun --sdk macosx clang -fobjc-arc -fmodules -fmodules-cache-path=/tmp/task12-module-cache -bundle \
  -ISpotify/Core/Cache/Audio -ISpotify/Core/Cache/Disk Spotify/Core/Cache/{Audio,Disk}/*.m -lsqlite3 \
  -F"$frameworks" -Wl,-rpath,"$frameworks" -isysroot "$(xcrun --sdk macosx --show-sdk-path)" \
  -I"$models" -I"$library" -ITests/Fixtures -ISpotify/Common/Services -ISpotify/Core/Network -ISpotify/Core/Cache/Memory -ISpotify/Pods/Headers/Public \
  Spotify/Core/Cache/Memory/{SCLinkedNode,SCLinkedList,SCMemoryCacheConfiguration,SCCacheStatistics,SCMemoryCache}.m \
  -ISpotify/Player/Models -ISpotify/Player/Services -ISpotify/Player/Queue \
  "$yy"/{YYClassInfo,NSObject+YYModel}.m "$models"/{SCPlaylist,SCTrack,SCAlbum,SCArtist}.m Tests/Fixtures/SCLocalMusicCatalog.m \
  "$library"/{SCLibraryStore,SCLibraryItemModel}.m Spotify/Common/Services/{SCNeteaseMusicService,SCPlaybackResource,SCMusicResponseMapper,SCCatalogDetailProvider}.m \
  Spotify/Player/Models/SCPlaybackSnapshot.m Spotify/Player/Services/{SCPlaybackManager,SCPlaybackStateMachine,SCAVPlayerAudioEngine}.m \
  Spotify/Player/Queue/{SCPlaybackQueueManager,SCPlaybackQueueStore}.m Tests/Queue/SCPlaybackQueueTests.m \
  -framework XCTest -framework Foundation -framework AVFoundation -framework CoreMedia -o "$bundle/Contents/MacOS/QueueTests"
xcrun xctest "$bundle"
