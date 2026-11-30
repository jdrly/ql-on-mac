#!/bin/zsh
# Quake II on glmt: one command. docs/games/q2.md has what is behind it and what has run.
#
# Two clients, both drawing through glmt (this repository's OpenGL 1.x on Metal) and nothing else:
#
#   Q2PRO      the client to play online with, built on this Mac as a native arm64 program: no
#              Wine, no FEX. Its SDL2 video driver gets its OpenGL from glmt (patches/q2pro).
#   original   id's quake2.exe of 1997 (3.20, 32-bit) from Steam's Quake II, in the scripts' bottle
#              on the Wine engine, as Quake Live runs: the orig-* commands. THEY START WINE.
#
#   scripts/q2.zsh build     everything Q2PRO needs, each step skipped when it is done: glmt's
#                            library, SDL2 (a pinned source, static, without OpenGL), Q2PRO at its
#                            pinned commit with patches/q2pro, all into work/q2, the game as the
#                            app bundle work/q2/Q2PRO.app (double-click it, or "play"). Compiles only:
#                            starts no game and nothing of Wine. Again after a change to glmt/ or
#                            patches/q2pro.
#   scripts/q2.zsh demo      fetches id's Quake II demo (1998, 39 MB, pinned by checksum) and
#                            unpacks its data into work/q2/demo: three maps and one recording, to
#                            run Q2PRO without owning the game
#   scripts/q2.zsh play      Q2PRO, fullscreen at the display's own pixels (no change of display
#                            mode), vsync off, drawing capped at Q2_FPS. More arguments go to
#                            the game: scripts/q2.zsh play +connect example.org:27910
#   scripts/q2.zsh debug     the same, fullscreen too, with glmt's debug lines (OpenGL errors with
#                            their entry point, contexts, surfaces, textures), a statistics line
#                            every 250 frames and Metal's HUD. The logs go to files, named when
#                            it starts: read them after the game has quit
#   scripts/q2.zsh shot [map]    a picture without a window: Q2PRO off-screen (SDL's dummy video
#                            and audio drivers, glmt's Metal backend drawing into a texture) loads
#                            the map (default demo1), draws, and saves a screenshot. Prints the
#                            file. This is how the Metal picture is checked without the display.
#   scripts/q2.zsh timedemo [name]   the same off-screen, playing a recording (default q2demo1,
#                            the demo's) as fast as it goes: frames a second with glmt drawing
#   scripts/q2.zsh logs      follow the logs of a running game
#   scripts/q2.zsh stop      ends a running Q2PRO of this folder
#   scripts/q2.zsh status    what is built, where the game's data is, what runs
#
#   The game's data, for the first-start window (and by hand):
#   scripts/q2.zsh source    key=value lines, nothing else: what is chosen, what each of the three
#                            sources has, how far a download or a copy is. Starts nothing
#   scripts/q2.zsh use steam             copy the original game's files out of Steam's Quake II in the
#                            bottle (not the remaster's; on APFS a clone: at once, no room taken)
#                            and play with the copy, which no longer needs the bottle
#   scripts/q2.zsh check folder <dir>    what "use folder" would say of that folder, as the lines
#                            folder=, folder_state= (ok, missing) and folder_message=. Writes nothing
#   scripts/q2.zsh use folder <dir>      copy the game files of a folder that holds baseq2 (a CD,
#                            GOG's install, another computer's) into work/q2/data and play with them
#   scripts/q2.zsh use free              id's demo: downloaded if it is not there
#   scripts/q2.zsh use none              forget the choice (the data stays)
#   scripts/q2.zsh home      what a start needs in Q2PRO's own folder (the mouse and the zoom, the
#                            menus' layout), and nothing else: for the apps' backend before it
#                            opens the bundle
#   (Getting the game from Steam is not this script's: in an app the backend does it,
#   scripts/qom.zsh steam-copy quake2; in a checkout scripts/ql.zsh setup and Steam's own window.)
#
#   scripts/q2.zsh orig-play     the original quake2.exe under Wine, with glmt. STARTS WINE.
#                            A 1600x1200 window, vsync off, capped at 125: this exe has no video
#                            mode above 1600x1200 and none that is not 4:3
#   scripts/q2.zsh orig-debug    the same with glmt's debug lines, three traced frames, statistics,
#                            Wine's OpenGL warnings and Metal's HUD. STARTS WINE
#   scripts/q2.zsh orig-stop     ends quake2.exe (not the bottle's session)
#   scripts/q2.zsh orig-exe      what Steam's quake2.exe and ref_gl.dll are (read from the files)
#   scripts/q2.zsh orig-env      the environment and command orig-play would use (starts nothing)
#
# Settings, from the environment (no command asks anything on the terminal):
#   Q2_WORK=/abs/dir         where everything of Quake II goes (default: work/q2, or QL_WORK/q2)
#   Q2_STORE=/abs/dir        where the choice of a source and a folder's copy are (default: work/q2/data)
#   Q2_DATA=/abs/dir         the folder that holds baseq2/pak0.pak, for this start only, whatever is
#                            chosen (default: the chosen source; with none chosen, Steam's Quake II in
#                            the scripts' bottle if it is installed, else the demo of "q2.zsh demo")
#   Q2_HOME=/abs/dir         Q2PRO's own folder: config.cfg, screenshots, downloaded maps, demos
#                            (default: work/q2/home; shot and timedemo use work/q2/offscreen, so
#                            that they never write the player's config)
#   QOM_LOGS=/abs/dir        where the logs go (default: work/logs, or QL_LOGS)
#                            Q2_DATA, Q2_HOME and QOM_LOGS are also what the apps' backend hands
#                            the bundle when it opens it (scripts/qom.zsh play quake2), and what
#                            "play" hands it: the bundle's launcher.conf reads the three
#   Q2_APP=/abs/Q2PRO.app    the bundle, when it is not in Q2_WORK (inside an app)
#   Q2_BUNDLE_ID=…  Q2_BUNDLE_NAME=…   the bundle's identifier and name (default
#                            cz.jandrly.quakeonmac.q2pro, Q2PRO). A bundle that a test or a
#                            scratch build makes on the Mac gets its own of both: whatever a
#                            program of it writes under its identifier (a window's position in
#                            ~/Library/Preferences) is then not the played bundle's, and
#                            "defaults delete <identifier>" takes it away afterwards
#   Q2_FIRSTSTART=/abs/dir   for "build": a built first-start window to take (FirstStart,
#                            Resources/Fonts, Resources/Art); 0: a bundle without the window.
#                            Default: app/games/firststart is built by its own script where this
#                            tree has it, and its .build folder taken
#   Q2_COMPONENTS=/abs/dir   for "build" with Q2_BUNDLE=shared: the engine's components as
#                            scripts/engine.zsh build stages them (default: work/components). With
#                            a whole set the bundle carries the apps' backend and the window's
#                            "Get It from Steam" works; 0, or no whole set: a bundle without it
#   Q2_BUNDLE=pack           for "build": the bundle the pack nests (Contents/Resources/Games of
#                            "Quakes on Mac.app"). As shared, and: no first-start window, no
#                            backend or components (the pack has its own panel and carries the
#                            backend itself), and an identifier of its own,
#                            cz.jandrly.quakeonmac.q2pro.pack. A player with the standalone app
#                            and the pack would otherwise have two bundles under one identifier,
#                            and Launch Services could start the wrong one: the nested bundle is
#                            always opened by its path (scripts/qom.zsh play quake2 does)
#   Q2_BUNDLE=shared         for "build": a bundle whose own defaults are the shared folder every
#                            app uses (scripts/platform.zsh), under the HOME of whoever starts it,
#                            with nothing of this checkout in its file. Default: checkout, a
#                            double click of work/q2/Q2PRO.app plays from this checkout's folders
#   Q2_FPS=250               r_maxfps, the cap on drawn frames (default 250; 0: none; Q2PRO's
#                            limit is 1000). Physics and packets keep Q2PRO's own settings
#                            (cl_maxfps, cl_maxpackets): they are the player's
#   Q2_WINDOW=1280x720       a window of that size, not fullscreen (for development)
#   Q2_SENS=2.00  Q2_YAW=0.022  Q2_FOV=110   the mouse and the view, Quake Live's: degrees a count
#                            are Q2_SENS * Q2_YAW. Set at every start
#   Q2_ZOOM_FOV=75  Q2_ZOOM_KEY="MOUSE2 MOUSE3 MOUSE4 MOUSE5"   zoom while one of the keys is held
#                            (the alias +qzoom); Q2_ZOOM_KEY= binds no key
#   Q2_QL_ZOOMSENS=1         Quake Live's cg_zoomSensitivity: the zoomed sensitivity is computed
#                            from it, the two fovs and the screen's shape (Q2_ZOOM_SENS=N: by hand)
#   Q2_SHOT_SIZE=1280x720    the size of shot's and timedemo's off-screen picture
#   GLMT_PRESENT=tear        every frame at once from the game's own thread (default: async, the
#                            same from a thread of glmt's, as Quake Live is played)
#   GLMT_BACKEND=null  GLMT_STATS=500  GLMT_DEBUG=1  GLMT_TRACE="30 400"  GLMT_PROFILE=1
#   GLMT_FLIP_TRACE=/path    as for Quake Live (scripts/common.zsh)
#   Q2_ORIG_MODE=9  Q2_ORIG_FULLSCREEN=1  Q2_ORIG_FPS=125  Q2_ORIG_BATCH=1   the original's: its
#                            mode number (0 to 9), fullscreen, cl_maxfps, calls in batches
set -euo pipefail
# QOM_LOGS: the logs' folder as the apps' backend hands it over (scripts/qom.zsh; the same name the
# bundle's launcher reads). It wins over QL_LOGS.
[[ -z "${QOM_LOGS:-}" ]] || export QL_LOGS="$QOM_LOGS"
source "${0:A:h}/common.zsh"

# --- where things are ----------------------------------------------------------------------------
Q2_WORK="${Q2_WORK:-$WORK/q2}"
Q2_SRC="$Q2_WORK/src"            # Q2PRO's and SDL2's sources
Q2_BUILD="$Q2_WORK/build"        # glmt/, sdl2/, q2pro/
Q2_SDL="$Q2_WORK/sdl2"           # SDL2 installed: include/, lib/libSDL2.a, lib/pkgconfig
# Q2PRO is an app bundle: macOS takes a program for a game (Game Mode when it is fullscreen) by what
# its bundle's Info.plist says, and a bare binary has none. Double-clicking it starts the game as
# "play" does; the scripts start the binary inside it.
Q2_APP="${${Q2_APP:-$Q2_WORK/Q2PRO.app}:A}"   # (Q2_APP: the bundle inside an app, or the bundle this script is in)
# (the pack's form of the bundle: see Q2_BUNDLE above)
if [[ "${Q2_BUNDLE:-}" == pack ]]; then
  Q2_BUNDLE=shared Q2_FIRSTSTART=0 Q2_COMPONENTS=0
  Q2_BUNDLE_ID="${Q2_BUNDLE_ID:-cz.jandrly.quakeonmac.q2pro.pack}"
