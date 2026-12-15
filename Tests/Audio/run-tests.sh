#!/bin/bash
set -eu
cd "$(dirname "$0")/../.."
folder=$(mktemp -d)
trap 'rm -f "$folder/check" "$folder/tone.wav"; rmdir "$folder"' EXIT
xcrun --sdk macosx clang -fobjc-arc -fmodules -isysroot "$(xcrun --sdk macosx --show-sdk-path)" \
  -ISpotify/Core/Cache/Audio -ISpotify/Core/Cache/Disk Spotify/Core/Cache/{Audio,Disk}/*.m -lsqlite3 -ISpotify/Common/Services \
  -ISpotify/Player/Services Tests/Audio/SCAudioChecks.m Spotify/Player/Services/SCAVPlayerAudioEngine.m \
  -framework AVFoundation -framework Foundation -framework CoreMedia -o "$folder/check"
if [[ "${1:-}" == "--network" ]]; then
    "$folder/check" --network
else
    python3 - "$folder/tone.wav" <<'PY'
import math, struct, sys, wave
with wave.open(sys.argv[1], 'wb') as out:
    out.setparams((1, 2, 16000, 0, 'NONE', ''))
    out.writeframes(b''.join(struct.pack('<h', int(256*math.sin(2*math.pi*220*i/16000))) for i in range(48000)))
PY
    "$folder/check" "$folder/tone.wav"
fi
