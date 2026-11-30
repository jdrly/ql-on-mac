#!/bin/zsh
# Quakes on Mac's backend: what the apps' windows do, as commands. One file for the pack and for
# each game's own app; an app carries it with platform.zsh, common.zsh, q4-config.zsh and the
# games/ files of the games it has (a game whose file is not there is not this app's).
# docs/platform.md has the design.
#
#   qom.zsh paths                    every folder as name=value lines (the apps ask, they do
#                                    not repeat the paths)
#   qom.zsh status [game]            the state as key=value lines: the shared steps, then
#                                    that game's lines (game, game_running, game_bytes,
#                                    game_total, launch and its own), or without a game every
#                                    game's, each with <game>_ in front
#   qom.zsh install <game>...        what is missing for those games, each step skipped when it
#                                    is done: the engine, the components, the bottle, Steam,
#                                    then Steam's install page for a Windows game; the free
#                                    data for a native one. STARTS WINE for a Windows game
#   qom.zsh steam-copy <game>        a native game's files as its owner has them in Steam:
#                                    the same shared steps, then Steam's install page for
#                                    that game (Quake 2310, Quake II 2320). status says how
#                                    far Steam is (copy, copy_bytes, copy_total); when copy is
#                                    ok, import <game> steam brings the data in. STARTS WINE
#   qom.zsh play <game>              a Windows game through Steam, detached; a native game's
#                                    bundle through Launch Services. STARTS WINE (Windows games)
#   qom.zsh steam                    Steam's window. STARTS WINE
#   qom.zsh stop [force]             the same as quit-steam (the windows' name for it)
#   qom.zsh quit-steam [auto|force]  Steam asked to quit, then the session ended.
#                                    plain: refuses with @confirm while a game runs or Steam
#                                    downloads (the window asks, then says force).
#                                    auto: after a game. Never while another game runs or
#                                    Steam downloads; with an app open the setting "Quit
#                                    Steam with the game" decides, with none open it quits.
#                                    The backend does this itself when a game it started has
#                                    gone (after-game): a window need not
#   qom.zsh app-open <name> <pid>    an app's window is open (run/<name>.app)
#   qom.zsh app-close <name>         it closed. If it was the last one, Steam quits whenever no
#                                    game runs and Steam is not downloading, whatever the
#                                    setting says (as QL on Mac 0.1.0: quitting the app quits
#                                    Steam). A game that outlives the last app keeps Steam
#                                    until it ends
#   qom.zsh watch <game>             the one process a start leaves behind: it blocks until
#                                    the game has come and gone, turns the Focus off and runs
#                                    after-game. Nothing of it looks for the game while it runs
#   qom.zsh after-game <game> [never]   what follows a game: the game's own tidying (Quake 4's
#                                    config values put back), then the auto rule. never: the
#                                    game did not come within ten minutes (Steam failed, a
#                                    sign-in was asked for, the start was cancelled): the
#                                    tidying, and Steam quit only if no app is open
#   qom.zsh set <key> <value>        shared: retina on|off, steambg on|off, quitsteam on|off
#   qom.zsh set <game> <key> <value> a game's own (its file in games/ says which); a shared
#                                    key said this way is the shared one all the same
#   qom.zsh import <game> steam|free|<folder>   a native game's data: the write (the choice)
#   qom.zsh check <game> folder <dir>   a look at a folder before it is chosen, for a native
#                                    game: the game script's own three lines, unchanged
#                                    (folder=, folder_state=, folder_message=). Writes nothing,
#                                    takes no lock, exit 0 whatever the folder is
#   qom.zsh source <game>            a native game's data in the game script's own words
#                                    (its "source" lines, unchanged: ready, source, data,
#                                    steam, folder, free and what a running step is at).
#                                    status <game> has only game, source and steam_copy of
#                                    them, and the progress lines while a step runs
#   qom.zsh mod quake4 <zip>         Q4Max 0.82 from its zip
#   qom.zsh repair [game]            the engine unpacked again if it is not whole, the
#                                    components put in again, the bottle's settings; with a
#                                    Windows game also Steam's check of its files. STARTS WINE
#   qom.zsh uninstall <game>         that game only (its configs are kept in backups/)
#   qom.zsh uninstall everything     the engine, the bottle with Steam and every game, the
#                                    native games' data, the settings. Logs and backups stay
#   qom.zsh env [game]               the session's environment, and a game's arguments
#   qom.zsh move-ql                  a QL on Mac 0.1.0 install's bottle into the shared folder
#   qom.zsh adopt quake4 <bottle>    Quake 4 copied in from another bottle's Steam
#                                    (both: docs/platform.md; outside a sandbox only with
#                                    QOM_CONFIRMED=1, and never beside a Wine session)
#
# Lines for a window start with "@": @step <n> <of> <title>, @progress <bytes> <of>,
# @confirm <question>, @error <text>, @done [word]. Everything else is for the log.
#
# QOM_ROOT=/abs/dir puts everything under that folder (a sandbox). QOM_TEST_ENGINE=<archive> and
# QOM_TEST_STEAM=<file> then stand in for the two downloads, QOM_TEST_RUNNING says what is taken
# to run, and the Mac-only checks are left out: scripts/test-platform.zsh runs the whole backend
# that way on any machine, with a Wine that only pretends.
set -euo pipefail
setopt extended_glob
# A cancel is acted on at once, also while a step's own program runs (a download, Wine, a game's
# script): without this the shell keeps a signal's trap back until that program has ended by
# itself, so a cancel sent to this process alone waited out the step (a minute in the test of
# 2026-11-24 on a Mac). A window that signals the whole process group never saw that.
setopt traps_async
here="${0:A:h}"
[[ -n "${QOM_ROOT:-}" ]] || export QOM_SHARED=1
source "$here/platform.zsh"
COMPONENTS="${QOM_COMPONENTS:-$here/components}"
BUNDLES="${QOM_BUNDLES:-$here/Games}"   # the native games' app bundles, inside the app
# Steam's own arguments, at every start. -cef-disable-gpu: Steam's web helper deadlocks on some
# starts on this engine (app/src/qlom.zsh has the story); without its GPU thread it does not.
STEAM_ARGS=(-cef-disable-gpu)

sandbox=0 pretend=0
if [[ -n "${QOM_ROOT:-}" ]]; then
  sandbox=1
  if [[ -n "${QOM_TEST_ENGINE:-}" ]]; then
    pretend=1
    ENGINE_URL="file://$QOM_TEST_ENGINE" ENGINE_SHA256=$(sha256_of "$QOM_TEST_ENGINE")
    ENGINE_SIZE=$(wc -c <"$QOM_TEST_ENGINE" | tr -d ' ') ENGINE_NAME=stand-in
  fi
  [[ -z "${QOM_TEST_STEAM:-}" ]] || STEAM_SETUP_URL="file://$QOM_TEST_STEAM"
fi
# With the stand-in engine nothing runs as a process a check could find, and a real game on the
# same machine must not be taken for the test's. QOM_TEST_RUNNING="session steam quake4 other"
# says what the test wants to be there (other: a Wine session of another folder).
if (( pretend )); then
  running() { [[ " ${QOM_TEST_RUNNING:-} " == *" $1 "* ]]; }
  bottle_running() { running session; }
  session_here() { running session; }
  steam_process() { running steam; }
  game_process() { running "$1"; }
  any_wine() { running session || running other; }
  native_process() { running "$1"; }
else
  native_process() { [[ -n "$(ps -axww -o command= 2>/dev/null | grep -F "/${G_BUNDLE[$1]}/Contents/MacOS/" | grep -v grep || true)" ]]; }
fi
on_mac() { [[ "$(uname -s)" == Darwin ]]; }
# A test's Wine starts no game, so nothing of a Focus is for it: on a Mac the Focus calls of
# scripts/common.zsh go by the machine alone, would run the player's Shortcuts if they exist
# and leave a process looking for the game every two seconds for five minutes (found
# 2026-11-24: the sandbox test's starts on a Mac each left one). Off under a pretend engine.
(( ! pretend )) || export QL_FOCUS=0
need_mac() { (( pretend )) || mac_only; }

