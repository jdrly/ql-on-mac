#!/bin/zsh
# QL on Mac before its release, tried on this Mac without touching the installed 0.1.0: the
# app works on an APFS clone of that install (seconds, and no space until something changes),
# in a folder of its own that is written into the build.
#
#   QL_ON_MAC_COMPONENTS=<folder> app/scripts/try.zsh test
#       clones the 0.1.0 install into ~/ql-0.2.0-test, builds the app for that folder (its id
#       is cz.jandrly.qlonmac.test, its name "QL on Mac Test") and opens it. The window moves
#       the clone by itself; Play then starts Steam and the game from it. STARTS WINE.
#   QL_ON_MAC_COMPONENTS=<folder> app/scripts/try.zsh update
#       clones the install into ~/ql-0.2.0-update-test, builds the app for that folder under
#       the released id with the feed's key, and runs update-test.zsh: a signed copy behind a
#       feed on this Mac, and the lines that are left (0.1.0 updating itself to this build).
#       Signs with the keychain's Developer ID and Sparkle key. The app that updates is the
#       installed one if it is the released 0.1.0; QL_ON_MAC_OLD=<QL-on-Mac-0.1.0.dmg> names
#       the released disk image where it is not (an app built by hand never updates).
#   app/scripts/try.zsh clean
#       removes both folders, the built app and the test app's preferences. Not while Wine runs.
#
# QL_ON_MAC_COMPONENTS is the engine's staged components (the six files, SERIAL, STAMP;
# scripts/engine.zsh makes them). app/CHECKS-0.2.0.md says what should be seen at each step.
#
# For a check of this script itself: QL_TRY_OLD, QL_TRY_OLD_CACHE, QL_TRY_ROOT and
# QL_TRY_UPDATE_ROOT put the four folders elsewhere, and QL_TRY_BUILD_ONLY=1 stops after the
# build (nothing is opened, nothing is signed).
set -euo pipefail
here="${0:A:h}"
app="${here:h}"
[[ "$(uname -s)" == Darwin ]] || { print -u2 "this runs on a Mac"; exit 1; }
fail() { print -u2 -r -- "$*"; exit 1; }
say() { print -r -- "[try] $*"; }

OLD="${QL_TRY_OLD:-$HOME/Library/Application Support/QL on Mac}"
OLD_CACHE="${QL_TRY_OLD_CACHE:-$HOME/Library/Caches/QL on Mac/downloads}"
ROOT="${QL_TRY_ROOT:-$HOME/ql-0.2.0-test}"
UPDATE_ROOT="${QL_TRY_UPDATE_ROOT:-$HOME/ql-0.2.0-update-test}"
TEST_ID=cz.jandrly.qlonmac.test
FEED_URL="${QL_ON_MAC_FEED_URL:-https://github.com/jdrly/ql-on-mac/releases/latest/download/appcast.xml}"
FEED_KEY="${QL_ON_MAC_ED_PUBLIC_KEY:-yfxY4ORQfPcQWUMIenGgR0JIBYcL3+Osi3BP4KmPAH8=}"
BUILT="$app/dist/QL on Mac.app"

wine_runs() { pgrep -f wineserver >/dev/null 2>&1; }
built_runs() { pgrep -f "$BUILT/Contents/MacOS/" >/dev/null 2>&1; }

before() { # <the folder for this try>
  [[ -f "${QL_ON_MAC_COMPONENTS:-}/STAMP" ]] ||
    fail "QL_ON_MAC_COMPONENTS=<folder> is needed: the engine's staged components (scripts/engine.zsh makes them)"
  [[ -d "$OLD/bottle" ]] || fail "no QL on Mac 0.1.0 install in $OLD (no bottle there)"
  [[ ! -e "$1" ]] || fail "$1 is there from an earlier try: app/scripts/try.zsh clean first"
  ! wine_runs || fail "Wine runs (QL on Mac, Steam or a game): quit it first. A clone of a bottle in use is no test."
  ! built_runs || fail "the app built here before still runs: quit it first"
}

clone() { # <the folder for this try>
  mkdir -p "$1/old"
  cp -c -R "$OLD" "$1/old/QL on Mac"
  [[ ! -d "$OLD_CACHE" ]] || cp -c -R "$OLD_CACHE" "$1/old/cache"
  say "the 0.1.0 install is cloned into $1/old ($(ls "$1/old/QL on Mac" | tr '\n' ' '))"
}

case "${1:-}" in
  test)
    before "$ROOT"
    clone "$ROOT"
    QL_ON_MAC_TEST_ROOT="$ROOT" QL_ON_MAC_FEED_URL= QL_ON_MAC_ED_PUBLIC_KEY= "$app/build.zsh"
    [[ "$(plutil -extract QOMTestRoot raw "$BUILT/Contents/Info.plist")" == "$ROOT" ]] || fail "the build does not carry $ROOT: not opened"
    [[ "$(plutil -extract CFBundleIdentifier raw "$BUILT/Contents/Info.plist")" == "$TEST_ID" ]] || fail "the build's id is not $TEST_ID: not opened"
    [[ -z "${QL_TRY_BUILD_ONLY:-}" ]] || { say "built, not opened: $BUILT"; exit 0; }
    say "opening it. It keeps everything under $ROOT; the installed QL on Mac is not touched."
    open "$BUILT"
    ;;
  update)
    before "$UPDATE_ROOT"
    clone "$UPDATE_ROOT"
    QL_ON_MAC_TEST_ROOT="$UPDATE_ROOT" QL_ON_MAC_TEST_KEEP_ID=1 QL_ON_MAC_FEED_URL="$FEED_URL" QL_ON_MAC_ED_PUBLIC_KEY="$FEED_KEY" "$app/build.zsh"
    [[ "$(plutil -extract QOMTestRoot raw "$BUILT/Contents/Info.plist")" == "$UPDATE_ROOT" ]] || fail "the build does not carry $UPDATE_ROOT: nothing more is done"
    [[ -z "${QL_TRY_BUILD_ONLY:-}" ]] || { say "built, nothing signed: $BUILT"; exit 0; }
    "$here/update-test.zsh"
    ;;
  clean)
    ! wine_runs || fail "Wine runs: quit the app that was tried (it quits its Steam), or the game, first"
    ! built_runs || fail "the app built here still runs: quit it first"
    for folder in "$ROOT" "$UPDATE_ROOT"; do
      [[ -e "$folder" ]] || continue
      [[ -d "$folder/old" ]] || fail "$folder is not a folder this script made (no old/ in it): left alone"
      rm -rf "$folder"
      say "removed $folder"
    done
    rm -rf "$BUILT"
    defaults delete "$TEST_ID" >/dev/null 2>&1 || true
    rm -rf "$HOME/Library/Saved Application State/$TEST_ID.savedState" "$HOME/Library/Caches/$TEST_ID" "$HOME/Library/HTTPStorages/$TEST_ID"
    say "the built app and the preferences of $TEST_ID are gone"
    if defaults read cz.jandrly.qlonmac SUFeedURL >/dev/null 2>&1; then
      say "STILL SET: the installed QL on Mac reads a feed on this Mac. Take it back with:"
      say "  defaults delete cz.jandrly.qlonmac SUFeedURL"
    fi
    ;;
  *)
    fail "usage: QL_ON_MAC_COMPONENTS=<folder> app/scripts/try.zsh test | update, then app/scripts/try.zsh clean"
    ;;
esac
