#!/bin/zsh
# Quake (1996) as nQuake on this Mac: ezQuake built natively for arm64, its OpenGL through glmt.
# No Wine, no FEX: the program is a Mac program, and glmt's SDL2 host (glmt/host) gives it Metal.
# docs/games/q1.md has what this is made of and what has run.
#
#   scripts/q1.zsh setup     build and data, each step skipped when it is done. Run it again after
#                            a failure. Starts nothing.
#   scripts/q1.zsh build     the compiling half: glmt (its tests, the library, the shader check, the
#                            pixel checks), SDL2, ezQuake's libraries (its vcpkg), ezQuake with
#                            patches/ezquake, and the app in the work folder. Minutes the first time.
#                            Not beside a running game, and one build at a time on this Mac.
#   scripts/q1.zsh bundle /abs/folder/Name.app
#                            the app from the build that is there, into a bundle that is named:
#                            for an app that carries the game inside itself, or another form
#                            (Q1_BUNDLE, Q1_FIRSTSTART, Q1_COMPONENTS below). Seconds; compiles
#                            only the launcher. Not beside a running game.
#   scripts/q1.zsh data      nQuake's files into the game folder: id's shareware pak0.pak, the maps
#                            made from id's GPL sources, nQuake's maps, textures and configs.
#                            148 MB in 524 files, fetched with curl one by one and each checked
#                            against scripts/q1-nquake.list; the game folder is made only when
#                            every one is right. What a cut-off fetch left is kept and not asked
#                            for again.
#   scripts/q1.zsh nquake-list <folder>
#                            the list for a folder that holds gpl/, non-gpl/ and qsw106/, on stdout
#   scripts/q1.zsh mouse     Quake Live's mouse and view into the game folder (sensitivity, m_yaw,
#                            m_pitch, raw input, fov, the zoom): a config the game executes last at
#                            every start. data does it for a new folder; this is for one that is
#                            there. QL_SENSITIVITY, QL_FOV, QL_ZOOMFOV ... change the numbers.
#   scripts/q1.zsh pak1 [path/to/pak1.pak]
#                            the registered game's data, for an owner: from the path, or from
#                            Steam's Quake (app 2310) in the scripts' bottle when it is installed
#                            there. nQuake's GPL maps are put aside, as its installers do.
#   scripts/q1.zsh source    where the game's data comes from, as key=value lines for the first-start
#                            window: Steam's Quake, a folder with pak1.pak, or the shareware
#   scripts/q1.zsh use steam | use folder <dir> | use free | use none
#                            chooses one of them and puts its files in place ("where the game's
#                            data comes from" below has the keys and the steps)
#   scripts/q1.zsh check folder <dir>
#                            whether that folder has the whole game's pak1.pak: the folder,
#                            folder_state and folder_message lines of source, for a folder that
#                            is only being looked at. Writes nothing and chooses nothing.
#   scripts/q1.zsh play [ezQuake's arguments]
#                            the game. The same as a double click on the app in the work folder.
#   scripts/q1.zsh debug [null]
#                            play with glmt's debug lines (OpenGL errors with their entry point,
#                            contexts, textures), a statistics line every 250 frames and four
#                            traced frames, the logs followed in this terminal (Ctrl-C ends the
#                            following, not the game). null: glmt's backend that draws nothing.
#   scripts/q1.zsh check     a map for a few seconds on the Metal backend without a window, and a
#                            screenshot of it as a PNG in the logs folder. Not beside a running game.
#                            (Q1_CHECK_BIN=/path/to/ezquake GLMT_BACKEND=null runs it anywhere: that
#                            is how the calls glmt lacks were found on Linux.)
#                            Q1_CHECK_ARGS="+set cl_drawgun 0" adds to ezQuake's arguments.
#                            Q1_CHECK_AT_SPAWN="+forward" is a console command run when the player
#                            is in the map, 300 frames before the screenshot.
#                            Q1_DEMO=4on4_fs_vs_la_e1m2.mvd plays one of nQuake's recorded matches
#                            in place of a map; the screenshot is taken 800 frames into the match.
#                            Q1_CONNECT=host:port joins that server as a spectator in place of a
#                            map (with Q1_CHECK_ARGS=-condebug ezQuake's console goes to
#                            qw/qconsole.log in the game folder).
#   scripts/q1.zsh bundle-conf [window]
#                            the launcher.conf a build writes into the app, on stdout; window: as
#                            for a bundle that has the first-start window
#   scripts/q1.zsh bundle-window <bundle>
#                            the first-start window's files into a bundle, as build does it
#   scripts/q1.zsh logs     follow the logs
#   scripts/q1.zsh stop      end the game
#   scripts/q1.zsh status    what is built, what data is there, what runs
#
# Settings, from the environment:
#   Q1_DIR=/path             everything of this game (default: work/q1): sources, builds, the app,
#                            and the player's side: the game folder, home (where ezQuake's own
#                            .ezquake folder is), the choice of a source, the imported pak1.pak
#   QOM_GAME_DIR=/path       the player's side alone, somewhere else: what the platform's backend
#                            (scripts/qom.zsh) hands a native game, games/quake in the shared
#                            folder. It wins over Q1_DIR for those folders; the sources, the
#                            builds and the app stay where Q1_DIR says.
#   QOM_LOGS=/path           the logs' folder, from the same backend (default: the work folder's)
#   QOM_SHARED=1, QOM_ROOT=/path   the shared folder's layout, or a sandbox's
#                            (scripts/platform.zsh): the player's side is then games/quake there
#   Q1_NQUAKE_URL=/folder    where data fetches nQuake's files from (default: nQuake's repository at
#   Q1_NQUAKE_LIST=/file     the pinned commit) and the list of them with their checksums (default:
#                            scripts/q1-nquake.list). For tests: a folder or a file:// URL, and a
#                            list made for it by scripts/q1.zsh nquake-list <folder>.
#   Q1_FIRSTSTART=/abs/dir   for build: a built first-start window to take (FirstStart,
#                            Resources/Fonts, Resources/Art); 0: a bundle without the window.
#                            Default: app/games/firststart is built by its own script where this
#                            tree has it, and the bundle gets the window
#   Q1_COMPONENTS=/abs/dir   for build with Q1_BUNDLE=shared: a staged set of the engine's components
#                            (default: <work>/components, scripts/engine.zsh build). With a whole
#                            set the bundle carries the shared backend and the set
#   Q1_BUNDLE_ID=an.id       the bundle's identifier and name, for a bundle that is only a test's
#   Q1_BUNDLE_NAME=Name      (default: cz.jandrly.quakeonmac.ezquake, ezQuake). An opened app
#                            writes under its identifier: a test's bundle must not have the one
#                            of the bundle that is played
#   Q1_BUNDLE=pack           the bundle the pack carries: as shared, without the window and the
#                            backend, and with the identifier cz.jandrly.quakeonmac.ezquake.pack
#   Q1_BUNDLE=shared         build and bundle-conf write an app that is at home on any Mac: without
#                            a word from its caller its folders are the shared ones, and no path
#                            of this machine is in it
#   Q1_WINDOW=1600x900       a window of that size in points (default: fullscreen at the display's
#                            own pixels, 3840x2160 on a 4K display, in a Space of its own).
#                            Only before ezQuake has saved a config: a saved config wins over
#                            the command line's +set.
#   Q1_SPACE=0               fullscreen without a Space of its own (SDL's borderless window)
#   Q1_MAP=dm6               start in that map (a local game: nQuake has bots, its console says
#                            how). Without it and without arguments the game opens its main menu.
#   GLMT_PRESENT=tear        how frames reach the display (default here: async, a presenter thread
#                            of glmt's, as Quake Live is played; glmt's README has the others)
#   GLMT_BACKEND=null  GLMT_STATS=500  GLMT_DEBUG=1  GLMT_TRACE="30 400"
#                            what debug sets, one by one, for play
set -euo pipefail
# the folders (the work folder, the shared one or a sandbox), Steam's place and the games' list
source "${0:A:h}/platform.zsh"
here="${0:A:h}"
say() { print -r -- "[q1] $*"; }
die() { print -r -- "[q1] $*" >&2; exit 1; }
# sha256 of files, as lines "checksum  path": the system's own program (macOS has /sbin/sha256sum,
# Linux sha256sum). macOS's shasum is a Perl script, and nothing an app runs on a player's Mac
# may need Perl or Python: Apple has called those runtimes deprecated for years. shasum is the
# fallback for a system without the other.
if command -v sha256sum >/dev/null 2>&1; then SHA256=(sha256sum)
else SHA256=(shasum -a 256)
fi
sha256_of() { $SHA256 "$1" 2>/dev/null | cut -d' ' -f1; }   # (common.zsh's, with that program)

# Q1_BUNDLE=pack: the bundle the pack carries inside itself. It is shared, never has the window
# or a backend whatever else is named (the pack chooses the source in its own panel and has the
# backend), and has an identifier of its own, in real builds too: a player with the pack and the
# app that stands alone would otherwise have two bundles under one identifier, and Launch
# Services could start the wrong one. It is always opened by its path.
Q1_PACK=
if [[ "${Q1_BUNDLE:-}" == pack ]]; then Q1_BUNDLE=shared Q1_FIRSTSTART=0 Q1_PACK=.pack; fi

