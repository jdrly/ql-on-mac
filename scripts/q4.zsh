#!/bin/zsh
# Quake 4 (Steam app 2210) on glmt: build this branch's glmt, start the game with it, read its logs.
# The bring-up stage: docs/games/q4.md says what glmt gives the game so far and what a start shows.
#
#   scripts/q4.zsh build     this checkout's glmt: tests, libglmt.dylib, the Quake Live pixel checks.
#                            Into glmt/build here; nothing goes into an engine. Starts nothing of Wine
#   scripts/q4.zsh play      Quake 4 through Steam, on that library
#   scripts/q4.zsh debug     play with everything logged, and the logs followed in this terminal
#                            (Ctrl-C ends the following, not the game): glmt's debug lines, a
#                            statistics line every 250 frames, three frames with every OpenGL call
#                            by name, Wine's errors and its OpenGL warnings for the game, the game's
#                            own console log, Metal's HUD
#   scripts/q4.zsh debug null    the same on glmt's null backend, which draws nothing: what the
#                            game, FEX and Wine's call path cost before Metal does anything
#   scripts/q4.zsh look      a start for looking at the game, out of the way: a 1280x720 window in the screen's
#                            bottom right corner, no audio driver (no sound, no microphone), no mouse taken, Steam silent,
#                            the config put back afterwards. It stays until the session has ended
#   scripts/q4.zsh rcon COMMAND   with look: a console command for the session's server, sent to its
#                            port (the look sets a password of its own for that, and cheats on)
#   scripts/q4.zsh keys STEP...   with look on a server of its own: key presses for the game's window
#                            through Wine's own input (glmt/tools/lookkeys.c). Never online
#   scripts/q4.zsh shot [trace]   with look: one frame of glmt's own as a JPEG in work/logs (its path
#                            is printed). Read from glmt's surface, not from the display. trace:
#                            the next frame's OpenGL calls by name go into glmt's log as well
#   scripts/q4.zsh logs      follow the logs of a running session
#   scripts/q4.zsh stop      end the bottle's Wine session (Steam and the game with it)
#   scripts/q4.zsh status    what is installed, what is built and what runs
#   scripts/q4.zsh env       which engine and which glmt a start would use and what Wine would be
#                            given, as lines (starts nothing; not while a session runs, since it
#                            writes the session's rules file as a start does)
#   scripts/q4.zsh exe       what the installed Quake4.exe is and which OpenGL names it has (read
#                            from the file, nothing started)
#   scripts/q4.zsh mod FILE  Q4Max into the game's folder, from the file ModDB gives a browser
#                            (q4max082.zip, moddb.com/mods/q4max/downloads/q4max-082; ModDB refuses
#                            scripted downloads). The file is checked against the checksum ModDB
#                            publishes before anything is unpacked. A q4max folder that is there
#                            already (the game makes an empty one when it is sent to a Q4Max server
#                            without the mod) is moved to work/backups. Then: Q4_MOD=q4max
#
# Settings, from the environment:
#   QL_WORK=/path/to/work    the folder with the engine and the bottle (default: this checkout's
#                            work/). From a scratch clone: the main checkout's work/
#   Q4_RES=3840x2160         the game's resolution, fullscreen (default: the display's own pixels,
#                            so that no display mode is changed: Wine's Mac driver has only the
#                            display's own modes; keep: what the game's config says)
#   Q4_ARGS="+set ..."       more arguments for the game
#   Q4_AFTER="+wait 1000 +setviewpos ..."   arguments after the ones that start a server of my own
#                            (Q4_TICK): console commands for the map, as a look without hands uses
#   Q4_MOD=q4max             a mod's folder next to q4base (+set fs_game)
#   Q4_SMP=0 | 1             r_useSMP for this start (the game's second render thread). Without
#                            it: what the config has, and 1 where it has none
#   Q4_PRECISETIC=1          the game's own frame pacing (default 0: see game_args)
#   The player's saved config is the reference (2026-11-24): a plain play sets only what the game
#   needs to run here (the display's own mode, r_multiSamples 0, com_preciseTic 0, logFile 2). The
#   settings below are a start's own word; what they set is put back in the saved config when the
#   game has gone (scripts/q4-config.zsh), so none of it becomes the player's.
#   Q4_DOUBLEVISION=0 | 1    g_doubleVision for this start (the view doubling when one is hit).
#                            Without it: what the config has, and 0 where it has none
#   Q4_AMBIENT=1             +set r_forceAmbient 1: one ambient pass a surface in place of a pass
#                            per light (flat light, no shadows; a third of the OpenGL calls). 0
#                            is per-light. Unset: what the game's config says
#   Q4_TICK=240              with Q4_MOD=q4max: straight into a map on a server of my own at that
#                            tick (the client draws one frame per tick: 240 is 4 ms, 250 fps), with
#                            no vote. It writes a mode file of its own into q4max/modes (Duel's
#                            settings and that tickrate) and starts the server on Q4_MAP
#                            (default mp/q4dm7)
#   Q4_LOOK_RES, Q4_LOOK_X, Q4_LOOK_Y   the look command's window (1280x720, as far right and down as
#                            the engine lets it be)
#   Q4_BOTS=1                with Q4_MOD=q4max and Q4_TICK: so many of the mod's bots on the server
#                            (the map's navigation file is built at the first such start)
#   Q4_LOOK_SET="set a 1;set b 2"   more lines for the look's executed file
#   Q4_WARMUP=1              a server of my own stays in the warmup: no countdown, no match
#   Q4_SENS=2                the game's sensitivity for this start, with m_yaw and m_pitch 0.022
#                            (2 is Quake Live's 0.044 degrees a count). Without it: what the
#                            config has, and 2 where it has none
#   Q4_ZOOM_SENS=51          pm_zoomedSlow for this start (zoomed turning as a percentage);
#                            without it: the config's, and 51 where it has none
#   GLMT_PROFILE=1           a session that measures where a frame's time goes (a "profile" line
#                            per thousand frames in glmt's log; costs a clock read a call)
#   Q4_NOSOUND=1             the game's own sound system off (+set s_noSound 1), in play too
#   Q4_LOOK_MOUSE=1          a look that takes the mouse as play does (DirectInput; default: not taken)
#   Q4_GUIDE=1               one session with the renderer lines of the Steam guide "Quake 4 Config
#                            Optimized for Newer Hardware" (docs/games/q4.md, section 8a), without
#                            its multisampling (glmt has no such format) and its com_fixedTic. The
#                            game writes what it is started with into its config, so the config
#                            files are copied to work/backups before and put back when the session
#                            has ended
#   Q4_GLMT_LIB=/path        another libglmt.dylib than this checkout's glmt/build
#   GLMT_BACKEND  GLMT_STATS  GLMT_DEBUG  GLMT_TRACE  GLMT_PRESENT  FPS_HUD  WINEDEBUG
#                            as in scripts/ql.zsh. GLMT_PRESENT is async, as there (tear: the game's
#                            own thread takes the display's buffers, and waits for them);
#                            QL_BATCH and QL_SPACE are 1 as there (batches, the game's window in
#                            a Space of its own), a look's corner window is in no Space
#   Q4_ENGINE=copy           Quake 4's own copy of the engine (work/q4/engine, made by
#                            scripts/q4.zsh build): what the game was played on until
#                            2026-11-27, and the way back from the default
#   Q4_ENGINE=ql             the engine Quake Live plays on (work/engine)
#                            The default is the engine built for every game (scripts/engine.zsh:
#                            work/all/engine, or work/engine once that is the one), if there is
#                            one; without it Quake 4's own copy as before. QL_ENGINE=/path:
#                            another engine altogether
#   Q4_GLMT_LIB=/path        a build of glmt to try in place of the engine's own
#   QL_ENGINE=/path          another copy of the engine altogether
#   QL_NOAUDIO=1             no audio driver for the session (a look sets it)
#   Q4_KEEP_CONSOLE=1        play follows the game's console log through the session (a look at
#                            it every second), so that what the game said before a reload of
#                            its engine is kept. For a session that is read, not for play:
#                            without it the log is copied once, when the game has gone
#   QL_FOCUS=0               leave the Focus alone. By default play and debug run the Shortcut
#                            "Quake Focus On" before the start and "Quake Focus Off" when the game
#                            has gone (scripts/common.zsh: no banners over the game)
#   GLMT_PROGRAM_DUMP=/path  a folder that gets every ARB program the game hands over, as it came
#                            and as glmt translated it
#
# The game is glmt's only in a session this command started: its programs are named to Wine's Mac
# driver in the session's environment (WINE_GLMT_EXE), and the library with them (WINE_GLMT_LIB). In
# a Steam that scripts/ql.zsh or the app started, Quake 4 would get the engine's own OpenGL (Mesa's,
# on a Vulkan driver), which this project never runs a game on. So play and debug refuse while a
# session runs, and Steam's own Play button for Quake 4 is only to be pressed in a Steam this
# command started. Quake Live started from such a session is glmt's too (this branch's build).
#
# Every command runs without a question. Nothing here writes into the engine or the app's files.
set -euo pipefail
# Which engine. The default since 2026-11-27 is the engine built for every game (scripts/engine.zsh:
# every patch as one set, each game's settings decided by the program's name, its own glmt): an
# engine with a record of those components (.components), looked for in work/all/engine and then
# in work/engine. Played on it that day: 250 fps, 1.0% of the flips held, the mouse and the
# missing capture devices by the name alone. Without one, Quake 4's own copy of the engine as
# before (work/q4/engine, scripts/q4-engine.zsh: the batching table for id Tech 4, the mouse and
# the capture switch by the session's environment); that copy is also the way back:
# Q4_ENGINE=copy. Q4_ENGINE=ql: the engine Quake Live plays on. QL_ENGINE=/path: another one.
q4_work="${QL_WORK:-${0:A:h:h}/work}"
q4_has_table() { grep -q -a 'WINE_GLMT_BATCH_IDTECH4' "$1/lib/wine/aarch64-unix/opengl32.so" 2>/dev/null; }
if [[ -z "${QL_ENGINE:-}" ]]; then
  case "${Q4_ENGINE:-}" in
    ql) ;;
    copy) export QL_ENGINE="$q4_work/q4/engine" ;;
    "")
      for q4_e in "$q4_work/all/engine" "$q4_work/engine"; do
        [[ -x "$q4_e/bin/wine" && -s "$q4_e/.components" ]] && q4_has_table "$q4_e" && { export QL_ENGINE="$q4_e"; break; }
      done
      [[ -n "${QL_ENGINE:-}" || ! -x "$q4_work/q4/engine/bin/wine" ]] || ! q4_has_table "$q4_work/q4/engine" || export QL_ENGINE="$q4_work/q4/engine" ;;
    *) print -r -- "[q4] Q4_ENGINE is copy or ql, not \"$Q4_ENGINE\"" >&2; exit 1 ;;
  esac
