#!/bin/zsh
# The window's model against the shared backend, in a sandbox: the app's own binary and its own
# backend (the bundle's Resources/qom.zsh), run without a window (QLonMac --drive,
# src/native/Drive.swift), on the stand-ins of scripts/test-platform.zsh. No Wine starts and
# nothing of a real install is touched. On a Mac, after app/build.zsh. What runs is a copy of
# the built app under a test id (testcopy.zsh), never the app under its own.
#
#   app/scripts/test-window.zsh [folder]      default work/app-drive: the checks as text, each
#                                             stage of the window as a PNG
#
# The scenarios, each from a sandbox of its own state:
#   place     where the app may run from (by the path alone)
#   move      a made-up QL on Mac 0.1.0 install beside the sandbox, as the update from 0.1.0
#             finds it: the move waits for a Wine that still runs, refuses an install meanwhile,
#             then runs by itself; Steam's login, the game and the settings arrive
#   install   from nothing: Download on Steam to its end, the wait for Steam's download
#   ready     the game is in Steam: the settings, a whole start stage by stage, the question
#             before Steam is quit, quitting the app, a start that fails, Uninstall
# While the app's tool runs, python3, perl and shasum are stand-ins that fail and write down
# that they were asked: a Mac without Apple's command line tools has only stubs of them, and
# nothing the app runs may need one.
#
# Not covered: clicks, the real window, a real Wine session, a real 0.1.0 install.
set -euo pipefail
here="${0:A:h}"
repo="${here:h:h}"
out="${1:-$repo/work/app-drive}"
[[ "$out" == /* ]] || out="$PWD/$out"
APP="$repo/app/dist/QL on Mac.app"
[[ -x "$APP/Contents/MacOS/QLonMac" ]] || { print -u2 "no built app: run app/build.zsh first"; exit 1; }
[[ -z "$(plutil -extract QOMTestRoot raw "$APP/Contents/Info.plist" 2>/dev/null || true)" ]] ||
  { print -u2 "the built app is one for trying out (it carries a folder of its own): build it plainly for this test"; exit 1; }
source "$here/testcopy.zsh"
trap 'testcopy_remove' EXIT
trap 'pkill -TERM -P $$ 2>/dev/null; exit 143' INT TERM HUP
testcopy "$APP" cz.jandrly.qlonmac.test "QL on Mac Test"
bin="$TESTCOPY/Contents/MacOS/QLonMac"

box="$repo/work/ql-sandbox"
QOM_TEST_SANDBOX_ONLY=1 "$repo/scripts/test-platform.zsh" "$box"
box="${box:A}"
export QOM_ROOT="$box/root" QOM_TEST_ENGINE="$box/engine.tar.xz" QOM_TEST_STEAM="$box/SteamSetup.exe"
unset QOM_SHARED QOM_COMPONENTS QOM_BUNDLES QOM_TEST_RUNNING QOM_CONFIRMED QL_WORK QL_ENGINE QL_DOWNLOADS QL_LOGS QOM_SCRIPT QUAKE_KIT_RESOURCES
export QL_FOCUS=0
# a bundle built without the components: the sandbox's stand-ins for them
[[ -f "$TESTCOPY/Contents/Resources/components/STAMP" ]] || export QOM_COMPONENTS="$box/res/components"
rm -rf "$out"
mkdir -p "$out"

# stand-ins for what a Mac without Apple's command line tools has only stubs of
stubs="$box/stubs"
mkdir -p "$stubs"
for tool in python3 python perl shasum; do
  print -r -- "#!/bin/sh
echo \"$tool \$*\" >>\"$stubs/asked\"
exit 127" >"$stubs/$tool"
  chmod +x "$stubs/$tool"
done
: >"$stubs/asked"
# (a scenario that fails does not stop the ones after it: each starts from a state made here)
failed=()
tool() { PATH="$stubs:$PATH" waited "$bin" --drive "$out" "$@" || failed+=($1); }

tool place

# a QL on Mac 0.1.0 install as the update finds it: its bottle with Steam, the login and the
# game, its settings, its engine, and the engine's archive in its cache
old="$QOM_ROOT/old/QL on Mac"
osteam="$old/bottle/drive_c/Program Files (x86)/Steam"
mkdir -p "$osteam/steamapps/common/Quake Live" "$osteam/config" "$old/engine" "$QOM_ROOT/old/cache"
print -r -- "the old registry" >"$old/bottle/system.reg"; : >"$old/bottle/user.reg"; print -r -- on >"$old/bottle/.ql-retina"
print -r -- 1794897899 >"$old/bottle/.update-timestamp"
: >"$osteam/steam.exe"; : >"$osteam/steamapps/common/Quake Live/quakelive_steam.exe"; print -r -- "the login" >"$osteam/config/loginusers.vdf"
printf '"AppState"\n{\n\t"StateFlags"\t\t"4"\n}\n' >"$osteam/steamapps/appmanifest_282440.acf"
printf 'fps=125\nretina=off\nquitsteam=off\nsteambg=on\n' >"$old/settings.conf"
cp "$QOM_TEST_ENGINE" "$QOM_ROOT/old/cache/"
tool move

# from nothing, with no older install
rm -rf "$QOM_ROOT"
tool install

# Steam finished the download
steam="$QOM_ROOT/support/bottle/drive_c/Program Files (x86)/Steam"
mkdir -p "$steam/steamapps/common/Quake Live"
: >"$steam/steamapps/common/Quake Live/quakelive_steam.exe"
sed -i.bak 's/"1026"/"4"/' "$steam/steamapps/appmanifest_282440.acf"
tool ready

if [[ -s "$stubs/asked" ]]; then
  print -r -- "FAIL  something the app ran asked for a tool a Mac may have only a stub of:"
  sort "$stubs/asked" | uniq -c | head -10
  exit 1
fi
print -r -- "ok    nothing the app ran asked for python3, perl or shasum"
(( ${#failed} == 0 )) || { print -r -- "FAILED scenarios: $failed"; exit 1; }
