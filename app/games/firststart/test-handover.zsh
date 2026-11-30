#!/bin/zsh
# FirstStart without a window, a click or a game (on a Mac, after build.zsh): the program is
# driven as a press on Play, on Choose… or on Download on Steam would drive it, against
# stand-ins for the game's script, for the shared backend and for the launcher. The launcher's
# stand-in writes down how it was called.
#
#   app/games/firststart/test-handover.zsh
#
# The script's stand-in answers as scripts/q1.zsh does: its `source` keys, `busy` while a `use`
# runs, the choice written last, a failure as an exit code with its reason as the last line,
# `check folder` in three lines that write nothing.
#
# Covered: Play runs `use`, the status is followed until the source is the game's, and the
# process becomes the launcher with APPLAUNCHER_PLAY set and its own arguments one by one; a
# source that is the game's already is handed over at once; a folder is looked at without
# anything being written and is taken only by Play, also when another folder was the game's
# before; Download on Steam calls the backend with the game's name, follows Steam to the copy
# and comes back to the choices without starting the game; a `use` or a backend that fails, a
# missing launcher and a launcher that cannot be run start nothing and say why.
# Not covered: the window, the clicks, a real backend, a real launcher and game
# (glmt/host/proto/handover-test.zsh has the last two).
set -euo pipefail
here="${0:A:h}"
bin="$here/.build/FirstStart"
[[ -x "$bin" ]] || { print -u2 "no FirstStart: run build.zsh first"; exit 1; }
box=$(mktemp -d /tmp/firststart-handover.XXXXXX)
trap 'rm -rf "$box"' EXIT
mkdir -p "$box/good" "$box/other" "$box/empty"
: >"$box/good/pak1.pak"; : >"$box/other/pak1.pak"

cat >"$box/script" <<SCRIPT
#!/bin/zsh
# the game's script, pretended
has_pak() { [[ -f "\$1/pak1.pak" ]]; }
case "\${1:-}" in
  source)
    chosen=\$(cat "$box/chosen" 2>/dev/null || true)
    print -r -- "ready=\$([[ -n "\$chosen" ]] && print 1 || print 0)"
    print -r -- "source=\$chosen"
    print -r -- "steam=\$(cat "$box/steam" 2>/dev/null || print absent)"
    if [[ -f "$box/folder" ]]; then print -r -- "folder=\$(cat "$box/folder")"; print -r -- "folder_state=ok"; print -r -- "folder_message=pak1.pak found."
    else print -r -- "folder_state=none"; fi
    if [[ -f "$box/busy" ]]; then print -r -- "free=downloading"; print -r -- "free_bytes=100"; print -r -- "free_total=400"
    elif [[ -n "\$chosen" ]]; then print -r -- "free=ready"
    else print -r -- "free=absent"; fi
    print -r -- "busy=\$(cat "$box/busy" 2>/dev/null || true)" ;;
  check)
    print -r -- "check \$2 \$3" >>"$box/calls"
    print -r -- "folder=\$3"
    if has_pak "\$3"; then print -r -- "folder_state=ok"; print -r -- "folder_message=pak1.pak found."
    else print -r -- "folder_state=missing"; print -r -- "folder_message=No pak1.pak in that folder."; fi ;;
  use)
    print -r -- "use \$2 \${3:-}" >>"$box/calls"
    if [[ "\$2" == steam && -f "$box/steam-fails" ]]; then print -r -- "[q1] Steam's Quake is not in the bottle, or Steam is still at it (absent)"; exit 1; fi
    if [[ "\$2" == folder ]]; then has_pak "\$3" || { print -r -- "[q1] no pak1.pak in \$3 or its id1"; exit 1; }; fi
    print -r -- "use-\$2" >"$box/busy"; sleep 1.5; rm -f "$box/busy"
    [[ "\$2" != folder ]] || print -r -- "\$3" >"$box/folder"
    print -r -- "\$2" >"$box/chosen"
    print -r -- "[q1] done" ;;
esac
SCRIPT
cat >"$box/backend" <<BACKEND
#!/bin/zsh
# the shared backend, pretended: its status (whether QL on Mac 0.1.0 has a Steam of its own and
# nothing is shared yet), steam-copy's lines, and then Steam has the game
print -r -- "\$*" >>"$box/backend-calls"
if [[ "\${1:-}" == status ]]; then
  print -r -- "old_ql=\$([[ -f "$box/old-ql" ]] && print yes || print no)"
  print -r -- "bottle=none"
  exit 0