fi
source "${0:A:h}/common.zsh"
here="${0:A:h}"
# The engine for every game knows its games: nothing about Quake 4 is named in the session's
# environment then (the program, the library, the mouse, the capture devices).
Q4_ALL=0
[[ ! -s "$ENGINE/.components" ]] || Q4_ALL=1

Q4_APPID=2210
Q4_EXE_NAME=Quake4.exe
Q4_DIR="$STEAM_DIR/steamapps/common/Quake 4"
# glmt: a build named with Q4_GLMT_LIB, else the engine's own where the engine is the one for
# every game, else this checkout's build (Quake 4's engine copy carries Quake Live's glmt)
if [[ -n "${Q4_GLMT_LIB:-}" ]]; then Q4_LIB="$Q4_GLMT_LIB"
elif (( Q4_ALL )); then Q4_LIB="$UNIX_DIR/libglmt.dylib"
else Q4_LIB="$ROOT/glmt/build/libglmt.dylib"
fi
# Steam's own arguments, as the app's backend has them (app/src/qlom.zsh): without
# -cef-disable-gpu Steam's web helper deadlocks on some starts on this engine, before Steam logs on,
# and no game is ever started (seen with this script on 2026-11-23 at 13:23; jdrly/gw2-on-mac#304
# has the stacks). Steam then draws its own window in software; the game is not touched by it.
STEAM_ARGS=(-cef-disable-gpu)
GUIDE_PAIRS=()
Q4_GLMT_LOG="$LOGS/q4-glmt.log"
Q4_WINE_LOG="$LOGS/q4-wine.log"
# the game's own console log (+set logFile 2: written line by line)
# Started with a mod, the game writes to q4base's until its first reload, then to the mod's.
Q4_CONSOLE_LOGS=("$Q4_DIR/q4base/qconsole.log")
[[ -z "${Q4_MOD:-}" ]] || Q4_CONSOLE_LOGS+=("$Q4_DIR/$Q4_MOD/qconsole.log")
# Q4Max 0.82: ModDB's MD5 of q4max082.zip, and the mod's own of its two pk4 files
Q4MAX_ZIP_MD5=21ca41bd7554adb2d5019f08ba3611a6
Q4MAX_GAME_MD5=bd75454d5f0a01b619a0205bfde71d93
Q4MAX_MEDIA_MD5=3dce44a89fa84616227abae5be386efd

say() { print -r -- "[q4] $*"; }
die() { print -r -- "[q4] $*" >&2; exit 1; }

q4_running() { [[ -n "$(ps -axww -o command= 2>/dev/null | grep -i '[\\/]quake4\.exe' || true)" ]]; }
need_steam() { [[ -f "$STEAM_DIR/steam.exe" ]] || die "Steam is not installed in $BOTTLE: scripts/ql.zsh setup"; }
need_game() { [[ -f "$Q4_DIR/$Q4_EXE_NAME" ]] || die "Quake 4 is not installed: scripts/ql.zsh steam, install it there (app $Q4_APPID), quit Steam"; }
need_lib() { [[ -f "$Q4_LIB" ]] || die "no $Q4_LIB: scripts/q4.zsh build"; }
# The engine's Mac driver has to be the patched one: it is what reads WINE_GLMT_EXE and WINE_GLMT_LIB.
need_driver() {
  glmt_installed || die "the engine's Mac driver is not the patched one, so Quake 4 would get the engine's own OpenGL: scripts/ql.zsh build"
  [[ -n "$(strings -a "$UNIX_DIR/winemac.so" | grep -x WINE_GLMT_LIB || true)" ]] ||
    die "the engine's Mac driver does not know WINE_GLMT_LIB (an older build): scripts/ql.zsh build"
}

