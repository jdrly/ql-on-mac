#!/bin/zsh
# Builds app/dist/Quakes on Mac.app: the pack, one window for Quake, Quake II, Quake 4 and Quake
# Live on the shared backend (docs/platform.md). Ad hoc signed, for this Mac. Starts nothing of
# Wine, and never runs what it built: app/pack/test-bundle.zsh does that, on a copy with a test
# id of its own.
#
#   app/pack/build.zsh
#
# What it is given (it builds none of these itself):
#   QUAKES_COMPONENTS=/a/folder     the engine's components as scripts/engine.zsh stages them
#                                   (the six files, SERIAL, STAMP)
#   QUAKES_EZQUAKE=/a/ezQuake.app   the native games' bundles, in the form for the pack: no
#   QUAKES_Q2PRO=/a/Q2PRO.app       first-start window, no backend of their own, and an
#                                   identifier of their own (…ezquake.pack, …q2pro.pack), so that
#                                   beside a standalone app of the same game no two bundles share
#                                   one. Made by the games' scripts: Q1_BUNDLE=pack scripts/q1.zsh
#                                   bundle <folder>/ezQuake.app, Q2_BUNDLE=pack scripts/q2.zsh build
# A build without one of them says so, here and in Contents/Resources/VERSIONS, and is for the
# renders and the sandbox test only: without the components it cannot install Quake 4 or Quake
# Live, without a game's bundle it cannot start that game.
#
# In the bundle:
#   Contents/MacOS/QuakesOnMac            the window, arm64: the launcher kit (kit/Sources), the four
#                                         games on it (games/), the pack (games/pack) and the app's
#                                         own part (pack/native, and the updater of src/native)
#   Contents/Resources/qom.zsh            the shared backend with what it needs beside it, as
#     platform.zsh common.zsh             scripts/test-platform.zsh lays it out: the games' files,
#     q4-config.zsh games/ q1.zsh         the two native games' own scripts and nQuake's list
#     q1-nquake.list q2.zsh
#   Contents/Resources/components/        the engine's components
#   Contents/Resources/Games/             ezQuake.app and Q2PRO.app
#   Contents/Resources/Fonts, Art         the kit's display face; the games' pictures and wordmarks
#                                         (docs/design-assets: id Software's artwork, not under
#                                         this repository's licence) and the pack's mark
#   Contents/Frameworks/Sparkle.framework app updates (the pin is app/build.zsh's; off without a feed)
#   Contents/Resources/Assets.car, AppIcon.icns   the icon, from pack/AppIcon.icon (Icon Composer)
# The Wine engine is not in it: the backend downloads it at install time. Steam and the games
# come from Valve; Quake's and Quake II's free data from where their scripts say.
#
# QUAKES_ON_MAC_VERSION sets the version (0.1.0). QUAKES_ON_MAC_ED_PUBLIC_KEY turns updates on, with
# QUAKES_ON_MAC_FEED_URL or the feed of the pack's releases.
set -euo pipefail
here="${0:A:h}"
app="${here:h}"
repo="${app:h}"
cd "$app"
[[ "$(uname -s)" == Darwin && "$(uname -m)" == arm64 ]] || { print -u2 "this builds on an Apple Silicon Mac"; exit 1; }

VERSION=${QUAKES_ON_MAC_VERSION:-0.1.0}
FEED_DEFAULT=https://github.com/jdrly/quakes-on-mac/releases/latest/download/appcast.xml
MACOS_MIN=$(plutil -extract LSMinimumSystemVersion raw pack/Info.plist)
CACHE="$app/.cache"
APP="$app/dist/Quakes on Mac.app"
R="$APP/Contents/Resources"
export DEVELOPER_DIR="${DEVELOPER_DIR:-/Applications/Xcode.app/Contents/Developer}"

# Sparkle: the Quake Live app's pin (app/build.zsh), one for both apps
SPARKLE_VERSION=$(sed -n 's/^SPARKLE_VERSION=//p' build.zsh)
SPARKLE_SHA256=$(sed -n 's/^SPARKLE_SHA256=//p' build.zsh)
[[ -n "$SPARKLE_VERSION" && -n "$SPARKLE_SHA256" ]] || { print -u2 "app/build.zsh no longer names Sparkle's version and checksum"; exit 1; }
SPARKLE_URL=https://github.com/sparkle-project/Sparkle/releases/download/$SPARKLE_VERSION/Sparkle-$SPARKLE_VERSION.tar.xz
SPARKLE="$CACHE/sparkle-$SPARKLE_VERSION"
if [[ ! -d "$SPARKLE/Sparkle.framework" ]]; then
  mkdir -p "$CACHE"
  archive="$CACHE/Sparkle-$SPARKLE_VERSION.tar.xz"
  [[ -f "$archive" ]] || { print "downloading Sparkle $SPARKLE_VERSION"; curl -fL --retry 3 -o "$archive.part" "$SPARKLE_URL"; mv "$archive.part" "$archive"; }
  [[ "$(shasum -a 256 "$archive" | cut -d' ' -f1)" == "$SPARKLE_SHA256" ]] || { print -u2 "Sparkle's archive is not the pinned one: $archive"; exit 1; }
  rm -rf "$SPARKLE.part"; mkdir -p "$SPARKLE.part"
  tar -xJf "$archive" -C "$SPARKLE.part"
  rm -rf "$SPARKLE"; mv "$SPARKLE.part" "$SPARKLE"
