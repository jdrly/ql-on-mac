#!/bin/zsh
# Quake 4's own copy of the engine, with Wine's opengl32 built from patches/wine plus
# patches/wine-q4 (0005: a batching table for id Tech 4, chosen by the program's name), and
# with the Mac driver built from the same patches (0006: DirectInput on the mouse's own counts
# with WINE_GLMT_RAW_MOUSE=1, the pointer held at the middle of the window with
# WINE_GLMT_HOLD_POINTER=1) and the
# audio driver (0007: no capture devices with WINE_COREAUDIO_NO_CAPTURE=1).
#
# Nothing of Quake Live's is touched: the engine it plays on (work/engine), the source and the
# build folder its pair was made in, and the staged files all stay as they are. This script has
# its own source tree, build folder and engine under work/q4/:
#   work/q4/src/wine-engine   the engine's commit with every patch of both folders
#   work/q4/build/wine        configured and built here (the first time: configure and Wine's
#                             import libraries, several minutes)
#   work/q4/engine            a copy of work/engine (an APFS clone: no space until files differ)
#                             with the new pair in place of the old
# A session uses it with QL_ENGINE=<work>/q4/engine (scripts/common.zsh); the bottle is the same.
#
#   scripts/q4-engine.zsh build     compile the pair and put it into work/q4/engine. Starts no Wine
#   scripts/q4-engine.zsh status
#
# Compiling on the Mac: only while no game runs, and under the build lock.
set -euo pipefail
here="${0:A:h}"
unset QL_ENGINE   # (this script works from the engine the others use, and makes the copy)
source "$here/common.zsh"
mac_only
need_engine

Q4W="$WORK/q4"
Q4_ENGINE="$Q4W/engine"
q4so="$Q4_ENGINE/lib/wine/aarch64-unix/opengl32.so" q4dll="$Q4_ENGINE/lib/wine/i386-windows/opengl32.dll"
has_table() { [[ -f "$1" ]] && grep -q -a 'WINE_GLMT_BATCH_IDTECH4' "$1"; }
has_hold() { [[ -f "$1" ]] && grep -q -a 'WINE_GLMT_RAW_MOUSE' "$1" && grep -q -a 'WINE_GLMT_RECENTER_POINTER' "$1"; }
q4mac="$Q4_ENGINE/lib/wine/aarch64-unix/winemac.so"
q4audio="$Q4_ENGINE/lib/wine/aarch64-unix/winecoreaudio.so"