# The session's environment: the scripts' own (common.zsh), with Quake 4 named as glmt's and this
# checkout's library in place of the engine's.
q4_env() {
  local space name
  # (on the engine for every game the program and the library are the engine's own business;
  # a build of glmt to try, Q4_GLMT_LIB, is still named with its programs)
  if (( ! Q4_ALL )) || [[ -n "${Q4_GLMT_LIB:-}" ]]; then
    export QL_GLMT_EXE="${Q4_EXE_NAME:l},$QL_EXE_NAME" QL_GLMT_LIB="$Q4_LIB"
  fi
  # the four switches below: on that engine they are decided by the program's name, so only
  # what the caller set goes into the environment (1 or 0), to try the other way
  typeset -A q4_given
  for name in QL_RAW_MOUSE QL_RECENTER_POINTER QL_HOLD_POINTER QL_NO_CAPTURE; do q4_given[$name]="${(P)name:-}"; done
  # async since 2026-11-23 14:03: at a tick of 240 tear held the game's thread 9 to 12 ms for a
  # drawable in every thousand frames' window; with async the worst present is 0.04 ms.
  # QL_BATCH=1 since 2026-11-23 14:44 (Quake Live's 31 state calls handed over in batches, with
  # the engine's batching pair): the same camera tour gave 179 fps at 10,900 OpenGL calls a
  # frame without it and 250 with it, the picture the same.
  # QL_SPACE=1 since 2026-11-23 16:11 (the game gets what took the hiccups out of Quake Live's
  # frames): the game's fullscreen window in a Space of its own, as Quake Live has
  # it (patches/wine/0003). Not in a look: its window is a small one in a corner.
  [[ "${Q4_LOOK:-0}" == 1 && "${Q4_LOOK_FULL:-0}" != 1 ]] && space=0 || space=1
  export QL_BATCH="${QL_BATCH:-1}" QL_SPACE="${QL_SPACE:-$space}" GLMT_PRESENT="${GLMT_PRESENT:-async}"
  # QL_RAW_MOUSE=1 since 2026-11-23 18:40 (raw mouse input is the rule for every Quake here).
  # Quake 4 has no raw input: it reads the mouse through the old DirectInput, which under
  # Wine is the Mac's pointer movement, macOS's speed and acceleration on it. With this the Mac
  # driver of Quake 4's engine copy (patches/wine-q4 0006) gives DirectInput the mouse's own
  # counts while the game has the mouse, the ones Quake Live's raw input gets. 0: as before.
  # QL_HOLD_POINTER=1 (off: it is the fallback if the raw mouse fails, never both together):
  # the same driver confines the Mac's pointer to the middle of the window while the
  # game has the mouse. Without it the pointer wanders under the game (Wine confines it to the
  # screen less a pixel and never re-centres it) and brings up the Dock at the bottom edge and
  # the menu bar at the top. A driver without the patch ignores both.
  # QL_RECENTER_POINTER=1 (on, because it is Quake Live's own behaviour, which is proven to
  # work; the hold stays off): the driver puts the
  # pointer back at the middle of the window whenever it has strayed a quarter of the screen
  # from it, while the game has the mouse. It is what Quake Live does itself: in raw mode it
  # calls SetCursorPos with the window's middle every frame (read in its exe, 0x4eb830), which
  # the Mac driver makes a warp of the pointer. It is preferred to the hold.
  export QL_RAW_MOUSE="${QL_RAW_MOUSE:-1}" QL_HOLD_POINTER="${QL_HOLD_POINTER:-0}"
  export QL_RECENTER_POINTER="${QL_RECENTER_POINTER:-1}"
  # GLMT_ONE_ON_ITS_WAY=1: one frame on its way to the display while the window is composited
  # (a banner, the Dock). Measured 2026-11-23 21:50 under the Game Mode banner: a frame on the
  # display 18 ms after its swap and 72 of 250 shown, where three queued gave 51 ms and 60
  # (another banner at 21:41, the rule off). 0: three queued, as before.
  export GLMT_ONE_ON_ITS_WAY="${GLMT_ONE_ON_ITS_WAY:-1}"
  # GLMT_KEEP_DEPTH=1: depth and stencil are stored at every frame's end, as ever. With 0
  # glmt does not store them at the end of a frame that began by clearing them (41 MB a frame
  # at 3840x2160). Kept on: turning it off gained nothing measurable in the game.
  export GLMT_KEEP_DEPTH="${GLMT_KEEP_DEPTH:-1}"
  # QL_NO_CAPTURE=1 since 2026-11-23 18:40: Quake 4 opens the default wave-in device when its
  # server spawns, voice chat on or off (macOS's log: the input of a Bluetooth headset started
  # in the second the map came up, in played sessions and in the looks, and never in a Quake Live
  # session), which puts the headset into its call profile: mono, both directions. With this the
  # audio driver of Quake 4's engine copy (patches/wine-q4 0007) lists no capture device, so the
  # game finds none; sound is as before. A driver without the patch ignores it. 0: as before.
  export QL_NO_CAPTURE="${QL_NO_CAPTURE:-1}"
  if (( Q4_ALL )); then export QL_RAW_MOUSE=0 QL_RECENTER_POINTER=0 QL_HOLD_POINTER=0 QL_NO_CAPTURE=0; fi
  export GLMT_LOG="${GLMT_LOG:-$Q4_GLMT_LOG}"
  ql_env
  if (( Q4_ALL )); then
    [[ -z "${q4_given[QL_RAW_MOUSE]}" ]] || E+=("WINE_GLMT_RAW_MOUSE=${q4_given[QL_RAW_MOUSE]}")
    [[ -z "${q4_given[QL_RECENTER_POINTER]}" ]] || E+=("WINE_GLMT_RECENTER_POINTER=${q4_given[QL_RECENTER_POINTER]}")
    [[ -z "${q4_given[QL_HOLD_POINTER]}" ]] || E+=("WINE_GLMT_HOLD_POINTER=${q4_given[QL_HOLD_POINTER]}")
    [[ -z "${q4_given[QL_NO_CAPTURE]}" ]] || E+=("WINE_COREAUDIO_NO_CAPTURE=${q4_given[QL_NO_CAPTURE]}")
  fi
  [[ -z "${GLMT_PROGRAM_DUMP:-}" ]] || { mkdir -p "$GLMT_PROGRAM_DUMP"; E+=("GLMT_PROGRAM_DUMP=$GLMT_PROGRAM_DUMP"); }
  # (ql_env wrote the rule for Quake Live's exe: Metal's HUD is wanted on this game)
  {
    [[ "${FPS_HUD:-off}" != on ]] || print -r -- "exe=$Q4_EXE_NAME;metal_hud=true"
    # QL_NOAUDIO=1 (every look): no audio driver in the game and in Steam's processes. As rules
    # of the engine's compatdb, because it builds every process's DLL overrides itself and the
    # WINEDLLOVERRIDES that common.zsh sets for this is replaced (found 2026-11-23 18:30: the
    # looks since 16:31 had the audio driver after all). wine.log says what each rule did.
    if [[ "${QL_NOAUDIO:-0}" == 1 ]]; then
      for exe in $Q4_EXE_NAME steam.exe steamwebhelper.exe steamservice.exe gameoverlayui.exe; do
        print -r -- "exe=$exe;dll_overrides=winecoreaudio.drv="
      done
    fi
  } >"$WORK/compatdb.rules"
}

launch() {
  q4_env
  mkdir -p "$LOGS"
  print -r -- "=== $(date '+%F %T') $*" >>"$Q4_WINE_LOG"
  ( cd "$BOTTLE" && env "${UNSET[@]}" "${E[@]}" nohup "$ENGINE/bin/wine" "$@" </dev/null >>"$Q4_WINE_LOG" 2>&1 & )
  sleep 6
  bottle_running || say "WARNING: Wine was started and no session is seen. It may have ended at once: $Q4_WINE_LOG"
}

# a new session's logs start afresh; the one before stays as <log>.1
rotate_logs() {
  local f
  mkdir -p "$LOGS"
  for f in "$Q4_GLMT_LOG" "$Q4_WINE_LOG"; do
    [[ ! -s "$f" ]] || mv -f "$f" "$f.1"
    : >"$f"
  done
  for f in $Q4_CONSOLE_LOGS; do
    [[ ! -s "$f" ]] || mv -f "$f" "$f.1"
  done
}

