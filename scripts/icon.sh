#!/usr/bin/env bash
# Compiles apps/app/assets/AppIcon.icon into the Assets.car and AppIcon.icns that scripts/bundle.sh copies.
set -euo pipefail
cd "$(dirname "$0")/.."
out=$(mktemp -d)
trap 'rm -rf "$out"' EXIT
xcrun actool "$PWD/apps/app/assets/AppIcon.icon" --compile "$out" --platform macosx \
	--minimum-deployment-target 26.0 --app-icon AppIcon --output-partial-info-plist "$out/partial.plist" >/dev/null
cp "$out/Assets.car" "$out/AppIcon.icns" apps/app/assets/
echo "icon: apps/app/assets/Assets.car and AppIcon.icns"