fi
Q2_BIN="$Q2_APP/Contents/MacOS"  # q2pro, libglmt.dylib, baseq2/game<cpu>.dylib, launch (the launcher: not "Q2PRO", which on a Mac's disk is the same name as q2pro)
# (a build from before it was a bundle, in work/q2/bin, is played until the next build replaces it)
[[ -x "$Q2_BIN/q2pro" || ! -x "$Q2_WORK/bin/q2pro" ]] || Q2_BIN="$Q2_WORK/bin"
Q2_HOME="${Q2_HOME:-$Q2_WORK/home}"
Q2_OFFSCREEN_HOME="$Q2_WORK/offscreen"   # the same for shot and timedemo: they must not write the player's config
Q2_DEMO="$Q2_WORK/demo"          # baseq2/ of id's demo
Q2_FPS="${Q2_FPS:-250}"
# The mouse and the view as they are in Quake Live (the played config, read 2026-11-23:
# sensitivity 2.00, m_yaw and m_pitch 0.022, no acceleration, no filter, raw input, cg_fov 110,
# cg_zoomfov 75). The rule here: every Quake turns as Quake Live does, and that is not for a
# game's own config to drift from, so these are set at every start (write_cfg).
#   Q2PRO turns sensitivity * m_yaw degrees for each count of the mouse (src/client/input.c,
#   CL_MouseMove, with m_accel 0, m_filter 0 and m_autosens 0): the formula Quake Live has. So the
#   same two numbers give the same 0.044 degrees a count.
Q2_SENS="${Q2_SENS:-2.00}"
Q2_YAW="${Q2_YAW:-0.022}"
Q2_FOV="${Q2_FOV:-110}"
# Zoom: Quake II has none of its own. A held key sets fov to Q2_ZOOM_FOV and sensitivity to the
# zoomed value, and back on release. The zoomed value is Quake Live's zoomed turning expressed as a
# Q2PRO sensitivity (zoom_sens, below); Q2_ZOOM_SENS sets it by hand.
Q2_ZOOM_FOV="${Q2_ZOOM_FOV:-75}"
Q2_QL_ZOOMSENS="${Q2_QL_ZOOMSENS:-1}"   # his cg_zoomSensitivity
Q2_ZOOM_SENS="${Q2_ZOOM_SENS:-}"
# (his Quake Live has +zoom on these four buttons; empty: the alias +qzoom is made and no key bound)
Q2_ZOOM_KEY="${Q2_ZOOM_KEY-MOUSE2 MOUSE3 MOUSE4 MOUSE5}"
Q2_STEAM_DIR="$STEAM_DIR/steamapps/common/Quake 2"   # app 2320: the original at its root, the remaster in rerelease/

# --- pins: bump a URL, its size and its checksum together -----------------------------------------
# Q2PRO has no numbered releases, only a rolling "nightly" tag: the pin is a commit.
Q2PRO_URL=https://github.com/q2pro/q2pro
Q2PRO_COMMIT=601a8df8433b0c50dbbe37c0716c3793fff140a7   # r3834, 2025-12-11
SDL2_VERSION=2.32.10
SDL2_URL=https://github.com/libsdl-org/SDL/releases/download/release-$SDL2_VERSION/SDL2-$SDL2_VERSION.tar.gz
SDL2_SHA256=5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165
# id Software's Quake II demo (q2-314-demo-x86.exe, 1998): a self-extracting zip. Its licence
# (DOCS/license.txt in it) allows using it for non-commercial, recreational purposes. id's own FTP
# server is gone; this is the Yamagi Quake II project's mirror of it.
Q2DEMO_URL=https://deponie.yamagi.org/quake2/idstuff/q2-314-demo-x86.exe
Q2DEMO_SIZE=39015499
Q2DEMO_SHA256=7ace5a43983f10d6bdc9d9b6e17a1032ba6223118d389bd170df89b945a04a1e
# the macOS the binaries are built for (glmt's Makefile has the same)
[[ "$(uname -s)" == Darwin ]] && LAUNCHER_ARCH="-arch arm64" || LAUNCHER_ARCH=""
export MACOSX_DEPLOYMENT_TARGET="${MACOSX_DEPLOYMENT_TARGET:-26.0}"

say() { print -r -- "[q2] $*"; }
die() { print -r -- "[q2] $*" >&2; exit 1; }

# --- downloads ------------------------------------------------------------------------------------
# fetch <url> <file> <sha256>: the file with that checksum, downloaded if it is not there
fetch() {
  local url=$1 file=$2 sum=$3
  if [[ -f "$file" && "$(sha256_of "$file")" == "$sum" ]]; then return 0; fi
  mkdir -p "${file:h}"
  say "downloading ${url:t}"
  curl -fsSL --retry 3 -o "$file.part" "$url" || die "the download of $url failed"
  [[ "$(sha256_of "$file.part")" == "$sum" ]] || { rm -f "$file.part"; die "${url:t} does not have the pinned checksum: nothing of it is used"; }
  mv -f "$file.part" "$file"
}

# --- the game's data: three sources ---------------------------------------------------------------
# Q2PRO needs baseq2/pak0.pak and what lies beside it. It can come from three places, and the
# player chooses one (the first-start window; "use" here):
#
#   steam    Steam's Quake II (app 2320) in the bottle: the original game's files (not the
#            remaster's, which is in rerelease/) are copied into Q2_STORE/steam, as a folder's are.
#            The native game then does not depend on the bottle, which may be moved or removed and
#            whose files Steam may replace under a running game. Nothing is written there.
#   folder   a folder that holds baseq2 (a CD, GOG's install, another computer's): its game files
#            are copied into Q2_STORE/imported, since the folder may be a disc that goes away.
#            On the same APFS volume the copy is a clone and takes no room.
#   free     id's demo of 1998, a pinned download: three levels, no online play. ("free" is the
#            name the first-start window's two games share: Quake's is its shareware.)
#
# The choice is a line in Q2_STORE/source.conf and the symbolic link Q2_STORE/current, which the
# app's launcher follows (launcher.conf), so that a choice changes no file inside the signed bundle.
Q2_STORE="${Q2_STORE:-$Q2_WORK/data}"
Q2_IMPORTED="$Q2_STORE/imported"         # a chosen folder's copy
Q2_STEAM_COPY="$Q2_STORE/steam"          # the copy of Steam's
Q2_CURRENT="$Q2_STORE/current"
Q2_SOURCE_CONF="$Q2_STORE/source.conf"
Q2_BUSY="$Q2_STORE/busy"                 # "<what> <pid>" while a long step of "use" runs
Q2_STEAM_APPID=2320
Q2_STEAM_MANIFEST="$STEAM_DIR/steamapps/appmanifest_$Q2_STEAM_APPID.acf"
# What Steam downloads for app 2320 (build 20742936, read from an install's manifest on 2026-11-24):
# 3,982 MB (a million bytes each, as everywhere here), 5,627 MB on disk, because the package
# carries the 2023 remaster too. The original's own game files are 197 MB of it (baseq2's three
# pak files), and 215 MB more for the two mission packs' and CTF's.
Q2_STEAM_DOWNLOAD=3982382816
# The mission packs' and CTF's data, taken along when a folder has them (their game code is another
# matter: docs/games/q2.md)
Q2_EXTRAS=(rogue xatrix ctf)
# pak0.pak by its size: the full game's (3.20; sha256 1ce99eb1…91679) and the demo's (cae25718…8d09)
Q2_PAK0_FULL=183997730
Q2_PAK0_DEMO=49951322
# For the tests: a local file that stands in for the demo's download (its own size and checksum)
# (a file that is not there is a download that fails)
if [[ -n "${Q2_TEST_DEMO:-}" ]]; then
  Q2DEMO_URL="file://$Q2_TEST_DEMO" Q2DEMO_SHA256=none Q2DEMO_SIZE=0
  [[ ! -f "$Q2_TEST_DEMO" ]] || Q2DEMO_SHA256=$(sha256_of "$Q2_TEST_DEMO") Q2DEMO_SIZE=$(wc -c <"$Q2_TEST_DEMO" | tr -d ' ')
fi

setopt extendedglob
zmodload -F zsh/stat b:zstat 2>/dev/null || true

file_size() { [[ -f "$1" ]] && wc -c <"$1" | tr -d ' ' || print 0; }
# tree_bytes <dir>: the sizes of its files, added up
tree_bytes() {
  local -a sizes; local -i sum=0; local s
  [[ -d "$1" ]] || { print 0; return 0; }
  zstat -A sizes +size -- "$1"/**/*(.DN) 2>/dev/null || true
  for s in $sizes; do sum+=s; done
  print -r -- $sum
}
conf_get() { [[ -f "$Q2_SOURCE_CONF" ]] && sed -n "s/^$1=//p" "$Q2_SOURCE_CONF" | tail -1 || true; }
conf_set() { # <key> <value>; an empty value takes the line out
  mkdir -p "$Q2_STORE"
  { [[ ! -f "$Q2_SOURCE_CONF" ]] || grep -v "^$1=" "$Q2_SOURCE_CONF" || true; [[ -z "$2" ]] || print -r -- "$1=$2"; } >"$Q2_SOURCE_CONF.new"
  mv -f "$Q2_SOURCE_CONF.new" "$Q2_SOURCE_CONF"
}
# has_data <dir>: it holds baseq2/pak0.pak
has_data() { [[ -n "$1" && -f "$1/baseq2/pak0.pak" ]]; }
# kind_of <dir>: full, demo or unknown, by pak0.pak's size
kind_of() {
  case "$(file_size "$1/baseq2/pak0.pak")" in
    $Q2_PAK0_FULL) print full ;;
    $Q2_PAK0_DEMO) print free ;;
    *) print unknown ;;
  esac
}
data_kind() { # for a sentence
  case "$(kind_of "$1")" in
    full) print -r -- "the full game" ;;
    free) print -r -- "the demo (maps demo1, demo2, demo3 only)" ;;
    *) print -r -- "a pak0.pak that is neither the full game's nor the demo's" ;;
  esac
}
# find_baseq2 <dir>: the baseq2 folder a chosen folder means, in whatever case its names are: the
# folder itself, baseq2 in it, or a CD's Install/Data/baseq2. Nothing if there is none with pak0.pak.
find_baseq2() {
  local d=${1%/} f
  [[ -d "$d" ]] || return 0
  for f in "$d"/(#i)pak0.pak(N.) "$d"/(#i)baseq2/(#i)pak0.pak(N.) "$d"/(#i)install/(#i)data/(#i)baseq2/(#i)pak0.pak(N.); do
    print -r -- "${f:h}"; return 0
  done
  return 0
}

# steam_state: how far Steam's copy is, in STEAM_IS (and STEAM_BYTES, STEAM_TOTAL while it downloads):
#   no-engine, no-glmt, no-bottle, no-steam   what "Get it from Steam" has to make first (Steam is
#                never started on an engine without glmt. The steps themselves are the apps'
#                backend's, scripts/qom.zsh steam-copy; this only says where they stand)
#   absent       Steam is there and does not have the game
#   installing   Steam is downloading or unpacking it (its manifest's counters)
#   found        the game is fully installed and its baseq2/pak0.pak is there (STEAM_IN_BOTTLE=1),
#                or its files were copied out before and the copy is there: "use steam" works
steam_state() {
  local flags
  STEAM_BYTES=0 STEAM_TOTAL=0 STEAM_IN_BOTTLE=1
  if [[ -f "$Q2_STEAM_MANIFEST" ]]; then
    flags=$(sed -n 's/^[[:space:]]*"StateFlags"[[:space:]]*"\([0-9]*\)".*/\1/p' "$Q2_STEAM_MANIFEST" | head -1)
    STEAM_TOTAL=$(sed -n 's/^[[:space:]]*"BytesToDownload"[[:space:]]*"\([0-9]*\)".*/\1/p' "$Q2_STEAM_MANIFEST" | head -1)
    STEAM_BYTES=$(sed -n 's/^[[:space:]]*"BytesDownloaded"[[:space:]]*"\([0-9]*\)".*/\1/p' "$Q2_STEAM_MANIFEST" | head -1)
    : ${STEAM_TOTAL:=0} ${STEAM_BYTES:=0}
    # 4 is "fully installed"; Steam adds bits to it while an update waits or the game runs
    if (( (${flags:-0} & 4) )) && has_data "$Q2_STEAM_DIR"; then STEAM_IS=found; return 0; fi
  elif has_data "$Q2_STEAM_DIR"; then STEAM_IS=found; return 0   # (the folder without Steam's record of it: a copied bottle)
  fi
  STEAM_IN_BOTTLE=0
  if has_data "$Q2_STEAM_COPY"; then STEAM_IS=found; return 0; fi
  if ! engine_ok; then STEAM_IS=no-engine
  elif ! glmt_installed; then STEAM_IS=no-glmt
  elif [[ -f "$Q2_STEAM_MANIFEST" ]]; then STEAM_IS=installing
  elif [[ -f "$STEAM_DIR/steam.exe" ]]; then STEAM_IS=absent
  elif [[ -f "$BOTTLE/system.reg" ]]; then STEAM_IS=no-steam
  else STEAM_IS=no-bottle
  fi
}

# source_dir <source>: the folder that source's data is in, whether it is there or not
source_dir() {
  case "$1" in
    steam) print -r -- "$Q2_STEAM_COPY" ;;
    folder) print -r -- "$Q2_IMPORTED" ;;
    free) print -r -- "$Q2_DEMO" ;;
  esac
}
# data_dir: the folder the game is started on, or nothing. Q2_DATA says it outright; else the chosen
# source; else, where nothing was chosen yet (the scripts without the window), the first there is
# (Steam's own folder among them, read in place: a checkout's play before any choice).
data_dir() {
  local d chosen=$(conf_get source)
  if [[ -n "${Q2_DATA:-}" ]]; then has_data "$Q2_DATA" && print -r -- "$Q2_DATA"; return 0; fi
  if [[ -n "$chosen" ]]; then d=$(source_dir "$chosen"); has_data "$d" && print -r -- "$d"; return 0; fi
  for d in "$Q2_STEAM_COPY" "$Q2_STEAM_DIR" "$Q2_IMPORTED" "$Q2_DEMO"; do
    has_data "$d" && { print -r -- "$d"; return 0; }
  done
  return 0
}
need_data() {
  DATA=$(data_dir)
  [[ -n "$DATA" ]] || die "no Quake II data: scripts/q2.zsh source says what there is; scripts/q2.zsh use steam | use folder <dir> | use free chooses"
}
# busy_now: the long step that runs, or nothing (a step whose process is gone is none)
busy_now() {
  local what pid
  [[ -f "$Q2_BUSY" ]] || return 0
  read -r what pid <"$Q2_BUSY" || true
  [[ -n "${pid:-}" ]] && kill -0 "$pid" 2>/dev/null && print -r -- "$what"
  return 0
}
# point_current <dir>: the link the launcher follows, replaced in one step (a rename), so that
# "current/baseq2/pak0.pak is there" and "a source is chosen and usable" are never apart.
# The rename is the system's mv, told not to follow the old link into the folder it points at
# (without that, mv would put the new link inside that folder): -h on macOS, -T with GNU. No
# scripting runtime: a player's Mac has zsh and the system's file tools, and may have no perl.
point_current() {
  mkdir -p "$Q2_STORE"
  rm -f "$Q2_CURRENT.new"
  ln -s "$1" "$Q2_CURRENT.new"
  if [[ "$(uname -s)" == Darwin ]]; then
    /bin/mv -f -h "$Q2_CURRENT.new" "$Q2_CURRENT" 2>/dev/null || true
  else
    mv -f -T "$Q2_CURRENT.new" "$Q2_CURRENT" 2>/dev/null || true
  fi
  # (a mv that knows neither option leaves the new link where it was: then the old link is
  # replaced by zsh's own ln, in two steps, which is right though not in one)
  if [[ -L "$Q2_CURRENT.new" || "$(readlink "$Q2_CURRENT" 2>/dev/null)" != "$1" ]]; then
    zmodload -F zsh/files b:zf_ln
    zf_ln -s -f -h "$1" "$Q2_CURRENT"
    rm -f "$Q2_CURRENT.new"
  fi
  [[ "$(readlink "$Q2_CURRENT")" == "$1" ]] || die "the link $Q2_CURRENT could not be set"
}