# The game starts its console log anew at every reload of its engine (a change of mod, a server that
# wants other files), so what led up to a reload is gone from the file. This keeps all of it: a
# tail of the file into work/logs/q4-console.log that ends with the session.
keep_console() {
  : >"$LOGS/q4-console.log"
  # (a loop and not tail -F: a file cut back to nothing and written anew has to be taken from its
  # start, and what tail does with that differs between systems. The game's log begins with the
  # time it was opened: a new first line is a new log, also when it has already grown past where
  # the old one ended)
  ( nohup zsh -c 'out=$1 prefix=$2 server=$3; shift 3
      typeset -A last first
      copy() { local f=$1 size=$(stat -f %z "$1" 2>/dev/null || print 0) now="$(head -n 1 "$1" 2>/dev/null)"
               [[ "$now" == "${first[$f]:-}" ]] && (( size >= ${last[$f]:-0} )) || last[$f]=0
               first[$f]=$now
               (( size == last[$f] )) || { tail -c +$(( last[$f] + 1 )) "$f" | head -c $(( size - last[$f] )) >>"$out"; last[$f]=$size; } }
      rm -f "$out.done"
      ( WINEPREFIX="$prefix" "$server" -w; : >"$out.done" ) &
      until [[ -e "$out.done" ]]; do for f in "$@"; do copy "$f"; done; sleep 1; done
      for f in "$@"; do copy "$f"; done; rm -f "$out.done"' \
      _ "$LOGS/q4-console.log" "$BOTTLE" "$ENGINE/bin/wineserver" $Q4_CONSOLE_LOGS </dev/null >/dev/null 2>&1 & )
}

follow_logs() {
  say "following $Q4_GLMT_LOG, $Q4_WINE_LOG and the game's qconsole.log (Ctrl-C ends this, not the game)"
  touch "$Q4_GLMT_LOG" "$Q4_WINE_LOG"
  exec tail -n +1 -F "$Q4_GLMT_LOG" "$Q4_WINE_LOG" $Q4_CONSOLE_LOGS
}

# The game's arguments. Fullscreen at the display's own pixels: the game asks Windows for the mode
# of its config, and the Mac driver has no mode but the display's own. logFile 2 makes the game
# write its console to qconsole.log as it goes.
# What every start sets because the game does not run right here without it: the display's own
# mode (r_fullscreen, r_mode -1, r_customWidth, r_customHeight), r_multiSamples 0 (glmt offers
# no multisampled format), com_preciseTic 0 (below), logFile 2. Everything else is a preference
# or a session's choice, and neither overrides nor outlives what the saved config says (settings_file).
# r_useSMP 1, the game's second render thread, since 2026-11-23 23:15 (after a played session
# with it, which was better): set where the saved config has no r_useSMP, or by Q4_SMP. The game's own code takes about 3 of a frame's 4 ms at a tick of
# 240 (the profile of a played session, 22:14), so on one thread every OpenGL call above some 13,000
# a frame cost frames: 189 fps at 28,000. With the calls on a thread of their own the camera
# tour holds 250 at 28,000 calls. The renderer then draws what the game prepared a frame
# earlier. Q4_SMP=0: one thread, as it was until then.
game_args() {
  local res=${Q4_RES:-$(native_resolution)} mode=() mod=() server=() ambient=() smp=() full=0
  if [[ "$res" == <->x<-> ]]; then
    mode=(+set r_fullscreen 1 +set r_mode -1 +set r_customWidth "${res%x*}" +set r_customHeight "${res#*x}")
  elif [[ "$res" != keep ]]; then
    say "the display's size is not known ("$res"): the game keeps its config's resolution. Q4_RES=WIDTHxHEIGHT sets one" >&2
  fi
  # A look: a small window, no sound, no mouse taken. The engine moves a window that would reach
  # past the desktop back onto it (Doom 3's source does; Quake 4's is closed), so a position far
  # out is the bottom right corner. What the game draws is read from glmt's own frame (GLMT_SHOT,
  # the shot command), not from the display.
  if [[ "${Q4_LOOK:-0}" == 1 ]]; then
    # (Q4_LOOK_FULL=1: over the whole screen at the display's pixels, for frame times that count)
    [[ "${Q4_LOOK_FULL:-0}" == 1 ]] && full=1 res=${Q4_RES:-$(native_resolution)} || res=${Q4_LOOK_RES:-1280x720}
    mode=(+set r_fullscreen $full +set r_mode -1 +set r_customWidth "${res%x*}" +set r_customHeight "${res#*x}"
          +set win_xpos "${Q4_LOOK_X:-9000}" +set win_ypos "${Q4_LOOK_Y:-9000}" +set s_noSound 1 +set s_volume 0 +set in_mouse "${Q4_LOOK_MOUSE:-0}")
  fi
  # Q4_NOSOUND=1: the game's own sound system off (s_noSound, read when the game starts, so it
  # is a + command and not a line of the executed file). For a test of what sound costs.
  [[ "${Q4_NOSOUND:-0}" != 1 ]] || mode+=(+set s_noSound 1)
  [[ -z "${Q4_MOD:-}" ]] || mod=(+set fs_game "$Q4_MOD")
  # Q4Max takes a server's tick from its mode (docs/Modes.html: a file in modes/, chosen with
  # si_mode, its settings on top of the base ones; Duel is the five below with tickrate 90).
  # The guide's lines that bear on the renderer: uncompressed textures at full size, the highest
  # quality preset, material programs on, the engine's own culling off, its effects on.
  if [[ "${Q4_GUIDE:-0}" == 1 ]]; then
    mod+=(+set com_machineSpec 3 +set image_useCompression 0 +set image_usePrecompressedTextures 0
          +set image_useNormalCompression 0 +set image_downSize 0 +set image_downSizeBump 0
          +set image_downSizeSpecular 0 +set image_anisotropy 8 +set image_lodbias -1
          +set r_skipNewAmbient 0 +set r_shadows 1 +set r_useCulling 0 +set r_useLightCulling 0
          +set r_useShadowCulling 0 +set r_useEntityCulling 0 +set r_useTurboShadow 0
          +set r_useOptimizedShadows 0 +set r_ignoreHWGamma 1 +set r_brightness 1.0
          +set bse_scale 0.66 +set g_brassTime 256000 +set g_muzzleFlash 1 +set g_showPlayerShadow 1)
  fi
  if [[ -n "${Q4_TICK:-}" ]]; then
    server=(+set si_allowVoting 1 +set si_mode "glmt$Q4_TICK" +set si_map "${Q4_MAP:-mp/q4dm7}" +spawnServer)
  fi
  # com_preciseTic 0: every wake of the game's 16 ms timer is one tic. With the game's default the
  # tic also needs 16 whole milliseconds on a second clock, and under this Wine one wake in four
  # read 15: a frame of two tics, 49 fps where the game means 62.5 (measured 2026-11-23: 61 to 77
  # late frames of 250 with the default, 0 to 2 with this). Q4_PRECISETIC=1 gives the default back.
  [[ -n "${Q4_AMBIENT:-}" ]] && ambient=(+set r_forceAmbient "$Q4_AMBIENT")
  # Q4Max's bots: so many of them on a server of my own (bot_minPlayers counts the player too).
  # They need the map's navigation file, which the mod builds once with runBotAAS (6 s for
  # q4dm7 on 2026-11-23) into q4max/maps/. In a look these lines are in its executed file.
  if [[ -n "${Q4_BOTS:-}" && -n "${Q4_TICK:-}" ]]; then
    [[ -f "$Q4_DIR/q4max/maps/${Q4_MAP:-mp/q4dm7}.maxaas01" ]] || server=(+runBotAAS "${Q4_MAP:-mp/q4dm7}" $server)
    [[ "${Q4_LOOK:-0}" == 1 ]] || server=(+set bot_enable 1 +set bot_minPlayers $(( Q4_BOTS + 1 )) $server)
  fi
  # (r_useSMP is a preference: see settings_file for the rule)
  if [[ -n "${Q4_SMP:-}" ]]; then smp=(+set r_useSMP "$Q4_SMP")
  elif ! his_value r_useSMP >/dev/null; then smp=(+set r_useSMP 1)
  fi
  print -r -- -applaunch "$Q4_APPID" $mod +set logFile 2 $smp +set r_multiSamples 0 \
    +set com_preciseTic "${Q4_PRECISETIC:-0}" $mode $ambient +exec glmt.cfg ${=Q4_ARGS:-} $server ${=Q4_AFTER:-}
}

# The mode file Q4_TICK names: Duel as the mod's documentation gives it, at another tick.
tick_mode() {
  [[ -n "${Q4_TICK:-}" ]] || return 0
  [[ "${Q4_MOD:-}" == q4max ]] || die "Q4_TICK needs Q4_MOD=q4max (the stock game's tick is not a mode's)"
  [[ "$Q4_TICK" == <30-500> ]] || die "Q4_TICK is a tick of 30 to 500, not \"$Q4_TICK\""
  mkdir -p "$Q4_DIR/q4max/modes"
  print -l -- "overtime 1" "timelimit 15" "weaponrespawn 15" "tickrate $Q4_TICK" "gametype 7" >"$Q4_DIR/q4max/modes/glmt$Q4_TICK.cfg"
}

# The settings that go to the game in a file it executes (glmt.cfg in the game's or the mod's
# folder, +exec glmt.cfg): the game takes only so many "+" commands from its command line (25
# were too many on 2026-11-23: the last ones, the server's start among them, were dropped without
# a word; 21 were not. Doom 3's limit is 32).
#   g_doubleVision 0: the view doubling when one is hit. Off by default (since 2026-11-23 16:05,
#   the player's choice); the game saves it in its config. Q4_DOUBLEVISION=1
#   turns it back on.
# The player's saved config for the game as started (the mod's, or the stock game's), and a value of it.
his_config() { print -r -- "$Q4_DIR/${Q4_MOD:-q4base}/Quake4Config.cfg"; }
his_value() { zsh "$here/q4-config.zsh" get "$(his_config)" "$1" 2>/dev/null; }

# What a start sets is not to become his: the game saves every archived variable with the value
# it has at exit (on 2026-11-24 his config held si_useReady 1 and si_minPlayers 3 from Q4_WARMUP
# and r_forceAmbient 0.5 from Q4_AMBIENT). session_record notes, before the game starts, each
# variable the start sets to another value than his config has; put_back, when the game has gone,
# writes his value back where the config still holds the start's (scripts/q4-config.zsh). It runs
# from a process left behind, at stop, and before the next start, whichever comes first.
session_record() { # the game's arguments
  zsh "$here/q4-config.zsh" record "$LOGS/q4-put-back.json" "$(his_config)" "$Q4_DIR/${Q4_MOD:-q4base}/glmt.cfg" -- "$@" |
    while IFS= read -r line; do say "$line"; done
}
put_back() {
  [[ -f "$LOGS/q4-put-back.json" ]] || return 0
  q4_running && return 0
  zsh "$here/q4-config.zsh" putback "$LOGS/q4-put-back.json" "$WORK/backups" | while IFS= read -r line; do say "$line"; done
}
# session_watch: the one process a played start leaves behind ("q4.zsh after"). It waits until
# the game has come and gone (scripts/common.zsh, watch_game: looked for every five seconds
# only until it is there, then blocked on, so nothing of it runs on a timer while the game is
# played) and then does what follows a session: the Focus off, the config's values put back,
# the game's console log kept. One at a time. It was three processes until 2026-11-24, two
# asking ps every two seconds and one reading the console log every second, all through a
# session: the pattern that cost Quake Live frames.
session_watch() {
  ! watcher_runs "$here/q4.zsh" after || return 0
  mkdir -p "$LOGS"
  ( nohup "$here/q4.zsh" after </dev/null >>"$LOGS/q4-after.log" 2>&1 & )
}
# console_once: the game's console log as it is when the game has gone, into the logs folder.
# (The game starts its log anew at every reload: what was written before the last one is kept
# only by the loop of keep_console, which debug has and play has with Q4_KEEP_CONSOLE=1.)
console_once() {
  local f
  [[ ! -e "$LOGS/q4-console.loop" ]] || { rm -f "$LOGS/q4-console.loop"; return 0; }
  : >"$LOGS/q4-console.log"
  for f in $Q4_CONSOLE_LOGS; do [[ ! -f "$f" ]] || cat "$f" >>"$LOGS/q4-console.log"; done
}

settings_file() {
  local file="${Q4_SETTINGS_FILE:-$Q4_DIR/${Q4_MOD:-q4base}/glmt.cfg}"
  : >"$file"
  # Preferences. The player's saved config is the reference since 2026-11-24 01:19: a start sets
  # one of these only on its own word (the variable named beside it), or where the config has no
  # value for it (a new config: the default here). Never otherwise, so a value changed in the
  # game is the value the next start plays with.
  #   g_doubleVision 0     the doubled view when hit off (Q4_DOUBLEVISION)
  #   sensitivity 2, m_yaw and m_pitch 0.022: Quake Live's 0.044 degrees a count, measured
  #                        with QL_RAW_MOUSE's counts (Q4_SENS; keep: none of the three)
  #   pm_zoomedSlow 51     the zoomed factor as a percentage, measured 0.51 (Q4_ZOOM_SENS). Quake 4
  #                        zooms to 50 (machine gun), 40 (railgun), 80 and 90 degrees, Quake Live
  #                        to 75 with a factor of 0.77: 77 was tried and felt too high.
  pref() { # NAME DEFAULT [THE START'S OWN VALUE]
    if [[ -n "${3:-}" ]]; then print -r -- "set $1 $3" >>"$file"
    elif ! his_value "$1" >/dev/null; then print -r -- "set $1 $2" >>"$file"
    fi
  }
  pref g_doubleVision 0 "${Q4_DOUBLEVISION:-}"
  if [[ "${Q4_SENS:-}" != keep ]]; then
    pref sensitivity 2 "${Q4_SENS:-}"
    pref m_yaw 0.022 "${Q4_SENS:+0.022}"
    pref m_pitch 0.022 "${Q4_SENS:+0.022}"
  fi
  pref pm_zoomedSlow 51 "${Q4_ZOOM_SENS:-}"
  # A session's choices (these, and the server's on the command line: si_mode, si_map, the bots,
  # Q4_AMBIENT) are archived variables: the game would save them as his. session_record and
  # put_back see to it that they do not outlive the session.
  # Q4_WARMUP=1 (for testing with every weapon at hand, without playing a whole duel): the
  # server stays in the warmup, because a match
  # needs everyone ready and one player more than there are (Q4Max's Server.html: si_useReady
  # "don't start a game unless everyone is ready", si_minPlayers "min to start a game"). Without
  # it nothing of this is set: his config's values hold.
  if [[ -n "${Q4_TICK:-}" && "${Q4_WARMUP:-0}" == 1 ]]; then
    print -r -- "set si_warmup 1
set si_useReady 1
set si_minPlayers $(( ${Q4_BOTS:-0} + 2 ))" >>"$file"
  fi
  [[ "${Q4_LOOK:-0}" == 1 ]] || return 0
  # a look's own: cheats and the developer switch for setviewpos, a console over the server's
  # port with a password of this session, voice chat off, bots, and what Q4_LOOK_SET adds
  print -r -- "set net_allowCheats 1
set developer 1
set net_serverRemoteConsolePassword $Q4_RCON
set si_voiceChat 0
set s_voiceChatSend 0
set s_voiceChatReceive 0
${Q4_BOTS:+set bot_enable 1
set bot_minPlayers ${Q4_LOOK_PLAYERS:-$(( ${Q4_BOTS:-0} + 1 ))}}
${(F)${(s:;:)Q4_LOOK_SET:-}}" >>"$file"
}

# A look's executed file has cheats, the developer switch and a console password in it: it must
# not lie in the game's folder once the look is over (play writes its own file at every start,
# so none of it could reach a played session; this is so that nothing of it is there at all).
look_cleanup() {
  local f
  for f in "$Q4_DIR"/*/glmt.cfg(N) "$Q4_DIR"/*/glmtlook.cfg(N); do
    [[ -z "$(grep -l -E 'net_allowCheats|developer|RemoteConsolePassword' "$f" 2>/dev/null || true)" ]] || rm -f "$f"
  done
  rm -f "$LOGS/q4-look" "$LOGS/q4-rcon"
}

# Q4_GUIDE: the config files as they are, kept, and put back when the session has ended.
guide_backup() {
  [[ "${Q4_GUIDE:-0}" == 1 || "${Q4_LOOK:-0}" == 1 ]] || return 0
  local stamp=$(date +%Y%m%d-%H%M%S) f pairs=()
  mkdir -p "$WORK/backups"
  for f in "$Q4_DIR/q4base/Quake4Config.cfg" ${Q4_MOD:+"$Q4_DIR/$Q4_MOD/Quake4Config.cfg"}; do
    [[ -f "$f" ]] || continue
    cp -p "$f" "$WORK/backups/${f:h:t}-Quake4Config.cfg.$stamp"
    pairs+=("$WORK/backups/${f:h:t}-Quake4Config.cfg.$stamp" "$f")
  done
  say "the config as it was is in $WORK/backups (*.$stamp) and is put back when the session has ended"
  GUIDE_PAIRS=($pairs)
  # (a look: its copies by name, until they are back, so that stop can do it if the look's own
  # command is cut off. A look's copy is of the config as it is when that look begins, and is put
  # back only by that look's end: never an older one.)
  [[ "${Q4_LOOK:-0}" != 1 ]] || print -l -- $pairs >"$LOGS/q4-look-restore"
}
look_restore() {
  local pairs=()
  [[ -f "$LOGS/q4-look-restore" ]] || return 0
  pairs=( "${(@f)$(<"$LOGS/q4-look-restore")}" )
  rm -f "$LOGS/q4-look-restore"
  for (( i = 1; i < ${#pairs}; i += 2 )); do [[ ! -f "${pairs[i]}" ]] || cp -p "${pairs[i]}" "${pairs[i+1]}"; done
}
# A look that never put its copy back (its command and the stop both lost): by now the config may
# have been played on, so nothing is copied over it; the copy is named and left where it is.
look_leftover() {
  [[ -f "$LOGS/q4-look-restore" ]] || return 0
  say "an earlier look did not put the config back; its copy is not used now (the config may have changed since): $(head -1 "$LOGS/q4-look-restore")"
  rm -f "$LOGS/q4-look-restore"
}
guide_restore_later() {
  [[ ${#GUIDE_PAIRS} -gt 0 ]] || return 0
  ( nohup zsh -c 'prefix=$1 server=$2; shift 2
      WINEPREFIX="$prefix" "$server" -w; sleep 2
      while (( $# >= 2 )); do cp -p "$1" "$2"; shift 2; done' \
      _ "$BOTTLE" "$ENGINE/bin/wineserver" $GUIDE_PAIRS </dev/null >/dev/null 2>&1 & )
}

# The game takes only so many "+" commands from its command line and drops the rest without a
# word (25 were too many on 2026-11-23: the server's start was among the dropped; 21 were not).
plus_check() {
  local n=${#${(M)$(game_args):#+*}}
  (( n <= 21 )) || die "$n \"+\" commands for the game, and it is known to take 21 (with 25 it dropped the last ones, silently): fewer settings at once (Q4_GUIDE=1 alone adds over twenty)"
}

start_checks() {
  mac_only; need_engine; need_bottle; need_steam; need_game; need_driver; need_lib; plus_check
  [[ -z "${Q4_MOD:-}" || -d "$Q4_DIR/$Q4_MOD" ]] || die "no folder $Q4_DIR/$Q4_MOD: the mod is not installed"
  # (the game makes an empty q4max folder itself when it is sent to a Q4Max server without the mod)
  [[ "${Q4_MOD:-}" != q4max || -f "$Q4_DIR/q4max/zz-q4max-game-082.pk4" ]] ||
    die "the q4max folder has no Q4Max in it: scripts/q4.zsh mod /path/to/q4max082.zip"
  bottle_running && die "a Wine session runs (Steam is open). Quake 4 started from it would get that session's environment: not glmt, or not this build. scripts/q4.zsh stop first (not while Steam downloads), then again"
  return 0
}

case "${1:-}" in
  build)
    mac_only
    q4_running && die "Quake 4 runs on the library this would replace: scripts/q4.zsh stop first"
    mkdir -p "$LOGS"
    say "glmt: the tests, the library, the pixel checks of Quake Live's path and of id Tech 4's (log: $LOGS/q4-build.log)"
    { make -C "$ROOT/glmt" test all && make -C "$ROOT/glmt" smoke progcheck smoke4; } >"$LOGS/q4-build.log" 2>&1 ||
      { tail -30 "$LOGS/q4-build.log" >&2; die "glmt does not build: $LOGS/q4-build.log"; }
    grep -E 'checks,|pixel checks|^FAIL' "$LOGS/q4-build.log" || true
    say "built: $ROOT/glmt/build/libglmt.dylib ($(sha256_of "$ROOT/glmt/build/libglmt.dylib" | cut -c1-12))"
    # Quake 4's own engine copy, if what it is built from is there (scripts/opengl32.zsh build
    # fetches the toolchain and Wine's source for Quake Live's pair). Never into work/engine.
    if [[ -x "$WORK/toolchains/llvm-mingw/bin/i686-w64-mingw32-clang" && -d "$WORK/src/wine-engine/.git" ]]; then
      "$here/q4-engine.zsh" build
    else
      say "Quake 4's own engine copy is not built: no toolchain or Wine source in $WORK (scripts/opengl32.zsh build makes both); the game then runs on the engine Quake Live plays on, slower per light"
    fi ;;
  play)
    start_checks
    put_back
    look_leftover
    tick_mode
    guide_backup
    settings_file
    rotate_logs
    export GLMT_STATS="${GLMT_STATS:-1000}"
    # (so that `scripts/q4.zsh shot trace` works in a session that is played; the game's own
    # screenshot key gets the next frame traced too, without leaving the game)
    export GLMT_SHOT="${GLMT_SHOT:-$LOGS/q4-shot}"
    focus_on
    gargs=( $(game_args) )
    session_record $gargs
    launch "$STEAM_EXE" $STEAM_ARGS $gargs
    rm -f "$LOGS/q4-console.loop"
    # (Q4_KEEP_CONSOLE=1: the console log followed through the session, a look at it every
    # second, for a session that is read for what the game said before a reload. Not for play.)
    [[ "${Q4_KEEP_CONSOLE:-0}" != 1 ]] || { : >"$LOGS/q4-console.loop"; keep_console; }
    session_watch
    guide_restore_later
    say "Quake 4 is starting at ${Q4_RES:-$(native_resolution)} (logs: scripts/q4.zsh logs)" ;;
  debug)
    mode=${2:-}
    [[ -z "$mode" || "$mode" == null ]] || die "usage: q4.zsh debug [null]"
    start_checks
    put_back
    look_leftover
    tick_mode
    guide_backup
    settings_file
    export GLMT_DEBUG=1 GLMT_STATS="${GLMT_STATS:-250}" FPS_HUD="${FPS_HUD:-on}"
    # three frames with every OpenGL entry point by name: the first, an early one, a later one
    export GLMT_TRACE="${GLMT_TRACE:-1 60 600}"
    # Wine's errors for every process; for the game also the warnings and fixmes of Wine's opengl32
    # (a call into an entry point glmt does not have is named there) and win32u's OpenGL fixmes.
    export WINEDEBUG="${WINEDEBUG:-err+all,fixme-all,$Q4_EXE_NAME:warn+opengl,$Q4_EXE_NAME:fixme+opengl,$Q4_EXE_NAME:fixme+wgl}"
    [[ "$mode" != null ]] || export GLMT_BACKEND=null
    rotate_logs
    focus_on
    gargs=( $(game_args) )
    session_record $gargs
    launch "$STEAM_EXE" $STEAM_ARGS $gargs
    : >"$LOGS/q4-console.loop"
    keep_console
    session_watch
    guide_restore_later
    say "Quake 4 is starting in debug${mode:+ ($mode)} at ${Q4_RES:-$(native_resolution)}"
    follow_logs ;;
  after)
    # (what session_watch starts: not a command for a terminal)
    # (ten minutes for the game to come: a start that never reaches it, Steam failing or a
    # sign-in asked for, ends here too, with the Focus off and the note of what to put back gone)
    watch_game "${Q4_WATCH_EXE:-$Q4_EXE_NAME}" 5 "${Q4_WATCH_LIMIT:-600}"
    focus_off
    put_back
    console_once
    [[ "$WATCHED" == came ]] && print -r -- "$(date '+%F %T') the game has gone: the Focus, the config and the console log are seen to" ||
      print -r -- "$(date '+%F %T') the game did not start within ${Q4_WATCH_LIMIT:-600} s: given up; the Focus is off and nothing is left to put back" ;;
  logs)
    follow_logs ;;
  look)
    # The agent's own start, out of the way of whoever uses the Mac: see game_args. It stays until
    # the session has ended (scripts/q4.zsh stop, from another shell), so that it can be a command
    # that is left running.
    export Q4_LOOK=1 GLMT_SHOT="${GLMT_SHOT:-$LOGS/q4-shot}"
    # (no audio driver in a look: it needs no sound. QL_NOAUDIO=0 for a look that is to have the
    # driver, as play has: the game's own sound stays off, s_noSound 1.)
    export QL_NOAUDIO="${QL_NOAUDIO:-1}"
    # The look's hands: console commands sent to the server of the session over its own port
    # (the rcon command below). A password of this session only, kept next to the logs.
    mkdir -p "$LOGS"
    export Q4_RCON="look$RANDOM$RANDOM"
    print -r -- "$Q4_RCON" >"$LOGS/q4-rcon"
    start_checks
    put_back
    look_leftover
    tick_mode
    guide_backup
    settings_file
    rotate_logs
    rm -f "$GLMT_SHOT".now "$GLMT_SHOT"-*.bmp(N)
    export GLMT_STATS="${GLMT_STATS:-1000}"
    # The look's hands (the keys command): built now, while nothing runs. And a note that this
    # session is a look on a server of its own, which is the only kind the hands work in.
    keys_cc="$WORK/toolchains/llvm-mingw/bin/i686-w64-mingw32-clang"
    if [[ -x "$keys_cc" ]]; then
      mkdir -p "$WORK/build"
      "$keys_cc" -O2 -Wall -o "$WORK/build/lookkeys.exe" "$ROOT/glmt/tools/lookkeys.c" -luser32 ||
        say "WARNING: glmt/tools/lookkeys.c does not build: the keys command will not work"
    fi
    print -r -- "${Q4_TICK:+own-server}" >"$LOGS/q4-look"
    # where the Mac's pointer is now (from the top left, in points): put back when the look ends
    look_pointer=$(osascript -l JavaScript -e 'ObjC.import("AppKit"); var p=$.NSEvent.mouseLocation; var h=$.NSScreen.screens.objectAtIndex(0).frame.size.height; Math.round(p.x)+" "+Math.round(h-p.y)' 2>/dev/null) || look_pointer=""
    launch "$STEAM_EXE" $STEAM_ARGS -silent $(game_args)
    keep_console
    say "Quake 4 is starting for a look: ${Q4_LOOK_RES:-1280x720} in the screen's bottom right corner, no sound (pictures: scripts/q4.zsh shot)"
    while bottle_running; do sleep 3; done
    # (here and not in a process left behind: what runs a command like this one may end everything
    # it started when it returns)
    sleep 2
    look_cleanup
    if [[ "$look_pointer" == <->\ <-> ]]; then
      osascript -l JavaScript -e "ObjC.import('CoreGraphics'); \$.CGWarpMouseCursorPosition({x:${look_pointer% *}, y:${look_pointer#* }}); \$.CGAssociateMouseAndMouseCursorPosition(true)" >/dev/null 2>&1 &&
        say "the pointer is back where it was ($look_pointer)"
    fi
    look_restore
    say "the session has ended, the config is as it was when the look began" ;;
  rcon)
    # A console command to the look's server (setviewpos X Y Z YAW, give all, pm_thirdPerson 1 ...).
    # What the server answers is printed.
    mac_only
    shift
    [[ $# -gt 0 && -s "$LOGS/q4-rcon" ]] || die "usage: q4.zsh rcon COMMAND, with a look running"
    printf '\xff\xffrcon\0%s\0%s\0' "$(<"$LOGS/q4-rcon")" "$*" | nc -u -w 1 127.0.0.1 "${Q4_PORT:-28004}" | LC_ALL=C tr -c '\11\12\40-\176' ' '
    print ;;
  keys)
    # Key presses for the look's game (glmt/tools/lookkeys.c: RCTRL, TAB, F3, D1 to D9, letters,
    # +NAME and -NAME to hold and release, a number to wait so many ms). Only in a look on a
    # server of its own: never with a game that is connected to somebody else's server.
    mac_only; need_engine
    shift
    [[ $# -gt 0 ]] || die "usage: q4.zsh keys STEP... (RCTRL TAB F3 D1 A +W 500 -W ...), with a look running"
    [[ -f "$LOGS/q4-look" && "$(<"$LOGS/q4-look")" == own-server ]] ||
      die "keys work only in a look on a server of its own (scripts/q4.zsh look with Q4_TICK): this is input made by a program, never for an online game"
    q4_running || die "Quake 4 does not run"
    [[ -f "$WORK/build/lookkeys.exe" ]] || die "no $WORK/build/lookkeys.exe (the look builds it when the toolchain is in work/toolchains)"
    export QL_NOAUDIO=1
    q4_env
    ( cd "$BOTTLE" && env "${UNSET[@]}" "${E[@]}" "$ENGINE/bin/wine" "$WORK/build/lookkeys.exe" "$Q4_EXE_NAME" "$@" ) 2>&1 | grep -a '^lookkeys' ;;
  shot)
    # One frame of glmt's own, as a JPEG next to the logs: the path is the last line.
    mac_only
    prefix="${GLMT_SHOT:-$LOGS/q4-shot}"
    q4_running || die "Quake 4 does not run"
    # shot trace: the frame after the picture's with every OpenGL call by name, in glmt's log
    [[ "${2:-}" != trace ]] || : >"$prefix.trace"
    : >"$prefix.now"
    for i in {1..40}; do [[ -e "$prefix.now" ]] || break; sleep 0.25; done
    [[ ! -e "$prefix.now" ]] || { rm -f "$prefix.now"; die "glmt did not take the request in 10 s: the game draws no frames (or was not started with look)"; }
    sleep 0.3
    bmp=( "$prefix"-*.bmp(Nom[1]) )
    [[ -n "${bmp[1]:-}" ]] || die "glmt took the request and wrote no picture: $Q4_GLMT_LOG"
    out="${bmp[1]%.bmp}-$(date +%H%M%S).jpg"
    sips -s format jpeg -s formatOptions 80 "${bmp[1]}" --out "$out" >/dev/null && rm -f "${bmp[1]}"
    print -r -- "$out" ;;
  settings)
    # What a start with these variables would set, against his saved config. Starts nothing and
    # writes nothing into the game's folder.
    need_game
    export Q4_SETTINGS_FILE="$(mktemp)"
    settings_file
    gargs=( $(game_args) )
    say "the game's command line: ${gargs[3,-1]}"
    say "the executed file (glmt.cfg): $(tr '\n' ';' <"$Q4_SETTINGS_FILE")"
    say "his config: $(his_config)"
    zsh "$here/q4-config.zsh" record "$Q4_SETTINGS_FILE.state" "$(his_config)" "$Q4_SETTINGS_FILE" -- $gargs | while IFS= read -r line; do say "$line"; done
    [[ -s "$Q4_SETTINGS_FILE.state" ]] && grep -q '"name"' "$Q4_SETTINGS_FILE.state" || say "nothing of it differs from his config"
    rm -f "$Q4_SETTINGS_FILE" "$Q4_SETTINGS_FILE.state" ;;
  stop)
    mac_only; need_engine
    wine_stop
    focus_off
    # (a look that was ended from here, or whose own command was cut off: its file goes too,
    # and its copy of the config goes back; a played session's own settings come out of his)
    look_cleanup
    look_restore
    put_back
    say "the bottle's session has ended" ;;
  status)
    engine_ok && say "engine: $ENGINE_NAME in $ENGINE" || say "engine: none in $ENGINE (scripts/ql.zsh setup)"
    # (by what the engine's opengl32 holds, not by the folder's name: an engine built for every
    # game, scripts/engine.zsh, has the table too)
    if (( Q4_ALL )); then
      say "that is the engine for every game (components of serial $(sed -n 's/^serial //p' "$ENGINE/.components" | head -1)): Quake 4's batching table, mouse and capture devices by the program's name. Q4_ENGINE=copy: Quake 4's own copy in $WORK/q4/engine"
    elif grep -q -a 'WINE_GLMT_BATCH_IDTECH4' "$UNIX_DIR/opengl32.so" 2>/dev/null; then
      [[ "$ENGINE" == "$WORK/q4/engine" ]] && say "that is Quake 4's own copy, with the batching table for id Tech 4 (no engine for every game in $WORK/all/engine or $WORK/engine, or Q4_ENGINE=copy)" ||
        say "it has the batching table for id Tech 4 (an engine named with QL_ENGINE, not the copy in $WORK/q4/engine)"
    else
      say "it has no batching table for id Tech 4 (scripts/q4.zsh build makes Quake 4's own copy in $WORK/q4/engine): per-light rendering is slower on this one"
    fi
    if engine_ok; then
      glmt_installed && say "the engine's Mac driver: patched (it hands OpenGL to glmt for the programs a session names)" ||
        say "the engine's Mac driver: NOT the patched one (scripts/ql.zsh build); play and debug refuse to start"
    fi
    [[ -f "$Q4_LIB" ]] && say "glmt for Quake 4: $Q4_LIB ($(sha256_of "$Q4_LIB" | cut -c1-12))$( (( Q4_ALL )) && [[ -z "${Q4_GLMT_LIB:-}" ]] && print -n ", the engine's own")" || say "glmt for Quake 4: not built (scripts/q4.zsh build)"
    [[ -f "$STEAM_DIR/steam.exe" ]] && say "Steam: installed in $BOTTLE" || say "Steam: not installed (scripts/ql.zsh setup)"
    [[ -f "$Q4_DIR/$Q4_EXE_NAME" ]] && say "Quake 4: installed" || say "Quake 4: not installed (scripts/ql.zsh steam, app $Q4_APPID)"
    if [[ -f "$Q4_DIR/q4max/zz-q4max-game-082.pk4" ]]; then say "Q4Max 0.82: installed (Q4_MOD=q4max)"
    elif [[ -d "$Q4_DIR/q4max" ]]; then say "Q4Max: not installed (the q4max folder is the game's own empty one; scripts/q4.zsh mod FILE)"
    fi
    bottle_running && say "session: running$(q4_running && print -n ', Quake 4 too')" || say "session: not running" ;;
  env)
    bottle_running && die "a session runs: its rules file is not written over for a look"
    q4_env
    print -r -- "engine=$ENGINE"
    print -r -- "engine_for_every_game=$Q4_ALL"
    print -r -- "glmt=$Q4_LIB"
    print -r -l -- "${(@)E:#WINEPREFIX=*}" ;;
  exe)
    exe="$Q4_DIR/$Q4_EXE_NAME"
    [[ -f "$exe" ]] || die "Quake 4 is not installed: no $exe"
    file "$exe"
    print -r -- "sha256 $(sha256_of "$exe")"
    print -r -- "--- OpenGL entry points it names:"
    strings -a "$exe" | grep -E '^w?gl[A-Z][A-Za-z0-9_]+$' | sort -u || true
    print -r -- "--- extensions it names:"
    strings -a "$exe" | grep -E '^W?GL_[A-Z0-9]+_[a-z][A-Za-z0-9_]+$|^(EXT|NV|ARB)_[a-z0-9_]+$' | sort -u || true ;;
  mod)
    zip=${2:-}
    [[ -n "$zip" && -f "$zip" ]] || die "usage: q4.zsh mod /path/to/q4max082.zip (from moddb.com/mods/q4max/downloads/q4max-082, in a browser)"
    need_game
    bottle_running && die "a Wine session runs: scripts/q4.zsh stop first"
    # Q4Max 0.82 (12 June 2008): the zip's MD5 is ModDB's own, the two pk4s' are the mod's server
    # page's (docs/games/q4.md, section 8). MD5 because that is what both publish.
    sum=$(md5 -q "$zip" 2>/dev/null || md5sum "$zip" | cut -d' ' -f1)
    [[ "$sum" == "$Q4MAX_ZIP_MD5" ]] || die "$zip has MD5 $sum, and q4max082.zip has $Q4MAX_ZIP_MD5: not unpacked"
    list=$(unzip -Z1 "$zip")
    if [[ -n "$(print -r -- "$list" | grep -x 'q4max/zz-q4max-game-082.pk4' || true)" ]]; then into="$Q4_DIR"
    elif [[ -n "$(print -r -- "$list" | grep -x 'zz-q4max-game-082.pk4' || true)" ]]; then into="$Q4_DIR/q4max"
    else die "$zip has no zz-q4max-game-082.pk4 where it is expected (q4max/ or the top): not unpacked. It holds: $(print -r -- "$list" | head -20 | tr '\n' ' ')"
    fi
    if [[ -e "$Q4_DIR/q4max" ]]; then
      mkdir -p "$WORK/backups"
      aside="$WORK/backups/q4max.$(date +%Y%m%d-%H%M%S)"
      mv "$Q4_DIR/q4max" "$aside"
      say "the q4max folder that was there is now $aside"
    fi
    mkdir -p "$into"
    unzip -q -o "$zip" -d "$into"
    for pair in "zz-q4max-game-082.pk4 $Q4MAX_GAME_MD5" "zz-q4max-media-082.pk4 $Q4MAX_MEDIA_MD5"; do
      f="$Q4_DIR/q4max/${pair% *}"
      [[ -f "$f" ]] || die "no $f after unpacking"
      sum=$(md5 -q "$f" 2>/dev/null || md5sum "$f" | cut -d' ' -f1)
      [[ "$sum" == "${pair#* }" ]] || die "$f has MD5 $sum, expected ${pair#* }"
    done
    say "Q4Max 0.82 is in $Q4_DIR/q4max (both pk4 files match). Start it with: Q4_MOD=q4max scripts/q4.zsh play" ;;
  *) die "usage: q4.zsh build | play | debug [null] | look | shot | rcon | keys | settings | env | logs | stop | status | exe | mod FILE" ;;
esac
