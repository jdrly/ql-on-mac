#!/bin/zsh
# Which hand-over from a first-start window to the game keeps macOS's game label? Builds a test
# bundle around an ezQuake that is already built and starts it several ways WITHOUT A GAME WINDOW
# (SDL's dummy video driver), reading what macOS's game policy daemon logged for each start.
#
#   handover-test.zsh <folder with a built ezQuake.app and nquake> [scratch folder] [test | prepare]
#
# The folder is a Q1_DIR of scripts/q1.zsh (work/q1). It is only read: the app's two binaries and
# the game folder are copied (APFS clones) into the scratch folder.
#
# The two modes never share a folder or a bundle. prepare makes QuakeHandover.app in
# /tmp/qom-handover, for a person; test makes HandoverRuns.app in /tmp/qom-handover-runs, and to
# it a process of QuakeHandover.app is a game somebody plays: it waits for it, never ends it, and
# refuses a scratch folder that holds a prepared bundle.
#
# test (the default). What is on the display: the plain test window, 300x150 in the top left
# corner, not activated, for about two seconds a run. No sound, no game window, nothing takes the
# keyboard.
#
# prepare: builds the same bundle and starts nothing. It is then for a person to open: the window
# in the middle of the screen, Play, the game fullscreen with sound and Metal's HUD (which says
# whether Game Mode is on); opened again it goes to the game at once, and with Option held the
# window comes back. That is what no run without a person shows: the game's own window after the
# hand-over, Game Mode on, and the Option key.
#
# Not beside a running game: the script waits for three minutes without one, holds the build lock
# for its whole run, and ends its own processes when a game starts.
set -uo pipefail
here="${0:A:h}"
FROM="${1:?the folder with ezQuake.app and nquake (a Q1_DIR)}"
MODE="${3:-test}"
[[ "$MODE" == test || "$MODE" == prepare ]] || { print -r -- "the third argument is test or prepare"; exit 2; }
if [[ "$MODE" == prepare ]]; then
  T="${2:-/tmp/qom-handover}" NAME=QuakeHandover ID=cz.jandrly.quakeonmac.handovertest
else
  T="${2:-/tmp/qom-handover-runs}" NAME=HandoverRuns ID=cz.jandrly.quakeonmac.handoverruns
  [[ ! -e "$T/QuakeHandover.app" ]] || { print -r -- "$T holds the bundle prepared for a person: the runs take another folder"; exit 2; }
fi
APP="$T/$NAME.app"
OUT="$T/result.txt"
LOCK=/tmp/quake-on-mac.build.lock
LSR=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
mkdir -p "$T"; : >"$OUT"
say() { print -r -- "$*" | tee -a "$OUT"; }