fi

# what the build was given
lacks=()
components="${QUAKES_COMPONENTS:-}"
if [[ -n "$components" ]]; then
  for f in SERIAL STAMP; do [[ -f "$components/$f" ]] || { print -u2 "$components has no $f: not a staged set of components"; exit 1; }; done
else
  lacks+=(components)
fi
typeset -A games=(ezQuake.app "${QUAKES_EZQUAKE:-}" Q2PRO.app "${QUAKES_Q2PRO:-}")
for name in ezQuake.app Q2PRO.app; do
  if [[ -z "${games[$name]}" ]]; then lacks+=($name); continue; fi
  [[ "${games[$name]:t}" == "$name" && -f "${games[$name]}/Contents/Info.plist" ]] || { print -u2 "${games[$name]} is not a bundle named $name"; exit 1; }
  codesign --verify --strict "${games[$name]}" || { print -u2 "${games[$name]} is not signed whole: take it as its build made it"; exit 1; }
  # (the form for the pack: no window of its own before the game, no backend of its own)
  if grep -q '^window ' "${games[$name]}/Contents/Resources/launcher.conf" 2>/dev/null; then
    print -u2 "${games[$name]} has a first-start window: the pack nests the form without one"; exit 1
  fi
  [[ ! -e "${games[$name]}/Contents/Resources/scripts/qom.zsh" ]] || { print -u2 "${games[$name]} carries a backend of its own: the pack nests the form without one"; exit 1; }
done

print "assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$R" "$APP/Contents/Frameworks"
sed -e "s/@VERSION@/$VERSION/g" pack/Info.plist >"$APP/Contents/Info.plist"
if [[ -n "${QUAKES_ON_MAC_ED_PUBLIC_KEY:-}" ]]; then
  plutil -replace SUFeedURL -string "${QUAKES_ON_MAC_FEED_URL:-$FEED_DEFAULT}" "$APP/Contents/Info.plist"
  plutil -replace SUPublicEDKey -string "$QUAKES_ON_MAC_ED_PUBLIC_KEY" "$APP/Contents/Info.plist"
  plutil -replace SUEnableAutomaticChecks -bool YES "$APP/Contents/Info.plist"
elif [[ -n "${QUAKES_ON_MAC_FEED_URL:-}" ]]; then
  print -u2 "QUAKES_ON_MAC_FEED_URL needs QUAKES_ON_MAC_ED_PUBLIC_KEY"; exit 1
fi
plutil -lint -s "$APP/Contents/Info.plist"
printf 'APPL????' >"$APP/Contents/PkgInfo"

