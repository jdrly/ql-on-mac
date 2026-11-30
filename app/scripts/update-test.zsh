#!/bin/zsh
# Prepares the update from QL on Mac 0.1.0 to the build in app/dist through a feed on this Mac,
# so that the update can be tried before anything is published. Nothing leaves the Mac.
#
#   app/scripts/update-test.zsh [port]      default port 8757
#   app/scripts/update-test.zsh old <QL-on-Mac-0.1.0.dmg | App.app>
#                                           only the copy of 0.1.0 that is to update, from the
#                                           released disk image or an app, beside a feed made before
#
# The 0.1.0 that updates has to be the released one: it is what people have. An app built by
# hand (app/build.zsh without the feed's variables) has no feed and no key, its Check Now is
# greyed out, and it can never update. So the copy is checked: QL_ON_MAC_OLD names where it comes
# from (the released disk image, or an app); left out, the installed app is taken if it is a
# released one, and if it is not, the lines say so and name the disk image.
#
# It needs a build that is safe to update to: one for trying things out that kept the released
# id, with the feed's key in it (app/build.zsh's header):
#   QL_ON_MAC_TEST_ROOT=/abs/folder QL_ON_MAC_TEST_KEEP_ID=1 QL_ON_MAC_COMPONENTS=<folder> \
#   QL_ON_MAC_FEED_URL=https://github.com/jdrly/ql-on-mac/releases/latest/download/appcast.xml \
#   QL_ON_MAC_ED_PUBLIC_KEY=<the key> app/build.zsh
# The updated app is relaunched by Sparkle with no environment of ours, under the released id:
# without the folder written into it, it would move the real 0.1.0 install at that moment. This
# script refuses any other build.
#
# What it does: signs a copy of that build with the Developer ID (hardened runtime, as a release,
# not notarized), zips it, and has Sparkle's generate_appcast sign the feed with the keychain's
# EdDSA key, with http://localhost:<port>/ as where the archive is fetched from (Sparkle takes
# http and https only, no file URLs). Then it prints the lines that are left: serving the
# folder, pointing a copy of 0.1.0 at it, opening that copy, and taking it all back.
#
# By Sparkle 2.10.0's source (read, not run): a feed URL in the app's preferences wins over the
# one in its Info.plist, and that is for every app with that id, the installed one too, until
# it is deleted again. Not known: whether macOS lets the app fetch from http://localhost with no
# exception in its Info.plist (Sparkle's own test app does exactly that).
set -euo pipefail
here="${0:A:h:h}"
repo="${here:h}"
cd "$here"
OLD_ONLY="" OLD_FROM=""
if [[ "${1:-}" == old ]]; then
  OLD_ONLY=1 OLD_FROM="${2:?usage: update-test.zsh old <QL-on-Mac-0.1.0.dmg | App.app>}"
  [[ "$OLD_FROM" == /* ]] || OLD_FROM="$OLDPWD/$OLD_FROM"
  shift 2
fi
PORT="${1:-8757}"
[[ "$(uname -s)" == Darwin ]] || { print -u2 "this runs on a Mac"; exit 1; }
fail() { print -u2 -r -- "$*"; exit 1; }
say() { print -r -- "[update-test] $*"; }

SRC="dist/QL on Mac.app"
plist="$SRC/Contents/Info.plist"
[[ -d "$SRC" ]] || fail "no $SRC: run app/build.zsh (this script's header has the variables)"
key() { plutil -extract "$1" raw "$plist" 2>/dev/null || true; }
ROOT=$(key QOMTestRoot)
VERSION=$(key CFBundleShortVersionString)
[[ -n "$ROOT" ]] || fail "the build in dist is a plain one: updated to, it would move the real 0.1.0 install. Build with QL_ON_MAC_TEST_ROOT and QL_ON_MAC_TEST_KEEP_ID=1."
[[ "$(key CFBundleIdentifier)" == cz.jandrly.qlonmac && "$(key CFBundleName)" == "QL on Mac" ]] ||
  fail "the build in dist has another id or name than 0.1.0: Sparkle in 0.1.0 would not take it. Build with QL_ON_MAC_TEST_KEEP_ID=1."
PUBLIC=$(key SUPublicEDKey)
[[ -n "$PUBLIC" ]] || fail "the build in dist has no feed key: build with QL_ON_MAC_FEED_URL and QL_ON_MAC_ED_PUBLIC_KEY"
[[ -f "$SRC/Contents/Resources/components/STAMP" ]] || fail "the build in dist has no components: build with QL_ON_MAC_COMPONENTS"

OUT="$repo/work/update-test"
OLD="$OUT/0.1.0/QL on Mac.app"
OLD_IMAGE_URL=https://github.com/jdrly/ql-on-mac/releases/download/v0.1.0/QL-on-Mac-0.1.0.dmg
# Makes $OLD from a disk image or an app, and keeps it only if it is an app that can update to
# this build: the released id, a feed, this build's key, another version. Otherwise it says why
# in old_why and returns 1.
old_why="" OLD_VERSION=""
old_copy() { # <a .dmg or an .app>
  old_copy_try "$1" && return 0
  rm -rf "$OUT/0.1.0"   # nothing half made stays
  return 1
}
old_copy_try() {
  local from=$1 mnt="$OUT/old-image" p v id feed k
  local -a apps
  old_why=""
  rm -rf "$OUT/0.1.0"; mkdir -p "$OUT/0.1.0"
  if [[ "$from" == *.dmg ]]; then
    [[ -f "$from" ]] || { old_why="there is no disk image $from"; return 1; }
    mkdir -p "$mnt"
    if ! hdiutil attach -nobrowse -readonly -mountpoint "$mnt" "$from" >/dev/null 2>&1; then
      rmdir "$mnt" 2>/dev/null || true
      old_why="the disk image $from could not be opened"; return 1
    fi
    apps=("$mnt"/*.app(N))
    if (( $#apps )); then ditto "$apps[1]" "$OLD"; fi
    hdiutil detach "$mnt" >/dev/null 2>&1 || hdiutil detach -force "$mnt" >/dev/null 2>&1 || true
    rmdir "$mnt" 2>/dev/null || true
    [[ -d "$OLD" ]] || { old_why="there is no app in the disk image $from"; return 1; }
  else
    [[ -d "$from/Contents" ]] || { old_why="there is no app $from"; return 1; }
    ditto "$from" "$OLD"
  fi
  p="$OLD/Contents/Info.plist"
  v=$(plutil -extract CFBundleShortVersionString raw "$p" 2>/dev/null || true)
  id=$(plutil -extract CFBundleIdentifier raw "$p" 2>/dev/null || true)
  feed=$(plutil -extract SUFeedURL raw "$p" 2>/dev/null || true)
  k=$(plutil -extract SUPublicEDKey raw "$p" 2>/dev/null || true)
  if [[ "$id" != cz.jandrly.qlonmac ]]; then old_why="its id is ${id:-not set}, not cz.jandrly.qlonmac"
  elif [[ -z "$feed" || -z "$k" ]]; then old_why="it is a build without an update feed (made by hand, not the released app): its Check Now is greyed out and it never updates"
  elif [[ "$k" != "$PUBLIC" ]]; then old_why="its update key is not this build's: it would refuse the update"
  elif [[ "$v" == "$VERSION" ]]; then old_why="it is $VERSION already: nothing to update"
  fi
  [[ -z "$old_why" ]] || return 1
  OLD_VERSION=$v
}
if [[ -n "$OLD_ONLY" ]]; then
  [[ -f "$OUT/feed/appcast.xml" ]] || fail "no feed in $OUT/feed yet: run app/scripts/update-test.zsh first"
  old_copy "$OLD_FROM" || fail "$OLD_FROM cannot be the app that updates: $old_why"
  say "the app to update is ready: $OLD ($OLD_VERSION, from $OLD_FROM). Go on with step 2."
  exit 0
fi
[[ "$VERSION" != 0.1.0 ]] || fail "the build in dist is 0.1.0: nothing to update to"
# nothing else may be wrong with it: only that it is one for trying out
found=$("$here/scripts/check-bundle.zsh" "$SRC" || true)
[[ "$(print -r -- "$found" | grep -c .)" == 1 && "$found" == "a build for trying things out"* ]] || { print -u2 -r -- "$found"; fail "the bundle has more than its test folder to object to (above)"; }
SPARKLE_BIN="$here/.cache/sparkle-$(sed -n 's/^SPARKLE_VERSION=//p' build.zsh)/bin"
[[ -x "$SPARKLE_BIN/generate_appcast" ]] || fail "no $SPARKLE_BIN: run app/build.zsh"
mine=$("$SPARKLE_BIN/generate_keys" -p)
[[ "$mine" == "$PUBLIC" ]] || fail "the build's SUPublicEDKey is not the keychain's Sparkle key ($mine): 0.1.0 would refuse the update"
IDENTITY="${IDENTITY:-$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)}"
[[ -n "$IDENTITY" ]] || fail "no Developer ID Application identity in the keychain"

rm -rf "$OUT"
mkdir -p "$OUT/feed"
APP="$OUT/signed/QL on Mac.app"
mkdir -p "$OUT/signed"
ditto "$SRC" "$APP"
xattr -cr "$APP"
say "signing a copy as $IDENTITY (hardened runtime, as a release; not notarized)"
sign() { codesign --force --timestamp --options runtime --sign "$IDENTITY" "$@"; }
for f in "$APP"/Contents/Resources/components/*.(so|dylib)(N); do sign "$f"; done
fw="$APP/Contents/Frameworks/Sparkle.framework"
sign "$fw/Versions/B/Autoupdate"
sign "$fw/Versions/B/Updater.app"
sign "$fw"
sign --entitlements "$here/src/entitlements.plist" "$APP"
codesign --verify --strict --deep "$APP"
ZIP="$OUT/feed/QL-on-Mac-$VERSION.zip"
ditto -c -k --keepParent "$APP" "$ZIP"
# the version's notes inside the feed's item, as release.zsh puts them there: what the update's
# window shows
NOTES="$here/release-notes/$VERSION.md"
[[ -f "$NOTES" ]] || fail "no $NOTES: the update's window would show no notes"
cp "$NOTES" "$OUT/feed/QL-on-Mac-$VERSION.md"
say "building the feed for http://localhost:$PORT/"
"$SPARKLE_BIN/generate_appcast" --maximum-versions 1 --embed-release-notes --download-url-prefix "http://localhost:$PORT/" -o "$OUT/feed/appcast.xml" "$OUT/feed"
# (said, not fatal: the update can be tried without its notes)
grep -q '<description' "$OUT/feed/appcast.xml" || say "NOTE: the feed's item carries no notes ($OUT/feed/appcast.xml): the update's window will show none"
grep -q 'sparkle:edSignature=' "$OUT/feed/appcast.xml" || fail "the feed's item is not signed: $OUT/feed/appcast.xml"
grep -q "url=\"http://localhost:$PORT/${ZIP:t}\"" "$OUT/feed/appcast.xml" || fail "the feed does not point at http://localhost:$PORT/${ZIP:t}"

# the app that is to update: the one named, or the installed one if it is a released one
OLD_FROM="${QL_ON_MAC_OLD:-/Applications/QL on Mac.app}"
if old_copy "$OLD_FROM"; then
  STEP1="1. The app to update is ready: a copy of \"$OLD_FROM\" ($OLD_VERSION, with the released
   feed and key) in \"$OLD\".
   No QL on Mac and no Steam of it may run from here on."
else
  STEP1="1. The app to update. \"$OLD_FROM\" cannot be it:
   $old_why.
   Take the released one from its disk image ($OLD_IMAGE_URL):
     app/scripts/update-test.zsh old <path to QL-on-Mac-0.1.0.dmg>
   No QL on Mac and no Steam of it may run from here on."
fi

cat <<LINES

The feed is ready in $OUT/feed. The updated app keeps everything under
  $ROOT
and looks for a 0.1.0 install only in "$ROOT/old/QL on Mac". What is left, in this order:

$STEP1

2. Serve the feed (leave it running in a terminal of its own):
     cd "$OUT/feed" && python3 -m http.server $PORT --bind localhost

3. Point 0.1.0 at it. This holds for the installed app too until step 6 takes it back:
     defaults write cz.jandrly.qlonmac SUFeedURL http://localhost:$PORT/appcast.xml

4. Open the copy, and in it: Check Now (the Automatic updates row). Do not press Play in it:
     open -n "$OUT/0.1.0/QL on Mac.app"
   Sparkle should offer $VERSION with its notes. Install and Relaunch.

5. The app that comes back is $VERSION, in the same place. It should show the move
   ("One step after the update") and do it on the clone in "$ROOT/old/QL on Mac",
   then show Play. The real "QL on Mac" folder in Application Support must be untouched:
     ls -la ~/Library/Application\\ Support/QL\\ on\\ Mac/        # bottle, engine, settings.conf as before; no file "moved"
     plutil -extract CFBundleShortVersionString raw "$OUT/0.1.0/QL on Mac.app/Contents/Info.plist"    # $VERSION

6. Take it back, whatever happened:
     defaults delete cz.jandrly.qlonmac SUFeedURL
     defaults read cz.jandrly.qlonmac | grep -i feed       # nothing
     # stop the server of step 2 (Ctrl-C), quit the test app, then:
     rm -rf "$OUT"
LINES