case "${1:-}" in
  build)
    bottle_running && die "a Wine session of the bottle runs: end it first"
    [[ -x "$WORK/toolchains/llvm-mingw/bin/i686-w64-mingw32-clang" && -d "$WORK/src/wine-engine/.git" ]] ||
      die "no toolchain or no Wine source in $WORK: scripts/opengl32.zsh build makes both (Quake Live's pair)"
    # Nothing to do when the copy was built from these very patches at this commit: a build
    # leaves different files each time (the DLL carries its build time, the libraries a new
    # signature), and twice on 2026-11-23 the first start after a rebuilt copy stalled in Steam.
    stamp="$ENGINE_WINE $(cat "$ROOT"/patches/wine/*.patch "$ROOT"/patches/wine-q4/*.patch | shasum -a 256 | cut -c1-16)"
    if [[ "${Q4_ENGINE_FORCE:-0}" != 1 && -f "$Q4_ENGINE/.q4-built-from" && "$(<"$Q4_ENGINE/.q4-built-from")" == "$stamp" ]] &&
       has_table "$q4so" && has_hold "$q4mac" && [[ -f "$q4dll" ]]; then
      say "Quake 4's engine copy is built from these patches already: left as it is (Q4_ENGINE_FORCE=1 builds it again)"
      say "Quake Live's engine is as it was: opengl32.so ($(sha256_of "$UNIX_DIR/opengl32.so" | cut -c1-12)), winemac.so ($(sha256_of "$UNIX_DIR/winemac.so" | cut -c1-12)), winecoreaudio.so ($(sha256_of "$UNIX_DIR/winecoreaudio.so" | cut -c1-12))"
      exit 0
    fi
    export MINGW_DIR="$WORK/toolchains/llvm-mingw" SRC="$Q4W/src/wine-engine" BUILD="$Q4W/build/wine"
    export MACOSX_DEPLOYMENT_TARGET=26.4 WINE_SHALLOW=1
    without=()
    for f in gnutls sdl2-compat; do brew list --versions $f >/dev/null 2>&1 || without+=(${f%2-compat}); done
    export WINE_WITHOUT="$without"
    log="$LOGS/q4-engine.log"
    mkdir -p "$LOGS" "$Q4W/src" "$Q4W/patches"
    : >"$log"
    run() {
      local what=$1; shift
      say "$what"
      print -r -- "=== $(date '+%F %T') $what: $*" >>"$log"
      "$@" >>"$log" 2>&1 || { tail -40 "$log" >&2; die "$what failed: the whole output is in $log"; }
    }
    # the source: the engine's commit, fetched from the tree Quake Live's pair was built from
    if [[ "$(git -C "$SRC" rev-parse HEAD 2>/dev/null)" != "$ENGINE_WINE" ]]; then
      rm -rf "$SRC"
      mkdir -p "$SRC"
      git -C "$SRC" init --quiet
      run "fetching Wine's source at the engine's commit from $WORK/src/wine-engine" \
        git -C "$SRC" fetch --quiet --depth 1 "$WORK/src/wine-engine" "$ENGINE_WINE"
      git -C "$SRC" checkout --quiet --detach FETCH_HEAD
    fi
    # both patch folders as one, in the order of their numbers
    rm -f "$Q4W/patches"/*.patch(N)
    cp "$ROOT"/patches/wine/*.patch "$ROOT"/patches/wine-q4/*.patch "$Q4W/patches/"
    run "applying patches/wine and patches/wine-q4" "$ROOT/ci/wine.zsh" prepare "$ENGINE_WINE" "$Q4W/patches"
    [[ -f "$BUILD/Makefile" ]] || run "configuring Wine (a few minutes${WINE_WITHOUT:+; without $WINE_WITHOUT})" "$ROOT/ci/wine.zsh" configure
    run "compiling opengl32.so and the 32-bit opengl32.dll (the first time Wine's import libraries too)" "$ROOT/ci/wine.zsh" opengl32
    so="$BUILD/dlls/opengl32/opengl32.so" dll="$BUILD/dlls/opengl32/i386-windows/opengl32.dll"
    has_table "$so" || die "$so has no table for id Tech 4: patch 0005 did not build in"
    # the Mac driver with patch 0006 (DirectInput on the mouse's own counts; the pointer held)
    run "compiling winemac.so (and win32u.so, which is not installed from here)" "$ROOT/ci/wine.zsh" build
    mac="$BUILD/dlls/winemac.drv/winemac.so"
    has_hold "$mac" || die "$mac has no raw mouse moves or no held pointer: patch 0006 did not build in"
    # the audio driver with patch 0007 (no capture endpoints with WINE_COREAUDIO_NO_CAPTURE=1)
    run "compiling winecoreaudio.so" make -C "$BUILD" -j"$(sysctl -n hw.ncpu)" dlls/winecoreaudio.drv/winecoreaudio.so
    audio="$BUILD/dlls/winecoreaudio.drv/winecoreaudio.so"
    [[ "$(lipo -archs "$audio")" == arm64 ]] && grep -q -a 'WINE_COREAUDIO_NO_CAPTURE' "$audio" ||
      die "$audio is not arm64 or has no switch for capture: patch 0007 did not build in"
    # the engine's copy, and the pair into it
    if [[ ! -x "$Q4_ENGINE/bin/wine" ]]; then
      run "copying the engine to $Q4_ENGINE (an APFS clone)" cp -c -R -p "$ENGINE" "$Q4_ENGINE"
    fi
    [[ -f "$q4so" && -f "$q4dll" ]] || die "the engine's copy has no opengl32 pair: $Q4_ENGINE"
    # what the scripts put into the engine (the patched Mac driver, win32u, glmt) follows the
    # engine: a copy made earlier would keep older ones
    for f in win32u.so libglmt.dylib; do
      [[ ! -f "$UNIX_DIR/$f" ]] || cmp -s "$UNIX_DIR/$f" "$Q4_ENGINE/lib/wine/aarch64-unix/$f" || cp -p "$UNIX_DIR/$f" "$Q4_ENGINE/lib/wine/aarch64-unix/$f"
    done
    # the copy's own Mac driver (Quake Live's engine keeps its own: its hash is printed below)
    cp -f "$mac" "$q4mac.new"
    xattr -d com.apple.quarantine "$q4mac.new" 2>/dev/null || true
    codesign --force --sign - "$q4mac.new" 2>/dev/null
    mv -f "$q4mac.new" "$q4mac"
    # and its own audio driver (the engine's stays beside it as winecoreaudio.so.stock)
    [[ -f "$q4audio.stock" ]] || cp -p "$q4audio" "$q4audio.stock"
    cp -f "$audio" "$q4audio.new"
    xattr -d com.apple.quarantine "$q4audio.new" 2>/dev/null || true
    codesign --force --sign - "$q4audio.new" 2>/dev/null
    mv -f "$q4audio.new" "$q4audio"
    cp -f "$so" "$q4so.new"
    xattr -d com.apple.quarantine "$q4so.new" 2>/dev/null || true
    codesign --force --sign - "$q4so.new" 2>/dev/null
    cp -f "$dll" "$q4dll.new"
    mv -f "$q4so.new" "$q4so"
    mv -f "$q4dll.new" "$q4dll"
    print -r -- "$stamp" >"$Q4_ENGINE/.q4-built-from"
    say "Quake 4's engine: $Q4_ENGINE, opengl32.so ($(sha256_of "$q4so" | cut -c1-12)) and opengl32.dll ($(sha256_of "$q4dll" | cut -c1-12))"
    say "Quake 4's Mac driver: winemac.so ($(sha256_of "$q4mac" | cut -c1-12)), with the raw mouse moves and the hold (two settings); its audio driver: winecoreaudio.so ($(sha256_of "$q4audio" | cut -c1-12)), with the switch for no capture devices"
    say "Quake Live's engine is as it was: opengl32.so ($(sha256_of "$UNIX_DIR/opengl32.so" | cut -c1-12)), winemac.so ($(sha256_of "$UNIX_DIR/winemac.so" | cut -c1-12)), winecoreaudio.so ($(sha256_of "$UNIX_DIR/winecoreaudio.so" | cut -c1-12))" ;;
  status)
    if has_table "$q4so"; then say "Quake 4's engine: $Q4_ENGINE, with the batching table for id Tech 4 ($(sha256_of "$q4so" | cut -c1-12), $(sha256_of "$q4dll" | cut -c1-12))"
    elif [[ -x "$Q4_ENGINE/bin/wine" ]]; then say "Quake 4's engine: $Q4_ENGINE, without the table (scripts/q4-engine.zsh build)"
    else say "Quake 4's engine: none (scripts/q4-engine.zsh build)"
    fi
    has_hold "$q4mac" && say "Quake 4's Mac driver: winemac.so ($(sha256_of "$q4mac" | cut -c1-12)), with the raw mouse moves and the hold (two settings)" ||
      say "Quake 4's Mac driver: without patch 0006 ( scripts/q4-engine.zsh build)"
    say "Quake Live's engine: $ENGINE, opengl32.so ($(sha256_of "$UNIX_DIR/opengl32.so" | cut -c1-12)), winemac.so ($(sha256_of "$UNIX_DIR/winemac.so" | cut -c1-12))" ;;
  *) die "usage: q4-engine.zsh build | status" ;;
esac
