#!/bin/zsh
# The engine's components, built once for every game: Wine's Mac driver, win32u, the opengl32
# pair and the audio driver from patches/wine and patches/wine-q4 as one set, and glmt. They are
# staged as a folder (the six files, SERIAL, STAMP) that an app carries and that goes into an
# engine. scripts/platform.zsh has the list and what each file must hold.
#
#   scripts/engine.zsh build      compile and stage in <work>/components. Starts nothing of Wine.
#                                 The first time: the toolchain and Wine's source are fetched,
#                                 a Wine tree is configured, minutes on every core
#   scripts/engine.zsh install    the engine (unpacked from its pinned archive if it is not
#                                 there) with the staged components in it. Not under a session.
#                                 An engine that has Quake Live's files from the other
#                                 scripts (glmt in it, and no components record) is refused:
#                                 that is the engine a checkout plays on. ENGINE_REPLACE=1
#                                 says that it is meant
#   scripts/engine.zsh status     what is staged and what the engine has
#   scripts/engine.zsh check      whether the staged set may go into an app that is released:
#                                 whole, with this tree's serial, built from this tree's sources
#                                 at a commit (no changes on top), every file the one its STAMP
#                                 names, stripped, signed, and none naming a folder of a Mac.
#                                 A line for each, exit 1 if one does not hold
#
# It works in a work folder like every script here (QL_WORK, default work/), in folders of its
# own there: src/wine-all, build/wine-all, components. The scripts that build Quake Live's
# files (build-winemac.zsh, opengl32.zsh) and Quake 4's engine copy (q4-engine.zsh) and what
# they made are not touched by build. install writes into the work folder's engine, the one
# those scripts install into too: see its refusal above.
#
#   ENGINE_MINGW=/dir            an unpacked llvm-mingw to use (default: <work>/toolchains/llvm-mingw,
#                                downloaded by its pin if it is not there)
#   ENGINE_WINE_FROM=/dir|url    where Wine's source at the engine's commit is fetched from
#                                (default: github.com/jdrly/wine; a local clone that has the
#                                commit saves the download)
#   ENGINE_INTO=/abs/dir         install: the engine goes there and not into <work>/engine. In a
#                                checkout that plays Quake Live from work/engine:
#                                ENGINE_INTO=<work>/all/engine, where scripts/q4.zsh looks first
#   ENGINE_FORCE=1               build although nothing changed since the staged set
#   ENGINE_GLMT_CHECKS=0         leave out glmt's pixel checks (they need this Mac's GPU)
#
# Compiling on the Mac: only while no game runs, and under the build lock.
set -euo pipefail
here="${0:A:h}"
source "$here/platform.zsh"
mac_only

# What Mach9's release build and scripts/build-winemac.zsh use
LLVM_MINGW_VERSION=20261104
LLVM_MINGW_SHA256=66cbd5178c4a71b0d473e68ede172f8eb7d15d023e67f39201d0a69e21f6bf3c
LLVM_MINGW_FILE="llvm-mingw-$LLVM_MINGW_VERSION-ucrt-macos-universal.tar.xz"
LLVM_MINGW_URL="https://github.com/mstorsjo/llvm-mingw/releases/download/$LLVM_MINGW_VERSION/$LLVM_MINGW_FILE"

OUT="$WORK/components"
MINGW_DIR="${ENGINE_MINGW:-$WORK/toolchains/llvm-mingw}"
SRC="$WORK/src/wine-all" BUILD="$WORK/build/wine-all"
log="$LOGS/engine-build.log"
# Wine's build gets its variables for its own commands only: glmt's Makefile reads BUILD too
# (its build folder), and with BUILD exported the library went into Wine's tree (2026-11-24).
wine_env=()
in_wine() { env MINGW_DIR="$MINGW_DIR" SRC="$SRC" BUILD="$BUILD" MACOSX_DEPLOYMENT_TARGET=26.4 WINE_SHALLOW=1 "${wine_env[@]}" "$@"; }