say() { print -r -- "[qom] $*"; }
# OUT: this command's own output, apart from the shell's descriptor 1. A game's file may run its
# script as a function with the output sent to the log (quake_q1 use ... >>install.log): while
# that runs, descriptor 1 of this shell IS the log, and a line for the window printed then, a
# cancel's above all, went into the log and the window was told nothing (found 2026-11-24 in
# the pack's drive). So the lines a window must get go to a descriptor opened once, at the
# start. Close-on-exec: no program this command starts inherits it (Wine and Steam outlive the
# command, and a window reading its output would wait for them); appending, so that an output
# that is a file is written on at its end.
OUT=1
zmodload zsh/system 2>/dev/null && sysopen -w -a -o cloexec -u OUT /dev/stdout 2>/dev/null || OUT=1
fail() { print -r -u $OUT -- "@error $*"; print -r -- "[qom] $*" >&2; exit 1; }
step() { print -r -- "@step $1 $2 $3"; say "$3"; }
log_to() { mkdir -p "$LOGS"; print -r -- "=== $(date '+%F %T') $*" >>"$LOGS/install.log"; }

# --- settings ---------------------------------------------------------------------------------
# settings/shared.conf and settings/<game>.conf, lines of key=value
conf_get() { # <file's name> <key> <default>
  local v="" f="$SETTINGS_DIR/$1.conf"
  [[ ! -f "$f" ]] || v=$(sed -n "s/^$2=//p" "$f" | tail -1)
  print -r -- "${v:-$3}"
}
conf_set() { # <file's name> <key> <value>
  local f="$SETTINGS_DIR/$1.conf"
  mkdir -p "$SETTINGS_DIR"
  { [[ ! -f "$f" ]] || grep -v "^$2=" "$f" || true; print -r -- "$2=$3"; } >"$f.new"
  mv -f "$f.new" "$f"
}
onoff() { local v=$(conf_get shared "$1" "$2"); [[ "$v" == on || "$v" == off ]] || v=$2; print -r -- $v; }

# --- the games this app has ---------------------------------------------------------------------
HERE_GAMES=()
for g in $QOM_GAMES; do
  [[ ! -f "$here/games/$g.zsh" ]] || { source "$here/games/$g.zsh"; HERE_GAMES+=($g); }
done
need_game() { # <game>: one of this app's
  is_game "${1:-}" || fail "No such game: ${1:-}. The games are: $QOM_GAMES"
  (( ${HERE_GAMES[(I)$1]} )) || fail "${G_TITLE[$1]} is not part of this app."
}
has_fn() { (( $+functions[$1] )); }

# --- the display --------------------------------------------------------------------------------
# display_sizes: "<pixels> <points>" of the main display, each WIDTHxHEIGHT. With Retina mode Wine
# counts in pixels, without it in points. The app hands them over in QOM_DISPLAY.
display_sizes() {
  if [[ "${QOM_DISPLAY:-}" == <->x<->\ <->x<-> ]]; then print -r -- "$QOM_DISPLAY"; return; fi
  system_profiler SPDisplaysDataType 2>/dev/null | awk '
    function out() { if (panel != "") { print (ui != "" ? uipx : panel), (ui != "" ? ui : panel); done = 1 } }
    /Resolution:/ { panel = $2 "x" $4; ui = "" }
    /UI Looks like:/ { ui = $4 "x" $6; uipx = ($4 * 2) "x" ($6 * 2) }
    /Main Display: Yes/ { out(); exit }
    END { if (!done) out() }'
}
game_resolution() { # the size a Windows game is started at: the display's, in what Wine counts in
  local sizes=($(display_sizes))
  (( $#sizes == 2 )) || return 0
  [[ "$(onoff retina on)" == on ]] && print -r -- $sizes[1] || print -r -- $sizes[2]
}

# --- state --------------------------------------------------------------------------------------
manifest() { print -r -- "$STEAM_DIR/steamapps/appmanifest_${G_APPID[$1]}.acf"; }
manifest_value() { # <game> <key>
  local f=$(manifest $1)
  [[ ! -f "$f" ]] || sed -n "s/^[[:space:]]*\"$2\"[[:space:]]*\"\\([0-9]*\\)\".*/\\1/p" "$f" | head -1
}
game_state() { # a Windows game: ok, downloading or none. A native one: none, free or full
  local flags
  if [[ "${G_KIND[$1]}" == native ]]; then
    has_fn ${1}_state && ${1}_state || print -r -- none
    return 0
  fi
  flags=$(manifest_value $1 StateFlags)
  # 4 is "fully installed"; Steam adds bits to it while the game runs or an update waits
  if [[ -f "$(game_dir $1)/${G_EXE[$1]}" && "$flags" == <-> ]] && (( flags & 4 )); then print -r -- ok
  elif [[ -n "$flags" ]]; then print -r -- downloading
  else print -r -- none; fi
}
copy_state() { # Steam's copy of a native game, by Steam's own record: ok, downloading or none
  local flags=$(manifest_value $1 StateFlags)
  if [[ "$flags" == <-> ]] && (( flags & 4 )); then print -r -- ok
  elif [[ -n "$flags" ]]; then print -r -- downloading
  else print -r -- none; fi
}
game_runs() { # <game>
  if [[ "${G_KIND[$1]}" == native ]]; then native_process $1; else session_here && game_process $1; fi
}
steam_runs() { session_here && steam_process; }
# Steam has a login it will use by itself at its next start (its own record)
steam_remembers_login() {
  awk -F'"' 'tolower($2) == "rememberpassword" && $4 == "1" { f = 1 } END { exit !f }' "$STEAM_DIR/config/loginusers.vdf" 2>/dev/null
}
# old_ql: a QL on Mac 0.1.0 install. yes: its bottle has not been moved. moving: the bottle is in
# the shared folder and the move did not get to its end (the engine or Wine's update of the
# prefix is still owed: move-ql again finishes it). no: none, or one that was moved whole.
# The note QL on Mac/moved says which: its first line is written when the bottle has arrived,
# its line "... done" when the move is over.
move_done() { [[ -f "$QOM_OLD_QL/moved" ]] && grep -q ' done$' "$QOM_OLD_QL/moved" 2>/dev/null; }
old_ql() {
  if [[ -z "$QOM_OLD_QL" ]]; then print -r -- no
  elif [[ -e "$QOM_OLD_QL/moved" ]]; then
    ! move_done && [[ -f "$BOTTLE/system.reg" ]] && print -r -- moving || print -r -- no
  elif [[ -f "$QOM_OLD_QL/bottle/system.reg" ]]; then print -r -- yes
  else print -r -- no
  fi
}
# old_ql_unused: the older install's folder is there and nothing of it will be used any more: its
# bottle was moved whole, or the shared folder has a bottle of its own (then nothing is moved),
# or it never had a bottle. Not while its bottle still waits for the move, and not half way.
old_ql_unused() {
  [[ -n "$QOM_OLD_QL" && -d "$QOM_OLD_QL" ]] || return 1
  case "$(old_ql)" in
    moving) return 1 ;;
    yes) [[ -f "$BOTTLE/system.reg" ]] ;;
    *) return 0 ;;
  esac
}
# not_moving: nothing starts on a bottle whose move is half done (its registry still names the
# old engine's folder)
not_moving() { [[ "$(old_ql)" != moving ]] || fail "QL on Mac's files are half moved to the shared folder. Finish the move first."; }
# move_owed: this app's only game is Quake Live and an older install's bottle waits for its move
# into a shared folder that has none. Then nothing is installed here first: an install would
# make a bottle, and the move refuses a shared folder that has one.
move_owed() { [[ "$HERE_GAMES" == quakelive && "$(old_ql)" == yes && ! -e "$BOTTLE/system.reg" ]]; }
not_before_move() { ! move_owed || fail "QL on Mac's files are moved to the shared folder first."; }

cmd_paths() {
  print -r -- "root=$WORK"
  print -r -- "engine=$ENGINE"
  print -r -- "bottle=$BOTTLE"
  print -r -- "games=$GAMES_DIR"
  print -r -- "settings=$SETTINGS_DIR"
  print -r -- "backups=$BACKUPS"
  print -r -- "run=$RUN"
  print -r -- "downloads=$DOWNLOADS"
  print -r -- "logs=$LOGS"
  print -r -- "components=$COMPONENTS"
  print -r -- "bundles=$BUNDLES"
  print -r -- "old_ql=$QOM_OLD_QL"
  print -r -- "old_ql_cache=$QOM_OLD_QL_CACHE"
}

