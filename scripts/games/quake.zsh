# Quake (nQuake's ezQuake, a native Mac program) for the platform's backend (scripts/qom.zsh).
# Sourced. The game's files are games/quake/ in the shared folder: scripts/q1.zsh works there with
# QOM_GAME_DIR pointed at it, and this file only says where and asks it (as quake2.zsh asks
# scripts/q2.zsh).
#
#   games/quake/nquake/    the game folder (ezQuake's -basedir): id1, qw, ezquake
#   games/quake/source     the choice of a source, written last by scripts/q1.zsh's "use". It is
#                          the gate of the bundle's first-start window: without it a start lands
#                          there, whatever files are in the game folder. So it is this file's
#                          gate too, and its one record: the backend keeps no second one.
#   games/quake/data/      an owner's pak1.pak, kept while the free data is the choice
#   games/quake/home/      ezQuake's own
#
# The data, three ways (the design's "Play with"; scripts/q1.zsh, "use"):
#   free      nQuake's own: id's shareware pak0.pak and the maps made from id's GPL sources
#   steam     pak1.pak from Steam's Quake (app 2310) in the bottle, for an owner (copied in)
#   <folder>  a folder that holds pak1.pak (or id1/pak1.pak), copied in
# Choosing free where the whole game is in place puts pak1.pak aside and nQuake's maps back.
#
# The bundle (ezQuake.app inside the app) is told its folders in the environment: QOM_GAME_DIR
# and QOM_LOGS, which its launcher.conf reads (scripts/q1.zsh).
quake_dir() { print -r -- "$GAMES_DIR/quake"; }
quake_q1() {
  env QL_WORK="$WORK" QL_DOWNLOADS="$DOWNLOADS" QL_LOGS="$LOGS" QOM_LOGS="$LOGS" QOM_GAME_DIR="$(quake_dir)" "$here/q1.zsh" "$@"
}
quake_state() { # none (no source chosen, or no data), free or full; by the files, no process
  local q=$(quake_dir)
  [[ -s "$q/source" && -f "$q/nquake/id1/pak0.pak" ]] || { print -r -- none; return 0; }
  [[ -f "$q/nquake/id1/pak1.pak" ]] && print -r -- full || print -r -- free
}
# (the backend itself says how far Steam's copy is: copy, copy_bytes, copy_total. steam_copy is
# whether the file is there to bring in)
quake_status() {
  print -r -- "steam_copy=$([[ -n "$(print -r -- "$(steam_copy_dir quake)"/(#i)id1/(#i)pak1.pak(N))" ]] && print yes || print no)"
  print -r -- "source=$(head -1 "$(quake_dir)/source" 2>/dev/null || true)"
  # while a download or a copy runs, how far it is (scripts/q1.zsh source). Only then: a status
  # is asked for every second or two, and this is one more process each time.
  [[ ! -f "$(quake_dir)/state/busy" || ! -x "$here/q1.zsh" ]] ||
    quake_q1 source 2>/dev/null | grep -E '^(busy|free_bytes|free_total|import_bytes|import_total)=' || true
}
quake_import() {
  local from=${1:-} what key why=""
  [[ -x "$here/q1.zsh" ]] || fail "This app cannot bring in Quake's data."
  case "$from" in
    free)  what=(free) key=free_message ;;
    steam) what=(steam) key="" ;;
    /*)    what=(folder "$from") key=folder_message ;;
    *) fail "usage: import quake steam | free | /a/folder/with/pak1.pak" ;;
  esac
  quake_q1 use $what >>"$LOGS/install.log" 2>&1 && return 0
  # why not, in scripts/q1.zsh's own words where it has them for a window
  [[ -z "$key" ]] || why=$(quake_q1 source 2>/dev/null | sed -n "s/^$key=//p" | head -1)
  [[ -n "$why" || "$from" != steam ]] || why="Steam's Quake is not installed in the bottle, or Steam is still at it."
  fail "${why:-Quake's data could not be brought in.} Details are in $LOGS/install.log."
}
# the bundle's environment (this writes nothing: "env quake" asks it too). The last two are for
# the first-start window, which runs scripts/q1.zsh from inside the bundle when Option is held or
# the choice has gone: the folder the bottle is in (Steam's copy) and the downloads. Without them
# the bundle takes the shared folder's, which a sandbox's backend must not reach.
quake_open_env() { OPENV=("QOM_GAME_DIR=$(quake_dir)" "QOM_LOGS=$LOGS" "QL_WORK=$WORK" "QL_DOWNLOADS=$DOWNLOADS"); }