# Two sides. The developer's: sources, builds and the app. The player's ($Q1): the game folder,
# ezQuake's home, the choice of a source and the imported pak1.pak. In a checkout they are one
# folder, work/q1; an app's backend names the player's side alone (QOM_GAME_DIR).
Q1_DEV="${Q1_DIR:-$WORK/q1}"
if [[ -n "${QOM_GAME_DIR:-}" ]]; then Q1="$QOM_GAME_DIR"
elif [[ -n "${Q1_DIR:-}" ]]; then Q1="$Q1_DIR"
elif [[ -n "${QOM_ROOT:-}" || "${QOM_SHARED:-0}" == 1 ]]; then Q1="$(game_dir quake)"
else Q1="$WORK/q1"
fi
[[ "$Q1" == /* ]] || die "the game's folder must be an absolute path: $Q1"
LOGS="${QOM_LOGS:-$LOGS}"
Q1_SRC="$Q1_DEV/src"
Q1_GLMT="$Q1_DEV/glmt"       # glmt built for this game: libglmt.dylib, glmt_gl_names.h
Q1_SDL="$Q1_DEV/sdl2"        # SDL2, static, without OpenGL
Q1_EZ="$Q1_SRC/ezquake"      # ezQuake's source at the pinned commit, with patches/ezquake
Q1_EZ_BUILD="$Q1_DEV/build"
APP="${Q1_APP:-$Q1_DEV/ezQuake.app}"   # (Q1_APP: the bundle this script runs from, when it is inside one)
APP="${APP:A}"
NQ="$Q1/nquake"              # the game folder (ezQuake's -basedir): id1, qw, ezquake
NQ_DIST="$DOWNLOADS/nquake-files"   # nQuake's files as they were fetched: a download, kept
Q1_LOG="$LOGS/q1.log"
Q1_GLMT_LOG="$LOGS/q1-glmt.log"

# (in the stamps of SDL2's and ezQuake's builds: a build from before the flags that keep this
# machine's paths out of the programs is made again)
NO_BUILD_PATHS=file-prefix-map-1

# The pins. ezQuake 3.6.6 is the release nQuake's own packages carry (its macOS package's
# Info.plist says 3.6.6, and ezquake.pk3 in its GPL package goes with that release).
EZQUAKE_REPO=https://github.com/QW-Group/ezquake-source
EZQUAKE_VERSION=3.6.6
EZQUAKE_COMMIT=baab4dfd7c586a982d80f3caed153b3f93e8db28
# its two submodules, as that commit names them: the protocol headers and vcpkg
EZQUAKE_QWPROT=dd5165c1b702efeaee391b94f491cd1220018691
EZQUAKE_VCPKG=de99811b2bb81797dd77729cb97b7ccf9cdc6284
SDL2_VERSION=2.32.10
SDL2_URL=https://github.com/libsdl-org/SDL/releases/download/release-$SDL2_VERSION/SDL2-$SDL2_VERSION.tar.gz
SDL2_SHA256=5f5993c530f084535c65a6879e9b26ad441169b3e25d789d83287040a9ca5165
# nQuake's distribution files: the repository its installers' packages are made from, at a commit.
# gpl/ (ezQuake's files, the GPL maps, KTX), non-gpl/ (maps, textures, configs), qsw106/ (id's
# shareware release of Quake 1.06, whose licence lets it be passed on free and whole).
NQUAKE_REPO=https://github.com/nQuake/distfiles
NQUAKE_COMMIT=dfb2ac9299f72cbe399bf637dc3f7adc24295edb
# Where the files are fetched from, one by one, and the list of them with their checksums. A test
# names a folder (or a file:// URL) that holds gpl/, non-gpl/ and qsw106/ and a list made for it
# (scripts/q1.zsh nquake-list <folder>).
NQUAKE_URL="${Q1_NQUAKE_URL:-https://raw.githubusercontent.com/nQuake/distfiles/$NQUAKE_COMMIT}"
NQUAKE_LIST="${Q1_NQUAKE_LIST:-$here/q1-nquake.list}"
PAK0_SHA256=35a9c55e5e5a284a159ad2a62e0e8def23d829561fe2f54eb402dbc0a9a946af
# The registered pak1.pak of Quake 1.06 has this size. (From memory, not checked against a file:
# a pak1.pak of another size is taken with a warning.)
PAK1_SIZE=34257856
STEAM_QUAKE_DIR="$(steam_copy_dir quake)"   # (scripts/platform.zsh: Steam's copy in the one bottle)

# The mouse and the view: Quake Live's, the base for every Quake on this Mac (the rule since
# 2026-11-23: Quake Live's sensitivity matched in all games, normal and zoomed). The Quake Live
# config: sensitivity 2, m_yaw and m_pitch 0.022, no acceleration, no filter, raw input, cg_fov 110,
# cg_zoomfov 75, cg_zoomSensitivity 1. 0.044 degrees per count unzoomed.
QL_SENSITIVITY="${QL_SENSITIVITY:-2}"
QL_M_YAW="${QL_M_YAW:-0.022}"
QL_M_PITCH="${QL_M_PITCH:-0.022}"
QL_FOV="${QL_FOV:-110}"
QL_ZOOMFOV="${QL_ZOOMFOV:-75}"
QL_ZOOMSENSITIVITY="${QL_ZOOMSENSITIVITY:-1}"
# the keys that zoom while held: his Quake Live config has +zoom on these four (read 2026-11-24).
# Q1_ZOOM_KEYS= binds none.
Q1_ZOOM_KEYS="${Q1_ZOOM_KEYS-MOUSE2 MOUSE3 MOUSE4 MOUSE5}"

# ---- what runs ----

# a game is running on this Mac: Quake Live, one of the other workers' games, or this one
game_processes() {
  ps -axww -o pid=,command= 2>/dev/null |
    grep -i -E '[\\/](quakelive_steam|quake4|quake2|q2pro|ezquake)(\.exe)?( |$)|ezQuake\.app/Contents/MacOS/ezQuake' |
    grep -v -E 'grep|q1\.zsh' || true
}
q1_pids() { pgrep -f "$APP/Contents/MacOS/ezQuake" 2>/dev/null || true; }
q1_running() { [[ -n "$(q1_pids)" ]]; }
need_idle() {
  local games="$(game_processes)"
  [[ -z "$games" ]] || die "a game runs on this Mac, and $1 would take frames from it. Later. It is:
$games"
}

# One build at a time on this Mac: the workers of the other games compile here too.
LOCK=/tmp/quake-on-mac.build.lock
have_lock=0
take_lock() {
  mkdir "$LOCK" 2>/dev/null || die "another build runs on this Mac ($LOCK exists). If none does, rmdir it"
  have_lock=1
  trap 'drop_lock' EXIT INT TERM
}
drop_lock() { (( have_lock )) && rmdir "$LOCK" 2>/dev/null; have_lock=0; return 0; }
# before each stage of a build: a game that has started ends the build, which is resumed later
stage() {
  need_idle "the build"
  say "$*"
}

# ---- build ----

build_glmt() {
  local stamp="$Q1_GLMT/.q1-stamp" now
  # (plain files only: tests/ has a folder since Quake 4's programs, and cat fails on a folder, which
  # under pipefail ended the build here without a word)
  now="$(cd "$ROOT/glmt" && cat Makefile src/*(.) host/*(.) tools/*(.) tests/*(.) tests/programs/*(.N) include/*(.) 2>/dev/null | $SHA256 | cut -d' ' -f1)"
  if [[ -f "$Q1_GLMT/libglmt.dylib" && "$(cat "$stamp" 2>/dev/null)" == "$now" ]]; then
    say "  glmt is built"
    return 0
  fi
  rm -rf "$Q1_GLMT"
  mkdir -p "$Q1_GLMT" "$LOGS"
  # A build folder of this game's: glmt/build and work/stage are Quake Live's. The tests run every
  # game on the library for all programs; what ezQuake links is glmt built for ezQuake alone
  # (GAME: src/internal.h), with the shader check and the pixel checks run on that build.
  # (glmt's GLMT_SHOT test writes into glmt/build whatever BUILD is: the folder has to be there in
  # a fresh clone; found by the Quake II worker, 2026-11-24)
  mkdir -p "$ROOT/glmt/build"
  if ! { make -C "$ROOT/glmt" BUILD="$Q1_GLMT/tests" test &&
         make -C "$ROOT/glmt" BUILD="$Q1_GLMT" GAME=EZQUAKE FEATURES=0x30u all shadercheck smoke; } >"$LOGS/q1-build-glmt.log" 2>&1; then
    tail -30 "$LOGS/q1-build-glmt.log" >&2
    die "glmt does not build or its checks fail: $LOGS/q1-build-glmt.log"
  fi
  grep -E 'checks, [0-9]+ failures' "$LOGS/q1-build-glmt.log" | sed 's/^/[q1]   /'
  print -r -- "$now" >"$stamp"
}

build_sdl() {
  local tarball="$DOWNLOADS/SDL2-$SDL2_VERSION.tar.gz" src="$Q1_SRC/SDL2-$SDL2_VERSION"
  if [[ "$(cat "$Q1_SDL/.q1-stamp" 2>/dev/null)" == "$SDL2_SHA256 $NO_BUILD_PATHS" ]]; then
    say "  SDL2 $SDL2_VERSION is built"
    return 0
  fi
  mkdir -p "$DOWNLOADS" "$Q1_SRC" "$LOGS"
  [[ "$(sha256_of "$tarball")" == "$SDL2_SHA256" ]] || curl -fL --retry 3 -o "$tarball" "$SDL2_URL"
  [[ "$(sha256_of "$tarball")" == "$SDL2_SHA256" ]] || die "$tarball is not SDL2 $SDL2_VERSION as pinned (sha256 $(sha256_of "$tarball"))"
  rm -rf "$src" "$Q1_SDL"
  tar -xzf "$tarball" -C "$Q1_SRC"
  # Static, and without OpenGL: SDL's own OpenGL code would bring Apple's OpenGL into the program.
  # (-ffile-prefix-map: SDL's assertions carry __FILE__, the source's full path on this machine)
  {
    cmake -S "$src" -B "$src/build" -G Ninja -DCMAKE_BUILD_TYPE=Release -DCMAKE_INSTALL_PREFIX="$Q1_SDL" \
      -DCMAKE_C_FLAGS="-ffile-prefix-map=$src/=" -DCMAKE_OBJC_FLAGS="-ffile-prefix-map=$src/=" \
      -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 \
      -DSDL_SHARED=OFF -DSDL_STATIC=ON -DSDL_TEST=OFF -DSDL_OPENGL=OFF -DSDL_OPENGLES=OFF -DSDL_VULKAN=OFF -DSDL_METAL=ON &&
      cmake --build "$src/build" && cmake --install "$src/build"
  } >"$LOGS/q1-build-sdl.log" 2>&1 || { tail -30 "$LOGS/q1-build-sdl.log" >&2; die "SDL2 does not build: $LOGS/q1-build-sdl.log"; }
  print -r -- "$SDL2_SHA256 $NO_BUILD_PATHS" >"$Q1_SDL/.q1-stamp"
}

# ezQuake's source at the pinned commit with patches/ezquake applied, and its two submodules
fetch_ezquake() {
  local patches="$(cat "$ROOT"/patches/ezquake/*.patch | $SHA256 | cut -d' ' -f1)"
  mkdir -p "$Q1_SRC"
  if [[ ! -d "$Q1_EZ/.git" ]]; then
    git clone --quiet --no-checkout "$EZQUAKE_REPO" "$Q1_EZ"
  fi
  if [[ "$(cat "$Q1_EZ/.q1-stamp" 2>/dev/null)" != "$EZQUAKE_COMMIT $patches" ]]; then
    git -C "$Q1_EZ" cat-file -e "$EZQUAKE_COMMIT^{commit}" 2>/dev/null || git -C "$Q1_EZ" fetch --quiet origin
    git -C "$Q1_EZ" checkout --quiet --force --detach "$EZQUAKE_COMMIT"
    [[ "$(git -C "$Q1_EZ" rev-parse HEAD)" == "$EZQUAKE_COMMIT" ]] || die "ezQuake's checkout is not at $EZQUAKE_COMMIT"
    [[ "$(git -C "$Q1_EZ" rev-parse "HEAD:src/qwprot")" == "$EZQUAKE_QWPROT" && "$(git -C "$Q1_EZ" rev-parse "HEAD:vcpkg")" == "$EZQUAKE_VCPKG" ]] ||
      die "ezQuake's submodules are not the pinned ones"
    git -C "$Q1_EZ" submodule --quiet update --init --depth 1 src/qwprot vcpkg
    git -C "$Q1_EZ" apply --index "$ROOT"/patches/ezquake/*.patch
    print -r -- "$EZQUAKE_COMMIT $patches" >"$Q1_EZ/.q1-stamp"
    rm -f "$Q1_EZ_BUILD/.q1-stamp"
  fi
}

build_ezquake() {
  local now
  now="$({ cat "$Q1_EZ/.q1-stamp" "$Q1_GLMT/.q1-stamp" "$Q1_SDL/.q1-stamp"; print -r -- "$NO_BUILD_PATHS"; } | $SHA256 | cut -d' ' -f1)"
  if [[ -x "$Q1_EZ_BUILD/ezQuake.app/Contents/MacOS/ezQuake" && "$(cat "$Q1_EZ_BUILD/.q1-stamp" 2>/dev/null)" == "$now" ]]; then
    say "  ezQuake is built"
    return 0
  fi
  mkdir -p "$Q1_DEV/vcpkg-cache" "$Q1_DEV/triplets" "$LOGS"
  # The triplet: ezQuake's own for this Mac (cmake/triplets/arm64-osx.cmake) with one flag more.
  # Opus and mbedTLS carry __FILE__ in their assertions, which is the full path of vcpkg's build
  # tree on this machine; the flag cuts it down to the path inside the library's source.
  [[ "$Q1_EZ" != *[[:space:]]* ]] || die "the build's folder has a space in its path, which the libraries' compiler flags cannot carry: $Q1_EZ"
  { cat "$Q1_EZ/cmake/triplets/arm64-osx.cmake"; print
    print -r -- "set(VCPKG_C_FLAGS \"-ffile-prefix-map=$Q1_EZ/vcpkg/buildtrees/=\")"
    print -r -- "set(VCPKG_CXX_FLAGS \"-ffile-prefix-map=$Q1_EZ/vcpkg/buildtrees/=\")"
  } >"$Q1_DEV/triplets/arm64-osx.cmake"
  # vcpkg itself (a download of its program), then ezQuake's libraries from source, static, as its
  # manifest lists them (vcpkg.json) at the commit its submodule pins. Nothing goes outside Q1_DIR:
  # the cache of built libraries too. Homebrew is neither used nor changed.
  [[ -x "$Q1_EZ/vcpkg/vcpkg" ]] || "$Q1_EZ/vcpkg/bootstrap-vcpkg.sh" -disableMetrics >"$LOGS/q1-build-vcpkg.log" 2>&1 ||
    { tail -20 "$LOGS/q1-build-vcpkg.log" >&2; die "vcpkg does not start: $LOGS/q1-build-vcpkg.log"; }
  # A configure that was cut off leaves a cache CMake cannot go on from ("unable to find a build
  # program"): start it afresh. The libraries vcpkg built stay (vcpkg_installed, the cache).
  rm -rf "$Q1_EZ_BUILD/CMakeCache.txt" "$Q1_EZ_BUILD/CMakeFiles"
  {
    # (the variables of ezQuake's own "template-vcpkg" preset, with Ninja and without its Xcode project)
    # (GIT_SUBMODULE=OFF: ezQuake's configure would otherwise fetch its submodules again, in full)
    env -u VCPKG_ROOT VCPKG_DEFAULT_BINARY_CACHE="$Q1_DEV/vcpkg-cache" VCPKG_DISABLE_METRICS=1 CMAKE_POLICY_VERSION_MINIMUM=3.5 \
      cmake -S "$Q1_EZ" -B "$Q1_EZ_BUILD" -G Ninja -DCMAKE_BUILD_TYPE=Release -DGIT_SUBMODULE=OFF \
      -DCMAKE_TOOLCHAIN_FILE="$Q1_EZ/vcpkg/scripts/buildsystems/vcpkg.cmake" \
      -DVCPKG_OVERLAY_TRIPLETS="$Q1_DEV/triplets" -DVCPKG_TARGET_TRIPLET=arm64-osx \
      -DVCPKG_LIBRARY_LINKAGE=static -DVCPKG_CRT_LINKAGE=dynamic -DVCPKG_INSTALL_OPTIONS=--clean-after-build \
      -DVCPKG_APPLOCAL_DEPS=OFF -DUSE_SYSTEM_LIBS=OFF \
      -DCMAKE_OSX_ARCHITECTURES=arm64 -DCMAKE_OSX_DEPLOYMENT_TARGET=11.0 \
      -DSDL2_DIR="$Q1_SDL/lib/cmake/SDL2" \
      -DGLMT_DIR="$ROOT/glmt" -DGLMT_BUILD_DIR="$Q1_GLMT" &&
      cmake --build "$Q1_EZ_BUILD"
  } >"$LOGS/q1-build-ezquake.log" 2>&1 || { tail -40 "$LOGS/q1-build-ezquake.log" >&2; die "ezQuake does not build: $LOGS/q1-build-ezquake.log"; }
  print -r -- "$now" >"$Q1_EZ_BUILD/.q1-stamp"
}

# What the program's OpenGL is, read from the binary: every OpenGL name it needs from outside must
# be glmt's, and Apple's OpenGL must not be among its libraries.
check_binary() {
  local bin="$1" bad
  bad="$(otool -L "$bin" | grep -i -E 'OpenGL\.framework|libGL\.|MoltenVK|libEGL' || true)"
  [[ -z "$bad" ]] || die "$bin links an OpenGL that is not glmt's:
$bad"
  bad="$(nm -u "$bin" | grep -E '^_gl[A-Z]' || true)"
  [[ -z "$bad" ]] || die "$bin calls OpenGL names glmt does not export:
$bad"
  otool -L "$bin" | grep -q 'libglmt' || die "$bin does not link libglmt"
}

# The bundle's launcher.conf (glmt/host/applauncher.c has what the lines mean). The folders are not
# written into it as they are here: the bundle takes the game's folder and the logs' from whoever
# opens it (QOM_GAME_DIR and QOM_LOGS, what the platform's backend hands over; Q1_DIR for the
# game's folder if that is all there is), and has a place of its own for a plain double click.
# That place is this checkout's (the folders of the build), or with Q1_BUNDLE=shared the shared
# folder of every app, written with ${HOME} so that no path of the build's machine is in it.
bundle_conf() {
  local window="${1:-}" game="$Q1" logs="$LOGS" work="$WORK" downloads="$DOWNLOADS"
  local nodata="The game folder has no id1/pak0.pak yet. Run scripts/q1.zsh data."
  if [[ "${Q1_BUNDLE:-}" == shared ]]; then
    work="\${HOME}/Library/Application Support/$QOM_NAME"
    game="$work/games/quake"
    logs="\${HOME}/Library/Logs/$QOM_NAME"
    downloads="\${HOME}/Library/Caches/$QOM_NAME/downloads"
    nodata="Quake has no game data yet."
  fi
  print -r -- "# Written by scripts/q1.zsh (bundle_conf) for glmt/host/applauncher.c, which has what the lines mean."
  print -r -- "run ezQuake"
  # the game's folder and the logs': the caller's, else these (an env line keeps a caller's value
  # and counts for the lines below it)
  print -r -- "env QOM_GAME_DIR=\${Q1_DIR:-$game}"
  print -r -- "env QOM_LOGS=$logs"
  # The window before the game (app/games/firststart: "which game files to play with"): when no
  # source is chosen yet (the file use writes last) or the game folder has gone, and with Option
  # held as the app opens. Both gates through the folder that was handed over. The window runs
  # this script from the bundle's Resources with the launcher's environment, which is what the
  # other three lines are for: the folder the shared bottle is in (Steam's copy), the downloads,
  # and this bundle (so that the script knows whether its game runs).
  if [[ "$window" == window && -z "$Q1_PACK" ]]; then
    print -r -- "env QL_WORK=$work"
    print -r -- "env QL_DOWNLOADS=$downloads"
    print -r -- 'env Q1_APP=${APPLAUNCHER_FOLDER}/../..'
    print -r -- "window FirstStart"
    print -r -- 'gate ${QOM_GAME_DIR}/source'
    print -r -- 'gate ${QOM_GAME_DIR}/nquake/id1/pak0.pak'
  fi
  # glmt: a presenter thread of its own (what Quake Live is played on), a statistics line now and then
  print -r -- "env GLMT_PRESENT=async"
  print -r -- "env GLMT_STATS=1000"
  print -r -- "env GLMT_LOG=\${QOM_LOGS}/q1-glmt.log"
  # SDL: fullscreen in a Space of its own (SDL reads this once, when its video starts, and the
  # environment wins over the hint ezQuake sets afterwards)
  print -r -- "env SDL_VIDEO_MAC_FULLSCREEN_SPACES=1"
  # ezQuake keeps a few files of its own in HOME/.ezquake (the server browser's cache, a folder
  # for recordings in the making): a home of this game's, not the user's
  print -r -- "home \${QOM_GAME_DIR}/home"
  print -r -- "log \${QOM_LOGS}/q1.log"
  print -r -- "need \${QOM_GAME_DIR}/nquake/id1/pak0.pak|$nodata"
  print -r -- "arg -basedir"
  print -r -- "arg \${QOM_GAME_DIR}/nquake"
  # The picture: fullscreen at the display's own pixels (the window is a high-resolution one, so
  # on a 4K display that macOS scales the game draws 3840x2160), unless the caller asks for a
  # window (Q1_VIDEO: the script's Q1_WINDOW). ezQuake takes "+set" before it reads its saved
  # config (cmd.c, Cbuf_AddEarlyCommands), so these decide a first start; after that the
  # config's own values hold, which are these unless the player changed them in the menu.
  print -r -- "arg-unless Q1_VIDEO +set"
  print -r -- "arg-unless Q1_VIDEO vid_fullscreen"
  print -r -- "arg-unless Q1_VIDEO 1"
  print -r -- "arg-unless Q1_VIDEO +set"
  print -r -- "arg-unless Q1_VIDEO vid_usedesktopres"
  print -r -- "arg-unless Q1_VIDEO 1"
  print -r -- "args-env Q1_VIDEO"
  # a start without arguments (a double click) opens the main menu: ezQuake's own first screen
  # is its console
  print -r -- "arg-alone +menu_main"
}

# The first-start window in the bundle, as app/games/README.md lists it (and as scripts/q2.zsh
# does it for Q2PRO's):
#   Contents/MacOS/FirstStart              the program the launcher's "window" line names
#   Contents/Resources/Fonts, Art          the kit's typeface, Quake's two pictures
#   Contents/Resources/scripts/            this script, what it sources and its list: the window runs them
#   Contents/Resources/first-start.conf    game=quake, script=scripts/q1.zsh
# and in a bundle for an app (Q1_BUNDLE=shared), where a whole set of the engine's components is
# staged (Q1_COMPONENTS, default <work>/components as scripts/engine.zsh build stages it), the
# shared backend too, so that the window's "Get It from Steam" works in a Quake app that stands
# alone (it installs Wine and Steam into the shared folder for the download; the game never runs
# on them):
#   Contents/Resources/scripts/qom.zsh, games/quake.zsh    the backend, and this game's file only
#   Contents/Resources/scripts/components/                 the six files, SERIAL, STAMP
#   first-start.conf: backend=scripts/qom.zsh
# Not in a checkout's bundle: the backend always works in the shared folder, and the checkout's
# game script reads work/.
# It is taken built: Q1_FIRSTSTART names a build's folder, default the app tree's own
# (app/games/firststart/.build, made by build_firststart). No build there, or 0: no window.
build_firststart() {
  local b="$ROOT/app/games/firststart/build.zsh"
  [[ -z "${Q1_FIRSTSTART:-}" && -f "$b" ]] || return 0
  zsh "$b" >"$LOGS/q1-build-firststart.log" 2>&1 ||
    { tail -20 "$LOGS/q1-build-firststart.log" >&2; die "the first-start window does not build: $LOGS/q1-build-firststart.log (Q1_FIRSTSTART=0 builds the bundle without it)"; }
}
firststart_dir() {
  local d="${Q1_FIRSTSTART:-$ROOT/app/games/firststart/.build}"
  [[ "$d" != 0 && -x "$d/FirstStart" ]] && print -r -- "$d"
}
put_firststart() { # <bundle>: the window's files into it; fails without a built window
  local app="$1" res="$1/Contents/Resources" from f
  from="$(firststart_dir)" || return 1
  rm -rf "$app/Contents/MacOS/FirstStart" "$res/Fonts" "$res/Art" "$res/scripts" "$res/first-start.conf"
  mkdir -p "$app/Contents/MacOS" "$res/Fonts" "$res/Art" "$res/scripts"
  cp -f "$from/FirstStart" "$app/Contents/MacOS/FirstStart" || die "the first-start window does not copy from $from"
  for f in "$from"/Resources/Fonts/*(N.) ; do cp -f "$f" "$res/Fonts/"; done
  for f in "$from"/Resources/Art/q1-*(N.); do cp -f "$f" "$res/Art/"; done
  for f in q1.zsh platform.zsh common.zsh q1-nquake.list; do
    cp -p "$here/$f" "$res/scripts/$f" || die "scripts/$f does not copy into the bundle"
  done
  print -rl -- "game=quake" "script=scripts/q1.zsh" >"$res/first-start.conf"
  [[ "${Q1_BUNDLE:-}" == shared ]] || return 0
  local set="${Q1_COMPONENTS:-$WORK/components}" what
  what="$(components_missing "$set")"
  if [[ -n "$what" ]]; then
    say "  no backend in this bundle: $set is not a whole set of the engine's components ($what). Get It from Steam will say it is not in this build; scripts/engine.zsh build stages a set"
    return 0
  fi
  mkdir -p "$res/scripts/games" "$res/scripts/components"
  cp -p "$here/qom.zsh" "$res/scripts/qom.zsh" && cp -p "$here/games/quake.zsh" "$res/scripts/games/quake.zsh" ||
    die "the backend does not copy into the bundle"
  for f in $COMPONENT_UNIX $COMPONENT_PE32 SERIAL STAMP; do
    cp -p "$set/$f" "$res/scripts/components/$f" || die "$set/$f does not copy into the bundle"
  done
  print -r -- "backend=scripts/qom.zsh" >>"$res/first-start.conf"
}

# build_paths_in <bundle>: the files of a bundle that name a folder of this machine, with how many
# lines of each do. grep and not strings: strings misses what sits in a load command.
build_paths_in() {
  local f where n
  for f in "$1"/Contents/MacOS/*(.N) "$1"/Contents/Frameworks/*(.N) "$1"/Contents/Resources/launcher.conf(.N) "$1"/Contents/Info.plist(.N) \
           "$1"/Contents/Resources/first-start.conf(.N) "$1"/Contents/Resources/scripts/**/*(.N); do
    for where in "$ROOT/" "$Q1_DEV/" "$HOME/"; do
      n=$(LC_ALL=C grep -a -c -F -- "$where" "$f" || true)
      (( n == 0 )) || print -r -- "${f#$1/}: $n lines with $where"
    done
  done
}

# The app in the work folder: ezQuake's binary, glmt beside it, and a launcher as the bundle's
# executable that names the game folder and the logs, so a double click needs no terminal.
# make_app [bundle]: into that bundle (default: the work folder's). It is put together in a folder
# beside it and renamed into place whole.
make_app() {
  local out="${1:-$APP}"
  local bin="$Q1_EZ_BUILD/ezQuake.app/Contents/MacOS/ezQuake" tmp="${out:h}/.${out:t}.new" rp window= minimum=26.0
  [[ -x "$bin" ]] || die "no ezQuake binary in $Q1_EZ_BUILD"
  check_binary "$bin"
  rm -rf "$tmp"
  mkdir -p "$tmp/Contents/MacOS" "$tmp/Contents/Frameworks" "$tmp/Contents/Resources"
  cp "$bin" "$tmp/Contents/MacOS/ezQuake"
  cp "$Q1_GLMT/libglmt.dylib" "$tmp/Contents/Frameworks/libglmt.dylib"
  # Nothing of the build's machine in the bundle's programs. The debug map (the paths of the object
  # files) goes; and the linker gave ezQuake two places to look for libglmt.dylib, the bundle's
  # Frameworks and the folder glmt was built in: the second goes, so that the bundle's copy is the
  # only one it can load (found by the Quake II worker in its own bundle, 2026-11-24).
  strip -S "$tmp/Contents/MacOS/ezQuake" "$tmp/Contents/Frameworks/libglmt.dylib" 2>/dev/null || die "strip failed on the bundle's programs"
  [[ ! -f "$tmp/Contents/MacOS/FirstStart" ]] || strip -S "$tmp/Contents/MacOS/FirstStart" 2>/dev/null || die "strip failed on the first-start window"
  for rp in ${(f)"$(otool -l "$tmp/Contents/MacOS/ezQuake" | awk '/LC_RPATH/ { r = 1 } r && $1 == "path" { print $2; r = 0 }')"}; do
    [[ "$rp" == @* ]] || install_name_tool -delete_rpath "$rp" "$tmp/Contents/MacOS/ezQuake" || die "the search path $rp does not come out of ezQuake"
  done
  otool -l "$tmp/Contents/MacOS/ezQuake" | grep -q '@executable_path/../Frameworks' || die "ezQuake does not look for libglmt.dylib in the bundle's Frameworks"
  cp "$Q1_EZ/dist/macOS/ezquake.icns" "$tmp/Contents/Resources/ezquake.icns"
  # the first-start window, where there is a build of it; it is made for macOS 26.5
  if put_firststart "$tmp"; then window=window minimum=26.5
  else say "  no first-start window in this bundle (app/games/firststart/build.zsh builds it; Q1_FIRSTSTART names another build)"
  fi
  cat >"$tmp/Contents/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleName</key><string>${Q1_BUNDLE_NAME:-ezQuake}</string>
	<key>CFBundleDisplayName</key><string>Quake (nQuake)</string>
	<key>CFBundleIdentifier</key><string>${Q1_BUNDLE_ID:-cz.jandrly.quakeonmac.ezquake$Q1_PACK}</string>
	<key>CFBundleExecutable</key><string>quake</string>
	<key>CFBundleIconFile</key><string>ezquake.icns</string>
	<key>CFBundlePackageType</key><string>APPL</string>
	<key>CFBundleShortVersionString</key><string>$EZQUAKE_VERSION</string>
	<key>CFBundleVersion</key><string>$EZQUAKE_VERSION</string>
	<key>LSMinimumSystemVersion</key><string>$minimum</string>
	<key>LSApplicationCategoryType</key><string>public.app-category.action-games</string>
	<key>LSSupportsGameMode</key><true/>
	<key>NSHighResolutionCapable</key><true/>
	<key>NSHumanReadableCopyright</key><string>ezQuake: GNU General Public License, version 2</string>
</dict>
</plist>
EOF
  # (LSSupportsGameMode: Apple's key for Game Mode since macOS 26; without it "Game Mode might not
  # turn on for your game". The same keys as the Quake II worker's Q2PRO.app.)
  # The launcher: the bundle's executable, a small program (glmt/host/applauncher.c) that sets the
  # environment and the arguments from launcher.conf and becomes ezQuake. A program and not a shell
  # script, because macOS takes a process for a game (Game Mode) by the executable it is started
  # as: with a script that is /bin/sh, and the game policy daemon never found ezQuake.
  # What a double click gets is what scripts/q1.zsh play gets: the script only adds to the
  # environment and to the arguments.
  cc -O2 -arch arm64 -mmacosx-version-min=11.0 -Wall -Wextra -ffile-prefix-map="$ROOT/"= -o "$tmp/Contents/MacOS/quake" "$ROOT/glmt/host/applauncher.c" ||
    die "the launcher does not compile"
  bundle_conf $window >"$tmp/Contents/Resources/launcher.conf"
  # ad hoc, as the engine's files are signed: arm64 code does not run unsigned
  codesign --force --sign - "$tmp/Contents/Frameworks/libglmt.dylib" "$tmp/Contents/MacOS/ezQuake" "$tmp/Contents/MacOS/quake" 2>/dev/null
  [[ ! -f "$tmp/Contents/MacOS/FirstStart" ]] || codesign --force --sign - "$tmp/Contents/MacOS/FirstStart" 2>/dev/null || die "the first-start window does not sign"
  # (the engine's components, where the bundle carries them: arm64 code, signed as the rest)
  for rp in "$tmp"/Contents/Resources/scripts/components/*.(so|dylib)(N); do
    codesign --force --sign - "$rp" 2>/dev/null || die "$rp does not sign"
  done
  # What is left of this machine's paths in the bundle (the checkout, the build's folder, the home
  # folder), file by file. In a bundle for an app that is a refusal, in a checkout's a line.
  local left="$(build_paths_in "$tmp")"
  if [[ -n "$left" ]]; then
    [[ "${Q1_BUNDLE:-}" != shared ]] || die "the bundle still names this machine's folders:
$left"
    say "  (this machine's folders are named in the bundle: fine here, not in an app)"
    print -r -- "$left" | sed 's/^/[q1]     /'
  fi
  codesign --force --sign - "$tmp" 2>/dev/null || true
  rm -rf "$out"
  mv "$tmp" "$out"
  say "the app: $out (glmt $(sha256_of "$out/Contents/Frameworks/libglmt.dylib" | cut -c1-12), ezQuake $(sha256_of "$out/Contents/MacOS/ezQuake" | cut -c1-12)${window:+, with the first-start window})"
}

# bundle <folder/Name.app>: the app from the build that is there, into a folder that is named. For
# an app that carries the game inside itself (the pack: Q1_BUNDLE=shared Q1_FIRSTSTART=0, the
# plain game without the window), and for a bundle of another form than the work folder's without
# building anything again. Seconds: it compiles the launcher and signs. Nothing but the named
# bundle is written.
bundle_into() {
  local out="${1:-}"
  [[ "$out" == /*.app ]] || die "usage: q1.zsh bundle /abs/folder/Name.app"
  mac_only
  need_idle "putting a bundle together"
  [[ -x "$Q1_EZ_BUILD/ezQuake.app/Contents/MacOS/ezQuake" && -f "$Q1_GLMT/libglmt.dylib" ]] || die "ezQuake is not built in $Q1_DEV: scripts/q1.zsh build"
  [[ "${out:A}" != "${APP:A}" ]] || die "that is the work folder's own bundle: scripts/q1.zsh build makes it"
  mkdir -p "${out:h}" "$LOGS"
  take_lock
  make_app "$out"
  drop_lock
}

build() {
  mac_only
  q1_running && die "ezQuake runs: scripts/q1.zsh stop, then again"
  need_idle "a build"
  for tool in cmake ninja git python3 curl; do
    command -v "$tool" >/dev/null || die "the build needs $tool, and this Mac has none on the PATH"
  done
  local free=$(df -k "$ROOT" | awk 'NR == 2 { print int($4 / 1048576) }')
  (( free >= 6 )) || die "only $free GB free where $ROOT is: the build needs about 6"
  mkdir -p "$Q1_DEV" "$LOGS"
  take_lock
  stage "1/6 glmt (tests, libglmt.dylib, shaders, pixel checks)"
  build_glmt
  stage "2/6 SDL2 $SDL2_VERSION, static, without OpenGL"
  build_sdl
  stage "3/6 ezQuake $EZQUAKE_VERSION's source with patches/ezquake"
  fetch_ezquake
  stage "4/6 ezQuake and its libraries (the first time this compiles a dozen libraries: minutes)"
  build_ezquake
  stage "5/6 the first-start window (app/games/firststart, where this tree has it)"
  build_firststart
  stage "6/6 the app"
  make_app
  drop_lock
}

# ---- data ----

# ---- nQuake's files: fetched one by one with curl, each against the list's checksum ----

# the list's lines: sha256, bytes, path (a path may have spaces)
nq_paths() { awk '!/^#/ && NF >= 3 { sub(/^[^ ]+ [^ ]+ /, ""); print }' "$NQUAKE_LIST"; }
nq_total() { awk '!/^#/ && NF >= 3 { n += $2 } END { printf "%.0f\n", n }' "$NQUAKE_LIST"; }
# nq_wrong: the listed files that are not in the download folder with the list's checksum
nq_wrong() {
  local f sums="$NQ_DIST/.sums"
  ( cd "$NQ_DIST" && nq_paths | while IFS= read -r f; do [[ -f "$f" ]] && print -rn -- "$f"$'\0'; done |
      xargs -0 -r $SHA256 ) >"$sums" 2>/dev/null || true
  # (its lines: the checksum, two characters, the path)
  # (the sums are read in BEGIN and not as a first file: with no file fetched yet that file is
  # empty, and awk's "first file" test then takes the list for it and finds nothing wrong)
  awk -v sums="$sums" 'BEGIN { while ((getline line < sums) > 0) have[substr(line, 67)] = substr(line, 1, 64) }
       !/^#/ && NF >= 3 { sum = $1; sub(/^[^ ]+ [^ ]+ /, ""); if (have[$0] != sum) print }' "$NQUAKE_LIST"
  rm -f "$sums"
}
# a path as part of a URL: everything but the plain characters as %XX
url_path() {
  setopt local_options no_multibyte
  local s="$1" out= c i
  for (( i = 1; i <= $#s; i++ )); do
    c="$s[i]"
    if [[ "$c" == [A-Za-z0-9._~/-] ]]; then out+="$c"; else out+="%$(printf '%02X' "'$c")"; fi
  done
  print -r -- "$out"
}
# fetch_nquake: every listed file in the download folder, right, or a failure. Files that are
# there and right are not asked for again, so a fetch that was cut off goes on where it stopped.
fetch_nquake() {
  local base="$NQUAKE_URL" conf="$NQ_DIST/.fetch" need=() f count curl_pid rc=0 q
  [[ -r "$NQUAKE_LIST" ]] || die "no list of nQuake's files: $NQUAKE_LIST"
  count=$(nq_paths | wc -l | tr -d ' ')
  (( count > 0 )) || die "the list of nQuake's files is empty: $NQUAKE_LIST"
  # (the pinned list is the one with id's own pak0.pak in it)
  [[ -n "${Q1_NQUAKE_LIST:-}" ]] || grep -q "^$PAK0_SHA256 [0-9]* qsw106/ID1/PAK0.PAK\$" "$NQUAKE_LIST" ||
    die "$NQUAKE_LIST does not list id's shareware pak0.pak ($PAK0_SHA256)"
  command -v curl >/dev/null || die "curl is needed to fetch nQuake's files"
  [[ "$base" != /* ]] || base="file://$(url_path "$base")"
  mkdir -p "$NQ_DIST"
  find "$NQ_DIST" -type f -name '*.part' -exec rm -f {} +
  need=("${(@f)$(nq_wrong)}"); need=(${need:#})
  if (( $#need )); then
    say "fetching nQuake's files: $#need of $count ($(( ($(nq_total) + 500000) / 1000000 )) MB in all)"
    # one curl for all of them, eight at a time; each lands as <file>.part
    for f in $need; do
      q="${${NQ_DIST//\\/\\\\}//\"/\\\"}/${${f//\\/\\\\}//\"/\\\"}"
      print -r -- "url = \"$base/$(url_path "$f")\""
      print -r -- "output = \"$q.part\""
    done >"$conf"
    # (in the background and waited for, so that ending this script ends the fetch with it: a
    # curl left behind would go on writing beside the next try)
    curl --fail --silent --show-error --location --retry 3 --retry-delay 1 --connect-timeout 20 \
      --parallel --parallel-max 8 --create-dirs -K "$conf" >&2 &
    curl_pid=$!
    trap 'kill $curl_pid 2>/dev/null; exit 143' TERM INT HUP
    wait $curl_pid || rc=$?
    trap - TERM INT HUP
    rm -f "$conf"
    for f in $need; do [[ ! -f "$NQ_DIST/$f.part" ]] || mv -f "$NQ_DIST/$f.part" "$NQ_DIST/$f"; done
    # the second look decides, not curl's word: every file is read and compared again
    need=("${(@f)$(nq_wrong)}"); need=(${need:#})
    if (( $#need )); then
      for f in $need; do rm -f "$NQ_DIST/$f"; done   # (what is wrong is not kept; what is right stays)
      die "nQuake's files did not all arrive: $#need of $count are missing or not the listed ones (the first: ${need[1]}; curl ended with $rc)"
    fi
  fi
  # nothing else in the folder: the game folder is made of everything that is in it
  ( cd "$NQ_DIST" && find . -type f | sed 's|^\./||' | sort >"$NQ_DIST/.have" && nq_paths | sort >"$NQ_DIST/.listed" &&
      comm -23 .have .listed | while IFS= read -r f; do [[ "$f" == .have || "$f" == .listed ]] || rm -f -- "$f"; done
      rm -f .have .listed )
}
# nquake_list <folder>: the list for a folder with gpl/, non-gpl/ and qsw106/ (the Windows
# programs left out, of qsw106 the two files that are used), as the fetch reads it
nquake_list() {
  local dir="${1:?usage: q1.zsh nquake-list <folder>}" f
  [[ -d "$dir/gpl" && -d "$dir/non-gpl" && -f "$dir/qsw106/ID1/PAK0.PAK" ]] || die "$dir does not hold gpl/, non-gpl/ and qsw106/ID1/PAK0.PAK"
  print -r -- "# sha256, bytes, path: made by scripts/q1.zsh nquake-list from $dir"
  ( cd "$dir" && { find gpl non-gpl -type f | LC_ALL=C sort; print -r -- qsw106/ID1/PAK0.PAK; print -r -- qsw106/SLICNSE.TXT; } |
      while IFS= read -r f; do
        [[ "$f" == gpl/ezquake.exe || "$f" == gpl/ezquake/sb/wget.exe || ! -f "$f" ]] && continue
        print -r -- "$(sha256_of "$f") $(wc -c <"$f" | tr -d ' ') $f"
      done )
}

data() {
  local dist="$NQ_DIST" tmp="$Q1/.nquake.new" f
  if [[ "$(cat "$NQ/.q1-data" 2>/dev/null)" == "$NQUAKE_COMMIT" ]]; then
    say "nQuake's files are in $NQ"
    return 0
  fi
  mkdir -p "$Q1" "$DOWNLOADS"
  # Every file of the pinned commit that the game folder is made of, each checked against the
  # list in this repository. Nothing below runs unless all of them are there and right.
  fetch_nquake

  # What nQuake's installers do with the three packages (nQuake/client-linux, install_nquake.sh):
  # the GPL and the non-GPL package over each other, pak0.pak from the shareware release, the
  # Windows program out, text files to Unix line ends.
  rm -rf "$tmp"
  mkdir -p "$tmp"
  cp -R "$dist/gpl/." "$tmp/"
  cp -R "$dist/non-gpl/." "$tmp/"
  cp "$dist/qsw106/ID1/PAK0.PAK" "$tmp/id1/pak0.pak"
  # id's licence for the shareware release goes with its data
  cp "$dist/qsw106/SLICNSE.TXT" "$tmp/id1/SLICNSE.TXT"
  rm -f "$tmp/ezquake.exe" "$tmp/ezquake/sb/wget.exe"
  for f in "$tmp"/*.txt(N) "$tmp"/id1/*.txt(N) "$tmp"/qw/*.txt(N) "$tmp"/ezquake/cfg/*(N.) "$tmp"/ezquake/configs/*(N.) "$tmp"/ezquake/sb/*(N.) "$tmp"/ezquake/*.txt(N); do
    # (tr and not perl -pi: no Perl on the paths a player's Mac runs. It takes every CR out,
    # which is the same as "the one at each line's end" for these files: none of them has a CR
    # inside a line, checked at the pinned commit)
    LC_ALL=C tr -d '\r' <"$f" >"$f.unix" && mv -f "$f.unix" "$f"
  done
  # The installers write ezquake/configs/preset.cfg from what the player answers: a name and the
  # movement keys. Their defaults, without a name (ezQuake's own default name stays).
  mkdir -p "$tmp/ezquake/configs"
  cat >"$tmp/ezquake/configs/preset.cfg" <<'EOF'
// Written by scripts/q1.zsh in place of nQuake's installer: its default movement keys.
m_pitch "0.022"

bind w "+forward"
bind s "+back"
bind a "+moveleft"
bind d "+moveright"
bind space "+jump"
EOF
  # the zoom on the buttons his Quake Live has it on (nQuake binds it to no key); in the first
  # start's config, so a player's own binds stay afterwards
  for f in ${=Q1_ZOOM_KEYS}; do
    print -r -- "bind $f \"+zoom\"" >>"$tmp/ezquake/configs/preset.cfg"
  done
  # a game folder that is there keeps what the player made: configs, demos, screenshots, pak1.pak
  if [[ -d "$NQ" ]]; then
    say "keeping the configs and pak1.pak of the game folder that is there"
    [[ ! -d "$NQ/ezquake/configs" ]] || cp -R "$NQ/ezquake/configs/." "$tmp/ezquake/configs/"
    if [[ -f "$NQ/id1/pak1.pak" ]]; then
      cp "$NQ/id1/pak1.pak" "$tmp/id1/pak1.pak"
      mkdir -p "$tmp/id1/without-pak1"
      mv "$tmp/id1/gpl_maps.pk3" "$tmp/id1/without-pak1/"
    fi
    mv "$NQ" "$Q1/nquake.before.$(date +%Y%m%d-%H%M%S)"
  fi
  print -r -- "$NQUAKE_COMMIT" >"$tmp/.q1-data"
  NQ="$tmp" mouse >/dev/null
  mv "$tmp" "$NQ"
  say "the game folder: $NQ ($(du -sh "$NQ" | cut -f1))"
}

# pak1 [path]: the registered data. nQuake's installers copy it to id1/pak1.pak and delete
# gpl_maps.pk3 (its maps stand in for pak1's); here that file is put aside, not deleted.
pak1() {
  setopt local_options extended_glob
  local from="${1:-}" size found
  [[ -f "$NQ/id1/pak0.pak" ]] || die "no game folder yet: scripts/q1.zsh data"
  q1_running && die "ezQuake runs: scripts/q1.zsh stop first"
  if [[ -z "$from" ]]; then
    # Steam's Quake (app 2310) keeps the original game beside the remaster: Quake/Id1/PAK1.PAK
    found=("$STEAM_QUAKE_DIR"/(#i)id1/(#i)pak1.pak(N))
    (( $#found )) || die "no pak1.pak given, and Steam's Quake is not installed in the scripts' bottle ($STEAM_QUAKE_DIR).
  with a file: scripts/q1.zsh pak1 /path/to/pak1.pak
  from Steam:  scripts/ql.zsh steam, install Quake there (it has to be owned), then scripts/q1.zsh pak1"
    from="${found[1]}"
    say "Steam's Quake: $from"
  fi
  [[ -f "$from" ]] || die "no file $from"
  [[ "$(head -c 4 "$from")" == PACK ]] || die "$from is not a pak file"
  size=$(wc -c <"$from" | tr -d ' ')
  (( size == PAK1_SIZE )) || say "WARNING: $from has $size bytes, and the registered pak1.pak of Quake 1.06 has $PAK1_SIZE: taking it anyway"
  cp "$from" "$NQ/id1/pak1.pak"
  if [[ -f "$NQ/id1/gpl_maps.pk3" ]]; then
    mkdir -p "$NQ/id1/without-pak1"
    mv "$NQ/id1/gpl_maps.pk3" "$NQ/id1/without-pak1/"
  fi
  say "pak1.pak is in $NQ/id1 (sha256 $(sha256_of "$NQ/id1/pak1.pak" | cut -c1-16)); nQuake's GPL maps are put aside in id1/without-pak1"
}

# ---- where the game's data comes from: the first start's three choices ----
#
# What the first-start window drives (and anybody at a terminal):
#   source                  the state as key=value lines, nothing else on stdout. Cheap: files only,
#                           no network, nothing of Wine. The window asks about once a second.
#   use steam               the whole game from Steam's Quake in the shared bottle
#   use folder <dir>        the whole game from a folder that holds pak1.pak (the folder, or id1
#                           in it): a CD's, GOG's, another computer's
#   use free                id's shareware episode with nQuake's maps: free, plays online
#   use none                forgets the choice (the window comes again); the files stay
#   check folder <dir>      a look at a folder before it is chosen: folder=, folder_state=ok|missing
#                           and folder_message= as source prints them, exit 0 either way. It writes
#                           nothing: no note of the folder, no copy, no choice. The choice is use's.
# Each use fetches nQuake's files first if they are not there (the long step, 148 MB), prints plain
# lines, and ends with exit 0 when the game can start. It is safe to run again. The choice is the
# file $Q1/source, written last: the app's launcher starts the game at once only when it exists.
#
# The keys of source:
#   ready=1|0               the game can start on the chosen source
#   source=steam|folder|free|       the chosen one; empty before the first choice
#   data=<dir>              the game folder (ezQuake's -basedir), once it holds id1/pak0.pak
#   data_kind=full|free|unknown     full: pak1.pak is in it
#   steam=found|installing|absent|no-steam|no-bottle|no-glmt|no-engine
#   steam_dir=<dir>  steam_bytes=N  steam_total=N      (the last two while Steam downloads it)
#   folder=<dir>  folder_state=ok|missing|importing|none  folder_message=<one sentence>
#                           (the folder chosen last, which may have been refused)
#   imported_from=<dir>     the folder the kept pak1.pak came from
#   import_bytes=N  import_total=N                      (while a folder's file is copied in)
#   free=ready|downloading|failed|absent  free_bytes=N  free_total=N  free_message=<one sentence>
#   busy=use-folder|use-free|       a long step runs now
Q1_STATE="$Q1/state"
SOURCE_FILE="$Q1/source"
PAK1_KEPT="$Q1/data/pak1.pak"   # the imported file: in the game folder while the full game is the choice
STEAM_QUAKE_APPID="${G_APPID[quake]}"

# pak_has <file> <name>: the pak file's directory names that file
pak_has() {
  local off len
  [[ "$(head -c 4 "$1" 2>/dev/null)" == PACK ]] || return 1
  off=$(od -An -t u4 -j 4 -N 4 "$1" | tr -d ' ')
  len=$(od -An -t u4 -j 8 -N 4 "$1" | tr -d ' ')
  [[ "$off" == <-> && "$len" == <-> ]] && (( len > 0 && len < 1048576 )) || return 1
  [[ -n "$(tail -c +$((off + 1)) "$1" | head -c "$len" | LC_ALL=C tr -c '[:print:]' '\n' | grep -x -F "$2" || true)" ]]
}

# find_pak1 <dir>: the path of pak1.pak in that folder or in its id1, whatever the letters' case
find_pak1() {
  setopt local_options extended_glob
  local found=("$1"/(#i)pak1.pak(N.) "$1"/(#i)id1/(#i)pak1.pak(N.))
  (( $#found )) && print -r -- "${found[1]}"
}

# Steam's Quake in the shared bottle: how far it is. found when the file is there and Steam is done
# with it; else the first step of "Get it from Steam" that is missing (scripts/steam-get.zsh's
# ladder: Steam is never started on an engine without glmt in it).
steam_state() {
  local manifest="$STEAM_DIR/steamapps/appmanifest_$STEAM_QUAKE_APPID.acf" flags
  if [[ -n "$(find_pak1 "$STEAM_QUAKE_DIR" 2>/dev/null)" ]]; then
    flags="$(awk -F'"' '$2 == "StateFlags" { print $4 }' "$manifest" 2>/dev/null)"
    # 4 is "fully installed"; a manifest in another state is an install or an update under way
    [[ -z "$flags" || "$flags" == 4 ]] && print found || print installing
  elif ! engine_ok; then print no-engine
  elif ! glmt_installed; then print no-glmt
  elif [[ ! -f "$BOTTLE/system.reg" ]]; then print no-bottle
  elif [[ ! -f "$STEAM_DIR/steam.exe" ]]; then print no-steam
  elif [[ -f "$manifest" ]]; then print installing
  else print absent
  fi
}

busy_step() {
  local step= pid=
  [[ -f "$Q1_STATE/busy" ]] || return 0
  read -r step pid <"$Q1_STATE/busy" || true
  [[ -n "$pid" ]] && kill -0 "$pid" 2>/dev/null && print -r -- "$step"
  return 0
}
note_of() { cat "$Q1_STATE/$1" 2>/dev/null || true; }
set_note() { mkdir -p "$Q1_STATE"; if [[ -n "$2" ]]; then print -r -- "$2" >"$Q1_STATE/$1"; else rm -f "$Q1_STATE/$1"; fi; }
size_of() { [[ -f "$1" ]] && wc -c <"$1" | tr -d ' ' || print 0; }

source_status() {
  local chosen="$(cat "$SOURCE_FILE" 2>/dev/null || true)" busy="$(busy_step)" steam="$(steam_state)"
  local kind=unknown data= ready=0 folder="$(note_of folder)" fstate=none free=absent manifest pak
  if [[ -f "$NQ/id1/pak0.pak" ]]; then
    data="$NQ"
    [[ -f "$NQ/id1/pak1.pak" ]] && kind=full || kind=free
  fi
  case "$chosen" in
    steam | folder) [[ "$kind" == full ]] && ready=1 ;;
    free) [[ "$kind" == free ]] && ready=1 ;;
  esac
  print -r -- "ready=$ready"
  print -r -- "source=$chosen"
  print -r -- "data=$data"
  print -r -- "data_kind=$kind"
  print -r -- "steam=$steam"
  if [[ "$steam" == found || "$steam" == installing ]]; then
    print -r -- "steam_dir=$STEAM_QUAKE_DIR"
    manifest="$STEAM_DIR/steamapps/appmanifest_$STEAM_QUAKE_APPID.acf"
    if [[ "$steam" == installing && -f "$manifest" ]]; then
      print -r -- "steam_bytes=$(awk -F'"' '$2 == "BytesDownloaded" { print $4 }' "$manifest")"
      print -r -- "steam_total=$(awk -F'"' '$2 == "BytesToDownload" { print $4 }' "$manifest")"
    fi
  fi
  if [[ -n "$folder" ]]; then
    pak="$(find_pak1 "$folder" 2>/dev/null || true)"
    if [[ "$busy" == use-folder ]]; then fstate=importing
    elif [[ -n "$pak" ]] && pak_has "$pak" maps/e2m1.bsp; then fstate=ok
    else fstate=missing
    fi
    print -r -- "folder=$folder"
    if [[ "$fstate" == importing ]]; then
      print -r -- "import_bytes=$(size_of "$PAK1_KEPT.new")"
      print -r -- "import_total=$(size_of "$pak")"
    fi
  fi
  print -r -- "folder_state=$fstate"
  print -r -- "imported_from=$(note_of imported_from)"
  print -r -- "folder_message=$(note_of folder_message)"
  if [[ "$busy" == use-free ]]; then
    free=downloading
    # (what is in the download folder, by the disk's count, against the list's sum; never more)
    local total=$(nq_total) got="$(du -sk "$NQ_DIST" 2>/dev/null | cut -f1 || true)"
    got=$(( ${got:-0} * 1024 ))
    print -r -- "free_bytes=$(( got < total ? got : total ))"
    print -r -- "free_total=$total"
  elif [[ -n "$data" ]]; then free=ready
  elif [[ -n "$(note_of free_message)" ]]; then free=failed
  fi
  print -r -- "free=$free"
  print -r -- "free_message=$(note_of free_message)"
  print -r -- "busy=$busy"
}

# the long step every choice begins with, if nQuake's files are not there yet
need_base() {
  [[ -f "$NQ/id1/pak0.pak" && "$(cat "$NQ/.q1-data" 2>/dev/null)" == "$NQUAKE_COMMIT" ]] && return 0
  mkdir -p "$Q1_STATE"
  print -r -- "use-free $$" >"$Q1_STATE/busy"
  set_note free_message ""
  # In a process of its own that ends with this one (the window's Cancel ends this script: the
  # fetch must not go on behind it). A fetch that fails is tried once more: what arrived and is
  # right stays, so the second try asks only for the rest.
  local child rc try
  for try in 1 2; do
    rc=0
    ( data ) &
    child=$!
    trap 'kill $child 2>/dev/null; wait $child 2>/dev/null; exit 143' TERM INT HUP
    wait $child || rc=$?
    trap - TERM INT HUP
    (( rc )) || break
    rm -rf "$Q1/.nquake.new"
  done
  if (( rc )); then
    rm -f "$Q1_STATE/busy"
    set_note free_message "The download stopped. Check the network connection."
    die "nQuake's files did not arrive"
  fi
  rm -f "$Q1_STATE/busy"
}

# the full game in or out of the game folder; nQuake's GPL maps stand in while pak1.pak is out
full_in() {
  cp -c "$PAK1_KEPT" "$NQ/id1/pak1.pak" 2>/dev/null || cp "$PAK1_KEPT" "$NQ/id1/pak1.pak"
  if [[ -f "$NQ/id1/gpl_maps.pk3" ]]; then
    mkdir -p "$NQ/id1/without-pak1"
    mv "$NQ/id1/gpl_maps.pk3" "$NQ/id1/without-pak1/"
  fi
}
full_out() {
  # A pak1.pak that came into the game folder another way (the pak1 command, the platform's
  # import, a player's own copy) has no kept copy: it becomes the kept one, it is not deleted.
  if [[ -f "$NQ/id1/pak1.pak" && ! -f "$PAK1_KEPT" ]]; then
    mkdir -p "${PAK1_KEPT:h}"
    mv "$NQ/id1/pak1.pak" "$PAK1_KEPT"
  fi
  rm -f "$NQ/id1/pak1.pak"
  [[ ! -f "$NQ/id1/without-pak1/gpl_maps.pk3" ]] || mv "$NQ/id1/without-pak1/gpl_maps.pk3" "$NQ/id1/"
}
choose() { print -r -- "$1" >"$SOURCE_FILE.new" && mv -f "$SOURCE_FILE.new" "$SOURCE_FILE"; }

# keep_pak1 <file>: checks it and keeps a copy (a clone where the disk can) as the imported file
keep_pak1() {
  local from="$1"
  pak_has "$from" maps/e2m1.bsp || return 1
  mkdir -p "${PAK1_KEPT:h}" "$Q1_STATE"
  print -r -- "use-folder $$" >"$Q1_STATE/busy"
  cp -c "$from" "$PAK1_KEPT.new" 2>/dev/null || cp "$from" "$PAK1_KEPT.new"
  mv -f "$PAK1_KEPT.new" "$PAK1_KEPT"
  rm -f "$Q1_STATE/busy"
}

# what a folder holds: sets pak (the file, or nothing), fstate and fmessage. Reads only.
look_at_folder() {
  pak="$(find_pak1 "$1" 2>/dev/null || true)"
  if [[ -z "$pak" ]]; then fstate=missing fmessage="No pak1.pak in that folder."
  elif ! pak_has "$pak" maps/e2m1.bsp; then fstate=missing fmessage="That pak1.pak is not the full game's."
  else fstate=ok fmessage="pak1.pak found."
  fi
}
check_folder() {
  local dir="${1:-}" pak fstate fmessage
  [[ -n "$dir" ]] || die "usage: q1.zsh check folder <dir>"
  dir="${dir:A}"
  look_at_folder "$dir"
  print -r -- "folder=$dir"
  print -r -- "folder_state=$fstate"
  print -r -- "folder_message=$fmessage"
}

use_source() {
  local what="${1:-}" dir="${2:-}" pak fstate fmessage
  [[ -z "$(busy_step)" ]] || die "a step runs already ($(busy_step)): wait for it"
  q1_running && die "ezQuake runs: quit it first"
  case "$what" in
    none)
      rm -f "$SOURCE_FILE"
      say "the choice is forgotten; the files stay" ;;
    free)
      need_base
      full_out
      choose free
      say "the shareware episode with nQuake's maps: $NQ" ;;
    steam)
      [[ "$(steam_state)" == found ]] || die "Steam's Quake is not in the bottle, or Steam is still at it ($(steam_state))"
      pak="$(find_pak1 "$STEAM_QUAKE_DIR")"
      keep_pak1 "$pak" || die "$pak is not the registered game's pak1.pak"
      need_base
      full_in
      choose steam
      say "the whole game, from Steam's Quake: $NQ" ;;
    folder)
      [[ -n "$dir" ]] || die "usage: q1.zsh use folder <dir>"
      dir="${dir:A}"
      set_note folder "$dir"
      look_at_folder "$dir"
      set_note folder_message "$fmessage"
      [[ -n "$pak" ]] || die "no pak1.pak in $dir or its id1"
      [[ "$fstate" == ok ]] && keep_pak1 "$pak" || die "$pak is not the registered game's pak1.pak (it has no maps/e2m1.bsp)"
      set_note imported_from "$dir"
      need_base
      full_in
      choose folder
      say "the whole game, from $pak: $NQ" ;;
    *) die "usage: q1.zsh use steam | use folder <dir> | use free | use none" ;;
  esac
}

# mouse: Quake Live's mouse and view in ezQuake, at every start. ezQuake takes the command line's
# +set before its saved config and saves what the player changed, so the values are a config of
# their own that nQuake's autoexec.cfg (run at every start, after the saved config) executes last.
# Equal numbers are equal turning: ezQuake's raw input (in_raw 1) and the engine's Wine both take
# the deltas of GameController's GCMouse, and ezQuake multiplies them by sensitivity and m_yaw and
# nothing else (in_sdl2.c). The zoom is ezQuake's +zoom with patches/ezquake/0005: scr_zoomfov, and
# scr_zoomsensitivity as Quake Live's cgame computes it (docs/games/q1.md).
mouse() {
  local cfg="$NQ/qw/quakelive-mouse.cfg" auto="$NQ/qw/autoexec.cfg"
  [[ -f "$auto" ]] || die "no game folder yet: scripts/q1.zsh data"
  print -r -- "// Written by scripts/q1.zsh (mouse): Quake Live's mouse and view, the base for every Quake here.
// Executed last by autoexec.cfg at every start, so it holds over the saved config.
sensitivity \"$QL_SENSITIVITY\"
m_yaw \"$QL_M_YAW\"
m_pitch \"$QL_M_PITCH\"
m_accel \"0\"
m_filter \"0\"
in_raw \"1\"
fov \"$QL_FOV\"
default_fov \"$QL_FOV\"
// +zoom: Quake Live's cg_zoomfov, and its cg_zoomSensitivity (the mouse scaled by the ratio of the
// two vertical fields of view)
scr_zoomfov \"$QL_ZOOMFOV\"
scr_zoomsensitivity \"$QL_ZOOMSENSITIVITY\"" >"$cfg"
  if ! grep -q '^exec quakelive-mouse.cfg' "$auto"; then
    [[ -f "$auto.nquake" ]] || cp "$auto" "$auto.nquake"
    printf '\r\n// the mouse and the view of Quake Live, last (scripts/q1.zsh mouse)\r\nexec quakelive-mouse.cfg\r\n' >>"$auto"
  fi
  say "Quake Live's mouse is in $cfg: sensitivity $QL_SENSITIVITY, m_yaw $QL_M_YAW, fov $QL_FOV, zoom fov $QL_ZOOMFOV"
}

# ---- run ----

need_app() { [[ -x "$APP/Contents/MacOS/quake" ]] || die "ezQuake is not built: scripts/q1.zsh build"; }
need_data() { [[ -f "$NQ/id1/pak0.pak" ]] || die "no game data: scripts/q1.zsh data"; }

# what the settings add to ezQuake's arguments
game_args() {
  local args=()
  [[ -z "${Q1_MAP:-}" ]] || args+=(+map "$Q1_MAP")
  print -r -- $args
}

rotate_logs() {
  local f
  mkdir -p "$LOGS"
  for f in "$Q1_LOG" "$Q1_GLMT_LOG"; do
    [[ ! -s "$f" ]] || mv -f "$f" "$f.1"
    : >"$f"
  done
}

launch() {
  [[ "${Q1_SPACE:-1}" == 1 ]] || export SDL_VIDEO_MAC_FULLSCREEN_SPACES=0
  export GLMT_LOG="$Q1_GLMT_LOG"
  # (the launcher's own default is fullscreen at the display's pixels)
  if [[ -n "${Q1_WINDOW:-}" ]]; then
    [[ "$Q1_WINDOW" == <->x<-> ]] || die "Q1_WINDOW is WIDTHxHEIGHT"
    export Q1_VIDEO="+set vid_fullscreen 0 +set vid_win_width ${Q1_WINDOW%x*} +set vid_win_height ${Q1_WINDOW#*x}"
  fi
  # Through Launch Services (open), not by the launcher's path: macOS takes a process for a game
  # (Game Mode) only when the bundle is started that way. A program started with open does not get
  # this shell's environment, so what is set here is handed over name by name.
  # The folders go with it: the bundle's own are those of its build, and this start is on the
  # folders this script was given.
  local name env=(--env "QOM_GAME_DIR=$Q1" --env "QOM_LOGS=$LOGS") args=($(game_args) "$@")
  for name in GLMT_LOG GLMT_PRESENT GLMT_BACKEND GLMT_STATS GLMT_DEBUG GLMT_TRACE GLMT_FLIP_TRACE GLMT_PROFILE \
              SDL_VIDEO_MAC_FULLSCREEN_SPACES Q1_VIDEO; do
    [[ -z "${(P)name:-}" ]] || env+=(--env "$name=${(P)name}")
  done
  if (( $#args )); then
    open -n "$APP" $env --args $args
  else
    open -n "$APP" $env
  fi
}

follow_logs() {
  say "following $Q1_GLMT_LOG and $Q1_LOG (Ctrl-C ends this, not the game)"
  touch "$Q1_GLMT_LOG" "$Q1_LOG"
  exec tail -n +1 -F "$Q1_GLMT_LOG" "$Q1_LOG"
}

# A map for a few seconds on the Metal backend without a window (glmt's host: GLMT_SDL_OFFSCREEN),
# and ezQuake's own screenshot of it. What it shows is what glmt drew: the picture is read back
# through glReadPixels.
check() {
  local map="${Q1_MAP:-dm6}" out="$LOGS/q1-check.png" bin="${Q1_CHECK_BIN:-$APP/Contents/MacOS/ezQuake}" secs="${Q1_CHECK_SECONDS:-14}"
  local shot
  [[ -n "${Q1_CHECK_BIN:-}" ]] || { mac_only; need_app; }
  need_data
  q1_running && die "ezQuake runs: scripts/q1.zsh stop first"
  need_idle "the check"
  mkdir -p "$LOGS"
  rm -f "$NQ"/**/q1check.png(N) "$out" "$LOGS/q1-check-glmt.log"
  # ezQuake runs f_spawn when the player is in the map: 300 frames later, a screenshot
  print -r -- 'alias q1w10 "wait;wait;wait;wait;wait;wait;wait;wait;wait;wait"
alias q1w100 "q1w10;q1w10;q1w10;q1w10;q1w10;q1w10;q1w10;q1w10;q1w10;q1w10"
alias f_spawn "'"${Q1_CHECK_AT_SPAWN:-echo}"';q1w100;q1w100;q1w100;screenshot q1check"
alias f_demomatchstart "q1w100;q1w100;q1w100;q1w100;q1w100;q1w100;q1w100;q1w100;screenshot q1check"' >"$NQ/qw/q1check.cfg"
  # a map of a local game, or one of nQuake's recorded matches (Q1_DEMO, a file in qw/matchinfo/demos):
  # a match has players, weapons and effects in the picture, a fresh local game has none
  local start=(+map "$map")
  [[ -z "${Q1_DEMO:-}" ]] || { start=(+playdemo "matchinfo/demos/$Q1_DEMO"); map="$Q1_DEMO"; }
  # or a server, as a spectator (Q1_CONNECT=host:port): the network on this Mac, and whether the
  # server takes a client with this data
  [[ -z "${Q1_CONNECT:-}" ]] || { start=(+spectator 1 +connect "$Q1_CONNECT"); map="$Q1_CONNECT (as a spectator)"; }
  say "$secs seconds of $map on ${GLMT_BACKEND:-Metal}, without a window"
  # (No sound device is opened, and the player's config is not saved. The time is the map's load
  # and some hundred frames.)
  ( SDL_VIDEODRIVER=dummy SDL_AUDIODRIVER=dummy GLMT_SDL_OFFSCREEN=1 GLMT_DEBUG=1 GLMT_STATS=200 GLMT_PRESENT=tear \
      GLMT_PROGRAM=ezquake GLMT_LOG="$LOGS/q1-check-glmt.log" \
      "$bin" -basedir "$NQ" -nohome -nosound \
      +set vid_fullscreen 0 +set vid_win_width 1280 +set vid_win_height 720 +set sshot_format png \
      +set cfg_save_onquit 0 ${=Q1_CHECK_ARGS:-} +exec q1check.cfg $start >"$LOGS/q1-check.log" 2>&1 &
    pid=$!
    sleep "$secs"
    kill "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null ) || true
  rm -f "$NQ/qw/q1check.cfg"
  shot=("$NQ"/**/q1check.png(N))
  if (( $#shot )); then
    mv "${shot[1]}" "$out"
    say "the screenshot: $out"
  else
    say "no screenshot was written: $LOGS/q1-check.log has ezQuake's output"
  fi
  say "glmt's log of it: $LOGS/q1-check-glmt.log"
  grep -E 'backend|program "|fps|rror|not supported|not known|without an implementation' "$LOGS/q1-check-glmt.log" | sort | uniq -c | sort -rn | head -14 | sed 's/^/[q1]   /' || true
}

case "${1:-}" in
  setup)
    build
    data
    say "next: scripts/q1.zsh play (or a double click on $APP)" ;;
  build) build ;;
  bundle) bundle_into "${2:-}" ;;
  data) data ;;
  pak1) pak1 "${2:-}" ;;
  source) source_status ;;
  use) use_source "${2:-}" "${3:-}" ;;
  mouse)
    q1_running && die "ezQuake runs, and it saves its config when it ends: scripts/q1.zsh stop first"
    mouse ;;
  play)
    mac_only; need_app; need_data
    q1_running && die "ezQuake runs already"
    shift
    rotate_logs
    launch "$@"
    say "ezQuake is starting (logs: scripts/q1.zsh logs)" ;;
  debug)
    mac_only; need_app; need_data
    q1_running && die "ezQuake runs already: scripts/q1.zsh stop first"
    mode="${2:-}"
    [[ -z "$mode" || "$mode" == null ]] || die "usage: q1.zsh debug [null]"
    export GLMT_DEBUG=1 GLMT_STATS="${GLMT_STATS:-250}" GLMT_TRACE="${GLMT_TRACE:-30 400 1500 6000}"
    [[ "$mode" != null ]] || export GLMT_BACKEND=null
    rotate_logs
    launch
    say "ezQuake is starting in debug${mode:+ ($mode)}"
    follow_logs ;;
  nquake-list) nquake_list "${2:-}" ;;
  check) if [[ "${2:-}" == folder ]]; then check_folder "${3:-}"; else check; fi ;;
  bundle-conf) bundle_conf "${2:-}" ;;   # the launcher.conf a build would write (the tests read it); window: with the first-start window
  bundle-window) put_firststart "${2:?usage: q1.zsh bundle-window <bundle>}" || die "no built first-start window (Q1_FIRSTSTART=<its build folder>)" ;;
  logs) follow_logs ;;
  stop)
    pids=($(q1_pids))
    (( $#pids )) || { say "ezQuake does not run"; exit 0; }
    kill $pids
    say "ezQuake is told to end" ;;
  status)
    [[ -f "$Q1_GLMT/libglmt.dylib" ]] && say "glmt for ezQuake: built ($(sha256_of "$Q1_GLMT/libglmt.dylib" | cut -c1-12))" || say "glmt for ezQuake: not built (scripts/q1.zsh build)"
    [[ -f "$Q1_SDL/.q1-stamp" ]] && say "SDL2: $SDL2_VERSION, static, without OpenGL" || say "SDL2: not built"
    [[ -x "$APP/Contents/MacOS/ezQuake" ]] && say "ezQuake $EZQUAKE_VERSION: $APP" || say "ezQuake: not built (scripts/q1.zsh build)"
    if [[ -f "$NQ/id1/pak0.pak" ]]; then
      say "game folder: $NQ"
      [[ -f "$NQ/id1/pak1.pak" ]] && say "data: registered (pak0.pak and pak1.pak)" || say "data: shareware pak0.pak with nQuake's GPL maps (no pak1.pak)"
    else
      say "game folder: none (scripts/q1.zsh data)"
    fi
    [[ -d "$STEAM_QUAKE_DIR" ]] && say "Steam's Quake: installed in the scripts' bottle (scripts/q1.zsh pak1 takes its pak1.pak)" || say "Steam's Quake: not installed in the scripts' bottle"
    q1_running && say "ezQuake: running" || say "ezQuake: not running" ;;
  *) die "usage: q1.zsh setup | build | data | pak1 [path] | source | use steam|folder <dir>|free|none | mouse | play [args] | debug [null] | bundle <Name.app> | check | check folder <dir> | bundle-conf [window] | bundle-window <bundle> | logs | stop | status" ;;
esac
