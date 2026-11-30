# Quake 4 for the platform's backend (scripts/qom.zsh). Sourced. scripts/q4.zsh is the
# development command with the same rules, and its comments have what is behind each line.
#
# Settings (settings/quake4.conf; the names are the ones the Quake 4 window uses):
#   q4max_on on|off    Q4Max 0.82, if it is in the game's folder (the mod command adds it)
#   opens menu|server  what Play opens: the game's menu, or a server of one's own
#   map NAME           that server's map, as the game names it under maps/mp (default q4dm7)
#   tick N             that server's tick with Q4Max (default 240: 250 frames a second)
#   bots N             Q4Max's bots on that server, 0 to 7
#   warmup on|off      that server stays in the warmup (every weapon, no match starts)
#   lighting perlight|ambient
#                      NOT a setting of a start: the player's saved config decides
#                      (r_forceAmbient), and this switch writes that one value into it. A value
#                      typed in the game stays until the switch is flipped. Not while the game
#                      runs: it writes its config anew when it exits.
#
# What a start sets, and nothing else:
#   - what the game needs here: fullscreen at the display's size, no multisampling (glmt has
#     none), com_preciseTic 0 (the game's timer under this Wine), a console log
#   - preferences only where the saved config has no value (a new config): the second render
#     thread, the doubled view when hit off, Quake Live's mouse (0.044 degrees a count, the
#     zoomed factor 0.51), the lighting
#   - a server of one's own, if Play opens one. The game saves such values as the player's
#     when it exits; they are put back afterwards (scripts/q4-config.zsh), by the backend's
#     after-game.
Q4MAX_ZIP_MD5=21ca41bd7554adb2d5019f08ba3611a6
Q4MAX_GAME_MD5=bd75454d5f0a01b619a0205bfde71d93
Q4MAX_MEDIA_MD5=3dce44a89fa84616227abae5be386efd
Q4_AMBIENT_DEFAULT=0.5

quake4_keys() { print -r -- "q4max_on=on q4max_on=off opens=menu opens=server map=[A-Za-z0-9_-]## tick=<30-500> bots=<0-7> warmup=on warmup=off lighting=perlight lighting=ambient"; }
quake4_dir() { game_dir quake4; }
quake4_mod_installed() { [[ -f "$(quake4_dir)/q4max/zz-q4max-game-082.pk4" ]]; }
quake4_folder() { # the folder of the game as it is started: the mod's or the stock game's
  [[ "$(conf_get quake4 q4max_on on)" == on ]] && quake4_mod_installed && print -r -- q4max || print -r -- q4base
}
quake4_config() { print -r -- "$(quake4_dir)/$(quake4_folder)/Quake4Config.cfg"; }
quake4_value() { zsh "$here/q4-config.zsh" get "$(quake4_config)" "$1" 2>/dev/null; }
quake4_state_file() { print -r -- "$RUN/quake4-put-back.json"; }