fi
[[ ! -f "$box/backend-fails" ]] || { print -r -- "@error Steam's installer could not be downloaded from Valve."; exit 1; }
print -r -- "@step 1 5 Wine"; print -r -- "@progress 10 100"; sleep 0.5
print -r -- "@step 5 5 Quake, in Steam"; sleep 0.5
print found >"$box/steam"
print -r -- "@done"
BACKEND
cat >"$box/launcher" <<LAUNCHER
#!/bin/sh
# the launcher, pretended: it writes down how it was called
{ echo "APPLAUNCHER_PLAY=\$APPLAUNCHER_PLAY"; echo "count=\$#"; for a in "\$@"; do echo "argument=\$a"; done; } >"$box/handed"
LAUNCHER
chmod +x "$box/script" "$box/backend" "$box/launcher"

pass=0 failed=0
ok() { local what=$1; shift; if "$@" >/dev/null 2>&1; then pass=$((pass + 1)); else failed=$((failed + 1)); print -r -- "FAIL: $what"; fi; }
export FIRSTSTART_GAME=quake FIRSTSTART_SCRIPT="$box/script" QUAKE_KIT_RESOURCES="$here/.build/Resources"
drive() { "$bin" --drive "$@"; }
reset() { rm -f "$box/handed" "$box/chosen" "$box/folder" "$box/steam" "$box/steam-fails" "$box/backend-fails" "$box/old-ql"; : >"$box/calls"; : >"$box/backend-calls"; }

# 1. the free version is not there yet: Play fetches it, then hands over
reset
code=0; APPLAUNCHER_EXECUTABLE="$box/launcher" drive free one "two words" >"$box/out1" 2>&1 || code=$?
ok "Play with the free version: the process became the launcher (exit 0)" test "$code" = 0
ok "the script was asked to use the free version first" grep -q "^use free" "$box/calls"
ok "the launcher was told to play" grep -qx "APPLAUNCHER_PLAY=1" "$box/handed"
ok "the program's four arguments were passed on, four" grep -qx "count=4" "$box/handed"
ok "one of two words still one" grep -qx "argument=two words" "$box/handed"

# 2. the source is the game's already: Play hands over at once, the script is not asked again
rm -f "$box/handed"; : >"$box/calls"
code=0; APPLAUNCHER_EXECUTABLE="$box/launcher" drive free >"$box/out2" 2>&1 || code=$?
ok "Play with the source ready: handed over (exit 0)" test "$code" = 0
ok "and the launcher was told to play" grep -qx "APPLAUNCHER_PLAY=1" "$box/handed"
ok "without a second use" test ! -s "$box/calls"

# 3. a folder: looked at without anything written, taken by Play
reset
code=0; APPLAUNCHER_EXECUTABLE="$box/launcher" FIRSTSTART_FOLDER="$box/good" drive folder >"$box/out3" 2>&1 || code=$?
ok "a folder: handed over (exit 0)" test "$code" = 0
ok "it was looked at first" grep -qx "check folder $box/good" "$box/calls"
ok "and the row had its verdict" grep -q "looked at the folder: ok, pak1.pak found." "$box/out3"
ok "Play took that folder" grep -qx "use folder $box/good" "$box/calls"
ok "looking came before taking" test "$(grep -n -m1 '^check' "$box/calls" | cut -d: -f1)" -lt "$(grep -n -m1 '^use' "$box/calls" | cut -d: -f1)"

# 4. another folder while the first is the game's: Play takes the new one, it does not start on the old
rm -f "$box/handed"; : >"$box/calls"
code=0; APPLAUNCHER_EXECUTABLE="$box/launcher" FIRSTSTART_FOLDER="$box/other" drive folder >"$box/out4" 2>&1 || code=$?
ok "another folder: handed over (exit 0)" test "$code" = 0
ok "after the new folder was taken" grep -qx "use folder $box/other" "$box/calls"
ok "and the script has the new one" test "$(cat "$box/folder")" = "$box/other"

# 5. a folder without the file: nothing is written, nothing starts
reset
code=0; APPLAUNCHER_EXECUTABLE="$box/launcher" FIRSTSTART_FOLDER="$box/empty" drive folder >"$box/out5" 2>&1 || code=$?
ok "a folder without the file: no hand-over" test "$code" != 0
ok "the row says what is missing" grep -q "looked at the folder: missing, No pak1.pak in that folder." "$box/out5"
ok "Play did not take it" eval '! grep -q "^use" "$box/calls"'
ok "nothing was chosen and nothing started" test ! -e "$box/chosen" -a ! -e "$box/handed"

