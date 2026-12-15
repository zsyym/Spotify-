#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
folder=$(mktemp -d /tmp/spotify-real-data-tests.XXXXXX)
trap 'rm -rf "$folder"' EXIT
frameworks=/Applications/Xcode.app/Contents/Developer/Platforms/MacOSX.platform/Developer/Library/Frameworks
bundle="$folder/RealDataTests.xctest"
mkdir -p "$bundle/Contents/MacOS"
cat > "$bundle/Contents/Info.plist" <<'PLIST'
<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>com.spotify.RealDataTests</string><key>CFBundleExecutable</key><string>RealDataTests</string><key>CFBundlePackageType</key><string>BNDL</string></dict></plist>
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
  Spotify/Player/Queue/{SCPlaybackQueueManager,SCPlaybackQueueStore}.m -ISpotify/Home/Data -ISpotify/Home/Models -ISpotify/Search/Models \
  Spotify/Home/Data/{SCHomeDataProvider,SCRemoteHomeProvider}.m Spotify/Home/Models/SCHomeSectionModel.m \
  Spotify/Search/Models/{SCSearchDataProvider,SCSearchResultModel}.m Tests/RealData/SCRealDataTests.m Tests/Presentation/SCPlaybackSynchronizationTests.m Tests/System/SCSystemPlaybackTests.m \
  -framework XCTest -framework Foundation -framework AVFoundation -framework CoreMedia -o "$bundle/Contents/MacOS/RealDataTests"
xcrun xctest "$bundle"
