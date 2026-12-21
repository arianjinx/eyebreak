#!/usr/bin/env bash
# Builds dist/<App>-<version>.dmg and its .sha256 for a GitHub Release. The same script ships in each
# of the maker's menu bar apps.
#
#   scripts/release.sh                      build the DMG from a fresh scripts/bundle.sh build
#   scripts/release.sh --skip-build         package the app already in dist/
#   scripts/release.sh --publish [notes]    release the app if it changed since the last release
#   scripts/release.sh --due                exit 0 when --publish would release, 10 when not; any machine
#
# A release is Developer ID signed and notarized, or it is not made. The script stops when this Mac
# holds no "Developer ID Application" certificate (DEVELOPER_ID names one) or no notarytool keychain
# profile (NOTARY_PROFILE, default "notary"). It never ships an ad hoc or Apple Development build.
#
# --publish runs on a clean main that matches origin. When a commit since the last v* tag touched the
# app (apps/app outside its tests, scripts/bundle.sh or scripts/icon.sh), it bumps package.json
# (minor when one of those commits is a feat, else patch) unless that version is still unreleased,
# builds, notarizes, commits the bump, pushes main and publishes v<version> with the DMG and its
# checksum. The notes list the feat, fix and perf subjects; a Markdown file given after --publish
# replaces that list. With nothing changed it says so and stops, so it is safe to run any time.
# .github/workflows/release.yml runs it when started by hand, once the repository holds the signing secrets.
set -euo pipefail
cd "$(dirname "$0")/.."

mode=${1:-build}
case $mode in build | --skip-build | --publish | --due) ;; *) echo "release: unknown option $mode" >&2; exit 2 ;; esac
die() { echo "release: $*" >&2; exit 1; }

work=$(mktemp -d)
mount_point=""
bumped=no
cleanup() {
  [ -z "$mount_point" ] || hdiutil detach -quiet "$mount_point" 2>/dev/null || true
  rm -rf "$work"
  [ "$bumped" = no ] || git checkout --quiet -- package.json
}
trap cleanup EXIT

if [ "$mode" = --publish ] || [ "$mode" = --due ]; then
  [ "$(git branch --show-current)" = main ] || die "$mode runs on main"
  [ -z "$(git status --porcelain)" ] || die "$mode needs a clean worktree"
  git fetch --quiet --tags origin main
  [ "$(git rev-parse HEAD)" = "$(git rev-parse origin/main)" ] || die "main differs from origin/main; pull or push first"
  last=$(git describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || true)
  app_paths=(apps/app ':(exclude)apps/app/Tests' scripts/bundle.sh scripts/icon.sh)
  changes=$(git log --format=%s ${last:+"$last"..HEAD} -- "${app_paths[@]}")
  if [ -z "$changes" ]; then
    echo "release: the app has not changed since $last; nothing to publish"
    [ "$mode" = --publish ] && exit 0 || exit 10
  fi
  if [ "$mode" = --due ]; then
    echo "release: due, $(wc -l <<<"$changes" | tr -d ' ') app commits since ${last:-the first commit}"
    exit 0
  fi
fi

identity=${DEVELOPER_ID:-$(security find-identity -v -p codesigning | awk -F'"' '/Developer ID Application/ { print $2; exit }')}
profile=${NOTARY_PROFILE:-notary}
[ -n "$identity" ] || die "no Developer ID Application certificate in the keychain; a release is never ad hoc signed"
xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 \
  || die "no notarytool keychain profile \"$profile\"; run: xcrun notarytool store-credentials $profile"

if [ "$mode" = --publish ]; then
  notes_file=${2:-}
  [ -z "$notes_file" ] || [ -f "$notes_file" ] || die "no notes file at $notes_file"
  command -v gh >/dev/null || die "install gh (brew install gh) to publish"
  version=$(jq -r .version package.json)
  if git rev-parse -q --verify "refs/tags/v$version" >/dev/null; then
    IFS=. read -r major minor patch <<<"$version"
    if grep -Eq '^feat(\(|!|:)' <<<"$changes"; then
      version="$major.$((minor + 1)).0"
    else
      version="$major.$minor.$((patch + 1))"
    fi
    perl -pi -e 's/^(\s*"version":\s*")[^"]+(")/${1}'"$version"'${2}/' package.json
    bumped=yes
    [ "$(jq -r .version package.json)" = "$version" ] || die "could not write version $version to package.json"
  fi
fi