# 6. Download on Steam: the backend with the game's name, Steam followed to the copy, back at the choices
reset
code=0; APPLAUNCHER_EXECUTABLE="$box/launcher" FIRSTSTART_BACKEND="$box/backend" drive get >"$box/out6" 2>&1 || code=$?
ok "Download on Steam: to its end (exit 0)" test "$code" = 0
ok "the backend was asked for Steam's copy of this game" grep -qx "steam-copy quake" "$box/backend-calls"
ok "after it was asked whether QL on Mac has a Steam of its own (it has not: no question)" eval '[[ "$(head -1 "$box/backend-calls")" == status && "$(grep -c . "$box/backend-calls")" == 2 ]]'
ok "Steam's files were then taken" grep -q "^use steam" "$box/calls"
ok "the game was not started: that is Play's" test ! -e "$box/handed"

# 7. a backend that fails: its reason is said, nothing is taken
reset; : >"$box/backend-fails"
code=0; APPLAUNCHER_EXECUTABLE="$box/launcher" FIRSTSTART_BACKEND="$box/backend" drive get >"$box/out7" 2>&1 || code=$?
ok "a backend that fails: exit 3" test "$code" = 3
ok "its reason is said" grep -q "not fetched: Steam's installer could not be downloaded from Valve." "$box/out7"
ok "nothing was taken" eval '! grep -q "^use" "$box/calls"'

# 8. no backend in this bundle: the button says so
reset
code=0; APPLAUNCHER_EXECUTABLE="$box/launcher" drive get >"$box/out8" 2>&1 || code=$?
ok "no backend: exit 3, and it says the build has none" eval '[[ "$code" == 3 ]] && grep -q "is not in this build yet" "$box/out8"'

# 9. a use that fails: no hand-over, and the script's reason is what the window says
reset; print found >"$box/steam"; : >"$box/steam-fails"
code=0; APPLAUNCHER_EXECUTABLE="$box/launcher" drive steam >"$box/out9" 2>&1 || code=$?
ok "a use that fails: no hand-over (exit 3)" test "$code" = 3
ok "its reason is said, without the script's tag" grep -q "not handed over: Steam's Quake is not in the bottle" "$box/out9"
ok "nothing was started" test ! -e "$box/handed"

# 10. not started by a launcher: nothing is exec'd, and the reason is said
reset; print free >"$box/chosen"
code=0; env -u APPLAUNCHER_EXECUTABLE "$bin" --drive free >"$box/out10" 2>&1 || code=$?
ok "without a launcher: no hand-over (exit 3)" test "$code" = 3
ok "and the reason is said" grep -q "opened by itself" "$box/out10"

# 11. a launcher that cannot be run: the exec fails and the reason is said
code=0; APPLAUNCHER_EXECUTABLE="$box/no-such-launcher" drive free >"$box/out11" 2>&1 || code=$?
ok "a launcher that is not there: no hand-over (exit 3)" test "$code" = 3
ok "and the reason names the error" grep -q "could not be started" "$box/out11"

# 12. beside a QL on Mac 0.1.0 install with a Steam of its own: the question before Download on
# Steam, each of its answers, and after "Start with a New Steam" the download goes on by itself
reset; : >"$box/old-ql"
code=0; APPLAUNCHER_EXECUTABLE="$box/launcher" FIRSTSTART_BACKEND="$box/backend" drive old >"$box/out12" 2>&1 || code=$?
ok "QL on Mac found: the question, its answers, and the download going on by itself (exit 0)" test "$code" = 0
ok "each of its nine checks holds" eval '[[ "$(grep -c "^ok" "$box/out12")" == 9 ]] && ! grep -q "^FAIL" "$box/out12"'
ok "the backend was asked twice whether QL on Mac has a Steam of its own, and once for Steam's copy, last" eval '[[ "$(grep -cx status "$box/backend-calls")" == 2 && "$(grep -cx "steam-copy quake" "$box/backend-calls")" == 1 && "$(tail -1 "$box/backend-calls")" == "steam-copy quake" ]]'
ok "Steam's files were then taken, and the game was not started" eval 'grep -q "^use steam" "$box/calls" && [[ ! -e "$box/handed" ]]'

print -r -- "$pass passed, $failed failed"
(( failed == 0 )) || { for f in "$box"/out*; do print -r -- "--- ${f:t}"; cat "$f"; done; print -r -- "--- calls"; cat "$box/calls"; exit 1; }