# data_status ("source"): everything the first-start window shows, as key=value lines and nothing
# else. It runs on a timer there: files and Steam's record only, no network and nothing of Wine.
data_status() {
  local chosen=$(conf_get source) folder=$(conf_get folder) busy=$(busy_now) d ready=0 kind="" extras=() e
  local tried=$(conf_get folder_tried) imported_from=""
  local folder_state=none folder_message="" demo_state=absent demo_message="" part="$DOWNLOADS/q2-314-demo-x86.exe.part"
  local copying=""
  steam_state
  d=$(data_dir)
  [[ -z "$d" ]] || kind=$(kind_of "$d")
  # ready is what the launcher's gate looks at, by the same path: the link "use" made, with data
  # behind it (a chosen source whose files went away is not ready)
  [[ ! -f "$Q2_CURRENT/baseq2/pak0.pak" ]] || ready=1
  [[ -z "$d" ]] || for e in $Q2_EXTRAS; do [[ ! -f "$d/$e/pak0.pak" ]] || extras+=($e); done

  # The folder's row is about the last folder chosen: one that was refused shows why, also while
  # an earlier folder's copy is still there and in use (imported_from says which that was).
  has_data "$Q2_IMPORTED" && imported_from=$folder
  [[ "$busy" != use-folder ]] || copying="$Q2_IMPORTED.new"
  [[ "$busy" != use-steam ]] || copying="$Q2_STEAM_COPY.new"
  if [[ "$busy" == use-folder ]]; then folder_state=importing; folder=${tried:-$folder}
  elif [[ -n "$(conf_get folder_error)" ]]; then folder_state=missing folder_message=$(conf_get folder_error) folder=$tried
  elif has_data "$Q2_IMPORTED"; then
    folder_state=ok folder_message="pak0.pak found."
    [[ "$(kind_of "$Q2_IMPORTED")" != free ]] || folder_message="pak0.pak found: the demo's."
  else folder=""
  fi
  if [[ "$busy" == use-free ]]; then demo_state=downloading
  elif has_data "$Q2_DEMO"; then demo_state=ready
  elif [[ -n "$(conf_get demo_error)" ]]; then demo_state=failed demo_message=$(conf_get demo_error)
  fi

  print -r -- "ready=$ready"
  print -r -- "source=$chosen"
  print -r -- "data=$d"
  print -r -- "data_kind=$kind"
  print -r -- "extras=$extras"
  print -r -- "steam=$STEAM_IS"
  print -r -- "steam_dir=$( [[ $STEAM_IS == found ]] && { (( STEAM_IN_BOTTLE )) && print -r -- "$Q2_STEAM_DIR" || print -r -- "$Q2_STEAM_COPY"; } )"
  print -r -- "steam_copied=$( has_data "$Q2_STEAM_COPY" && print 1 || print 0 )"
  print -r -- "steam_message=$(conf_get steam_error)"
  print -r -- "steam_bytes=$STEAM_BYTES"
  print -r -- "steam_total=$( (( STEAM_TOTAL )) && print $STEAM_TOTAL || print $Q2_STEAM_DOWNLOAD )"
  print -r -- "steam_running=$( bottle_running && print 1 || print 0 )"
  print -r -- "engine_total=$ENGINE_SIZE"
  print -r -- "folder=$folder"
  print -r -- "folder_state=$folder_state"
  print -r -- "folder_message=$folder_message"
  print -r -- "imported_from=$imported_from"
  print -r -- "import_bytes=$( [[ -n "$copying" ]] && tree_bytes "$copying" || print 0 )"
  print -r -- "import_total=$( [[ -n "$copying" ]] && conf_get import_total || print 0 )"
  print -r -- "free=$demo_state"
  print -r -- "free_bytes=$( [[ $demo_state == downloading ]] && file_size "$part" || print 0 )"
  print -r -- "free_total=$Q2DEMO_SIZE"
  print -r -- "free_message=$demo_message"
  print -r -- "busy=$busy"
}

# fetch_demo: the demo's data into Q2_DEMO, downloaded if it is not there. Returns 1 with the
# reason in the choice file (demo_error) if the download or the archive fails.
fetch_demo() {
  local exe="$DOWNLOADS/q2-314-demo-x86.exe"
  conf_set demo_error ""
  if has_data "$Q2_DEMO"; then say "the demo's data is in $Q2_DEMO"; return 0; fi
  if [[ ! -f "$exe" || "$(sha256_of "$exe")" != "$Q2DEMO_SHA256" ]]; then
    mkdir -p "$DOWNLOADS"
    say "downloading id's Quake II demo ($(((Q2DEMO_SIZE + 500000) / 1000000)) MB)"
    if ! curl -fsSL --retry 2 -o "$exe.part" "$Q2DEMO_URL"; then
      rm -f "$exe.part"
      conf_set demo_error "The download stopped. Check the network connection."
      say "the download of $Q2DEMO_URL failed" >&2; return 1
    fi
    if [[ "$(sha256_of "$exe.part")" != "$Q2DEMO_SHA256" ]]; then
      rm -f "$exe.part"
      conf_set demo_error "The download is not the demo expected. Nothing of it is used."
      say "${Q2DEMO_URL:t} does not have the pinned checksum: nothing of it is used" >&2; return 1
    fi
    mv -f "$exe.part" "$exe"
  fi
  rm -rf "$Q2_DEMO.new"; mkdir -p "$Q2_DEMO.new"
  # (a self-extracting zip: unzip warns about the program in front of the archive and returns 1)
  unzip -q -o "$exe" 'Install/Data/baseq2/pak0.pak' 'Install/Data/baseq2/players/*' 'Install/Data/DOCS/license.txt' -d "$Q2_DEMO.new" >/dev/null 2>&1 || (( $? == 1 )) || true
  if [[ ! -f "$Q2_DEMO.new/Install/Data/baseq2/pak0.pak" ]]; then
    rm -rf "$Q2_DEMO.new"
    conf_set demo_error "The demo's archive does not unpack."
    say "the demo does not unpack to baseq2/pak0.pak" >&2; return 1
  fi
  rm -rf "$Q2_DEMO"; mkdir -p "$Q2_DEMO"
  mv "$Q2_DEMO.new/Install/Data/baseq2" "$Q2_DEMO/baseq2"
  [[ ! -f "$Q2_DEMO.new/Install/Data/DOCS/license.txt" ]] || mv "$Q2_DEMO.new/Install/Data/DOCS/license.txt" "$Q2_DEMO/license.txt"
  rm -rf "$Q2_DEMO.new"
  say "the demo's data is in $Q2_DEMO (its licence: $Q2_DEMO/license.txt)"
}

