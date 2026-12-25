#!/usr/bin/env bash
# scripts/bundle.sh runs this before it signs the app: $1 is the app, $2 the folder swift build wrote to.
set -euo pipefail
app=$1 bin_dir=$2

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
  --binary-file "$bin_dir/EyeBreak" >"$work/log.txt" 2>&1 \
  || { cat "$work/log.txt" >&2; exit 1; }
[ -f "$app/Contents/Resources/Metadata.appintents/extract.actionsdata" ] || { echo "bundle: no App Intents metadata" >&2; exit 1; }