# game_lines <game>: a game's lines of status, without its name
game_lines() {
  local g=$1
  print -r -- "kind=${G_KIND[$g]}"
  print -r -- "game=$(game_state $g)"
  print -r -- "game_running=$(game_runs $g && print yes || print no)"
  if [[ "${G_KIND[$g]}" == wine ]]; then
    print -r -- "game_bytes=$(manifest_value $g BytesDownloaded)"
    print -r -- "game_total=$(manifest_value $g BytesToDownload)"
    print -r -- "launch=$(launch_stage $g)"
  else
    print -r -- "bundle=$([[ -d "$BUNDLES/${G_BUNDLE[$g]}" ]] && print yes || print no)"
    # Steam's copy of the game, where its owner's data can be brought in from
    print -r -- "copy=$(copy_state $g)"
    print -r -- "copy_bytes=$(manifest_value $g BytesDownloaded)"
    print -r -- "copy_total=$(manifest_value $g BytesToDownload)"
  fi
  ! has_fn ${g}_status || ${g}_status
}
cmd_status() {
  local sizes=($(display_sizes)) g one=${1:-} others=()
  [[ -z "$one" ]] || need_game "$one"
  print -r -- "layout=$(cat "$WORK/layout" 2>/dev/null || true)"
  print -r -- "engine=$(engine_ok && print ok || print none)"
  print -r -- "components=$(components_state "$COMPONENTS")"
  print -r -- "components_serial=$(engine_serial)"
  print -r -- "bottle=$([[ -f "$BOTTLE/system.reg" ]] && print ok || print none)"
  print -r -- "steam=$([[ -f "$STEAM_DIR/steam.exe" ]] && print ok || print none)"
  print -r -- "steam_login=$(steam_remembers_login && print yes || print no)"
  print -r -- "steam_running=$(steam_runs && print yes || print no)"
  print -r -- "steam_downloading=$(steam_downloading && print yes || print no)"
  print -r -- "session=$(session_here && print running || print none)"
  # any Wine of this Mac, another folder's too (an older install's Steam that is still quitting)
  print -r -- "wine_running=$(any_wine && print yes || print no)"
  print -r -- "retina=$(onoff retina on)"
  print -r -- "retina_applied=$(cat "$BOTTLE/.ql-retina" 2>/dev/null || true)"
  print -r -- "steambg=$(onoff steambg on)"
  print -r -- "quitsteam=$(onoff quitsteam on)"
  print -r -- "display_pixels=${sizes[1]:-}"
  print -r -- "display_points=${sizes[2]:-}"
  print -r -- "busy=$([[ -d "$LOCK" ]] && print yes || print no)"
  print -r -- "apps_open=${(j: :)${(f)"$(apps_open)"}}"
  print -r -- "old_ql=$(old_ql)"
  # (a line only then: a window says that the folder is no longer used; nothing here removes it)
  ! old_ql_unused || print -r -- "old_ql_folder=$QOM_OLD_QL"
  print -r -- "games=$HERE_GAMES"
  print -r -- "logs=$LOGS"
  if [[ -n "$one" ]]; then
    # whose the shared parts are too: the other Windows games that are in the bottle (a line
    # only when there is one)
    for g in $QOM_GAMES; do
      [[ "$g" == "$one" || "${G_KIND[$g]}" != wine || "$(game_state $g)" == none ]] || others+=("${G_TITLE[$g]}")
    done
    (( $#others == 0 )) || print -r -- "shared=${(j: and :)others}"
    game_lines "$one"
  else
    for g in $HERE_GAMES; do game_lines $g | sed "s/^/${g}_/"; done
  fi
}

# --- where a start of a Windows game is ------------------------------------------------------
# Play leaves a note (run/launch-<game>: when, whether Steam already ran, the time as Steam's
# logs write it). From it and from what Steam and glmt have written since, status says how far
# the start is (steam, steamupdate, signin, update, game; failed and stalled once; empty when
# no start is under way or the game draws). app/src/qlom.zsh has the reasoning; here it is per
# game: Steam's lines by the game's app id, and glmt's log of that program.
steam_log_last() { awk -v t="$2" '/^\[20/ && substr($0, 2, 19) >= t { l = $0 } END { print l }' "$STEAM_DIR/logs/$1" 2>/dev/null || true; }
steam_log_has() { awk -v t="$2" -v s="$3" '/^\[20/ && substr($0, 2, 19) >= t && index($0, s) { f = 1 } END { exit !f }' "$STEAM_DIR/logs/$1" 2>/dev/null; }
# steam_began: when the Steam that runs started, as its logs write time (its updater writes
# "Startup - ..." at every start of the client, also when it starts itself anew); empty if never
steam_began() { awk '/^\[20/ && index($0, "] Startup - ") { t = substr($0, 2, 19) } END { print t }' "$STEAM_DIR/logs/bootstrap_log.txt" 2>/dev/null || true; }
# steam_logged_on <since>: by Steam's own word. Its connection log carries the state at the head
# of a line ("[Logged On, 4, 7]", "[Logged Off, 0, 0]", "[Connecting, 4, 0]"); the last such line
# since then decides. A Steam that merely runs is not logged on: one that has just started, or
# hangs before its log-on, runs too (2026-11-27: "the game is starting" was said of one that sat
# two and a half minutes without logging on).
steam_logged_on() {
  awk -v t="$1" '/^\[20/ && substr($0, 2, 19) >= t && match($0, /^\[[^]]*\] \[[A-Za-z ]+, [0-9]+, [0-9]+\]/) {
      on = index(substr($0, 1, RLENGTH), "] [Logged On,") > 0 }
    END { exit !on }' "$STEAM_DIR/logs/connection_log.txt" 2>/dev/null
}
launch_stage_now() { # <game> <warm|cold> <since>
  local line on=0 from=$3 began=$(steam_began)
  # what counts is what Steam wrote since it started: for a Steam that was already there (warm)
  # that is before this start's own time, for one that started itself anew it is after
  [[ "$2" != warm ]] || from=$began
  [[ -z "$began" || ! "$began" > "$from" ]] || from=$began
  ! steam_logged_on "$from" || on=1
  if (( ! on )); then
    case "$(steam_log_last bootstrap_log.txt "$from")" in
      *"Downloading update"*|*"Download complete"*|*"Extracting package"*|*"Installing update"*|*"Committing"*|*"Cleaning up"*)
        print -r -- steamupdate; return ;;
    esac
  fi
  line=$(awk -v t="$3" -v s="AppID ${G_APPID[$1]} state changed" '/^\[20/ && substr($0, 2, 19) >= t && index($0, s) { l = $0 } END { print l }' \
    "$STEAM_DIR/logs/content_log.txt" 2>/dev/null || true)
  case "$line" in *"Update Required"*|*"Update Running"*|*"Update Started"*) print -r -- update; return ;; esac
  if (( on )); then print -r -- game; return; fi
  steam_runs && print -r -- signin || print -r -- steam
}
# note_gone <game>: a start's note with what belongs to it (the line Steam was started with,
# the mark that Steam was started a second time)
note_gone() { rm -f "$RUN/launch-$1" "$RUN/launch-$1".(args|retry)(N); }
launch_stage() { # <game>
  local note="$RUN/launch-$1" t0 warm stamp age stage limit=180
  [[ -f "$note" ]] || return 0
  read -r t0 warm stamp <"$note" || true
  # (the watcher gave the start up: Steam's web helper did not come up, twice. Said once.)
  if [[ "$t0" == stuck ]]; then note_gone $1; print -r -- steamstuck; return 0; fi
  [[ "$t0" == <-> ]] || { note_gone $1; return 0; }
  age=$(( $(date +%s) - t0 ))
  if game_runs $1; then
    # the game draws once glmt has written its first lines since the start
    if [[ -n "$(find "$(game_glmt_log $1)" -newer "$note" -size +0 2>/dev/null)" ]] || (( age > 120 )); then
      note_gone $1
      return 0
    fi
    print -r -- game; return 0
  fi
  if (( age > 12 )) && ! session_here; then note_gone $1; print -r -- failed; return 0; fi
  stage=$(launch_stage_now $1 "$warm" "$stamp")
  case "$stage" in
    steamupdate|update) limit=1800 ;;
    signin) steam_remembers_login || limit=900 ;;   # someone is typing a password
  esac
  if (( age > limit )); then note_gone $1; print -r -- stalled; return 0; fi
  # Steam was started a second time for this start (its web helper had not come up): said
  # until it is past its log-on
  [[ "$stage" != (steam|signin) || ! -f "$note.retry" ]] || stage=steamretry
  print -r -- "$stage"
}

