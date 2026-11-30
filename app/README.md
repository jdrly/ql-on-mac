# QL on Mac (the app)

One window that sets Quake Live up on this Mac and starts it: a Wine engine with glmt, a
bottle, Steam from Valve, the game through Steam. It follows
[GW2 on Mac](https://github.com/jdrly/gw2-on-mac)'s app (a SwiftUI window over a shell backend in
the bundle, [Sparkle](https://github.com/sparkle-project/Sparkle) for updates)
and is cut down to what fits on one screen.

**0.2.0** (2026-11-30) is the current version, a signed and notarized DMG with its update feed.
0.1.0 came out on 2026-11-23 and updates itself to it. What changed with 0.2.0:

- **The window** is built on the launcher kit ([`kit/`](kit/README.md)) after a design drawn
  for all my Quake launchers: Quake Live's picture and wordmark across the top under the window's
  buttons, no title bar, dark in both appearances, 480 pt wide. Every control and state of
  0.1.0's window is in it.
- **The backend** is the one all my Quake launchers share (`scripts/qom.zsh`,
  [`docs/platform.md`](../docs/platform.md)): one Wine engine, one bottle and one Steam in
  `~/Library/Application Support/Quakes on Mac`. 0.1.0's own backend (`src/qlom.zsh`) is no
  longer in the bundle; it stays in the repository as the record of what 0.1.0 runs.
- **At its first start after the update it moves 0.1.0's install** there, once: Steam with its
  login, Quake Live and its configs (below, "The move").
- The bundle id, the update feed and the Sparkle key are 0.1.0's, so 0.1.0 updates to it.
  That is the released 0.1.0: an app built by hand without the feed's variables has no feed
  and no key, says "This build has no update feed", and never updates. Such an install needs
  the disk image once; the new version then moves it like any other.

What 0.2.0 went through before its release, on my Mac: the move of a clone of my 0.1.0 install
in the real window, Play from the moved bottle, and the update from the released 0.1.0 through
a feed on the Mac ([`CHECKS-0.2.0.md`](CHECKS-0.2.0.md) has the steps). The sandbox tests below
pass on the Mac and on a Linux server.

It never touches a development checkout's `work/`.

## The window

Three things can be on it:

- **Install**: five steps with a progress bar where one can be measured, Cancel, and after a
  failure the reason at the step that failed with Try Again.
  1. Wine, to run Windows programs (athei's Mach9, 126 MB, the pin in `scripts/common.zsh`)
  2. Graphics for Quake Live on Metal (my five files into the engine, below)
  3. A Windows environment for the game (the bottle)
  4. Steam, from Valve (`SteamSetup.exe` from Valve's CDN, silently)
  5. Quake Live, in Steam (Steam opens on the game's install page; you sign in there)
- **Waiting for Steam's download**, read from Steam's own `appmanifest_282440.acf`; it turns
  into Ready by itself.
- **Ready**: Play, and three settings.

| Setting | What it does |
|---|---|
| Frame cap, 125 or 250 | `+set com_maxfps`. The game saves it in its config, and Steam Cloud carries that to the player's other computers; the window says so. |
| Retina | Wine's `RetinaMode` in the bottle, and the size the game starts at: the display's pixels (on) or its points (off). It applies when a new Wine session starts, so with Steam running the window offers Quit Steam. Disabled on a display macOS does not scale. **Off has never run through glmt.** |
| Steam in the background | On by default. Play starts Steam without its window (`-silent`). The row shows, and the setting counts, only once Steam remembers a login: before that its window has to show so that you can sign in. A Steam that already runs keeps the window it has. |
| Quit Steam with the game | On by default. When the game has quit while the app is open, the app quits Steam too. |
| Automatic updates | Sparkle's automatic checks, with Check Now. Disabled, with the reason, in a build without a feed. |

Quitting the app quits Steam, and with it the game. It asks first if the game runs or Steam is
still downloading it. Steam is always asked to quit by itself first (`steam.exe -shutdown`), so
that it finishes syncing the game's config to Steam Cloud; after twenty seconds the Wine session
ends whatever is left. Steam starts with `-cef-disable-gpu`, see below.

**Play says how far the start is.** With Steam in the background nothing shows for the half
minute Steam takes to come up and sign in, so the Play button carries the stage: Starting Steam,
Steam Is Updating Itself, Signing In to Steam (or Waiting for Your Steam Sign-In, with Steam's
window open), Steam Is Updating Quake Live with the download's progress, Starting Quake Live.
It becomes Quake Live Is Running once the game draws. If Steam's session ends before the game
came, the window says so and offers the logs; after three minutes without the game it says that
and offers Steam's window.

"More" has Open Steam, Quit Steam, Show Logs, Repair and Uninstall…

Everything else is fixed to what was measured in play: `GLMT_PRESENT=async`,
the game's window in a Space of its own, OpenGL calls in batches, vsync off, fullscreen at the
display's own size.

### The states, and the design's frame for each

`build.zsh --render` draws each of these and names the picture after the frame.

| State | Frame in the pen file |
|---|---|
| Nothing installed | `hsfMV` Install |
| Installing, a step with a measured download | `BjMBy` Installing |
| A step failed | `sKbRg` Install failed |
| Waiting for Steam's download | `qGlsL` |
| Ready | `l8szxF` |
| Starting, Steam signs in by itself | `n7drr` Starting |
| Starting, Steam waits for the sign-in | `LFScB`. The frame has the Steam in the background row; the app shows that row only once Steam remembers a login, so here it is absent. |
| Starting, Steam updates the game | `q2ilm` |
| The game runs | `WO97Q` |
| The game hasn't come after three minutes | `RXOhf` Launch problem |
| Retina changed while Steam runs | `u0Nj2I`, without its open menu. The app shows the size the game will start at with the switch as it is (1920 × 1080 when off); the frame keeps 3840 × 2160. |
| A display macOS does not scale; no remembered login; a build without a feed; Steam quit before the game | the four parts of `YubTC` |
| No frame: the first second before the first status | an empty body |
| No frame: Repair | the first three steps |
| No frame: Play was pressed and Steam has not said anything yet; Starting Steam; Steam Is Updating Itself; Starting Quake Live | the busy status with the first, first, first and third mark lit |
| No frame: Quitting Steam | the busy status without marks |
| No frame: Play could not start | the reason under Play, in the problem colour |
| No frame: Open Steam (no session), and while it opens | the main button, then the same at 45% |
| No frame: Steam did not come up and is started a second time | "Restarting Steam…" on the first mark |
| No frame: Steam did not come up twice | the main button reads Try Again, the reason under it with Show Logs |

The backend names six stages of a start; the design has three marks. Steam coming up, updating
itself and being started a second time are the first, the sign-in is the second, the game's
update and its start are the third.

`games/ql` also has the game as the pack's window will show it (`QuakeLiveStage`: Play with its
states on the left, frame cap and Retina on the right), rendered beside the stage of frame
`tSFPm`. Only the installed game has a stage: what the pack shows for a game that is not
installed is drawn in the design file and not agreed yet.

## The move

QL on Mac 0.1.0 keeps everything in `~/Library/Application Support/QL on Mac`. 0.2.0 is the
one app that moves it (the backend's `move-ql`, [`docs/platform.md`](../docs/platform.md),
"Moving a 0.1.0 install"):

1. Steam and Quake Live: the bottle is renamed into the shared folder, on one volume, whole or
   not at all. The frame cap, Retina and Steam's two switches come with it.
2. Wine: the engine, from the archive 0.1.0 left in its cache, or downloaded.
3. Graphics for Quake Live on Metal: this version's components into the engine.
4. The Windows environment, updated on the new engine (`wineboot --init`; never `-u`, which
   would start Steam in the middle of it).

What the window does with it (`games/ql/QuakeLiveViews.swift`):

- **While a move is owed the window shows nothing else**, and its model sends no install and
  no repair: either would make a new, empty bottle where the old one belongs, and the backend
  would then refuse the move for good.
- **It starts by itself** at the app's start, once no Wine runs on the Mac. After the update
  from 0.1.0 that app's Steam may still be on its way out: the window says "Waiting for Steam
  to Quit…" and starts the move when it has gone. (`moveStartsByItself` is the one switch;
  off, the move is behind a button.)
- A move that stopped half way (the bottle over, the rest not) is offered again and goes on
  from where it stopped. A failure shows at its step with Try Again.
- With a shared bottle already there (another Quake launcher installed first) nothing can be
  moved; the window is the ordinary one and Quake Live installs into the shared Steam. 0.1.0's
  bottle is then left where it is (the line below).
- **Nothing of `QL on Mac/` is ever removed by the app.** After the move it still holds 0.1.0's
  engine (1 GB); with a shared Steam already there and 0.1.0's never moved it holds all of it.
  Once nothing of it is used, the window's last line says "The old QL on Mac folder (3.6 GB)
  is no longer used" with Show in Finder.

## What it changes on disk

| Path | What | Uninstall |
|---|---|---|
| `~/Library/Application Support/Quakes on Mac/engine/` | the Wine engine with my six files | Uninstall of the last game leaves it; another launcher may use it |
| `…/Quakes on Mac/bottle/` | the Wine prefix: Steam and the games | Quake Live's files and manifest removed, its configs kept in `backups/` |
| `…/Quakes on Mac/settings/` | `quakelive.conf` (the frame cap), `shared.conf` (Retina, Steam's two switches) | Quake Live's removed |
| `~/Library/Caches/Quakes on Mac/downloads/` | the engine's archive, `SteamSetup.exe` | kept |
| `~/Library/Logs/Quakes on Mac/` | `install.log`, `wine.log`, `glmt-quakelive_steam.log` | kept |
| `~/Library/Application Support/QL on Mac/` | 0.1.0's folder: after the move its engine and a note `moved` | never removed by the app |

The paths are the backend's (`qom.zsh paths`); the Swift names none of them.

## The backend

`Resources/qom.zsh` with `platform.zsh`, `common.zsh` and `games/quakelive.zsh` beside it, and
`components/` (the engine's six files, `SERIAL`, `STAMP`): the set
`scripts/test-ql-app.zsh` runs. The window's model is `PlatformGame`
(`kit/Sources/PlatformGame.swift`) with Quake Live's own on top; what it asks:
`status quakelive`, `install`, `repair`, `uninstall`, `play`, `steam`, `stop`,
`set quakelive <key> <value>` (`fps`, `retina`, `steambg`, `quitsteam`), `app-open` and
`app-close` (the backend keeps Steam while an app's window is open, and quits it by its own
rule when the last one closes: not under a running game, not while Steam downloads), and
`move-ql`. Lines for the window start with `@` (`@step`, `@progress`, `@confirm`, `@error`,
`@done`).

- Every install step is skipped when it is done, so an install after a failure or a cancel
  continues.
- **Quitting the app** asks only when a long command is under way (an install, a repair, the
  move), because quitting stops it. It no longer ends a running game: 0.1.0 asked "Quit both?".
- **Cancel** stops the command's whole process group (`kit/README.md`, "Cancel").
- **Where a start is, `launch=` in `status`**: 0.1.0's `steam`, `steamupdate`, `signin`,
  `update`, `game`, and `steamretry` (Steam did not come up in 45 s and the backend started it
  again, once); `failed`, `stalled` and `steamstuck` (the second start did not come up either:
  the backend ended the session) are said once. The window asks every second while a
  start is under way, every two otherwise, every ten while the game draws.
- **Steam starts with `-cef-disable-gpu`**, as in 0.1.0
  ([jdrly/gw2-on-mac#304](https://github.com/jdrly/gw2-on-mac/issues/304) has the reason).
- What the backend needs from the Mac is in `docs/platform.md`: no Python, no Perl, no
  `shasum`. `scripts/test-window.zsh` runs the app's tool with failing stand-ins for the three.

## Where the app may run from

A start of the game leaves a process of the backend that needs the bundle to be there when the
game ends, and an update replaces the bundle where it lies. So from a place macOS made up for
one launch (a downloaded app that was never moved), from its disk image or from a temporary
folder the app only says "Move QL on Mac to Applications first" and quits
(`kit/Sources/AppPlace.swift`; the verdict is by the path alone and is checked without a
window). It does not move itself.

## Building (on the Mac; not while the game runs)

```sh
QL_ON_MAC_COMPONENTS=<folder> app/build.zsh   # app/dist/QL on Mac.app, ad hoc signed
app/build.zsh --render                        # also every state of the window as PNGs in work/app-renders
app/kit/render.zsh                            # the kit alone: its components in the five themes
```

The components are the engine's six files as `scripts/engine.zsh build` stages them; the app's
build takes the folder and builds none of it. Without `QL_ON_MAC_COMPONENTS` the bundle is for
the pictures and the sandbox tests only, and says so.

The binary is three folders compiled together: `kit/Sources` (the launcher kit), `games/ql`
(Quake Live on it: model, art, views) and `src/native` (what is this app's own: the window,
quitting, updates, the renders). It is stripped.

**A built app is never run under its own bundle id**, not even without a window: it is the id of
the app that is installed and played from. The renders and the sandbox drive run a copy with a
test id and name, in a scratch folder, removed afterwards (`scripts/testcopy.zsh`; the pack's
bundle test uses the same).

**A build for trying things out** is the only kind anyone opens before a release:

```sh
QL_ON_MAC_TEST_ROOT=/abs/folder QL_ON_MAC_COMPONENTS=<folder> app/build.zsh
```

The folder is written into the bundle's Info.plist and handed to the backend as its root,
whatever the environment says: Finder, `open` and an updater's relaunch all stay inside it. The
app then keeps its engine, bottle and logs there and looks for a 0.1.0 install only in
`<folder>/old/QL on Mac`. Its id is `cz.jandrly.qlonmac.test`, its name "QL on Mac Test";
`scripts/release.zsh` refuses such a bundle.

`QLonMac --window-check <folder>` opens the real window once in a fixed Ready state with no
backend, draws it into `window-check.png`, writes its measures beside it and quits. Run it from
a copy of the app with another bundle identifier.

Needs Xcode 27; Sparkle 2.10.0 is downloaded at a pinned sha256.

The window's pictures (`docs/design-assets/ql-steam-library-hero.jpg` and
`ql-steam-logo.png`) are id Software's artwork from Steam's library. They are not under this
repository's licence; [`ART.md`](../ART.md) says where each came from.

## The icon

`src/AppIcon.icon` is an Icon Composer document: two SVG layers and `icon.json` with the
background and each layer's glass settings. `build.zsh` compiles it with `actool` into
`Assets.car`, which macOS 26 and later draws as a Liquid Glass icon, and an `AppIcon.icns` as
the fallback. `scripts/icon-preview.zsh` renders it with Icon Composer's own `ictool` in the six
appearances and at the small sizes.

The mark is my own drawing, a ring and a blade that make a Q, in red and white on near black.
It is not id Software's Quake emblem and must not turn into a copy of it.

## Testing

- `scripts/test-ql-app.zsh` (any machine): the backend as this bundle carries it, in a sandbox:
  everything the window asks of it, what 0.1.0's backend gave its window, and the move.
  `scripts/test-platform.zsh` is the shared backend's own test. A Wine that only pretends.
- `app/scripts/test-window.zsh` (on a Mac, after `build.zsh`): the window's own model against
  the bundle's backend in that sandbox, without a window and without a click. Where the app may
  run from; the move of a made-up 0.1.0 install (it waits for a Wine that still runs, an
  install is refused meanwhile, it runs by itself, the login, the game and the settings
  arrive, the next start moves nothing); a first install; then the settings, a whole start
  stage by stage, the question before Steam is quit, quitting the app, a start that fails,
  Uninstall. The app's tool runs with failing stand-ins for `python3`, `perl` and `shasum`.
- `app/scripts/test-bundle.zsh` (on a Mac): the bundle as it lies there (0.1.0's id and name, a
  newer version, the signature, the backend's files byte for byte, the components against
  their `STAMP`, `check-bundle.zsh`), and a copy under a test id that says which backend and
  which folder it would use and draws every state.
- `app/scripts/check-bundle.zsh <app> [release]`: what must not go out with a release. A
  folder of the build machine in any file, a program with debug information (a Mach-O file's
  debug map, a Windows file's DWARF), a build for trying things out.
- `app/scripts/test-backend.zsh`: 0.1.0's backend, kept with it (88 checks).
- `app/scripts/try.zsh test | update | clean` (on a Mac, **starts Wine**): the app before its
  release on an APFS clone of an installed 0.1.0, in a folder of its own, and the update from
  0.1.0 through a feed on the Mac (`update-test.zsh`). `CHECKS-0.2.0.md` says what to look at.

Not covered by a test: a click in the real window, a real Wine session started from the app,
a real 0.1.0 install moved, the update from 0.1.0 through Sparkle. Those are done by hand
before a release (`CHECKS-0.2.0.md`). The alert about the place the app runs from has only its
rule checked.

## Releasing

```sh
QL_ON_MAC_COMPONENTS=<the release's components> \
QL_ON_MAC_FEED_URL=https://github.com/jdrly/ql-on-mac/releases/latest/download/appcast.xml \
QL_ON_MAC_ED_PUBLIC_KEY=yfxY4ORQfPcQWUMIenGgR0JIBYcL3+Osi3BP4KmPAH8= app/build.zsh
NOTARY_PROFILE=<profile> QL_ON_MAC_PUBLISH=1 app/scripts/release.zsh --draft
```

`scripts/release.zsh` follows GW2 on Mac's. It looks through the built bundle first
(`check-bundle.zsh`: 0.1.0's files carried the build's paths, and the export's guard reads the
source tree only), signs the app with my Developer ID under the hardened runtime, packs
`QL-on-Mac-<version>.dmg`, has Apple notarize it and staples the ticket. Then it builds
`appcast.xml` with Sparkle's `generate_appcast`, checks the feed's signature against the key in
the app, and creates a draft GitHub release on the commit the app was built from. Publishing
the draft makes the update live, because every install reads
`releases/latest/download/appcast.xml`. The script's header has the dry runs.

A release is built in a clone of the public repository at the released commit, the components
too (`scripts/engine.zsh build` and `check` there), so that `VERSIONS` and the components'
`STAMP` name a commit the public has.

The release notes are `release-notes/<version>.md`. They go into the feed and the GitHub release.

The five Mach-O files in `Resources/components` get my signature in a release, as notarization
wants. The backend signs each ad hoc again when it copies it into the engine.

Open: Retina off has not been played.
