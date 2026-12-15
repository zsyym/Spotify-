#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
binary=$(mktemp -t spotify-playlist-tests)
trap 'rm -f "$binary"' EXIT
models=Spotify/Common/Models
library=Spotify/Library/Models
yy=Spotify/Pods/YYModel/YYModel
xcrun --sdk macosx clang -fobjc-arc -fmodules -isysroot "$(xcrun --sdk macosx --show-sdk-path)" \
  -ISpotify/Core/Cache/Audio -ISpotify/Core/Cache/Disk Spotify/Core/Cache/{Audio,Disk}/*.m -lsqlite3 \
    -I"$models" -I"$library" -ISpotify/Core/Network -ISpotify/Core/Cache/Memory -ITests/Fixtures -ISpotify/Common/Services -ISpotify/Pods/Headers/Public \
    Spotify/Core/Cache/Memory/{SCLinkedNode,SCLinkedList,SCMemoryCacheConfiguration,SCCacheStatistics,SCMemoryCache}.m \
    "$yy"/{YYClassInfo,NSObject+YYModel}.m "$models"/{SCPlaylist,SCTrack,SCAlbum,SCArtist}.m Tests/Fixtures/SCLocalMusicCatalog.m \
    "$library"/{SCLibraryStore,SCLibraryItemModel}.m Spotify/Common/Services/{SCNeteaseMusicService,SCPlaybackResource,SCMusicResponseMapper,SCCatalogDetailProvider}.m \
    -ISpotify/Home/Data -ISpotify/Home/Models Spotify/Home/Data/{SCHomeDataProvider,SCRemoteHomeProvider}.m \
    Spotify/Home/Models/SCHomeSectionModel.m -ISpotify/Player/Queue Spotify/Player/Queue/{SCPlaybackQueueManager,SCPlaybackQueueStore}.m -ISpotify/Player/Models -ISpotify/Player/Services Spotify/Player/Models/SCPlaybackSnapshot.m Spotify/Player/Services/{SCPlaybackManager,SCPlaybackStateMachine,SCAVPlayerAudioEngine}.m -framework AVFoundation -framework CoreMedia \
    Tests/Music/{SCRecommendedPlaylistTests,SCHomeProviderTests,SCResourceTests,SCPlaybackTransitionTests}.m -framework Foundation -framework CoreFoundation -o "$binary"
"$binary" docs/api/samples/home.json