# --- one at a time ------------------------------------------------------------------------------
wine_busy=0   # 1 while a step of this run has Wine going: a cancel then ends that session
lock() { # [quiet]: quiet returns 1 where another command is at work, without a word
  mkdir -p "$WORK"
  if ! mkdir "$LOCK" 2>/dev/null; then
    local pid=$(cat "$LOCK/pid" 2>/dev/null || true)
    if [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null; then
      [[ "${1:-}" != quiet ]] || return 1
      fail "$QOM_NAME is already at work (process $pid)."
    fi
    rm -rf "$LOCK"; mkdir "$LOCK"
  fi
  print -r -- $$ >"$LOCK/pid"
  trap 'rm -rf "$LOCK"' EXIT
  trap 'print -r -u $OUT -- "@error Cancelled"; pkill -P $$ 2>/dev/null || true; (( ! wine_busy )) || wine_stop; exit 130' INT TERM
}
make_root() { mkdir -p "$WORK" "$LOGS"; [[ -f "$WORK/layout" ]] || print -r -- "$QOM_LAYOUT" >"$WORK/layout"; }

# --- the shared parts ---------------------------------------------------------------------------
fetch_engine() {
  local archive="$DOWNLOADS/${ENGINE_URL:t}" pid size
  mkdir -p "$DOWNLOADS"
  # an archive QL on Mac 0.1.0 left in its cache saves the download
  if [[ "$(sha256_of "$archive")" != "$ENGINE_SHA256" && -n "$QOM_OLD_QL_CACHE" && "$(sha256_of "$QOM_OLD_QL_CACHE/${ENGINE_URL:t}")" == "$ENGINE_SHA256" ]]; then
    cp -c "$QOM_OLD_QL_CACHE/${ENGINE_URL:t}" "$archive" 2>/dev/null || cp "$QOM_OLD_QL_CACHE/${ENGINE_URL:t}" "$archive"
  fi
  if [[ "$(sha256_of "$archive")" != "$ENGINE_SHA256" ]]; then
    say "downloading $ENGINE_NAME ($((ENGINE_SIZE / 1048576)) MB)"
    curl -fsL --retry 3 -C - -o "$archive.part" "$ENGINE_URL" &
    pid=$!
    while kill -0 $pid 2>/dev/null; do
      size=0
      [[ ! -f "$archive.part" ]] || size=$(wc -c <"$archive.part" | tr -d ' ')
      print -r -- "@progress $size $ENGINE_SIZE"
      sleep 0.5
    done
    wait $pid || fail "The engine could not be downloaded. Check the connection and install again."
    [[ "$(sha256_of "$archive.part")" == "$ENGINE_SHA256" ]] || { rm -f "$archive.part"; fail "The engine's download is damaged. Install again."; }
    mv -f "$archive.part" "$archive"
  fi
  say "unpacking the engine"
  rm -rf "$ENGINE.new"
  mkdir -p "$ENGINE.new"
  tar -xJf "$archive" -C "$ENGINE.new" --strip-components 1
  ! on_mac || xattr -dr com.apple.quarantine "$ENGINE.new" 2>/dev/null || true
  rm -rf "$ENGINE.new/include" "$ENGINE.new/lib/wine/tests" "$ENGINE.new/lib/wine/x86_64-windows" "$ENGINE.new/share/man"
  [[ -x "$ENGINE.new/bin/wine" && -f "$ENGINE.new/lib/wine/aarch64-unix/winemac.so" && -f "$ENGINE.new/lib/wine/i386-windows/opengl32.dll" ]] ||
    { rm -rf "$ENGINE.new"; fail "The engine's archive is not what was expected."; }
  print -r -- "$ENGINE_SHA256" >"$ENGINE.new/.ql-engine"
  rm -rf "$ENGINE"
  mv "$ENGINE.new" "$ENGINE"
}
# components_wanted: this app's components go into the engine (none there, or older ones)
components_wanted() { [[ "$(components_state "$COMPONENTS")" == (none|old) ]]; }
put_components() {
  [[ "$(components_state "$COMPONENTS")" != missing ]] || fail "This copy of the app has no components ($(components_missing "$COMPONENTS")). Download it again."
  components_apply "$COMPONENTS" 2>>"$LOGS/install.log" || fail "The components did not go into the engine. Details are in $LOGS/install.log."
  glmt_installed || fail "The engine's Mac driver is not the one for the games."
}
# apply_retina: Wine reads RetinaMode when a session starts, so set it with no session before
# and none left after. The games then see the display in pixels (on) or in points (off).
apply_retina() {
  local want=$(onoff retina on)
  [[ "$(cat "$BOTTLE/.ql-retina" 2>/dev/null || true)" != "$want" ]] || return 0
  say "Retina mode $want"
  platform_wine reg add 'HKCU\Software\Wine\Mac Driver' /v RetinaMode /d "${${want:#off}:+y}${${want:#on}:+n}" /f >>"$LOGS/install.log" 2>&1 ||
    { wine_stop; fail "The bottle's settings could not be written. Details are in $LOGS/install.log."; }
  wine_stop
  print -r -- "$want" >"$BOTTLE/.ql-retina"
}
make_bottle() {
  mkdir -p "$BOTTLE" "$LOGS"
  wine_busy=1
  if [[ ! -f "$BOTTLE/system.reg" ]]; then
    say "creating the bottle (about a minute)"
    platform_wine wineboot --init >>"$LOGS/install.log" 2>&1 || { wine_stop; fail "Wine could not create the bottle. Details are in $LOGS/install.log."; }
    wine_wait
    [[ -f "$BOTTLE/user.reg" ]] || fail "Wine did not create the bottle. Details are in $LOGS/install.log."
    platform_wine reg add 'HKCU\Software\Wine\WineDbg' /v ShowCrashDialog /t REG_DWORD /d 0 /f >>"$LOGS/install.log" 2>&1 || true
    wine_stop
    print -r -- "$ENGINE_NAME" >"$BOTTLE/.ql-bottle"
  fi
  apply_retina
  wine_busy=0
}
install_steam() {
  [[ ! -f "$STEAM_DIR/steam.exe" ]] || return 0
  local setup="$DOWNLOADS/SteamSetup.exe"
  mkdir -p "$DOWNLOADS"
  [[ -s "$setup" || -z "$QOM_OLD_QL_CACHE" || ! -s "$QOM_OLD_QL_CACHE/SteamSetup.exe" ]] || cp "$QOM_OLD_QL_CACHE/SteamSetup.exe" "$setup"
  [[ -s "$setup" ]] || { say "downloading SteamSetup.exe from Valve"; curl -fsL --retry 3 -o "$setup.part" "$STEAM_SETUP_URL" || fail "Steam's installer could not be downloaded. Check the connection and install again."; mv -f "$setup.part" "$setup"; }
  say "installing Steam (Valve's installer, silently)"
  wine_busy=1
  platform_wine "$setup" /S >>"$LOGS/install.log" 2>&1 || { wine_stop; fail "Valve's installer failed. Details are in $LOGS/install.log."; }
  wine_wait
  wine_busy=0
  [[ -f "$STEAM_DIR/steam.exe" ]] || fail "Valve's installer ended without installing Steam. Details are in $LOGS/install.log."
}
# launch <args...>: Wine in the bottle, detached, so that it outlives this script and the app
launch() {
  platform_env
  platform_rules
  mkdir -p "$LOGS"
  # (anything but the request to quit is a new start: an older request no longer counts)
  [[ "$*" == *" -shutdown" ]] || rm -f "$RUN/quit-asked"
  print -r -- "=== $(date '+%F %T') $*" >>"$LOGS/wine.log"
  ( cd "$BOTTLE" && env "${U[@]}" "${E[@]}" nohup "$ENGINE/bin/wine" "$@" </dev/null >>"$LOGS/wine.log" 2>&1 & )
}
# a new session's logs start afresh; the one before stays as <log>.1. Only when no session runs:
# a second game of a running session must not take the first one's log away.
rotate_logs() {
  local f
  mkdir -p "$LOGS"
  for f in "$LOGS"/wine.log "$LOGS"/glmt-*.log(N); do
    [[ ! -s "$f" ]] || mv -f "$f" "$f.1"
  done
  : >"$LOGS/wine.log"
}
# before_session: what has to be right before Wine starts where no session runs
before_session() {
  ! components_wanted || put_components
  apply_retina
  rotate_logs
}
need_shared() { engine_ok && [[ -f "$STEAM_DIR/steam.exe" ]] || fail "Install first."; }

# --- commands -----------------------------------------------------------------------------------
# shared_steps <of>: the four steps every way to Steam begins with (n counts them, the caller's)
shared_steps() {
  session_here && components_wanted && fail "Quit Steam first: the engine's files can't be replaced while it runs."
  step $((++n)) $1 "Wine"
  engine_ok || fetch_engine
  step $((++n)) $1 "Graphics for the games on Metal"
  ! components_wanted || put_components
  glmt_installed || fail "The engine's Mac driver is not the one for the games. Repair puts it back."
  step $((++n)) $1 "A Windows environment"
  make_bottle
  step $((++n)) $1 "Steam"
  install_steam
}
steam_page() { # <game>: Steam's install page for it
  session_here || rotate_logs
  launch "$STEAM_EXE" $STEAM_ARGS "steam://install/${G_APPID[$1]}"
  (( pretend )) || sleep 2   # (one page after the other: Steam takes each as its own request)
}
cmd_install() {
  (( $# )) || fail "usage: install <game>..."
  local g wine=() native=() n=0 of=0
  for g in "$@"; do need_game "$g"; [[ "${G_KIND[$g]}" == wine ]] && wine+=($g) || native+=($g); done
  need_mac
  lock
  make_root
  log_to "install $*"
  (( $#wine == 0 )) || of=$(( 4 + $#wine ))
  of=$(( of + $#native ))
  if (( $#wine )); then
    not_moving
    not_before_move
    shared_steps $of
    for g in $wine; do
      step $((++n)) $of "${G_TITLE[$g]}, in Steam"
      [[ "$(game_state $g)" == ok ]] || steam_page $g
    done
  fi
  for g in $native; do
    step $((++n)) $of "${G_TITLE[$g]}'s free data"
    [[ "$(game_state $g)" != none ]] || ${g}_import free
  done
  print -r -- "@done"
}

# steam-copy <game>: a native game runs without Wine, but its owner's data is in Steam. This
# is the way to it: the shared steps, then Steam's install page for the game. The player signs
# in and installs it there; import <game> steam then brings the data in.
cmd_steam_copy() {
  local g=${1:-} n=0
  need_game "$g"
  [[ "${G_KIND[$g]}" == native ]] || fail "${G_TITLE[$g]} is installed with: install $g"
  need_mac
  lock
  make_root
  log_to "steam-copy $*"
  shared_steps 5
  step $((++n)) 5 "${G_TITLE[$g]}, in Steam"
  [[ "$(copy_state $g)" == ok ]] || steam_page $g
  print -r -- "@done"
}

cmd_play() {
  local g=${1:-}
  need_game "$g"
  need_mac
  if [[ "${G_KIND[$g]}" == native ]]; then
    local bundle="$BUNDLES/${G_BUNDLE[$g]}" o=() e
    [[ "$(game_state $g)" != none ]] || fail "${G_TITLE[$g]} has no data yet."
    [[ -d "$bundle" ]] || fail "This app has no ${G_BUNDLE[$g]}."
    if game_runs $g; then print -r -- "@done running"; return; fi
    # Through Launch Services, so that macOS takes the process for a game (Game Mode): the
    # bundle's executable started by its path from here is not taken for one.
    # (<game>_before_open: what the game's own script writes before a start, its configs;
    # <game>_open_env only says the bundle's environment, env asks it too)
    ! has_fn ${g}_before_open || ${g}_before_open
    OPENV=()
    ! has_fn ${g}_open_env || ${g}_open_env
    for e in $OPENV; do o+=(--env "$e"); done
    mkdir -p "$LOGS"
    ${QOM_TEST_OPEN:-open} -n -a "$bundle" "${o[@]}" || fail "macOS does not open ${G_BUNDLE[$g]}."
    print -r -- "@done started"
    return
  fi
  not_moving
  need_shared
  [[ "$(game_state $g)" == ok ]] || fail "${G_TITLE[$g]} is not installed yet."
  if game_runs $g; then print -r -- "@done running"; return; fi
  # a start of this game is under way and Steam is there: no second steam.exe is put behind
  # the first (a Steam that hangs before its log-on would take both, one after the other,
  # whenever it comes back)
  if [[ -f "$RUN/launch-$g" ]] && steam_runs && [[ "$(launch_stage $g)" == (steamupdate|signin|steamretry|update|game) ]]; then
    print -r -- "@done starting"; return
  fi
  lock
  make_root
  mkdir -p "$RUN"
  local warm=cold silent=()
  if ! session_here; then
    before_session
  elif components_wanted; then
    fail "Quit Steam first: this version's files go into the engine before the game starts."
  fi
  glmt_installed || fail "The graphics for the games are not in the engine. Repair puts them back."
  # a Steam that is already there is logged on (or shows its window): nothing to wait for
  ! steam_runs || warm=warm
  # Without its window once it can sign in by itself; a Steam that already runs keeps its own.
  [[ "$(onoff steambg on)" != on ]] || ! steam_remembers_login || silent=(-silent)
  GARGS=()
  ${g}_prepare
  # (a notification's banner over the game's Space costs it frames for seconds: a Focus of the
  # player's own, by two Shortcuts, if they exist. scripts/common.zsh)
  (( pretend )) || focus_on
  note_gone $g
  print -r -- "$(date +%s) $warm $(date '+%Y-%m-%d %H:%M:%S')" >"$RUN/launch-$g"
  # (the line Steam is started with, kept for the watcher: it starts Steam once more with it
  # if Steam's web helper does not come up)
  print -r -l -- $silent -applaunch "${G_APPID[$g]}" "${GARGS[@]}" >"$RUN/launch-$g.args"
  launch "$STEAM_EXE" $STEAM_ARGS $silent -applaunch "${G_APPID[$g]}" "${GARGS[@]}"
  game_watch $g
  print -r -- "@done started"
}

cmd_steam() {
  need_mac
  not_moving
  need_shared
  lock
  session_here || before_session
  launch "$STEAM_EXE" $STEAM_ARGS "steam://open/main"
  print -r -- "@done"
}

# end_session: Steam's own way out first (steam.exe -shutdown), so that it finishes what it is
# doing: after a game that is the sync of the game's config to Steam Cloud. Twenty seconds for
# that, then the session ends whatever is left in it.
STEAM_QUIT_LIMIT=20   # seconds Steam gets to quit by itself, then the session is ended
quit_asked_lately() {
  local t=$(cat "$RUN/quit-asked" 2>/dev/null || true)
  [[ "$t" == <-> ]] && (( $(date +%s) - t < STEAM_QUIT_LIMIT + 10 ))
}
end_session() {
  local i g
  rm -f "$RUN"/launch-*(N)
  engine_ok || return 0
  # (from here on a cancel ends the session too: a request to quit that is left with a Steam
  # that hangs is taken whenever it comes back, in the middle of the next start)
  wine_busy=1
  if steam_runs && [[ -f "$STEAM_DIR/steam.exe" ]]; then
    # Steam is asked once: a second run a moment later (a stop typed right behind the quit
    # that follows a game) starts no Wine for a Steam that is already going, it waits for it
    if quit_asked_lately; then
      say "Steam was asked to quit a moment ago: waiting for it"
    else
      say "asking Steam to quit (it gets $STEAM_QUIT_LIMIT s)"
      mkdir -p "$RUN"; date +%s >"$RUN/quit-asked"
      launch "$STEAM_EXE" -shutdown
    fi
    for (( i = 0; i < STEAM_QUIT_LIMIT * 2; i++ )); do
      (( pretend )) || sleep 0.5
      steam_runs || break
    done
    ! steam_runs || say "Steam did not quit by itself in $STEAM_QUIT_LIMIT s: the session is ended"
  fi
  wine_stop
  wine_busy=0
  (( pretend )) || focus_off
  for g in $HERE_GAMES; do ! has_fn ${g}_put_back || ${g}_put_back; done
}
# game_watch <game>: the one process a start leaves behind ("qom.zsh watch <game>"). It waits
# until the game's process has come and gone (scripts/common.zsh, watch_game: looked for every
# five seconds only until it is there, then blocked on, so nothing of it runs on a timer while
# the game is played) and then does everything that follows a game: the Focus off, the game's
# own tidying (Quake 4's config values put back), Steam by the rule. One per game: a second
# start while one waits leaves no second one.
# QOM_TEST_WATCH=1 has it under a pretend engine too, for the program QOM_TEST_GAME_EXE names
# (never a real game's name: a test must not be taken for a game by anything else on the Mac).
WATCH_LIMIT=600   # seconds a watcher looks for a game that does not come (every five), then gives up
game_watch() {
  (( ! pretend )) || [[ -n "${QOM_TEST_WATCH:-}" ]] || return 0
  ! watcher_runs "$here/qom.zsh" "watch $1" || return 0
  mkdir -p "$RUN" "$LOGS"
  ( nohup "$here/qom.zsh" watch "$1" </dev/null >>"$LOGS/install.log" 2>&1 & )
}
# Steam's web helper that does not come up. Seen three times (2026-11-21, 2026-11-23,
# 2026-11-27), each time at the first start after an engine's files were newly written: the
# helper writes its first lines and nothing more, never starts its child processes or its
# message loop, and Steam, which waits for it before its log-on, sits for two minutes and
# longer. A second start of Steam works. The cause is not known; this is a way round it, not
# a cure: the watcher looks once, STEAM_RETRY_AFTER seconds into a start, and if the helper
# has not reached its message loop (and Steam is not downloading an update of itself, and has
# not logged on anyway) it ends the session and starts Steam again with the same line. Once:
# if the second start is the same, the start is given up and said (launch=steamstuck).
STEAM_RETRY_AFTER=45
helper_stalled() {
  local began=$(steam_began)
  [[ -n "$began" ]] || return 1
  steam_log_has webhelper.txt "$began" "Startup - webhelper launched" || return 1
  ! steam_log_has webhelper.txt "$began" "Starting message loop" || return 1
  case "$(steam_log_last bootstrap_log.txt "$began")" in
    *"Downloading update"*|*"Download complete"*|*"Extracting package"*|*"Installing update"*|*"Committing"*|*"Cleaning up"*) return 1 ;;
  esac
  ! steam_logged_on "$began" || return 1
}
unlock() { rm -rf "$LOCK"; trap - EXIT INT TERM; }
# helper_watch <game> <exe> <every> <after>: 0 to go on and wait for the game, 1 when the start
# was given up (said, the session ended)
helper_watch() {
  local g=$1 exe=$2 every=$3 after=$4 tries=0 t0 args
  while :; do
    t0=$(cut -d' ' -f1 "$RUN/launch-$g" 2>/dev/null || true)
    [[ "$t0" == <-> ]] || return 0
    while (( $(date +%s) - t0 < after )); do
      [[ -z "$(game_pids "$exe")" ]] || return 0
      sleep $every
      [[ -f "$RUN/launch-$g" ]] && session_here || return 0
    done
    [[ -z "$(game_pids "$exe")" ]] && helper_stalled || return 0
    [[ -s "$RUN/launch-$g.args" ]] || return 0
    lock quiet || return 0
    if (( tries++ )); then
      say "$(date '+%F %T') Steam's web helper did not come up at the second start either: the start of ${G_TITLE[$g]} is given up and the session ended"
      wine_busy=1; wine_stop; wine_busy=0
      (( pretend )) || focus_off
      ! has_fn ${g}_put_back || ${g}_put_back
      note_gone $g
      print -r -- "stuck $(date '+%Y-%m-%d %H:%M:%S')" >"$RUN/launch-$g"
      unlock
      return 1
    fi
    say "$(date '+%F %T') Steam's web helper did not come up in $after s: the session is ended and Steam started again, once"
    args=("${(@f)$(<"$RUN/launch-$g.args")}")
    wine_busy=1; wine_stop; wine_busy=0
    print -r -- "$(date +%s) cold $(date '+%Y-%m-%d %H:%M:%S')" >"$RUN/launch-$g"
    : >"$RUN/launch-$g.retry"
    launch "$STEAM_EXE" $STEAM_ARGS "${args[@]}"
    unlock
  done
}
cmd_watch() {
  local g=${1:-} exe came every=5
  need_game "$g"
  [[ "${G_KIND[$g]}" == wine ]] || return 0
  exe=${G_EXE[$g]}
  local limit=$WATCH_LIMIT after=$STEAM_RETRY_AFTER
  if (( pretend )); then
    exe=${QOM_TEST_GAME_EXE:-qom-test-game.exe} every=${QOM_TEST_WATCH_EVERY:-5} limit=${QOM_TEST_WATCH_LIMIT:-$WATCH_LIMIT}
    after=${QOM_TEST_RETRY_AFTER:-0}   # (a test that is not about the helper does not wait for the look)
  fi
  helper_watch "$g" "$exe" $every $after || return 0
  watch_game "$exe" $every $limit
  (( pretend )) || focus_off
  if [[ "$WATCHED" == came ]]; then cmd_after_game "$g"
  else
    say "$(date '+%F %T') ${G_TITLE[$g]} did not start within $(( limit / 60 )) minutes ($limit s): the watcher gives up"
    cmd_after_game "$g" never
  fi
}
cmd_after_game() {
  local g=${1:-}
  need_game "$g"
  [[ "${G_KIND[$g]}" == wine ]] || { print -r -- "@done"; return; }
  # the start is over, whichever way: its note goes (no window may have asked status since)
  note_gone $g
  ! has_fn ${g}_put_back || ${g}_put_back
  # never: the start did not reach the game. Steam is then quit only as when an app closes: if
  # none is open (nobody is there for it), no game runs and nothing downloads. With an app open
  # it is left alone: the player may be at Steam's window, signing in.
  if [[ "${2:-}" == never ]]; then cmd_quit_steam closed; else cmd_quit_steam auto; fi
}
# cmd_quit_steam [auto|closed|force]. closed: an app has closed (app-close's own word).
cmd_quit_steam() {
  local how=${1:-} g running=() open
  for g in $QOM_GAMES; do [[ "${G_KIND[$g]}" != wine ]] || ! game_runs $g || running+=("${G_TITLE[$g]}"); done
  open=($(apps_open))
  case "$how" in
    auto|closed)
      (( $#running == 0 )) || { print -r -- "@done kept game"; return; }
      ! steam_downloading || { print -r -- "@done kept downloading"; return; }
      if (( $#open )); then
        # an app is open. After a game its setting decides; another app closing changes nothing
        [[ "$how" == auto ]] || { print -r -- "@done kept app"; return; }
        [[ "$(onoff quitsteam on)" == on ]] || { print -r -- "@done kept setting"; return; }
      fi ;;
    force) ;;
    "")
      if (( $#running )); then print -r -- "@confirm ${(j: and :)running} is running. Quit Steam anyway?"; exit 3; fi
      if steam_downloading; then print -r -- "@confirm Steam is downloading. Quit it anyway?"; exit 3; fi ;;
    *) fail "usage: quit-steam [auto|force]" ;;
  esac
  # (the player's own stop also ends a start that was under way: its note goes at once, so that
  # status does not go on saying how far it is, or call it failed)
  [[ "$how" == (auto|closed) ]] || rm -f "$RUN"/launch-*(N)
  session_here || { print -r -- "@done none"; return; }
  # (a window and the process a start left behind may both come here when a game ends: one of
  # them ends the session, the other finds it at work or gone)
  if [[ "$how" == (auto|closed) ]]; then lock quiet || { print -r -- "@done kept busy"; return; }
  elif ! lock quiet; then
    # (another run is at work: if it is the one that quits Steam, that is what was asked for)
    if quit_asked_lately; then print -r -- "@done quit"; return; fi
    lock
  fi
  end_session
  print -r -- "@done quit"
}
cmd_app_open() {
  [[ "${1:-}" == [A-Za-z0-9_-]## && "${2:-}" == <-> ]] || fail "usage: app-open <name> <pid>"
  mkdir -p "$RUN"
  print -r -- "$2" >"$RUN/$1.app"
  print -r -- "@done"
}
cmd_app_close() {
  [[ "${1:-}" == [A-Za-z0-9_-]## ]] || fail "usage: app-close <name>"
  rm -f "$RUN/$1.app"
  cmd_quit_steam closed
}

cmd_set() {
  local a=${1:-} b=${2:-} c=${3:-} pattern ok=0
  # (a window of one game says "set <game> retina off" as it says its own: the shared ones
  # are shared however they are said)
  ! is_game "$a" || [[ "$b" != (retina|steambg|quitsteam) ]] || { a=$b b=$c; }
  case "$a=$b" in
    retina=on|retina=off|steambg=on|steambg=off|quitsteam=on|quitsteam=off)
      conf_set shared "$a" "$b"; print -r -- "@done"; return ;;
  esac
  is_game "$a" && (( ${HERE_GAMES[(I)$a]} )) && has_fn ${a}_keys ||
    fail "usage: set retina|steambg|quitsteam on|off, or set <game> <key> <value>"
  for pattern in $(${a}_keys); do [[ "$b=$c" == ${~pattern} ]] && ok=1; done
  (( ok )) || fail "${G_TITLE[$a]} has: $(${a}_keys)"
  if has_fn ${a}_set && ${a}_set "$b" "$c"; then :; else conf_set "$a" "$b" "$c"; fi
  print -r -- "@done"
}

# native_script <game> <args...>: the game's own script, asked with the folders the backend
# uses (each game's file has that call: quake_q1, quake2_q2; <game>_script if a file names one)
native_script() {
  local g=$1; shift
  if has_fn ${g}_script; then ${g}_script "$@"
  elif [[ "$g" == quake ]] && has_fn quake_q1; then quake_q1 "$@"
  elif [[ "$g" == quake2 ]] && has_fn quake2_q2; then quake2_q2 "$@"
  else return 127; fi
}
need_native() { # <game>: one of this app's native games, with its script
  need_game "${1:-}"
  [[ "${G_KIND[$1]}" == native ]] || fail "${G_TITLE[$1]} is a Windows game: Steam has its files."
}
# check <game> folder <dir>: nothing is made here, not the shared folder and not a log: the
# script's lines go through as they are.
cmd_check() {
  local g=${1:-} out
  need_native "$g"
  [[ "${2:-}" == folder && "${3:-}" == /* ]] || fail "usage: check $g folder /a/folder"
  out=$(native_script $g check folder "$3" 2>/dev/null) || true
  out=$(print -r -- "$out" | grep -E '^(folder|folder_state|folder_message)=' || true)
  [[ -n "$out" ]] || fail "${G_TITLE[$g]}'s script did not look at the folder."
  print -r -- "$out"
}
cmd_source() {
  local g=${1:-}
  need_native "$g"
  native_script $g source 2>/dev/null || fail "${G_TITLE[$g]}'s script did not answer."
}

cmd_import() {
  local g=${1:-}
  need_game "$g"
  [[ "${G_KIND[$g]}" == native ]] && has_fn ${g}_import || fail "${G_TITLE[$g]} has nothing to import: Steam installs it."
  lock
  make_root
  log_to "import $*"
  game_runs $g && fail "Quit ${G_TITLE[$g]} first."
  mkdir -p "$GAMES_DIR/$g"
  # (which source is chosen is the game script's own record, the one its bundle's first-start
  # window goes by: nothing of it is kept a second time here)
  ${g}_import "${2:-}"
  print -r -- "@done $(game_state $g)"
}

cmd_mod() {
  [[ "${1:-}" == quake4 ]] || fail "usage: mod quake4 <q4max082.zip>"
  need_game quake4
  lock
  trap 'rm -rf "$LOCK" "$RUN/quake4-mod-adding"' EXIT
  log_to "mod $*"
  quake4_mod_install "${2:-}"
  print -r -- "@done"
}

cmd_repair() {
  local g=${1:-}
  [[ -z "$g" ]] || need_game "$g"
  need_mac
  lock
  make_root
  log_to "repair $*"
  not_moving
  not_before_move
  session_here && fail "Quit Steam first."
  step 1 3 "Wine"
  if ! engine_ok || [[ ! -x "$ENGINE/bin/wine" || ! -f "$UNIX_DIR/ntdll.so" ]]; then fetch_engine; fi
  step 2 3 "Graphics for the games on Metal"
  # (also when the engine's are the same number with other files: that is what repair is for.
  # Never older ones over newer.)
  [[ "$(components_state "$COMPONENTS")" != missing ]] || fail "This copy of the app has no components ($(components_missing "$COMPONENTS")). Download it again."
  (( $(<"$COMPONENTS/SERIAL") < $(engine_serial) )) || put_components
  step 3 3 "A Windows environment"
  rm -f "$BOTTLE/.ql-retina"
  make_bottle
  if [[ -n "$g" && "${G_KIND[$g]}" == wine && -f "$STEAM_DIR/steam.exe" && "$(game_state $g)" != none ]]; then
    rotate_logs
    launch "$STEAM_EXE" $STEAM_ARGS "steam://validate/${G_APPID[$g]}"
  fi
  print -r -- "@done"
}

cmd_uninstall() {
  local what=${1:-} g dir keep f left=0
  [[ "$what" == everything ]] || need_game "$what"
  lock
  log_to "uninstall $*"
  if [[ "$what" == everything ]]; then
    if engine_ok; then end_session; fi
    session_here && fail "Steam or a game still runs. Quit them first."
    # the player's own files are kept, as a single game's uninstall keeps them: the Windows
    # games' configs with their folders, the native games' folders whole
    keep="$BACKUPS/everything.$(date +%Y%m%d-%H%M%S)"
    for g in $QOM_GAMES; do
      if [[ "${G_KIND[$g]}" == wine ]]; then
        dir=$(game_dir $g)
        for f in "$dir"/**/*.cfg(N.); do
          mkdir -p "$keep/$g/${${f:h}#$dir}"
          cp -p "$f" "$keep/$g/${${f:h}#$dir}/"
        done
      elif [[ -d "$GAMES_DIR/$g" ]]; then
        mkdir -p "$keep"
        mv "$GAMES_DIR/$g" "$keep/$g"
      fi
    done
    rm -rf "$ENGINE" "$ENGINE.new" "$BOTTLE" "$GAMES_DIR" "$SETTINGS_DIR" "$RUN" "$DOWNLOADS" "$WORK/compatdb.rules" "$WORK/layout"
    rm -rf "$LOCK"
    rmdir "$WORK" 2>/dev/null || true   # (the backups keep it)
    print -r -- "@done"
    return
  fi
  g=$what
  game_runs $g && fail "Quit ${G_TITLE[$g]} first."
  if [[ "${G_KIND[$g]}" == wine ]]; then
    session_here && fail "Quit Steam first: it holds the game's files."
    dir=$(game_dir $g)
    # the player's configs are kept: every .cfg of the game's folders, with its path
    keep="$BACKUPS/$g-configs.$(date +%Y%m%d-%H%M%S)"
    for f in "$dir"/**/*.cfg(N.); do
      mkdir -p "$keep/${${f:h}#$dir}"
      cp -p "$f" "$keep/${${f:h}#$dir}/"
    done
    rm -rf "$dir" "$(manifest $g)"
    rm -f "$SETTINGS_DIR/$g.conf"; note_gone $g
  else
    # (a native game's folder holds the player's own files too: configs, demos, screenshots.
    # Moved aside, not deleted.)
    [[ ! -d "$GAMES_DIR/$g" ]] || { mkdir -p "$BACKUPS"; mv "$GAMES_DIR/$g" "$BACKUPS/$g.$(date +%Y%m%d-%H%M%S)"; }
    rm -f "$SETTINGS_DIR/$g.conf"
  fi
  # the engine, the bottle and Steam stay: "everything" takes them. Said when nothing is left.
  for g in $QOM_GAMES; do
    if [[ "${G_KIND[$g]}" == wine ]]; then [[ "$(game_state $g)" == none ]] || left=1
    elif (( ${HERE_GAMES[(I)$g]} )); then [[ "$(game_state $g)" == none ]] || left=1; fi
  done
  (( left )) && print -r -- "@done" || print -r -- "@done last"
}

cmd_env() {
  local g=${1:-}
  platform_env
  print -r -l -- "${E[@]}"
  [[ -z "$g" ]] && return 0
  need_game "$g"
  if [[ "${G_KIND[$g]}" == wine ]]; then
    print -r -- "args: -applaunch ${G_APPID[$g]} (the game's own are made at the start: ${g}_prepare writes files)"
  else
    OPENV=(); ! has_fn ${g}_open_env || ${g}_open_env
    print -r -- "open: $BUNDLES/${G_BUNDLE[$g]} ${OPENV[@]}"
  fi
}

# --- an older install -----------------------------------------------------------------------------
# Both commands change where the player's files are. Outside a sandbox they run only with
# QOM_CONFIRMED=1 (the app asks first), and never beside a Wine session of any folder.
confirmed() { (( sandbox )) || [[ "${QOM_CONFIRMED:-0}" == 1 ]] || fail "This moves files of an installed game: it runs only when it has been confirmed (QOM_CONFIRMED=1)."; }
same_volume() { [[ "$(df -P "$1" | awk 'NR == 2 { print $1 }')" == "$(df -P "$2" | awk 'NR == 2 { print $1 }')" ]]; }

# move-ql: QL on Mac 0.1.0's bottle (Steam with its login, Quake Live, the configs) becomes the
# shared bottle. docs/platform.md, "Moving a 0.1.0 install". Steps 4 on can be run again.
cmd_move_ql() {
  local old="$QOM_OLD_QL" v key
  confirmed
  need_mac
  [[ -n "$old" ]] || fail "No older install is looked for here."
  any_wine && fail "Quit Steam and the games first: a Wine session runs."
  lock
  make_root
  log_to move-ql
  # (an install that was cancelled leaves an empty bottle folder: a move onto a folder that is
  # there would put the bottle inside it. An empty one goes; anything else is a bottle.)
  [[ ! -d "$BOTTLE" ]] || rmdir "$BOTTLE" 2>/dev/null || true
  if [[ -e "$BOTTLE" ]]; then
    [[ -e "$old/moved" && -f "$BOTTLE/system.reg" ]] || fail "The shared folder has a bottle already. QL on Mac's is left where it is."
    say "the bottle was moved before: the engine and the bottle's update again"
  else
    [[ -f "$old/bottle/system.reg" ]] || fail "No QL on Mac install with a bottle in $old."
    [[ -d "$old/.lock" ]] && fail "QL on Mac is at work. Let it finish first."
    same_volume "$old/bottle" "$WORK" || fail "QL on Mac's files and the shared folder are on two volumes: nothing was moved."
    step 1 4 "Moving Steam and Quake Live"
    mv "$old/bottle" "$BOTTLE"
    [[ -f "$BOTTLE/system.reg" && ! -e "$old/bottle" ]] || fail "The bottle did not arrive whole in $BOTTLE."
    print -r -- "$(date '+%F %T') the bottle is in $BOTTLE" >"$old/moved"
    # its settings: the frame cap is Quake Live's, the rest is shared
    if [[ -f "$old/settings.conf" ]]; then
      v=$(sed -n 's/^fps=//p' "$old/settings.conf" | tail -1); [[ -z "$v" ]] || conf_set quakelive fps "$v"
      for key in retina quitsteam steambg; do
        v=$(sed -n "s/^$key=//p" "$old/settings.conf" | tail -1); [[ -z "$v" ]] || conf_set shared $key "$v"
      done
    fi
  fi
  step 2 4 "Wine"
  engine_ok || fetch_engine
  step 3 4 "Graphics for the games on Metal"
  ! components_wanted || put_components
  glmt_installed || fail "The engine's Mac driver is not the one for the games."
  # The prefix's registry names the old engine's folder (its fonts). Wine writes those entries
  # when it updates a prefix, and updates only when the engine's wine.inf has another date than
  # the prefix's stamp (.update-timestamp): an engine from the same archive has the same, so
  # the stamp is taken away and Wine's own start of a session (wineboot --init) updates.
  # NOT wineboot -u: by its source (programs/wineboot/wineboot.c at the engine's commit) an
  # update that is not an init goes on to run the registry's Run keys, and Steam puts itself
  # there ("steam.exe -silent", read in two bottles): -u would start Steam, signing in with the
  # remembered login, in the middle of a move.
  step 4 4 "Updating the Windows environment"
  wine_busy=1
  rm -f "$BOTTLE/.update-timestamp"
  platform_wine wineboot --init >>"$LOGS/install.log" 2>&1 || { wine_stop; fail "Wine could not update the bottle. Details are in $LOGS/install.log."; }
  wine_wait
  wine_stop
  wine_busy=0
  [[ -s "$BOTTLE/.update-timestamp" ]] || fail "Wine did not update the bottle. Details are in $LOGS/install.log."
  print -r -- "$ENGINE_NAME" >"$BOTTLE/.ql-bottle"
  move_done || print -r -- "$(date '+%F %T') the engine is in $ENGINE and Wine has updated the bottle: done" >>"$old/moved"
  print -r -- "@done"
}

# adopt quake4 <bottle>: Quake 4 as another bottle's Steam has it (the game's folder with the
# player's configs and mod, and Steam's manifest of it) copied into the shared bottle's Steam.
# A copy (on APFS a clone): the other bottle keeps its own.
cmd_adopt() {
  local g=${1:-} from=${2:-} src dst
  [[ "$g" == quake4 && "$from" == /* ]] || fail "usage: adopt quake4 /the/other/bottle"
  need_game $g
  confirmed
  any_wine && fail "Quit Steam and the games first: a Wine session runs."
  src="$from/drive_c/Program Files (x86)/Steam/steamapps"
  dst="$STEAM_DIR/steamapps"
  [[ -f "$src/appmanifest_${G_APPID[$g]}.acf" && -f "$src/common/${G_STEAMDIR[$g]}/${G_EXE[$g]}" ]] || fail "No ${G_TITLE[$g]} in that bottle's Steam."
  [[ -f "$STEAM_DIR/steam.exe" ]] || fail "The shared bottle has no Steam yet. Install first."
  [[ ! -e "$dst/common/${G_STEAMDIR[$g]}" && ! -e "$dst/appmanifest_${G_APPID[$g]}.acf" ]] || fail "${G_TITLE[$g]} is in the shared bottle already."
  lock
  log_to "adopt $*"
  mkdir -p "$dst/common"
  rm -rf "$dst/common/${G_STEAMDIR[$g]}.new"
  cp -c -R -p "$src/common/${G_STEAMDIR[$g]}" "$dst/common/${G_STEAMDIR[$g]}.new" 2>/dev/null ||
    { rm -rf "$dst/common/${G_STEAMDIR[$g]}.new"; cp -R -p "$src/common/${G_STEAMDIR[$g]}" "$dst/common/${G_STEAMDIR[$g]}.new"; } ||
    { rm -rf "$dst/common/${G_STEAMDIR[$g]}.new"; fail "The game's files could not be copied."; }
  mv "$dst/common/${G_STEAMDIR[$g]}.new" "$dst/common/${G_STEAMDIR[$g]}"
  cp -p "$src/appmanifest_${G_APPID[$g]}.acf" "$dst/"
  print -r -- "@done"
}

case "${1:-}" in
  paths) cmd_paths ;;
  status) shift; cmd_status "$@" ;;
  install) shift; cmd_install "$@" ;;
  steam-copy) shift; cmd_steam_copy "$@" ;;
  play) shift; cmd_play "$@" ;;
  steam) cmd_steam ;;
  quit-steam|stop) shift; cmd_quit_steam "$@" ;;
  app-open) shift; cmd_app_open "$@" ;;
  app-close) shift; cmd_app_close "$@" ;;
  after-game) shift; cmd_after_game "$@" ;;
  watch) shift; cmd_watch "$@" ;;
  set) shift; cmd_set "$@" ;;
  import) shift; cmd_import "$@" ;;
  check) shift; cmd_check "$@" ;;
  source) shift; cmd_source "$@" ;;
  mod) shift; cmd_mod "$@" ;;
  repair) shift; cmd_repair "$@" ;;
  uninstall) shift; cmd_uninstall "$@" ;;
  env) shift; cmd_env "$@" ;;
  move-ql) cmd_move_ql ;;
  adopt) shift; cmd_adopt "$@" ;;
  *) print -r -- "usage: qom.zsh paths | status [game] | install <game>... | steam-copy <game> | play <game> | steam | quit-steam [auto|force] | app-open <name> <pid> | app-close <name> | set ... | import <game> steam|free|<folder> | check <game> folder <dir> | source <game> | mod quake4 <zip> | repair [game] | uninstall <game>|everything | env [game] | move-ql | adopt quake4 <bottle>" >&2; exit 2 ;;
esac