run() { # <what> <command...>: the output to the log; on failure the log's end here
  local what=$1; shift
  say "$what"
  print -r -- "=== $(date '+%F %T') $what: $*" >>"$log"
  "$@" >>"$log" 2>&1 || { tail -40 "$log" >&2; die "$what failed: the whole output is in $log"; }
}
# what a set is built from: the engine's commit, every patch, glmt's sources, the build scripts
source_stamp() {
  { print -r -- "$ENGINE_WINE $QOM_COMPONENTS_SERIAL"
    cat "$ROOT"/patches/wine/*.patch "$ROOT"/patches/wine-q4/*.patch "$ROOT/ci/wine.zsh" "$here/engine.zsh"
    find "$ROOT/glmt/src" "$ROOT/glmt/include" "$ROOT/glmt/Makefile" -type f 2>/dev/null | LC_ALL=C sort | xargs cat
  } | shasum -a 256 | cut -d' ' -f1
}

build() {
  local stamp=$(source_stamp) f without=() missing=()
  if [[ "${ENGINE_FORCE:-0}" != 1 && "$(cat "$OUT/.built-from" 2>/dev/null)" == "$stamp" && -z "$(components_missing "$OUT")" ]]; then
    say "the components are staged and current (serial $(<"$OUT/SERIAL")): $OUT"
    return 0
  fi
  xcrun --find clang >/dev/null 2>&1 || die "no Xcode command line tools: xcode-select --install"
  command -v brew >/dev/null || die "no Homebrew (https://brew.sh): Wine's configure needs its bison, freetype and pkgconf"
  for f in bison freetype pkgconf; do brew list --versions $f >/dev/null 2>&1 || missing+=($f); done
  (( ${#missing} == 0 )) || die "Homebrew lacks: $missing. Run: brew install $missing"
  for f in gnutls sdl2-compat; do brew list --versions $f >/dev/null 2>&1 || without+=(${f%2-compat}); done
  wine_env=("WINE_WITHOUT=$without")
  mkdir -p "$LOGS" "$DOWNLOADS" "$WORK/src" "$WORK/patches-all"
  : >"$log"

  # glmt: the tests, the library, the shader check, the pixel checks of every game's path
  if [[ "${ENGINE_GLMT_CHECKS:-1}" == 1 ]]; then
    run "glmt: the tests, the library, the shader check, the pixel checks" \
      zsh -c 'make -C "$1/glmt" BUILD=build test all && make -C "$1/glmt" BUILD=build shadercheck smoke progcheck smoke4' _ "$ROOT"
  else
    run "glmt: the tests and the library (no pixel checks)" make -C "$ROOT/glmt" BUILD=build test all
  fi
  grep -E 'checks,|pixel checks|^FAIL' "$log" || true

  if [[ ! -x "$MINGW_DIR/bin/i686-w64-mingw32-clang" ]]; then
    [[ -z "${ENGINE_MINGW:-}" ]] || die "no llvm-mingw in $ENGINE_MINGW"
    f="$DOWNLOADS/$LLVM_MINGW_FILE"
    if [[ "$(sha256_of "$f")" != "$LLVM_MINGW_SHA256" ]]; then
      run "downloading llvm-mingw $LLVM_MINGW_VERSION (the compiler for Wine's Windows side)" curl -fL --retry 3 -o "$f.part" "$LLVM_MINGW_URL"
      [[ "$(sha256_of "$f.part")" == "$LLVM_MINGW_SHA256" ]] || die "the download's sha256 is not $LLVM_MINGW_SHA256: $f.part"
      mv -f "$f.part" "$f"
    fi
    rm -rf "$MINGW_DIR"
    mkdir -p "$MINGW_DIR"
    run "unpacking llvm-mingw" tar -xf "$f" -C "$MINGW_DIR" --strip-components 1
    xattr -dr com.apple.quarantine "$MINGW_DIR" 2>/dev/null || true
  fi
  if [[ "$(git -C "$SRC" rev-parse HEAD 2>/dev/null)" != "$ENGINE_WINE" ]]; then
    rm -rf "$SRC"
    mkdir -p "$SRC"
    git -C "$SRC" init --quiet
    run "fetching Wine's source at the engine's commit ($ENGINE_WINE[1,11])" \
      git -C "$SRC" fetch --quiet --depth 1 "${ENGINE_WINE_FROM:-https://github.com/jdrly/wine}" "$ENGINE_WINE"
    git -C "$SRC" checkout --quiet --detach FETCH_HEAD
  fi
  # both patch folders as one set, in the order of their numbers
  rm -f "$WORK/patches-all"/*.patch(N)
  cp "$ROOT"/patches/wine/*.patch "$ROOT"/patches/wine-q4/*.patch "$WORK/patches-all/"
  run "applying patches/wine and patches/wine-q4" in_wine "$ROOT/ci/wine.zsh" prepare "$ENGINE_WINE" "$WORK/patches-all"
  [[ -f "$BUILD/Makefile" ]] || run "configuring Wine (a few minutes${without:+; without $without})" in_wine "$ROOT/ci/wine.zsh" configure
  run "compiling winemac.so and win32u.so" in_wine "$ROOT/ci/wine.zsh" build
  # The 32-bit DLL's sources are compiled under the name "wine", not this folder's: __FILE__
  # would otherwise put the build folder into the DLL (a critical section's name in wgl.c
  # does, and stripping does not take that out). Its objects are made anew each time, so that
  # none from a build without the flag stays.
  f=$(sed -n 's/^i386_CFLAGS = //p' "$BUILD/Makefile" | head -1)
  rm -f "$BUILD"/dlls/opengl32/i386-windows/*.o(N)
  run "compiling the 32-bit opengl32.dll (the first time Wine's import libraries too)" in_wine make -C "$BUILD" -j"$(sysctl -n hw.ncpu)" \
    dlls/opengl32/i386-windows/opengl32.dll "i386_CFLAGS=${f:--g -O2} -ffile-prefix-map=$SRC=wine"
  run "compiling opengl32.so" in_wine "$ROOT/ci/wine.zsh" opengl32
  run "compiling winecoreaudio.so" in_wine make -C "$BUILD" -j"$(sysctl -n hw.ncpu)" dlls/winecoreaudio.drv/winecoreaudio.so

  rm -rf "$OUT.new"
  mkdir -p "$OUT.new"
  cp -f "$BUILD/dlls/winemac.drv/winemac.so" "$BUILD/dlls/win32u/win32u.so" "$BUILD/dlls/opengl32/opengl32.so" \
    "$BUILD/dlls/winecoreaudio.drv/winecoreaudio.so" "$BUILD/dlls/opengl32/i386-windows/opengl32.dll" \
    "$ROOT/glmt/build/libglmt.dylib" "$OUT.new/"
  # The DLL as Wine's build leaves it has debug information that names this folder (5.9 MB
  # against the engine's 1.2). Stripped as Wine's own install does it: strip, then winebuild
  # writes the mark of a built-in DLL again, which strip takes out. If that does not give a
  # built-in DLL, the unstripped one is staged and it is said.
  f="$OUT.new/opengl32.dll"
  cp -f "$f" "$f.unstripped"
  if "$MINGW_DIR/bin/llvm-strip" --strip-debug "$f" >>"$log" 2>&1 && "$BUILD/tools/winebuild/winebuild" --builtin "$f" >>"$log" 2>&1 &&
     LC_ALL=C grep -q -a 'Wine builtin DLL' "$f" && [[ "$(file -b "$f")" == *PE32\ executable*386* ]]; then
    rm -f "$f.unstripped"
  else
    mv -f "$f.unstripped" "$f"
    say "WARNING: opengl32.dll is staged unstripped (strip or winebuild --builtin failed: $log)"
  fi
  # The Mach-O files as the linker leaves them list every source and object file by its path
  # (the debug map in the symbol table: `strings` does not show it, grep -a does). Their debug
  # symbols go; the files are signed anew, ad hoc, as they are again when they go into an engine.
  for f in $COMPONENT_UNIX; do
    strip -S "$OUT.new/$f" >>"$log" 2>&1 || die "strip -S $f failed: $log"
    codesign --force --sign - "$OUT.new/$f" >>"$log" 2>&1 || die "$f could not be signed: $log"
  done
  # no file of the set may name a folder of this Mac: they go into an app
  for f in $COMPONENT_UNIX $COMPONENT_PE32; do
    ! LC_ALL=C grep -q -a -F -e "$WORK" -e "$ROOT" -e "$HOME" -e /Users/ -e /private/tmp/ -- "$OUT.new/$f" ||
      die "$f names a folder of this Mac ($(LC_ALL=C grep -a -o -E '[[:print:]]{0,40}(/Users/|/private/tmp/|/tmp/)[[:print:]]{0,60}' "$OUT.new/$f" | head -2 | tr '\n' ' ')): left in $OUT.new"
  done
  say "opengl32.dll: $(wc -c <"$OUT.new/opengl32.dll" | tr -d ' ') bytes; no file of the set names a folder of this Mac"
  for f in $COMPONENT_UNIX; do
    [[ "$(lipo -archs "$OUT.new/$f" 2>/dev/null)" == *arm64* ]] || die "$f is not an arm64 Mach-O file"
  done
  [[ "$(file -b "$OUT.new/opengl32.dll")" == *PE32\ executable*386* ]] || die "opengl32.dll is not a 32-bit Windows DLL"
  print -r -- "$QOM_COMPONENTS_SERIAL" >"$OUT.new/SERIAL"
  f=$(git -C "$ROOT" rev-parse HEAD 2>/dev/null || print unknown)
  [[ -z "$(git -C "$ROOT" status --porcelain -- glmt patches ci scripts 2>/dev/null)" ]] || f="$f with changes"
  {
    print -r -- "commit $f"
    print -r -- "engine $ENGINE_NAME wine $ENGINE_WINE"
    for f in $COMPONENT_UNIX $COMPONENT_PE32; do print -r -- "$(sha256_of "$OUT.new/$f")  $f"; done
  } >"$OUT.new/STAMP"
  f=$(components_missing "$OUT.new")
  [[ -z "$f" ]] || die "the built set is not whole: $f (left in $OUT.new)"
  print -r -- "$stamp" >"$OUT.new/.built-from"
  rm -rf "$OUT"
  mv "$OUT.new" "$OUT"
  say "staged in $OUT (serial $QOM_COMPONENTS_SERIAL):"
  cat "$OUT/STAMP"
}

install() {
  local what archive="$DOWNLOADS/${ENGINE_URL:t}"
  if [[ -n "${ENGINE_INTO:-}" ]]; then
    [[ "$ENGINE_INTO" == /* ]] || die "ENGINE_INTO must be an absolute path"
    ENGINE="$ENGINE_INTO" UNIX_DIR="$ENGINE_INTO/lib/wine/aarch64-unix" PE32_DIR="$ENGINE_INTO/lib/wine/i386-windows"
    mkdir -p "${ENGINE:h}"
  fi
  what=$(components_missing "$OUT")
  [[ -z "$what" ]] || die "nothing whole is staged in $OUT ($what): scripts/engine.zsh build"
  bottle_running && die "a Wine session of this folder runs: end it first"
  if engine_ok && glmt_installed && [[ ! -f "$ENGINE/.components" && "${ENGINE_REPLACE:-0}" != 1 ]]; then
    die "the engine in $ENGINE has the files of scripts/install-glmt.zsh: it is what this work folder's Quake Live plays on. Another QL_WORK, or ENGINE_REPLACE=1 if that engine is to become the one for every game"
  fi
  if ! engine_ok; then
    [[ "$(sha256_of "$archive")" == "$ENGINE_SHA256" ]] ||
      die "no engine in $ENGINE and no archive of it in $DOWNLOADS: scripts/setup-engine.zsh fetches it (with QL_WORK as here)"
    say "unpacking the engine into $ENGINE"
    rm -rf "$ENGINE.new"
    mkdir -p "$ENGINE.new"
    tar -xJf "$archive" -C "$ENGINE.new" --strip-components 1
    xattr -dr com.apple.quarantine "$ENGINE.new" 2>/dev/null || true
    rm -rf "$ENGINE.new/include" "$ENGINE.new/lib/wine/tests" "$ENGINE.new/lib/wine/x86_64-windows" "$ENGINE.new/share/man"
    print -r -- "$ENGINE_SHA256" >"$ENGINE.new/.ql-engine"
    rm -rf "$ENGINE"
    mv "$ENGINE.new" "$ENGINE"
  fi
  components_apply "$OUT" || die "the components did not go into $ENGINE"
  glmt_installed || die "the engine's Mac driver is still not the patched one"
  say "the engine in $ENGINE has the components of serial $(engine_serial):"
  sed '1d' "$ENGINE/.components"
}

# check: the staged set against what a release asks of it
check() {
  local bad=0 f what commit n
  yes() { say "ok: $*"; }
  no() { say "NOT: $*"; bad=1; }
  what=$(components_missing "$OUT")
  if [[ -n "$what" ]]; then no "the set in $OUT is not whole: $what"; return 1; fi
  yes "the set is whole: $COMPONENT_UNIX $COMPONENT_PE32"
  [[ "$(<"$OUT/SERIAL")" == "$QOM_COMPONENTS_SERIAL" ]] && yes "serial $QOM_COMPONENTS_SERIAL, this tree's" ||
    no "its serial is $(<"$OUT/SERIAL"), this tree's is $QOM_COMPONENTS_SERIAL"
  [[ -s "$OUT/.built-from" && "$(<"$OUT/.built-from")" == "$(source_stamp)" ]] && yes "built from this tree's patches, glmt and build scripts" ||
    no "not built from this tree as it is now (patches, glmt or the build scripts differ): build again"
  commit=$(sed -n 's/^commit //p' "$OUT/STAMP")
  if [[ "$commit" =~ '^[0-9a-f]{40}$' ]]; then
    [[ "$commit" == "$(git -C "$ROOT" rev-parse HEAD 2>/dev/null)" ]] && yes "its STAMP names this tree's commit, $commit[1,12]" ||
      no "its STAMP names commit $commit[1,12], this tree is at $(git -C "$ROOT" rev-parse --short=12 HEAD 2>/dev/null || print 'no commit')"
  else
    no "its STAMP names no clean commit (\"$commit\"): a release is built in a clone at the released commit"
  fi
  for f in $COMPONENT_UNIX $COMPONENT_PE32; do
    [[ "$(sed -n "s/  $f\$//p" "$OUT/STAMP")" == "$(sha256_of "$OUT/$f")" ]] || { no "$f is not the file the STAMP names"; continue; }
    if LC_ALL=C grep -q -a -E -e '/Users/|/private/tmp/|/private/var/|/var/folders/|/home/' -- "$OUT/$f"; then
      no "$f names a folder of a Mac: $(LC_ALL=C grep -a -o -E '[[:print:]]{0,30}(/Users/|/private/tmp/|/private/var/|/var/folders/|/home/)[[:print:]]{0,50}' "$OUT/$f" | head -1)"
      continue
    fi
    if (( ${COMPONENT_UNIX[(I)$f]} )); then
      [[ "$(lipo -archs "$OUT/$f" 2>/dev/null)" == *arm64* ]] || { no "$f is not an arm64 Mach-O file"; continue; }
      # stripped: no debug map (the linker's list of object files, one N_OSO entry for each)
      n=$(nm -a "$OUT/$f" 2>/dev/null | grep -c ' OSO ' || true)
      (( n == 0 )) || { no "$f is not stripped: $n object files in its debug map"; continue; }
      codesign --verify "$OUT/$f" 2>/dev/null || { no "$f is not signed"; continue; }
    else
      [[ "$(file -b "$OUT/$f")" == *PE32\ executable*386* ]] || { no "$f is not a 32-bit Windows DLL"; continue; }
      LC_ALL=C grep -q -a 'Wine builtin DLL' "$OUT/$f" || { no "$f has no mark of a built-in DLL"; continue; }
      ! LC_ALL=C grep -q -a -F '.debug_info' "$OUT/$f" || { no "$f is not stripped: it has debug information"; continue; }
    fi
    yes "$f: the STAMP's file, stripped, no folder of a Mac in it ($(wc -c <"$OUT/$f" | tr -d ' ') bytes)"
  done
  (( ! bad )) && say "the set in $OUT may go into a release" || say "the set in $OUT is not a release's as it is"
  return $bad
}

case "${1:-}" in
  build) build ;;
  check) check ;;
  install) install ;;
  status)
    what=$(components_missing "$OUT")
    [[ -z "$what" ]] && say "staged: serial $(<"$OUT/SERIAL") in $OUT ($(sed -n 's/^commit //p' "$OUT/STAMP"))" || say "staged: nothing whole in $OUT ($what)"
    engine_ok && say "engine: $ENGINE_NAME in $ENGINE, components of serial $(engine_serial)" || say "engine: none in $ENGINE" ;;
  *) die "usage: engine.zsh build | install | status | check" ;;
esac
