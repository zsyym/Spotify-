#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
build="${1:?Pass simulator derived-data directory}/Build"
device="${2:-booted}"
arch=$(uname -m)
objects="$build/Intermediates.noindex/Spotify.build/Debug-iphonesimulator/Spotify.build/Objects-normal/$arch"
folder=$(mktemp -d /tmp/spotify-queue-ui.XXXXXX)
trap 'rm -rf "$folder"' EXIT
app_objects=()
for object in "$objects"/*.o; do
    [[ "$(basename "$object")" == "main.o" ]] || app_objects+=("$object")
done
pod_libraries=()
for pod in AFNetworking LookinServer Masonry SDWebImage YYModel; do
    pod_libraries+=("$build/Products/Debug-iphonesimulator/$pod/lib$pod.a")
done
xcrun --sdk iphonesimulator clang -fobjc-arc -fmodules -fmodules-cache-path=/tmp/task12-ui-module-cache -ObjC -lsqlite3 \
    -target "$arch-apple-ios15.0-simulator" -isysroot "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
    -ISpotify/Player/Services -ISpotify/Player/Models -ISpotify/Player/Queue -ISpotify/Common/Models \
    -ISpotify/Player/ViewControllers -ISpotify/Player/Views -ISpotify/Common/Services \
    Tests/Queue/SCPlaybackQueueUIChecks.m "${app_objects[@]}" "${pod_libraries[@]}" \
    -framework UIKit -framework Foundation -framework AVFoundation -framework CoreMedia -framework CoreFoundation \
    -framework ImageIO -framework QuartzCore -framework CoreGraphics -framework Photos -framework SystemConfiguration \
    -framework Security -framework MobileCoreServices -framework Network -lz -lc++ -o "$folder/check"
xcrun simctl spawn "$device" "$folder/check"
