# QL on Mac 0.2.0: the checks that need Wine or a pair of eyes

What no sandbox can show, as lines to run on the Mac, in this order. Each block says what should
be seen. Nothing here touches the installed 0.1.0 or its folder except where a line says so, and
every app that is opened keeps its files under a folder made for the check.

`SRC` is a checkout of this branch on the Mac, `COMPONENTS` the engine's staged components (the
six files, `SERIAL`, `STAMP`; `scripts/engine.zsh` makes them).

Steps 1 and 2 are one line each with `app/scripts/try.zsh` (it makes the clone, builds and
opens, and refuses while Wine runs or a folder of an earlier try is there); the blocks below
are what it does, for doing it by hand:

```sh
cd "$SRC"
QL_ON_MAC_COMPONENTS="$COMPONENTS" app/scripts/try.zsh test      # step 1
QL_ON_MAC_COMPONENTS="$COMPONENTS" app/scripts/try.zsh update    # step 2, after step 1's app is quit
app/scripts/try.zsh clean                                        # both folders, the built app, the test app's preferences
```

## 0. What is there

```sh
ls ~/Library/Application\ Support | grep -i -E 'ql on mac|quakes on mac'
ls ~/Library/Application\ Support/QL\ on\ Mac        # 0.1.0's: bottle, engine, settings.conf
pgrep -fl wineserver                                 # nothing may run: quit QL on Mac and Steam first
```

If `Quakes on Mac` is already in Application Support with a `bottle` in it, 0.2.0 will not move
anything on this Mac (the shared folder has a Steam already): say so before going on.

## 1. The move, Steam and the game, on a clone of the 0.1.0 install

A build for trying things out: its id is `cz.jandrly.qlonmac.test`, and the folder it keeps
everything in is written into it.

```sh
ROOT=~/ql-0.2.0-test
mkdir -p "$ROOT/old"
# APFS clones: seconds, and no space until something changes
cp -c -R ~/Library/Application\ Support/QL\ on\ Mac "$ROOT/old/QL on Mac"
cp -c -R ~/Library/Caches/QL\ on\ Mac/downloads "$ROOT/old/cache"
ls "$ROOT/old/QL on Mac"                             # bottle, engine, settings.conf

cd "$SRC"
QL_ON_MAC_TEST_ROOT="$ROOT" QL_ON_MAC_COMPONENTS="$COMPONENTS" app/build.zsh
plutil -extract QOMTestRoot raw "app/dist/QL on Mac.app/Contents/Info.plist"    # the folder above
open "app/dist/QL on Mac.app"
```

What should be seen:

1. The menu bar says "QL on Mac Test". The window says "One step after the update" with four
   steps, and starts by itself: Steam and Quake Live moved, Wine, the graphics, the Windows
   environment updated. On a clone this took 23 s at the script's level on 2026-11-24.
2. Then the ordinary window with Play, the frame cap and the switches as 0.1.0 had them.
3. Play: Steam signs in without asking (the login came with the bottle), Quake Live starts full
   screen, with the config and the frame rate as in 0.1.0. If the button sits at "Starting
   Steam" or "Signing In" for 45 s and then says "Restarting Steam…", that is the backend
   starting a Steam again whose web helper did not come up (seen at the first start after an
   engine's files were newly written); if that fails too, the button reads Try Again with
   "Steam didn't come up, twice in a row." under it.
4. Quit the app while the game runs: the game stays. Then quit the game: Steam quits by itself
   a few seconds later (`pgrep -fl wineserver` shows nothing).
5. Open the app again: Play at once, no move. Its last line says the old QL on Mac folder is no
   longer used; Show in Finder shows the clone's folder.

```sh
ls "$ROOT/old/QL on Mac"                             # a file "moved" and the engine; no bottle. Nothing else was removed
ls "$ROOT/support"                                   # engine, bottle, settings, ...
ls ~/Library/Application\ Support/QL\ on\ Mac        # as in step 0: untouched
ls ~/Library/Application\ Support | grep -i 'quakes on mac'    # as in step 0
```

If the window gets in the way, the same move at the script's level is in
`docs/platform.md` ("Moving a 0.1.0 install"): `QOM_ROOT="$ROOT" scripts/qom.zsh move-ql`.

Afterwards: `rm -rf "$ROOT"`.

## 2. The update from 0.1.0, through a feed on this Mac

This opens a copy of 0.1.0 and the updated app under the released id. The updated app carries
its folder inside it, so it moves the clone and not the real install; `scripts/update-test.zsh`
refuses any other build. It signs with the Developer ID and the Sparkle key of the keychain.

```sh
ROOT=~/ql-0.2.0-update-test
mkdir -p "$ROOT/old"
cp -c -R ~/Library/Application\ Support/QL\ on\ Mac "$ROOT/old/QL on Mac"
cp -c -R ~/Library/Caches/QL\ on\ Mac/downloads "$ROOT/old/cache"

cd "$SRC"
QL_ON_MAC_TEST_ROOT="$ROOT" QL_ON_MAC_TEST_KEEP_ID=1 QL_ON_MAC_COMPONENTS="$COMPONENTS" \
QL_ON_MAC_FEED_URL=https://github.com/jdrly/ql-on-mac/releases/latest/download/appcast.xml \
QL_ON_MAC_ED_PUBLIC_KEY=yfxY4ORQfPcQWUMIenGgR0JIBYcL3+Osi3BP4KmPAH8= app/build.zsh
app/scripts/update-test.zsh
```

The script prints the six lines that are left (the app that is to update, the server, the
feed override, opening the copy and Check Now, what to look at, taking it all back).

The app that updates has to be the released 0.1.0. The script takes the installed one if it is
that, and says so if it is not: an app built by hand before the release has no update feed
(its Check Now is greyed out) and never updates. Then the released disk image is the source:
`app/scripts/update-test.zsh old <path to QL-on-Mac-0.1.0.dmg>`, or `QL_ON_MAC_OLD=<that path>`
in front of the first line. The one
that matters most is the last: `defaults delete cz.jandrly.qlonmac SUFeedURL`, because until
then the installed app reads the local feed too.

What should be seen: 0.1.0 offers 0.2.0 with its notes; after Install and Relaunch the new
window comes up in the same place, waits for nothing (no Steam ran), shows the move and then
Play. The real `QL on Mac` folder is untouched.

Not known before this runs: whether macOS lets 0.1.0 fetch from `http://localhost` (it has no
exception for it; Sparkle's own test app relies on the same), and how Gatekeeper takes an
update that is signed and not notarized.

Afterwards: `rm -rf "$ROOT"`.

## 3. Left for the release itself

- **The alert about the place the app runs from** ("Move QL on Mac to Applications first") is
  checked by its rule only. It shows itself when the app is opened on the release's disk image.
- **The real move** happens once, at the first start of the released 0.2.0. Steps 1 and 2 are
  its rehearsal.