# a game of anybody's (not this mode's own bundle; the prepared bundle is a person's game to the runs)
games() {
  ps -axww -o command= | grep -i -E '[\\/](quakelive_steam|quake4|quake2|q2pro|ezquake)(\.exe)?( |$)|Q2PRO\.app/Contents/MacOS|QuakeHandover\.app/Contents/MacOS' |
    grep -v -E "grep|$NAME\.app/Contents/MacOS" || true
}
mine() { pgrep -f "$NAME\\.app/Contents/MacOS" 2>/dev/null || true; }
end_mine() { local p=($(mine)); (( $#p )) && kill $p 2>/dev/null; sleep 1; p=($(mine)); (( $#p )) && kill -9 $p 2>/dev/null; return 0; }

# three minutes without a game, then the lock. HANDOVER_NO_WAIT=1 (prepare only, on the
# orchestrator's word): no wait, as long as no game runs but the workers' own off-screen ones
# (those are started from /tmp), and the lock as soon as it is free.
if [[ "${HANDOVER_NO_WAIT:-}" == 1 && "$MODE" == prepare ]]; then
  theirs="$(games | grep -v -E '^(/private)?/tmp/' || true)"
  [[ -z "$theirs" ]] || { say "a game runs: not now. $theirs"; exit 3; }
  waited=0
  until mkdir "$LOCK" 2>/dev/null; do waited=$((waited + 2)); (( waited > 300 )) && { say "the build lock stayed taken for 5 minutes"; exit 3; }; sleep 2; done
else
  quiet=0; waited=0
  while (( quiet < 180 )); do
    if [[ -n "$(games)" || -d "$LOCK" ]]; then quiet=0; else quiet=$((quiet + 5)); fi
    waited=$((waited + 5)); (( waited > 5400 )) && { say "gave up waiting after 90 minutes"; exit 3; }
    sleep 5
  done
  mkdir "$LOCK" 2>/dev/null || { say "the build lock was taken in that second: not run"; exit 3; }
fi
trap 'end_mine; rmdir "$LOCK" 2>/dev/null' EXIT INT TERM
say "the lock taken at $(date '+%H:%M:%S')"

# the bundle
rm -rf "$APP" "$T/nquake" "$T/home" "$T/gate" "$T/Outer.app" "$T/handed over" "$T/handed logs"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Frameworks" "$APP/Contents/Resources"
cp -c "$FROM/ezQuake.app/Contents/MacOS/ezQuake" "$APP/Contents/MacOS/ezQuake" || exit 1
cp -c "$FROM/ezQuake.app/Contents/Frameworks/libglmt.dylib" "$APP/Contents/Frameworks/libglmt.dylib" || exit 1
cp -c -R "$FROM/nquake" "$T/nquake" || exit 1
cc -O2 -arch arm64 -mmacosx-version-min=11.0 -Wall -Wextra -o "$APP/Contents/MacOS/quake" "$here/../applauncher.c" || { say "the launcher does not compile"; exit 1; }
clang -fobjc-arc -O2 -arch arm64 -mmacosx-version-min=11.0 -Wall -Wextra -I"$here/.." -framework Cocoa \
  -o "$APP/Contents/MacOS/handover" "$here/handover.m" || { say "the window does not compile"; exit 1; }
cat >"$APP/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key><string>$NAME</string>
	<key>CFBundleIdentifier</key><string>$ID</string>
	<key>CFBundleExecutable</key><string>quake</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>0</string>
	<key>CFBundleVersion</key><string>0</string>
	<key>LSMinimumSystemVersion</key><string>26.0</string>
	<key>LSApplicationCategoryType</key><string>public.app-category.action-games</string>
	<key>LSSupportsGameMode</key><true/>
	<key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
EOF
# (as scripts/q1.zsh writes ezQuake.app's, with the window, the gate and Metal's HUD added: the
# game's folder and the logs' are the caller's, QOM_GAME_DIR and QOM_LOGS, else the scratch folder)
print -r -- "run ezQuake
env QOM_GAME_DIR=$T
env QOM_LOGS=$T
env GLMT_PRESENT=async
env GLMT_STATS=1000
env GLMT_LOG=\${QOM_LOGS}/glmt.log
env SDL_VIDEO_MAC_FULLSCREEN_SPACES=1
env MTL_HUD_ENABLED=1
env HANDOVER_GATE=\${QOM_GAME_DIR}/gate
env HANDOVER_LOG=\${QOM_LOGS}/handover.log
home \${QOM_GAME_DIR}/home
log \${QOM_LOGS}/game.log
window handover
gate \${QOM_GAME_DIR}/gate
need \${QOM_GAME_DIR}/nquake/id1/pak0.pak|no game data in the test's folder
arg -basedir
arg \${QOM_GAME_DIR}/nquake
arg +set
arg vid_fullscreen
arg 1
arg +set
arg vid_usedesktopres
arg 1
arg-alone +menu_main" >"$APP/Contents/Resources/launcher.conf"
codesign --force --sign - "$APP/Contents/Frameworks/libglmt.dylib" "$APP/Contents/MacOS/ezQuake" "$APP/Contents/MacOS/handover" "$APP/Contents/MacOS/quake" 2>/dev/null
codesign --force --sign - "$APP" 2>/dev/null
codesign -v --deep "$APP" 2>&1 | head -2 | tee -a "$OUT"
say "built $APP"
if [[ "$MODE" == prepare ]]; then
  rm -f "$T/gate" "$T/handover.log" "$T/game.log" "$T/glmt.log"
  say "prepared at $(date '+%H:%M:%S'): nothing was started. For a person:
  1. open $APP
     a window in the middle of the screen: press \"Play: exec\". The game comes up fullscreen in its
     menu, with Metal's HUD in a corner: does it say Game Mode on? Quit the game from its menu.
  2. open $APP   again: the game at once, no window.
  3. hold Option and open it: the window again.
  $T/handover.log, game.log and glmt.log have what happened."
  exit 0
fi

# run <name> <seconds> <env pairs...>: one start through Launch Services, then what macOS made of it.
# OPEN_APP is the bundle that is opened (default: the test's), L the folder its logs are in.
OPEN_APP="$APP" L="$T"
run() {
  local name="$1" secs="$2"; shift 2
  local e=() pair start
  [[ -z "$(games)" ]] || { say "a game started: no more runs"; exit 4; }
  for pair in SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy GLMT_SDL_OFFSCREEN=1 GLMT_STATS=0 MTL_HUD_ENABLED=0 HANDOVER_CORNER=1 HANDOVER_AUTOPLAY=2 "$@"; do
    e+=(--env "$pair")
  done
  mkdir -p "$L"; : >"$L/handover.log"; : >"$L/game.log"; rm -f "$L/glmt.log"
  say ""
  say "=== $name ($(date '+%H:%M:%S')): $*"
  start="$(date '+%Y-%m-%d %H:%M:%S')"
  open -g -n -a "$OPEN_APP" $e --args -nosound +set cfg_save_onquit 0
  local i
  for (( i = 0; i < secs; i++ )); do
    sleep 1
    [[ -z "$(games)" ]] || { say "a game started: this run is ended"; end_mine; exit 4; }
  done
  say "--- processes of the bundle after $secs s:"
  ps -axww -o pid=,ppid=,etime=,command= | grep "$NAME\.app/Contents/MacOS" | grep -v grep | cut -c1-190 | tee -a "$OUT"
  say "--- apps registered under the bundle's id: $(lsappinfo list 2>/dev/null | grep -c "bundleID=\"$ID\"")   front app: $(lsappinfo info -only bundleid "$(lsappinfo front 2>/dev/null)" 2>/dev/null | tr -d '\n')"
  say "--- the window's own notes:"
  cat "$L/handover.log" | tee -a "$OUT"
  say "--- the game: $(grep -c '' "$L/game.log" 2>/dev/null) lines of output; glmt: $(grep -E 'built for|backend' "$L/glmt.log" 2>/dev/null | tr '\n' ';')"
  say "--- the game's start line: $(grep '^=== ' "$L/game.log" 2>/dev/null | tail -1 | cut -c1-260)"
  say "--- macOS's game policy daemon:"
  /usr/bin/log show --start "$start" --style compact --predicate 'process == "gamepolicyd" AND (category == "Common" OR category == "Policy")' 2>/dev/null |
    grep -v '^Timestamp\|^====' | grep -v 'Optional("wine")' | sed 's/ Df gamepolicyd\[[0-9a-f:]*\] \[com.apple.gamepolicyd:/ [/' |
    awk '/still alive after exit/ { kept++; next } { print } END { if (kept) print "   (and " kept " lines: pid still alive after exit, process likely exec'"'"'d a new binary. Keeping ... tracked)" }' | cut -c1-230 | tee -a "$OUT"
  end_mine
  sleep 3
}

# (the window makes the gate file when play is pressed, so each run sets it first)
touch "$T/gate"
run "0. gate open: the launcher becomes the game at once (as ezQuake.app today)" 8
rm -f "$T/gate"
run "1. gate closed: window, then exec in place" 11 HANDOVER=exec
rm -f "$T/gate"
run "2. gate closed: window, then the bundle reopened through Launch Services" 12 HANDOVER=reopen
rm -f "$T/gate"
run "3. gate closed: window, then the launcher as a child process" 11 HANDOVER=spawn
touch "$T/gate"
run "4. gate open and APPLAUNCHER_WINDOW (what Option does): window, then exec in place" 11 HANDOVER=exec APPLAUNCHER_WINDOW=1
rm -f "$T/gate"

# 5. as the platform's backend opens a native game (scripts/qom.zsh play): open -n -a with the
# folders in --env, here with spaces in them as the shared folder has. Does Launch Services carry
# such a value whole? The game's start line has -basedir.
H="$T/handed over/Quakes on Mac/games/quake"
mkdir -p "$H"; cp -c -R "$T/nquake" "$H/nquake" || exit 1
L="$T/handed logs/Quakes on Mac"
touch "$H/gate"
run "5. opened as the backend does, the folders handed over with spaces in them (gate open)" 8 "QOM_GAME_DIR=$H" "QOM_LOGS=$L"
rm -f "$H/gate"
run "6. the same, gate closed: window, then exec in place" 11 "QOM_GAME_DIR=$H" "QOM_LOGS=$L" HANDOVER=exec
L="$T"

# 7. the bundle inside another app (an app carries its games in Contents/Resources/Games): is a
# nested bundle, opened by its path, taken for a game?
OUTER="$T/Outer.app"
mkdir -p "$OUTER/Contents/MacOS" "$OUTER/Contents/Resources/Games"
print -r -- '<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
	<key>CFBundleName</key><string>Outer</string>
	<key>CFBundleIdentifier</key><string>cz.jandrly.quakeonmac.handoverouter</string>
	<key>CFBundleExecutable</key><string>outer</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleVersion</key><string>0</string>
</dict></plist>' >"$OUTER/Contents/Info.plist"
print -r -- '#!/bin/sh'$'\n''exit 0' >"$OUTER/Contents/MacOS/outer"; chmod +x "$OUTER/Contents/MacOS/outer"   # (never started)
cp -c -R "$APP" "$OUTER/Contents/Resources/Games/$NAME.app" || exit 1
OPEN_APP="$OUTER/Contents/Resources/Games/$NAME.app"
touch "$T/gate"
run "7. the bundle nested in another app, opened by its path (gate open)" 8
rm -f "$T/gate"
run "8. the nested bundle, gate closed: window, then exec in place" 11 HANDOVER=exec
rm -f "$T/gate"
"$LSR" -u "$OPEN_APP" >/dev/null 2>&1
"$LSR" -u "$OUTER" >/dev/null 2>&1
OPEN_APP="$APP"

"$LSR" -u "$APP" >/dev/null 2>&1
say ""
say "done at $(date '+%H:%M:%S'); the bundles are taken out of Launch Services again"