# copy_in <from> <to>: a file's copy, a clone where the volume makes one (no room taken, at once)
copy_in() {
  if [[ "$(uname -s)" == Darwin ]]; then cp -c "$1" "$2" 2>/dev/null || cp "$1" "$2"
  else cp --reflink=auto "$1" "$2"; fi
}
# folder_verdict <dir>: what a folder is as a source of the game's files, written nowhere: BASE
# (its baseq2, or nothing), VERDICT (ok, missing) and MESSAGE, the sentence for the window's row.
folder_verdict() {
  local chosen=${1:A} copy
  VERDICT=ok MESSAGE="pak0.pak found."
  BASE=$(find_baseq2 "$chosen")
  if [[ -z "$BASE" ]]; then VERDICT=missing MESSAGE="No pak0.pak in that folder."; return 0; fi
  for copy in "$Q2_IMPORTED" "$Q2_STEAM_COPY"; do
    if [[ "${BASE:A}" == "${copy:A}/baseq2" || "${BASE:A}" == "${copy:A}.new/baseq2" ]]; then
      BASE="" VERDICT=missing MESSAGE="That folder is the copy already made."; return 0
    fi
  done
  # (by the file as it is named there, whatever its case)
  local -a pak=("$BASE"/(#i)pak0.pak(N.))
  [[ "$(file_size "$pak[1]")" != $Q2_PAK0_DEMO ]] || MESSAGE="pak0.pak found: the demo's."
  return 0
}
# check_folder <dir> ("check folder"): the verdict as lines, for a window that shows it before
# anything is chosen. Nothing is written, copied or remembered.
check_folder() {
  [[ -n "${1:-}" ]] || die "usage: q2.zsh check folder <dir>"
  folder_verdict "$1"
  print -r -- "folder=${1:A}"
  print -r -- "folder_state=$VERDICT"
  print -r -- "folder_message=$MESSAGE"
}

# copy_game <dir> <to> <error key>: the game files of a folder into <to>: baseq2's pak files, its
# players folder and maps.lst, and the pak files of the mission packs and CTF where they lie beside
# it. Lower-case names, whatever the folder's are. Not the remaster (Steam's folder has it in
# rerelease/, which is not looked into), not the cinematics, no programs. Nothing is written to
# the folder. Returns 1 with the reason in the choice file under <error key>.
copy_game() {
  local chosen=${1:A} to=$2 key=$3 base parent f e name sub
  local -a list; local -i total=0 free
  conf_set $key ""
  folder_verdict "$chosen"
  if [[ "$VERDICT" != ok ]]; then
    conf_set $key "$MESSAGE"
    say "$chosen: $MESSAGE (looked in it, in its baseq2 and in Install/Data/baseq2)" >&2; return 1
  fi
  base=$BASE parent=${BASE:h}
  # what is taken: <the folder it goes to>/<its lower-case name> <- <the file>
  for f in "$base"/(#i)pak[0-9].pak(N.) "$base"/(#i)maps.lst(N.); do list+=("baseq2/${(L)f:t}" "$f"); done
  for sub in "$base"/(#i)players(N/); do
    for f in "$sub"/**/*(N.); do list+=("baseq2/players/${(L)${f#$sub/}}" "$f"); done
  done
  for e in $Q2_EXTRAS; do
    for sub in "$parent"/(#i)$e(N/); do
      for f in "$sub"/(#i)pak[0-9].pak(N.); do list+=("$e/${(L)f:t}" "$f"); done
    done
  done
  for name f in $list; do total+=$(file_size "$f"); done
  conf_set import_total $total
  mkdir -p "$Q2_STORE"
  free=$(df -Pk "$Q2_STORE" | awk 'NR == 2 { print $4 }')
  # (a clone needs none of it, but whether it will be one is only known by trying)
  if (( free * 1024 < total )) && [[ "$(df -P "$Q2_STORE" | awk 'NR == 2 { print $1 }')" != "$(df -P "$base" | awk 'NR == 2 { print $1 }')" ]]; then
    conf_set $key "Not enough room: $(((total + 500000) / 1000000)) MB are needed."
    say "not enough room in $Q2_STORE for $(((total + 500000) / 1000000)) MB" >&2; return 1
  fi
  say "copying $(((total + 500000) / 1000000)) MB of game files from $parent"
  rm -rf "$to.new"
  for name f in $list; do
    mkdir -p "$to.new/${name:h}"
    if ! copy_in "$f" "$to.new/$name"; then
      rm -rf "$to.new"
      conf_set $key "A file could not be read: ${f:t}."
      say "$f does not copy" >&2; return 1
    fi
  done
  rm -rf "$to"
  mv "$to.new" "$to"
  if ! has_data "$to"; then
    conf_set $key "The copy did not finish."
    say "the copy in $to has no baseq2/pak0.pak" >&2; return 1
  fi
  say "the game files are in $to: $(data_kind "$to")"
}
# import_folder <dir>: a chosen folder's game files into Q2_IMPORTED.
import_folder() {
  # folder_tried and folder_error are the attempt; folder is the one the copy in place came from
  conf_set folder_tried "${1:A}"
  copy_game "$1" "$Q2_IMPORTED" folder_error || return 1
  conf_set folder "${1:A}"; conf_set folder_tried ""
}

# use_source steam | free | folder <dir> | none: the choice. The long steps (the demo's download, a
# folder's copy) run here, and "source" says how far they are; the choice only counts once its data
# is there, and a step that fails leaves the choice as it was.
use_source() {
  local what=${1:-} dir=${2:-} busy=$(busy_now) step=""
  [[ -z "$busy" ]] || die "$busy is still running: wait for it (scripts/q2.zsh source), then again"
  case "$what" in
    steam)
      steam_state
      [[ "$STEAM_IS" == found ]] || die "Steam's Quake II is not there (steam=$STEAM_IS): install it in Steam first (an app: qom.zsh steam-copy quake2; a checkout: scripts/ql.zsh steam)"
      # Copied anew from the bottle while Steam's copy is there (a clone: at once). Not under a
      # game that runs on the copy, and not when Steam's own has gone: the copy made before stays.
      if (( STEAM_IN_BOTTLE )) && ! { has_data "$Q2_STEAM_COPY" && q2pro_running; }; then step=use-steam; fi
      ;;
    free) step=use-free ;;
    folder)
      [[ -n "$dir" ]] || die "usage: q2.zsh use folder <dir>"
      # the copy replaces the one the game may be reading
      [[ "$(conf_get source)" != folder ]] || ! q2pro_running || die "Quake II runs on the copy that would be replaced: end the game first"
      step=use-folder ;;
    none)
      conf_set source ""; conf_set folder_error ""; conf_set folder_tried ""; rm -f "$Q2_CURRENT"
      say "no source is chosen (the data that is there stays)"; return 0 ;;
    *) die "usage: q2.zsh use steam | use free | use folder <dir> | use none" ;;
  esac
  mkdir -p "$Q2_STORE"
  if [[ -n "$step" ]]; then
    print -r -- "$step $$" >"$Q2_BUSY"
    case "$what" in
      free) fetch_demo ;;
      steam) copy_game "$Q2_STEAM_DIR" "$Q2_STEAM_COPY" steam_error ;;
      folder) import_folder "$dir" ;;
    esac || { rm -f "$Q2_BUSY"; return 1; }
    rm -f "$Q2_BUSY"
  fi
  [[ "$what" == folder ]] || { conf_set folder_error ""; conf_set folder_tried ""; }
  conf_set source "$what"
  point_current "$(source_dir "$what")"
  # (what a start needs in Q2PRO's own folder: from here on the bundle may be started by anyone,
  # a double click or the first-start window, without this script being asked again)
  prepare_home
  say "Quake II plays with $what: $(data_kind "$(source_dir "$what")")"
}

# --- build ----------------------------------------------------------------------------------------
game_lib() { print -r -- "$Q2_BIN/baseq2"/game*.dylib(N[1]); }
built() { [[ -x "$Q2_BIN/q2pro" && -f "$Q2_BIN/libglmt.dylib" && -n "$(game_lib)" ]]; }
need_built() { built || die "Q2PRO is not built: scripts/q2.zsh build"; }
q2pro_running() { [[ -n "$(ps -axww -o command= 2>/dev/null | awk -v b="$Q2_BIN/q2pro" 'index($0, b) == 1' || true)" ]]; }

# A build takes every core for a few minutes, and an off-screen run the GPU for seconds: never
# beside a game that is being played. Checked before each step of a build, so a game started in the
# middle stops the build at the next one.
no_game() {
  # A game under Wine is a process whose command line begins with its Windows path; a native one is
  # told by its executable alone. (Arguments are not looked at: a build tool whose arguments hold a
  # folder named after a game is not that game.)
  local g=$(ps -axww -o command= 2>/dev/null | grep -i -E '^[a-z]:\\.*\\(quakelive_steam|quake4|quake2)\.exe( |$)' | head -1 || true)
  [[ -n "$g" ]] || g=$(ps -axww -o comm= 2>/dev/null | grep -E '/(q2pro|ezquake[^/]*)$' | head -1 || true)
  [[ -z "$g" ]] || die "a game runs (${g[1,80]}): this waits until it has ended. Run the command again then"
}

build_glmt() {
  no_game
  say "1/4 glmt (tests, then the library for Quake II alone)"
  mkdir -p "$Q2_BUILD"
  # Two libraries from the one source tree:
  #   build/glmt-any  the library for every program, the game told by the program's name (as
  #                   Wine's driver loads it): the tests run on it, and the original quake2.exe
  #                   gets it under Wine (QL_GLMT_LIB), where one session may start other games
  #   build/glmt      the library for Quake II alone (make GAME=IDTECH2): the game is fixed when it
  #                   is compiled, the other games' paths are compiled out. Q2PRO carries this one.
  # FEATURES is the idtech2 row's (GLMT_FEATURES_IDTECH2 in glmt/src/internal.h: texture name 0, the
  # texture matrix, a glBegin that grows); the library does not compile if the two ever differ.
  # Both folders are made anew. make goes by the files' times, and a work folder outlives the
  # checkout that built into it: objects an older tree left there can be newer than this tree's
  # sources, are then not compiled again, and the library does not link (seen 2026-11-27: a build
  # of this tree over one of 434acc7's from another clone, undefined glmt_texture_* symbols).
  rm -rf "$Q2_BUILD/glmt" "$Q2_BUILD/glmt-any"
  {
    make -C "$ROOT/glmt" BUILD="$Q2_BUILD/glmt-any" test all &&
    make -C "$ROOT/glmt" BUILD="$Q2_BUILD/glmt" GAME=IDTECH2 FEATURES=0x26u all
  } >"$LOGS/q2-build-glmt.log" 2>&1 || { tail -30 "$LOGS/q2-build-glmt.log" >&2; die "glmt does not build: $LOGS/q2-build-glmt.log"; }
  grep -E '^[0-9]+ checks' "$LOGS/q2-build-glmt.log" || true
}

build_sdl2() {
  local stamp="$Q2_SDL/.sdl2-$SDL2_SHA256-2" tarball="$DOWNLOADS/SDL2-$SDL2_VERSION.tar.gz"
  if [[ -f "$stamp" && -f "$Q2_SDL/lib/libSDL2.a" ]]; then say "2/4 SDL2 $SDL2_VERSION: built"; return 0; fi
  no_game
  say "2/4 SDL2 $SDL2_VERSION (static, without OpenGL)"
  fetch "$SDL2_URL" "$tarball" "$SDL2_SHA256"
  rm -rf "$Q2_SRC/SDL2-$SDL2_VERSION" "$Q2_BUILD/sdl2" "$Q2_SDL"
  mkdir -p "$Q2_SRC"
  tar -xzf "$tarball" -C "$Q2_SRC"
  # SDL_OPENGL=OFF and SDL_OPENGLES=OFF: SDL then has no OpenGL code at all, so nothing in the game
  # can reach Apple's OpenGL through it. Static: the game is one file plus glmt's library.
  # -ffile-prefix-map: SDL's assertions name their source file (__FILE__), which would put this
  # Mac's folder into the game's binary.
  local map="-ffile-prefix-map=$Q2_SRC/="
  {
    cmake -S "$Q2_SRC/SDL2-$SDL2_VERSION" -B "$Q2_BUILD/sdl2" -DCMAKE_BUILD_TYPE=Release \
      -DCMAKE_C_FLAGS="$map" -DCMAKE_OBJC_FLAGS="$map" \
      -DCMAKE_INSTALL_PREFIX="$Q2_SDL" -DCMAKE_OSX_ARCHITECTURES=arm64 \
      -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TEST=OFF -DSDL_OPENGL=OFF -DSDL_OPENGLES=OFF -DSDL_VULKAN=OFF &&
    cmake --build "$Q2_BUILD/sdl2" -j "$(sysctl -n hw.ncpu 2>/dev/null || print 8)" &&
    cmake --install "$Q2_BUILD/sdl2"
  } >"$LOGS/q2-build-sdl2.log" 2>&1 || { tail -30 "$LOGS/q2-build-sdl2.log" >&2; die "SDL2 does not build: $LOGS/q2-build-sdl2.log"; }
  [[ -f "$Q2_SDL/lib/libSDL2.a" ]] || die "SDL2 built no libSDL2.a: $LOGS/q2-build-sdl2.log"
  touch "$stamp"
}

