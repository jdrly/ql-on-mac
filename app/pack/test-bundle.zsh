#!/bin/zsh
# Checks the bundle app/pack/build.zsh made, without ever running it under its own id and
# without anything on the display: what is in it is read, and what runs is a copy with a test
# id and name of its own, driven without a window in the sandbox of scripts/test-platform.zsh,
# and removed again. On a Mac, after app/pack/build.zsh.
#
#   app/pack/test-bundle.zsh [folder]     default work/pack-bundle-test: the checks as text, the
#                                         copy's renders and its drive's pictures
#
# What it checks:
#   - the bundle as it lies there: its Info.plist, its signature inside out, that the backend's
#     files are the set scripts/test-platform.zsh lays out for its sandbox (every file, the same
#     bytes, the scripts executable), the icon, the fonts, the art, and that none of this app's
#     own files names a folder of the build machine
#   - the copy: that it runs its own backend, draws every state of the window from its own
#     resources, and passes the pack's drive (app/games/pack/test-window.zsh) with its own
#     backend, components and nested games; what the bundle was built without is the sandbox's
#     stand-in, and the result says so
#   - that the run left nothing behind in the Library under either id or name
#
# Not covered: the real window, a click, quitting a live app, Sparkle, the icon as macOS draws
# it, and a nested game's bundle taken for a game by macOS (nothing here opens one: Play goes to
# the sandbox's stand-in for `open`).
set -uo pipefail
here="${0:A:h}"
app="${here:h}"
repo="${app:h}"
[[ "$(uname -s)" == Darwin ]] || { print -u2 "this runs on a Mac"; exit 1; }
APP="$app/dist/Quakes on Mac.app"
[[ -d "$APP" ]] || { print -u2 "no $APP: run app/pack/build.zsh"; exit 1; }
out="${1:-$repo/work/pack-bundle-test}"
[[ "$out" == /* ]] || out="$PWD/$out"
rm -rf "$out"; mkdir -p "$out"
out="${out:A}"   # (as a program started from there sees its own path: on a Mac /tmp is a link)
R="$APP/Contents/Resources"
plist="$APP/Contents/Info.plist"
TEST_ID=cz.jandrly.quakesonmac.test
TEST_NAME="Quakes on Mac Test"

checks=0 failures=0
ok() { # <what> <command...>
  local what="$1"; shift
  checks=$((checks + 1))
  if "$@" >/dev/null 2>&1; then print -r -- "ok    $what"; else failures=$((failures + 1)); print -r -- "FAIL  $what"; fi
}
key() { plutil -extract "$1" raw "$plist" 2>/dev/null; }
is() { [[ "$1" == "$2" ]]; }

# what is in the Library under the app's ids and names, before anything runs
library() {
  local d
  for d in Preferences Caches "Saved Application State" HTTPStorages "Application Support" Logs WebKit; do
    ls -1 ~/Library/"$d" 2>/dev/null | grep -i -E 'quakesonmac|quakes on mac' | sed "s|^|$d/|"
  done
  true
}
library >"$out/library-before.txt"

# --- the bundle as it lies there -------------------------------------------------------------
lacks=$(sed -n 's/^built without: //p' "$R/VERSIONS")
print -r -- "the bundle: $(sed -n '1,2p' "$R/VERSIONS" | tr '\n' ' ')${lacks:+(built without: $lacks)}"
ok "its name and id" eval '[[ "$(key CFBundleName)" == "Quakes on Mac" && "$(key CFBundleDisplayName)" == "Quakes on Mac" && "$(key CFBundleIdentifier)" == cz.jandrly.quakesonmac ]]'
ok "macOS 26.5 at least" is "$(key LSMinimumSystemVersion)" 26.5
ok "its program is the one the Info.plist names" eval '[[ -x "$APP/Contents/MacOS/$(key CFBundleExecutable)" ]]'
if [[ -n "$(key SUFeedURL)" ]]; then
  ok "updates: the feed of the pack's releases, with a key" eval '[[ "$(key SUFeedURL)" == https://github.com/jdrly/quakes-on-mac/releases/latest/download/appcast.xml && -n "$(key SUPublicEDKey)" ]]'
else
  ok "updates are off: no feed, and no key" eval '[[ -z "$(key SUPublicEDKey)" && "$(key SUEnableAutomaticChecks)" == false ]]'
fi
ok "installing an update always takes a click" eval '[[ "$(key SUAutomaticallyUpdate)" == false && "$(key SUAllowsAutomaticUpdates)" == false ]]'
ok "signed, inside out" codesign --verify --deep --strict "$APP"
ok "the icon: the compiled document and the fallback" eval '[[ -s "$R/Assets.car" && -s "$R/AppIcon.icns" && "$(key CFBundleIconName)" == AppIcon ]]'
ok "the display face, with its licence" eval '[[ -s "$R/Fonts/BarlowCondensed-Bold.ttf" && -s "$R/Licenses/BarlowCondensed-OFL.txt" ]]'
ok "the four games' art and the pack's mark" eval 'for f in q1 q2 q4 ql; do [[ -s "$R/Art/$f-steam-library-hero.jpg" && -s "$R/Art/$f-steam-logo.png" ]] || exit 1; done; [[ -s "$R/Art/pack-mark.png" ]]'
ok "Sparkle, with its licence" eval '[[ -d "$APP/Contents/Frameworks/Sparkle.framework" && -s "$R/Licenses/Sparkle-LICENSE.txt" ]]'

# the backend's files against the sandbox's own layout of them (made here, nothing run in it)
box="$out/layout"
QOM_TEST_SANDBOX_ONLY=1 "$repo/scripts/test-platform.zsh" "$box" >/dev/null 2>&1
box="${box:A}"
wanted=("${(@f)$(cd "$box/res" && find . -type f ! -path './components/*' ! -path './Games/*' | sed 's|^\./||' | sort)}")
ok "the sandbox lays out a backend to compare with (${#wanted} files)" eval '(( ${#wanted} >= 10 ))'
missing=() differ=()
for f in $wanted; do
  if [[ ! -f "$R/$f" ]]; then missing+=($f); elif ! cmp -s "$box/res/$f" "$R/$f"; then differ+=($f); fi
done
ok "every file of the backend is in the bundle${missing:+ (missing: $missing)}" eval '(( ${#missing} == 0 ))'
ok "and is the repository's${differ:+ (other bytes: $differ)}" eval '(( ${#differ} == 0 ))'
ok "the scripts that are called can be run" eval '[[ -x "$R/qom.zsh" && -x "$R/q1.zsh" && -x "$R/q2.zsh" ]]'
if [[ " $lacks " == *" components "* ]]; then
  print -r -- "note  built without the components: the sandbox's stand-ins are used below"
else
  ok "the components: the six files with their serial and stamp" eval 'for f in winemac.so win32u.so libglmt.dylib opengl32.so winecoreaudio.so opengl32.dll SERIAL STAMP; do [[ -s "$R/components/$f" ]] || exit 1; done'
  ok "they are the staged bytes: each file has the checksum its STAMP names" eval '
    cd "$R/components" && for f in winemac.so win32u.so libglmt.dylib opengl32.so winecoreaudio.so opengl32.dll; do
      [[ "$(shasum -a 256 "$f" | cut -d" " -f1)" == "$(sed -n "s/  $f\$//p" STAMP)" ]] || exit 1
    done'
fi
for name in ezQuake.app Q2PRO.app; do
  if [[ " $lacks " == *" $name "* ]]; then
    print -r -- "note  built without $name: the sandbox's stand-in is used below"
  else
    ok "$name is nested, signed, a game to macOS, and has no window or backend of its own" eval '
      b="$R/Games/'$name'"
      codesign --verify --strict "$b" && [[ "$(plutil -extract LSSupportsGameMode raw "$b/Contents/Info.plist")" == true ]] &&
      ! grep -q "^window " "$b/Contents/Resources/launcher.conf" && [[ ! -e "$b/Contents/Resources/scripts/qom.zsh" ]]'
  fi
done
# no folder of the build machine in this app's own files (the nested games and Sparkle are their
# builds' to answer for; what they hold is counted and printed)
pattern="$HOME/|${repo:A}|/private/tmp/|/tmp/qom"
own=$(cd "$APP/Contents" && LC_ALL=C grep -r -a -l -E "$pattern" MacOS Info.plist Resources 2>/dev/null | grep -v '^Resources/Games/' || true)
ok "none of the app's own files names a folder of the build machine${own:+ ($(print -r -- $own | tr '\n' ' '))}" eval '[[ -z "$own" ]]'
others=$(cd "$APP/Contents" && LC_ALL=C grep -r -a -l -E "$pattern" Resources/Games Frameworks 2>/dev/null | wc -l | tr -d ' ')
print -r -- "note  files of the nested games and of Sparkle that name such a folder: $others"

# --- the copy --------------------------------------------------------------------------------
# In a scratch folder of its own, outside the folder the results go to (which a caller may keep
# or send on), and removed whatever ends this script (../scripts/testcopy.zsh). What takes long
# runs in the background and is waited for, so that a signal is acted on at once: what was
# started is ended, the copy removed.
source "$app/scripts/testcopy.zsh"
trap 'testcopy_remove' EXIT
trap 'pkill -TERM -P $$ 2>/dev/null; exit 143' INT TERM HUP
testcopy "$APP" "$TEST_ID" "$TEST_NAME"
copy="$TESTCOPY"
scratch="$TESTCOPY_DIR"
ok "a copy under a test id of its own, signed" eval 'codesign --verify --strict "$copy" && [[ "$(plutil -extract CFBundleIdentifier raw "$copy/Contents/Info.plist")" == "$TEST_ID" ]]'
bin="$copy/Contents/MacOS/QuakesOnMac"
# (nothing of a sandbox or of a caller's backend may reach these two runs)
unset QOM_SCRIPT QUAKE_KIT_RESOURCES QOM_ROOT
ok "the copy would run its own backend" is "$("$bin" --backend 2>/dev/null)" "${copy:A}/Contents/Resources/qom.zsh"
waited "$bin" --render "$out/renders" >"$out/render.txt" 2>&1
drawn=$(ls "$out/renders" 2>/dev/null | wc -l | tr -d ' ')
ok "it draws every state of the window from its own resources ($drawn pictures)" eval '(( drawn >= 30 )) && grep -q "^rendered $drawn pictures" "$out/render.txt"'

standins=()
[[ " $lacks " != *" components "* ]] || standins+=(components)
[[ " $lacks " != *".app "* && " $lacks " != *".app" ]] || standins+=(games)
PACK_TEST_BUNDLE="${copy:A}" PACK_TEST_STANDINS="$standins" waited "$app/games/pack/test-window.zsh" "$out/drive" >"$out/drive.txt" 2>&1
drive=$?
grep -E '^FAIL' "$out/drive.txt"
ok "the pack's drive with the copy's own program and backend${standins:+ (the sandbox's stand-ins for: $standins)}: $(grep -c '^ok' "$out/drive.txt") checks" eval '(( drive == 0 )) && [[ "$(grep -c "passed, 0 failed" "$out/drive.txt")" == 4 ]]'

# --- nothing left behind ---------------------------------------------------------------------
left=$(ps -axww -o pid=,command= | grep -F -- "$scratch" | grep -v grep || true)
ok "no process of the copy is left running${left:+ ($left)}" eval '[[ -z "$left" ]]'
rm -rf "$scratch" "$box"
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -u "$copy" >/dev/null 2>&1 || true
library >"$out/library-after.txt"
new=$(comm -13 "$out/library-before.txt" "$out/library-after.txt")
ok "nothing new in the Library under the app's ids or names${new:+ ($(print -r -- $new | tr '\n' ' '))}" eval '[[ -z "$new" ]]'
ok "the copy is gone" eval '[[ ! -e "$copy" ]]'

print -r -- "$(( checks - failures )) passed, $failures failed"
(( failures == 0 ))
