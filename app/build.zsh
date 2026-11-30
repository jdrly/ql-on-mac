#!/bin/zsh
# Builds app/dist/QL on Mac.app: one window that sets Quake Live up on the Wine engine all the
# Quake games share, with glmt, and starts it (app/README.md). Ad hoc signed, for this Mac.
# Starts nothing of Wine, and never runs what it built.
#
#   app/build.zsh                       the bundle
#   app/build.zsh --render [folder]     also every state of the window as PNGs (default
#                                       work/app-renders), nothing shown on screen. The
#                                       pictures are drawn by a copy of the app under a test
#                                       id (scripts/testcopy.zsh): the built app itself is
#                                       never run, it has the id of the app that is installed
#
# What it is given (it builds none of it itself):
#   QL_ON_MAC_COMPONENTS=/a/folder      the engine's components as scripts/engine.zsh stages them
#                                       (the six files, SERIAL, STAMP). Without them the bundle is
#                                       for the renders and the sandbox tests only: it cannot
#                                       install, and says so here and in Resources/VERSIONS.
#
# In the bundle:
#   Contents/MacOS/QLonMac              the window, arm64: the launcher kit (kit/Sources), Quake
#                                       Live on it (games/ql) and the app's own part (src/native)
#   Contents/Resources/qom.zsh          the shared backend with what it needs beside it for
#     platform.zsh common.zsh           this one game, as scripts/test-platform.zsh lays it out
#     games/quakelive.zsh
#   Contents/Resources/components/      the engine's components
#   Contents/Resources/Fonts, Art       the kit's display face; the game's picture and wordmark
#                                       (docs/design-assets: id Software's artwork, not under
#                                       this repository's licence)
#   Contents/Frameworks/Sparkle.framework   app updates (pinned below; off without a feed)
#   Contents/Resources/Assets.car, AppIcon.icns   the icon, from src/AppIcon.icon (Icon Composer)
# The Wine engine is not in it: the backend downloads it at install time (Mach9, pinned in
# scripts/common.zsh). Steam and the game come from Valve.
#
# QL_ON_MAC_VERSION sets the version (0.2.0). QL_ON_MAC_FEED_URL with QL_ON_MAC_ED_PUBLIC_KEY turns
# updates on.
#
# A build for trying things out, the only kind anyone opens before a release:
#   QL_ON_MAC_TEST_ROOT=/abs/folder     the app keeps everything under that folder (the engine,
#                                       the bottle, the logs) and looks for a 0.1.0 install only
#                                       in <folder>/old/QL on Mac. The folder is written into the
#                                       bundle, so it holds however the app is started. Its id is
#                                       cz.jandrly.qlonmac.test and its name "QL on Mac Test".
#   QL_ON_MAC_TEST_KEEP_ID=1            with it: the released app's id and name all the same, for
#                                       one thing only, the update from 0.1.0 through a local
#                                       feed (app/README.md). scripts/release.zsh refuses both.
set -euo pipefail
here="${0:A:h}"
repo="${here:h}"
cd "$here"
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { print -u2 "this builds on an Apple Silicon Mac"; exit 1; }

