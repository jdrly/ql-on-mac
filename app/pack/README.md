# Quakes on Mac: the pack's app

`app/pack/build.zsh` makes `app/dist/Quakes on Mac.app`: the pack's window
([`../games/pack`](../games/README.md#the-pack)) with the shared backend in it
(`scripts/qom.zsh`, [`docs/platform.md`](../../docs/platform.md)). Bundle id
`cz.jandrly.quakesonmac`, macOS 26.5 at least.

State (2026-11-24): built on a Mac and checked by `test-bundle.zsh`. **Its real window has never
been opened**, nothing was installed or started with it, and it is in no repository and no
release.

## What is in the bundle

| In `Contents/` | What | From |
|---|---|---|
| `MacOS/QuakesOnMac` | the window | the kit, the four games' folders, `../games/pack`, `native/`, and the updater of `../src/native/Updates.swift` |
| `Resources/qom.zsh`, `platform.zsh`, `common.zsh`, `q4-config.zsh`, `games/`, `q1.zsh`, `q1-nquake.list`, `q2.zsh` | the backend, flat, as `scripts/test-platform.zsh` lays it out for its sandbox | `scripts/` |
| `Resources/components/` | the engine's six files with `SERIAL` and `STAMP` | `QUAKES_COMPONENTS` (staged by `scripts/engine.zsh`) |
| `Resources/Games/ezQuake.app`, `Q2PRO.app` | the two native games | `QUAKES_EZQUAKE`, `QUAKES_Q2PRO`: the form the games' scripts make with `Q1_BUNDLE=pack` and `Q2_BUNDLE=pack` (no first-start window, no backend of its own, an identifier ending in `.pack`) |
| `Resources/Fonts`, `Art` | the display face; the games' pictures and wordmarks, the pack's mark | `../kit/Resources`, `docs/design-assets`, `../games/pack/Art` |
| `Resources/Assets.car`, `AppIcon.icns` | the icon | `AppIcon.icon` |
| `Frameworks/Sparkle.framework` | app updates | the pin of `../build.zsh` |

The build makes none of the three things it is given, and it never runs what it built. Without
one of them it still builds, says what is missing (also in `Resources/VERSIONS`), and such a
bundle is for the renders and the test only.

A game is always started through the backend (`qom.zsh play <game>`), never by opening a nested
bundle by hand, by name or by identifier: the backend writes the game's config for the start
first, hands the folders over, and opens the bundle by its path (a standalone app of the same
game may be on the same Mac).

## Updates

Off unless the build is given the feed's public key (`QUAKES_ON_MAC_ED_PUBLIC_KEY`); the feed is
then `https://github.com/jdrly/quakes-on-mac/releases/latest/download/appcast.xml`, or
`QUAKES_ON_MAC_FEED_URL`. A copy under another bundle id never starts Sparkle.

## Quitting

The app asks the model (`PackModel.quit`): an install that is under way is asked about, because
quitting stops it. Then the backend is told that the window is gone (`app-close pack`), and what
becomes of Steam is the backend's rule: it quits unless a game still runs or Steam downloads.

## The icon

`AppIcon.icon` is an Icon Composer document made from the design's five layers (frame "Icon —
Quakes on Mac" of the design file (not published)): the crescent's four parts in the games' colours and
the nail, each an SVG with the design's own path and gradient. The design's background is a
radial gradient; the document has a linear one from the same greys, because that is the only
kind the Quake Live app's working document shows how to write. `../scripts/icon-preview.zsh`
with `ICON_DOC=app/pack/AppIcon.icon` draws it as macOS will.

## The test

`test-bundle.zsh` reads the bundle as it lies there (its Info.plist, its signature inside out,
that the backend's files are the very set the platform's test lays out, the icon, the fonts, the
art, no folder of the build machine in the app's own files). What it runs is a copy under a test
id and name of its own (`cz.jandrly.quakesonmac.test`), without a window: the copy's backend
path, every state of the window drawn from the copy's resources, and the pack's drive
(`../games/pack/test-window.zsh`) with the copy's own backend, components and nested games, in
the platform's sandbox. Play goes to the sandbox's stand-in for `open`, so no game is opened.
Afterwards the copy is removed and the Library is compared with before.

Not covered by anything: the real window and a click in it, quitting a live app, Sparkle, the
icon in the Dock, and whether macOS takes a game's bundle nested in this one for a game.

## Before a release

- **Where the app runs from.** A start leaves one process of the backend (`qom.zsh watch`) that
  needs the bundle to be there when the game ends, so the app must not run from a translocated
  or temporary place (a disk image, the Downloads folder under App Translocation). It has to
  notice that at its start and ask to be moved to Applications. Not built.
- **What the backend needs from the player's Mac** is in `docs/platform.md` ("What an app runs
  needs nothing a Mac does not have"): no Python any more. The tests here still use `python3`,
  on the build machine only.
- **The components** in a release come from a build of the public clone, not from a development
  build, and the nested games' bundles from their own release builds; all of it signed inside
  out with the Developer ID (the nested games' programs first, then their bundles, then this one).
- **A build that anyone opens on a Mac before that** has a test id and name of its own and
  installs into a sandbox, never the bundle under `cz.jandrly.quakesonmac`.

