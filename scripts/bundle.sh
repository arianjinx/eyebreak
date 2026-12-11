#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

app=dist/Jeda.app
version=$(bun -e 'console.log(require("./package.json").version ?? "0.1.0")' 2>/dev/null || echo 0.1.0)

swift build -c release --arch arm64 --product Jeda
bin_dir=$(swift build -c release --arch arm64 --show-bin-path)

rm -rf "$app"
mkdir -p "$app/Contents/MacOS"
cp "$bin_dir/Jeda" "$app/Contents/MacOS/Jeda"
strip -x "$app/Contents/MacOS/Jeda"

# The stripped binary must still start and stay up.
"$app/Contents/MacOS/Jeda" -focusSeconds 600 &
pid=$!
sleep 1
if ! kill -0 "$pid" 2>/dev/null; then
  echo "bundle: the stripped binary exited" >&2
  exit 1
fi
kill "$pid"
wait "$pid" 2>/dev/null || true

cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>Jeda</string>
  <key>CFBundleDisplayName</key><string>Jeda</string>
  <key>CFBundleIdentifier</key><string>app.jeda</string>
  <key>CFBundleExecutable</key><string>Jeda</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>$version</string>
  <key>CFBundleVersion</key><string>$version</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSUIElement</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST

codesign --force --sign - "$app"
codesign --verify --strict "$app"
echo "built $app"

if [ "${1:-}" = "--install" ]; then
  pkill -f '/Applications/Jeda.app/Contents/MacOS/Jeda' || true
  rm -rf /Applications/Jeda.app
  ditto "$app" /Applications/Jeda.app
  open /Applications/Jeda.app
fi