# the lighting as the saved config has it; without a config, as the setting says (ambient)
quake4_lighting() {
  local v
  if v=$(quake4_value r_forceAmbient); then
    [[ "$v" == <->(|.<->) || "$v" == .<-> ]] && (( v > 0 )) && print -r -- ambient || print -r -- perlight
  else conf_get quake4 lighting ambient; fi
}
# the multiplayer maps the game's and the mod's pk4 files hold (zip files: their lists are
# read), as one line with commas. Kept in run/ until a pk4 is newer than the list.
quake4_maps() {
  local dir=$(quake4_dir) cache="$RUN/quake4-maps" f list
  [[ -d "$dir/q4base" ]] || return 0
  if [[ -f "$cache" && -z "$(find "$dir/q4base" "$dir/q4max" -name '*.pk4' -newer "$cache" 2>/dev/null | head -1)" ]]; then
    cat "$cache"; return 0
  fi
  list=$(for f in "$dir"/q4base/*.pk4(N) "$dir"/q4max/*.pk4(N); do unzip -Z1 "$f" 'maps/mp/*.map' 2>/dev/null || true; done |
    sed -n 's|^maps/mp/\(.*\)\.map$|\1|p' | LC_ALL=C sort -u | tr '\n' ',' | sed 's/,$//')
  mkdir -p "$RUN"
  print -r -- "$list" >"$cache"
  print -r -- "$list"
}
# its lines of status, without the game's name (the backend puts it in front where it lists
# every game): q4max is none, adding (the mod command is at work) or the version that is there
quake4_status() {
  local q4max=none
  quake4_mod_installed && q4max=0.82
  [[ ! -e "$RUN/quake4-mod-adding" ]] || q4max=adding
  print -r -- "q4max=$q4max"
  print -r -- "q4max_on=$(conf_get quake4 q4max_on on)"
  print -r -- "opens=$(conf_get quake4 opens menu)"
  print -r -- "map=$(conf_get quake4 map q4dm7)"
  print -r -- "maps=$(quake4_maps)"
  print -r -- "tick=$(conf_get quake4 tick 240)"
  print -r -- "bots=$(conf_get quake4 bots 0)"
  print -r -- "warmup=$(conf_get quake4 warmup off)"
  print -r -- "lighting=$(quake4_lighting)"
  print -r -- "ambient=$(quake4_value r_forceAmbient || true)"
  print -r -- "config=$([[ -f "$(quake4_config)" ]] && print yes || print no)"
}

# quake4_set KEY VALUE: the keys that are not plain settings. Returns 1 for a plain one.
quake4_set() {
  [[ "$1" == lighting ]] || return 1
  local config=$(quake4_config) now want
  session_here && game_process quake4 && fail "Quit Quake 4 first: it writes its config when it exits, and the switch would be lost."
  conf_set quake4 lighting "$2"
  [[ -f "$config" ]] || return 0   # no config yet: the first start sets it (a new config's value)
  now=$(quake4_value r_forceAmbient || true)
  if [[ "$2" == perlight ]]; then
    # the strength the player had is kept for the way back
    [[ "$now" != (<->(|.<->)|.<->) ]] || (( now == 0 )) || conf_set quake4 ambient "$now"
    want=0
  else
    want=$(conf_get quake4 ambient "$Q4_AMBIENT_DEFAULT")
    [[ "$now" != (<->(|.<->)|.<->) ]] || (( now == 0 )) || want=$now   # ambient already, at the player's strength
  fi
  zsh "$here/q4-config.zsh" set "$config" r_forceAmbient "$want" "$BACKUPS" || fail "The game's config could not be written: $config"
}

quake4_put_back() {
  [[ -f "$(quake4_state_file)" ]] || return 0
  session_here && game_process quake4 && return 0
  zsh "$here/q4-config.zsh" putback "$(quake4_state_file)" "$BACKUPS" | while IFS= read -r line; do say "$line"; done
}

# quake4_prepare: everything before the game starts, and its arguments in GARGS
quake4_prepare() {
  local dir=$(quake4_dir) folder=$(quake4_folder) res=$(game_resolution) file tick map opens bots server=()
  opens=$(conf_get quake4 opens menu) tick=$(conf_get quake4 tick 240) map=$(conf_get quake4 map q4dm7)
  bots=$(conf_get quake4 bots 0)
  [[ "$tick" == <30-500> ]] || tick=240
  [[ "$bots" == <0-7> ]] || bots=0
  map="mp/${map#mp/}"
  quake4_put_back
  mkdir -p "$dir/$folder" "$RUN"
  # the file the game executes: preferences where the saved config has none. (In a file: the
  # game takes only so many "+" commands from its command line, 21 are known to arrive.)
  file="$dir/$folder/glmt.cfg"
  : >"$file"
  pref() { quake4_value "$1" >/dev/null || print -r -- "set $1 $2" >>"$file"; }
  pref g_doubleVision 0
  pref sensitivity 2
  pref m_yaw 0.022
  pref m_pitch 0.022
  pref pm_zoomedSlow 51
  [[ "$(conf_get quake4 lighting ambient)" == ambient ]] && pref r_forceAmbient "$(conf_get quake4 ambient "$Q4_AMBIENT_DEFAULT")" || pref r_forceAmbient 0
  # A server that stays in the warmup: a match needs everyone ready and one player more than
  # there are (Q4Max's Server.html: si_useReady, si_minPlayers). Put back after the game.
  if [[ "$opens" == server && "$folder" == q4max && "$(conf_get quake4 warmup off)" == on ]]; then
    print -l -- "set si_warmup 1" "set si_useReady 1" "set si_minPlayers $(( bots + 2 ))" >>"$file"
  fi
  GARGS=()
  [[ "$folder" != q4max ]] || GARGS+=(+set fs_game q4max)
  GARGS+=(+set logFile 2)
  quake4_value r_useSMP >/dev/null || GARGS+=(+set r_useSMP 1)   # read when the game starts
  GARGS+=(+set r_multiSamples 0 +set com_preciseTic 0)
  [[ "$res" != <->x<-> ]] || GARGS+=(+set r_fullscreen 1 +set r_mode -1 +set r_customWidth "${res%x*}" +set r_customHeight "${res#*x}")
  GARGS+=(+exec glmt.cfg)
  if [[ "$opens" == server ]]; then
    if [[ "$folder" == q4max ]]; then
      # Q4Max takes a server's tick from its mode: Duel as the mod's documentation gives it,
      # at this tick
      mkdir -p "$dir/q4max/modes"
      print -l -- "overtime 1" "timelimit 15" "weaponrespawn 15" "tickrate $tick" "gametype 7" >"$dir/q4max/modes/glmt$tick.cfg"
      server=(+set si_allowVoting 1 +set si_mode "glmt$tick")
      # Q4Max's bots (bot_minPlayers counts the player too). They need the map's navigation
      # file, which the mod builds once with runBotAAS (seconds) into q4max/maps.
      if (( bots )); then
        [[ -f "$dir/q4max/maps/$map.maxaas01" ]] || server=(+runBotAAS "$map" $server)
        server=(+set bot_enable 1 +set bot_minPlayers $(( bots + 1 )) $server)
      fi
    fi
    GARGS+=($server +set si_map "$map" +spawnServer)
  fi
  zsh "$here/q4-config.zsh" record "$(quake4_state_file)" "$dir/$folder/Quake4Config.cfg" "$file" -- "${GARGS[@]}" |
    while IFS= read -r line; do say "$line"; done
}

# quake4_mod_install ZIP: Q4Max 0.82 from its zip (moddb.com/mods/q4max/downloads/q4max-082).
# The zip's MD5 is ModDB's own, the two pk4s' are the mod's server page's: MD5 because that is
# what both publish.
quake4_mod_install() {
  local zip=${1:-} dir=$(quake4_dir) sum list into pair f
  md5_of() { md5 -q "$1" 2>/dev/null || md5sum "$1" | cut -d' ' -f1; }
  [[ -n "$zip" && -f "$zip" ]] || fail "No such file: $zip"
  [[ -f "$dir/${G_EXE[quake4]}" ]] || fail "Quake 4 is not installed yet."
  session_here && fail "Quit Steam first."
  mkdir -p "$RUN"
  : >"$RUN/quake4-mod-adding"   # (status says "adding" meanwhile; the lock's end takes it away)
  sum=$(md5_of "$zip")
  [[ "$sum" == "$Q4MAX_ZIP_MD5" ]] || fail "That file is not q4max082.zip (its MD5 is $sum). Nothing was unpacked."
  list=$(unzip -Z1 "$zip")
  if [[ -n "$(print -r -- "$list" | grep -x 'q4max/zz-q4max-game-082.pk4' || true)" ]]; then into="$dir"
  elif [[ -n "$(print -r -- "$list" | grep -x 'zz-q4max-game-082.pk4' || true)" ]]; then into="$dir/q4max"
  else fail "That zip has no zz-q4max-game-082.pk4 where it is expected. Nothing was unpacked."
  fi
  if [[ -e "$dir/q4max" ]]; then
    mkdir -p "$BACKUPS"
    mv "$dir/q4max" "$BACKUPS/q4max.$(date +%Y%m%d-%H%M%S)"
  fi
  mkdir -p "$into"
  unzip -q -o "$zip" -d "$into"
  for pair in "zz-q4max-game-082.pk4 $Q4MAX_GAME_MD5" "zz-q4max-media-082.pk4 $Q4MAX_MEDIA_MD5"; do
    f="$dir/q4max/${pair% *}"
    [[ -f "$f" && "$(md5_of "$f")" == "${pair#* }" ]] || fail "${pair% *} is not Q4Max 0.82's after unpacking."
  done
}
