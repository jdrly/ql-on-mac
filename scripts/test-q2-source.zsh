#!/bin/zsh
# Runs the data commands of scripts/q2.zsh (source, use, home) and its bundle's launcher in a sandbox, on
# any machine: a made-up Steam install, made-up folders in the layouts a chosen folder may have, a
# made-up archive that stands in for the demo's download. Nothing of a real install is touched,
# nothing is downloaded and no Wine starts.
#
#   scripts/test-q2-source.zsh [folder]      default: a fresh folder under ${TMPDIR:-/tmp}
#
# Not covered: Steam itself (its manifest is written by hand here; getting the game from Steam is
# the apps' backend's, scripts/qom.zsh steam-copy, with scripts/test-platform.zsh), the real
# demo's archive, the clone a copy becomes on APFS, and the real game behind the launcher (a
# stand-in that says what it was started with).
set -uo pipefail
repo="${0:A:h:h}"
box="${1:-${TMPDIR:-/tmp}/q2-source-test.$$}"
[[ "$box" == /* ]] || box="$PWD/$box"
rm -rf "$box"; mkdir -p "$box"
box="${box:A}"   # (the script reports folders with their links resolved: /tmp is one on a Mac)

export QL_WORK="$box/work"
# Every bundle this test makes is the test's own, by identifier and by name, and has no window and
# no backend unless a check names its stand-ins: nothing an earlier build left in this tree is
# taken, and nothing a program of these bundles writes on a Mac lands under the played bundle's
# identifier. (2026-11-24: a real first-start window, left built in a scratch clone, was taken by
# default and opened on the display, and wrote its position under the real identifier.)
export Q2_BUNDLE_ID=cz.jandrly.quakeonmac.q2pro.test Q2_BUNDLE_NAME="Q2PRO test" Q2_FIRSTSTART=0 Q2_COMPONENTS=0
q2="$QL_WORK/q2"; store="$q2/data"
steam="$QL_WORK/bottle/drive_c/Program Files (x86)/Steam"
game="$steam/steamapps/common/Quake 2"
manifest="$steam/steamapps/appmanifest_2320.acf"
q() { "$repo/scripts/q2.zsh" "$@" 2>&1; }
# value <key>: that line of "source"
value() { q source | sed -n "s/^$1=//p"; }

pass=0 failed=0
ok() { # <what> <command...>
  local what=$1; shift
  if "$@" >/dev/null 2>&1; then pass=$((pass + 1)); else failed=$((failed + 1)); print -r -- "FAIL: $what"; fi
}
is() { # <what> <got> <wanted>
  if [[ "$2" == "$3" ]]; then pass=$((pass + 1)); else failed=$((failed + 1)); print -r -- "FAIL: $1: got '$2', wanted '$3'"; fi
}
# a file of exactly that size (the kinds are told by pak0.pak's size)
sized() { mkdir -p "${1:h}"; : >"$1"; truncate -s "$2" "$1" 2>/dev/null || dd if=/dev/zero of="$1" bs=1 count=0 seek="$2" 2>/dev/null; }
FULL=183997730 DEMO=49951322

# --- nothing at all ---------------------------------------------------------------------------------
out=$(q source)
is "source prints key=value lines only" "$(print -r -- "$out" | grep -c -v '^[a-z_]*=')" 0
is "nothing: ready" "$(value ready)" 0
is "nothing: source" "$(value source)" ""
is "nothing: data" "$(value data)" ""
is "nothing: steam" "$(value steam)" no-engine
is "nothing: folder_state" "$(value folder_state)" none
is "nothing: free" "$(value free)" absent
is "nothing: busy" "$(value busy)" ""
ok "nothing: steam_total is a number" test "$(value steam_total)" -gt 1000000000
ok "nothing: use steam refuses" test "$(q use steam; print $?)" != 0
is "nothing: still no choice" "$(value source)" ""
ok "a wrong word is refused" eval '! q use something'

# --- Steam's ladder, by the files each step leaves ---------------------------------------------------
mkdir -p "$QL_WORK/engine/bin"; : >"$QL_WORK/engine/bin/wine"; chmod +x "$QL_WORK/engine/bin/wine"
sha=$(zsh -c "source '$repo/scripts/common.zsh'; print -r -- \$ENGINE_SHA256")
print -r -- "$sha" >"$QL_WORK/engine/.ql-engine"
# an engine without glmt in it: Steam is not started on that
is "engine without glmt: steam" "$(value steam)" no-glmt
unix="$QL_WORK/engine/lib/wine/aarch64-unix"; mkdir -p "$unix"
print -r -- "the library" >"$unix/libglmt.dylib"; print -r -- "a driver that loads libglmt.dylib" >"$unix/winemac.so"
is "engine with glmt: steam" "$(value steam)" no-bottle
mkdir -p "$QL_WORK/bottle"; : >"$QL_WORK/bottle/system.reg"
is "bottle: steam" "$(value steam)" no-steam
mkdir -p "$steam/steamapps"; : >"$steam/steam.exe"
is "Steam: steam" "$(value steam)" absent
printf '"AppState"\n{\n\t"appid"\t\t"2320"\n\t"StateFlags"\t\t"1026"\n\t"BytesToDownload"\t\t"3982382816"\n\t"BytesDownloaded"\t\t"1000000"\n}\n' >"$manifest"
is "downloading: steam" "$(value steam)" installing
is "downloading: steam_bytes" "$(value steam_bytes)" 1000000
is "downloading: steam_total" "$(value steam_total)" 3982382816
# glmt gone from the engine while Steam downloads: the next step is glmt again
mv "$unix/libglmt.dylib" "$unix/libglmt.dylib.away"
is "glmt gone: steam" "$(value steam)" no-glmt
mv "$unix/libglmt.dylib.away" "$unix/libglmt.dylib"
ok "downloading: use steam refuses" eval '! q use steam'
# the files are there while Steam still says it is not done
sized "$game/baseq2/pak0.pak" $FULL; sized "$game/baseq2/pak1.pak" 1000; sized "$game/rogue/pak0.pak" 2000
: >"$game/quake2.exe"; mkdir -p "$game/rerelease"; sized "$game/rerelease/big.kpf" 5000
is "files without Steam's word: steam" "$(value steam)" installing
printf '"AppState"\n{\n\t"appid"\t\t"2320"\n\t"StateFlags"\t\t"4"\n\t"BytesToDownload"\t\t"3982382816"\n\t"BytesDownloaded"\t\t"3982382816"\n}\n' >"$manifest"
is "installed: steam" "$(value steam)" found
is "installed: steam_dir" "$(value steam_dir)" "$game"
is "installed, nothing chosen: ready" "$(value ready)" 0
is "installed, nothing chosen: data is what play would take" "$(value data)" "$game"

# --- use steam: the original's files copied out of the bottle ----------------------------------------
before=$(cd "$game" && find . -type f | sort | xargs ls -l | cksum)
ok "use steam" q use steam
is "steam: source" "$(value source)" steam
is "steam: ready" "$(value ready)" 1
is "steam: data is the copy" "$(value data)" "$store/steam"
is "steam: data_kind" "$(value data_kind)" full
is "steam: extras" "$(value extras)" rogue
is "steam: steam_copied" "$(value steam_copied)" 1
ok "steam: the link is a link to the copy" eval '[[ -L "$store/current" && "$(readlink "$store/current")" == "$store/steam" ]]'
ok "steam: the gate's file is there through the link" test -f "$store/current/baseq2/pak0.pak"
ok "steam: the original's game files were copied" eval '[[ -f "$store/steam/baseq2/pak0.pak" && -f "$store/steam/baseq2/pak1.pak" && -f "$store/steam/rogue/pak0.pak" ]]'
is "steam: the copy's pak0.pak is whole" "$(wc -c <"$store/steam/baseq2/pak0.pak" | tr -d ' ')" $FULL
ok "steam: not the remaster, and no program" eval '[[ ! -e "$store/steam/rerelease" && -z "$(find "$store/steam" -name "*.kpf" -o -name "*.exe")" ]]'
ok "steam: it is not a folder's copy" eval '[[ ! -e "$store/imported" ]]'
is "steam: Steam's folder is as it was" "$(cd "$game" && find . -type f | sort | xargs ls -l | cksum)" "$before"
ok "use steam again" q use steam
# the bottle's copy goes (Steam removed, the bottle moved): the game has its own
mv "$game" "$game.away"
is "Steam's own gone: still ready" "$(value ready)" 1
is "Steam's own gone: data" "$(value data)" "$store/steam"
is "Steam's own gone: Steam's row still has the game" "$(value steam)" found
is "Steam's own gone: where it is" "$(value steam_dir)" "$store/steam"
ok "Steam's own gone: use steam takes the copy made before" q use steam
ok "Steam's own gone: the copy is untouched" test -f "$store/steam/baseq2/pak1.pak"
mv "$game.away" "$game"
is "Steam's own back: where it is" "$(value steam_dir)" "$game"

# --- check folder: the verdict, and nothing written -------------------------------------------------
snap() { find "$store" 2>/dev/null | sort | cksum; cksum <"$store/source.conf" 2>/dev/null; }
was=$(snap)
is "check folder: no game there" "$(q check folder "$box" | tr '\n' '|')" "folder=$box|folder_state=missing|folder_message=No pak0.pak in that folder.|"
is "check folder: a folder that is not there" "$(q check folder "$box/nowhere" | sed -n 's/^folder_state=//p')" missing
sized "$box/a demo/BaseQ2/Pak0.pak" $DEMO
is "check folder: the demo's, whatever the names' case" "$(q check folder "$box/a demo" | tr '\n' '|')" "folder=$box/a demo|folder_state=ok|folder_message=pak0.pak found: the demo's.|"
is "check folder: Steam's own folder" "$(q check folder "$game" | tr '\n' '|')" "folder=$game|folder_state=ok|folder_message=pak0.pak found.|"
is "check folder: the copy of Steam's is no folder to choose" "$(q check folder "$store/steam" | sed -n 's/^folder_message=//p')" "That folder is the copy already made."
ok "check folder: exit 0 for a verdict either way" eval 'q check folder "$box" >/dev/null && q check folder "$game" >/dev/null'
ok "check wants folder and a path" eval '! q check folder && ! q check && ! q check steam'
is "check folder wrote nothing" "$(snap)" "$was"
is "check folder: the row of source is not about it" "$(value folder)$(value folder_state)" "none"

# --- a chosen folder --------------------------------------------------------------------------------
ok "a folder without the game is refused" eval '! q use folder "$box"'
is "refused: the message" "$(value folder_message)" "No pak0.pak in that folder."
is "refused: folder_state" "$(value folder_state)" missing
is "refused: the row's folder" "$(value folder)" "$box"
is "refused: nothing imported" "$(value imported_from)" ""
is "refused: the choice stays" "$(value source)" steam
is "refused: still ready" "$(value ready)" 1
ok "a folder that is not there is refused" eval '! q use folder "$box/nowhere"'

# a CD's layout, upper case, with a name that has a space; a mission pack and things not to take
cd_="$box/QUAKE 2 CD"
sized "$cd_/Install/Data/BASEQ2/PAK0.PAK" $FULL
print -r -- "second" >"$cd_/Install/Data/BASEQ2/PAK1.PAK"
print -r -- "maps" >"$cd_/Install/Data/BASEQ2/MAPS.LST"
mkdir -p "$cd_/Install/Data/BASEQ2/PLAYERS/Male"; print -r -- "skin" >"$cd_/Install/Data/BASEQ2/PLAYERS/Male/GRUNT.PCX"
mkdir -p "$cd_/Install/Data/BASEQ2/VIDEO"; sized "$cd_/Install/Data/BASEQ2/VIDEO/NTRO.CIN" 3000
print -r -- "a dll" >"$cd_/Install/Data/BASEQ2/GAMEX86.DLL"
mkdir -p "$cd_/Install/Data/XATRIX"; print -r -- "xatrix" >"$cd_/Install/Data/XATRIX/PAK0.PAK"
print -r -- "an exe" >"$cd_/Install/Data/QUAKE2.EXE"
before=$(cd "$cd_" && find . -type f | sort | xargs ls -l | cksum)
ok "use folder: a CD's layout" q use folder "$cd_"
is "folder: source" "$(value source)" folder
is "folder: ready" "$(value ready)" 1
is "folder: data" "$(value data)" "$store/imported"
is "folder: data_kind" "$(value data_kind)" full
is "folder: the folder chosen" "$(value folder)" "$cd_"
is "folder: imported_from" "$(value imported_from)" "$cd_"
is "folder: folder_state" "$(value folder_state)" ok
is "folder: the message" "$(value folder_message)" "pak0.pak found."
is "folder: extras" "$(value extras)" xatrix
ok "folder: lower-case names" eval '[[ -f "$store/imported/baseq2/pak0.pak" && -f "$store/imported/baseq2/pak1.pak" && -f "$store/imported/baseq2/maps.lst" ]]'
ok "folder: the players folder came along" test -f "$store/imported/baseq2/players/male/grunt.pcx"
ok "folder: the mission pack's pak came along" test -f "$store/imported/xatrix/pak0.pak"
ok "folder: no video, no dll, no exe" eval '[[ -z "$(find "$store/imported" -iname "*.cin" -o -iname "*.dll" -o -iname "*.exe")" ]]'
is "folder: pak0.pak has its size" "$(wc -c <"$store/imported/baseq2/pak0.pak" | tr -d ' ')" $FULL
is "folder: the chosen folder is as it was" "$(cd "$cd_" && find . -type f | sort | xargs ls -l | cksum)" "$before"
ok "folder: the link points at the copy" eval '[[ "$(readlink "$store/current")" == "$store/imported" ]]'
ok "folder: no leftovers" eval '[[ ! -e "$store/imported.new" && ! -e "$store/busy" && ! -e "$store/current.new" ]]'
is "folder: import_bytes at rest" "$(value import_bytes)" 0

# baseq2 itself, and the folder that holds baseq2; a copy replaces the copy before
plain="$box/gog/Quake II"
sized "$plain/baseq2/pak0.pak" $DEMO
ok "use folder: baseq2 itself" q use folder "$plain/baseq2"
is "baseq2 itself: data_kind" "$(value data_kind)" free
is "baseq2 itself: the message says whose pak it is" "$(value folder_message)" "pak0.pak found: the demo's."
ok "the copy before is gone" eval '[[ ! -e "$store/imported/xatrix" && ! -e "$store/imported/baseq2/pak1.pak" ]]'
sized "$plain/baseq2/pak0.pak" 12345
ok "use folder: the folder that holds baseq2" q use folder "$plain"
is "another pak0.pak: data_kind" "$(value data_kind)" unknown
ok "the imported copy itself is refused" eval '! q use folder "$store/imported"'
is "the copy itself: the choice stays" "$(value source)" folder
ok "the copy itself: the copy is still there" test -f "$store/imported/baseq2/pak0.pak"
is "the copy itself: the row is about the attempt" "$(value folder)" "$store/imported"
is "the copy itself: folder_state" "$(value folder_state)" missing
is "the copy itself: the message" "$(value folder_message)" "That folder is the copy already made."
is "the copy itself: the copy in use is the folder before" "$(value imported_from)" "$plain"
# a folder without the game, chosen while a good copy is in use: the row says so, the game goes on
ok "a bad folder after a good one is refused" eval '! q use folder "$box/zip-not-there"'
ok "a folder without the game after a good one is refused" eval '! q use folder "$QL_WORK"'
is "bad after good: the row's folder is the attempt" "$(value folder)" "$QL_WORK"
is "bad after good: folder_state" "$(value folder_state)" missing
is "bad after good: the message" "$(value folder_message)" "No pak0.pak in that folder."
is "bad after good: imported_from" "$(value imported_from)" "$plain"
is "bad after good: still chosen" "$(value source)" folder
is "bad after good: still ready" "$(value ready)" 1
ok "the good folder again clears it" q use folder "$plain"
is "good again: folder" "$(value folder)" "$plain"
is "good again: folder_state" "$(value folder_state)" ok
is "good again: the message" "$(value folder_message)" "pak0.pak found."
ok "a bad folder once more" eval '! q use folder "$QL_WORK"'
ok "another source chosen" q use steam
is "after another choice: the folder's row is the copy's again" "$(value folder_state)" ok
is "after another choice: its folder" "$(value folder)" "$plain"
ok "back to the folder for what follows" q use folder "$plain"

# a copy that is under way: what "source" says meanwhile
print -r -- "use-folder $$" >"$store/busy"; mkdir -p "$store/imported.new/baseq2"; sized "$store/imported.new/baseq2/pak0.pak" 4000
is "under way: busy" "$(value busy)" use-folder
is "under way: folder_state" "$(value folder_state)" importing
is "under way: import_bytes" "$(value import_bytes)" 4000
ok "under way: another use waits" eval '! q use steam'
print -r -- "use-folder 999999" >"$store/busy"
is "a step whose process is gone is none" "$(value busy)" ""
rm -rf "$store/busy" "$store/imported.new"

# --- the free version ---------------------------------------------------------------------------------
mkdir -p "$box/zip/Install/Data/baseq2/players/male" "$box/zip/Install/Data/DOCS"
sized "$box/zip/Install/Data/baseq2/pak0.pak" $DEMO
print -r -- "skin" >"$box/zip/Install/Data/baseq2/players/male/grunt.pcx"
print -r -- "the licence" >"$box/zip/Install/Data/DOCS/license.txt"
print -r -- "not wanted" >"$box/zip/Install/Data/quake2.exe"
( cd "$box/zip" && zip -q -r "$box/demo.zip" Install )
export Q2_TEST_DEMO="$box/demo.zip"
is "free: its size is the stand-in's" "$(value free_total)" "$(wc -c <"$box/demo.zip" | tr -d ' ')"
is "free: absent" "$(value free)" absent
ok "use free" q use free
is "free: source" "$(value source)" free
is "free: ready" "$(value ready)" 1
is "free: state" "$(value free)" ready
is "free: data" "$(value data)" "$q2/demo"
is "free: data_kind" "$(value data_kind)" free
ok "free: the licence is kept beside it" test -f "$q2/demo/license.txt"
ok "free: only the game's data" eval '[[ -z "$(find "$q2/demo" -name "*.exe")" ]]'
ok "free: the link" eval '[[ "$(readlink "$store/current")" == "$q2/demo" ]]'
ok "free: the folder's copy is kept" test -f "$store/imported/baseq2/pak0.pak"
rm -rf "$QL_WORK/downloads"
ok "use free again" q use free
ok "use free again downloads nothing" eval '[[ ! -e "$QL_WORK/downloads" ]]'

# an archive that does not unpack to the game's data, and a download that fails
rm -rf "$q2/demo" "$QL_WORK/downloads"
ok "back to the folder" q use folder "$plain"
print -r -- "x" >"$box/other.zip"
ok "an archive without the data is refused" eval '! Q2_TEST_DEMO="$box/other.zip" q use free'
is "no data in it: the choice stays" "$(value source)" folder
is "no data in it: state" "$(value free)" failed
is "no data in it: the message" "$(value free_message)" "The demo's archive does not unpack."
ok "no data in it: no demo folder" eval '[[ ! -e "$q2/demo" && ! -e "$q2/demo.new" ]]'
rm -rf "$QL_WORK/downloads"
export Q2_TEST_DEMO="$box/not-there.zip"
ok "a download that fails" eval '! q use free'
is "failed: state" "$(value free)" failed
is "failed: the message" "$(value free_message)" "The download stopped. Check the network connection."
is "failed: the choice stays" "$(value source)" folder
is "failed: still ready, on the folder" "$(value ready)" 1
ok "failed: no part of a download is left" eval '[[ -z "$(ls "$QL_WORK/downloads" 2>/dev/null)" ]]'
ok "failed: no step is left running" eval '[[ ! -e "$store/busy" ]]'
# and a try after it that works clears the message
export Q2_TEST_DEMO="$box/demo.zip"
ok "a try again that works" q use free
is "after it: state" "$(value free)" ready
is "after it: no message" "$(value free_message)" ""
unset Q2_TEST_DEMO

# --- the bundle's launcher: the folders it is handed, and a double click's ------------------------------
# The bundle's launcher and its launcher.conf as a build writes them, with a stand-in for the game
# that says what it was started with. APPLAUNCHER_NO_ALERT: the launcher's alerts stay on stderr.
if whence -p cc >/dev/null; then
  export APPLAUNCHER_NO_ALERT=1
  ok "the bundle's launcher and conf" q bundle-conf
  ok "the test's bundle is its own: identifier, name, no window" eval 'grep -q "<string>cz.jandrly.quakeonmac.q2pro.test</string>" "$q2/Q2PRO.app/Contents/Info.plist" && grep -q "<string>Q2PRO test</string>" "$q2/Q2PRO.app/Contents/Info.plist" && [[ ! -e "$q2/Q2PRO.app/Contents/MacOS/FirstStart" ]]'
  ok "a built window left in the tree is not taken unless it is named" eval 'env -u Q2_FIRSTSTART -u Q2_COMPONENTS Q2_APP="$box/unnamed/Q2PRO.app" "$repo/scripts/q2.zsh" bundle-conf >/dev/null 2>&1; [[ -f "$box/unnamed/Q2PRO.app/Contents/Resources/launcher.conf" && ! -e "$box/unnamed/Q2PRO.app/Contents/MacOS/FirstStart" ]] && ! grep -q "^window " "$box/unnamed/Q2PRO.app/Contents/Resources/launcher.conf"'
  app="$q2/Q2PRO.app/Contents"
  conf="$app/Resources/launcher.conf"
  cat >"$box/q2pro.stand-in" <<'GAME'
#!/bin/sh
prev=
for a in "$@"; do
  case "$prev" in basedir|homedir|libdir) echo "$prev=$a" ;; esac
  prev=$a
done
echo "glmt_log=$GLMT_LOG"
echo "env_home=$Q2_HOME"
GAME
  stand_in() { cp "$box/q2pro.stand-in" "$1/MacOS/q2pro"; chmod +x "$1/MacOS/q2pro"; }
  stand_in "$app"
  # started <log> <key>: that line of the stand-in's last start
  started() { sed -n "s/^$2=//p" "$1" | tail -1; }
  based() { "$app/MacOS/launch" >/dev/null 2>&1; started "$QL_WORK/logs/q2pro.log" basedir; }
  rm -rf "$q2/home"
  ok "use free" q use free
  ok "use: what a start needs is in the game's home from then on" grep -q '^set sensitivity 2.00$' "$q2/home/baseq2/quakeonmac.cfg"
  is "a double click: the game on the free version" "$(based)" "$store/current"
  ok "through the link that is the demo" eval '[[ "$(readlink "$store/current")" == "$q2/demo" ]]'
  is "a double click: the checkout's home" "$(started "$QL_WORK/logs/q2pro.log" homedir)" "$q2/home"
  is "a double click: the game's library beside the binary" "$(started "$QL_WORK/logs/q2pro.log" libdir)" "$app/MacOS"
  is "a double click: glmt's log beside the game's" "$(started "$QL_WORK/logs/q2pro.log" glmt_log)" "$QL_WORK/logs/q2-glmt.log"
  ok "use steam" q use steam
  is "after use steam the same start is on the copy of Steam's" "$(based; readlink "$store/current")" "$store/current"$'\n'"$store/steam"
  ok "use none" q use none
  is "with nothing chosen: the first there is" "$(based)" "$store/steam"
  ok "use folder" q use folder "$plain"

  # handed over, as the apps' backend does it: folders with a space in their names
  h="$box/handed over"; mkdir -p "$h/data/baseq2" "$h/logs"; : >"$h/data/baseq2/pak0.pak"
  Q2_DATA="$h/data" Q2_HOME="$h/home dir" QOM_LOGS="$h/logs" "$app/MacOS/launch" +map base1 >/dev/null 2>&1
  is "handed over: the data" "$(started "$h/logs/q2pro.log" basedir)" "$h/data"
  is "handed over: the home, whole" "$(started "$h/logs/q2pro.log" homedir)" "$h/home dir"
  is "handed over: the game has the variable too" "$(started "$h/logs/q2pro.log" env_home)" "$h/home dir"
  is "handed over: glmt's log goes with the logs" "$(started "$h/logs/q2pro.log" glmt_log)" "$h/logs/q2-glmt.log"
  ok "handed over: the caller's own arguments come last" eval '[[ "$(grep "^=== " "$h/logs/q2pro.log" | tail -1)" == *" +exec quakeonmac.cfg +map base1" ]]'
  # a handed-over folder without the game falls through to the bundle's own list
  Q2_DATA="$h/nothing" QOM_LOGS="$h/logs" "$app/MacOS/launch" >/dev/null 2>&1
  is "handed over, no data there: the chosen source" "$(started "$h/logs/q2pro.log" basedir)" "$store/current"

  # play hands the same three over (the stand-in for macOS's open says what it was given)
  printf '#!/bin/sh\nprintf "%%s\\n" "$@" >"%s"\n' "$box/open.args" >"$box/open"; chmod +x "$box/open"
  : >"$app/MacOS/libglmt.dylib"; mkdir -p "$app/MacOS/baseq2"; : >"$app/MacOS/baseq2/gamearm64.dylib"
  if [[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]]; then
    ok "play, with a stand-in for open" eval 'Q2_TEST_OPEN="$box/open" q play +map base1'
    args=$(<"$box/open.args")
    # (the folder of the chosen source itself: here the copy "use folder" made)
    ok "play hands Q2_DATA over" eval '[[ "$args" == *$'"'"'--env\nQ2_DATA='"'"'"$store/imported"* ]]'
    ok "play hands Q2_HOME over" eval '[[ "$args" == *$'"'"'--env\nQ2_HOME='"'"'"$q2/home"* ]]'
    ok "play hands QOM_LOGS over" eval '[[ "$args" == *$'"'"'--env\nQOM_LOGS='"'"'"$QL_WORK/logs"* ]]'
    ok "play no longer says the folders as arguments" eval '[[ "$args" != *basedir* && "$args" != *homedir* ]]'
    ok "play: the picture and the caller's arguments" eval '[[ "$args" == *vid_fullscreen*r_maxfps*$'"'"'+map\nbase1'"'"' ]]'
    # a bundle built before its launcher read the environment (its file names no ${Q2_HOME}):
    # play says the folders as arguments, as it always did
    cp "$conf" "$conf.new"
    print -rl -- "run q2pro" "arg +set" "arg basedir" "arg-folder-with baseq2/pak0.pak|$game|$q2/demo" >"$conf"
    ok "an older bundle: play" eval 'Q2_TEST_OPEN="$box/open" q play +map base1'
    args=$(<"$box/open.args")
    ok "an older bundle: the folders as arguments" eval '[[ "$args" == *$'"'"'basedir\n'"'"'"$store/imported"*$'"'"'homedir\n'"'"'"$q2/home"*$'"'"'+map\nbase1'"'"' ]]'
    ok "an older bundle: nothing handed over that it would not read" eval '[[ "$args" != *Q2_DATA=* && "$args" != *QOM_LOGS=* ]]'
    mv "$conf.new" "$conf"
  else
    print -r -- "(not a Mac: play itself is left out; the launcher's side of it is above)"
  fi
  rm -f "$app/MacOS/libglmt.dylib"; rm -rf "$app/MacOS/baseq2"

  # home: what a start needs in Q2PRO's own folder, for the backend before it opens the bundle
  print -r -- "the menus" >"$app/Resources/q2pro.menu"
  ok "home" eval 'Q2_HOME="$h/prepared" q home'
  ok "home: the mouse as in Quake Live" grep -q '^set sensitivity 2.00$' "$h/prepared/baseq2/quakeonmac.cfg"
  ok "home: the zoom on a held key" grep -q '^bind MOUSE2 +qzoom$' "$h/prepared/baseq2/quakeonmac.cfg"
  ok "home: the 1997 client's menu commands exist, as Q2PRO's menus (F2 to F5 no longer go to the server as chat)" eval 'grep -q -x "alias menu_savegame \"pushmenu savegame\"" "$h/prepared/baseq2/quakeonmac.cfg" && grep -q -x "alias menu_loadgame \"pushmenu loadgame\"" "$h/prepared/baseq2/quakeonmac.cfg" && grep -q -x "alias menu_keys \"pushmenu keys\"" "$h/prepared/baseq2/quakeonmac.cfg" && grep -q -x "alias menu_startserver \"pushmenu startserver\"" "$h/prepared/baseq2/quakeonmac.cfg"'
  ok "home: F10's command does nothing, and no key is bound or unbound for it" eval 'grep -q -x "alias menu_quit \"\"" "$h/prepared/baseq2/quakeonmac.cfg" && ! grep -q -E "^(un)?bind F[0-9]" "$h/prepared/baseq2/quakeonmac.cfg"'
  ok "home: the menus' layout from the bundle" cmp -s "$app/Resources/q2pro.menu" "$h/prepared/baseq2/q2pro.menu"
  ok "home: nothing else is written there" eval '[[ "$(cd "$h/prepared" && find . -type f | sort | tr "\n" " ")" == "./baseq2/q2pro.menu ./baseq2/quakeonmac.cfg " ]]'
  print -r -- "bind x mine" >"$h/prepared/baseq2/config.cfg"
  ok "home again: the player's config is not touched" eval 'Q2_HOME="$h/prepared" q home && [[ "$(<"$h/prepared/baseq2/config.cfg")" == "bind x mine" ]]'
  # the logs' folder as the backend names it
  ok "QOM_LOGS wins over QL_LOGS" eval 'rm -rf "$box/l1" "$box/l2"; QL_LOGS="$box/l1" QOM_LOGS="$box/l2" Q2_HOME="$h/prepared" q home && [[ -d "$box/l2" && ! -d "$box/l1" ]]'

  # a bundle that ships inside an app: nothing of the Mac it was built on in its file
  ship="$box/ship/Q2PRO.app"
  ok "a bundle for an app" eval 'Q2_BUNDLE=shared Q2_APP="$ship" q bundle-conf'
  sconf="$ship/Contents/Resources/launcher.conf"
  ok "its file names no folder of the build" eval '! grep -q -F -e "$box" -e "$repo" "$sconf"'
  ok "its Info.plist names none either" eval '! grep -q -F -e "$box" -e "$repo" "$ship/Contents/Info.plist"'
  ok "its defaults are the shared folder's, under the HOME of whoever starts it" eval 'grep -q -F -x "env Q2_WORK=\${HOME}/Library/Application Support/Quakes on Mac/games/quake2" "$sconf" && grep -q -F -x "env QL_WORK=\${HOME}/Library/Application Support/Quakes on Mac" "$sconf" && grep -q -F -x "env QL_DOWNLOADS=\${HOME}/Library/Caches/Quakes on Mac/downloads" "$sconf" && grep -q -F -x "env QOM_LOGS=\${HOME}/Library/Logs/Quakes on Mac" "$sconf"'
  stand_in "$ship/Contents"
  fake="$box/a home"; lib="$fake/Library/Application Support/Quakes on Mac/games/quake2"
  mkdir -p "$lib/demo/baseq2" "$lib/data"; : >"$lib/demo/baseq2/pak0.pak"; ln -s "$lib/demo" "$lib/data/current"
  slog="$fake/Library/Logs/Quakes on Mac/q2pro.log"
  env -u Q2_DATA -u Q2_HOME -u QOM_LOGS HOME="$fake" "$ship/Contents/MacOS/launch" >/dev/null 2>&1
  is "shipped, a double click: the shared folder's data" "$(started "$slog" basedir)" "$lib/data/current"
  is "shipped, a double click: the shared folder's home" "$(started "$slog" homedir)" "$lib/home"
  is "shipped: the library is where the bundle is" "$(started "$slog" libdir)" "$ship/Contents/MacOS"
  mv "$box/ship" "$box/moved app"
  env -u Q2_DATA -u Q2_HOME -u QOM_LOGS HOME="$fake" "$box/moved app/Q2PRO.app/Contents/MacOS/launch" >/dev/null 2>&1
  is "shipped and moved: the library follows the bundle" "$(started "$slog" libdir)" "$box/moved app/Q2PRO.app/Contents/MacOS"
  Q2_DATA="$h/data" Q2_HOME="$h/home dir" QOM_LOGS="$h/logs" HOME="$fake" "$box/moved app/Q2PRO.app/Contents/MacOS/launch" >/dev/null 2>&1
  is "shipped, handed over: the backend's folders win" "$(started "$h/logs/q2pro.log" basedir; started "$h/logs/q2pro.log" homedir)" "$h/data"$'\n'"$h/home dir"
  rm -rf "$lib/data/current"
  ok "shipped, no data anywhere: no start" eval '! env -u Q2_DATA -u Q2_HOME -u QOM_LOGS HOME="$fake" "$box/moved app/Q2PRO.app/Contents/MacOS/launch"'

  # --- the first-start window in the bundle ---------------------------------------------------------
  # A stand-in for the built window (app/games/firststart/.build): it says what it was started with,
  # runs the bundle's own script as the window does, and on "play" hands back to the launcher.
  ok "a bundle without a built window has no window line" eval '! grep -q "^window " "$sconf" && [[ ! -e "$box/moved app/Q2PRO.app/Contents/Resources/first-start.conf" ]]'
  fs="$box/firststart"; mkdir -p "$fs/Resources/Fonts" "$fs/Resources/Art"
  print x >"$fs/Resources/Fonts/A.ttf"; print x >"$fs/Resources/Art/q2-steam-logo.png"; print x >"$fs/Resources/Art/q2-steam-library-hero.jpg"; print x >"$fs/Resources/Art/q1-steam-logo.png"
  cat >"$fs/FirstStart" <<'WINDOW'
#!/bin/zsh
res="${0:A:h}/../Resources"
script="$res/$(sed -n 's/^script=//p' "$res/first-start.conf")"
{
  print -r -- "window: game=$(sed -n 's/^game=//p' "$res/first-start.conf") launcher=$APPLAUNCHER_EXECUTABLE"
  print -r -- "window: before ready=$("$script" source | sed -n 's/^ready=//p') store=$Q2_STORE"
  "$script" use free >/dev/null 2>&1
  print -r -- "window: after ready=$("$script" source | sed -n 's/^ready=//p') source=$("$script" source | sed -n 's/^source=//p')"
} >>"$WINDOW_SAYS"
APPLAUNCHER_PLAY=1 exec "$APPLAUNCHER_EXECUTABLE" "$@"
WINDOW
  chmod +x "$fs/FirstStart"
  win="$box/with window/Q2PRO.app"; wc_="$win/Contents"
  ok "a bundle for an app, with the window" eval 'Q2_BUNDLE=shared Q2_FIRSTSTART="$fs" Q2_APP="$win" q bundle-conf'
  ok "the window's program, the fonts and Quake II's pictures only" eval '[[ -x "$wc_/MacOS/FirstStart" && -f "$wc_/Resources/Fonts/A.ttf" && -f "$wc_/Resources/Art/q2-steam-logo.png" && -f "$wc_/Resources/Art/q2-steam-library-hero.jpg" && ! -e "$wc_/Resources/Art/q1-steam-logo.png" ]]'
  is "first-start.conf" "$(tr '\n' '|' <"$wc_/Resources/first-start.conf")" "game=quake2|script=scripts/q2.zsh|"
  ok "with the window the bundle asks for macOS 26.5, without it for 26.0" eval 'grep -q "<key>LSMinimumSystemVersion</key><string>26.5</string>" "$wc_/Info.plist" && grep -q "<key>LSMinimumSystemVersion</key><string>26.0</string>" "$box/moved app/Q2PRO.app/Contents/Info.plist"'
  ok "the scripts the window runs are in the bundle, as they are here" eval 'cmp -s "$repo/scripts/q2.zsh" "$wc_/Resources/scripts/q2.zsh" && cmp -s "$repo/scripts/common.zsh" "$wc_/Resources/scripts/common.zsh"'
  ok "the window's line and the gate" eval 'grep -q -F -x "window FirstStart" "$wc_/Resources/launcher.conf" && grep -q -F -x "gate \${Q2_DATA:-\${Q2_STORE}/current}/baseq2/pak0.pak" "$wc_/Resources/launcher.conf"'
  ok "nothing of the build's folders in it" eval '! grep -q -F -e "$box" -e "$repo" "$wc_/Resources/launcher.conf" "$wc_/Resources/first-start.conf"'
  stand_in "$wc_"
  # a first start in a home that has nothing: the window, which fetches the free version with the
  # bundle's own script, and then the game, in the folders of that home
  first="$box/first home"; flib="$first/Library/Application Support/Quakes on Mac"; flog="$first/Library/Logs/Quakes on Mac/q2pro.log"
  export WINDOW_SAYS="$box/window.says"; : >"$WINDOW_SAYS"
  export Q2_TEST_DEMO="$box/demo.zip"   # (the made-up archive again: nothing is downloaded)
  env -u Q2_DATA -u Q2_HOME -u QOM_LOGS -u QL_WORK -u Q2_STORE HOME="$first" "$wc_/MacOS/launch" +map demo1 >/dev/null 2>&1
  is "no data: the launcher became the window" "$(sed -n 1p "$WINDOW_SAYS")" "window: game=quake2 launcher=$wc_/MacOS/launch"
  is "the window's script works in the shared folder of that home" "$(sed -n 2p "$WINDOW_SAYS")" "window: before ready=0 store=$flib/games/quake2/data"
  is "the window's use made the data ready" "$(sed -n 3p "$WINDOW_SAYS")" "window: after ready=1 source=free"
  ok "the demo went into that home's shared folder, its download into that home's cache" eval '[[ -f "$flib/games/quake2/demo/baseq2/pak0.pak" && -f "$first/Library/Caches/Quakes on Mac/downloads/q2-314-demo-x86.exe" ]]'
  ok "use from the window left what a start needs in the game's home" test -f "$flib/games/quake2/home/baseq2/quakeonmac.cfg"
  is "handed back: the game, on the data the window chose" "$(started "$flog" basedir)" "$flib/games/quake2/data/current"
  ok "handed back: the caller's arguments went through the window" eval '[[ "$(grep "^=== " "$flog" | tail -1)" == *" +map demo1" ]]'
  # the next start: the gate's file is there, no window
  : >"$WINDOW_SAYS"
  env -u Q2_DATA -u Q2_HOME -u QOM_LOGS -u QL_WORK -u Q2_STORE HOME="$first" "$wc_/MacOS/launch" >/dev/null 2>&1
  ok "the next start goes to the game at once" eval '[[ ! -s "$WINDOW_SAYS" && "$(started "$flog" basedir)" == "$flib/games/quake2/data/current" ]]'
  # the backend's folder decides the gate, not the home's
  : >"$WINDOW_SAYS"
  Q2_DATA="$h/data" Q2_HOME="$h/home dir" QOM_LOGS="$h/logs" HOME="$box/empty home" "$wc_/MacOS/launch" >/dev/null 2>&1
  ok "handed-over data opens the gate in a home that has none" eval '[[ ! -s "$WINDOW_SAYS" && "$(started "$h/logs/q2pro.log" basedir)" == "$h/data" ]]'
  ok "APPLAUNCHER_WINDOW brings the window back over data that is there" eval ': >"$WINDOW_SAYS"; env -u Q2_DATA -u Q2_HOME -u QOM_LOGS -u QL_WORK -u Q2_STORE APPLAUNCHER_WINDOW=1 HOME="$first" "$wc_/MacOS/launch" >/dev/null 2>&1; [[ -s "$WINDOW_SAYS" ]]'
  unset WINDOW_SAYS Q2_TEST_DEMO
  # --- the apps' backend in the bundle, for Get It from Steam ----------------------------------------
  # A stand-in set of the engine's components, with what scripts/platform.zsh asks each file to hold.
  comp="$box/components"; mkdir -p "$comp"
  print -r -- "libglmt.dylib; fullscreen space; quakelive_steam.exe,quake4.exe; WINE_GLMT_RAW_MOUSE" >"$comp/winemac.so"
  print -r -- "WINE_GLMT_BATCH quakelive_steam.exe,quake4.exe WINE_GLMT_BATCH_IDTECH4" >"$comp/opengl32.so"
  print -r -- "WINE_COREAUDIO_NO_CAPTURE" >"$comp/winecoreaudio.so"
  for f in win32u.so libglmt.dylib opengl32.dll; do print -r -- "a stand-in $f" >"$comp/$f"; done
  print -r -- 7 >"$comp/SERIAL"; print -r -- "commit test" >"$comp/STAMP"
  ok "without components the window's bundle has no backend line" eval '! grep -q "^backend=" "$wc_/Resources/first-start.conf" && [[ ! -e "$wc_/Resources/scripts/qom.zsh" ]]'
  ok "a bundle for an app, with the window and the components" eval 'Q2_BUNDLE=shared Q2_FIRSTSTART="$fs" Q2_COMPONENTS="$comp" Q2_APP="$win" q bundle-conf'
  is "first-start.conf names the backend" "$(tr '\n' '|' <"$wc_/Resources/first-start.conf")" "game=quake2|script=scripts/q2.zsh|backend=scripts/qom.zsh|"
  ok "the backend and what it sources are beside the game's script" eval 'cmp -s "$repo/scripts/qom.zsh" "$wc_/Resources/scripts/qom.zsh" && cmp -s "$repo/scripts/platform.zsh" "$wc_/Resources/scripts/platform.zsh" && [[ -f "$wc_/Resources/scripts/common.zsh" && -f "$wc_/Resources/scripts/q2.zsh" ]]'
  is "this game's file only" "$(ls "$wc_/Resources/scripts/games" | tr '\n' ' ')" "quake2.zsh "
  is "the components, whole" "$(ls "$wc_/Resources/scripts/components" | tr '\n' ' ')" "SERIAL STAMP libglmt.dylib opengl32.dll opengl32.so win32u.so winecoreaudio.so winemac.so "
  # the bundle's own backend runs, in a sandbox root: it knows one game, and brings its data in with the bundle's script
  qb() { env -u Q2_DATA -u Q2_HOME -u Q2_STORE -u QL_WORK -u QL_LOGS -u QL_DOWNLOADS QOM_ROOT="$box/qroot" QOM_BUNDLES="$box/with window" "$wc_/Resources/scripts/qom.zsh" "$@" 2>&1; }
  ok "the bundle's backend: this app has Quake II and nothing else" eval '[[ $'"'"'\n'"'"'"$(qb status)"$'"'"'\n'"'"' == *$'"'"'\ngames=quake2\n'"'"'* ]]'
  ok "the bundle's backend: its components are a whole set, not yet in an engine" eval '[[ $'"'"'\n'"'"'"$(qb status quake2)"$'"'"'\n'"'"' == *$'"'"'\ncomponents=none\n'"'"'* ]]'
  export Q2_TEST_DEMO="$box/demo.zip"
  ok "the bundle's backend asks the bundle's script: the free version" eval '[[ "$(qb import quake2 free)" == *"@done free"* && -f "$box/qroot/support/games/quake2/data/current/baseq2/pak0.pak" ]]'
  unset Q2_TEST_DEMO
  ok "a set that is not whole is left out" eval 'rm "$comp/winecoreaudio.so"; Q2_BUNDLE=shared Q2_FIRSTSTART="$fs" Q2_COMPONENTS="$comp" Q2_APP="$win" q bundle-conf && ! grep -q "^backend=" "$wc_/Resources/first-start.conf" && [[ ! -e "$wc_/Resources/scripts/components" && ! -e "$wc_/Resources/scripts/qom.zsh" ]]'
  print -r -- "WINE_COREAUDIO_NO_CAPTURE" >"$comp/winecoreaudio.so"
  ok "a checkout's bundle never carries the backend" eval 'Q2_FIRSTSTART="$fs" Q2_COMPONENTS="$comp" q bundle-conf && ! grep -q "^backend=" "$app/Resources/first-start.conf" && [[ ! -e "$app/Resources/scripts/qom.zsh" ]]'

  # the pack's form: the shared folder's defaults, never a window or a backend, its own identifier
  pk="$box/pack/Q2PRO.app/Contents"
  ok "a bundle for the pack" eval 'env -u Q2_BUNDLE_ID Q2_BUNDLE=pack Q2_FIRSTSTART="$fs" Q2_COMPONENTS="$comp" Q2_APP="$box/pack/Q2PRO.app" "$repo/scripts/q2.zsh" bundle-conf'
  ok "the pack's bundle: no window and no backend, whatever is named" eval '[[ ! -e "$pk/MacOS/FirstStart" && ! -e "$pk/Resources/first-start.conf" && ! -e "$pk/Resources/scripts" ]] && ! grep -q -E "^(window|gate) " "$pk/Resources/launcher.conf"'
  ok "the pack's bundle: an identifier of its own, macOS 26.0" eval 'grep -q "<string>cz.jandrly.quakeonmac.q2pro.pack</string>" "$pk/Info.plist" && grep -q "<key>LSMinimumSystemVersion</key><string>26.0</string>" "$pk/Info.plist"'
  ok "the pack's bundle: the shared folder's defaults" grep -q -F -x 'env Q2_WORK=${HOME}/Library/Application Support/Quakes on Mac/games/quake2' "$pk/Resources/launcher.conf"

  # a checkout's bundle with the window: its own folders
  ok "a checkout's bundle with the window" eval 'Q2_FIRSTSTART="$fs" q bundle-conf && grep -q -F -x "env Q2_STORE=$store" "$conf" && grep -q -F -x "window FirstStart" "$conf"'
  ok "and without it again: the window's files are taken out" eval 'Q2_FIRSTSTART=0 q bundle-conf && ! grep -q "^window " "$conf" && [[ ! -e "$app/MacOS/FirstStart" && ! -e "$app/Resources/scripts" ]]'
  unset APPLAUNCHER_NO_ALERT
else
  print -r -- "(no C compiler: the launcher's part is left out)"
fi

# --- the link is set by the system's own tools ---------------------------------------------------------
# No scripting runtime is asked for: with a perl and a python3 in front of the path that fail at
# once and say so, every "use" still works.
mkdir -p "$box/none-of-these"
for t in perl python3 python; do printf '#!/bin/sh\necho "$0 $*" >>"%s"\nexit 97\n' "$box/runtime.calls" >"$box/none-of-these/$t"; chmod +x "$box/none-of-these/$t"; done
ok "use, with no scripting runtime to call" eval 'PATH="$box/none-of-these:$PATH" q use free && PATH="$box/none-of-these:$PATH" q use steam && PATH="$box/none-of-these:$PATH" q source >/dev/null'
ok "nothing called perl or python" eval '[[ ! -s "$box/runtime.calls" ]]'
ok "the link was replaced, not put inside the folder it pointed at" eval '[[ "$(readlink "$store/current")" == "$store/steam" && ! -e "$q2/demo/current.new" && ! -L "$q2/demo/current.new" && ! -L "$store/current.new" ]]'
# a mv that knows neither -h nor -T: the link is still right, by zsh's own ln
printf '#!/bin/sh\ncase " $* " in *" -T "*|*" -h "*) exit 64 ;; esac\nexec /bin/mv "$@"\n' >"$box/none-of-these/mv"; chmod +x "$box/none-of-these/mv"
if [[ "$(uname -s)" != Darwin ]]; then
  ok "use free, with a mv that refuses the option" eval 'PATH="$box/none-of-these:$PATH" q use free'
  ok "the link, set the other way" eval '[[ "$(readlink "$store/current")" == "$q2/demo" && ! -L "$store/current.new" && ! -e "$store/steam/current.new" && ! -L "$store/steam/current.new" ]]'
else
  print -r -- "(a Mac: the script calls /bin/mv by its path, so a stand-in mv is not met; left out)"
fi
rm -f "$box/none-of-these/mv"

# --- forgetting, and a source whose files went away ---------------------------------------------------
ok "use steam after all" q use steam
mv "$store/steam" "$store/steam.away"
is "the copy gone: ready" "$(value ready)" 0
is "the copy gone: data" "$(value data)" ""
is "the copy gone: the choice is still the player's" "$(value source)" steam
mv "$store/steam.away" "$store/steam"
is "the copy back: ready" "$(value ready)" 1
ok "use none" q use none
is "none: source" "$(value source)" ""
is "none: ready" "$(value ready)" 0
ok "none: the link is gone" eval '[[ ! -e "$store/current" && ! -L "$store/current" ]]'
ok "none: the data stays" test -f "$store/imported/baseq2/pak0.pak"
is "none: play would take the first there is" "$(value data)" "$store/steam"
is "Q2_DATA says it outright" "$(Q2_DATA="$store/imported" value data)" "$store/imported"
rm -rf "$store/steam" "$store/imported"
is "none, no copies: a checkout's play reads Steam's own folder" "$(value data)" "$game"

# (on a Mac: whatever a program of the test's bundles wrote under the test's identifier)
[[ "$(uname -s)" != Darwin ]] || defaults delete "$Q2_BUNDLE_ID" >/dev/null 2>&1 || true
print -r -- "$pass checks, $failed failures"
[[ -n "${1:-}" ]] || rm -rf "$box"
(( failed == 0 ))
