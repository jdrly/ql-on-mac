#!/bin/zsh
# Compiles the kit with Quake 4's window and draws every state of it as PNGs, without showing
# anything (on a Mac). There is no Quake 4 app yet; this is the window by itself.
#
#   app/games/q4/render.zsh [folder]     default work/q4-renders
set -euo pipefail
here="${0:A:h}"
app="${here:h:h}"
repo="${app:h}"
[[ "$(uname -s)" == Darwin ]] || { print -u2 "this draws with AppKit: run it on a Mac"; exit 1; }
out="${1:-$repo/work/q4-renders}"
build="$here/.build"
rm -rf "$build/Resources"
mkdir -p "$build/Resources/Fonts" "$build/Resources/Art" "$out"
cp "$app"/kit/Resources/Fonts/*.ttf "$build/Resources/Fonts/"
cp "$repo/docs/design-assets/q4-steam-library-hero.jpg" "$repo/docs/design-assets/q4-steam-logo.png" "$build/Resources/Art/"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
swiftc -parse-as-library -O -target arm64-apple-macos26.5 -o "$build/q4-render" \
  "$app"/kit/Sources/*.swift "$here"/*.swift "$here"/tools/*.swift
QUAKE_KIT_RESOURCES="$build/Resources" "$build/q4-render" "${out:A}"
