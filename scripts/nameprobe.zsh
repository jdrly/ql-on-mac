#!/bin/zsh
# Asks the engine which OpenGL a program gets by its file name alone: Quake Live's, Quake 4's,
# and a name that is neither. glmt/tools/nameprobe.c has how; nothing is drawn, no OpenGL context
# is made, no window is shown, and for the name that is not a game's nothing of the engine's own
# OpenGL is set up.
#
# STARTS WINE in the work folder's bottle (not Steam, not a game), three times for a moment, and
# ends that session again. No session may run. With the session's environment as the backend
# makes it (scripts/platform.zsh): no list of programs, no library named.
set -euo pipefail
here="${0:A:h}"
source "$here/platform.zsh"
mac_only; need_engine; need_bottle
bottle_running && die "a Wine session of the bottle runs: end it first"
[[ "$(engine_serial)" != 0 ]] || die "the engine in $ENGINE has no components of scripts/engine.zsh"
cc="${ENGINE_MINGW:-$WORK/toolchains/llvm-mingw}/bin/i686-w64-mingw32-clang"
[[ -x "$cc" ]] || die "no llvm-mingw: ENGINE_MINGW=/dir, or scripts/engine.zsh build"
dir="$WORK/build/names" logs="$LOGS/names"
rm -rf "$dir" "$logs"
mkdir -p "$dir" "$logs"
"$cc" -O2 -Wall -o "$dir/nameprobe.exe" "$ROOT/glmt/tools/nameprobe.c" -lopengl32 -lgdi32 -luser32
platform_env
platform_rules
E[${E[(i)GLMT_LOG=*]}]="GLMT_LOG=$logs/glmt-%p.log"
failed=0
ask() { # <file name> <argument or ""> <batches: no|plain|idtech4> <glmt's row, or none>
  local exe=$1 out batch=no row=none log="$logs/glmt-${${1:l}%.exe}.log"
  cp -f "$dir/nameprobe.exe" "$dir/$exe"
  out=$( ( cd "$BOTTLE" && env "${U[@]}" "${E[@]}" "$ENGINE/bin/wine" "$dir/$exe" ${2:+$2} ) 2>&1 | grep -a -v '^compatdb:' || true)
  [[ "$out" != *"hands its OpenGL calls over in batches"* ]] || batch=plain
  [[ "$out" != *"with the table for id Tech 4"* ]] || batch=idtech4
  [[ ! -s "$log" ]] || row=$(sed -n 's/.*glmt: program "[^"]*": \([a-z0-9]*\).*/\1/p' "$log" | head -1)
  if [[ "$batch" == "$3" && "${row:-none}" == "$4" && "$out" == *nameprobe:* ]]; then say "ok    $exe: batches $batch, glmt's row $row"
  else say "FAIL  $exe: batches $batch (expected $3), glmt's row ${row:-none} (expected $4): $(print -r -- "$out" | tr '\r\n' '  ' | cut -c1-300)"; failed=1; fi
}
ask quakelive_steam.exe "" plain idtech3
ask Quake4.exe "" idtech4 idtech4
ask someother.exe load no none
env "${U[@]}" "${E[@]}" "$ENGINE/bin/wineserver" -k 2>/dev/null || true
(( ! failed )) || die "FAIL: a program got another OpenGL than its name says"
say "PASS: by the file name alone, Quake Live and Quake 4 get glmt each with its own row and batching table, another program gets neither"
