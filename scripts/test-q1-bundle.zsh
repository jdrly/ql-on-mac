#!/bin/zsh
# scripts/q1.zsh on any machine, without the game, the network or a display: the launcher's
# ${NAME} values and the conf written for ezQuake's bundle, the script on a folder that is handed
# over, the look at a folder, and the fetch of nQuake's files. For the first: a bundle is made in a scratch folder with the real launcher (glmt/host/applauncher.c),
# the conf of q1.zsh bundle-conf and a stand-in game that says what it was given. Nothing of the
# real game runs, nothing outside the scratch folder is written, and nothing comes on the screen
# (on a Mac the launcher's alerts are kept to stderr: APPLAUNCHER_NO_ALERT). Its bundles have no
# Info.plist, so no bundle id, and are started by their path; every program in them is a shell
# script of this file's, never one that was built.
#
#   scripts/test-q1-bundle.zsh [scratch folder]
set -uo pipefail
here="${0:A:h}"
# No program built earlier is ever picked up: a tree that has a built first-start window (a real
# one, which opens on the display and writes preferences under its bundle's id) would otherwise
# lend it to any call here that forgot to name its stand-in. The calls that want a window's
# program name the stand-in themselves.
export Q1_FIRSTSTART=0
unset Q1_COMPONENTS Q1_BUNDLE Q1_APP
box="${1:-${TMPDIR:-/tmp}/q1 bundle test.$$}"   # (a space in it, as the shared folder has)
rm -rf "$box"; mkdir -p "$box"; box="${box:A}"
checks=0 failures=0
ok() { # <what> <command...>
  local what="$1"; shift
  checks=$((checks + 1))
  if "$@" >/dev/null 2>&1; then print -r -- "ok   $what"; else failures=$((failures + 1)); print -r -- "FAIL $what"; fi
}
has() { [[ "$1" == *"$2"* ]]; }
line() { print -r -- "$1" | grep -qxF -- "$2"; }

app="$box/Test.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
ldl=(); [[ "$(uname -s)" == Darwin ]] || ldl=(-ldl)
cc -O2 -Wall -Wextra -Werror -o "$app/Contents/MacOS/quake" "$here/../glmt/host/applauncher.c" $ldl || { print "the launcher does not compile"; exit 1; }
# the stand-in game: one line per thing it was given
print -r -- '#!/bin/sh
echo "HOME=$HOME"
echo "GLMT_LOG=$GLMT_LOG"
echo "QOM_GAME_DIR=$QOM_GAME_DIR"
echo "QOM_LOGS=$QOM_LOGS"
echo "FOLDER=$APPLAUNCHER_FOLDER"
for a in "$@"; do echo "arg=$a"; done' >"$app/Contents/MacOS/ezQuake"
chmod +x "$app/Contents/MacOS/ezQuake"
conf="$app/Contents/Resources/launcher.conf"
# start <env pairs...>: the bundle with only that in its environment; what the game printed
start() { env -i PATH="$PATH" HOME="$box/user" APPLAUNCHER_NO_ALERT=1 "$@" "$app/Contents/MacOS/quake" 2>&1; }
game_log() { cat "$1/q1.log" 2>/dev/null; }
data_in() { mkdir -p "$1/nquake/id1"; : >"$1/nquake/id1/pak0.pak"; }

# --- the conf of a build in a checkout: its own folders unless the caller names others -----------
dev="$box/work dir/q1" devlogs="$box/work dir/logs"
QL_WORK="$box/work dir" "$here/q1.zsh" bundle-conf >"$conf"
ok "checkout conf: the folders are the checkout's" grep -qF "env QOM_GAME_DIR=\${Q1_DIR:-$dev}" "$conf"
data_in "$dev"
start >/dev/null; out=$(game_log "$devlogs")
ok "nothing handed over: the game folder of the build" line "$out" "arg=$dev/nquake"
ok "nothing handed over: home of the build" line "$out" "HOME=$dev/home"
ok "nothing handed over: glmt's log of the build" line "$out" "GLMT_LOG=$devlogs/q1-glmt.log"
ok "nothing handed over: the game has the folder in its environment" line "$out" "QOM_GAME_DIR=$dev"
ok "the launcher's own folder is in the environment" line "$out" "FOLDER=$app/Contents/MacOS"
ok "a double click opens the menu" line "$out" "arg=+menu_main"

