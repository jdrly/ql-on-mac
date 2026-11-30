#!/bin/zsh
# Compiles FirstStart, the first-start window of Quake and Quake II (on a Mac), and puts beside
# it what it needs in a game's bundle:
#   .build/FirstStart            goes to <game>.app/Contents/MacOS/FirstStart
#   .build/Resources/Fonts, Art  go to <game>.app/Contents/Resources/ (Art holds both games'
#                                pictures here; a bundle needs only its own two)
# The bundle also needs Contents/Resources/first-start.conf (tools/FirstStartMain.swift says what
# is in it) and, in its launcher.conf, the line "window FirstStart" (glmt/host/README.md).
#
#   app/games/firststart/build.zsh                    the program
#   app/games/firststart/build.zsh --render [folder]  also every state of the window for both
#                                                     games as PNGs (default work/firststart-renders)
set -euo pipefail
here="${0:A:h}"
app="${here:h:h}"
repo="${app:h}"
[[ "$(uname -s)" == Darwin ]] || { print -u2 "this builds on a Mac"; exit 1; }
build="$here/.build"
rm -rf "$build/Resources"
mkdir -p "$build/Resources/Fonts" "$build/Resources/Art"
cp "$app"/kit/Resources/Fonts/*.ttf "$build/Resources/Fonts/"
for f in q1-steam-library-hero.jpg q1-steam-logo.png q2-steam-library-hero.jpg q2-steam-logo.png; do
  cp "$repo/docs/design-assets/$f" "$build/Resources/Art/"
done
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
swiftc -parse-as-library -O -target arm64-apple-macos26.5 -import-objc-header "$repo/glmt/host/applauncher_handover.h" \
  -o "$build/FirstStart" "$app"/kit/Sources/*.swift "$here"/*.swift "$here/tools/FirstStartMain.swift"
print "built $build/FirstStart"
if [[ "${1:-}" == --render ]]; then
  out="${2:-$repo/work/firststart-renders}"
  mkdir -p "$out"
  QUAKE_KIT_RESOURCES="$build/Resources" "$build/FirstStart" --render "${out:A}"
fi
