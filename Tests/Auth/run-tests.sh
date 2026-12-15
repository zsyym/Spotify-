#!/bin/bash
# Start SpotifyServer on a dedicated local test database. Each run registers two isolated accounts.
set -eu
cd "$(dirname "$0")/../.."
src="$PWD/Spotify"
probe="$PWD/Tests/Auth/SCAccountProbe.m"
port=${SC_TEST_PORT:?Set SC_TEST_PORT to the loopback test server port}
[[ "$port" =~ ^[0-9]{1,5}$ ]] && ((port > 0 && port <= 65535)) || exit 2
curl -fsS "http://127.0.0.1:$port/api/ready" >/dev/null
folder=$(mktemp -d /tmp/sc-account-test.XXXXXXXX)
cd "$folder"
trap 'rm -rf "$folder"' EXIT
app=SCProbe.app
id=com.local.scprobe.auth$(uuidgen)
mkdir -p "$app"
cat >$app/Info.plist <<PLIST
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>$id</string>
<key>CFBundleName</key><string>SCProbe</string>
<key>CFBundleExecutable</key><string>SCProbe</string>
<key>CFBundleVersion</key><string>1</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>SCServerBaseURL</key><string>http://127.0.0.1:$port/</string>
<key>NSAppTransportSecurity</key><dict><key>NSAllowsLocalNetworking</key><true/></dict>
</dict></plist>
PLIST
cat > probe.plist <<PLIST
<plist version="1.0"><dict><key>application-identifier</key><string>SCLOCAL123.$id</string><key>keychain-access-groups</key><array><string>SCLOCAL123.$id</string></array></dict></plist>
PLIST
xcrun -sdk iphonesimulator clang -target $(uname -m)-apple-ios18.0-simulator -DDEBUG=1 -fobjc-arc -framework UIKit -framework Foundation -framework Security -I"$src/Core/Network" -I"$src/Auth/Models" "$src/Core/Network/SCAccountClient.m" "$src/Auth/Models/SCRegistrationFormModel.m" \
  -I"$src/Common/Models" -I"$src/Common/Services" -I"$src/Library/Models" -I"$src/Pods/Headers/Public" \
  "$src/Pods/YYModel/YYModel/"{YYClassInfo,NSObject+YYModel}.m "$src/Common/Services/SCMusicResponseMapper.m" \
  "$src/Common/Models/"{SCTrack,SCArtist,SCAlbum,SCPlaylist}.m "$src/Library/Models/"{SCLibraryItemModel,SCLibraryStore}.m \
  "$src/Core/Network/"{SCLibrarySync,SCRealtimeClient,SCListeningSession}.m -I"$src/Player/Models" -I"$src/Player/Services" -I"$src/Player/Queue" "$(dirname "$probe")/SCRealtimeProbe.m" "$probe" -Wl,-sectcreate,__TEXT,__entitlements,probe.plist -o "$app/SCProbe"
codesign -fs - "$app"
xcrun simctl install booted "$app"
trap 'xcrun simctl uninstall booted "$id" || true; rm -rf "$folder"' EXIT
file="$(xcrun simctl get_app_container booted "$id" data)/Documents/check"
export SIMCTL_CHILD_ACCOUNT="test$(date +%s)"
export SIMCTL_CHILD_PASSWORD=$(openssl rand -hex 18)
for step in register restore login; do
 sleep 1; SIMCTL_CHILD_STEP=$step xcrun simctl launch booted "$id"
 for i in {1..160};do [ ! -f "$file" ] || break; sleep 0.2; done
 [[ "$(cat "$file")" == "$step" ]] || { echo "Failed at $step ($(cat "$file"))"; exit 1; }
 echo "PASS $step"
 sleep 0.5
 rm "$file"
 xcrun simctl terminate booted "$id"
done