given="$box/Application Support/Quakes on Mac/games/quake" glogs="$box/Logs/Quakes on Mac"
data_in "$given"
start "QOM_GAME_DIR=$given" "QOM_LOGS=$glogs" >/dev/null; out=$(game_log "$glogs")
ok "both handed over: the game folder" line "$out" "arg=$given/nquake"
ok "both handed over: home" line "$out" "HOME=$given/home"
ok "both handed over: glmt's log" line "$out" "GLMT_LOG=$glogs/q1-glmt.log"
ok "both handed over: home was made" test -d "$given/home"
ok "both handed over: nothing new in the build's logs" eval '[[ $(grep -c "^===" "$devlogs/q1.log") == 1 ]]'

rm -rf "$glogs"
start "QOM_GAME_DIR=$given" >/dev/null; out=$(tail -20 "$devlogs/q1.log")
ok "only the folder handed over: it is used, the logs are the build's" line "$out" "arg=$given/nquake"

legacy="$box/legacy q1"; data_in "$legacy"
start "Q1_DIR=$legacy" >/dev/null; out=$(tail -20 "$devlogs/q1.log")
ok "Q1_DIR alone: it is the game's folder" line "$out" "arg=$legacy/nquake"
start "Q1_DIR=$legacy" "QOM_GAME_DIR=$given" >/dev/null; out=$(tail -20 "$devlogs/q1.log")
ok "both names: QOM_GAME_DIR wins" line "$out" "arg=$given/nquake"

out=$(start "QOM_GAME_DIR=$box/nowhere"); code=$?
ok "a folder without data: the alert's words and no start" eval '(( code == 1 )) && has "$out" "no id1/pak0.pak"'
out=$(start "QOM_LOGS="); code=$?
ok "a variable handed over empty: no start, and it says which" eval '(( code == 1 )) && has "$out" "(QOM_LOGS)"'
ok "a variable handed over empty: no folder was made at the root" test ! -e /q1.log

# --- the conf for an app: the shared folder, no path of this machine ------------------------------
Q1_BUNDLE=shared QL_WORK="$box/work dir" "$here/q1.zsh" bundle-conf >"$conf"
ok "app conf: no path of this machine or checkout" eval '! grep -qF -e "$box" -e "${here:h}" -e "$HOME" "$conf"'
shared="$box/user/Library/Application Support/Quakes on Mac/games/quake" slogs="$box/user/Library/Logs/Quakes on Mac"
out=$(start); code=$?
ok "app conf, no data yet: the alert's words" eval '(( code == 1 )) && has "$out" "Quake has no game data yet."'
data_in "$shared"
start >/dev/null; out=$(game_log "$slogs")
ok "app conf, nothing handed over: the shared game folder under the user's home" line "$out" "arg=$shared/nquake"
ok "app conf, nothing handed over: home is the game's" line "$out" "HOME=$shared/home"
ok "app conf, nothing handed over: the logs are the user's Library/Logs" line "$out" "GLMT_LOG=$slogs/q1-glmt.log"
env -i PATH="$PATH" HOME="$box/user" APPLAUNCHER_NO_ALERT=1 "QOM_GAME_DIR=$given" "QOM_LOGS=$glogs" "$app/Contents/MacOS/quake" -nosound +map dm6 >/dev/null 2>&1; out=$(game_log "$glogs")
ok "app conf, both handed over: they win" line "$out" "arg=$given/nquake"
ok "app conf: the caller's arguments come last, and no menu then" eval 'has "$out" $'"'"'arg=-nosound\narg=+map\narg=dm6'"'"' && ! line "$out" "arg=+menu_main"'

