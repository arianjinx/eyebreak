#!/usr/bin/env bash
# Builds dist/<App>.app, an Apple silicon binary. With --install, copies it to /Applications and starts it.
# The same script ships in each of the maker's menu bar apps. Everything that differs lives in apps/app:
#
#   Info.plist                  every key but the two versions, which come from package.json
#   assets/Localizations/       optional: its .lproj folders go into Resources
#   assets/<App>.entitlements   optional: signed into the app, and each key is checked on the signature
#   bundle.local.sh             optional: the app's own build steps
#
# bundle.local.sh runs from the repository root as `bash apps/app/bundle.local.sh <app> <bin dir>`, once
# the binary, the resources and Info.plist are in the app and before it is signed. If it fails, so does
# the build. It sits in apps/app because scripts/release.sh looks there for changes worth a release.
set -euo pipefail
cd "$(dirname "$0")/.."

die() { echo "bundle: $*" >&2; exit 1; }
plist() { /usr/libexec/PlistBuddy -c "$2" "$1"; }

info=apps/app/Info.plist
[ -f "$info" ] || die "no $info"
name=$(plist "$info" "Print :CFBundleName")
bundle_id=$(plist "$info" "Print :CFBundleIdentifier")
version=$(jq -er .version package.json) || die "no version in package.json"
app="dist/$name.app"
install=no
[ "${1:-}" != --install ] || install=yes

# macOS ties each privacy grant, such as Accessibility, to the identity that signed the app. Developer ID
# comes first, as the release builds use it, so a grant holds across rebuilds and releases.
ids=$(security find-identity -v -p codesigning 2>/dev/null || true)
identity=$(awk '/Developer ID Application/ { print $2; exit }' <<<"$ids")
[ -n "$identity" ] || identity=$(awk '/Apple Development/ { print $2; exit }' <<<"$ids")
signed_with=$(awk -v id="$identity" '$2 == id { sub(/^[^"]*"/, ""); sub(/".*/, ""); print; exit }' <<<"$ids")

# macOS records an ad hoc signed menu bar app by the path of its binary, not its bundle id. A record like
# that, left by an ad hoc copy that was later deleted, keeps "Allow in the Menu Bar" from reaching the
# installed app, so an ad hoc build gets its own bundle id and is never installed.
if [ -z "$identity" ]; then
  [ "$install" = no ] || die "no Developer ID or Apple Development identity, so the build would be ad hoc; not installing it. Run scripts/bundle.sh and open $app instead"
  bundle_id=$bundle_id.adhoc
  signed_with="ad hoc"
  echo "bundle: WARNING: no signing identity, so this build is ad hoc. macOS drops its privacy grants on every rebuild" >&2
fi

build=(swift build --package-path apps/app -c release --arch arm64 --product "$name" -Xswiftc -Osize)
"${build[@]}" >&2
bin_dir=$("${build[@]}" --show-bin-path)
bin="$bin_dir/$name"
[ "$(lipo -archs "$bin")" = arm64 ] || die "$bin is not arm64 only"
[ -f apps/app/assets/Assets.car ] && [ -f apps/app/assets/AppIcon.icns ] || scripts/icon.sh >&2

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp apps/app/assets/Assets.car apps/app/assets/AppIcon.icns "$app/Contents/Resources/"
[ ! -d apps/app/assets/Localizations ] || cp -R apps/app/assets/Localizations/*.lproj "$app/Contents/Resources/"
cp "$bin" "$app/Contents/MacOS/$name"
# Crash logs symbolicate against the dSYM, so the shipped binary can drop every symbol it does not export.
dsymutil "$bin" -o "apps/app/.build/$name.dSYM" 2>/dev/null || die "dsymutil wrote no dSYM for $bin"
strip -S -x -T "$app/Contents/MacOS/$name"

cp "$info" "$app/Contents/Info.plist"
plist "$app/Contents/Info.plist" "Set :CFBundleIdentifier $bundle_id"
plist "$app/Contents/Info.plist" "Add :CFBundleShortVersionString string $version"
plist "$app/Contents/Info.plist" "Add :CFBundleVersion string $version"

[ ! -f apps/app/bundle.local.sh ] || bash apps/app/bundle.local.sh "$app" "$bin_dir"

# The hardened runtime stops another process from loading code into the app, such as through DYLD_INSERT_LIBRARIES.
sign=(codesign --force --options runtime --timestamp=none --sign "${identity:--}")
entitlements="apps/app/assets/$name.entitlements"
[ ! -f "$entitlements" ] || sign+=(--entitlements "$entitlements")
"${sign[@]}" "$app"
codesign --verify --strict "$app"
grep -q '^CodeDirectory .*flags=.*runtime' <<<"$(codesign --display --verbose "$app" 2>&1)" \
  || die "$app is not signed with the hardened runtime"
granted=$(codesign --display --entitlements - --xml "$app" 2>/dev/null || true)
[[ $granted != *get-task-allow* ]] || die "$app carries get-task-allow, which lets any debugger attach"
if [ -f "$entitlements" ]; then
  for key in $(grep -o '<key>[^<]*' "$entitlements" | sed 's/<key>//'); do
    [[ $granted == *"$key"* ]] || die "$app lacks the $key entitlement"
  done
fi
echo "built $app (signed with $signed_with)"

if [ "$install" = yes ]; then
  pkill -x "$name" || true
  pkill -f "^/Applications/$name.app/Contents/MacOS/" || true
  # open brings a copy that is still quitting to the front instead of starting the new one.
  for _ in $(seq 50); do
    pgrep -x "$name" >/dev/null || break
    sleep 0.1
  done
  rm -rf "/Applications/$name.app"
  ditto "$app" "/Applications/$name.app"
  open "/Applications/$name.app"
  echo "installed /Applications/$name.app"
fi