swiftc -parse-as-library -O -target "arm64-apple-macos$MACOS_MIN" -F "$SPARKLE" -framework Sparkle \
  -import-objc-header "$repo/glmt/host/applauncher_handover.h" \
  -Xlinker -rpath -Xlinker @executable_path/../Frameworks \
  -o "$APP/Contents/MacOS/QuakesOnMac" kit/Sources/*.swift games/ql/QuakeLiveViews.swift games/q4/*.swift games/firststart/*.swift \
  games/pack/*.swift games/pack/tools/Render.swift games/pack/tools/Drive.swift src/native/Updates.swift pack/native/*.swift
ditto "$SPARKLE/Sparkle.framework" "$APP/Contents/Frameworks/Sparkle.framework"
rm -rf "$APP/Contents/Frameworks/Sparkle.framework/XPCServices" "$APP/Contents/Frameworks/Sparkle.framework/Versions/B/XPCServices"

# The backend, as one set: the same files scripts/test-platform.zsh lays out for its sandbox
# (app/pack/test-bundle.zsh compares the two). The scripts keep their executable bit: the games'
# files test for it.
for f in qom.zsh q1.zsh q2.zsh; do install -m 755 "$repo/scripts/$f" "$R/$f"; done
for f in platform.zsh common.zsh q4-config.zsh q1-nquake.list; do install -m 644 "$repo/scripts/$f" "$R/$f"; done
mkdir -p "$R/games"
install -m 644 "$repo"/scripts/games/*.zsh "$R/games/"
if [[ -n "$components" ]]; then
  mkdir -p "$R/components"
  for f in "$components"/*(.N); do install -m "$([[ -x "$f" ]] && print 755 || print 644)" "$f" "$R/components/${f:t}"; done
fi
mkdir -p "$R/Games" "$R/Licenses"
cp "$SPARKLE/LICENSE" "$R/Licenses/Sparkle-LICENSE.txt"

# What the window is drawn with: the kit's typeface (with its licence), the four games' artwork
# and the pack's mark
mkdir -p "$R/Fonts" "$R/Art"
install -m 644 kit/Resources/Fonts/*.ttf "$R/Fonts/"
install -m 644 kit/Resources/Fonts/BarlowCondensed-OFL.txt "$R/Licenses/BarlowCondensed-OFL.txt"
for game in q1 q2 q4 ql; do
  install -m 644 "$repo/docs/design-assets/$game-steam-library-hero.jpg" "$repo/docs/design-assets/$game-steam-logo.png" "$R/Art/"
done
install -m 644 games/pack/Art/* "$R/Art/"
commit=$(git -C "$repo" rev-parse HEAD 2>/dev/null || print none)
[[ -z "$(git -C "$repo" status --porcelain 2>/dev/null)" ]] || commit="$commit with changes"
{
  print -rl -- "app $VERSION" "commit $commit" "sparkle $SPARKLE_VERSION"
  [[ -z "$components" ]] || print -r -- "components serial $(<"$components/SERIAL"), $(sed -n 's/^commit /commit /p' "$components/STAMP" | head -1)"
  (( $#lacks == 0 )) || print -r -- "built without: $lacks"
} >"$R/VERSIONS"

# The icon: Icon Composer's document compiled into Assets.car (CFBundleIconName, the Liquid Glass
# icon macOS 26 and later draws) and the .icns actool makes from it (CFBundleIconFile, the
# fallback). actool wants absolute paths.
icon="$CACHE/PackIcon"
rm -rf "$icon"; mkdir -p "$icon"
xcrun actool "$here/AppIcon.icon" --compile "$icon" --platform macosx --minimum-deployment-target "$MACOS_MIN" \
  --app-icon AppIcon --output-partial-info-plist "$icon/partial.plist" >"$icon/actool.txt" 2>&1 || { cat "$icon/actool.txt" >&2; exit 1; }
[[ -f "$icon/Assets.car" && -f "$icon/AppIcon.icns" ]] || { cat "$icon/actool.txt" >&2; print -u2 "actool made no icon"; exit 1; }
grep -i -E 'warning|error' "$icon/actool.txt" >&2 || true
cp "$icon/Assets.car" "$icon/AppIcon.icns" "$R/"

# Signed inside out. The components and the nested bundles stay as their builds made and signed
# them, byte for byte (the components' STAMP names their checksums; a nested bundle's
# launcher.conf is sealed by its signature): they are only verified. Then Sparkle in its
# documented order, then the app.
xattr -cr "$APP"
if [[ -n "$components" ]]; then
  for f in "$R"/components/*(.N); do
    cmp -s "$f" "$components/${f:t}" || { print -u2 "${f:t} is not the staged file any more"; exit 1; }
  done
  for f in "$R"/components/*.(so|dylib)(N); do
    codesign --verify --strict "$f" || { print -u2 "components/${f:t} is not signed: stage the components again (scripts/engine.zsh)"; exit 1; }
  done
fi
# (copied in after the attributes were cleared, and not touched again)
for name in ezQuake.app Q2PRO.app; do
  [[ -n "${games[$name]}" ]] || continue
  ditto "${games[$name]}" "$R/Games/$name"
  codesign --verify --strict "$R/Games/$name"
done
fw="$APP/Contents/Frameworks/Sparkle.framework"
for f in "$fw/Versions/B/Autoupdate" "$fw/Versions/B/Updater.app" "$fw"; do codesign --force --sign - "$f"; done
codesign --force --sign - "$APP"
codesign --verify --deep --strict "$APP"
print "built $APP ($(du -sh "$APP" | cut -f1))"
if (( $#lacks )); then
  print "built without: $lacks"
  [[ " $lacks " != *" components "* ]] || print "  it cannot install Quake 4 or Quake Live"
  [[ " $lacks " != *" ezQuake.app "* ]] || print "  it cannot play Quake"
  [[ " $lacks " != *" Q2PRO.app "* ]] || print "  it cannot play Quake II"
fi