# --- the launcher's values, one by one --------------------------------------------------------------
try() { print -r -- "run ezQuake"$'\n'"$1" >"$conf"; }
try 'arg ${A:-${B:-third}}'
ok '${A:-${B:-x}}: the first' line "$(start A=one B=two)" "arg=one"
ok '${A:-${B:-x}}: the second' line "$(start B=two)" "arg=two"
ok '${A:-${B:-x}}: the last' line "$(start)" "arg=third"
ok '${A:-${B:-x}}: an empty first is not taken' line "$(start A= B=two)" "arg=two"
try 'arg a${A:-}b'
ok '${A:-}: nothing, said outright' line "$(start)" "arg=ab"
try $'env A=from the file\narg ${A}'
ok 'an env line counts for the lines below it' line "$(start)" "arg=from the file"
ok 'an env line keeps the caller'"'"'s value' line "$(start A=mine)" "arg=mine"
try $'arg ${A}\nenv A=late'
out=$(start); code=$?
ok 'an env line does not count for the lines above it' eval '(( code == 1 )) && has "$out" "(A)"'
try $'home '"$box"$'/a home\narg ${HOME}'
ok '${HOME} below a home line is still the user'"'"'s' line "$(start)" "arg=$box/user"
try 'arg ${A'
out=$(start); code=$?
ok 'a ${ without its }: stopped with a message' eval '(( code == 1 )) && has "$out" "without its }"'
try 'arg $A and {B} and $(C)'
ok 'a line without ${ is taken as it is' line "$(start A=x)" 'arg=$A and {B} and $(C)'
try 'arg ${A}'
ok 'a value is not filled in twice' line "$(start 'A=${B}' B=no)" 'arg=${B}'
try $'gate ${G}/open\nwindow ezQuake\narg game'
mkdir -p "$box/g"; : >"$box/g/open"
ok 'a gate follows the environment: open, the game' line "$(start "G=$box/g")" "arg=game"
ok 'a gate follows the environment: closed, the window (no arguments of the game)' eval '! line "$(start "G=$box/none")" "arg=game"'

# --- the script on a folder that is handed over ------------------------------------------------------
# (a made-up game folder at the pinned commit, so nothing is fetched)
pin=$(sed -n 's/^NQUAKE_COMMIT=//p' "$here/q1.zsh")
g="$box/Application Support/handed over/quake"
mkdir -p "$g/nquake/id1/without-pak1"
: >"$g/nquake/id1/pak0.pak"; print -r -- "$pin" >"$g/nquake/.q1-data"
print -r -- "the full game" >"$g/nquake/id1/pak1.pak"; : >"$g/nquake/id1/without-pak1/gpl_maps.pk3"
q1() { env -u Q1_DIR -u QOM_ROOT -u QOM_SHARED QL_WORK="$box/work dir" QOM_GAME_DIR="$g" "$here/q1.zsh" "$@" 2>&1; }
out=$(q1 source)
ok "QOM_GAME_DIR: source reads that folder" line "$out" "data=$g/nquake"
ok "a pak1.pak put there another way: full, and no choice yet" eval 'line "$out" "data_kind=full" && line "$out" "source=" && line "$out" "ready=0"'
q1 use free >/dev/null
out=$(q1 source)
ok "use free on it: the shareware, chosen" eval 'line "$out" "data_kind=free" && line "$out" "source=free" && line "$out" "ready=1"'
ok "use free on it: that pak1.pak is kept, not deleted" eval '[[ "$(<"$g/data/pak1.pak")" == "the full game" && ! -e "$g/nquake/id1/pak1.pak" ]]'
ok "use free on it: the GPL maps are back" test -f "$g/nquake/id1/gpl_maps.pk3"
ok "nothing of the player's side went into the work folder" eval '[[ ! -e "$box/work dir/q1/source" && ! -e "$box/work dir/q1/data" && ! -e "$box/work dir/q1/state" ]]'
out=$(env -u QOM_GAME_DIR -u Q1_DIR -u QOM_SHARED QOM_ROOT="$box/root" "$here/q1.zsh" source 2>&1)
ok "QOM_ROOT alone: the platform's games/quake (nothing there yet)" eval 'line "$out" "data=" && line "$out" "free=absent"'
out=$(env -u QOM_GAME_DIR -u QOM_ROOT -u QOM_SHARED QL_WORK="$box/work dir" Q1_DIR="$g" "$here/q1.zsh" source 2>&1)
ok "Q1_DIR alone: as before" line "$out" "data=$g/nquake"

