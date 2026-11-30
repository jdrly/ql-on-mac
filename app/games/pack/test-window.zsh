#!/bin/zsh
# The pack's model against the shared backend, from nothing installed to everything uninstalled,
# in a sandbox: the window's own code, run without a window (--drive, tools/Drive.swift), on the
# stand-ins of scripts/test-platform.zsh. No Wine starts, nothing is downloaded, nothing opens on
# the display and nothing of a real install is touched. On a Mac.
#
#   app/games/pack/test-window.zsh [folder]     the tool app/games/pack/render.zsh has built,
#                                               against the repository's backend. Default folder
#                                               work/pack-drive: the checks as text, the window
#                                               at nineteen of the stages as PNGs
#   PACK_TEST_BUNDLE=/a/copy.app app/games/pack/test-window.zsh [folder]
#                                               an app's bundle instead: its own program, its own
#                                               backend and what it carries (app/pack/test-bundle.zsh
#                                               makes the copy and calls this). PACK_TEST_STANDINS
#                                               names what the bundle was built without
#                                               ("components", "games"): the sandbox's stand-ins
#                                               are used for those.
#
# Not covered: clicks, the menus, the file chooser of Choose…, a copy of Steam's Quake brought
# in, and anything that needs a real Wine session or a real game.
set -euo pipefail
here="${0:A:h}"
repo="${here:h:h:h}"
out="${1:-$repo/work/pack-drive}"
[[ "$out" == /* ]] || out="$PWD/$out"
bundle="${PACK_TEST_BUNDLE:-}"
if [[ -n "$bundle" ]]; then
  bin="$bundle/Contents/MacOS/QuakesOnMac"
  [[ -x "$bin" ]] || { print -u2 "no program in $bundle"; exit 1; }
else
  bin="$here/.build/pack-render"
  [[ -x "$bin" ]] || { print -u2 "no pack-render: run app/games/pack/render.zsh first"; exit 1; }
fi

box="$repo/work/pack-sandbox"
QOM_TEST_SANDBOX_ONLY=1 "$repo/scripts/test-platform.zsh" "$box"
box="${box:A}"
# the sandbox's own variables, as scripts/test-platform.zsh sets them for itself. Every one
# stands for something real: the engine's and Steam's downloads, nQuake's files, Quake II's
# demo, and macOS's open. The tool refuses to run without them.
export QOM_ROOT="$box/root" QOM_TEST_ENGINE="$box/engine.tar.xz" QOM_TEST_STEAM="$box/SteamSetup.exe"
export QOM_TEST_OPEN="$box/open" Q1_NQUAKE_URL="$box/nquake/files" Q1_NQUAKE_LIST="$box/nquake/list" Q2_TEST_DEMO="$box/q2demo.zip"
unset QOM_SHARED QOM_COMPONENTS QOM_BUNDLES QOM_TEST_RUNNING QOM_CONFIRMED QL_WORK QL_ENGINE QL_DOWNLOADS QL_LOGS QOM_SCRIPT QUAKE_KIT_RESOURCES
if [[ -n "$bundle" ]]; then
  # the bundle's own backend, fonts and art; only what it was built without is the sandbox's
  export PACK_TEST_BUNDLE="$bundle"
  [[ " ${PACK_TEST_STANDINS:-} " != *" components "* ]] || export QOM_COMPONENTS="$box/res/components"
  [[ " ${PACK_TEST_STANDINS:-} " != *" games "* ]] || export QOM_BUNDLES="$box/res/Games"
else
  export QOM_SCRIPT="$box/res/qom.zsh" QUAKE_KIT_RESOURCES="$here/.build/Resources"
fi
# (the backend leaves the player's Focus alone under a Wine that only pretends; said here too)
export QL_FOCUS=0
for f in "$QOM_TEST_ENGINE" "$QOM_TEST_STEAM" "$QOM_TEST_OPEN" "$Q1_NQUAKE_LIST" "$Q2_TEST_DEMO" "$box/res/qom.zsh"; do
  [[ -e "$f" ]] || { print -u2 "the sandbox has no ${f:t}: scripts/test-platform.zsh no longer makes it before it stops"; exit 1; }
done
[[ -d "$Q1_NQUAKE_URL" ]] || { print -u2 "the sandbox has no stand-in for nQuake's files"; exit 1; }

# Quake's free data, made slow enough to be seen on its way: one more file of 4 MB among the
# stand-ins for nQuake's, and a curl in front of curl. The game's script fetches with one curl
# that reads its files from a list (-K, url and output in pairs); for that call the stand-in
# copies the files itself, the large one in pieces with a pause between them (curl's own
# --limit-rate does nothing for files on this disk). Every other call goes to the real curl.
# The total the window has to show is summed here from the list, not asked of the backend.
dd if=/dev/urandom of="$Q1_NQUAKE_URL/gpl/id1/big.pk3" bs=1048576 count=4 2>/dev/null
"$repo/scripts/q1.zsh" nquake-list "$Q1_NQUAKE_URL" >"$Q1_NQUAKE_LIST"
export PACK_TEST_FREE_TOTAL=$(awk '!/^#/ && NF >= 3 { n += $2 } END { printf "%.0f\n", n }' "$Q1_NQUAKE_LIST")
real_curl=$(command -v curl)
mkdir -p "$box/slow"
export PACK_TEST_SLOWED="$box/slow/calls"
: >"$PACK_TEST_SLOWED"
cat >"$box/slow/curl" <<SLOW
#!/bin/sh
echo "curl \$*" >>"$PACK_TEST_SLOWED"
conf=
prev=
for a in "\$@"; do [ "\$prev" = -K ] && conf=\$a; prev=\$a; done
[ -n "\$conf" ] || exec "$real_curl" "\$@"
exec python3 - "\$conf" <<'COPY'
import os, sys, time, urllib.parse
url = None
for line in open(sys.argv[1]):
    key, _, value = line.strip().partition(" = ")
    value = value.strip('"').replace('\\\\"', '"').replace('\\\\\\\\', '\\\\')
    if key == "url":
        url = value
    elif key == "output" and url:
        source = urllib.parse.unquote(url[len("file://"):])
        os.makedirs(os.path.dirname(value), exist_ok=True)
        with open(source, "rb") as a, open(value, "wb") as b:
            while True:
                piece = a.read(262144)
                if not piece:
                    break
                b.write(piece)
                b.flush()
                os.fsync(b.fileno())
                if len(piece) == 262144:
                    time.sleep(0.6)
        url = None
COPY
SLOW
chmod +x "$box/slow/curl"

# two folders for Choose…: one without the game's file, one with a pak1.pak of the whole game
# (the script reads the names in the file's directory to tell)
export PACK_TEST_EMPTY="$box/empty" PACK_TEST_OWNED="$box/owned"
mkdir -p "$PACK_TEST_EMPTY" "$PACK_TEST_OWNED/ID1"
python3 -c 'import struct, sys
names = [n.encode() for n in sys.argv[2:]]
body = b"x" * 64 * len(names)
d = b"".join(n.ljust(56, b"\0") + struct.pack("<ii", 12 + 64 * i, 64) for i, n in enumerate(names))
open(sys.argv[1], "wb").write(b"PACK" + struct.pack("<ii", 12 + len(body), len(d)) + body + d)' \
  "$PACK_TEST_OWNED/ID1/PAK1.PAK" maps/e2m1.bsp maps/e4m8.bsp
rm -rf "$out"
mkdir -p "$out"
# (in the background and waited for: a signal to this script ends the tool with it, at once)
trap 'pkill -TERM -P $$ 2>/dev/null; exit 143' INT TERM HUP
waited() { "$@" & wait $!; }

PATH="$box/slow:$PATH" waited "$bin" --drive "$out" first

# Steam finished the two downloads, and its page for Quake was never confirmed
steam="$QOM_ROOT/support/bottle/drive_c/Program Files (x86)/Steam"
finish() { # <folder> <exe> <app id>
  mkdir -p "$steam/steamapps/common/$1"
  : >"$steam/steamapps/common/$1/$2"
  sed -i.bak 's/"1026"/"4"/' "$steam/steamapps/appmanifest_$3.acf"
}
finish "Quake 4" Quake4.exe 2210
mkdir -p "$steam/steamapps/common/Quake 4/q4base"
finish "Quake Live" quakelive_steam.exe 282440
rm -f "$steam/steamapps/appmanifest_2310.acf" "$steam/steamapps/appmanifest_2310.acf.bak"

waited "$bin" --drive "$out" ready

# everything is uninstalled again. A QL on Mac 0.1.0 install beside it: its bottle, not moved
mkdir -p "$QOM_ROOT/old/QL on Mac/bottle"
: >"$QOM_ROOT/old/QL on Mac/bottle/system.reg"
waited "$bin" --drive "$out" old

# and once more from nothing, with that install beside it: what waits behind the question goes on
rm -rf "$QOM_ROOT"
mkdir -p "$QOM_ROOT/old/QL on Mac/bottle"
: >"$QOM_ROOT/old/QL on Mac/bottle/system.reg"
waited "$bin" --drive "$out" resume
