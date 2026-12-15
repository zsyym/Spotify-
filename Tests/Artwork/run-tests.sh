#!/bin/bash
# Pass the simulator Debug derived-data directory after building Spotify.
set -eu
cd "$(dirname "$0")/../.."
build="${1:?Pass the simulator Debug derived-data directory}/Build"
device="${2:-booted}"
arch=$(uname -m)
objects="$build/Intermediates.noindex/Spotify.build/Debug-iphonesimulator/Spotify.build/Objects-normal/$arch"
fixture=$(mktemp -d)
trap 'find "$fixture" -depth -delete' EXIT
binary="$fixture/check"
xcrun --sdk iphonesimulator clang -fobjc-arc -fmodules -ObjC -target "$arch-apple-ios15.0-simulator" \
    -isysroot "$(xcrun --sdk iphonesimulator --show-sdk-path)" -ISpotify/Common/Views -ISpotify/Common/Services \
    -ISpotify/Pods/Headers/Public Tests/Artwork/SCArtworkChecks.m \
    "$objects"/{SCArtworkImageView,SCArtworkCache,SCAnimation,SCImagePlaceholder,SCColor}.o \
    "$build/Products/Debug-iphonesimulator/SDWebImage/libSDWebImage.a" \
    -framework UIKit -framework Foundation -framework QuartzCore -framework ImageIO -framework CoreGraphics -o "$binary"
xcrun simctl spawn "$device" "$binary" "$fixture" cold
xcrun simctl spawn "$device" "$binary" "$fixture" warm