[ "$mode" = --skip-build ] || scripts/bundle.sh >&2
apps=(dist/*.app)
[ "${#apps[@]}" -eq 1 ] && [ -d "${apps[0]}" ] || die "expected one app in dist/, found: ${apps[*]}"
app=${apps[0]}
info() { /usr/libexec/PlistBuddy -c "Print :$1" "$app/Contents/Info.plist"; }
name=$(info CFBundleName)
version=$(info CFBundleShortVersionString)
bundle_id=$(info CFBundleIdentifier)
minimum=$(info LSMinimumSystemVersion)
dmg="dist/$name-$version.dmg"
case $bundle_id in *.adhoc) die "$app has the ad hoc bundle id $bundle_id" ;; esac
[ "$version" = "$(jq -r .version package.json)" ] || die "$app is version $version, package.json says $(jq -r .version package.json)"

codesign -d --entitlements - --xml "$app" >"$work/entitlements.plist" 2>/dev/null || true
sign=(codesign --force --options runtime --timestamp --sign "$identity")
[ -s "$work/entitlements.plist" ] && sign+=(--entitlements "$work/entitlements.plist")
"${sign[@]}" "$app"
if grep -q get-task-allow <<<"$(codesign -d --entitlements - --xml "$app" 2>/dev/null)"; then
  die "$app carries get-task-allow, which notarization refuses"
fi
codesign --verify --strict --deep "$app"
grep -q '^Authority=Developer ID Application' <<<"$(codesign -dvv "$app" 2>&1)" || die "$app is not signed with a Developer ID"
ditto -c -k --keepParent "$app" "$work/app.zip"
xcrun notarytool submit "$work/app.zip" --keychain-profile "$profile" --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"

# dmgbuild writes the window layout into .DS_Store itself, so no Finder window opens and the
# layout cannot be lost to a race. It runs from a throwaway venv, pinned by hash.
command -v uv >/dev/null || die "install uv (brew install uv) to build the DMG"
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

codesign --force --timestamp --sign "$identity" "$dmg"
xcrun notarytool submit "$dmg" --keychain-profile "$profile" --wait
xcrun stapler staple "$dmg"
xcrun stapler validate "$dmg"
spctl --assess --type open --context context:primary-signature --verbose "$dmg"

mount_point=$(mktemp -d)
hdiutil attach -quiet -readonly -nobrowse -noautoopen -mountpoint "$mount_point" "$dmg"
[ "$(readlink "$mount_point/Applications")" = /Applications ] || die "the DMG has no Applications link"
for item in "$name.app" .DS_Store .background.tiff .VolumeIcon.icns; do
  [ -e "$mount_point/$item" ] || die "the DMG lacks $item"
done
codesign --verify --strict --deep "$mount_point/$name.app"
xcrun stapler validate "$mount_point/$name.app"
hdiutil detach -quiet "$mount_point"
rmdir "$mount_point"
mount_point=""

(cd dist && shasum -a 256 "$(basename "$dmg")" >"$(basename "$dmg").sha256")
echo "built $dmg ($(du -h "$dmg" | cut -f1 | tr -d ' '), Developer ID signed and notarized)"
[ "$mode" = --publish ] || exit 0

repo=$(git remote get-url origin | sed -E 's#(git@github.com:|https://github.com/)##; s#\.git$##')
notes="$work/notes.md"
if [ -n "$notes_file" ]; then
  cat "$notes_file" >"$notes"
else
  grep -E '^(feat|fix|perf)(\(|!|:)' <<<"$changes" | sed -E 's/^[a-z]+(\([^)]*\))?!?: */- /' >"$notes" || true
  [ -s "$notes" ] || echo "- Small fixes and updates." >"$notes"
fi
cat >>"$notes" <<NOTES

Download **$(basename "$dmg")**, open it and drag $name to Applications. SHA-256 is in $(basename "$dmg").sha256. Apple silicon, macOS $minimum or later. Signed with a Developer ID and notarized. See the [README](https://github.com/$repo#readme) for permissions and uninstall steps.
NOTES

if [ "$bumped" = yes ]; then
  git commit --quiet -m "chore(release): $name $version" -- package.json
  bumped=no
  git push --quiet origin main
fi
gh release create "v$version" "$dmg" "$dmg.sha256" --repo "$repo" --target "$(git rev-parse HEAD)" \
  --title "$name $version" --notes-file "$notes"
git fetch --quiet --tags origin
echo "published https://github.com/$repo/releases/tag/v$version"
