#!/bin/zsh
# The backend as the Quake Live app carries it (qom.zsh, platform.zsh, common.zsh,
# games/quakelive.zsh and the components, nothing of another game), in a sandbox on any machine:
# everything its window asks of it, what the app before it (0.1.0, app/src/qlom.zsh) gave its
# window, and the move of that app's files into the shared folder at the new one's first start.
# The stand-ins are scripts/test-platform.zsh's: a Wine that only pretends, no real Steam, every
# folder under the box.
#
#   scripts/test-ql-app.zsh [folder]      default: work/ql-app-sandbox
#
# Not covered here: a real prefix moved, Steam signing in from a moved bottle, the game itself,
# the window.
set -euo pipefail
setopt extended_glob
repo="${0:A:h:h}"
box="${1:-$repo/work/ql-app-sandbox}"
[[ "$box" == /* ]] || box="$PWD/$box"
QOM_TEST_SANDBOX_ONLY=1 "$repo/scripts/test-platform.zsh" "$box" >/dev/null
box="${box:A}"

# the app's own set, flat, as its bundle has it in Contents/Resources
BUNDLE_SET=(qom.zsh platform.zsh common.zsh games/quakelive.zsh)
mkdir -p "$box/ql/games"
for f in $BUNDLE_SET; do cp "$repo/scripts/$f" "$box/ql/$f"; done
cp -R "$box/res/components" "$box/ql/components"

export PATH="$box/nopython:$PATH"
export QOM_ROOT="$box/root" QOM_TEST_ENGINE="$box/engine.tar.xz" QOM_TEST_STEAM="$box/SteamSetup.exe"
export QOM_DISPLAY="3840x2160 1920x1080" QL_FOCUS=0
unset QOM_SHARED QOM_COMPONENTS QOM_BUNDLES QOM_TEST_RUNNING QOM_CONFIRMED QL_WORK QL_ENGINE QL_DOWNLOADS QL_LOGS
q() { "$box/ql/qom.zsh" "$@" 2>&1; }
S="$QOM_ROOT/support" U="$QOM_ROOT/support/engine/lib/wine/aarch64-unix"
steam="$S/bottle/drive_c/Program Files (x86)/Steam"
calls="$S/calls.log"

pass=0 failed=0
trap 'print -r -- "STOPPED at line $LINENO: a command of the test failed ($pass checks passed, $failed failed before it)"' ZERR
ok() { # <what> <command...>
  local what=$1; shift
  if "$@" >/dev/null 2>&1; then pass=$((pass + 1)); else failed=$((failed + 1)); print -r -- "FAIL: $what"; fi
}
has() { [[ "$1" == *"$2"* ]]; }
hasnt() { [[ "$1" != *"$2"* ]]; }
line() { [[ $'\n'"$1"$'\n' == *$'\n'"$2"$'\n'* ]]; }
seen() { local i; for i in {1..50}; do grep -q -F -- "$1" "$2" 2>/dev/null && return 0; sleep 0.1; done; return 1; }
settle() { sleep 0.4; }
# every Wine and glmt variable a session may have: nothing else, and nothing for one game
env_clean() {
  local wanted="GLMT_LOG=$QOM_ROOT/logs/glmt-%p.log GLMT_PRESENT=async WINEDEBUG=-all WINEDLLOVERRIDES=winemenubuilder.exe=d WINEMSYNC=1 WINEPREFIX=$S/bottle WINE_COMPATDB_FILE=$S/compatdb.rules WINE_GLMT_BATCH=1 WINE_GLMT_FULLSCREEN_SPACE=1 "
  [[ -s "$calls" && -z "$(grep -v '^wineserver ' "$calls" | grep -v -F -- "$wanted|" || true)" ]]
}

# --- the set ----------------------------------------------------------------------------------
out=$(q status)
ok "the set runs with Quake Live's file alone" line "$out" "games=quakelive"
ok "status before anything: nothing is there" eval 'line "$out" "engine=none" && line "$out" "bottle=none" && line "$out" "steam=none" && line "$out" "quakelive_game=none"'
ok "another game is not this app's" has "$(q play quake4 || true)" "@error"
ok "paths: the components beside the scripts" line "$(q paths)" "components=$box/ql/components"

# --- what 0.1.0's window read: every line of its status is in the new one's ---------------------
# (0.1.0's backend as its bundle has it, common.zsh beside it, asked in a sandbox of its own)
mkdir -p "$box/qlom-res"
cp "$repo/app/src/qlom.zsh" "$repo/scripts/common.zsh" "$box/qlom-res/"
old_status=$(QLOM_ROOT="$box/qlom" QLOM_TEST_ENGINE="$box/engine.tar.xz" QLOM_DISPLAY="3840x2160 1920x1080" zsh "$box/qlom-res/qlom.zsh" status 2>&1 || true)
old_keys=(${(f)"$(print -r -- "$old_status" | sed -n 's/^\([a-z_]*\)=.*/\1/p')"})
out=$(q status quakelive)
ok "0.1.0's status has its lines to compare with" eval '(( $#old_keys >= 20 ))'
for k in $old_keys; do
  ok "status quakelive has 0.1.0's line $k" eval '[[ $'"'"'\n'"'"'"$out" == *$'"'"'\n'"'"'"$k="* ]]'
done
ok "status quakelive: the lines the new window reads on top" eval 'line "$out" "old_ql=no" && line "$out" "wine_running=no" && line "$out" "kind=wine"'
ok "status quakelive: no line with a game's name in front" hasnt "$out" "quakelive_"
ok "status quakelive: no old folder where there never was one" hasnt "$out" "old_ql_folder="
ok "status: a Wine of another folder is said" line "$(QOM_TEST_RUNNING=other q status quakelive)" "wine_running=yes"
ok "status: and this folder's own session" eval 'out=$(QOM_TEST_RUNNING=session q status quakelive); line "$out" "wine_running=yes" && line "$out" "session=running"'

# --- install ----------------------------------------------------------------------------------
ok "play before install is refused" has "$(q play quakelive || true)" "@error Install first."
out=$(q install quakelive)
ok "install: five steps, the last the game in Steam" has "$out" "@step 5 5 Quake Live, in Steam"
ok "install: the engine's download says how far it is" has "$out" "@progress "
ok "install: done" has "$out" "@done"
ok "install: the components are in the engine" eval 'grep -q "mine one" "$U/winemac.so" && grep -qx "serial 1" "$S/engine/.components"'
ok "install: Steam on the game's page, without its GPU process" seen "steam.exe -cef-disable-gpu steam://install/282440" "$calls"
seen StateFlags "$steam/steamapps/appmanifest_282440.acf"
out=$(q status quakelive)
ok "status: the game downloads, bytes so far and in all" eval 'line "$out" "game=downloading" && has "$out" $'"'"'game_bytes=250\ngame_total=1000'"'"''
ok "play while the game downloads is refused" has "$(q play quakelive || true)" "@error Quake Live is not installed yet."
mkdir -p "$steam/steamapps/common/Quake Live"
: >"$steam/steamapps/common/Quake Live/quakelive_steam.exe"
sed -i.bak 's/"1026"/"4"/' "$steam/steamapps/appmanifest_282440.acf"
ok "status: the game is there" line "$(q status quakelive)" "game=ok"
: >"$calls"
ok "install again: done, and Wine not started (everything was there)" eval 'has "$(q install quakelive)" "@done" && settle && [[ ! -s "$calls" ]]'

# --- play -------------------------------------------------------------------------------------
out=$(q play quakelive)
ok "play: started" has "$out" "@done started"
ok "play: 250 fps, vsync off, the display's pixels" seen "-applaunch 282440 +set com_maxfps 250 +set r_swapInterval 0 +set r_fullscreen 1 +set r_mode -1 +set r_customWidth 3840 +set r_customHeight 2160" "$calls"
ok "play: Steam starts without its GPU process" seen "steam.exe -cef-disable-gpu -applaunch" "$calls"
ok "play: the session's environment, nothing of another game's" env_clean
ok "status: Steam remembers no login yet" eval 'out=$(q status quakelive); line "$out" "steambg=on" && line "$out" "steam_login=no"'
mkdir -p "$steam/config"
printf '"users"\n{\n\t"7656"\n\t{\n\t\t"AccountName"\t\t"someone"\n\t\t"RememberPassword"\t\t"1"\n\t}\n}\n' >"$steam/config/loginusers.vdf"
ok "status: Steam remembers a login" line "$(q status quakelive)" "steam_login=yes"
: >"$calls"; q play quakelive >/dev/null
ok "play: with a remembered login Steam starts without its window" seen "steam.exe -cef-disable-gpu -silent -applaunch 282440" "$calls"
q set quakelive steambg off >/dev/null; : >"$calls"; q play quakelive >/dev/null
ok "play: with Steam in the background off its window shows" seen "steam.exe -cef-disable-gpu -applaunch 282440" "$calls"
q set quakelive steambg on >/dev/null

# --- how far a start is: the note Play leaves, against what Steam and glmt write afterwards ------
# (0.1.0's cases, one for one: app/scripts/test-backend.zsh)
run=$(q paths | sed -n 's/^run=//p') logs=$(q paths | sed -n 's/^logs=//p')
note="$run/launch-quakelive"
stage() { q status quakelive | sed -n 's/^launch=//p'; }
logline() { print -r -- "[$1] $2"$'\r'; }
mkdir -p "$steam/logs"
ok "start: the note is there" test -s "$note"
ok "start: first Steam is coming up" test "$(stage)" = steam
ok "start: Steam is there and has not logged on" test "$(QOM_TEST_RUNNING='session steam' stage)" = signin
logline "2001-01-01 00:00:00" "[Logged On, 4, 7] [U:1:1] an old session's line" >"$steam/logs/connection_log.txt"
ok "start: a log-on from before the start does not count" test "$(QOM_TEST_RUNNING='session steam' stage)" = signin
logline "2099-01-01 00:00:00" "Downloading update (1,024 of 40,960 KB)..." >"$steam/logs/bootstrap_log.txt"
ok "start: Steam is updating itself" test "$(QOM_TEST_RUNNING='session steam' stage)" = steamupdate
logline "2099-01-01 00:00:05" "Verifying installation..." >>"$steam/logs/bootstrap_log.txt"
ok "start: and is done with that" test "$(QOM_TEST_RUNNING='session steam' stage)" = signin
logline "2099-01-01 00:00:10" "[Logged On, 4, 7] [U:1:1] RecvMsgClientLogOnResponse() : processing complete" >>"$steam/logs/connection_log.txt"
ok "start: Steam logged on, the game is being started" test "$(QOM_TEST_RUNNING='session steam' stage)" = game
logline "2099-01-01 00:00:11" "AppID 2210 state changed : Update Required,Update Queued,Update Running," >"$steam/logs/content_log.txt"
ok "start: another game's update in the same Steam is not this start's" test "$(QOM_TEST_RUNNING='session steam' stage)" = game
logline "2099-01-01 00:00:11" "AppID 282440 state changed : Update Required,Update Queued,Update Running," >>"$steam/logs/content_log.txt"
ok "start: Steam updates the game first" test "$(QOM_TEST_RUNNING='session steam' stage)" = update
logline "2099-01-01 00:00:40" "AppID 282440 state changed : Fully Installed,App Running," >>"$steam/logs/content_log.txt"
ok "start: the update is through" test "$(QOM_TEST_RUNNING='session steam' stage)" = game
ok "start: the game's process is there, its picture not yet" test "$(QOM_TEST_RUNNING='session steam quakelive' stage)" = game
print -r -- "glmt: Metal device" >"$logs/glmt-quakelive_steam.log"
ok "start: glmt has written, the start is over" test -z "$(QOM_TEST_RUNNING='session steam quakelive' stage)"
ok "start: the note is gone with it" test ! -e "$note"
rm -f "$steam/logs/"*.txt
print -r -- "1 warm 2001-01-01 00:00:00" >"$note"
ok "start: three minutes and no game is said" test "$(QOM_TEST_RUNNING='session steam' stage)" = stalled
ok "start: and only once" test -z "$(QOM_TEST_RUNNING='session steam' stage)"
print -r -- "$(( $(date +%s) - 300 )) cold 2001-01-01 00:00:00" >"$note"
mv "$steam/config/loginusers.vdf" "$steam/config/loginusers.vdf.away"
ok "start: a sign-in by hand gets longer than three minutes" test "$(QOM_TEST_RUNNING='session steam' stage)" = signin
mv "$steam/config/loginusers.vdf.away" "$steam/config/loginusers.vdf"
print -r -- "1 cold 2001-01-01 00:00:00" >"$note"
ok "start: a session that ended without the game is said to have failed" test "$(stage)" = failed
ok "start: and only once" test -z "$(stage)"
q play quakelive >/dev/null
# a Steam that already runs (a warm start): what counts is what it wrote since its own start
logline "2099-01-01 00:00:00" "Startup - updater built Nov 12 2026 18:00:27" >"$steam/logs/bootstrap_log.txt"
logline "2099-01-01 00:00:01" "[Logged Off, 0, 0] [U:1:0] CCMInterface::SetSteamID( [U:1:0] )" >"$steam/logs/connection_log.txt"
q stop >/dev/null
ok "play: a Steam that runs and has not logged on is not taken for one that has (it may hang there)" test "$(QOM_TEST_RUNNING='session steam' q play quakelive >/dev/null; QOM_TEST_RUNNING='session steam' stage)" = signin
ok "play again behind it: no second steam.exe, said as starting" eval ': >"$calls"; out=$(QOM_TEST_RUNNING="session steam" q play quakelive); settle; has "$out" "@done starting" && [[ ! -s "$calls" ]]'
logline "2099-01-01 00:00:20" "[Connecting, 4, 0] [U:1:1] PingWebSocketCM() starting..." >>"$steam/logs/connection_log.txt"
ok "start: connecting is not logged on" test "$(QOM_TEST_RUNNING='session steam' stage)" = signin
logline "2099-01-01 00:00:30" "[Logged On, 4, 7] [U:1:1] RecvMsgClientLogOnResponse() : processing complete" >>"$steam/logs/connection_log.txt"
ok "start: once its log says logged on, the game is being started" test "$(QOM_TEST_RUNNING='session steam' stage)" = game
logline "2099-01-01 00:01:00" "[Logged Off, 0, 0] [U:1:1] Log session ended" >>"$steam/logs/connection_log.txt"
ok "start: a log-off after it counts too" test "$(QOM_TEST_RUNNING='session steam' stage)" = signin
logline "2099-01-01 00:02:00" "Startup - updater built Nov 12 2026 18:00:27" >>"$steam/logs/bootstrap_log.txt"
logline "2099-01-01 00:00:30" "[Logged On, 4, 7] [U:1:1] an earlier line, out of order" >>"$steam/logs/connection_log.txt"
ok "start: a Steam that started itself anew is read from its new start on" test "$(QOM_TEST_RUNNING='session steam' stage)" = signin
logline "2099-01-01 00:02:30" "[Logged On, 4, 7] [U:1:1] RecvMsgClientLogOnResponse() : processing complete" >>"$steam/logs/connection_log.txt"
q stop >/dev/null
ok "play: a Steam that runs and is logged on by its own log is not waited for" test "$(QOM_TEST_RUNNING='session steam' q play quakelive >/dev/null; QOM_TEST_RUNNING='session steam' stage)" = game
rm -f "$steam/logs/"*.txt
q stop >/dev/null
ok "play: a session without Steam still has its sign-in ahead" test "$(QOM_TEST_RUNNING='session' q play quakelive >/dev/null; QOM_TEST_RUNNING='session steam' stage)" = signin
logline "2099-01-01 00:00:10" "[Logged On, 4, 7] [U:1:1] RecvMsgClientLogOnResponse() : processing complete" >"$steam/logs/connection_log.txt"
logline "2099-01-01 00:05:00" "Downloading update (1,024 of 40,960 KB)..." >"$steam/logs/bootstrap_log.txt"
ok "start: Steam's background update after its log-on is not this start's" test "$(QOM_TEST_RUNNING='session steam' stage)" = game
rm -f "$steam/logs/"*.txt
q stop >/dev/null
ok "stop: ends a start that was under way" test ! -e "$note"
sed -i.bak 's/"StateFlags"\([^"]*\)"4"/"StateFlags"\1"1092"/' "$steam/steamapps/appmanifest_282440.acf"
ok "status: the game counts as installed while it runs with an update waiting" line "$(q status quakelive)" "game=ok"
sed -i.bak 's/"StateFlags"\([^"]*\)"1092"/"StateFlags"\1"4"/' "$steam/steamapps/appmanifest_282440.acf"

# --- stop says what it waits for, and ends a Steam that does not quit --------------------------------
: >"$calls"
out=$(QOM_TEST_RUNNING="session steam" q stop)
ok "stop: says that Steam is asked to quit, and for how long" has "$out" "asking Steam to quit (it gets 20 s)"
ok "stop: a Steam that does not quit by itself: the session is ended, and said" eval 'has "$out" "Steam did not quit by itself in 20 s: the session is ended" && seen "wineserver -k" "$calls"'
ok "stop: done" has "$out" "@done quit"
out=$(QOM_TEST_RUNNING="session steam" q stop)
ok "stop right behind a quit: Steam is not asked a second time, it is waited for" eval 'has "$out" "Steam was asked to quit a moment ago" && has "$out" "@done quit" && settle && (( $(grep -c -- "steam.exe -shutdown" "$calls") == 1 ))'
print -r -- $(( $(date +%s) - 60 )) >"$run/quit-asked"
ok "a request of a minute ago no longer counts" eval 'QOM_TEST_RUNNING="session steam" q stop >/dev/null; settle; (( $(grep -c -- "steam.exe -shutdown" "$calls") == 2 ))'
ok "a new start forgets the request" eval 'q play quakelive >/dev/null; [[ ! -e "$run/quit-asked" ]]'
q stop >/dev/null
q play quakelive >/dev/null
ok "after a game the start's note is gone, also when no window asked in between" eval 'q after-game quakelive >/dev/null 2>&1; [[ ! -e "$note" ]]'

# --- Steam's web helper that does not come up: one more start of Steam, then a clear end -----------
# (a stand-in: Steam's own logs as a start leaves them when the helper stalls, written here; the
# watcher looks 2 s into the start, 45 s in an app)
q stop >/dev/null; rm -f "$steam/logs/"*.txt(N)
helper() { QOM_TEST_WATCH=1 QOM_TEST_WATCH_EVERY=1 QOM_TEST_RETRY_AFTER=2 QOM_TEST_WATCH_LIMIT=4 QOM_TEST_GAME_EXE=qom-test-none-$$.exe \
  QOM_TEST_RUNNING="session steam" "$box/ql/qom.zsh" "$@" 2>&1; }
watchers() { pgrep -f -- "$box/ql/qom.zsh watch" 2>/dev/null | wc -l | tr -d ' '; }
gone() { local i; for i in {1..60}; do [[ "$(watchers)" == 0 ]] && return 0; sleep 0.5; done; return 1; }
stalled_logs() {
  logline "2099-01-01 00:00:00" "Startup - updater built Nov 12 2026 18:00:27" >"$steam/logs/bootstrap_log.txt"
  logline "2099-01-01 00:00:01" "Startup - webhelper launched pid: 376 commandline: steamwebhelper.exe" >"$steam/logs/webhelper.txt"
  logline "2099-01-01 00:00:01" "Disabling GPU acceleration due to --disable-gpu-compositing (browser)" >>"$steam/logs/webhelper.txt"
  logline "2099-01-01 00:00:02" "[Logged Off, 0, 0] [U:1:0] CCMInterface::SetSteamID( [U:1:0] )" >"$steam/logs/connection_log.txt"
}
# the helper comes up: nothing is restarted
stalled_logs
logline "2099-01-01 00:00:02" "Starting message loop" >>"$steam/logs/webhelper.txt"
: >"$calls"; : >"$logs/install.log"
helper play quakelive >/dev/null
gone
ok "a helper that came up: Steam is not started again" eval '! grep -q "started again" "$logs/install.log" && (( $(grep -c -- "-applaunch 282440" "$calls") == 1 ))'
# Steam downloads an update of itself: nothing is restarted either
stalled_logs
logline "2099-01-01 00:00:03" "Downloading update (1,024 of 40,960 KB)..." >>"$steam/logs/bootstrap_log.txt"
helper stop force >/dev/null; : >"$calls"; : >"$logs/install.log"
helper play quakelive >/dev/null
gone
ok "a Steam that downloads its own update: not started again" eval '! grep -q "started again" "$logs/install.log" && (( $(grep -c -- "-applaunch 282440" "$calls") == 1 ))'
# the helper stalls: one more start, said; it comes up then, and the start goes on
stalled_logs
helper stop force >/dev/null; : >"$calls"; : >"$logs/install.log"
helper play quakelive >/dev/null
for i in {1..40}; do grep -q "started again, once" "$logs/install.log" 2>/dev/null && break; sleep 0.25; done
ok "a helper that stalls: the session is ended and Steam started again with the same line" eval 'grep -q "did not come up in 2 s: the session is ended and Steam started again, once" "$logs/install.log" && seen "wineserver -k" "$calls" && settle && (( $(grep -c -- "steam.exe -cef-disable-gpu -silent -applaunch 282440 +set com_maxfps 250 +set r_swapInterval 0" "$calls") == 2 ))'
ok "and the window is told: launch=steamretry" test "$(helper status quakelive | sed -n 's/^launch=//p')" = steamretry
ok "a second play meanwhile starts nothing" has "$(helper play quakelive)" "@done starting"
logline "2099-01-01 00:01:00" "Startup - updater built Nov 12 2026 18:00:27" >>"$steam/logs/bootstrap_log.txt"
logline "2099-01-01 00:01:01" "Startup - webhelper launched pid: 940 commandline: steamwebhelper.exe" >>"$steam/logs/webhelper.txt"
logline "2099-01-01 00:01:01" "Starting message loop" >>"$steam/logs/webhelper.txt"
ok "the second Steam, before its log-on: still said as the second start" test "$(helper status quakelive | sed -n 's/^launch=//p')" = steamretry
logline "2099-01-01 00:01:30" "[Logged On, 4, 7] [U:1:1] RecvMsgClientLogOnResponse() : processing complete" >>"$steam/logs/connection_log.txt"
ok "the second Steam logged on: the game is being started" test "$(helper status quakelive | sed -n 's/^launch=//p')" = game
gone
ok "the second start came up: not given up, and Steam started twice in all, not more" eval '! grep -q "given up" "$logs/install.log" && (( $(grep -c -- "-applaunch 282440" "$calls") == 2 ))'
# the helper stalls at the second start too: the start is given up, said once, nothing loops
stalled_logs
helper stop force >/dev/null; : >"$calls"; : >"$logs/install.log"
helper play quakelive >/dev/null
gone
ok "a helper that stalls twice: given up after one more start, the session ended" eval 'grep -q "did not come up at the second start either" "$logs/install.log" && (( $(grep -c -- "-applaunch 282440" "$calls") == 2 )) && (( $(grep -c "wineserver -k" "$calls") == 2 ))'
ok "and the window is told once: launch=steamstuck" eval '[[ "$(helper status quakelive | sed -n "s/^launch=//p")" == steamstuck && -z "$(helper status quakelive | sed -n "s/^launch=//p")" ]]'
ok "nothing of that start is left: no note, no lock, no watcher" eval '[[ -z "$(ls "$run"/launch-* 2>/dev/null)" && ! -d "$S/.lock" && "$(watchers)" == 0 ]]'
ok "play after it starts Steam as ever" eval ': >"$calls"; has "$(q play quakelive)" "@done started" && seen "-applaunch 282440" "$calls"'
q stop >/dev/null; rm -f "$steam/logs/"*.txt(N)

# --- the settings, said the window's way -------------------------------------------------------
ok "set fps 125" has "$(q set quakelive fps 125)" "@done"
ok "set retina off" has "$(q set quakelive retina off)" "@done"
ok "status: Steam quits with the game by default" line "$(q status quakelive)" "quitsteam=on"
ok "set quitsteam off" has "$(q set quakelive quitsteam off)" "@done"
ok "status: quitsteam off" line "$(q status quakelive)" "quitsteam=off"
ok "stop: done (no session runs here, so nothing is asked of Steam)" has "$(q stop)" "@done"
ok "set: a value that is not offered is refused" has "$(q set quakelive fps 144 || true)" "@error"
ok "set: a key that is not offered is refused" has "$(q set quakelive hud on || true)" "@error"
out=$(q status quakelive)
ok "status: fps 125" line "$out" "fps=125"
ok "status: retina off wanted, on applied" eval 'line "$out" "retina=off" && line "$out" "retina_applied=on"'
: >"$calls"
q play quakelive >/dev/null
ok "play after the change: Retina mode n written first" grep -q "RetinaMode /d n" "$S/bottle/reg.log"
ok "play after the change: 125 fps at the display's points" seen "+set com_maxfps 125 +set r_swapInterval 0 +set r_fullscreen 1 +set r_mode -1 +set r_customWidth 1920 +set r_customHeight 1080" "$calls"
ok "status: retina off applied" line "$(q status quakelive)" "retina_applied=off"
out=$(q env quakelive)
ok "env: the bottle" has "$out" "WINEPREFIX=$S/bottle"
ok "env: the game Steam is asked for" has "$out" "args: -applaunch 282440"

# --- a new version of the app brings new components ----------------------------------------------
q stop >/dev/null
print -r -- 2 >"$box/ql/components/SERIAL"
print -r -- "mine two libglmt.dylib; fullscreen space; quakelive_steam.exe,quake4.exe; WINE_GLMT_RAW_MOUSE" >"$box/ql/components/winemac.so"
ok "status: the engine's pieces are old" line "$(q status quakelive)" "components=old"
q play quakelive >/dev/null
ok "play: the new components went in first" eval 'grep -q "mine two" "$U/winemac.so" && grep -qx "serial 2" "$S/engine/.components"'
ok "status: the components are in" line "$(q status quakelive)" "components=ok"
q stop >/dev/null

# --- the window open and closed -------------------------------------------------------------------
ok "app-open, app-close: done" eval 'has "$(q app-open quakelive $$)" "@done" && has "$(q app-close quakelive)" "@done"'

# --- repair, uninstall --------------------------------------------------------------------------
ok "repair: done" has "$(q repair quakelive)" "@done"
ok "uninstall: asks first" eval 'out=$(q uninstall quakelive || true); has "$out" "@confirm " || has "$out" "@done"'

# === the move: QL on Mac 0.1.0's files at this version's first start ==============================
# another Mac: nothing in the shared folder, 0.1.0's folder with its bottle, engine and settings
move_box() { # <root>: a 0.1.0 install under it, as that app leaves one
  local old="$1/old/QL on Mac" osteam
  osteam="$old/bottle/drive_c/Program Files (x86)/Steam"
  mkdir -p "$osteam/steamapps/common/Quake Live" "$osteam/config" "$old/engine/bin" "$1/old/cache"
  print -r -- "the old registry" >"$old/bottle/system.reg"; : >"$old/bottle/user.reg"; print -r -- on >"$old/bottle/.ql-retina"
  print -r -- 1794897899 >"$old/bottle/.update-timestamp"
  : >"$osteam/steam.exe"; : >"$osteam/steamapps/common/Quake Live/quakelive_steam.exe"
  printf '"users"\n{\n\t"7656"\n\t{\n\t\t"RememberPassword"\t\t"1"\n\t}\n}\n' >"$osteam/config/loginusers.vdf"
  printf '"AppState"\n{\n\t"StateFlags"\t\t"4"\n}\n' >"$osteam/steamapps/appmanifest_282440.acf"
  printf 'fps=125\nretina=off\nquitsteam=off\nsteambg=on\n' >"$old/settings.conf"
  print -r -- "its engine" >"$old/engine/.ql-engine"; : >"$old/engine/bin/wine"
}
export QOM_ROOT="$box/move"
S="$QOM_ROOT/support" U="$QOM_ROOT/support/engine/lib/wine/aarch64-unix"
steam="$S/bottle/drive_c/Program Files (x86)/Steam"
calls="$S/calls.log"
old="$QOM_ROOT/old/QL on Mac"
move_box "$QOM_ROOT"
out=$(q status quakelive)
ok "first start: the older install is seen, nothing is installed here" eval 'line "$out" "old_ql=yes" && line "$out" "bottle=none" && line "$out" "game=none"'
ok "first start: its folder is not called unused while its bottle waits" hasnt "$out" "old_ql_folder="
# 0.1.0 has just told its Steam to quit: the window waits on this line, the refusal is the backstop
ok "while the older Steam still quits: status says a Wine runs" line "$(QOM_TEST_RUNNING=other q status quakelive)" "wine_running=yes"
out=$(QOM_TEST_RUNNING=other q move-ql || true)
ok "the move is refused beside a Wine session of any folder" has "$out" "@error Quit Steam and the games first"
ok "and nothing was moved or made" eval '[[ -f "$old/bottle/system.reg" && ! -e "$old/moved" && ! -e "$S/bottle" ]]'
ok "outside a sandbox the move needs its confirmation" has "$(HOME="$box/home" QOM_ROOT= QOM_SHARED=1 "$box/ql/qom.zsh" move-ql 2>&1 || true)" "@error"
ok "and made nothing in that home" test ! -e "$box/home"
mkdir -p "$old/.lock"
ok "the move is refused while 0.1.0 is at work" has "$(q move-ql || true)" "@error QL on Mac is at work"
rmdir "$old/.lock"
# this app's only game is Quake Live: nothing is installed before the move (a bottle made here
# would be in the move's way for good)
ok "before the move: no install" has "$(q install quakelive || true)" "@error QL on Mac's files are moved to the shared folder first."
ok "before the move: no repair" has "$(q repair quakelive || true)" "@error QL on Mac's files are moved to the shared folder first."
ok "before the move: and neither made anything here" eval '[[ ! -e "$S/bottle" && ! -e "$S/engine" && -f "$old/bottle/system.reg" ]]'

# a move that stops after the bottle went over (here: a copy of the app without its components)
out=$(QOM_COMPONENTS="$box/none" q move-ql || true)
ok "a move that stops half way says why" eval 'has "$out" "@step 1 4 Moving Steam and Quake Live" && has "$out" "@error "'
ok "half way: the engine's download said how far it was (no archive in 0.1.0's cache)" has "$out" "@progress "
ok "half way: the bottle is in the shared folder" eval '[[ -f "$S/bottle/system.reg" && ! -e "$old/bottle" && -s "$old/moved" ]]'
out=$(q status quakelive)
ok "half way: status says moving, not an older install and not none" line "$out" "old_ql=moving"
ok "half way: the old folder is not called unused" hasnt "$out" "old_ql_folder="
ok "half way: the game is not offered for a start" has "$(q play quakelive || true)" "@error QL on Mac's files are half moved"
ok "half way: nor an install over it" has "$(q install quakelive || true)" "@error QL on Mac's files are half moved"
ok "half way: nor Steam" has "$(q steam || true)" "@error QL on Mac's files are half moved"
ok "half way: nor a repair" has "$(q repair quakelive || true)" "@error QL on Mac's files are half moved"
: >"$calls"
out=$(q move-ql)
ok "the move again: from the engine on, done" eval 'hasnt "$out" "@step 1 4" && has "$out" "@step 2 4 Wine" && has "$out" "@step 3 4 Graphics for the games on Metal" && [[ "$out" == *"@step 4 4 Updating the Windows environment"*"@done" ]]'
ok "moved: the bottle as it was, Steam's login and the game in it" eval 'grep -q "the old registry" "$S/bottle/system.reg" && [[ -f "$steam/config/loginusers.vdf" && -f "$steam/steamapps/common/Quake Live/quakelive_steam.exe" ]]'
ok "moved: Wine updated the prefix on the new engine, never by wineboot -u" eval 'grep -q "| wineboot --init" "$calls" && [[ -s "$S/bottle/updated" ]] && ! grep -q "wineboot -u" "$calls" && [[ ! -e "$S/bottle/run-keys" ]]'
ok "moved: no Steam was started by the move" eval '! grep -q "steam.exe" "$calls"'
ok "moved: with the session's environment" env_clean
out=$(q status quakelive)
ok "moved: status is an install's (the window is the ordinary one)" eval 'line "$out" "old_ql=no" && line "$out" "bottle=ok" && line "$out" "steam=ok" && line "$out" "game=ok" && line "$out" "engine=ok" && line "$out" "components=ok"'
ok "moved: 0.1.0's settings" eval 'line "$out" "fps=125" && line "$out" "retina=off" && line "$out" "quitsteam=off" && line "$out" "steambg=on"'
ok "moved: Steam's remembered login is seen" line "$out" "steam_login=yes"
ok "moved: the old folder is there and no longer used" line "$out" "old_ql_folder=$old"
ok "moved: the old engine is still there" test -f "$old/engine/.ql-engine"
: >"$calls"
out=$(q play quakelive)
ok "moved: the game starts from the new place" eval 'has "$out" "@done started" && seen "steam.exe -cef-disable-gpu -silent -applaunch 282440 +set com_maxfps 125" "$calls"'
ok "moved: after the game, with no window open, Steam is quit" has "$(QOM_TEST_RUNNING="session steam" q after-game quakelive)" "@done quit"
# (nothing of 0.1.0's folder is deleted by the backend: its engine, settings and logs stay whole)
before=$(cd "$old" && find . | LC_ALL=C sort)
ok "moved: a game from the new place and its end leave 0.1.0's folder whole" eval 'q after-game quakelive >/dev/null 2>&1; q after-game quakelive never >/dev/null 2>&1; [[ "$(cd "$old" && find . | LC_ALL=C sort)" == "$before" && -f "$old/engine/.ql-engine" && -f "$old/settings.conf" ]]'
ok "moved: status after that" eval 'out=$(q status quakelive); line "$out" "old_ql=no" && line "$out" "game=ok"'
ok "the move once more: nothing to move, done" eval 'out=$(q move-ql); [[ "$out" == *"@done" ]]'

# with 0.1.0's archive still in its cache the engine is not downloaded
export QOM_ROOT="$box/move2"
S="$QOM_ROOT/support"; old="$QOM_ROOT/old/QL on Mac"
move_box "$QOM_ROOT"
cp "$box/engine.tar.xz" "$QOM_ROOT/old/cache/"
# its settings as 0.1.0's own backend writes them (not a file made up here): every switch set
# away from its default by that backend, in a sandbox of its own, and the file it leaves
rm -f "$old/settings.conf"
for kv in "fps 125" "retina off" "quitsteam off" "steambg off"; do
  QLOM_ROOT="$box/qlom-set" QLOM_TEST_ENGINE="$box/engine.tar.xz" QLOM_DISPLAY="3840x2160 1920x1080" zsh "$box/qlom-res/qlom.zsh" set ${=kv} >/dev/null 2>&1
done
ok "0.1.0's backend left its settings file" test -s "$box/qlom-set/support/settings.conf"
cp "$box/qlom-set/support/settings.conf" "$old/settings.conf"
out=$(q move-ql)
ok "with 0.1.0's archive in its cache: moved, done, and no download's lines" eval '[[ "$out" == *"@done" && -f "$QOM_ROOT/downloads/engine.tar.xz" ]] && hasnt "$out" "@progress "'
out=$(q status quakelive)
ok "the settings 0.1.0's own backend wrote came over, all four" eval 'line "$out" "fps=125" && line "$out" "retina=off" && line "$out" "quitsteam=off" && line "$out" "steambg=off"'

# a shared bottle of another app is there already: nothing is moved, both stay
export QOM_ROOT="$box/move3"
S="$QOM_ROOT/support"; old="$QOM_ROOT/old/QL on Mac"
move_box "$QOM_ROOT"
mkdir -p "$S/bottle"; : >"$S/bottle/system.reg"
ok "with a shared bottle already there: status still says the older install" line "$(q status quakelive)" "old_ql=yes"
ok "and its folder as no longer used (nothing of it will be moved)" line "$(q status quakelive)" "old_ql_folder=$old"
ok "and nothing is moved" has "$(q move-ql || true)" "@error The shared folder has a bottle already"
ok "and QL on Mac's bottle stays" test -f "$old/bottle/system.reg"

ok "nothing asked for Python, Perl or shasum" test ! -e "$box/python-was-called"

print -r -- "$pass checks passed, $failed failed"
(( failed == 0 )) || exit 1
