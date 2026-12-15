#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."

usage() {
  cat <<'EOF'
usage: scripts/drive.sh glyph <dir> | settings <dir> | popover <dir> | overlay <dir> | card <dir> | access <dir> | sheet <dir> | menus
Builds scripts/drive/main.swift with the app's own shell files and draws each surface offscreen from fixed timers:
  glyph     the menu bar item in each state on a light and a dark bar, as glyph.png
  settings  every Settings pane in light and dark, as settings-<pane>-<look>.png
  popover   the countdown popover in each state, light and dark
  overlay   the break screen for a short and a long break
  card      the blink and posture reminder cards
  access    the Notifications and Pausing panes with every grant denied, as denied-<pane>-<look>.png
  sheet     the Reset to Defaults… confirmation in light and dark, and its text
  menus     the menu text for each state
EOF
}
case ${1:-} in glyph | settings | popover | overlay | card | access | sheet | menus) ;; *) usage >&2 && exit 2 ;; esac

out=apps/app/.build/drive
mkdir -p "$out"
shell=()
for f in apps/app/Sources/EyeBreak/*.swift; do [ "$(basename "$f")" = main.swift ] || shell+=("$f"); done
if [ ! -x "$out/drive" ] || [ -n "$(find apps/app/Sources scripts/drive -name '*.swift' -newer "$out/drive")" ]; then
  swiftc -O -parse-as-library -module-name EyeBreakCore -emit-library -static -emit-module \
    -emit-module-path "$out" -o "$out/libEyeBreakCore.a" apps/app/Sources/EyeBreakCore/*.swift
  swiftc -O -default-isolation MainActor -I "$out" -L "$out" -lEyeBreakCore scripts/drive/main.swift "${shell[@]}" -o "$out/drive"
fi
"$out/drive" "$@"