VERSION=${QL_ON_MAC_VERSION:-0.2.0}
MACOS_MIN=$(plutil -extract LSMinimumSystemVersion raw src/Info.plist)
CACHE="$here/.cache"
APP="$here/dist/QL on Mac.app"
R="$APP/Contents/Resources"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"
TEST_ROOT="${QL_ON_MAC_TEST_ROOT:-}"
[[ -z "$TEST_ROOT" || "$TEST_ROOT" == /* ]] || { print -u2 "QL_ON_MAC_TEST_ROOT must be an absolute path"; exit 1; }
[[ -n "$TEST_ROOT" || -z "${QL_ON_MAC_TEST_KEEP_ID:-}" ]] || { print -u2 "QL_ON_MAC_TEST_KEEP_ID is for a build with QL_ON_MAC_TEST_ROOT"; exit 1; }

# Pinned: bump the version and the sha256 together (the same pin as GW2 on Mac's app).
SPARKLE_VERSION=2.10.0
SPARKLE_URL=https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz
SPARKLE_SHA256=c2bf58aa8387266ac179357b1415d6f2635f044da8be41042af32425dae6da0c
SPARKLE="$CACHE/sparkle-$SPARKLE_VERSION"
if [[ ! -d "$SPARKLE/Sparkle.framework" ]]; then
  mkdir -p "$CACHE"
  archive="$CACHE/Sparkle-$SPARKLE_VERSION.tar.xz"
  # GW2 on Mac's cache has the same file, if that project was built on this Mac
  for sibling in "$repo"/../gw2-on-mac/{app/,}.cache/$SPARKLE_SHA256/Sparkle-$SPARKLE_VERSION.tar.xz(N); do
    [[ -f "$archive" ]] || cp "$sibling" "$archive"
  done
  [[ -f "$archive" ]] || { print "downloading Sparkle $SPARKLE_VERSION"; curl -fL --retry 3 -o "$archive.part" "$SPARKLE_URL"; mv "$archive.part" "$archive"; }
  # (macOS has shasum only as a Perl script; this is the build machine, which has the tools)
  [[ "$(shasum -a 256 "$archive" | cut -d' ' -f1)" == "$SPARKLE_SHA256" ]] || { print -u2 "Sparkle's archive is not the pinned one: $archive"; exit 1; }
  rm -rf "$SPARKLE.part"; mkdir -p "$SPARKLE.part"
  tar -xJf "$archive" -C "$SPARKLE.part"
  rm -rf "$SPARKLE"; mv "$SPARKLE.part" "$SPARKLE"
fi

# the components it was given
components="${QL_ON_MAC_COMPONENTS:-}"
if [[ -n "$components" ]]; then
  for f in SERIAL STAMP; do [[ -f "$components/$f" ]] || { print -u2 "$components has no $f: not a staged set of components"; exit 1; }; done
fi

print "assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$R" "$APP/Contents/Frameworks"
sed -e "s/@VERSION@/$VERSION/g" src/Info.plist >"$APP/Contents/Info.plist"
if [[ -n "${QL_ON_MAC_FEED_URL:-}" ]]; then
  [[ -n "${QL_ON_MAC_ED_PUBLIC_KEY:-}" ]] || { print -u2 "QL_ON_MAC_FEED_URL needs QL_ON_MAC_ED_PUBLIC_KEY"; exit 1; }
  plutil -replace SUFeedURL -string "$QL_ON_MAC_FEED_URL" "$APP/Contents/Info.plist"
  plutil -replace SUPublicEDKey -string "$QL_ON_MAC_ED_PUBLIC_KEY" "$APP/Contents/Info.plist"
  plutil -replace SUEnableAutomaticChecks -bool YES "$APP/Contents/Info.plist"
fi
if [[ -n "$TEST_ROOT" ]]; then
  plutil -insert QOMTestRoot -string "$TEST_ROOT" "$APP/Contents/Info.plist"
  if [[ -z "${QL_ON_MAC_TEST_KEEP_ID:-}" ]]; then
    plutil -replace CFBundleIdentifier -string cz.jandrly.qlonmac.test "$APP/Contents/Info.plist"
    plutil -replace CFBundleName -string "QL on Mac Test" "$APP/Contents/Info.plist"
    plutil -replace CFBundleDisplayName -string "QL on Mac Test" "$APP/Contents/Info.plist"
  fi
fi
plutil -lint -s "$APP/Contents/Info.plist"
printf 'APPL????' >"$APP/Contents/PkgInfo"

swiftc -parse-as-library -O -target "arm64-apple-macos$MACOS_MIN" -F "$SPARKLE" -framework Sparkle \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  -o "$APP/Contents/MacOS/QLonMac" kit/Sources/*.swift games/ql/*.swift src/native/*.swift
# (local symbols and any debug map go: nothing of the build machine's folders stays in the program)
strip -x "$APP/Contents/MacOS/QLonMac"
ditto "$SPARKLE/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/XPCServices" "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices"

# The backend, as one set: the files scripts/test-platform.zsh lays out for its sandbox, for
# this one game (scripts/test-bundle.zsh compares the two). qom.zsh keeps its executable bit.
install -m 755 "$repo/scripts/qom.zsh" "$R/qom.zsh"
for f in platform.zsh common.zsh; do install -m 644 "$repo/scripts/$f" "$R/$f"; done
mkdir -p "$R/games"
install -m 644 "$repo/scripts/games/quakelive.zsh" "$R/games/quakelive.zsh"
if [[ -n "$components" ]]; then
  mkdir -p "$R/components"
  for f in "$components"/*(.N); do install -m "$([[ -x "$f" ]] && print 755 || print 644)" "$f" "$R/components/${f:t}"; done
fi
mkdir -p "$R/Licenses"
cp "$SPARKLE/LICENSE" "$R/Licenses/Sparkle-LICENSE.txt"

# What the window is drawn with: the kit's typeface (with its licence) and Quake Live's artwork
mkdir -p "$R/Fonts" "$R/Art"
install -m 644 kit/Resources/Fonts/*.ttf "$R/Fonts/"
install -m 644 kit/Resources/Fonts/BarlowCondensed-OFL.txt "$R/Licenses/BarlowCondensed-OFL.txt"
for f in ql-steam-library-hero.jpg ql-steam-logo.png; do
  install -m 644 "$repo/docs/design-assets/$f" "$R/Art/$f"
done
commit=$(git -C "$repo" rev-parse HEAD 2>/dev/null || print none)
[[ -z "$(git -C "$repo" status --porcelain 2>/dev/null)" ]] || commit="$commit with changes"
{
  print -rl -- "app $VERSION" "commit $commit" "sparkle $SPARKLE_VERSION"
  [[ -z "$components" ]] || print -r -- "components serial $(<"$components/SERIAL"), $(sed -n 's/^commit /commit /p' "$components/STAMP" | head -1)"
  [[ -n "$components" ]] || print -r -- "built without: components"
  [[ -z "$TEST_ROOT" ]] || print -r -- "for trying out: its folder is in the Info.plist (QOMTestRoot)"
} >"$R/VERSIONS"

# The icon: Icon Composer's document compiled into Assets.car (CFBundleIconName, the Liquid Glass
# icon macOS 26 and later draws) and the .icns actool makes from it (CFBundleIconFile, the
# fallback). actool wants absolute paths.
icon="$CACHE/AppIcon"
rm -rf "$icon"; mkdir -p "$icon"
xcrun actool "$here/src/AppIcon.icon" --compile "$icon" --platform macosx --minimum-deployment-target "$MACOS_MIN" \
  --app-icon AppIcon --output-partial-info-plist "$icon/partial.plist" >"$icon/actool.txt" 2>&1 || { cat "$icon/actool.txt" >&2; exit 1; }
[[ -f "$icon/Assets.car" && -f "$icon/AppIcon.icns" ]] || { cat "$icon/actool.txt" >&2; print -u2 "actool made no icon"; exit 1; }
cp "$icon/Assets.car" "$icon/AppIcon.icns" "$R/"

# Signed inside out. The components stay as they were staged, byte for byte (their STAMP names
# their checksums): they are only verified here.
xattr -cr "$APP"
if [[ -n "$components" ]]; then
  for f in "$R"/components/*(.N); do
    cmp -s "$f" "$components/${f:t}" || { print -u2 "${f:t} is not the staged file any more"; exit 1; }
  done
  for f in "$R"/components/*.(so|dylib)(N); do
    codesign --verify --strict "$f" || { print -u2 "components/${f:t} is not signed: stage the components again (scripts/engine.zsh)"; exit 1; }
  done
fi
fw="$APP/Contents/Frameworks/Sparkle.framework"
for f in "$fw/Versions/B/Autoupdate" "$fw/Versions/B/Updater.app" "$fw"; do codesign --force --sign - "$f"; done
codesign --force --sign - "$APP"
codesign --verify --strict "$APP"
print "built $APP ($(du -sh "$APP" | cut -f1))"
[[ -n "$components" ]] || print "built without: components (it cannot install Quake Live)"
[[ -z "$TEST_ROOT" ]] || print "for trying out: it keeps everything under $TEST_ROOT (id $(plutil -extract CFBundleIdentifier raw "$APP/Contents/Info.plist"))"
# what must not go out with a release: said here, refused by scripts/release.zsh
"$here/scripts/check-bundle.zsh" "$APP" || true

if [[ "${1:-}" == --render ]]; then
  out="${2:-$repo/work/app-renders}"
  mkdir -p "$out"
  source "$here/scripts/testcopy.zsh"
  trap 'testcopy_remove' EXIT
  trap 'pkill -TERM -P $$ 2>/dev/null; exit 143' INT TERM HUP
  testcopy "$APP" cz.jandrly.qlonmac.test "QL on Mac Test"
  waited "$TESTCOPY/Contents/MacOS/QLonMac" --render "${out:A}"
fi
