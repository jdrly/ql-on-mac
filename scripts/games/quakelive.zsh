# Quake Live for the platform's backend (scripts/qom.zsh). Sourced.
#
# Settings (settings/quakelive.conf):  fps 125|250
# A start sets the frame cap, vsync off (it would hold the game at the display's refresh rate)
# and fullscreen at the display's own size. Nothing else: the rest is the player's config.
quakelive_keys() { print -r -- "fps=125 fps=250"; }
quakelive_fps() { local v=$(conf_get quakelive fps 250); [[ "$v" == 125 || "$v" == 250 ]] || v=250; print -r -- $v; }
quakelive_status() { print -r -- "fps=$(quakelive_fps)"; }
# quakelive_prepare: the game's arguments in GARGS
quakelive_prepare() {
  local res=$(game_resolution)
  GARGS=(+set com_maxfps "$(quakelive_fps)" +set r_swapInterval 0)
  [[ "$res" != <->x<-> ]] || GARGS+=(+set r_fullscreen 1 +set r_mode -1 +set r_customWidth "${res%x*}" +set r_customHeight "${res#*x}")
}
