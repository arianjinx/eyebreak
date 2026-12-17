#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

app=dist/EyeBreak.app
version=$(bun -e 'console.log(require("./package.json").version ?? "0.1.0")' 2>/dev/null || echo 0.1.0)

swift build --package-path apps/app -c release --arch arm64 --product EyeBreak
bin_dir=$(swift build --package-path apps/app -c release --arch arm64 --show-bin-path)

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp apps/app/assets/Assets.car "$app/Contents/Resources/Assets.car"
cp apps/app/assets/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"
cp "$bin_dir/EyeBreak" "$app/Contents/MacOS/EyeBreak"
strip -x "$app/Contents/MacOS/EyeBreak"
cp apps/app/assets/EyeBreak.sdef "$app/Contents/Resources/EyeBreak.sdef"

# Shortcuts actions and the Focus filter: macOS finds them through Metadata.appintents, which
# Xcode makes from the compiler's constant values. SwiftPM does not, so this does it by hand.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
sdk=$(xcrun --show-sdk-path)
echo '["AppIntent","SetFocusFilterIntent"]' >"$work/protocols.json"
intents="$PWD/apps/app/Sources/EyeBreak/Intents.swift"
xcrun swift-frontend -frontend -typecheck -primary-file "$intents" $(ls "$PWD"/apps/app/Sources/EyeBreak/*.swift | grep -v "/Intents.swift$") \
  -I "$bin_dir" -module-name EyeBreak -target arm64-apple-macos14 -sdk "$sdk" -swift-version 6 -default-isolation MainActor \
  -emit-const-values-path "$work/Intents.swiftconstvalues" -const-gather-protocols-file "$work/protocols.json"
echo "$intents" >"$work/sources.list"
echo "$work/Intents.swiftconstvalues" >"$work/values.list"
xcrun appintentsmetadataprocessor --output "$app/Contents/Resources" \
  --toolchain-dir "$(dirname "$(dirname "$(dirname "$(xcrun --find swift)")")")" --module-name EyeBreak --sdk-root "$sdk" \
  --xcode-version "$(xcodebuild -version | awk '/Build version/ { print $3 }')" --platform-family macOS --deployment-target 14.0 \
  --target-triple arm64-apple-macos14 --source-file-list "$work/sources.list" --swift-const-vals-list "$work/values.list" \
  --binary-file "$app/Contents/MacOS/EyeBreak" >/dev/null 2>&1
[ -f "$app/Contents/Resources/Metadata.appintents/extract.actionsdata" ] || { echo "bundle: no App Intents metadata" >&2; exit 1; }

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>EyeBreak</string>
  <key>CFBundleDisplayName</key><string>EyeBreak</string>
  <key>CFBundleIdentifier</key><string>me.arianpradana.eyebreak</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundleIconName</key><string>AppIcon</string>
  <key>CFBundleExecutable</key><string>EyeBreak</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>LSApplicationCategoryType</key><string>public.app-category.utilities</string>
  <key>NSHumanReadableCopyright</key><string>© 2026 Arian Pradana · arianpradana.me</string>
  <key>NSHighResolutionCapable</key><true/>
  <key>NSAppleScriptEnabled</key><true/>
  <key>OSAScriptingDefinition</key><string>EyeBreak.sdef</string>
  <key>NSCalendarsFullAccessUsageDescription</key><string>EyeBreak pauses during events in the calendars you pick.</string>
</dict>
</plist>
PLIST

# The hardened runtime stops another process from loading its code into EyeBreak and reading the
# calendars through EyeBreak's permission. Under it, calendar access needs the entitlement.
# A stable identity keeps privacy grants, such as Accessibility or Location, across rebuilds; an ad hoc
# signature changes the code identity on every build. Developer ID comes first, as the release builds use it.
ids=$(security find-identity -v -p codesigning 2>/dev/null || true)
identity=$(awk '/Developer ID Application/ { print $2; exit }' <<<"$ids")
[ -n "$identity" ] || identity=$(awk '/Apple Development/ { print $2; exit }' <<<"$ids")
codesign --force --options runtime --entitlements apps/app/assets/EyeBreak.entitlements --timestamp=none --sign "${identity:--}" "$app"
codesign --verify --strict "$app"
signature=$(codesign --display --verbose "$app" 2>&1)
grep -q '^CodeDirectory .*flags=.*runtime' <<<"$signature" \
  || { echo "bundle: $app is not signed with the hardened runtime" >&2; exit 1; }
entitlements=$(codesign --display --entitlements - --xml "$app" 2>/dev/null)
grep -q 'com.apple.security.personal-information.calendars' <<<"$entitlements" \
  || { echo "bundle: $app lacks the calendars entitlement, so Pause during calendar events would fail" >&2; exit 1; }
echo "built $app"

if [ "${1:-}" = "--install" ]; then
  pkill -f '/Applications/EyeBreak.app/Contents/MacOS/EyeBreak' || true
  rm -rf /Applications/EyeBreak.app
  ditto "$app" /Applications/EyeBreak.app
  open /Applications/EyeBreak.app
fi
