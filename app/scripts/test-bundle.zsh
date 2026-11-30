#!/bin/zsh
# Checks the bundle app/build.zsh made, without ever running it under its own id and without
# anything on the display: what is in it is read, and what runs is a copy with a test id and
# name of its own (testcopy.zsh), without a window, removed again. On a Mac, after app/build.zsh.
#
#   app/scripts/test-bundle.zsh [folder]     default work/app-bundle-test: the copy's renders
#
# What it checks:
#   - the bundle as it lies there: its Info.plist (the id and the name 0.1.0 has, so that 0.1.0
#     updates to it), its signature, that the backend's files are the repository's and are the
#     set for this one game, the components against their STAMP, the icon, the fonts, the art,
#     and what scripts/check-bundle.zsh looks for (no folder of the build machine, no debug
#     information, not a build for trying out)
#   - the copy: that it would run its own backend, under no folder of its own; that a folder
#     written into its Info.plist (a build for trying out) is what it would hand the backend;
#     and that it draws every state of the window from its own resources
#   - that the run left nothing behind in the Library under the app's ids or names
# The window's model against the backend is scripts/test-window.zsh.
#
# Not covered: the real window, a click, quitting a live app, Sparkle and the update from 0.1.0,
# the move of a real install, the alert about the place the app runs from.
set -uo pipefail
here="${0:A:h}"
app="${here:h}"
repo="${app:h}"
[[ "$(uname -s)" == Darwin ]] || { print -u2 "this runs on a Mac"; exit 1; }
APP="$app/dist/QL on Mac.app"
[[ -d "$APP" ]] || { print -u2 "no $APP: run app/build.zsh"; exit 1; }
out="${1:-$repo/work/app-bundle-test}"
[[ "$out" == /* ]] || out="$PWD/$out"
rm -rf "$out"; mkdir -p "$out"; out="${out:A}"
R="$APP/Contents/Resources"
plist="$APP/Contents/Info.plist"

checks=0 failures=0
ok() { # <what> <command...>
  local what="$1"; shift
  checks=$((checks + 1))
  if "$@" >/dev/null 2>&1; then print -r -- "ok    $what"; else failures=$((failures + 1)); print -r -- "FAIL  $what"; fi
}
key() { plutil -extract "$1" raw "$plist" 2>/dev/null; }
is() { [[ "$1" == "$2" ]]; }
library() {
  local d
  for d in Preferences Caches "Saved Application State" HTTPStorages "Application Support" Logs WebKit; do
    ls -1 ~/Library/"$d" 2>/dev/null | grep -i -E 'qlonmac|ql on mac|quakes on mac' | sed "s|^$d/||; s|^|$d/|"
  done
  true
}
library >"$out/library-before.txt"

# --- the bundle as it lies there -------------------------------------------------------------
lacks=$(sed -n 's/^built without: //p' "$R/VERSIONS")
trying=$(key QOMTestRoot || true)
print -r -- "the bundle: $(sed -n '1,2p' "$R/VERSIONS" | tr '\n' ' ')${lacks:+(built without: $lacks) }${trying:+(for trying out, under $trying)}"
if [[ -z "$trying" ]]; then
  ok "its name and id are 0.1.0's, so that 0.1.0 updates to it" eval '[[ "$(key CFBundleName)" == "QL on Mac" && "$(key CFBundleIdentifier)" == cz.jandrly.qlonmac ]]'
else
  print -r -- "note  a build for trying out: its name and id are its own, and a release refuses it"
fi
ok "version $(key CFBundleShortVersionString), newer than 0.1.0, the same in both keys" eval '[[ "$(key CFBundleShortVersionString)" == "$(key CFBundleVersion)" && "$(key CFBundleShortVersionString)" != 0.1.0 && "$(printf "%s\n" 0.1.0 "$(key CFBundleShortVersionString)" | sort -V | tail -1)" == "$(key CFBundleShortVersionString)" ]]'
ok "macOS 26.5 at least" is "$(key LSMinimumSystemVersion)" 26.5
ok "its program is the one the Info.plist names" eval '[[ -x "$APP/Contents/MacOS/$(key CFBundleExecutable)" ]]'
if [[ -n "$(key SUFeedURL)" ]]; then
  ok "updates: 0.1.0's feed, with a key" eval '[[ "$(key SUFeedURL)" == https://github.com/jdrly/ql-on-mac/releases/latest/download/appcast.xml && -n "$(key SUPublicEDKey)" ]]'
else
  ok "updates are off in this build: no feed, and no key" eval '[[ -z "$(key SUPublicEDKey)" && "$(key SUEnableAutomaticChecks)" == false ]]'
fi
ok "installing an update always takes a click" eval '[[ "$(key SUAutomaticallyUpdate)" == false && "$(key SUAllowsAutomaticUpdates)" == false ]]'
ok "signed, inside out" codesign --verify --deep --strict "$APP"
ok "the icon, the display face with its licence, the game's art" eval '[[ -s "$R/Assets.car" && -s "$R/AppIcon.icns" && -s "$R/Fonts/BarlowCondensed-Bold.ttf" && -s "$R/Licenses/BarlowCondensed-OFL.txt" && -s "$R/Art/ql-steam-library-hero.jpg" && -s "$R/Art/ql-steam-logo.png" ]]'
ok "Sparkle, with its licence" eval '[[ -d "$APP/Contents/Frameworks/Sparkle.framework" && -s "$R/Licenses/Sparkle-LICENSE.txt" ]]'
differ=()
for f in qom.zsh platform.zsh common.zsh games/quakelive.zsh; do cmp -s "$repo/scripts/$f" "$R/$f" || differ+=($f); done
ok "the backend's files are the repository's${differ:+ (missing or other bytes: $differ)}" eval '(( ${#differ} == 0 ))'
ok "its set is this one game's: no other game's file, and 0.1.0's own backend is gone" eval '[[ "$(ls "$R/games")" == quakelive.zsh && ! -e "$R/qlom.zsh" && ! -e "$R/q4-config.zsh" ]]'
ok "the backend can be run" test -x "$R/qom.zsh"
if [[ " $lacks " == *" components "* ]]; then
  print -r -- "note  built without the components: it cannot install, and the window test uses the sandbox's stand-ins"
else
  ok "the components: the six files with their serial and stamp" eval 'for f in winemac.so win32u.so libglmt.dylib opengl32.so winecoreaudio.so opengl32.dll SERIAL STAMP; do [[ -s "$R/components/$f" ]] || exit 1; done'
  ok "they are the staged bytes: each file has the checksum its STAMP names" eval '
    cd "$R/components" && for f in winemac.so win32u.so libglmt.dylib opengl32.so winecoreaudio.so opengl32.dll; do
      [[ "$(shasum -a 256 "$f" | cut -d" " -f1)" == "$(sed -n "s/  $f\$//p" STAMP)" ]] || exit 1
    done'
fi
"$here/check-bundle.zsh" "$APP" >"$out/check-bundle.txt" 2>&1; clean=$?
if [[ -n "$trying" ]]; then
  ok "nothing that must not go out, but for being a build for trying out: $(grep -c . "$out/check-bundle.txt") line" eval '[[ "$(grep -c . "$out/check-bundle.txt")" == 1 ]] && grep -q "^a build for trying things out" "$out/check-bundle.txt"'
else
  ok "nothing that must not go out with a release: no folder of this Mac in any file, no debug information${clean:+}" eval '(( clean == 0 ))'
fi
(( clean == 0 )) || sed 's/^/      /' "$out/check-bundle.txt"

# --- the copy --------------------------------------------------------------------------------
source "$here/testcopy.zsh"
trap 'testcopy_remove' EXIT
trap 'pkill -TERM -P $$ 2>/dev/null; exit 143' INT TERM HUP
testcopy "$APP" cz.jandrly.qlonmac.test "QL on Mac Test"
bin="$TESTCOPY/Contents/MacOS/QLonMac"
unset QOM_SCRIPT QUAKE_KIT_RESOURCES QOM_ROOT
said=$("$bin" --backend 2>/dev/null)
ok "the copy would run its own backend" is "$(print -r -- "$said" | head -1)" "$TESTCOPY/Contents/Resources/qom.zsh"
if [[ -z "$trying" ]]; then
  ok "under no folder of its own: the shared one, as an installed app" is "$(print -r -- "$said" | sed -n 2p)" "root="
  # a build for trying out carries its folder in the Info.plist: the same program with that key
  # (under the home folder, as such a folder is as a rule: check-bundle.zsh must take that for
  # the one finding it is, not for a folder of this Mac in a file besides. Nothing is made
  # there: --backend only says what it would hand over.)
  tryroot="$HOME/qom bundle test/a root"
  plutil -insert QOMTestRoot -string "$tryroot" "$TESTCOPY/Contents/Info.plist"
  codesign --force --sign - "$TESTCOPY" >/dev/null 2>&1
  ok "with a folder written into its Info.plist that folder is what it hands the backend, whatever the environment says" \
    is "$(QOM_ROOT=/somewhere/else "$bin" --backend 2>/dev/null | sed -n 2p)" "root=$tryroot"
  # (check-bundle.zsh ends with 1 when it finds something, which is what is wanted here: its words are read)
  said=$("$here/check-bundle.zsh" "$TESTCOPY" 2>&1 || true)
  ok "and check-bundle.zsh says so, and nothing else" eval '[[ "$said" == "a build for trying things out"* && "$(print -r -- "$said" | grep -c .)" == 1 ]]'
  # the home folder under another key is still a finding of its own
  plutil -insert QOMTestNote -string "$HOME/elsewhere" "$TESTCOPY/Contents/Info.plist"
  said=$("$here/check-bundle.zsh" "$TESTCOPY" 2>&1 || true)
  ok "while the home folder anywhere else in the Info.plist is still named beside it" eval '[[ "$(print -r -- "$said" | grep -c .)" == 2 && "$said" == "names $HOME/: Contents/Info.plist (1 times)"* && "$said" == *"a build for trying things out"* ]]'
  plutil -remove QOMTestNote "$TESTCOPY/Contents/Info.plist"
  plutil -remove QOMTestRoot "$TESTCOPY/Contents/Info.plist"
  codesign --force --sign - "$TESTCOPY" >/dev/null 2>&1
else
  ok "under the folder it was built with" is "$(print -r -- "$said" | sed -n 2p)" "root=$trying"
fi
waited "$bin" --render "$out/renders" >"$out/render.txt" 2>&1
drawn=$(ls "$out/renders" 2>/dev/null | wc -l | tr -d ' ')
ok "it draws every state of the window from its own resources ($drawn pictures)" eval '(( drawn >= 40 )) && grep -q "^rendered $drawn pictures" "$out/render.txt"'

# --- nothing left behind ---------------------------------------------------------------------
left=$(ps -axww -o pid=,command= | grep -F -- "$TESTCOPY_DIR" | grep -v grep || true)
ok "no process of the copy is left running${left:+ ($left)}" eval '[[ -z "$left" ]]'
copy="$TESTCOPY"
testcopy_remove
library >"$out/library-after.txt"
new=$(comm -13 "$out/library-before.txt" "$out/library-after.txt")
ok "nothing new in the Library under the app's ids or names${new:+ ($(print -r -- $new | tr '\n' ' '))}" eval '[[ -z "$new" ]]'
ok "the copy is gone" eval '[[ ! -e "$copy" ]]'

print -r -- "$(( checks - failures )) passed, $failures failed"
(( failures == 0 ))
