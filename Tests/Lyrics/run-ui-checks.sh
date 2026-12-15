#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
build="${1:?Pass simulator derived-data directory}/Build"
device="${2:-booted}"
arch=$(uname -m)
objects="$build/Intermediates.noindex/Spotify.build/Debug-iphonesimulator/Spotify.build/Objects-normal/$arch"
folder=$(mktemp -d /tmp/spotify-real-data-ui.XXXXXX)
trap 'rm -rf "$folder"' EXIT
app_objects=()
for object in "$objects"/*.o; do
    [[ "$(basename "$object")" == "main.o" ]] || app_objects+=("$object")
done
pod_libraries=()
for pod in AFNetworking LookinServer Masonry SDWebImage YYModel; do
    pod_libraries+=("$build/Products/Debug-iphonesimulator/$pod/lib$pod.a")
done
mkdir -p "$folder/RealDataChecks.app"
python3 - "$build/Products/Debug-iphonesimulator/Spotify.app/Info.plist" "$folder/RealDataChecks.app/Info.plist" <<'PYINFO'
import plistlib,sys
with open(sys.argv[1],'rb') as source: original=plistlib.load(source)
info={'CFBundleIdentifier':'com.spotify.real-data-checks','CFBundleExecutable':'RealDataChecks','CFBundlePackageType':'APPL','SCAPIBaseURL':original['SCAPIBaseURL'],'NSAppTransportSecurity':original.get('NSAppTransportSecurity',{})}
with open(sys.argv[2],'wb') as target: plistlib.dump(info,target)
PYINFO
xcrun --sdk iphonesimulator clang -fobjc-arc -fmodules -fmodules-cache-path=/tmp/task14-ui-modules -ObjC -lsqlite3 \
    -target "$arch-apple-ios15.0-simulator" -isysroot "$(xcrun --sdk iphonesimulator --show-sdk-path)" \
    -ISpotify/Player/Services -ISpotify/Player/Models -ISpotify/Player/Queue -ISpotify/Common/Models \
    -ISpotify/Home/Views -ISpotify/Playlist/Views -ISpotify/Home/Data -ISpotify/Search/Models -ISpotify/Common/DesignSystem -ISpotify/Home/ViewControllers -ISpotify/Home/Models -ISpotify/Search/ViewControllers -ISpotify/Search/Views \
    -ISpotify/Common/Views -ISpotify/Common/ViewControllers -ISpotify/Playlist/ViewControllers -ISpotify/Playlist/Models \
    -ISpotify/Album/ViewControllers -ISpotify/Artist/ViewControllers -ISpotify/Library/Models \
    -ISpotify/Player/Lyrics/Views -ISpotify/Player/Lyrics/ViewControllers -ISpotify/Player/Lyrics/Coordination -ISpotify/Player/Lyrics/Services -ISpotify/Player/Lyrics/Models -ISpotify/Pods/Headers/Public \
    -ISpotify/Player/Presentation -ISpotify/Player/ViewControllers -ISpotify/Player/Views -ISpotify/Common/Services \
    Tests/Lyrics/SCLyricsUIChecks.m "${app_objects[@]}" "${pod_libraries[@]}" \
    -framework UIKit -framework Foundation -framework AVFoundation -framework CoreMedia -framework CoreFoundation \
    -framework ImageIO -framework QuartzCore -framework CoreGraphics -framework Photos -framework SystemConfiguration \
    -framework Security -framework MobileCoreServices -framework Network -lz -lc++ -o "$folder/RealDataChecks.app/RealDataChecks"
xcrun simctl spawn "$device" "$folder/RealDataChecks.app/RealDataChecks" "${3:-}"