build_q2pro() {
  local src="$Q2_SRC/q2pro" b="$Q2_BUILD/q2pro" p
  no_game
  say "3/4 Q2PRO at ${Q2PRO_COMMIT[1,8]} with patches/q2pro"
  if [[ ! -d "$src/.git" ]]; then
    mkdir -p "$Q2_SRC"
    git clone --quiet "$Q2PRO_URL" "$src" || die "Q2PRO's source does not clone from $Q2PRO_URL"
  fi
  git -C "$src" cat-file -e "$Q2PRO_COMMIT^{commit}" 2>/dev/null || git -C "$src" fetch --quiet origin || die "Q2PRO's source does not fetch"
  # the tree is the pinned commit plus the patches, whatever a run before left
  git -C "$src" checkout --quiet --force --detach "$Q2PRO_COMMIT" || die "Q2PRO's source has no commit $Q2PRO_COMMIT"
  git -C "$src" clean --quiet -fd -e subprojects
  [[ "$(git -C "$src" rev-parse HEAD)" == "$Q2PRO_COMMIT" ]] || die "Q2PRO's source is not at the pinned commit"
  for p in "$ROOT"/patches/q2pro/*.patch(N); do
    git -C "$src" apply "$p" || die "${p:t} does not apply to Q2PRO $Q2PRO_COMMIT"
  done
  # What the build may find, and nothing else (Homebrew's libraries would make the game depend on
  # Homebrew): my SDL2, and macOS's own libcurl (/usr/lib/libcurl.4.dylib, in every macOS; the SDK
  # has its headers and no pkg-config file, so one is written here). With it Q2PRO fetches maps
  # and models from servers that offer them over HTTP. zlib and libpng come from Q2PRO's own
  # pinned wraps (subprojects/*.wrap), built into the game.
  # Not built in: OpenAL (the software mixer is used), libjpeg, ffmpeg.
  local pc="$Q2_WORK/pkgconfig" curl=disabled curlv conf
  mkdir -p "$pc"; rm -f "$pc/libcurl.pc"
  curlv=$(/usr/bin/curl-config --version 2>/dev/null | awk '{ print $2 }' || true)
  if [[ "${Q2_CURL:-system}" == system && -n "$curlv" && -f "$(xcrun --show-sdk-path 2>/dev/null)/usr/include/curl/curl.h" ]]; then
    print -rl -- "Name: libcurl" "Description: macOS's own libcurl" "Version: $curlv" "Libs: -lcurl" "Cflags:" >"$pc/libcurl.pc"
    curl=enabled
  fi
  conf="$Q2PRO_COMMIT curl=$curl jpeg=${Q2_JPEG:-disabled} glmt=$ROOT/glmt"
  # (meson keeps the options it was set up with: another set is a new build folder)
  [[ "$(cat "$b/.q2-conf" 2>/dev/null)" == "$conf" ]] || rm -rf "$b"
  {
    export PKG_CONFIG_LIBDIR="$Q2_SDL/lib/pkgconfig:$pc"
    unset PKG_CONFIG_PATH
    [[ -f "$b/build.ninja" ]] || meson setup "$b" "$src" --buildtype=release --force-fallback-for=zlib,libpng,libjpeg --prefer-static \
      -Dglmt="$ROOT/glmt" -Dglmt-libdir="$Q2_BUILD/glmt" -Dc_link_args="-Wl,-rpath,@loader_path" \
      -Dsdl2=enabled -Dx11=disabled -Dwayland=disabled -Dlibcurl=$curl -Dopenal=disabled -Davcodec=disabled \
      -Dlibjpeg="${Q2_JPEG:-disabled}" -Dsystem-wide=false &&
    print -r -- "$conf" >"$b/.q2-conf" &&
    meson compile -C "$b"
  } >"$LOGS/q2-build-q2pro.log" 2>&1 || { tail -40 "$LOGS/q2-build-q2pro.log" >&2; die "Q2PRO does not build: $LOGS/q2-build-q2pro.log"; }
}

# build_firststart: the first-start window, by the app tree's own script, where this tree has it
# and no other build of it is named (Q2_FIRSTSTART=<dir>, or 0 for a bundle without the window).
build_firststart() {
  local b="$ROOT/app/games/firststart/build.zsh"
  [[ -z "${Q2_FIRSTSTART:-}" && -f "$b" ]] || return 0
  no_game
  say "the first-start window (app/games/firststart)"
  zsh "$b" >"$LOGS/q2-build-firststart.log" 2>&1 || { tail -20 "$LOGS/q2-build-firststart.log" >&2; die "the first-start window does not build: $LOGS/q2-build-firststart.log (Q2_FIRSTSTART=0 builds the bundle without it)"; }
}

# write_bundle: the bundle's Info.plist and its launcher.
#   LSApplicationCategoryType, LSSupportsGameMode   what makes macOS treat it as a game: Game Mode
#                               comes on when a game is fullscreen
#   NSHighResolutionCapable     the window's drawable has the display's pixels, not its points
# The launcher (the bundle's executable) starts the game as "play" does and becomes q2pro, so the
# game is the bundle's own process from its first instruction.
# bundle_defaults: the folders a double click of the bundle uses, where nothing is handed over.
#   Q2_BUNDLE=checkout   this checkout's (the default): the bundle in work/q2 plays as "play" does
#   Q2_BUNDLE=shared     the shared folder every app uses, as scripts/platform.zsh has it, under
#                        the HOME of whoever starts the game: for a bundle that ships inside an app.
#                        (the launcher fills ${HOME} in at each start; nothing of the Mac it was
#                        built on is in the file)
bundle_defaults() {
  case "${Q2_BUNDLE:-checkout}" in
    checkout)
      BUNDLE_ROOT="$WORK" BUNDLE_DOWNLOADS="$DOWNLOADS" BUNDLE_LOGS="$LOGS"
      BUNDLE_WORK="$Q2_WORK" BUNDLE_STORE="$Q2_STORE" BUNDLE_HOME="$Q2_HOME"
      # (for a build started before anything was chosen, and without the window: the first there is)
      BUNDLE_DATA=("$Q2_STEAM_COPY" "$Q2_STEAM_DIR" "$Q2_IMPORTED" "$Q2_DEMO") ;;
    shared)
      # platform.zsh's own answer, asked with HOME as the text ${HOME}
      local dirs
      dirs=("${(@f)$(env -u QOM_ROOT -u QL_WORK -u QL_LOGS -u QL_DOWNLOADS QOM_SHARED=1 HOME='${HOME}' zsh -fc 'source "$1"; print -rl -- "$WORK" "$DOWNLOADS" "$LOGS" "$GAMES_DIR/quake2"' platform "${${(%):-%x}:A:h}/platform.zsh")}")
      [[ $#dirs == 4 && -z "${(M)dirs:#^\$\{HOME\}/*}" ]] || die "scripts/platform.zsh did not say where the shared folders are"
      BUNDLE_ROOT="$dirs[1]" BUNDLE_DOWNLOADS="$dirs[2]" BUNDLE_LOGS="$dirs[3]"
      # (the store and the home follow Q2_WORK, so a caller that hands that one over moves all three)
      BUNDLE_WORK="$dirs[4]" BUNDLE_STORE='${Q2_WORK}/data' BUNDLE_HOME='${Q2_WORK}/home'
      BUNDLE_DATA=() ;;
    *) die "Q2_BUNDLE is checkout, shared or pack" ;;
  esac
}

# The first-start window (app/games/firststart: "which game files to play with") in the bundle, as
# app/games/README.md lists it. It is taken built (Q2_FIRSTSTART, default the app tree's own build
# folder); a tree without it gives a bundle without a window, which starts the game as before.
#   Contents/MacOS/FirstStart              the program the launcher's "window" line names
#   Contents/Resources/Fonts, Art          the kit's typeface, Quake II's two pictures
#   Contents/Resources/scripts/            this script and what it sources: the window runs them
#   Contents/Resources/first-start.conf    game=quake2, script=scripts/q2.zsh
# Returns 1 where there is no built window.
firststart_dir() {
  local d="${Q2_FIRSTSTART:-$ROOT/app/games/firststart/.build}"
  [[ "$d" != 0 && -x "$d/FirstStart" ]] && print -r -- "$d"
}
put_firststart() {
  local from res="$Q2_APP/Contents/Resources" f here="${${(%):-%x}:A:h}"
  rm -rf "$Q2_BIN/FirstStart" "$res/Fonts" "$res/Art" "$res/scripts" "$res/first-start.conf"
  from=$(firststart_dir) || return 1
  cp -f "$from/FirstStart" "$Q2_BIN/FirstStart"
  mkdir -p "$res/Fonts" "$res/Art" "$res/scripts"
  cp -f "$from"/Resources/Fonts/*(N.) "$res/Fonts/" 2>/dev/null || true
  for f in "$from"/Resources/Art/q2-*(N.); do cp -f "$f" "$res/Art/"; done
  cp -f "$here/q2.zsh" "$here/common.zsh" "$res/scripts/"
  print -rl -- "game=quake2" "script=scripts/q2.zsh" >"$res/first-start.conf"
}

# The apps' backend in the bundle, for the window's "Get It from Steam" (scripts/qom.zsh
# steam-copy quake2: Wine with the engine's components, a bottle and Steam where the shared
# folder has none yet, then Steam's install page; never for the game itself, which is native).
# Laid out as qom.zsh looks for things beside itself, the same in the Quake worker's bundle:
#   Contents/Resources/scripts/qom.zsh, platform.zsh   (common.zsh and q2.zsh are there already)
#   Contents/Resources/scripts/games/quake2.zsh        this game's file only: the others are
#                                                      then "not this app's" to the backend
#   Contents/Resources/scripts/components/             the six files, SERIAL, STAMP
#   first-start.conf                                   backend=scripts/qom.zsh
# Only in a bundle for an app: the backend always works in the shared folder, and a checkout's
# bundle has its game files in the checkout. Only with a whole staged set of components
# (scripts/engine.zsh build; this script does not build them). Returns 1 where it is left out.
components_dir() {
  local d="${Q2_COMPONENTS:-$WORK/components}" here="${${(%):-%x}:A:h}"
  [[ "$d" != 0 && -d "$d" && -f "$here/platform.zsh" ]] || return 1
  [[ -z "$(env -u QOM_ROOT -u QOM_SHARED zsh -fc 'source "$1" >/dev/null 2>&1; components_missing "$2"' platform "$here/platform.zsh" "$d")" ]] || return 1
  print -r -- "$d"
}
put_backend() {
  local from res="$Q2_APP/Contents/Resources" f here="${${(%):-%x}:A:h}"
  [[ "${Q2_BUNDLE:-checkout}" == shared && -f "$res/first-start.conf" && -f "$here/qom.zsh" && -f "$here/games/quake2.zsh" ]] || return 1
  from=$(components_dir) || return 1
  mkdir -p "$res/scripts/games" "$res/scripts/components"
  cp -f "$here/qom.zsh" "$here/platform.zsh" "$res/scripts/"
  cp -f "$here/games/quake2.zsh" "$res/scripts/games/"
  for f in "$from"/*(N.); do cp -f "$f" "$res/scripts/components/"; done
  print -r -- "backend=scripts/qom.zsh" >>"$res/first-start.conf"
}

write_bundle() {
  local window=0
  bundle_defaults
  mkdir -p "$Q2_APP/Contents/MacOS" "$Q2_APP/Contents/Resources"
  ! put_firststart || window=1
  put_backend || true
  # (the first-start window is built for macOS 26.5: a bundle that has it asks for no less)
  local minimum=$MACOSX_DEPLOYMENT_TARGET
  if (( window )) && [[ "$minimum" == <->.<-> ]] && (( minimum < 26.5 )); then minimum=26.5; fi
  cat >"$Q2_APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleName</key><string>${Q2_BUNDLE_NAME:-Q2PRO}</string>
  <key>CFBundleDisplayName</key><string>${Q2_BUNDLE_NAME:-Q2PRO}</string>
  <key>CFBundleIdentifier</key><string>${Q2_BUNDLE_ID:-cz.jandrly.quakeonmac.q2pro}</string>
  <key>CFBundleExecutable</key><string>launch</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleInfoDictionaryVersion</key><string>6.0</string>
  <key>CFBundleShortVersionString</key><string>r3834</string>
  <key>CFBundleVersion</key><string>${Q2PRO_COMMIT[1,8]}</string>
  <key>LSMinimumSystemVersion</key><string>$minimum</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.action-games</string>
  <key>LSSupportsGameMode</key><true/>
  <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
  # The bundle's executable is a compiled launcher, glmt/host/applauncher.c (the Quake 1 worker's, one
  # file for every native game's bundle): macOS takes a process for a game by the executable it is
  # started as, and a script starts as the shell, which is no part of the bundle. It reads
  # Contents/Resources/launcher.conf and becomes q2pro. What a double click starts is all in that
  # file; the scripts start the same launcher and add their own arguments after its (in Q2PRO a
  # later +set wins).
  cc -O2 ${=LAUNCHER_ARCH} -o "$Q2_BIN/launch" "$ROOT/glmt/host/applauncher.c" || die "the bundle's launcher does not compile"
  {
    print -r -- "# written by scripts/q2.zsh build: what Q2PRO.app starts"
    print -r -- "run q2pro"
    print -r -- "env SDL_VIDEO_MAC_FULLSCREEN_SPACES=1"
    print -r -- "env GLMT_PRESENT=async"
    print -r -- "env GLMT_STATS=1000"
    # The folders. Whoever starts the bundle hands them over in the environment (the apps' backend,
    # scripts/qom.zsh play, and this script's play): Q2_DATA, the folder that holds baseq2;
    # Q2_HOME, Q2PRO's own folder; QOM_LOGS, where the logs go. An env line keeps the caller's
    # value, so the ones below are what a double click gets (bundle_defaults). The first-start
    # window runs this script from inside the bundle with the same environment, which is what
    # the others are for: where the choice and the copies are (Q2_STORE), the demo and its
    # download (Q2_WORK, QL_DOWNLOADS), the bottle Steam's copy is in (QL_WORK), this bundle.
    print -r -- "env QOM_LOGS=$BUNDLE_LOGS"
    print -r -- "env QL_WORK=$BUNDLE_ROOT"
    print -r -- "env QL_DOWNLOADS=$BUNDLE_DOWNLOADS"
    print -r -- "env Q2_WORK=$BUNDLE_WORK"
    print -r -- "env Q2_STORE=$BUNDLE_STORE"
    print -r -- "env Q2_HOME=$BUNDLE_HOME"
    print -r -- 'env Q2_APP=${APPLAUNCHER_FOLDER}/../..'
    print -r -- 'env GLMT_LOG=${QOM_LOGS}/q2-glmt.log'
    print -r -- 'log ${QOM_LOGS}/q2pro.log'
    # The window before the game: when there is no data yet (the gate's file, through the folder
    # that was handed over or else the store's link), or with Option held as the app opens.
    if (( window )); then
      print -r -- "window FirstStart"
      print -r -- 'gate ${Q2_DATA:-${Q2_STORE}/current}/baseq2/pak0.pak'
    fi
    # the handed-over folder first; then the chosen source (Q2_STORE/current, the link "use"
    # makes); then, in a checkout, the first there is
    print -rl -- "arg +set" "arg basedir" "arg-folder-with baseq2/pak0.pak|\${Q2_DATA:-}|\${Q2_STORE}/current${BUNDLE_DATA:+|}${(j:|:)BUNDLE_DATA}"
    # (the game's library is beside the binary, wherever the bundle is: inside an app, too)
    print -rl -- "arg +set" "arg libdir" 'arg ${APPLAUNCHER_FOLDER}'
    print -rl -- "arg +set" "arg homedir" 'arg ${Q2_HOME}'
    print -rl -- "arg +set" "arg logfile" "arg 1" "arg +set" "arg logfile_flush" "arg 1" "arg +set" "arg logfile_name" "arg console"
    print -rl -- "arg +set" "arg vid_modelist" "arg desktop" "arg +set" "arg vid_fullscreen" "arg 1"
    print -rl -- "arg +set" "arg gl_swapinterval" "arg 0" "arg +set" "arg r_maxfps" "arg $Q2_FPS"
    # Quake Live's mouse and fov and the zoom bind (write_cfg), after the game's own configs
    print -rl -- "arg +exec" "arg quakeonmac.cfg"
  } >"$Q2_APP/Contents/Resources/launcher.conf"
  # Q2PRO looks for its menus' layout in the game's data and in its home folder: for a double click
  # of a checkout's bundle it is put into the home folder here (play does the same at each start;
  # for a bundle inside an app the backend does, with "home", before it opens the bundle)
  [[ "${Q2_BUNDLE:-checkout}" == checkout ]] || return 0
  mkdir -p "$Q2_HOME/baseq2"
  cp -f "$Q2_SRC/q2pro/src/client/ui/q2pro.menu" "$Q2_HOME/baseq2/q2pro.menu" 2>/dev/null || true
  write_cfg "$Q2_HOME"
}

install_q2pro() {
  local b="$Q2_BUILD/q2pro" lib f
  say "4/4 into $Q2_BIN"
  q2pro_running && die "Q2PRO runs from $Q2_BIN: scripts/q2.zsh stop first"
  lib=("$b"/game*.dylib(N))
  [[ -x "$b/q2pro" && $#lib == 1 ]] || die "the build has no q2pro or no game library: $LOGS/q2-build-q2pro.log"
  Q2_BIN="$Q2_APP/Contents/MacOS"
  mkdir -p "$Q2_BIN/baseq2"
  write_bundle
  cp -f "$b/q2pro" "$Q2_BIN/q2pro"
  cp -f "$Q2_BUILD/glmt/libglmt.dylib" "$Q2_BIN/libglmt.dylib"
  rm -f "$Q2_BIN/baseq2"/game*.dylib(N)
  cp -f "$lib[1]" "$Q2_BIN/baseq2/"
  cp -f "$Q2_SRC/q2pro/src/client/ui/q2pro.menu" "$Q2_APP/Contents/Resources/q2pro.menu"   # (not among the executables: the bundle would not sign)
  rm -f "$Q2_BIN/q2pro.menu"
  # Without their debug symbols: a Mach-O file's debug map names every source and object file by
  # its path on the Mac it was built on (strings does not show it; scripts/engine.zsh found it in
  # the engine's files). Then signed, ad hoc: arm64 code does not run unsigned.
  # The search paths the build left in them go too. meson gives q2pro one to the folder glmt was
  # built in and drops the @loader_path it is asked for, so until 2026-11-24 the game found glmt's
  # library in the build folder and not the copy beside it: a bundle moved anywhere else would
  # not have started. The one search path it gets here is @loader_path.
  local -a mine=("$Q2_BIN/libglmt.dylib" "$Q2_BIN/baseq2/${lib[1]:t}" "$Q2_BIN/q2pro")
  local r
  for f in $mine; do
    for r in ${(f)"$(otool -l "$f" | awk '$1 == "cmd" && $2 == "LC_RPATH" { getline; getline; print $2 }')"}; do
      install_name_tool -delete_rpath "$r" "$f" >/dev/null 2>&1 || die "$f keeps the search path $r"
    done
    [[ "$f" != "$Q2_BIN/q2pro" ]] || install_name_tool -add_rpath @loader_path "$f" >/dev/null 2>&1 || die "$f takes no search path"
    strip -S "$f" >/dev/null 2>&1 || die "$f does not strip"
    codesign --force --sign - "$f" >/dev/null 2>&1 || die "$f does not sign"
  done
  # (the first-start window is built elsewhere, app/games/firststart: signed here as part of this bundle)
  if [[ -f "$Q2_BIN/FirstStart" ]]; then
    codesign --force --sign - "$Q2_BIN/FirstStart" >/dev/null 2>&1 || die "$Q2_BIN/FirstStart does not sign"
    mine+=("$Q2_BIN/FirstStart")
  else
    say "no first-start window in this bundle (app/games/firststart/build.zsh builds it; Q2_FIRSTSTART names another build)"
  fi
  # (the engine's components, where the bundle carries the backend: as they were staged, the
  # Mach-O ones signed with the bundle's other programs; the backend signs them again when they
  # go into an engine)
  local -a comps=("$Q2_APP"/Contents/Resources/scripts/components/*(N.))
  if (( $#comps )); then
    for f in ${(M)comps:#*.(so|dylib)}; do
      codesign --force --sign - "$f" >/dev/null 2>&1 || die "$f does not sign"
    done
    mine+=($comps)
    say "the apps' backend is in this bundle, with the engine's components (serial $(<"$Q2_APP/Contents/Resources/scripts/components/SERIAL")): Get It from Steam works in it"
  elif [[ -f "$Q2_BIN/FirstStart" ]]; then
    say "no backend in this bundle: its window says that getting the game from Steam is not in this build$( [[ "${Q2_BUNDLE:-checkout}" == shared ]] && print -r -- " (no whole set of components in ${Q2_COMPONENTS:-$WORK/components}: scripts/engine.zsh build stages one)" || print -r -- " (a checkout's bundle: Q2_BUNDLE=shared has it)")"
  fi
  # what still names a folder of this Mac (a __FILE__ in an assertion would): said, so that it is
  # known before anything of the bundle ships
  local left
  left=$(cat $mine "$Q2_BIN/launch" | { LC_ALL=C grep -a -o -F -e "$HOME/" -e "$Q2_WORK/" -e "$ROOT/" || true; } | wc -l | tr -d ' ')
  (( left == 0 )) && say "the bundle's programs name no folder of this Mac" ||
    say "NOT FIT TO SHIP AS IT IS: the bundle's programs name a folder of this Mac $left times (LC_ALL=C grep -a -c -F '$HOME/' on each file in $Q2_BIN)"
  # The game must not load any OpenGL but glmt: say so now, not at the first black window.
  if otool -L "$Q2_BIN/q2pro" | grep -E 'OpenGL(ES)?\.framework|/libGL[^a-z]|/libEGL|/libGLES' >&2; then
    die "q2pro links an OpenGL library (above): it must have none but glmt"
  fi
  otool -L "$Q2_BIN/q2pro" | grep -q 'libglmt.dylib' || die "q2pro does not link libglmt.dylib"
  [[ "$(otool -l "$Q2_BIN/q2pro" | awk '$1 == "cmd" && $2 == "LC_RPATH" { getline; getline; print $2 }')" == "@loader_path" ]] ||
    die "q2pro would not look for glmt's library beside itself, and only there"
  # and nothing outside macOS itself but glmt
  if otool -L "$Q2_BIN/q2pro" | tail -n +2 | grep -v -E '^[[:space:]]+(/usr/lib/|/System/Library/|@rpath/libglmt\.dylib)' >&2; then
    die "q2pro links a library that is not macOS's own (above)"
  fi
  print -r -- "q2pro $Q2PRO_COMMIT, SDL2 $SDL2_VERSION, glmt $(git -C "$ROOT" rev-parse --short HEAD 2>/dev/null || print unknown), built $(date '+%F %T')" >"$Q2_APP/Contents/Resources/VERSION"
  # the bundle as a whole, after everything in it: its launcher and its Info.plist are sealed with it
  codesign --force --sign - "$Q2_APP" >"$LOGS/q2-codesign.log" 2>&1 || { cat "$LOGS/q2-codesign.log" >&2; die "$Q2_APP does not sign"; }
  codesign --verify --deep --strict "$Q2_APP" >>"$LOGS/q2-codesign.log" 2>&1 || { cat "$LOGS/q2-codesign.log" >&2; die "$Q2_APP's signature does not verify"; }
  rm -rf "$Q2_WORK/bin"   # (where the game was before it was a bundle)
  # Launch Services keeps what it read of a bundle when it first saw it (its executable, its keys,
  # whether it may be launched): tell it to read this build again.
  local lsregister=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  touch "$Q2_APP"
  [[ ! -x "$lsregister" ]] || "$lsregister" -f "$Q2_APP" >/dev/null 2>&1 || true
  say "built: $(cat "$Q2_APP/Contents/Resources/VERSION")"
}

build() {
  local tool
  mac_only
  [[ -f "$ROOT/glmt/host/applauncher.c" ]] || die "no glmt/host/applauncher.c"
  for tool in git cmake meson ninja make cc curl unzip codesign otool; do
    whence -p $tool >/dev/null || die "$tool is not on the PATH (cmake, meson and ninja are Homebrew's on this Mac)"
  done
  mkdir -p "$LOGS" "$Q2_WORK"
  build_glmt
  build_sdl2
  build_q2pro
  build_firststart
  install_q2pro
}

# --- start ----------------------------------------------------------------------------------------
# game_env: the game's environment, in the array E. It is a native process of its own, so these
# reach it and nothing else. (GLMT_PROGRAM is not needed: glmt knows the program as "q2pro".)
game_env() {
  # SDL_VIDEO_MAC_FULLSCREEN_SPACES=1 (SDL's default, said here because Game Mode hangs on it):
  # fullscreen is macOS's own full-screen Space, which is when macOS turns Game Mode on for a game
  E=("GLMT_LOG=${GLMT_LOG:-$LOGS/q2-glmt.log}" "GLMT_PRESENT=${GLMT_PRESENT:-async}" "SDL_VIDEO_MAC_FULLSCREEN_SPACES=1")
  local v
  for v in GLMT_BACKEND GLMT_STATS GLMT_DEBUG GLMT_TRACE GLMT_PROFILE GLMT_FLIP_TRACE GLMT_PRESENT_LEAD MTL_HUD_ENABLED \
           SDL_VIDEODRIVER SDL_AUDIODRIVER GLMT_SDL_OFFSCREEN; do
    [[ -z "${(P)v:-}" ]] || E+=("$v=${(P)v}")
  done
}

# base_args: where Q2PRO finds things. Its q2pro.menu (the menus' layout) is looked for in the game's
# data and in its home folder: it is put into the home folder, where nothing of the game's is changed.
# zoom_sens: the sensitivity while zoomed that turns as Quake Live does.
# Quake Live scales the mouse while zoomed by cg_zoomSensitivity * fov_y / fov_y0 (the Quake 1
# worker's reading of his cgamex86.dll, the function that descends from Quake III's CG_CalcFov;
# docs/games/q1.md has the addresses):
#   fov_y   the vertical angle of the zoom fov on a 4:3 picture: 2 * atan(480 * tan(zoomfov / 2) / 640)
#   fov_y0  the vertical angle of the unzoomed fov on the view's real shape:
#           2 * atan(height * tan(fov / 2) / width)
# So the factor depends on the screen's shape: 0.77162 at 16:9 for fov 110 and zoom fov 75, which
# is a sensitivity of 1.54324 for his 2.00. The shape is the display's (or Q2_WINDOW's); 16:9 where
# no display is known.
zoom_sens() {
  if [[ -n "$Q2_ZOOM_SENS" ]]; then print -r -- "$Q2_ZOOM_SENS"; return 0; fi
  zmodload zsh/mathfunc
  local shape=${Q2_WINDOW:-} w h
  [[ "$shape" == <->x<-> ]] || shape=$(native_resolution 2>/dev/null || true)
  [[ "$shape" == <->x<-> ]] || shape=16x9
  w=${shape%x*} h=${shape#*x}
  local -F rad=$(( 3.14159265358979323846 / 360.0 ))
  local -F fovy=$(( 2 * atan(480.0 * tan(Q2_ZOOM_FOV * rad) / 640.0) ))
  local -F fovy0=$(( 2 * atan(h * 1.0 * tan(Q2_FOV * rad) / w) ))
  printf '%.5f\n' $(( Q2_SENS * Q2_QL_ZOOMSENS * fovy / fovy0 ))
}

# write_cfg <home>: quakeonmac.cfg in that home's baseq2, which the launcher executes at every start
# after the game's own configs. Written anew each time: what the player wants to keep goes into
# autoexec.cfg or the game's own config.
write_cfg() {
  mkdir -p "$1/baseq2"
  {
    print -r -- "// written by scripts/q2.zsh at every build and start, and executed at every start: not to be edited"
    print -r -- "// the mouse as in Quake Live: sensitivity * m_yaw degrees a count, nothing else scaling it"
    print -r -- "set sensitivity $Q2_SENS"
    print -r -- "set m_yaw $Q2_YAW"
    print -r -- "set m_pitch $Q2_YAW"
    print -r -- "set m_accel 0"
    print -r -- "set m_filter 0"
    print -r -- "set m_autosens 0"
    print -r -- "set fov $Q2_FOV"
    print -r -- "// zoom on a held key: the server sets the view's fov from this, so it follows a frame later"
    print -r -- "// the zoomed sensitivity is Quake Live's zoomed turning for this screen's shape (scripts/q2.zsh, zoom_sens)"
    print -r -- "alias +qzoom \"set fov $Q2_ZOOM_FOV; set sensitivity $(zoom_sens)\""
    print -r -- "alias -qzoom \"set fov $Q2_FOV; set sensitivity $Q2_SENS\""
    local key
    for key in ${=Q2_ZOOM_KEY}; do print -r -- "bind $key +qzoom"; done
    # Quake II's own default.cfg (in pak0.pak; Q2PRO executes it at every start, before the saved
    # config) binds F2, F3, F4, F5 and F10 to menu commands of the 1997 client. Q2PRO has none of
    # them, so each press went to the server as a command it does not know, and the game's code
    # says an unknown command as chat ("Player: menu_savegame", seen 2026-11-27 on a public
    # server). They are made to exist here, as aliases to the menu Q2PRO has under that name, so
    # that the binds work as they are, in a new home and in one with a saved config, and nobody's
    # own binds are touched. (Taking the binds out of the saved config would not last: default.cfg
    # puts them back at the next start.) Q2PRO has no quit menu: F10 does nothing.
    print -r -- "// the 1997 client's menu commands that Quake II's default.cfg binds to F2 to F5 and F10"
    print -r -- 'alias menu_savegame "pushmenu savegame"'
    print -r -- 'alias menu_loadgame "pushmenu loadgame"'
    print -r -- 'alias menu_keys "pushmenu keys"'
    print -r -- 'alias menu_startserver "pushmenu startserver"'
    print -r -- 'alias menu_quit ""'
  } >"$1/baseq2/quakeonmac.cfg"
}

# prepare_home: what a start needs in Q2PRO's own folder, and nothing of the player's: the mouse
# and the zoom (quakeonmac.cfg, written anew: the zoom follows the display's shape) and the menus'
# layout. "q2.zsh home" is this alone, for the apps' backend before it opens the bundle.
prepare_home() {
  mkdir -p "$Q2_HOME/baseq2" "$LOGS"
  write_cfg "$Q2_HOME"
  local menu="$Q2_APP/Contents/Resources/q2pro.menu"
  [[ -f "$menu" ]] || menu="$Q2_BIN/q2pro.menu"
  [[ ! -f "$menu" ]] || cmp -s "$menu" "$Q2_HOME/baseq2/q2pro.menu" 2>/dev/null || cp -f "$menu" "$Q2_HOME/baseq2/q2pro.menu"
}

base_args() {
  prepare_home
  # Q2PRO writes its console to a file only when asked: without a terminal it says nothing on its
  # output. logs/console.log in its home folder, written line by line, new at each start.
  CONSOLE="$Q2_HOME/baseq2/logs/console.log"
  A=(+set basedir "$DATA" +set libdir "$Q2_BIN" +set homedir "$Q2_HOME" +set logfile 1 +set logfile_flush 1 +set logfile_name console)
}

# video_args: fullscreen in the display's own mode (the first entry of Q2PRO's mode list is
# "desktop": no change of display mode, and the picture has the display's own pixels), or a window.
# gl_swapinterval 0: no vsync. r_maxfps: the cap on drawn frames, apart from physics (cl_async 1,
# Q2PRO's default).
video_args() {
  if [[ "${Q2_WINDOW:-}" == <->x<-> ]]; then
    A+=(+set vid_fullscreen 0 +set vid_geometry "$Q2_WINDOW")
  else
    # (the list is said outright: mode 1 is then "desktop" whatever a config holds)
    A+=(+set vid_modelist desktop +set vid_fullscreen 1)
  fi
  A+=(+set gl_swapinterval 0 +set r_maxfps "$Q2_FPS")
}

# picture: what the game is started at, for the line that says so
picture() {
  if [[ "${Q2_WINDOW:-}" == <->x<-> ]]; then print -r -- "in a window of $Q2_WINDOW"
  else print -r -- "fullscreen at the display's own pixels ($(native_resolution))"; fi
}

rotate_logs() {
  local f
  mkdir -p "$LOGS"
  for f in q2pro.log q2-glmt.log; do   # (Q2PRO starts its console.log anew itself)
    [[ ! -s "$LOGS/$f" ]] || mv -f "$LOGS/$f" "$LOGS/$f.1"
    : >"$LOGS/$f"
  done
}

follow_logs() {
  local console="$Q2_HOME/baseq2/logs/console.log"
  say "following glmt's log, Q2PRO's console and its output (Ctrl-C ends this, not the game)"
  mkdir -p "${console:h}"
  touch "$LOGS/q2-glmt.log" "$LOGS/q2pro.log" "$console"
  exec tail -n +1 -F "$LOGS/q2-glmt.log" "$console" "$LOGS/q2pro.log"
}

# launch <args...>: the game, detached. The arguments are the start's own (the picture, the
# caller's); where the game's folders are goes over in the environment, as the apps' backend hands
# it over (Q2_DATA, Q2_HOME, QOM_LOGS: launcher.conf reads them), so a start from here and a start
# from an app are one path. BASE (base_args) has the same as arguments, for a bundle built before
# its launcher read the environment and for a build from before the bundle.
launch() {
  q2pro_running && die "Q2PRO runs already: scripts/q2.zsh stop"
  rotate_logs
  game_env
  local conf="$Q2_APP/Contents/Resources/launcher.conf"
  print -r -- "=== $(date '+%F %T') q2pro $*" >>"$LOGS/q2pro.log"
  # Through Launch Services, exactly as a double click goes: macOS's game policy daemon finds a
  # bundle's process as a game (Game Mode) when Launch Services starts the bundle's executable, and
  # keeps that across the launcher becoming q2pro (the Quake 1 worker's check of 2026-11-23, by the
  # daemon's own log). The bundle's game binary started by its path from a shell was not found. So
  # the environment goes over with --env (a process Launch Services starts has none of this shell's),
  # and the game's output is the launcher's to log (launcher.conf).
  if [[ -x "$Q2_BIN/launch" && -f "$conf" ]]; then
    local e o=()
    if grep -q -F 'arg ${Q2_HOME}' "$conf"; then
      E+=("Q2_DATA=$DATA" "Q2_HOME=$Q2_HOME" "QOM_LOGS=$LOGS")
    else
      set -- "${BASE[@]}" "$@"
    fi
    for e in "${E[@]}"; do o+=(--env "$e"); done
    ${Q2_TEST_OPEN:-open} -n -a "$Q2_APP" "${o[@]}" --args "$@" || die "macOS does not open $Q2_APP"
    return 0
  fi
  # (a build from before the bundle: the binary by its path)
  ( cd "$Q2_HOME" && env "${E[@]}" nohup "$Q2_BIN/q2pro" "${BASE[@]}" "$@" </dev/null >>"$LOGS/q2pro.log" 2>&1 & )
}

# offscreen <seconds> <args...>: Q2PRO without a window, waited for, its output in q2pro.log.
# SDL's dummy drivers make no window and no sound; glmt's host then gives glmt a surface without a
# layer (GLMT_SDL_OFFSCREEN), and glmt's Metal backend draws into a texture of its own.
offscreen() {
  local limit=$1 size=${Q2_SHOT_SIZE:-1280x720} pid waited=0; shift
  q2pro_running && die "Q2PRO runs already: scripts/q2.zsh stop"
  no_game
  rotate_logs
  export SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy GLMT_SDL_OFFSCREEN=1
  export GLMT_PRESENT="${GLMT_PRESENT:-tear}" GLMT_DEBUG="${GLMT_DEBUG:-1}" GLMT_STATS="${GLMT_STATS:-200}"
  game_env
  ( cd "$Q2_HOME" && exec env "${E[@]}" "$Q2_BIN/q2pro" "${A[@]}" +set vid_fullscreen 0 +set vid_geometry "$size" \
      +set gl_swapinterval 0 "$@" </dev/null >>"$LOGS/q2pro.log" 2>&1 ) &
  pid=$!
  while kill -0 $pid 2>/dev/null; do
    (( waited++ < limit * 2 )) || { kill -9 $pid 2>/dev/null; die "Q2PRO did not end within $limit s and was ended: $LOGS/q2pro.log, $LOGS/q2-glmt.log"; }
    sleep 0.5
  done
  wait $pid || die "Q2PRO ended with an error: $CONSOLE, $LOGS/q2pro.log"
}

# --- the original quake2.exe, under Wine ------------------------------------------------------------
# id's quake2.exe (3.20) from Steam's Quake II, started directly in the scripts' bottle on the
# scripts' engine: it names no steam_api, and Steam's own Play button starts the remaster. Its
# OpenGL is glmt through the engine's patched Mac driver (WINE_GLMT_EXE), with this branch's
# library named by WINE_GLMT_LIB: the engine's own libglmt.dylib is Quake Live's and stays.
# That variable reaches only what this command starts, not a Steam that already runs.
ORIG_EXE=quake2.exe
ORIG_GLMT="$Q2_BUILD/glmt-any/libglmt.dylib"

orig_need() {
  mac_only; need_engine; need_bottle; need_glmt
  [[ -f "$Q2_STEAM_DIR/$ORIG_EXE" ]] || die "no $Q2_STEAM_DIR/$ORIG_EXE: install Quake II in the bottle's Steam (scripts/ql.zsh steam)"
  [[ -f "$ORIG_GLMT" ]] || die "no $ORIG_GLMT: scripts/q2.zsh build"
  grep -q -a 'WINE_GLMT_LIB' "$UNIX_DIR/winemac.so" || die "the engine's Mac driver does not know WINE_GLMT_LIB: it is older than patches/wine/0001 as it is now (scripts/ql.zsh build)"
  [[ -z "$(ps -axww -o command= 2>/dev/null | grep -i -E '^[a-z]:\\.*\\quake2\.exe( |$)' || true)" ]] || die "quake2.exe runs already: scripts/q2.zsh orig-stop"
}

# orig_env: the environment of quake2.exe alone, in the array E (not scripts/common.zsh's ql_env:
# that one writes the compatdb rules every Wine process of the bottle reads).
#   Q2_ORIG_BATCH=1   the 32-bit side hands OpenGL calls over in batches (patch 0004). Off by
#                     default: the batch table has only ever seen Quake Live's calls
orig_env() {
  local v
  mkdir -p "$Q2_WORK" "$LOGS"
  { [[ "${FPS_HUD:-off}" != on ]] || print -r -- "exe=$ORIG_EXE;metal_hud=true"; } >"$Q2_WORK/compatdb.rules"
  E=(
    "WINEPREFIX=$BOTTLE" "WINEDEBUG=${WINEDEBUG:--all}" "WINEDLLOVERRIDES=winemenubuilder.exe=d" "WINEMSYNC=1"
    "WINE_GLMT_EXE=$ORIG_EXE" "WINE_GLMT_LIB=$ORIG_GLMT" "WINE_COMPATDB_FILE=$Q2_WORK/compatdb.rules"
    "GLMT_LOG=${GLMT_LOG:-$LOGS/q2-orig-glmt.log}" "GLMT_PRESENT=${GLMT_PRESENT:-async}"
  )
  for v in GLMT_BACKEND GLMT_STATS GLMT_DEBUG GLMT_TRACE GLMT_PROFILE GLMT_FLIP_TRACE; do
    [[ -z "${(P)v:-}" ]] || E+=("$v=${(P)v}")
  done
  [[ "${Q2_ORIG_BATCH:-0}" != 1 ]] || E+=("WINE_GLMT_BATCH=1")
}

# orig_args: what the original has to be told at every start (docs/games/q2.md has the source lines).
#   vid_ref gl, gl_driver opengl32   its default renderer is the software one, and a ref_gl that
#                                    fails falls back to it without a word
#   gl_swapinterval 0                its default is vsync on
#   gl_mode, vid_fullscreen          its modes are a fixed table that ends at 1600x1200 (mode 9), all
#                                    4:3; there is no other size in this exe. A window by default:
#                                    fullscreen asks Windows for a 1600x1200 display mode
#                                    (Q2_ORIG_FULLSCREEN=1 tries it)
#   cl_maxfps                        its one cap for drawing, physics and packets (Q2_ORIG_FPS, 125)
orig_args() {
  A=(+set vid_ref gl +set gl_driver opengl32 +set gl_swapinterval 0
     +set gl_mode "${Q2_ORIG_MODE:-9}" +set vid_fullscreen "${Q2_ORIG_FULLSCREEN:-0}"
     +set cl_maxfps "${Q2_ORIG_FPS:-125}")
}

orig_launch() {
  local f
  for f in q2-orig-wine.log q2-orig-glmt.log; do
    [[ ! -s "$LOGS/$f" ]] || mv -f "$LOGS/$f" "$LOGS/$f.1"
    : >"$LOGS/$f"
  done
  orig_env
  print -r -- "=== $(date '+%F %T') $ORIG_EXE $*" >>"$LOGS/q2-orig-wine.log"
  # from the game's own folder: it finds baseq2 from the working directory
  ( cd "$Q2_STEAM_DIR" && env "${UNSET[@]}" "${E[@]}" nohup "$ENGINE/bin/wine" "$ORIG_EXE" "$@" </dev/null >>"$LOGS/q2-orig-wine.log" 2>&1 & )
}

orig_report() {
  local d="$Q2_STEAM_DIR"
  [[ -f "$d/$ORIG_EXE" ]] || die "no $d/$ORIG_EXE"
  file "$d/$ORIG_EXE" "$d/ref_gl.dll"
  print -r -- "--- DLLs the exe names (no steam_api: it starts without Steam):"
  strings -a "$d/$ORIG_EXE" | grep -i -E '^[a-z0-9_]+\.dll$' | sort -u | tr '\n' ' '; print
  print -r -- "--- its video modes (a fixed table):"
  strings -a "$d/$ORIG_EXE" | grep -E '^Mode [0-9]+:' | sort -t' ' -k2 -n | tr '\n' ';'; print
  print -r -- "--- ref_gl.dll: OpenGL names it binds by name: $(strings -a "$d/ref_gl.dll" | grep -c -E '^gl[A-Z][A-Za-z0-9]+$'), and beyond OpenGL 1.1:"
  strings -a "$d/ref_gl.dll" | grep -E '^w?gl[A-Z][A-Za-z0-9]+(EXT|ARB|SGIS|SGI)$' | sort -u | tr '\n' ' '; print
  print -r -- "--- extensions it tests for:"
  strings -a "$d/ref_gl.dll" | grep -E '^W?GL_(EXT|ARB|SGIS|SGI)_[A-Za-z0-9_]+$' | sort -u | tr '\n' ' '; print
}

case "${1:-}" in
  orig-play)
    orig_need; shift
    export GLMT_STATS="${GLMT_STATS:-1000}"
    orig_args
    orig_launch "${A[@]}" "$@"
    say "the original quake2.exe is starting under Wine (mode ${Q2_ORIG_MODE:-9}, $([[ "${Q2_ORIG_FULLSCREEN:-0}" == 1 ]] && print fullscreen || print a window), capped at ${Q2_ORIG_FPS:-125})"
    say "its logs: $LOGS/q2-orig-glmt.log (a \"context ... created\" line there is the proof that OpenGL ran and not the software renderer), $LOGS/q2-orig-wine.log" ;;
  orig-debug)
    orig_need; shift
    export GLMT_DEBUG=1 GLMT_STATS="${GLMT_STATS:-250}" FPS_HUD="${FPS_HUD:-on}"
    export GLMT_TRACE="${GLMT_TRACE:-30 400 1500}"
    export WINEDEBUG="${WINEDEBUG:-err+all,fixme-all,$ORIG_EXE:warn+opengl,$ORIG_EXE:fixme+opengl,$ORIG_EXE:fixme+wgl}"
    orig_args
    orig_launch "${A[@]}" "$@"
    say "the original quake2.exe is starting under Wine in debug (three traced frames, statistics every 250 frames, Metal's HUD)"
    say "its logs, to read when the game has quit: $LOGS/q2-orig-glmt.log, $LOGS/q2-orig-wine.log" ;;
  orig-stop)
    pids=($(ps -axww -o pid=,command= 2>/dev/null | awk '{ pid = $1; $1 = ""; sub(/^ +/, ""); if (tolower($0) ~ /^[a-z]:\\.*\\quake2\.exe( |$)/) print pid }' || true))
    (( $#pids )) && { kill $pids 2>/dev/null || true; say "quake2.exe is asked to end (the bottle's other programs stay)"; } || say "quake2.exe does not run" ;;
  orig-exe)
    orig_report ;;
  orig-env)
    # what orig-play would start, and nothing started
    orig_need
    orig_args; orig_env
    print -r -- "cd $Q2_STEAM_DIR"
    print -rl -- "${E[@]}"
    print -r -- "$ENGINE/bin/wine $ORIG_EXE ${A[*]}" ;;
  build)
    build ;;
  demo)
    # (the demo's data fetched, and nothing chosen: "use free" does both)
    fetch_demo ;;
  source)
    data_status ;;
  bundle-conf)
    # (for the tests: the bundle's Info.plist, launcher and launcher.conf alone, without the game.
    # A window or components go in only where they are named: what an earlier build left in this
    # tree is never taken by itself, as "build" takes it right after building it)
    Q2_FIRSTSTART="${Q2_FIRSTSTART:-0}" Q2_COMPONENTS="${Q2_COMPONENTS:-0}"
    write_bundle ;;
  home)
    prepare_home ;;
  use)
    use_source "${2:-}" "${3:-}" ;;
  check)
    [[ "${2:-}" == folder ]] || die "usage: q2.zsh check folder <dir>"
    check_folder "${3:-}" ;;
  play)
    mac_only; need_built; need_data; shift
    export GLMT_STATS="${GLMT_STATS:-1000}"
    base_args; BASE=("${A[@]}"); A=(); video_args
    launch "${A[@]}" "$@"
    say "Q2PRO is starting on $(data_kind "$DATA"), $(picture), drawing capped at $Q2_FPS fps (logs: scripts/q2.zsh logs; glmt's is $LOGS/q2-glmt.log, the game's console $CONSOLE)" ;;
  debug)
    mac_only; need_built; need_data; shift
    export GLMT_DEBUG=1 GLMT_STATS="${GLMT_STATS:-250}" MTL_HUD_ENABLED="${MTL_HUD_ENABLED:-1}"
    base_args; BASE=("${A[@]}"); A=(); video_args
    launch "${A[@]}" +set developer 1 "$@"
    say "Q2PRO is starting in debug on $(data_kind "$DATA"), $(picture), drawing capped at $Q2_FPS fps"
    # (the logs are not followed here: a terminal that draws every log line behind the game is one
    # of the things Quake Live's debug sessions were disturbed by)
    say "its logs, to read when the game has quit, or with scripts/q2.zsh logs in another window:"
    say "  $LOGS/q2-glmt.log"
    say "  $CONSOLE" ;;
  shot)
    mac_only; need_built; need_data
    map=${2:-demo1}
    Q2_HOME="$Q2_OFFSCREEN_HOME"
    base_args
    before=("$Q2_HOME"/baseq2/screenshots/*.png(N))
    # 200 frames from the start: textures are made at their first draw, and the view settles
    offscreen 120 +map "$map" +wait 200 +screenshotpng +wait 2 +quit
    after=("$Q2_HOME"/baseq2/screenshots/*.png(N))
    new=(${after:|before})
    (( $#new )) || die "Q2PRO saved no screenshot: $CONSOLE, $LOGS/q2-glmt.log"
    say "the picture of $map: $new[-1]"
    grep -E 'fps, per frame' "$LOGS/q2-glmt.log" | tail -1 || true ;;
  timedemo)
    mac_only; need_built; need_data
    name=${2:-q2demo1}
    Q2_HOME="$Q2_OFFSCREEN_HOME"
    base_args
    offscreen 300 +set timedemo 1 +set nextserver quit +demo "$name"
    # Q2PRO's count is of frames handed to glmt: off-screen nothing waits for the GPU or a display,
    # so this is what the game and glmt's front end cost, not what a screen would show.
    result=$(grep -E '[0-9]+ frames, .* fps' "$CONSOLE" | tail -1 | sed 's/^\[[^]]*\] //' || true)
    [[ -n "$result" ]] || die "no timedemo result: $CONSOLE"
    say "$name at ${Q2_SHOT_SIZE:-1280x720}, off-screen: $result (frames handed to glmt, not frames shown)"
    grep -E 'fps, per frame' "$LOGS/q2-glmt.log" | tail -1 || true ;;
  logs)
    follow_logs ;;
  stop)
    pids=($(ps -axww -o pid=,command= 2>/dev/null | awk -v b="$Q2_BIN/q2pro" '{ pid = $1; $1 = ""; sub(/^ +/, ""); if (index($0, b) == 1) print pid }' || true))
    (( $#pids )) && { kill $pids 2>/dev/null || true; say "Q2PRO is asked to end"; } || say "Q2PRO does not run" ;;
  status)
    built && say "Q2PRO: $(cat "$Q2_APP/Contents/Resources/VERSION" 2>/dev/null || print built)" || say "Q2PRO: not built (scripts/q2.zsh build)"
    d=$(data_dir)
    [[ -n "$d" ]] && say "data: $d, $(data_kind "$d")$( [[ -n "$(conf_get source)" ]] && print -r -- ", chosen: $(conf_get source)" || print -r -- " (nothing chosen: the first there is)")" || say "data: none (scripts/q2.zsh source; use steam | use folder <dir> | use free)"
    [[ -f "$Q2_STEAM_DIR/quake2.exe" ]] && say "the original quake2.exe: $Q2_STEAM_DIR/quake2.exe (scripts/q2.zsh orig-play starts it under Wine)" || say "the original quake2.exe: Steam's Quake II is not installed in the bottle"
    say "Q2PRO's folder: $Q2_HOME"
    q2pro_running && say "Q2PRO: running" || say "Q2PRO: not running" ;;
  *) die "usage: q2.zsh build | demo | play [args] | debug [args] | shot [map] | timedemo [name] | source | use steam|free|folder <dir>|none | check folder <dir> | home | logs | stop | status | orig-play [args] | orig-debug [args] | orig-stop | orig-exe | orig-env" ;;
esac