# --- a look at a folder before it is chosen ----------------------------------------------------------
# pak <file> <name inside>...: a pak file with those names in its directory
pak() {
  python3 -c 'import struct, sys
names = [n.encode() for n in sys.argv[2:]]
body = b"x" * 64 * len(names)
d = b"".join(n.ljust(56, b"\0") + struct.pack("<ii", 12 + 64 * i, 64) for i, n in enumerate(names))
open(sys.argv[1], "wb").write(b"PACK" + struct.pack("<ii", 12 + len(body), len(d)) + body + d)' "$@"
}
cd1="$box/a cd"; mkdir -p "$cd1/ID1"; pak "$cd1/ID1/PAK1.PAK" maps/e2m1.bsp maps/e4m8.bsp
flat="$box/flat"; mkdir -p "$flat"; pak "$flat/pak1.pak" maps/e2m1.bsp
other="$box/other pak"; mkdir -p "$other"; pak "$other/pak1.pak" maps/dm9.bsp
empty="$box/empty folder"; mkdir -p "$empty"
fresh="$box/Application Support/not there yet/quake"
look() { env -u Q1_DIR -u QOM_ROOT -u QOM_SHARED QL_WORK="$box/work dir" QOM_GAME_DIR="$fresh" "$here/q1.zsh" check folder "$@" 2>&1; }
out=$(look "$cd1"); code=$?
ok "check folder: a CD's layout (ID1/PAK1.PAK) is the whole game" eval '(( code == 0 )) && line "$out" "folder=$cd1" && line "$out" "folder_state=ok" && line "$out" "folder_message=pak1.pak found."'
ok "check folder: three lines and nothing else" eval '[[ $(print -r -- "$out" | wc -l | tr -d " ") == 3 ]]'
ok "check folder: pak1.pak in the folder itself" line "$(look "$flat")" "folder_state=ok"
out=$(look "$empty"); code=$?
ok "check folder: a folder without the file" eval '(( code == 0 )) && line "$out" "folder_state=missing" && line "$out" "folder_message=No pak1.pak in that folder."'
out=$(look "$other")
ok "check folder: a pak1.pak that is not the game's" eval 'line "$out" "folder_state=missing" && line "$out" "folder_message=That pak1.pak is not the full game'"'"'s."'
ok "check folder: a folder that is not there" line "$(look "$box/nowhere at all")" "folder_state=missing"
out=$(look); code=$?
ok "check folder without a folder: refused" eval '(( code != 0 ))'
ok "check folder made nothing: no game folder, no note, no choice" test ! -e "$fresh"
# on a folder that has a choice already: nothing of it moves
before=$(cd "$g" && find . -type f | sort | xargs cksum)
env -u Q1_DIR -u QOM_ROOT -u QOM_SHARED QL_WORK="$box/work dir" QOM_GAME_DIR="$g" "$here/q1.zsh" check folder "$cd1" >/dev/null 2>&1
ok "check folder beside a choice: every file as it was, none added" eval '[[ "$(cd "$g" && find . -type f | sort | xargs cksum)" == "$before" ]]'
out=$(q1 source)
ok "check folder beside a choice: source still says free, and knows no folder" eval 'line "$out" "source=free" && line "$out" "folder_state=none" && line "$out" "folder_message="'
# and use folder says the same as the look did
q1 use folder "$other" >/dev/null; out=$(q1 source)
ok "use folder on the wrong pak: refused with the look's words, the choice stays" eval 'line "$out" "folder_message=That pak1.pak is not the full game'"'"'s." && line "$out" "folder_state=missing" && line "$out" "source=free"'
q1 use folder "$cd1" >/dev/null; out=$(q1 source)
ok "use folder on the CD: chosen, the whole game" eval 'line "$out" "source=folder" && line "$out" "data_kind=full" && line "$out" "ready=1" && line "$out" "folder_state=ok" && line "$out" "imported_from=$cd1"'

