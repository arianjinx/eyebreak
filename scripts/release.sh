#!/usr/bin/env bash
# Builds dist/<App>-<version>.dmg, a drag-to-Applications disk image for GitHub Releases, and
# dist/<repo>.rb, a Homebrew cask for it. The same script ships in each of the maker's menu bar apps.
#
# Signing follows what this Mac holds:
# - A "Developer ID Application" certificate in the keychain (or DEVELOPER_ID set to its name)
#   signs the app and the DMG with the hardened runtime and a secure timestamp.
# - A notarytool keychain profile (NOTARY_PROFILE, default "notary") then notarizes the app and the
#   DMG and staples a ticket to each, so Gatekeeper opens both with no warning, even offline and
#   after the app is copied out of the DMG.
# Without them the app keeps the ad-hoc signature scripts/bundle.sh gives it, and macOS asks the
# person to allow it once in System Settings > Privacy & Security.
#
# --skip-build packages the app already in dist/.
set -euo pipefail
cd "$(dirname "$0")/.."

[ "${1:-}" = "--skip-build" ] || scripts/bundle.sh >&2
apps=(dist/*.app)
[ "${#apps[@]}" -eq 1 ] && [ -d "${apps[0]}" ] || { echo "release: expected one app in dist/, found: ${apps[*]}" >&2; exit 1; }
app=${apps[0]}
info() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Contents/Info.plist"; }
name=$(info CFBundleName)
version=$(info CFBundleShortVersionString)
bundle_id=$(info CFBundleIdentifier)
minimum=$(info LSMinimumSystemVersion)
dmg="dist/$name-$version.dmg"

work=$(mktemp -d)
mount_point=""
cleanup() {
  [ -z "$mount_point" ] || hdiutil detach -quiet "$mount_point" 2>/dev/null || true
  rm -rf "$work"
}
trap cleanup EXIT

identity=${DEVELOPER_ID:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ { print $2; exit }')}
profile=${NOTARY_PROFILE:-notary}
can_notarize=no
if [ -n "$identity" ]; then
  if xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1; then
    can_notarize=yes
  else
    echo "release: no notarytool profile \"$profile\"; the app and the DMG are signed but not notarized" >&2
  fi
fi
if [ -n "$identity" ]; then
  codesign -d --entitlements - --xml "$app" >"$work/entitlements.plist" 2>/dev/null || true
  sign=(codesign --force --options runtime --timestamp --sign "$identity")
  [ -s "$work/entitlements.plist" ] && sign+=(--entitlements "$work/entitlements.plist")
  "${sign[@]}" "$app"
  if codesign -d --entitlements - --xml "$app" 2>/dev/null | grep -q get-task-allow; then
    echo "release: $app carries get-task-allow, which notarization refuses" >&2
    exit 1
  fi
fi
codesign --verify --strict --deep "$app"
if [ "$can_notarize" = yes ]; then
  ditto -c -k --keepParent "$app" "$work/app.zip"
  xcrun notarytool submit "$work/app.zip" --keychain-profile "$profile" --wait
  xcrun stapler staple "$app"
  xcrun stapler validate "$app"
fi

# dmgbuild writes the window layout into .DS_Store itself, so no Finder window opens and the
# layout cannot be lost to a race. It runs from a throwaway venv, pinned by hash.
command -v uv >/dev/null || { echo "release: install uv (brew install uv) to build the DMG" >&2; exit 1; }
cat >"$work/requirements.txt" <<'REQ'
dmgbuild==2.0.0 --hash=sha256:3d4f33f3a0def7ae2a43701a40aa6ae341f90445433694abd4bc67aab779d2f8
ds-store==1.3.4 --hash=sha256:6d8ae662921846c96b03c244a92aab19a5b4fb3d9cada118fc83cace9250f049
mac-alias==2.2.4 --hash=sha256:c20f95f75d7f966dd8ea2f84c317d4ff4abee0db9cc8a13b454891c15aa04226
REQ
uv venv --quiet --python '>=3.11' "$work/venv"
VIRTUAL_ENV="$work/venv" uv pip install --quiet --require-hashes --only-binary :all: -r "$work/requirements.txt"

cat >"$work/layout.py" <<'LAYOUT'
import os.path

app = defines["app"]
name = os.path.basename(app)
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents/Resources/AppIcon.icns")
background = "builtin-arrow"
window_rect = ((200, 160), (640, 280))
icon_size = 128
text_size = 13
icon_locations = {name: (140, 120), "Applications": (500, 120)}
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
format = "UDZO"
LAYOUT

rm -f "$dmg"
(cd "$work" && venv/bin/python -I -m dmgbuild -s layout.py -D app="$OLDPWD/$app" "$name" "$OLDPWD/$dmg") >/dev/null

notarized=no
[ -z "$identity" ] || codesign --force --timestamp --sign "$identity" "$dmg"
if [ "$can_notarize" = yes ]; then
  xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait
  xcrun stapler staple "$dmg"
  xcrun stapler validate "$dmg"
  spctl --assess --type open --context context:primary-signature --verbose "$dmg"
  notarized=yes
fi

mount_point=$(mktemp -d)
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount_point" "$dmg"
[ "$(readlink "$mount_point/Applications")" = /Applications ] || { echo "release: the DMG has no Applications link" >&2; exit 1; }
for item in "$name.app" .DS_Store .background.tiff .VolumeIcon.icns; do
  [ -e "$mount_point/$item" ] || { echo "release: the DMG lacks $item" >&2; exit 1; }
done
codesign --verify --strict --deep "$mount_point/$name.app"
[ "$notarized" = no ] || xcrun stapler validate "$mount_point/$name.app"
hdiutil detach -quiet "$mount_point"
rmdir "$mount_point"
mount_point=""

sha=$(shasum -a 256 "$dmg" | cut -d' ' -f1)
echo "$sha  $(basename "$dmg")" >"$dmg.sha256"

repo=$(git remote get-url origin | sed -E 's#(git@github.com:|https://github.com/)##; s#\.git$##')
token=$(basename "$repo")
case ${minimum%%.*} in 13) macos=ventura ;; 14) macos=sonoma ;; 15) macos=sequoia ;; *) macos=tahoe ;; esac
desc=$(jq -r '.cask.desc' package.json)
zap=$(jq -r --arg id "$bundle_id" '["~/Library/Preferences/\($id).plist"] + (.cask.zap // []) | sort
  | if length == 1 then "\"\(.[0])\"" else "[\n" + (map("    \"\(.)\",") | join("\n")) + "\n  ]" end' package.json)
cat >"dist/$token.rb" <<CASK
cask "$token" do
  version "$version"
  sha256 "$sha"

  url "https://github.com/$repo/releases/download/v#{version}/$name-#{version}.dmg"
  name "$name"
  desc "$desc"
  homepage "https://github.com/$repo"

  depends_on arch: :arm64
  depends_on macos: :$macos

  app "$name.app"

  uninstall quit: "$bundle_id"

  zap trash: $zap
end
CASK

echo "built $dmg ($(du -h "$dmg" | cut -f1 | tr -d ' '), notarized: $notarized) and dist/$token.rb"
if [ "$notarized" = no ]; then
  echo "release: not notarized, so macOS blocks the first open until the person allows it in Privacy & Security" >&2
fi
