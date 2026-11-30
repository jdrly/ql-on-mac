#!/bin/zsh
# Runs scripts/qom.zsh from start to end in a sandbox, on any machine: a stand-in engine whose
# "wine" only pretends (it writes down what it was asked, with every WINE* and GLMT_* variable
# it was given, and makes the files a real run would leave), stand-in components, a stand-in
# SteamSetup.exe, stand-ins for the native games' scripts and for macOS's open. Nothing of a
# real install is touched and no real Wine starts: every folder is under the box, an older
# install's too.
#
#   scripts/test-platform.zsh [folder]      default: work/platform-sandbox
#   QOM_TEST_SANDBOX_ONLY=1 scripts/test-platform.zsh [folder]
#                                           makes the sandbox (the stand-ins, the backend as an
#                                           app has it in <folder>/res) and stops: for a test
#                                           that drives the backend itself, as the Quake 4
#                                           window's does. Keep it working: whatever the
#                                           backend needs to run has to be made above that line.
#
# Not covered here: what needs a running session to be seen (a real wineserver, a real Steam),
# the Mac's own tools (codesign, the display's size, Launch Services), a real prefix moved, and
# the windows.
set -euo pipefail
setopt extended_glob
repo="${0:A:h:h}"
box="${1:-$repo/work/platform-sandbox}"
PY=$(command -v python3)   # (the test's own, for its stand-ins: what it tests gets one that fails, below)
[[ "$box" == /* ]] || box="$PWD/$box"
rm -rf "$box"
mkdir -p "$box"
box="${box:A}"   # (as the backend sees its own folder: on a Mac /tmp is a link to /private/tmp)
mkdir -p "$box/res/games" "$box/res/Games/ezQuake.app" "$box/res/Games/Q2PRO.app" \
  "$box/make/wine/bin" "$box/make/wine/lib/wine/aarch64-unix" "$box/make/wine/lib/wine/i386-windows"

# the backend as an app has it: the scripts side by side, the components beside them
cp "$repo/scripts/qom.zsh" "$repo/scripts/platform.zsh" "$repo/scripts/common.zsh" "$repo/scripts/q4-config.zsh" "$box/res/"
cp "$repo"/scripts/games/*.zsh "$box/res/games/"
components() { # <folder> <serial> <a word that makes the files differ>
  mkdir -p "$1"
  print -r -- "mine $3 libglmt.dylib; fullscreen space; quakelive_steam.exe,quake4.exe; WINE_GLMT_RAW_MOUSE" >"$1/winemac.so"
  print -r -- "mine $3 WINE_GLMT_BATCH quakelive_steam.exe,quake4.exe WINE_GLMT_BATCH_IDTECH4" >"$1/opengl32.so"
  print -r -- "mine $3 WINE_COREAUDIO_NO_CAPTURE" >"$1/winecoreaudio.so"
  for f in win32u.so libglmt.dylib opengl32.dll; do print -r -- "mine $3 $f" >"$1/$f"; done
  print -r -- "$2" >"$1/SERIAL"
  print -r -- "commit test-$3" >"$1/STAMP"
}
components "$box/res/components" 1 one

# the stand-in engine
cat >"$box/make/wine/bin/wine" <<'WINE'
#!/bin/sh
# pretends: writes the call down with its Wine and glmt variables, leaves the files a real run would
steam="$WINEPREFIX/drive_c/Program Files (x86)/Steam"
echo "$(env | grep -E '^(WINE|GLMT_|DYLD_)' | sort | tr '\n' ' ')| $*" >>"$WINEPREFIX/../calls.log"
case "$1" in
  wineboot)
    : >>"$WINEPREFIX/system.reg"; : >>"$WINEPREFIX/user.reg"
    # (as the real one: a prefix without its stamp is updated; -u would also run the Run keys)
    [ -f "$WINEPREFIX/.update-timestamp" ] || { echo 1 >"$WINEPREFIX/.update-timestamp"; echo updated >>"$WINEPREFIX/updated"; }
    [ "$2" != -u ] || echo "the Run keys ran" >>"$WINEPREFIX/run-keys" ;;
  reg) echo "$*" >>"$WINEPREFIX/reg.log" ;;
  *SteamSetup.exe) mkdir -p "$steam/steamapps"; : >"$steam/steam.exe" ;;
  *steam.exe)
    for a in "$@"; do case "$a" in steam://install/*)
      id=${a#steam://install/}
      printf '"AppState"\n{\n\t"appid"\t\t"%s"\n\t"StateFlags"\t\t"1026"\n\t"BytesToDownload"\t\t"1000"\n\t"BytesDownloaded"\t\t"250"\n}\n' "$id" \
        >"$steam/steamapps/appmanifest_$id.acf" ;;
    esac; done
    # a stand-in for the game itself, where a test asks for one: a process whose command line
    # is a Windows program's, for so many seconds (never under a real game's name)
    case "$*" in *-applaunch*)
      [ -z "$QOM_TEST_GAME_SECONDS" ] ||
        nohup bash -c "exec -a 'C:\\Games\\$QOM_TEST_GAME_EXE' sleep $QOM_TEST_GAME_SECONDS" >/dev/null 2>&1 & ;;
    esac ;;
esac
exit 0
WINE
printf '#!/bin/sh\necho "wineserver $*" >>"$WINEPREFIX/../calls.log"\nexit 0\n' >"$box/make/wine/bin/wineserver"
chmod +x "$box/make/wine/bin/wine" "$box/make/wine/bin/wineserver"
for f in winemac.so win32u.so opengl32.so winecoreaudio.so ntdll.so; do print -r -- "stock $f" >"$box/make/wine/lib/wine/aarch64-unix/$f"; done
print -r -- "stock opengl32.dll" >"$box/make/wine/lib/wine/i386-windows/opengl32.dll"
tar -cJf "$box/engine.tar.xz" -C "$box/make" wine
print -r -- "not really Valve's" >"$box/SteamSetup.exe"

# stand-ins for the native games' scripts (they say what they were asked and leave the files
# the real ones would) and for macOS's open
# Quake's is the real one too (scripts/q1.zsh, with platform.zsh and common.zsh beside it and
# its checksum list). What stands in is nQuake's files: a few small ones and a list of them, made
# by the game's own fixture script, which the script is pointed at in place of the network.
cp "$repo/scripts/q1.zsh" "$repo/scripts/q1-nquake.list" "$box/res/"
"$repo/scripts/test-q1-fixture.zsh" "$box/nquake" >/dev/null
export Q1_NQUAKE_URL="$box/nquake/files" Q1_NQUAKE_LIST="$box/nquake/list"
# a pak file with those names in its directory (the script reads it to tell the whole game's)
pak() {
  "$PY" -c 'import struct, sys
names = [n.encode() for n in sys.argv[2:]]
body = b"x" * 64 * len(names)
d = b"".join(n.ljust(56, b"\0") + struct.pack("<ii", 12 + 64 * i, 64) for i, n in enumerate(names))
open(sys.argv[1], "wb").write(b"PACK" + struct.pack("<ii", 12 + len(body), len(d)) + body + d)' "$@"
}
# Quake II's is the real one (scripts/q2.zsh: the backend's game file only asks it, and the two
# have to agree on the folders). What stands in is the demo's download: an archive made here.
cp "$repo/scripts/q2.zsh" "$box/res/q2.zsh"
sized() { mkdir -p "${1:h}"; : >"$1"; truncate -s "$2" "$1" 2>/dev/null || dd if=/dev/zero of="$1" bs=1 count=0 seek="$2" 2>/dev/null; }
Q2FULL=183997730 Q2DEMO=49951322   # pak0.pak's size says which data it is
sized "$box/zip/Install/Data/baseq2/pak0.pak" $Q2DEMO
( cd "$box/zip" && zip -q -r "$box/q2demo.zip" Install )
export Q2_TEST_DEMO="$box/q2demo.zip"
cat >"$box/open" <<OPEN
#!/bin/sh
echo "open \$*" >>"$box/open.log"
OPEN
chmod +x "$box/res/q1.zsh" "$box/res/q2.zsh" "$box/open"

# No Python for what an app ships: on a player's Mac /usr/bin/python3 is a stub that opens Apple's
# installer for the command line tools. So everything below runs with a python3 in front of the
# path that fails at once and writes down that it was asked: the backend, the games' files and
# the games' own scripts have to pass without it.
# The same for Perl, which Apple calls deprecated as it does its other scripting runtimes, and for
# shasum, which on macOS is a Perl script (sha256sum is the system's own program, here and there).
mkdir -p "$box/nopython"
for tool in python3 python perl shasum; do
  printf '#!/bin/sh\necho "%s $*" >>"%s/python-was-called"\nexit 127\n' $tool "$box" >"$box/nopython/$tool"
  chmod +x "$box/nopython/$tool"
done
command -v sha256sum >/dev/null || rm -f "$box/nopython/shasum"   # (a system without sha256sum may use it)
export PATH="$box/nopython:$PATH"
export QOM_ROOT="$box/root" QOM_TEST_ENGINE="$box/engine.tar.xz" QOM_TEST_STEAM="$box/SteamSetup.exe"
export QOM_DISPLAY="3840x2160 1920x1080" QOM_TEST_OPEN="$box/open"
export QL_FOCUS=0   # (no Focus of the player's is touched by a test, whatever script it runs)
unset QOM_SHARED QOM_COMPONENTS QOM_BUNDLES QOM_TEST_RUNNING QOM_CONFIRMED QL_WORK QL_ENGINE QL_DOWNLOADS QL_LOGS
# QOM_TEST_SANDBOX_ONLY=1: the stand-ins and no more, for a test that drives the backend itself
# (app/games/q4/test-window.zsh: the Quake 4 window's own model)
[[ -z "${QOM_TEST_SANDBOX_ONLY:-}" ]] || exit 0
q() { "$box/res/qom.zsh" "$@" 2>&1; }
S="$QOM_ROOT/support" U="$QOM_ROOT/support/engine/lib/wine/aarch64-unix"
steam="$S/bottle/drive_c/Program Files (x86)/Steam"
calls="$S/calls.log"

pass=0 failed=0
# (a command of the test itself that fails ends it: said, so that it is not taken for a pass)
trap 'print -r -- "STOPPED at line $LINENO: a command of the test failed ($pass checks passed, $failed failed before it)"' ZERR
ok() { # <what> <command...>
  local what=$1; shift
  if "$@" >/dev/null 2>&1; then pass=$((pass + 1)); else failed=$((failed + 1)); print -r -- "FAIL: $what"; fi
}
has() { [[ "$1" == *"$2"* ]]; }
hasnt() { [[ "$1" != *"$2"* ]]; }
line() { [[ $'\n'"$1"$'\n' == *$'\n'"$2"$'\n'* ]]; }   # a whole line of the output
# what the detached "wine" leaves comes a moment after the command that started it has returned
seen() { local i; for i in {1..50}; do grep -q -F -- "$1" "$2" 2>/dev/null && return 0; sleep 0.1; done; return 1; }
last_call() { tail -1 "$calls"; }
settle() { sleep 0.4; }
finish() { # <game's Steam folder> <exe> <app id>: Steam finished the download
  mkdir -p "$steam/steamapps/common/$1"
  : >"$steam/steamapps/common/$1/$2"
  sed -i.bak 's/"1026"/"4"/' "$steam/steamapps/appmanifest_$3.acf"
}
# every Wine and glmt variable a session may have: nothing else, and nothing for one game
env_clean() { # every recorded call has exactly that environment
  local wanted="GLMT_LOG=$QOM_ROOT/logs/glmt-%p.log GLMT_PRESENT=async WINEDEBUG=-all WINEDLLOVERRIDES=winemenubuilder.exe=d WINEMSYNC=1 WINEPREFIX=$S/bottle WINE_COMPATDB_FILE=$S/compatdb.rules WINE_GLMT_BATCH=1 WINE_GLMT_FULLSCREEN_SPACE=1 "
  [[ -s "$calls" && -z "$(grep -v '^wineserver ' "$calls" | grep -v -F -- "$wanted|" || true)" ]]
}

# --- the paths ---------------------------------------------------------------------------------
out=$(q paths)
ok "paths: every folder is under the box" eval '[[ -z "$(print -r -- "$out" | grep -v "=$box/" | grep -v "=\$")" ]]'
ok "paths: the root" line "$out" "root=$S"
ok "paths: an older install is looked for under the box too" line "$out" "old_ql=$QOM_ROOT/old/QL on Mac"
# (the shared folder's names, with a home that is the box: nothing of the real home is read)
out=$(HOME="$box/home" QOM_ROOT= "$box/res/qom.zsh" paths 2>&1)
ok "paths without a sandbox: the shared folder" line "$out" "root=$box/home/Library/Application Support/Quakes on Mac"
ok "paths without a sandbox: the logs" line "$out" "logs=$box/home/Library/Logs/Quakes on Mac"
ok "paths without a sandbox: QL on Mac 0.1.0's folder" line "$out" "old_ql=$box/home/Library/Application Support/QL on Mac"
out=$(HOME="$box/home" QOM_ROOT= "$box/res/qom.zsh" move-ql 2>&1 || true)
ok "outside a sandbox a move needs to be confirmed" has "$out" "@error This moves files of an installed game"
ok "and nothing was made in that home" test ! -e "$box/home"

# --- before anything -----------------------------------------------------------------------------
out=$(q status)
ok "status before anything: no engine" line "$out" "engine=none"
ok "status: all four games are this app's" line "$out" "games=quake quake2 quake4 quakelive"
ok "status: Quake 4 is not installed" line "$out" "quake4_game=none"
ok "status: Retina on by default" line "$out" "retina=on"
ok "status: the components would go in" line "$out" "components=none"
ok "play before install is refused" has "$(q play quake4 || true)" "@error Install first."
ok "an unknown game is refused" has "$(q play quake3 || true)" "@error No such game"

# --- install Quake 4 -----------------------------------------------------------------------------
out=$(q install quake4)
ok "install: five steps, the last the game in Steam" has "$out" "@step 5 5 Quake 4, in Steam"
ok "install: done" has "$out" "@done"
ok "install: the layout's number" grep -qx 1 "$S/layout"
ok "install: engine unpacked and stamped" test -f "$S/engine/.ql-engine"
for f in winemac.so win32u.so opengl32.so winecoreaudio.so; do
  ok "install: my $f is in" grep -q "mine one" "$U/$f"
  ok "install: the engine's $f kept" grep -q "stock $f" "$U/$f.stock"
done
ok "install: glmt is in, with no .stock" test -f "$U/libglmt.dylib" -a ! -f "$U/libglmt.dylib.stock"
ok "install: the 32-bit opengl32 is mine" grep -q "mine one" "$S/engine/lib/wine/i386-windows/opengl32.dll"
ok "install: the components' serial number" grep -qx "serial 1" "$S/engine/.components"
ok "install: bottle made" test -f "$S/bottle/system.reg"
ok "install: Retina mode y in the registry" grep -q "RetinaMode /d y" "$S/bottle/reg.log"
ok "install: Steam installed" test -f "$steam/steam.exe"
ok "install: Steam on the game's install page, without its GPU process" seen "steam.exe -cef-disable-gpu steam://install/2210" "$calls"
seen StateFlags "$steam/steamapps/appmanifest_2210.acf"
ok "install: every call had the session's environment and nothing else" env_clean
out=$(q status)
ok "status: the game downloads" line "$out" "quake4_game=downloading"
ok "status: bytes so far and in all" has "$out" $'quake4_game_bytes=250\nquake4_game_total=1000'
ok "status: Steam downloads" line "$out" "steam_downloading=yes"
ok "status: the components are in" line "$out" "components=ok"
ok "play while the game downloads is refused" has "$(q play quake4 || true)" "@error Quake 4 is not installed yet."
finish "Quake 4" Quake4.exe 2210
ok "status: the game is there" line "$(q status)" "quake4_game=ok"

# --- a second game: only what is missing -----------------------------------------------------
: >"$calls"
out=$(q install quake4 quakelive)
ok "install both: six steps" has "$out" "@step 6 6 Quake Live, in Steam"
ok "install both: Quake Live's page" seen "steam://install/282440" "$calls"
settle
ok "install both: nothing else was started (the shared parts and Quake 4 were there)" eval '(( $(grep -c -v "^wineserver " "$calls") == 1 ))'
seen StateFlags "$steam/steamapps/appmanifest_282440.acf"
finish "Quake Live" quakelive_steam.exe 282440

# --- play Quake 4: a new config ------------------------------------------------------------------
: >"$calls"
out=$(q play quake4)
ok "play: started" has "$out" "@done started"
ok "play: the stock game's arguments, at the display's pixels" seen "steam.exe -cef-disable-gpu -applaunch 2210 +set logFile 2 +set r_useSMP 1 +set r_multiSamples 0 +set com_preciseTic 0 +set r_fullscreen 1 +set r_mode -1 +set r_customWidth 3840 +set r_customHeight 2160 +exec glmt.cfg" "$calls"
ok "play: the lighting is not on the command line" eval '! grep -q r_forceAmbient "$calls"'
ok "play: the environment is the session's, nothing for Quake 4 in it" env_clean
cfg="$steam/steamapps/common/Quake 4/q4base/glmt.cfg"
ok "play: a new config gets the mouse" grep -qx "set sensitivity 2" "$cfg"
ok "play: a new config gets the zoomed factor" grep -qx "set pm_zoomedSlow 51" "$cfg"
ok "play: a new config gets ambient lighting" grep -qx "set r_forceAmbient 0.5" "$cfg"
ok "status: the start is under way" line "$(q status)" "quake4_launch=steam"
ok "status: lighting without a config is the setting's" line "$(q status)" "quake4_lighting=ambient"
out=$(q status quake4)
ok "status quake4: the shared steps and the game's lines without its name" eval 'line "$out" "engine=ok" && line "$out" "game=ok" && line "$out" "game_running=no" && line "$out" "launch=steam"'
ok "status quake4: the shared parts are Quake Live's too" line "$out" "shared=Quake Live"
ok "status quake4: no line of another game" hasnt "$out" "quakelive_"
ok "status quake4: Q4Max is not there" has "$out" $'q4max=none\nq4max_on=on\nopens=menu\nmap=q4dm7'
ok "status quake4: the server's settings" eval 'line "$out" "tick=240" && line "$out" "bots=0" && line "$out" "warmup=off"'
ok "status quakelive: its frame cap, and whose the shared parts are" eval 'out=$(q status quakelive); line "$out" "fps=250" && line "$out" "shared=Quake 4"'

# --- the session's environment against a caller's -------------------------------------------------
: >"$calls"
out=$(WINE_GLMT_RAW_MOUSE=0 WINE_GLMT_RECENTER_POINTER=0 WINE_GLMT_HOLD_POINTER=1 WINE_COREAUDIO_NO_CAPTURE=0 WINE_GLMT_EXE=x.exe \
  WINE_GLMT_LIB=/x GLMT_KEEP_DEPTH=0 GLMT_ONE_ON_ITS_WAY=0 GLMT_BACKEND=null WINE_GLMT_BATCH_IDTECH4=x DYLD_INSERT_LIBRARIES=/x WINEDEBUG=+all \
  "$box/res/qom.zsh" play quakelive 2>&1)
ok "play Quake Live: started" has "$out" "@done started"
ok "play Quake Live: 250 fps, vsync off, the display's pixels" seen "-applaunch 282440 +set com_maxfps 250 +set r_swapInterval 0 +set r_fullscreen 1 +set r_mode -1 +set r_customWidth 3840 +set r_customHeight 2160" "$calls"
ok "a caller's switches for one game do not reach the session" env_clean
ok "the compatdb file has no rule by default" test ! -s "$S/compatdb.rules"
ok "env starts nothing and writes nothing" eval 'rm -f "$S/compatdb.rules"; : >"$calls"; QOM_HUD=on q env quake4 >/dev/null; [[ ! -e "$S/compatdb.rules" && ! -s "$calls" ]]'
QOM_TEST_RUNNING="session steam" QOM_HUD=on q steam >/dev/null
ok "Metal's HUD is a rule for both games" eval '[[ "$(<"$S/compatdb.rules")" == "exe=Quake4.exe;metal_hud=true"$'"'"'\n'"'"'"exe=quakelive_steam.exe;metal_hud=true" ]]'
QOM_TEST_RUNNING="session steam" q steam >/dev/null
ok "and no rule again without it" test ! -s "$S/compatdb.rules"

# --- Quake 4's saved config decides -------------------------------------------------------------
config="$steam/steamapps/common/Quake 4/q4base/Quake4Config.cfg"
printf 'seta r_useSMP "1"\r\nseta r_forceAmbient "0.3"\r\nseta sensitivity "3.5"\r\nseta m_yaw "0.022"\r\nseta m_pitch "0.022"\r\nseta pm_zoomedSlow "40"\r\nseta g_doubleVision "1"\r\nseta si_map "mp/q4dm1"\r\nseta si_mode "Duel"\r\nseta si_allowVoting "0"\r\n' >"$config"
: >"$calls"
q play quake4 >/dev/null
ok "with a config: the second thread is the config's (not on the command line)" seen "-applaunch 2210 +set logFile 2 +set r_multiSamples 0" "$calls"
ok "with a config: no preference is set" test ! -s "$cfg"
out=$(q status)
ok "with a config: the lighting is read from it" line "$out" "quake4_lighting=ambient"
ok "with a config: its strength" line "$out" "quake4_ambient=0.3"
ok "the switch is refused while the game runs" has "$(QOM_TEST_RUNNING="session quake4" q set quake4 lighting perlight || true)" "@error Quit Quake 4 first"
ok "and the config was not touched" grep -q 'seta r_forceAmbient "0.3"' "$config"
ok "lighting per light: done" has "$(q set quake4 lighting perlight)" "@done"
ok "lighting per light: the config's line" grep -q 'seta r_forceAmbient "0"' "$config"
ok "lighting per light: the lines around it as they were (CRLF kept)" eval '[[ "$(od -c "$config" | grep -c "\\\\r")" -ge 1 ]] && grep -q "seta sensitivity \"3.5\"" "$config"'
ok "lighting per light: the config as it was is kept" eval '[[ -n "$(print -r -- "$S"/backups/Quake4Config.cfg.before-r_forceAmbient.*(N))" ]]'
ok "status: per light" line "$(q status)" "quake4_lighting=perlight"
q set quake4 lighting ambient >/dev/null
ok "lighting ambient again: the strength the player had" grep -q 'seta r_forceAmbient "0.3"' "$config"
ok "a wrong value is refused" has "$(q set quake4 lighting bright || true)" "@error Quake 4 has:"
ok "a tick out of range is refused" has "$(q set quake4 tick 5 || true)" "@error Quake 4 has:"
ok "a map with a quote in it is refused" has "$(q set quake4 map 'a"b' || true)" "@error Quake 4 has:"

# --- a server of one's own, with Q4Max: what the start sets is put back -----------------------------
mkdir -p "$steam/steamapps/common/Quake 4/q4max"
: >"$steam/steamapps/common/Quake 4/q4max/zz-q4max-game-082.pk4"
mconfig="$steam/steamapps/common/Quake 4/q4max/Quake4Config.cfg"
cp "$config" "$mconfig"
"$PY" -c 'import sys, zipfile
z = zipfile.ZipFile(sys.argv[1], "w")
for n in ("maps/mp/q4dm7.map", "maps/mp/q4dm1.map", "maps/mp/q4dm1.proc", "maps/game/storage1.map"): z.writestr(n, "x")
z.close()' "$steam/steamapps/common/Quake 4/q4base/pak001.pk4"
out=$(q status quake4)
ok "status quake4: Q4Max is there" line "$out" "q4max=0.82"
ok "status quake4: the multiplayer maps, read from the game's files" line "$out" "maps=q4dm1,q4dm7"
q set quake4 opens server >/dev/null
: >"$calls"
q play quake4 >/dev/null
ok "own server: the mod, its mode at a tick of 240, the map" seen "+set fs_game q4max +set logFile 2 +set r_multiSamples 0 +set com_preciseTic 0 +set r_fullscreen 1 +set r_mode -1 +set r_customWidth 3840 +set r_customHeight 2160 +exec glmt.cfg +set si_allowVoting 1 +set si_mode glmt240 +set si_map mp/q4dm7 +spawnServer" "$calls"
ok "own server: the mode's file" grep -qx "tickrate 240" "$steam/steamapps/common/Quake 4/q4max/modes/glmt240.cfg"
ok "own server: what differs from the config is noted" grep -q '"si_map"' "$S/run/quake4-put-back.json"
# the game exits and saves the start's values as the player's
sed -i.bak -e 's/seta si_map "mp\/q4dm1"/seta si_map "mp\/q4dm7"/' -e 's/seta si_mode "Duel"/seta si_mode "glmt240"/' -e 's/seta si_allowVoting "0"/seta si_allowVoting "1"/' "$mconfig"
out=$(QOM_TEST_RUNNING="session steam" q quit-steam force)
ok "quit Steam: asked to shut down first" grep -q "steam.exe -shutdown" "$calls"
ok "quit Steam: the session ended" grep -q "wineserver -k" "$calls"
ok "after the game: the map is the player's again" grep -q 'seta si_map "mp/q4dm1"' "$mconfig"
ok "after the game: the mode too" grep -q 'seta si_mode "Duel"' "$mconfig"
ok "after the game: the note is gone" test ! -e "$S/run/quake4-put-back.json"
ok "after the game: the config as the game left it is kept" eval '[[ -n "$(print -r -- "$S"/backups/Quake4Config.cfg.as-the-game-left-it.*(N))" ]]'
q set quake4 bots 2 >/dev/null; q set quake4 warmup on >/dev/null; q set quake4 map q4dm1 >/dev/null; q set quake4 tick 90 >/dev/null
: >"$calls"
q play quake4 >/dev/null
ok "own server with bots: their navigation file is built first, then the bots, the tick and the map" seen "+exec glmt.cfg +set bot_enable 1 +set bot_minPlayers 3 +runBotAAS mp/q4dm1 +set si_allowVoting 1 +set si_mode glmt90 +set si_map mp/q4dm1 +spawnServer" "$calls"
ok "own server in the warmup: one player more than there are" grep -qx "set si_minPlayers 4" "$steam/steamapps/common/Quake 4/q4max/glmt.cfg"
ok "a start has no more + commands than the game is known to take" eval '(( $(tail -1 "$calls" | tr " " "\n" | grep -c "^+") <= 21 ))'
ok "nine bots are refused" has "$(q set quake4 bots 9 || true)" "@error Quake 4 has:"
QOM_TEST_RUNNING="session steam" q stop force >/dev/null
q set quake4 bots 0 >/dev/null; q set quake4 warmup off >/dev/null; q set quake4 map q4dm7 >/dev/null; q set quake4 tick 240 >/dev/null
q set quake4 opens menu >/dev/null
ok "Q4Max off: the stock game" eval 'q set quake4 q4max_on off >/dev/null; : >"$calls"; q play quake4 >/dev/null; seen "-applaunch 2210 +set logFile 2" "$calls"'
q set quake4 q4max_on on >/dev/null

# --- the components and several apps -----------------------------------------------------------
components "$box/res/components" 2 two
ok "newer components: said" line "$(q status)" "components=old"
ok "newer components: not under a running session" has "$(QOM_TEST_RUNNING=session q play quakelive || true)" "@error Quit Steam first"
ok "and the engine still has the older ones" grep -q "mine one" "$U/winemac.so"
q play quakelive >/dev/null
ok "newer components go in at a cold start" grep -q "mine two" "$U/winemac.so"
ok "the engine's own file is still the first one kept" grep -q "stock winemac.so" "$U/winemac.so.stock"
ok "the serial number is the newer" grep -qx "serial 2" "$S/engine/.components"
components "$box/res/components" 1 one
ok "an older app: nothing to do" line "$(q status)" "components=ok"
q play quakelive >/dev/null
ok "an older app never takes the engine back" grep -q "mine two" "$U/winemac.so"
q repair >/dev/null
ok "not by repair either" grep -q "mine two" "$U/winemac.so"
components "$box/res/components" 2 other
ok "the same number with other files: said" line "$(q status)" "components=differ"
q play quakelive >/dev/null
ok "they do not go in by a start" grep -q "mine two" "$U/winemac.so"
q repair >/dev/null
ok "they go in by repair" grep -q "mine other" "$U/winemac.so"
rm "$box/res/components/winecoreaudio.so"
ok "a set that is not whole is refused" has "$(q repair || true)" "@error This copy of the app has no components"
components "$box/res/components" 2 other
print -r -- "mine WINE_GLMT_BATCH quakelive_steam.exe" >"$box/res/components/opengl32.so"
ok "a half-patched set is said" line "$(q status)" "components=missing"
components "$box/res/components" 2 other

# --- one watcher for a session ---------------------------------------------------------------------
# (a start leaves one process, which blocks until the game has come and gone and then does all
# that follows a game. Here the game is a stand-in the pretend Wine starts for five seconds.)
# (Counted: this sandbox's own watchers, by the backend's path, since another test may run on the
# same machine. A watcher forks for an instant when it asks pgrep for the game: such a child has
# the same command line and is not a second watcher, so the ones whose parent is not one.)
watchers() {
  local p n=0 all=()
  for p in $(pgrep -f -- "qom\\.zsh watch" 2>/dev/null || true); do
    [[ "$(ps -o command= -p $p 2>/dev/null)" != *"$box/res/qom.zsh watch"* ]] || all+=($p)
  done
  for p in $all; do (( ${all[(I)$(ps -o ppid= -p $p 2>/dev/null | tr -d ' ')]} )) || (( ++n )); done
  print -r -- $n
}
fake="qom-test-game-$$.exe"   # (this run's own name for the stand-in: never a game's, never another test's)
watched() { QOM_TEST_WATCH=1 QOM_TEST_WATCH_EVERY=1 QOM_TEST_GAME_EXE=$fake QOM_TEST_GAME_SECONDS=5 "$box/res/qom.zsh" "$@" 2>&1; }
q set quake4 opens server >/dev/null
watched play quake4 >/dev/null
sleep 2
ok "a start leaves exactly one watcher" eval '[[ "$(watchers)" == 1 ]]'
ok "the stand-in for the game runs, under a name that is no game's" eval '[[ -n "$(pgrep -f -- "^C:.Games.$fake" || true)" ]]'
watched play quake4 >/dev/null
sleep 1
ok "a second start while it waits leaves no second watcher" eval '[[ "$(watchers)" == 1 ]]'
ok "the start noted what to put back" test -s "$S/run/quake4-put-back.json"
# the game exits and saves the start's values as the player's
sed -i.bak -e 's/seta si_map "mp\/q4dm1"/seta si_map "mp\/q4dm7"/' -e 's/seta si_mode "Duel"/seta si_mode "glmt240"/' "$mconfig"
for i in {1..80}; do [[ "$(watchers)" == 0 ]] && break; sleep 0.5; done
ok "the watcher ends when the game has ended" eval '[[ "$(watchers)" == 0 ]]'
ok "it did what follows a game: the config's values are the player's again" grep -q 'seta si_map "mp/q4dm1"' "$mconfig"
ok "and the note is gone" test ! -e "$S/run/quake4-put-back.json"
ok "nothing of it is left behind" eval '[[ -z "$(pgrep -f -- "^C:.Games.$fake" || true)" ]]'
ok "the backend's log has what it did" grep -q "@done none" "$QOM_ROOT/logs/install.log"
# a start that never reaches the game: the watcher gives up (here after 3 s, ten minutes in an app)
nogame() { QOM_TEST_WATCH=1 QOM_TEST_WATCH_EVERY=1 QOM_TEST_WATCH_LIMIT=3 QOM_TEST_GAME_EXE=$fake QOM_TEST_RUNNING="session steam" "$box/res/qom.zsh" "$@" 2>&1; }
: >"$calls"
nogame play quake4 >/dev/null
sleep 1
ok "no game came: the watcher is there and looks for it" eval '[[ "$(watchers)" == 1 ]] && [[ -s "$S/run/quake4-put-back.json" ]]'
for i in {1..40}; do [[ "$(watchers)" == 0 ]] && break; sleep 0.5; done
ok "no game came: the watcher gives up by itself" eval '[[ "$(watchers)" == 0 ]]'
ok "no game came: said in the log" grep -q "Quake 4 did not start within 0 minutes (3 s): the watcher gives up" "$QOM_ROOT/logs/install.log"
ok "no game came: nothing is left to put back, and the config was not touched" eval '[[ ! -e "$S/run/quake4-put-back.json" ]] && grep -q "seta si_map \"mp/q4dm1\"" "$mconfig"'
ok "no game came, no app open: Steam is asked to quit" seen "steam.exe -shutdown" "$calls"
q app-open pack $$ >/dev/null
: >"$calls"; : >"$QOM_ROOT/logs/install.log"
nogame play quake4 >/dev/null
sleep 1
for i in {1..40}; do [[ "$(watchers)" == 0 ]] && break; sleep 0.5; done
ok "no game came, an app open: Steam is left to the player" eval 'grep -q "@done kept app" "$QOM_ROOT/logs/install.log" && ! grep -q "steam.exe -shutdown" "$calls"'
q app-close pack >/dev/null
q set quake4 opens menu >/dev/null

# --- whether a Focus is on, read without Python ----------------------------------------------------
focus_is() { QL_WORK="$box/focus" QL_FOCUS_FILE="$1" zsh -c 'source "$1/common.zsh"; focus_active' _ "$box/res"; }
print -r -- '{"data":[{"storeAssertionRecords":[{"assertionDetails":{"assertionDetailsModeIdentifier":"x"}}]}],"header":{"version":1}}' >"$box/focus-on.json"
print -r -- '{ "data" : [ { "storeAssertionRecords" : [ ] } ], "header" : { "version" : 1 } }' >"$box/focus-empty.json"
print -r -- '{"data":[{}],"header":{"version":1}}' >"$box/focus-none.json"
ok "a Focus that is on is seen" focus_is "$box/focus-on.json"
ok "an empty list is no Focus" eval '! focus_is "$box/focus-empty.json"'
ok "no list is no Focus, and no file neither" eval '! focus_is "$box/focus-none.json" && ! focus_is "$box/no-such-file"'

# --- a test leaves nothing behind on the machine -----------------------------------------------
# (the starts above ran with a pretend Wine: no Focus was asked for and no process was left to
# look for a game. With QL_FOCUS unset too: the backend itself turns it off under a pretend engine.)
ok "no start of the test left a process looking for a game" eval '[[ -z "$(ps -axww -o command= 2>/dev/null | grep -F "seen() { ps -axww" | grep -v grep || true)" ]]'
ok "no Focus was noted as turned on" test ! -e "$QOM_ROOT/logs/focus-on"
ok "and the backend turns the Focus off itself under a pretend engine" eval 'out=$(env -u QL_FOCUS "$box/res/qom.zsh" play quakelive 2>&1); has "$out" "@done" && [[ ! -e "$QOM_ROOT/logs/focus-on" && -z "$(ps -axww -o command= 2>/dev/null | grep -F "seen() { ps -axww" | grep -v grep || true)" ]]'

# --- Retina, one setting for both ----------------------------------------------------------------
q set retina off >/dev/null
: >"$calls"
q play quakelive >/dev/null
ok "Retina off: written to the bottle before the start" grep -q "RetinaMode /d n" "$S/bottle/reg.log"
ok "Retina off: the game at the display's points" seen "+set r_customWidth 1920 +set r_customHeight 1080" "$calls"
ok "Retina said by a game's window is the shared one" eval 'q set quakelive retina on >/dev/null && grep -qx "retina=on" "$S/settings/shared.conf" && ! grep -q retina "$S/settings/quakelive.conf" 2>/dev/null'
ok "Quake Live at 125" eval 'q set quakelive fps 125 >/dev/null; : >"$calls"; q play quakelive >/dev/null; seen "+set com_maxfps 125" "$calls"'

# --- a warm start: a second game of a running session ---------------------------------------------
print -r -- "the first game's lines" >"$QOM_ROOT/logs/wine.log"
QOM_TEST_RUNNING="session steam quakelive" q play quake4 >/dev/null
ok "a second game leaves the session's log" grep -q "the first game's lines" "$QOM_ROOT/logs/wine.log"
ok "a game that runs is not started twice" has "$(QOM_TEST_RUNNING="session steam quake4" q play quake4)" "@done running"
q play quake4 >/dev/null
ok "a cold start begins a new log" eval '! grep -q "the first game" "$QOM_ROOT/logs/wine.log" && grep -q "the first game" "$QOM_ROOT/logs/wine.log.1"'

# --- Steam's life ------------------------------------------------------------------------------
R="session steam"
ok "stop is the windows' word for it, and asks the same" has "$(QOM_TEST_RUNNING="$R quake4" q stop || true)" "@confirm Quake 4 is running. Quit Steam anyway?"
ok "quit Steam with a game running asks" has "$(QOM_TEST_RUNNING="$R quake4" q quit-steam || true)" "@confirm Quake 4 is running. Quit Steam anyway?"
ok "after a game: kept while another game runs" has "$(QOM_TEST_RUNNING="$R quakelive" q quit-steam auto)" "@done kept game"
q app-open pack $$ >/dev/null
q app-open quake4 $$ >/dev/null
ok "status: the apps that are open" line "$(q status)" "apps_open=pack quake4"
ok "an app closes and another is open: Steam stays" has "$(QOM_TEST_RUNNING="$R" q app-close quake4)" "@done kept app"
q set quitsteam off >/dev/null
ok "after a game, an app open: kept when the setting says so" has "$(QOM_TEST_RUNNING="$R" q after-game quake4)" "@done kept setting"
ok "the last app closes while a game runs: Steam stays for the game" has "$(QOM_TEST_RUNNING="$R quakelive" q app-close pack)" "@done kept game"
: >"$calls"
ok "that game ends with no app open: Steam quits, whatever the setting" has "$(QOM_TEST_RUNNING="$R" q after-game quakelive)" "@done quit"
ok "by Steam's own shutdown" seen "steam.exe -shutdown" "$calls"
q app-open pack $$ >/dev/null
q app-open quake4 999999999 >/dev/null
ok "the last app closes: Steam quits whatever the setting (an app that crashed does not count)" has "$(QOM_TEST_RUNNING="$R" q app-close pack)" "@done quit"
q set quitsteam on >/dev/null
q app-open pack $$ >/dev/null
ok "after a game, an app open, the setting on: Steam quits" has "$(QOM_TEST_RUNNING="$R" q after-game quake4)" "@done quit"
ok "a game that never came, an app open: only its tidying, Steam is left to the player" has "$(QOM_TEST_RUNNING="$R" q after-game quake4 never)" "@done kept app"
sed -i.bak 's/"4"/"1026"/' "$steam/steamapps/appmanifest_282440.acf"
ok "kept while Steam downloads" has "$(QOM_TEST_RUNNING="$R" q quit-steam auto)" "@done kept downloading"
ok "also when the last app closes" has "$(QOM_TEST_RUNNING="$R" q app-close pack)" "@done kept downloading"
ok "and asked about by hand" has "$(QOM_TEST_RUNNING="$R" q quit-steam || true)" "@confirm Steam is downloading"
sed -i.bak 's/"1026"/"4"/' "$steam/steamapps/appmanifest_282440.acf"
mkdir "$S/.lock"; print -r -- $$ >"$S/.lock/pid"
ok "another command at work: the rule waits its turn without an error" has "$(QOM_TEST_RUNNING="$R" q quit-steam auto)" "@done kept busy"
rm -rf "$S/.lock"
ok "nothing to quit without a session" has "$(q quit-steam auto)" "@done none"
ok "Steam's window" eval ': >"$calls"; q steam >/dev/null; seen "steam.exe -cef-disable-gpu steam://open/main" "$calls"'

# --- a native game's copy in Steam -----------------------------------------------------------------
ok "status: Steam has no copy of Quake" line "$(q status quake)" "copy=none"
: >"$calls"
out=$(q steam-copy quake)
ok "steam-copy: the shared steps, then the game's page in Steam" eval 'has "$out" "@step 5 5 Quake, in Steam" && seen "steam.exe -cef-disable-gpu steam://install/2310" "$calls"'
ok "steam-copy: with the session's environment" env_clean
seen StateFlags "$steam/steamapps/appmanifest_2310.acf"
out=$(q status quake)
ok "status: Steam downloads the copy, with its counters" eval 'line "$out" "copy=downloading" && line "$out" "copy_bytes=250" && line "$out" "copy_total=1000"'
ok "status: the game itself has no data yet" line "$out" "game=none"
sed -i.bak 's/"1026"/"4"/' "$steam/steamapps/appmanifest_2310.acf"
ok "status: the copy is there" line "$(q status quake)" "copy=ok"
ok "steam-copy is not for a Windows game" has "$(q steam-copy quake4 || true)" "@error Quake 4 is installed with: install quake4"
rm -f "$steam/steamapps/appmanifest_2310.acf" "$steam/steamapps/appmanifest_2310.acf.bak"

# --- the native games ----------------------------------------------------------------------------
out=$(q status)
ok "status: Quake has no data" line "$out" "quake_game=none"
ok "status: its bundle is in the app" line "$out" "quake_bundle=yes"
ok "play without data is refused" has "$(q play quake || true)" "@error Quake has no data yet."
ok "import: the free data, fetched by the game's own script from the stand-in for nQuake's files" has "$(q import quake free)" "@done free"
ok "import: the shareware pak is the fetched one, in the shared folder" cmp -s "$S/games/quake/nquake/id1/pak0.pak" "$box/nquake/files/qsw106/ID1/PAK0.PAK"
ok "import: the choice is written, the gate of the bundle's first-start window" grep -qx free "$S/games/quake/source"
ok "status: the source is the game script's record" line "$(q status quake)" "source=free"
ok "the backend keeps no second record of it" eval '! grep -q "^data=" "$S/settings/quake.conf" 2>/dev/null'
mkdir -p "$box/owned/ID1"; pak "$box/owned/ID1/PAK1.PAK" maps/e2m1.bsp maps/e4m8.bsp
ok "import: a folder with pak1.pak, whatever its case" has "$(q import quake "$box/owned")" "@done full"
ok "import: the free data again, over the whole game: it is the free game then, the owner's file kept" eval '[[ "$(q import quake free)" == *"@done free" && ! -e "$S/games/quake/nquake/id1/pak1.pak" && -f "$S/games/quake/data/pak1.pak" ]]'
ok "import: no pak1.pak there, in the game script's own words" has "$(q import quake "$box/res" || true)" "@error No pak1.pak in that folder."
mkdir -p "$box/notfull"; pak "$box/notfull/pak1.pak" maps/other.bsp
ok "import: a pak1.pak that is not the whole game's" has "$(q import quake "$box/notfull" || true)" "@error That pak1.pak is not the full game's."
ok "import: Steam's copy is not there" has "$(q import quake steam || true)" "@error Steam's Quake is not installed in the bottle"
rm -f "$S/games/quake/source"
ok "data without a choice is no data: the bundle would show its first-start window" eval 'line "$(q status quake)" "game=none" && has "$(q play quake || true)" "@error Quake has no data yet."'
q import quake "$box/owned" >/dev/null
out=$(q play quake)
ok "play Quake: through Launch Services, the bundle inside the app" seen "open -n -a $box/res/Games/ezQuake.app --env QOM_GAME_DIR=$S/games/quake --env QOM_LOGS=$QOM_ROOT/logs --env QL_WORK=$S --env QL_DOWNLOADS=$QOM_ROOT/downloads" "$box/open.log"
out=$(q install quake2)
G2="$S/games/quake2"
ok "install a native game: its free data" eval 'has "$out" "@step 1 1 Quake II'"'"'s free data" && [[ -f "$G2/demo/baseq2/pak0.pak" ]]'
ok "Quake II: the link to the data in use is the demo" eval '[[ "$(readlink "$G2/data/current")" == "$G2/demo" ]]'
ok "status: the demo" line "$(q status)" "quake2_game=free"
ok "status: the source that was chosen" line "$(q status quake2)" "source=free"
ok "status: no progress lines when nothing runs" hasnt "$(q status quake2)" "import_bytes="
ok "import Quake II: a folder without the game is refused, in the script's words" has "$(q import quake2 "$box/res" || true)" "@error No pak0.pak in that folder."
ok "import Quake II: the refusal leaves the demo in use" line "$(q status quake2)" "game=free"
sized "$box/owned2/BASEQ2/PAK0.PAK" $Q2FULL; mkdir -p "$box/owned2/BASEQ2/players"; print x >"$box/owned2/BASEQ2/players/a"
ok "import Quake II: an owner's folder, whatever its case" has "$(q import quake2 "$box/owned2")" "@done full"
ok "import Quake II: the game files are copied in" test -f "$G2/data/imported/baseq2/players/a"
ok "import Quake II: the link is on the copy" eval '[[ "$(readlink "$G2/data/current")" == "$G2/data/imported" && -f "$G2/data/current/baseq2/pak0.pak" ]]'
ok "status: the folder" line "$(q status quake2)" "source=folder"
ok "import Quake II: Steam's copy is not there" has "$(q import quake2 steam || true)" "@error Steam's Quake II is not installed in the bottle."
sized "$steam/steamapps/common/Quake 2/baseq2/pak0.pak" $Q2FULL; sized "$steam/steamapps/common/Quake 2/rerelease/big.kpf" 5000
ok "status: Steam's files are there to bring in" line "$(q status quake2)" "steam_copy=yes"
ok "import Quake II: Steam's copy is copied in, the original's files only" eval 'has "$(q import quake2 steam)" "@done full" && [[ "$(readlink "$G2/data/current")" == "$G2/data/steam" && -f "$G2/data/steam/baseq2/pak0.pak" && ! -e "$G2/data/steam/rerelease" ]]'
mv "$steam/steamapps/common/Quake 2" "$steam/steamapps/common/Quake 2.away"
ok "Steam's copy gone from the bottle: the game keeps its own" eval 'line "$(q status quake2)" "game=full" && has "$(q play quake2)" "@done started"'
mv "$steam/steamapps/common/Quake 2.away" "$steam/steamapps/common/Quake 2"
ok "env: the three folders, and nothing written" eval 'rm -rf "$G2/home"; has "$(q env quake2)" "Q2_DATA=$G2/data/current" && [[ ! -e "$G2/home" ]]'
q play quake2 >/dev/null
ok "play Quake II: the data in use, the game's own home, the logs" seen "Q2PRO.app --env Q2_DATA=$G2/data/current --env Q2_HOME=$G2/home --env QOM_LOGS=$QOM_ROOT/logs --env Q2_WORK=$G2 --env Q2_STORE=$G2/data --env QL_WORK=$S --env QL_DOWNLOADS=$QOM_ROOT/downloads" "$box/open.log"
ok "play Quake II: the mouse and the zoom are in the game's home before it opens" grep -q '^set sensitivity 2.00$' "$G2/home/baseq2/quakeonmac.cfg"
# the script's own overrides in the backend's environment: the import, the state and the hand-over follow them together
export Q2_STORE="$box/other store" Q2_HOME="$box/other home" Q2_DATA="$box/not this"
ok "Q2_STORE: nothing is chosen there yet" line "$(q status quake2)" "game=none"
ok "Q2_STORE: the import goes there, and the state reads it there" eval 'has "$(q import quake2 free)" "@done free" && [[ -L "$Q2_STORE/current" ]] && line "$(q status quake2)" "source=free"'
: >"$box/open.log"; q play quake2 >/dev/null
ok "Q2_STORE, Q2_HOME: the bundle is handed those, and never the caller's Q2_DATA" seen "Q2PRO.app --env Q2_DATA=$Q2_STORE/current --env Q2_HOME=$Q2_HOME --env QOM_LOGS=$QOM_ROOT/logs" "$box/open.log"
ok "Q2_HOME: prepared there" test -f "$Q2_HOME/baseq2/quakeonmac.cfg"
unset Q2_STORE Q2_HOME Q2_DATA
ok "without them: the shared folder's own again" line "$(q status quake2)" "source=steam"
ok "a Windows game has nothing to import" has "$(q import quake4 steam || true)" "@error Quake 4 has nothing to import"
ok "no Wine was started for the native games" eval ': >"$calls"; q play quake >/dev/null; q status >/dev/null; [[ ! -s "$calls" ]]'

# --- an app with one game ------------------------------------------------------------------------
mkdir -p "$box/one/games"
cp "$box/res/qom.zsh" "$box/res/platform.zsh" "$box/res/common.zsh" "$box/res/q4-config.zsh" "$box/one/"
cp "$box/res/games/quake4.zsh" "$box/one/games/"
cp -R "$box/res/components" "$box/one/components"
out=$("$box/one/qom.zsh" status 2>&1)
ok "Quake 4's own app: one game" line "$out" "games=quake4"
ok "Quake 4's own app: the shared parts are already here" has "$out" $'engine=ok\ncomponents=ok'
ok "Quake 4's own app: Quake Live is not its" has "$("$box/one/qom.zsh" play quakelive 2>&1 || true)" "@error Quake Live is not part of this app."
ok "Quake 4's own app: but a running Quake Live keeps Steam" has "$(QOM_TEST_RUNNING="$R quakelive" "$box/one/qom.zsh" quit-steam auto 2>&1)" "@done kept game"

# --- a look at a folder, and the game script's own account ------------------------------------------
# (check writes nothing: not the choice, not the game folder, not a log, not a lock. Its lines are
# the game script's, unchanged; so are source's.)
snapshot() { ( cd "$QOM_ROOT" && { find . -type f -exec cksum {} + ; find . -type d -o -type l; } | LC_ALL=C sort | cksum ); }
q1_own() { env QL_WORK="$S" QL_DOWNLOADS="$QOM_ROOT/downloads" QL_LOGS="$QOM_ROOT/logs" QOM_LOGS="$QOM_ROOT/logs" QOM_GAME_DIR="$S/games/quake" "$box/res/q1.zsh" "$@" 2>/dev/null; }
q2_own() { env -u Q2_DATA QL_WORK="$S" QL_DOWNLOADS="$QOM_ROOT/downloads" QL_LOGS="$QOM_ROOT/logs" QOM_LOGS="$QOM_ROOT/logs" Q2_WORK="$S/games/quake2" \
  Q2_STORE="${Q2_STORE:-$S/games/quake2/data}" Q2_HOME="${Q2_HOME:-$S/games/quake2/home}" Q2_APP="$box/res/Games/Q2PRO.app" "$box/res/q2.zsh" "$@" 2>/dev/null; }
three() { grep -E '^(folder|folder_state|folder_message)=' || true; }
before=$(snapshot)
out=$(q check quake folder "$box/owned")
ok "check quake: the whole game's folder" eval 'line "$out" "folder_state=ok" && line "$out" "folder=$box/owned"'
ok "check quake: three lines, the game script's own" eval '[[ "$out" == "$(q1_own check folder "$box/owned" | three)" && "$(print -r -- "$out" | wc -l | tr -d " ")" == 3 ]]'
out=$(q check quake folder "$box/notfull"; print -r -- "exit $?")
want="folder_message=That pak1.pak is not the full game's."
ok "check quake: a pak1.pak that is not the whole game's, said and no error" eval 'line "$out" "folder_state=missing" && line "$out" "$want" && line "$out" "exit 0"'
ok "check quake: a folder without the file" line "$(q check quake folder "$box/res")" "folder_message=No pak1.pak in that folder."
out=$(q check quake2 folder "$box/owned2")
ok "check quake2: three lines, the game script's own" eval '[[ -n "$out" && "$out" == "$(q2_own check folder "$box/owned2" | three)" && "$(print -r -- "$out" | wc -l | tr -d " ")" == 3 ]]'
ok "check quake2: a folder without the game, said and no error" eval 'out=$(q check quake2 folder "$box/res"; print -r -- "exit $?"); has "$out" "folder_state=" && hasnt "$out" "folder_state=ok" && line "$out" "exit 0"'
ok "check wrote nothing: the choices, the game folders, the logs, the notes are as they were" eval '[[ "$(snapshot)" == "$before" ]]'
ok "check is for the native games" has "$(q check quake4 folder "$box/owned" || true)" "@error Quake 4 is a Windows game"
ok "check wants a whole path" has "$(q check quake folder owned || true)" "@error usage: check quake folder"
out=$(q source quake)
ok "source quake: the game script's own lines" eval '[[ "$out" == "$(q1_own source)" ]] && line "$out" "ready=1" && line "$out" "source=folder"'
ok "source quake2: the game script's own lines" eval 'out=$(q source quake2); [[ -n "$out" && "$out" == "$(q2_own source)" ]]'
ok "source wrote nothing either" eval '[[ "$(snapshot)" == "$before" ]]'

# --- a cancel while a game's own script runs ---------------------------------------------------------
# (the game's file runs its script with the output sent to the log; the window still has to be
# told "Cancelled", the script has to end, and the lock has to go)
mkdir -p "$box/slow"
cp -R "$box/res/." "$box/slow/"
printf '#!/bin/sh\necho "a long step begins"\nexec sleep 60\n' >"$box/slow/q1.zsh"; chmod +x "$box/slow/q1.zsh"
"$box/slow/qom.zsh" import quake free >"$box/slow.out" 2>/dev/null &
slow=$!
for i in {1..40}; do grep -q "a long step begins" "$QOM_ROOT/logs/install.log" 2>/dev/null && break; sleep 0.1; done
began=$SECONDS
kill -TERM $slow   # (to the backend alone, not to its process group: the harder case)
wait $slow 2>/dev/null && code=0 || code=$?
ok "a cancel during a game's script: the window is told" grep -qx "@error Cancelled" "$box/slow.out"
ok "a cancel during a game's script: the command ends as cancelled, and at once" eval '[[ "$code" == 130 ]] && (( SECONDS - began < 10 ))'
sleep 0.5
ok "a cancel during a game's script: the script's step is ended" eval '! kill -0 $slow 2>/dev/null && [[ -z "$(ps -axww -o ppid=,command= | grep -E "^ *($slow|1) +sleep 60\$" || true)" ]]'
ok "a cancel during a game's script: the lock is gone" test ! -e "$S/.lock"
ok "an error's line goes to the window too, whatever the shell's output is at that moment" has "$(q import quake "$box/res" || true)" "@error No pak1.pak in that folder."

# --- uninstall one game --------------------------------------------------------------------------
ok "uninstall is refused under Steam" has "$(QOM_TEST_RUNNING="$R" q uninstall quake4 || true)" "@error Quit Steam first"
out=$(q uninstall quake4)
ok "uninstall Quake 4: done, games are left" eval '[[ "$out" == *"@done" && "$out" != *"@done last"* ]]'
ok "uninstall Quake 4: its folder and Steam's record are gone" test ! -e "$steam/steamapps/common/Quake 4" -a ! -e "$steam/steamapps/appmanifest_2210.acf"
ok "uninstall Quake 4: the configs are kept, with their folders" eval '[[ -n "$(print -r -- "$S"/backups/quake4-configs.*/q4max/Quake4Config.cfg(N))" ]]'
ok "uninstall Quake 4: Quake Live and Steam are as they were" test -f "$steam/steamapps/common/Quake Live/quakelive_steam.exe" -a -f "$steam/steam.exe"

# --- a QL on Mac 0.1.0 install is moved ------------------------------------------------------------
export QOM_ROOT="$box/root2"
S="$QOM_ROOT/support" U="$QOM_ROOT/support/engine/lib/wine/aarch64-unix"
steam="$S/bottle/drive_c/Program Files (x86)/Steam" calls="$S/calls.log"
old="$QOM_ROOT/old/QL on Mac"
osteam="$old/bottle/drive_c/Program Files (x86)/Steam"
mkdir -p "$osteam/steamapps/common/Quake Live" "$osteam/config" "$old/engine" "$QOM_ROOT/old/cache"
print -r -- "the old registry" >"$old/bottle/system.reg"; : >"$old/bottle/user.reg"; print -r -- on >"$old/bottle/.ql-retina"
print -r -- 1794897899 >"$old/bottle/.update-timestamp"   # (the same engine's date: Wine would not update by itself)
: >"$osteam/steam.exe"; : >"$osteam/steamapps/common/Quake Live/quakelive_steam.exe"; print -r -- "his login" >"$osteam/config/loginusers.vdf"
printf '"AppState"\n{\n\t"StateFlags"\t\t"4"\n}\n' >"$osteam/steamapps/appmanifest_282440.acf"
printf 'fps=125\nretina=off\nquitsteam=off\nsteambg=on\n' >"$old/settings.conf"
cp "$box/engine.tar.xz" "$QOM_ROOT/old/cache/"
ok "status: an older install is seen" line "$(q status)" "old_ql=yes"
mkdir -p "$S/bottle"   # (what an install that was cancelled leaves)
ok "the move is refused beside a Wine session of any folder" has "$(QOM_TEST_RUNNING=other q move-ql || true)" "@error Quit Steam and the games first"
ok "and the old bottle is where it was" test -f "$old/bottle/system.reg"
out=$(q move-ql)
ok "move: four steps, done" eval '[[ "$out" == *"@step 4 4 Updating the Windows environment"*"@done" ]]'
ok "move: the bottle is the shared one, as it was" grep -q "the old registry" "$S/bottle/system.reg"
ok "move: Steam's login and the game went with it" test -f "$steam/config/loginusers.vdf" -a -f "$steam/steamapps/common/Quake Live/quakelive_steam.exe"
ok "move: an empty bottle folder was in the way and the bottle is not inside it" test ! -e "$S/bottle/bottle"
ok "move: nothing of the bottle is left behind" test ! -e "$old/bottle"
ok "move: a note in the old folder" test -s "$old/moved"
ok "move: the old engine is left for now" test -d "$old/engine"
ok "move: the frame cap went to Quake Live's settings" grep -qx "fps=125" "$S/settings/quakelive.conf"
ok "move: Retina and Steam's settings are shared" eval 'grep -qx "retina=off" "$S/settings/shared.conf" && grep -qx "quitsteam=off" "$S/settings/shared.conf"'
ok "move: the engine's archive came from the old cache" test -f "$QOM_ROOT/downloads/engine.tar.xz"
ok "move: the engine and the components are in" eval '[[ -f "$S/engine/.ql-engine" ]] && grep -q "mine other" "$U/winemac.so"'
ok "move: Wine updated the prefix on the new engine (its stamp taken away, then Wine's own start)" eval 'grep -q "| wineboot --init" "$calls" && [[ -s "$S/bottle/updated" ]]'
ok "move: never by wineboot -u, which would run the Run keys and start Steam" eval '! grep -q "wineboot -u" "$calls" && [[ ! -e "$S/bottle/run-keys" ]]'
ok "move: with the session's environment" env_clean
out=$(q status)
ok "after the move: Quake Live is installed" line "$out" "quakelive_game=ok"
ok "after the move: no older install is offered" line "$out" "old_ql=no"
ok "after the move: the settings" has "$out" "quakelive_fps=125"
ok "the move again: the engine and the update only" eval 'out=$(q move-ql); [[ "$out" == *"@done" && -f "$S/bottle/system.reg" ]]'
# another Mac: both a shared bottle and an unmoved old one
mkdir -p "$box/root3/support/bottle" "$box/root3/old/QL on Mac/bottle"
: >"$box/root3/support/bottle/system.reg"; : >"$box/root3/old/QL on Mac/bottle/system.reg"
ok "with a shared bottle already there nothing is moved" has "$(QOM_ROOT="$box/root3" q move-ql || true)" "@error The shared folder has a bottle already"
ok "and QL on Mac's bottle stays" test -f "$box/root3/old/QL on Mac/bottle/system.reg"
mkdir -p "$box/root4/support/bottle/drive_c" "$box/root4/old/QL on Mac/bottle"
: >"$box/root4/old/QL on Mac/bottle/system.reg"
ok "nor onto a bottle folder that has something in it" has "$(QOM_ROOT="$box/root4" q move-ql || true)" "@error The shared folder has a bottle already"
ok "and nothing was put inside it" test ! -e "$box/root4/support/bottle/bottle" -a -f "$box/root4/old/QL on Mac/bottle/system.reg"

# --- Quake 4 comes over from another bottle ---------------------------------------------------------
other="$box/other-bottle"
osteam="$other/drive_c/Program Files (x86)/Steam/steamapps"
mkdir -p "$osteam/common/Quake 4/q4max"
: >"$osteam/common/Quake 4/Quake4.exe"; print -r -- 'seta name "his"' >"$osteam/common/Quake 4/q4max/Quake4Config.cfg"
printf '"AppState"\n{\n\t"StateFlags"\t\t"4"\n}\n' >"$osteam/appmanifest_2210.acf"
ok "adopt is refused beside a Wine session" has "$(QOM_TEST_RUNNING=other q adopt quake4 "$other" || true)" "@error Quit Steam and the games first"
ok "adopt: no game in that bottle" has "$(q adopt quake4 "$box/root3/support/bottle" || true)" "@error No Quake 4 in that bottle"
ok "adopt: done" has "$(q adopt quake4 "$other")" "@done"
ok "adopt: the game with the player's config" grep -q 'seta name "his"' "$steam/steamapps/common/Quake 4/q4max/Quake4Config.cfg"
ok "adopt: Steam's record of it" line "$(q status)" "quake4_game=ok"
ok "adopt: the other bottle keeps its own" test -f "$osteam/common/Quake 4/Quake4.exe" -a -f "$osteam/appmanifest_2210.acf"
ok "adopt again is refused" has "$(q adopt quake4 "$other" || true)" "@error Quake 4 is in the shared bottle already"

# --- everything goes ------------------------------------------------------------------------------
ok "uninstall Quake Live, then Quake 4: the last one is said" eval 'q uninstall quakelive >/dev/null; [[ "$(q uninstall quake4)" == *"@done last" ]]'
q adopt quake4 "$other" >/dev/null
mkdir -p "$S/games/quake/nquake/qw"; print -r -- "his binds" >"$S/games/quake/nquake/qw/config.cfg"
out=$(q uninstall everything)
ok "uninstall everything: done" has "$out" "@done"
ok "uninstall everything: a Windows game's configs are kept" eval '[[ -n "$(print -r -- "$S"/backups/everything.*/quake4/q4max/Quake4Config.cfg(N))" ]]'
ok "uninstall everything: a native game's folder is kept whole" eval '[[ -n "$(print -r -- "$S"/backups/everything.*/quake/nquake/qw/config.cfg(N))" ]]'
ok "uninstall everything: the engine and the bottle are gone" test ! -e "$S/engine" -a ! -e "$S/bottle"
ok "uninstall everything: the backups stay" test -d "$S/backups"
ok "status afterwards: nothing" line "$(q status)" "engine=none"

ok "nothing of it asked for Python, Perl or shasum: the backend, the games' files and their scripts ran without" test ! -e "$box/python-was-called"
[[ ! -e "$box/python-was-called" ]] || sort "$box/python-was-called" | uniq -c | head -5

print -r -- "$pass checks passed, $failed failed"
(( failed == 0 )) || exit 1