# --- nQuake's files: fetched with curl, each against the list ------------------------------------------
# (scripts/test-q1-fixture.zsh's stand-in, named as a folder: no network. git and python3 are not
# on a player's Mac, and Perl is not promised to stay (macOS's shasum is a Perl script): stand-ins
# that note a call are first in the PATH.)
fix="$box/nquake fixture"; "$here/test-q1-fixture.zsh" "$fix" >/dev/null
mkdir -p "$box/no tools"
for tool in git python3 perl shasum; do print -r -- '#!/bin/sh'$'\n''echo "$0 $*" >>"'"$box"'/tools called"; exit 97' >"$box/no tools/$tool"; chmod +x "$box/no tools/$tool"; done
r="$box/fetch root"
fetch() { env -u Q1_DIR -u QOM_GAME_DIR -u QOM_SHARED PATH="$box/no tools:$PATH" QOM_ROOT="$r" Q1_NQUAKE_URL="${url:-$fix/files}" Q1_NQUAKE_LIST="$fix/list" "$here/q1.zsh" "$@" 2>&1; }
nq="$r/support/games/quake/nquake" dl="$r/downloads/nquake-files"
ok "nquake-list: the Windows programs and the DOS program are not in it" eval '! grep -q -e "\.exe" -e "\.EXE" "$fix/list" && [[ $(grep -vc "^#" "$fix/list") == 8 ]]'

print -r -- "changed on the way" >"$fix/files/non-gpl/qw/maps/dm6.bsp.right"; mv "$fix/files/non-gpl/qw/maps/dm6.bsp" "$fix/files/non-gpl/qw/maps/dm6.bsp.keep"; mv "$fix/files/non-gpl/qw/maps/dm6.bsp.right" "$fix/files/non-gpl/qw/maps/dm6.bsp"
out=$(fetch use free); code=$?
ok "a file that is not the listed one: use free fails" eval '(( code != 0 )) && has "$out" "non-gpl/qw/maps/dm6.bsp"'
ok "a file that is not the listed one: no game folder, no choice" eval '[[ ! -e "$nq" && ! -e "$r/support/games/quake/source" ]]'
ok "a file that is not the listed one: it is not kept, the right ones are" eval '[[ ! -e "$dl/non-gpl/qw/maps/dm6.bsp" && -f "$dl/qsw106/ID1/PAK0.PAK" ]]'
out=$(fetch source)
ok "a file that is not the listed one: source says the fetch failed, with a sentence" eval 'line "$out" "free=failed" && line "$out" "ready=0" && has "$out" "free_message=The download stopped."'
rm "$fix/files/non-gpl/qw/maps/dm6.bsp"
out=$(fetch use free); code=$?
ok "a file the server does not have: use free fails, no game folder" eval '(( code != 0 )) && [[ ! -e "$nq" ]]'
mv "$fix/files/non-gpl/qw/maps/dm6.bsp.keep" "$fix/files/non-gpl/qw/maps/dm6.bsp"
print -r -- "left by something else" >"$dl/gpl/stray.cfg"
out=$(fetch use free); code=$?
ok "the file is right again: use free asks for that one alone and succeeds" eval '(( code == 0 )) && has "$out" "fetching nQuake'"'"'s files: 1 of 8"'
out=$(fetch source)
ok "after it: ready on the free files" eval 'line "$out" "ready=1" && line "$out" "source=free" && line "$out" "data_kind=free" && line "$out" "free=ready"'
ok "the game folder: pak0.pak is the fetched one" cmp -s "$nq/id1/pak0.pak" "$fix/files/qsw106/ID1/PAK0.PAK"
ok "the game folder: a name with a space arrived" test -f "$nq/ezquake/Online Manual.url"
ok "the game folder: no Windows program, nothing that was not listed" eval '[[ -z "$(find "$nq" -name "*.exe" -o -name stray.cfg)" ]]'
ok "the game folder: text files have Unix line ends" eval '! grep -q $'"'"'\r'"'"' "$nq/ezquake/configs/readme.cfg"'
ok "the game folder: the zoom is bound in the first start's config" grep -q 'bind MOUSE2 "+zoom"' "$nq/ezquake/configs/preset.cfg"
ok "none of git, python3, perl and shasum was called" test ! -e "$box/tools called"
rm -rf "$r"
url="file://${fix// /%20}/files" fetch use free >/dev/null
ok "a file:// URL works as a folder does" eval '[[ -f "$nq/id1/pak0.pak" ]]'
rm -rf "$r"
url="https://127.0.0.1:9/nothing" fetch use free >/dev/null; code=$?
ok "a server that is not there: use free fails, no game folder" eval '(( code != 0 )) && [[ ! -e "$nq" ]]'
# the script ended in the middle of a fetch (the window's Cancel): the fetch ends with it
mkdir -p "$box/slow"; print -r -- '#!/bin/sh'$'\n''echo $$ >"'"$box"'/slow/pid"; sleep 60' >"$box/slow/curl"; chmod +x "$box/slow/curl"
rm -rf "$r"
env -u Q1_DIR -u QOM_GAME_DIR -u QOM_SHARED PATH="$box/slow:$PATH" QOM_ROOT="$r" Q1_NQUAKE_URL="$fix/files" Q1_NQUAKE_LIST="$fix/list" "$here/q1.zsh" use free >/dev/null 2>&1 &
script=$!
for i in {1..50}; do [[ -s "$box/slow/pid" ]] && break; sleep 0.1; done
out=$(fetch source)
ok "while it fetches: busy, and the amounts" eval 'line "$out" "busy=use-free" && line "$out" "free=downloading" && has "$out" "free_total=223"'
kill -TERM $script; sleep 0.6
ok "the script ended alone: it is gone" eval '! kill -0 $script 2>/dev/null'
ok "the script ended alone: its fetch went with it" eval '! kill -0 $(<"$box/slow/pid") 2>/dev/null'
ok "the script ended alone: no game folder, no choice, nothing busy" eval '[[ ! -e "$nq" && ! -e "$r/support/games/quake/source" ]] && line "$(fetch source)" "busy="'
ok "after it: use free completes" eval 'fetch use free >/dev/null && line "$(fetch source)" "ready=1"'

