#!/bin/zsh
# The Quake 4 window's model against the shared backend, from a first install to an uninstall,
# in a sandbox: the window's own code, run without a window (q4-render --drive, tools/Drive.swift),
# on the stand-ins of scripts/test-platform.zsh. No Wine starts and nothing of a real install is
# touched. On a Mac, after app/games/q4/render.zsh has built the tool.
#
#   app/games/q4/test-window.zsh [folder]     default work/q4-drive: the checks as text, the
#                                             window at ten of the stages as PNGs
#
# Not covered: clicks, the file chooser of Add…, a real Q4Max archive (the mod's files are put
# there by hand, as the backend's own test does), and anything that needs a real Wine session.
set -euo pipefail
here="${0:A:h}"
repo="${here:h:h:h}"
out="${1:-$repo/work/q4-drive}"
[[ "$out" == /* ]] || out="$PWD/$out"
bin="$here/.build/q4-render"
[[ -x "$bin" ]] || { print -u2 "no q4-render: run app/games/q4/render.zsh first"; exit 1; }

box="$repo/work/q4-sandbox"
QOM_TEST_SANDBOX_ONLY=1 "$repo/scripts/test-platform.zsh" "$box"
box="${box:A}"
export QOM_ROOT="$box/root" QOM_TEST_ENGINE="$box/engine.tar.xz" QOM_TEST_STEAM="$box/SteamSetup.exe"
export QOM_SCRIPT="$box/res/qom.zsh" QUAKE_KIT_RESOURCES="$here/.build/Resources"
unset QOM_SHARED QOM_COMPONENTS QOM_BUNDLES QOM_TEST_RUNNING QOM_CONFIRMED QL_WORK QL_ENGINE QL_DOWNLOADS QL_LOGS
# (a start through the backend would switch the player's Focus on by their Shortcut, if they have
# made one: the backend does that on a Mac, also for a Wine that only pretends. Not from a test.)
export QL_FOCUS=0
rm -rf "$out"
mkdir -p "$out"

# first, with a QL on Mac 0.1.0 install beside it (its bottle, not moved): the question
mkdir -p "$QOM_ROOT/old/QL on Mac/bottle"
: >"$QOM_ROOT/old/QL on Mac/bottle/system.reg"
"$bin" --drive "$out" old
# then from nothing again, without one
QOM_TEST_SANDBOX_ONLY=1 "$repo/scripts/test-platform.zsh" "$box" >/dev/null

"$bin" --drive "$out" install

# Steam finished the download
game="$QOM_ROOT/support/bottle/drive_c/Program Files (x86)/Steam/steamapps/common/Quake 4"
mkdir -p "$game/q4base"
: >"$game/Quake4.exe"
sed -i.bak 's/"1026"/"4"/' "${game:h:h}/appmanifest_2210.acf"

"$bin" --drive "$out" ready

# Q4Max is added (its two files, and a pk4 of the game's with two multiplayer maps in it)
mkdir -p "$game/q4max"
: >"$game/q4max/zz-q4max-game-082.pk4"
python3 -c 'import sys, zipfile
z = zipfile.ZipFile(sys.argv[1], "w")
for n in ("maps/mp/q4dm7.map", "maps/mp/q4dm1.map", "maps/mp/q4dm1.proc", "maps/game/storage1.map"): z.writestr(n, "x")
z.close()' "$game/q4base/pak001.pk4"

"$bin" --drive "$out" mod
