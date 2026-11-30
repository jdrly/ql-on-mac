#!/bin/zsh
# Runs glmt/tools/batchtest4.c, a small 32-bit Windows program that draws as an id Tech 4 renderer
# does, under Quake 4's own copy of the engine (scripts/q4-engine.zsh), once with one crossing per
# OpenGL call and once with opengl32's batching table for id Tech 4 (patches/wine-q4/0005), and
# compares: the same picture both ways, the same account of calls and data on glmt's side
# (GLMT_CALL_HASH), and what a surface costs each way.
#
# STARTS WINE in the bottle (not Steam, not the game) and ends that session again. A window of
# 256x256 is on the screen for a few seconds. No session may run.
#
#   Q4_GLMT_LIB=/path/libglmt.dylib   the glmt to test with (default: this checkout's build)
set -euo pipefail
here="${0:A:h}"
: ${QL_WORK:=${here:h}/work}
export QL_ENGINE="${QL_ENGINE:-$QL_WORK/q4/engine}"
source "$here/common.zsh"
mac_only; need_engine; need_bottle
bottle_running && die "a Wine session of the bottle runs: end it first"
grep -q -a 'WINE_GLMT_BATCH_IDTECH4' "$UNIX_DIR/opengl32.so" || die "the engine in $ENGINE has no batching table for id Tech 4: scripts/q4-engine.zsh build"
lib="${Q4_GLMT_LIB:-$ROOT/glmt/build/libglmt.dylib}"
[[ -f "$lib" ]] || die "no $lib: scripts/q4.zsh build"

cc="$WORK/toolchains/llvm-mingw/bin/i686-w64-mingw32-clang"
[[ -x "$cc" ]] || die "no llvm-mingw in $WORK/toolchains"
# (named quake4.exe: by that name glmt offers id Tech 4's entry points and opengl32 picks the
# table. At a fixed address, so that the pointers it hands over are the same in both runs.)
dir="$WORK/build/batch4" log="$LOGS/batchtest4.log"
exe="$dir/quake4.exe"
mkdir -p "$dir" "$LOGS"
"$cc" -O2 -Wall -Wl,--disable-dynamicbase -o "$exe" "$ROOT/glmt/tools/batchtest4.c" -lopengl32 -lgdi32 -luser32

export QL_GLMT_EXE="quake4.exe" QL_GLMT_LIB="$lib" QL_NOAUDIO=1
ql_env
: >"$log"
run() {
  local glmt_log="$LOGS/batchtest4-glmt-$1.log"
  : >"$glmt_log"
  print -r -- "=== $2" | tee -a "$log"
  ( cd "$BOTTLE" && env "${UNSET[@]}" "${E[@]}" "GLMT_LOG=$glmt_log" GLMT_CALL_HASH=1 "${@:3}" "$ENGINE/bin/wine" "$exe" ) 2>&1 |
    grep -a -v '^compatdb:' | tee -a "$log"
}
run single "one crossing per call" WINE_GLMT_BATCH=0
run batch "in batches, with the table for id Tech 4" WINE_GLMT_BATCH=1
env "${UNSET[@]}" "${E[@]}" "$ENGINE/bin/wineserver" -k 2>/dev/null || true

sums=(${(f)"$(grep -a 'picture checksum [0-9a-f]* *,' "$log" | sed 's/.*picture checksum \([0-9a-f]*\).*/\1/')"})
ends=(${(f)"$(grep -a 'checksum at the end' "$log" | sed 's/.*end \([0-9a-f]*\).*/\1/')"})
grep -a -q 'with the table for id Tech 4' "$log" || die "FAIL: the second run did not batch with the table for id Tech 4 (no such line from opengl32): $log"
(( ${#sums} == 2 && ${#ends} == 2 )) || die "FAIL: a run did not get to its picture: $log"
[[ "${sums[1]}" == "${sums[2]}" && "${ends[1]}" == "${ends[2]}" && "${sums[1]}" == "${ends[1]}" ]] ||
  die "FAIL: the pictures differ (${sums[1]} ${ends[1]} without batches, ${sums[2]} ${ends[2]} with): $log"
# glmt's own account: the hash of every frame's calls, arguments and data, the same in both runs
hashes() { grep -a 'call hash' "$LOGS/batchtest4-glmt-$1.log" | sed 's/.*frame \([0-9]*\): call hash \([0-9a-f]*\) over \([0-9]*\) calls.*/\1 \2 \3/'; }
single="$(hashes single)" batch="$(hashes batch)"
[[ -n "$single" ]] || die "FAIL: glmt wrote no call hash (GLMT_CALL_HASH): $LOGS/batchtest4-glmt-single.log"
[[ "$single" == "$batch" ]] || { diff <(print -r -- "$single") <(print -r -- "$batch") | head -10 >&2; die "FAIL: glmt received something else in batches (frame, hash, calls above)"; }
say "PASS: the same picture both ways (${sums[1]}) and the same calls and data on glmt's side (${#${(f)single}} frames hashed); the timings are above and in $log"