# --- the first-start window in the bundle ---------------------------------------------------------------
# A bundle as build makes it for an app (the real launcher, the conf with the window, the script
# set and first-start.conf put in by the script), with a stand-in for the window's program: it
# asks the bundle's own script as the real window does and, told to, chooses the free files and
# hands over (the exec into the launcher that glmt/host/applauncher_handover.h does).
wb="$box/Quake.app"; fs="$box/firststart build"
mkdir -p "$wb/Contents/MacOS" "$wb/Contents/Resources" "$fs/Resources/Fonts" "$fs/Resources/Art"
cp "$app/Contents/MacOS/quake" "$app/Contents/MacOS/ezQuake" "$wb/Contents/MacOS/"
: >"$fs/Resources/Fonts/face.ttf"; : >"$fs/Resources/Art/q1-steam-logo.png"; : >"$fs/Resources/Art/q2-steam-logo.png"
print -r -- '#!/bin/sh
script="$APPLAUNCHER_FOLDER/../Resources/scripts/q1.zsh"
echo "WINDOW HOME=$HOME"
for a in "$@"; do echo "WINDOW arg=$a"; done
"$script" source | sed "s/^/WINDOW source: /"
[ -n "$STANDIN_PLAY" ] || exit 0
"$script" use free >/dev/null 2>&1 || { echo "WINDOW use failed"; exit 1; }
APPLAUNCHER_PLAY=1 exec "$APPLAUNCHER_EXECUTABLE" "$@"' >"$fs/FirstStart"
chmod +x "$fs/FirstStart"
Q1_FIRSTSTART="$fs" "$here/q1.zsh" bundle-window "$wb" >/dev/null 2>&1
Q1_BUNDLE=shared "$here/q1.zsh" bundle-conf window >"$wb/Contents/Resources/launcher.conf"
res="$wb/Contents/Resources"
ok "the window's files: the program, the typeface, Quake's picture and not Quake II's" eval '[[ -x "$wb/Contents/MacOS/FirstStart" && -f "$res/Fonts/face.ttf" && -f "$res/Art/q1-steam-logo.png" && ! -e "$res/Art/q2-steam-logo.png" ]]'
ok "the window's files: the script, what it sources and its list" eval '[[ -x "$res/scripts/q1.zsh" && -f "$res/scripts/platform.zsh" && -f "$res/scripts/common.zsh" ]] && cmp -s "$res/scripts/q1-nquake.list" "$here/q1-nquake.list"'
ok "the window's files: first-start.conf names the game and the script" eval '[[ "$(<"$res/first-start.conf")" == $'"'"'game=quake\nscript=scripts/q1.zsh'"'"' ]]'
ok "the conf with the window: no path of this machine or checkout" eval '! grep -qF -e "$box" -e "${here:h}" -e "$HOME" "$res/launcher.conf"'
ok "a bundle without a built window: bundle-window refuses" eval '! Q1_FIRSTSTART=0 "$here/q1.zsh" bundle-window "$box/none.app" >/dev/null 2>&1 && [[ ! -e "$box/none.app" ]]'
u="$box/second user"; mkdir -p "$u"
sup="$u/Library/Application Support/Quakes on Mac" wlogs="$u/Library/Logs/Quakes on Mac"
# open <env pairs...> [-- arguments]: the bundle as a double click starts it (the fetch named as a folder)
wopen() {
  local e=() a=() before=0
  while (( $# )) && [[ "$1" != -- ]]; do e+=("$1"); shift; done
  (( $# )) && shift; a=("$@")
  [[ ! -f "$wlogs/q1.log" ]] || before=$(grep -c "" "$wlogs/q1.log")
  env -i PATH="$PATH" HOME="$u" APPLAUNCHER_NO_ALERT=1 Q1_NQUAKE_URL="$fix/files" Q1_NQUAKE_LIST="$fix/list" $e "$wb/Contents/MacOS/quake" $a >/dev/null 2>&1
  tail -n +$((before + 1)) "$wlogs/q1.log" 2>/dev/null   # (what this start added to the log)
}
out=$(wopen)
ok "no data yet: the window comes, not the game and not an alert" eval 'has "$out" "WINDOW HOME=" && ! has "$out" "arg=-basedir"'
ok "the window keeps the user's home (the game's own home is for the game)" line "$out" "WINDOW HOME=$u"
ok "the window's script answers from inside the bundle: nothing chosen, nothing fetched" eval 'line "$out" "WINDOW source: ready=0" && line "$out" "WINDOW source: source=" && line "$out" "WINDOW source: free=absent"'
ok "the window's script looks for Steam's copy in the shared folder" line "$out" "WINDOW source: steam=no-engine"
out=$(wopen STANDIN_PLAY=1 -- +connect example.org)
ok "play in the window: the free files, then the game in the same start" eval 'has "$out" "WINDOW HOME=" && line "$out" "arg=$sup/games/quake/nquake"'
ok "play in the window: the game's home, and the window's arguments passed on" eval 'line "$out" "HOME=$sup/games/quake/home" && line "$out" "arg=+connect" && line "$out" "arg=example.org"'
ok "the script wrote under the user's own folders: the game folder and the choice" eval '[[ -f "$sup/games/quake/nquake/id1/pak0.pak" && "$(<"$sup/games/quake/source")" == free ]]'
ok "the script wrote under the user's own folders: the download in the caches" test -f "$u/Library/Caches/Quakes on Mac/downloads/nquake-files/qsw106/ID1/PAK0.PAK"
ok "nothing of the script's went under the game's home" eval '[[ -z "$(find "$sup/games/quake/home" -mindepth 1 2>/dev/null)" ]]'
ok "one start, the launcher twice: once as the window, once as the game" eval '[[ $(print -r -- "$out" | grep -c "^=== ") == 2 ]]'
handed=$(print -r -- "$out" | grep -v -e '^WINDOW' -e '^===')
out=$(wopen -- +connect example.org)
ok "opened again: the game at once, no window" eval '! has "$out" "WINDOW" && line "$out" "arg=$sup/games/quake/nquake"'
ok "the game after the window got what a start without the window gets" eval '[[ "$handed" == "$(print -r -- "$out" | grep -v "^===")" ]]'
out=$(wopen APPLAUNCHER_WINDOW=1)
ok "the window asked for (what Option does): it comes, and says what is in use" eval 'line "$out" "WINDOW source: ready=1" && line "$out" "WINDOW source: source=free" && ! has "$out" "arg=-basedir"'
mv "$sup/games/quake/source" "$sup/games/quake/source.away"
ok "the choice gone: the window" has "$(wopen)" "WINDOW HOME="
mv "$sup/games/quake/source.away" "$sup/games/quake/source"; mv "$sup/games/quake/nquake" "$sup/games/quake/nquake.away"
out=$(wopen)
ok "the game folder gone: the window, which says so" eval 'has "$out" "WINDOW HOME=" && line "$out" "WINDOW source: ready=0"'
mv "$sup/games/quake/nquake.away" "$sup/games/quake/nquake"
other="$box/handed game dir"; mkdir -p "$other"
out=$(wopen "QOM_GAME_DIR=$other" "QOM_LOGS=$wlogs")
ok "a folder handed over that has nothing: the gate follows it, the window comes" eval 'line "$out" "WINDOW HOME=$u" && line "$out" "WINDOW source: data="'

# --- the shared backend in an app's bundle (for the window's "Get It from Steam") ----------------------
# (a stand-in for the engine's components that holds what scripts/platform.zsh asks of a set)
set="$box/staged components"; mkdir -p "$set"
print -r -- "x libglmt.dylib; fullscreen space; quakelive_steam.exe,quake4.exe; WINE_GLMT_RAW_MOUSE" >"$set/winemac.so"
print -r -- "x WINE_GLMT_BATCH quakelive_steam.exe,quake4.exe WINE_GLMT_BATCH_IDTECH4" >"$set/opengl32.so"
print -r -- "x WINE_COREAUDIO_NO_CAPTURE" >"$set/winecoreaudio.so"
for f in win32u.so libglmt.dylib opengl32.dll; do print -r -- "x $f" >"$set/$f"; done
print -r -- 1 >"$set/SERIAL"; print -r -- "commit test" >"$set/STAMP"
ab="$box/With Backend.app"; ares="$ab/Contents/Resources"
Q1_BUNDLE=shared Q1_COMPONENTS="$set" Q1_FIRSTSTART="$fs" "$here/q1.zsh" bundle-window "$ab" >/dev/null 2>&1
ok "an app's bundle with a staged set: the backend, this game's file alone, the set" eval '[[ -x "$ares/scripts/qom.zsh" && -f "$ares/scripts/games/quake.zsh" && $(ls "$ares/scripts/games" | wc -l | tr -d " ") == 1 ]] && cmp -s "$ares/scripts/components/winemac.so" "$set/winemac.so" && [[ $(ls "$ares/scripts/components" | wc -l | tr -d " ") == 8 ]]'
ok "an app's bundle with a staged set: first-start.conf names the backend" eval '[[ "$(<"$ares/first-start.conf")" == $'"'"'game=quake\nscript=scripts/q1.zsh\nbackend=scripts/qom.zsh'"'"' ]]'
bq() { env -u Q1_DIR -u QOM_GAME_DIR -u QOM_SHARED QOM_ROOT="$box/backend root" Q1_NQUAKE_URL="$fix/files" Q1_NQUAKE_LIST="$fix/list" "$ares/scripts/qom.zsh" "$@" 2>&1; }
out=$(bq status)
ok "the bundle's backend runs from inside it: Quake is its one game, the set is whole" eval 'line "$out" "games=quake" && ! line "$out" "components=missing"'
ok "the bundle's backend finds the bundle's game script: the free files through it" eval 'has "$(bq import quake free)" "@done free" && line "$(bq status quake)" "game=free"'
nb="$box/No Set.app"
out=$(Q1_BUNDLE=shared Q1_COMPONENTS="$box/nothing staged" Q1_FIRSTSTART="$fs" "$here/q1.zsh" bundle-window "$nb" 2>&1)
ok "an app's bundle without a staged set: the window without a backend, and the build says so" eval 'has "$out" "no backend in this bundle" && [[ -x "$nb/Contents/MacOS/FirstStart" && ! -e "$nb/Contents/Resources/scripts/qom.zsh" ]] && ! grep -q backend "$nb/Contents/Resources/first-start.conf"'
cb="$box/Checkout.app"
Q1_COMPONENTS="$set" Q1_FIRSTSTART="$fs" "$here/q1.zsh" bundle-window "$cb" >/dev/null 2>&1
ok "a checkout's bundle: no backend, also with a staged set" eval '[[ -x "$cb/Contents/MacOS/FirstStart" && ! -e "$cb/Contents/Resources/scripts/qom.zsh" ]] && ! grep -q backend "$cb/Contents/Resources/first-start.conf"'

print -r -- "$checks checks, $failures failures"
rm -rf "$box"
(( failures == 0 ))
