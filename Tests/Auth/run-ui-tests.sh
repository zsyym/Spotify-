#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
port=${SC_TEST_PORT:?Set SC_TEST_PORT to a dedicated local test server port}
[[ "$port" =~ ^[1-9][0-9]{0,4}$ ]] && ((port <= 65535)) || exit 2
curl -fsS "http://127.0.0.1:$port/api/ready" >/dev/null
device=${SC_SIMULATOR_UDID:-$(xcrun simctl list devices booted | awk '/iPhone.*Booted/ {print $(NF-1); exit}' | tr -d '()')}
[[ "$device" =~ ^[a-fA-F0-9-]{36}$ ]] || { echo "Boot an iPhone simulator first."; exit 1; }
work=$(mktemp -d /tmp/sc-ui.XXXXXXXX)
bundle="com.local.scui.x$(uuidgen)"
cleanup() {
    xcrun simctl uninstall "$device" "$bundle" >/dev/null 2>&1 || true
    xcrun simctl uninstall "$device" "$bundle.tests.xctrunner" >/dev/null 2>&1 || true
    rm -rf "$work"
}
trap cleanup EXIT
# Keep the original workspace, installed app and Keychain untouched.
ditto Spotify "$work/Spotify"
cp Tests/Auth/SCAccountUITests.m "$work/Spotify/"
cd "$work/Spotify"
ruby -rxcodeproj - "$bundle" "$port" <<'RUBY'
bundle, port = ARGV
project = Xcodeproj::Project.open('Spotify.xcodeproj')
app = project.targets.find { |t| t.name == 'Spotify' }
app.build_configurations.each do |config|
  config.build_settings['PRODUCT_BUNDLE_IDENTIFIER'] = bundle
  config.build_settings['SC_SERVER_BASE_URL'] = "http://127.0.0.1:#{port}/"
  config.build_settings['SC_API_BASE_URL'] = 'http://127.0.0.1:1/'
end
tests = project.new_target(:ui_test_bundle, 'SCAccountUITests', :ios, '18.0')
tests.add_dependency(app)
tests.add_file_references([project.main_group.new_file('SCAccountUITests.m')])
tests.build_configurations.each do |config|
  config.build_settings.merge!('PRODUCT_BUNDLE_IDENTIFIER' => "#{bundle}.tests",
    'PRODUCT_NAME' => tests.name, 'TEST_TARGET_NAME' => app.name, 'GENERATE_INFOPLIST_FILE' => 'YES',
    'CLANG_ENABLE_OBJC_ARC' => 'YES')
end
project.save
scheme = Xcodeproj::XCScheme.new
scheme.configure_with_targets(app, tests)
scheme.save_as(project.path, 'SCAccountUI')
RUBY
if xcodebuild -workspace Spotify.xcworkspace -scheme SCAccountUI -configuration Debug \
    -destination "platform=iOS Simulator,id=$device" -derivedDataPath "$work/build" \
    -parallel-testing-enabled NO -resultBundlePath "$work/UI.xcresult" test; then
    echo "PASS account UI"
else
    xcrun xcresulttool get test-results summary --path "$work/UI.xcresult" || true
    exit 1
fi
