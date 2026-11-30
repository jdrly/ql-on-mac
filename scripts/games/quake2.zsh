# Quake II (Q2PRO, a native Mac program) for the platform's backend (scripts/qom.zsh). Sourced.
# The game's files are games/quake2/ in the shared folder: scripts/q2.zsh works there with Q2_WORK
# pointed at it, and this file only says where and asks it (as quake.zsh asks scripts/q1.zsh).
#
#   games/quake2/data/     the choice of a source (source.conf), the copy of Steam's files
#                          (steam/), a chosen folder's copy (imported/) and the link current,
#                          which points at the folder in use
#   games/quake2/demo/     id's free demo
#   games/quake2/home/     Q2PRO's own: config, screenshots, downloads
#
# The data, three ways (the design's "Play with"; scripts/q2.zsh, "use"):
#   free      id's Quake II demo of 1998: three maps
#   steam     Steam's Quake II (app 2320) in the bottle, for an owner: the original game's files
#             (not the remaster's) are copied in, on APFS as a clone, so the game does not depend
#             on the bottle afterwards
#   <folder>  a folder that holds baseq2/pak0.pak (a CD, GOG's install, another computer's): its
#             game files are copied in the same way, since the folder may go away
# The link data/current is renamed into place in one step, and data/current/baseq2/pak0.pak is the
# one file that says "there is data": this file's state, scripts/q2.zsh's "ready" and the gate of
# the bundle's first-start window all ask for it.
#
# The bundle (Q2PRO.app inside the app) is told its folders in the environment: Q2_DATA, Q2_HOME
# and QOM_LOGS, which its launcher.conf reads (scripts/q2.zsh, write_bundle).
#
# Q2_STORE=/abs/dir and Q2_HOME=/abs/dir in the backend's own environment put data/ and home/
# somewhere else (scripts/q2.zsh's overrides): everything here follows them, so the import, the
# state and what the bundle is handed are about the same folders. Q2_DATA, the script's override
# for one start, is not passed on: here the data in use is the store's link, always.
quake2_dir() { print -r -- "$GAMES_DIR/quake2"; }
quake2_store() { print -r -- "${Q2_STORE:-$(quake2_dir)/data}"; }
quake2_home() { print -r -- "${Q2_HOME:-$(quake2_dir)/home}"; }
quake2_q2() {
  env -u Q2_DATA QL_WORK="$WORK" QL_DOWNLOADS="$DOWNLOADS" QL_LOGS="$LOGS" QOM_LOGS="$LOGS" Q2_WORK="$(quake2_dir)" \
    Q2_STORE="$(quake2_store)" Q2_HOME="$(quake2_home)" Q2_APP="$BUNDLES/${G_BUNDLE[quake2]}" "$here/q2.zsh" "$@"
}
quake2_state() { # none, free (the demo) or full; by the files, without starting anything
  local pak="$(quake2_store)/current/baseq2/pak0.pak" size
  [[ -f "$pak" ]] || { print -r -- none; return 0; }
  # the demo's pak0.pak is 49,951,322 bytes and holds three maps (the full game's is 183,997,730)
  size=$(wc -c <"$pak" | tr -d ' ')
  (( size == 49951322 )) && print -r -- free || print -r -- full
}
# (the backend itself says how far Steam's copy is: copy, copy_bytes, copy_total. steam_copy is
# whether the files are there to bring in, which a folder without Steam's record of it has too)
quake2_status() {
  print -r -- "steam_copy=$([[ -n "$(print -r -- "$(steam_copy_dir quake2)"/(#i)baseq2/(#i)pak0.pak(N))" ]] && print yes || print no)"
  print -r -- "source=$(sed -n 's/^source=//p' "$(quake2_store)/source.conf" 2>/dev/null | head -1)"
  # while a download or a copy runs, how far it is (scripts/q2.zsh source: free_bytes, free_total,
  # import_bytes, import_total, busy). Only then: a status is asked for every second or two, and
  # this is one more process each time.
  [[ ! -f "$(quake2_store)/busy" || ! -x "$here/q2.zsh" ]] ||
    quake2_q2 source 2>/dev/null | grep -E '^(busy|free_bytes|free_total|import_bytes|import_total)=' || true
}
quake2_import() {
  local from=${1:-} what key
  [[ -x "$here/q2.zsh" ]] || fail "This app cannot bring in Quake II's data."
  case "$from" in
    free)  what=(free) key=free_message ;;
    steam) what=(steam) key=steam_message ;;
    /*)    what=(folder "$from") key=folder_message ;;
    *) fail "usage: import quake2 steam | free | /a/folder/with/baseq2" ;;
  esac
  quake2_q2 use $what >>"$LOGS/install.log" 2>&1 && return 0
  # why not, in scripts/q2.zsh's own words where it has them for a window
  local why=""
  [[ -z "$key" ]] || why=$(quake2_q2 source 2>/dev/null | sed -n "s/^$key=//p" | head -1)
  [[ -n "$why" || "$from" != steam ]] || why="Steam's Quake II is not installed in the bottle."
  fail "${why:-Quake II's data could not be brought in.} Details are in $LOGS/install.log."
}
# Before the bundle is opened: what a start needs in Q2PRO's own folder (the mouse and the zoom as
# in Quake Live, for this display's shape, and the menus' layout). "use" writes the same when a
# source is chosen, so a start that does not come through here (a double click of the bundle, the
# first-start window handing back to the game) has them too, as of the last choice.
quake2_before_open() {
  [[ -x "$here/q2.zsh" ]] || return 0
  mkdir -p "$LOGS"
  quake2_q2 home >>"$LOGS/install.log" 2>&1 || true
}
# the bundle's environment: the three folders the game is started on, and for the bundle's own
# first-start window (it runs q2.zsh from inside the bundle with this environment) where the rest
# is. (This writes nothing: "env quake2" asks it too.)
quake2_open_env() {
  OPENV=("Q2_DATA=$(quake2_store)/current" "Q2_HOME=$(quake2_home)" "QOM_LOGS=$LOGS"
         "Q2_WORK=$(quake2_dir)" "Q2_STORE=$(quake2_store)" "QL_WORK=$WORK" "QL_DOWNLOADS=$DOWNLOADS")
}
