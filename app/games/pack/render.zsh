#!/bin/zsh
# Compiles the kit with the four games' views and the pack's window, and draws every state of
# that window as PNGs, without showing anything (on a Mac). There is no pack app yet; this is
# the window by itself.
#
#   app/games/pack/render.zsh [folder]     default work/pack-renders
set -euo pipefail
here="${0:A:h}"
app="${here:h:h}"
repo="${app:h}"
[[ "$(uname -s)" == Darwin ]] || { print -u2 "this draws with AppKit: run it on a Mac"; exit 1; }
out="${1:-$repo/work/pack-renders}"
build="$here/.build"
rm -rf "$build/Resources"
mkdir -p "$build/Resources/Fonts" "$build/Resources/Art" "$out"
cp "$app"/kit/Resources/Fonts/*.ttf "$build/Resources/Fonts/"
for game in q1 q2 q4 ql; do
  cp "$repo/docs/design-assets/$game-steam-library-hero.jpg" "$repo/docs/design-assets/$game-steam-logo.png" "$build/Resources/Art/"
done
cp "$here"/Art/* "$build/Resources/Art/"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
# (the first-start model is the native games' panel here; its hand-over to a game's launcher is
# compiled in with it and never taken in the pack)
swiftc -parse-as-library -O -target arm64-apple-macos26.5 -import-objc-header "$repo/glmt/host/applauncher_handover.h" \
  -o "$build/pack-render" "$app"/kit/Sources/*.swift "$app"/games/ql/QuakeLiveViews.swift "$app"/games/q4/*.swift \
  "$app"/games/firststart/*.swift "$here"/*.swift "$here"/tools/*.swift
QUAKE_KIT_RESOURCES="$build/Resources" "$build/pack-render" "${out:A}"
