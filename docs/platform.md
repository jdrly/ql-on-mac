# Quakes on Mac: the shared backend

Written 2026-11-24, 14:20, on `quake/platform`, before any app is built. The pack and the
standalone apps share one Steam bottle and one copy of each game's files. This is how: one
engine, one folder, one backend. Two things in it are the user's to decide; they are marked
**Decision**.

Each statement says how it is known: **read** (in the source, the scripts or files on the Mac),
**measured** (with the session it comes from), or **not tried**. Nothing here was started for
this document.

**Since 14:15 the three decisions are made and the backend is written** (section 5 has what
ran): one engine for every game, (c); the folder `Quakes on Mac`, with QL on Mac 0.1.0's left
behind; and the Lighting switch writes the player's saved config, it is not a setting of a
start. Sections 1 to 3 are the design as it was put; where the code went another way, the
section says so.

## 1. One bottle, two engines today

**What exists (read on the Mac, 13:55):** three engines of 1.0 GB each and two bottles.

| Folder | Engine built from | Bottle |
|---|---|---|
| `~/Library/Application Support/QL on Mac` (0.1.0) | Mach9 0.4.0 + `patches/wine` | 3.6 GB: Steam, Quake Live |
| `work/engine` (the scripts) | the same | 13 GB: Steam, Quake Live, Quake 4, Quake II |
| `work/q4/engine` (Quake 4's copy) | the same + `patches/wine-q4` 0005 to 0007 | the scripts' |

**What a start does when a Steam is already up (read, `scripts/`):**
- `q4.zsh play`, `debug` and `look` refuse: "a Wine session runs (Steam is open). Quake 4
  started from it would get that session's environment: not glmt, or not this build".
- `ql.zsh play` does not refuse (its `play` case has no check for a session: it only keeps
  the logs when one runs): it hands `-applaunch` to the Steam that runs, and Quake Live
  starts on that Steam's engine with that Steam's environment. In a Steam that `q4.zsh` started
  that is Quake 4's engine copy, with Quake 4's mouse and audio settings in the environment.
- The reason for both: a game started through a running Steam is a child of that Steam. It
  gets the engine that Steam runs on and the environment Steam was started with. Only the
  arguments after `-applaunch` come from the new command.
- The driver takes a program for glmt's by its name: `quakelive_steam.exe`, or the list in
  `WINE_GLMT_EXE`, which **replaces** the default (`q4.zsh` sets `quake4.exe,quakelive_steam.exe`).
  A program not on the list gets the engine's own OpenGL (Mesa on a Vulkan driver), which no
  game here may run on. In a Steam that the 0.1.0 app started, Steam's own Play button for
  Quake 4 would do exactly that.

**What each Quake 4 patch would do to Quake Live in one engine (read, the three patches):**

| Patch | Gated today by | For Quake Live in one engine |
|---|---|---|
| 0005, `opengl32`: a batching table for id Tech 4 | the program's name (`WINE_GLMT_BATCH_IDTECH4`, `quake4.exe` if unset) | Nothing by the code: Quake Live keeps its own table and its own branch (`else if (gl_batch_sizes[code])`, the lines of 0004). The two files are other binaries than today's. |
| 0006, `winemac`: the mouse's own counts, the pointer re-centred | the session's environment (`WINE_GLMT_RAW_MOUSE`, `WINE_GLMT_RECENTER_POINTER`), for every program of glmt's | **It would apply to Quake Live too.** At fullscreen it stays idle, because the driver takes a clip that covers the screen for no clip and the patch acts only while clipping; in a window it would act, and Quake Live does its own re-centring. Needs a gate by name. With the gate: one more check per mouse button event, otherwise the old path. |
| 0007, `winecoreaudio`: no capture devices | the session's environment (`WINE_COREAUDIO_NO_CAPTURE`), for every process | **Quake Live and Steam's own voice chat would lose the microphone** for the whole session. Needs a gate by name. With the gate: one `getenv` when devices are listed. |

Also in the environment today and not by name: `GLMT_KEEP_DEPTH=1` (glmt's own default for id
Tech 4 is the other way), `GLMT_ONE_ON_ITS_WAY`, the log's path.

### The options

**(a) One engine, everything by the program's name.** Recommended, in the form of (c) below.
- Cost: 0006 and 0007 get a gate by name; the engine's five files and two more
  (`winecoreaudio.so`, the merged `libglmt.dylib`) are other binaries than 0.1.0's.
- For the player: one Steam, either game starts in seconds through it, Steam's own Play
  button is right for both.
- Risk for Quake Live: its engine files change. By reading its paths are the same; that is
  not a played session. It needs the user's word and one Quake Live session. That session is
  owed anyway: Quake Live is to be played once on the merged tree before its next release
  (the project's own rule since the merge), and the merged `libglmt.dylib` alone already
  changes a file.

**(b) Two engines, one bottle, Steam restarted on a switch.**
- Cost to the player: a switch between Quake Live and Quake 4 is Steam quit and started
  again. A start of Steam to the game took 35 s in the app (**measured**, 2026-11-23 01:49:57
  to 01:50:32, 27 s of it signing in), against a few seconds through a Steam that runs. No
  switch while Steam downloads. Steam's own Play button starts the other game on the wrong
  engine: Quake 4 on Quake Live's has only Quake Live's batching table (slower per light),
  macOS's pointer acceleration in the aim, the Dock under the pointer, the microphone opened
  (each **measured** in Quake 4's sessions of 2026-11-23).
- 2 GB of engines for 1.
- Risk for Quake Live: none to its files, which is this option's one merit. New risks: two
  engines on one prefix (**not tried**: a start of the second before the first's wineserver
  has gone; Wine rewriting the prefix if the two `wine.inf` differ in date).

**(c) One engine that knows its games.** (a), with the settings moved out of the environment.
- The components carry each game's settings **by name, as built-in defaults**: `quake4.exe`
  gets the id Tech 4 table (as now), the raw counts, the re-centring, no capture device and
  stored depth; `quakelive_steam.exe` gets none of these; both are glmt's without
  `WINE_GLMT_EXE`. The environment variables stay as overrides for development.
- Why it is better than (a) alone: with (a) a game's behaviour still hangs on which app
  started Steam and with which variables. An older app, or Steam's own Play button in a Steam
  somebody else started, would give Quake 4 a session without its settings. With defaults by
  name, what differs between the two games no longer depends on the session.
- What stays in the session's environment, with the same value for both games: the prefix,
  `WINEMSYNC`, the log's folder, `GLMT_PRESENT=async`, `WINE_GLMT_BATCH=1`,
  `WINE_GLMT_FULLSCREEN_SPACE=1`, the compatdb rules' file (its rules are per program
  already). Every app's backend sets these from the one platform file (section 2). A Steam
  started by something that does not, 0.1.0 for one, is still wrong for both games in these
  three: tearing, no batches, no Space.
- The engine goes into the **new shared folder** (section 2). 0.1.0's folder is not written
  to until Quake Live's own update moves it, so 0.1.0 keeps running on its own engine until
  then, and the old engine is kept until the game has been started once from the new place.
- Risk for Quake Live: as (a). Named plainly: other binaries for `winemac.so`, the
  `opengl32` pair, `winecoreaudio.so`, `libglmt.dylib`; `win32u.so` stays. What is checked
  without him: `batchtest` (its checksum `f2d9ab33` on the new pair), `smoke`, glmt's probe
  of Quake Live's 370 names. What only he can check: the mouse, the menu, a duel.

**Decision 1 (the user's): (c).** His word for Quake Live's files changing, and one Quake Live
session on the new engine before any release that carries it.

### What (c) needs written, in order

All five are written (`patches/wine-q4` 0005 to 0007, `glmt/src`, `scripts/engine.zsh`),
compiled on a Mac and checked there: section 5.

1. `patches/wine-q4/0006`: the three settings on by default for `quake4.exe`, off for every
   other program; `WINE_GLMT_RAW_MOUSE=0` and so on switch them off.
2. `patches/wine-q4/0007`: no capture devices for `quake4.exe` by default (the process's name
   is at hand in the unix library, as in 0005).
3. **Two** built-in lists, not one (read: every `getenv` and every default in both patch
   folders): the driver's (`patches/wine/0001`, whose programs are glmt's) and `opengl32`'s
   (`0004`, repeated in `0005`: whose programs batch). Both default to `quakelive_steam.exe`
   alone, and `WINE_GLMT_EXE` replaces the default in both. `quake4.exe` goes on both. With
   only the driver's changed, Quake 4 would be glmt's and unbatched. This is a change to two
   Quake Live patches; the lists are all it touches.
4. glmt: stored depth as id Tech 4's default (Quake 4's row only), and a log per program
   (`GLMT_LOG` with the program's name in it), so that two games of one session do not write
   one file. Quake Live's log keeps its name.
5. `patches/wine` and `patches/wine-q4` become one set, built once: one `scripts/` step, one
   components folder, one stamp.

## 2. The folders

**Fixed by 0.1.0 (read, `app/src/qlom.zsh`, `Info.plist`):** bundle id `cz.jandrly.qlonmac`;
`~/Library/Application Support/QL on Mac/` with `engine/`, `bottle/`, `settings.conf`;
`~/Library/Caches/QL on Mac/downloads/`; `~/Library/Logs/QL on Mac/`. Its engine is the Mach9
archive with the app's own components copied over it, and the app copies them again whenever
its stamp differs from the engine's.

**That last point rules out sharing 0.1.0's engine folder:** an app with older components
would put its files back over newer ones at every start, and the next app would undo it.

### The shared folder

```
~/Library/Application Support/Quakes on Mac/
  layout               "1": this layout's number; a later change moves things by number
  engine/              one engine: the Mach9 archive and the components
  engine/.components   the components' serial number, the commit they were built from, hashes
  bottle/              the one Wine prefix: Steam with its login, Quake Live, Quake 4,
                       and Steam's copies of Quake and Quake II where data is imported from
  games/quake/         the native Quake's data and home (id1/pak0.pak, the imported pak1.pak)
  games/quake2/        the native Quake II's data and home (baseq2, the imported paks)
  settings/            shared.conf (Retina, updates) and one file per game
  backups/             copies of configs before a script changes one
  run/                 which app is open, one file each (see "Steam's life")
  .lock                held for an install, a move or a change of the engine
~/Library/Caches/Quakes on Mac/downloads/    the engine's archive, SteamSetup.exe, nQuake's files
~/Library/Logs/Quakes on Mac/                install.log, wine.log (the session's: one Steam, one
                                             log), glmt-<program>.log for each Windows game,
                                             the native games' own
```

- **The native games' bundles** (ezQuake, Q2PRO) are not in the shared folder. Each app
  carries them inside itself (`Contents/Resources/Games/`), signed and notarized with it. The
  pack carries both, each standalone app its own. One copy of the game's *data* is shared; the
  programs are a few megabytes each and travel with the app that updates them. **Measured
  (2026-11-24, 18:31, by the Quake side's hand-over test, off-screen on a Mac):** macOS takes a
  bundle nested in another app for a game when it is opened by its path. A game bundle in
  `Outer.app/Contents/Resources/Games/`, opened with `open -n -a <that path>` while the outer
  app was never started, was found by the game policy daemon at its start
  (`labelReason=LSSupportsGameMode (Info.plist)`, "Gaming session is now active"), and kept
  across the launcher's exec into the game, also with a window shown first. The same test
  showed that `open --env` hands a value with spaces in it over whole. So the fallback
  (copies in `Quakes on Mac/apps/`) is not needed. **Not measured:** Game Mode actually
  switching on, which needs a fullscreen window on the display.
- **Components and versions.** Every app carries the same components with a serial number.
  An app copies its components into the engine only if its number is higher than the
  engine's, never lower, and never while a session runs. So the oldest app on a Mac cannot
  take the engine back. The same number with other files (a development build) goes in by
  Repair only. A set that lacks a file, or whose files are not the ones for every game (the
  two built-in lists with both games, id Tech 4's table, the raw mouse, the capture switch),
  is refused: `components_missing` in `scripts/platform.zsh` says what is wrong with it.
- **Steam's life.** 0.1.0 quits Steam when its window closes. With several apps: each open
  app leaves a file in `run/` with its process id (`app-open`; a file whose process has gone
  does not count). **When the last one closes (`app-close`) Steam quits whenever no game runs
  and Steam is not downloading, whatever "Quit Steam with the game" says** (decided 15:04: it
  is 0.1.0's behaviour). A game that outlives the last app keeps Steam until it ends. Every
  start of a Windows game leaves one process behind (`qom.zsh watch <game>`; one per game,
  and nothing else: no second one for the Focus or for a game's config). It looks for the
  game every five seconds only until the game is there, then blocks on the game's own process
  (on a Mac in macOS's `caffeinate -w`), so nothing of it runs on a timer while the game is
  played: a process on a timer beside a running game is what cost Quake Live frames. **A start
  that never reaches the game** (Steam fails, a sign-in is asked for, the player cancels): the
  watcher gives up after ten minutes, says so in the log, turns the Focus off, clears the
  game's note of what to put back (nothing was changed) and quits Steam only if no app is open
  and nothing downloads; with an app open Steam is left to the player, who may be at its
  window. When the game has gone it turns the Focus off and runs `after-game`: the game's own tidying (Quake 4's config values put back), then
  the rule for Steam: never while another game runs or Steam downloads; with an app open the
  setting decides; with none open it quits. A window may ask the same (`quit-steam auto`) and
  need not: whoever comes second finds the first at work.

### One place for the paths

`scripts/platform.zsh`, sourced by the backend (`scripts/qom.zsh`) and by the engine's build
(`scripts/engine.zsh`). It defines the folders above from one root, the components' list and
serial number, and for each game its Steam app id, its program's name and its folder; the
engine's pin stays in `scripts/common.zsh`, which it sources. **Written the other way round
than first put here:** `common.zsh` does not source it and is unchanged, so nothing of Quake
Live's scripts moves. The folders come three ways: `QOM_ROOT=/abs/dir` puts everything under
one folder, an older install's folders too (a sandbox); the backend asks for the shared
folder; and a development script without either works in `work/` (or `QL_WORK`) as every
script here. The folders inside are the same in all three, so `scripts/q4.zsh` and the others
work on the shared folder with `QL_WORK` pointed at it. The Swift side does not repeat the
paths: it asks the backend (`qom.zsh paths`, lines of `name=value`).

The paths are a promise, as 0.1.0's turned out to be. The file `layout` says which promise a
Mac's folder was made under.

### Moving a 0.1.0 install

**Only Quake Live's own update does it**, the next version of the app with the same bundle id
and the same update feed, so it reaches every 0.1.0 by itself. At its first start, with no
shared bottle yet and `QL on Mac/bottle` there:

1. It refuses while a Wine session runs or Steam downloads, and says so.
2. It takes the lock and makes the shared folder.
3. It moves `QL on Mac/bottle` to `Quakes on Mac/bottle`. On one volume that is a rename:
   at once, whole or not at all, and no second copy of 3.6 GB. Steam's login, the game and its
   configs are inside the bottle and go with it. `settings.conf` becomes
   `settings/quakelive.conf`.
4. It installs the engine into the shared folder from the archive 0.1.0 left in its cache
   (no download where that is still there; on the developer's Mac both the archive and
   Steam's installer are), its components, and has Wine update the prefix once (below).
5. It leaves `QL on Mac/engine` and a note `QL on Mac/moved` where they are. After the game
   has started once from the new place, the old engine goes (1 GB).
- If it stops before step 3, nothing has changed. After step 3 the bottle is in the new place
  and steps 4 and 5 can be run again.
- The way back: 0.1.0's disk image, and the bottle moved back by hand.
- **A moved prefix: read on the Mac (14:02), not tried.** The bottle's drive links are
  relative (`c:` is `../drive_c`), Steam's own files hold Windows paths only (no file under
  `config/` or `steamapps/` names the Mac's folder), and the user folders link to the home
  folder. **But the registry names the engine's folder:** nine font entries (Marlett, Symbol
  and one more, in `system.reg` and `user.reg`) point into `QL on Mac/engine/share/wine/fonts`.
  Wine writes them when it updates a prefix, and it updates only when the engine's `wine.inf`
  is newer than the prefix's stamp; an engine from the same archive has the same date, so Wine
  would leave the old paths. So step 4 ends with Wine's own update of the prefix on the new
  engine, which writes those entries anew: the prefix's stamp (`.update-timestamp`) is taken
  away and `wineboot --init` runs, as at every session's start. **Not `wineboot -u`** (read
  in `programs/wineboot/wineboot.c` at the engine's commit, 16:50): an update that is not an
  init goes on to run the registry's Run keys, where Steam puts itself (`steam.exe -silent`,
  read in both bottles on the developer's Mac), so `-u` would start Steam with the
  remembered login in the middle of a move. The same holds for
  option (b): two engines in two folders, and one prefix whose fonts name one of them.

**The other apps do not move 0.1.0's bottle.** The Quake 4 app or the pack, finding
`QL on Mac/bottle` and no shared bottle, says that QL on Mac has the Steam login and Quake
Live and offers two ways: update QL on Mac first (it moves them), or go on with a new bottle
and sign in to Steam again. They never start a second engine on 0.1.0's bottle.

**Decision 2 (the user's), made:** the shared folder is `Quakes on Mac`; Quake Live's next
version moves its bottle there once, and 0.1.0's folder is left behind.

**Written as `qom.zsh move-ql`** and run in the sandbox on a made-up 0.1.0 folder (section 5):
the five steps, the settings carried over (the frame cap to Quake Live's file, Retina and
Steam's two switches to the shared one), the refusals (a Wine session of any folder, QL on
Mac at work, two volumes, a shared bottle that is already there). Outside a sandbox it runs
only with `QOM_CONFIRMED=1`. **Not run on a real prefix.**

**For the app that does the move (QL on Mac's next version, 2026-11-27).** Its bundle carries
`qom.zsh`, `platform.zsh`, `common.zsh`, `games/quakelive.zsh` and `components/`, nothing of
another game; `scripts/test-ql-app.zsh` runs that set in the sandbox (160 checks; the settings carried over are also ones
0.1.0's own backend wrote, not only a file made up by the test):

- **Everything 0.1.0's window read is there.** Each line of `qlom.zsh status` is a line of
  `qom.zsh status quakelive` (the test asks 0.1.0's backend for its lines and looks for each),
  and the stages of a start (`launch=`) answer 0.1.0's cases one for one, with one more:
  another game's update in the same Steam is not this start's.
- **`wine_running=yes|no`** in `status`: any Wine of the Mac. At the first start after the
  update 0.1.0 has just told its Steam to quit, so the window waits on this line and then
  moves; the move's own refusal beside a Wine session stays behind it.
- **`old_ql=yes|moving|no`.** `moving`: the bottle is in the shared folder and the move did
  not get to its end (a download that failed, a cancel). `move-ql` again goes on from the
  engine; until then `install`, `play`, `steam` and `repair` refuse, because the bottle's
  registry still names the old engine's folder. The note `QL on Mac/moved` says which: a line
  when the bottle has arrived, a line ending in `done` when the move is over.
- **The move's lines:** `@step 1 4 Moving Steam and Quake Live`, `2 4 Wine` (with
  `@progress` when the engine is downloaded: no archive in 0.1.0's cache), `3 4 Graphics for
  the games on Metal`, `4 4 Updating the Windows environment`, `@done`; every refusal is
  `@error`.
- **Nothing of `QL on Mac/` is deleted by the backend** (the developer's word, 27 November:
  "left behind" means left whole). The old engine (1 GB), the settings, the logs and the note
  stay until the person removes them; a button for that in the app is a later thing. Step 5
  above, "the old engine goes", is not done.
- **`old_ql_folder=<path>`** is a line of `status` only when that folder is there and nothing
  of it will be used any more (moved whole, or a shared bottle of another app is there, or
  it never had a bottle). A window may say so and show it in Finder.
- **Before the move nothing is installed** by an app whose only game is Quake Live: `install`
  and `repair` refuse while 0.1.0's bottle waits and the shared folder has none (a bottle
  made here would be in the move's way for good). The pack and the Quake 4 app may install
  then: that is their "start with a new Steam".
- `stop` also ends a start that was under way at once (its note goes), as 0.1.0's did.

**The rehearsal on a Mac (27 November, 09:02 to 09:09, the tree exported at `28382d3` under
`work/ab/ql-release`):** the four sandbox tests pass with macOS's tools (270, 133, 88, 26
cases); the components build in the exported tree in 76 s (glmt's 2,062 checks, 50 and 29 pixel
checks first) as serial 2; `engine.zsh check` passes on them, its first run on a Mac (the
commit it found clean is the rehearsal's own in the export: a release is built in the public
clone); none of the workspace's private words is in the six files. Against the set that was
played (serial 1, the same patches and glmt) each file has the same size and differs in 75 to
79 bytes (the DLL in 19): not the same bytes, so a build in the public clone is a third set.

**Which components a release carries (decided 27 November):** the set built in the public clone
at the released commit (`scripts/engine.zsh build`, then `check`), so that its `STAMP` names a
commit the public has. Before that release is published the developer plays one session on
exactly that set, in a test build of the release candidate: what ships has been played. A
difference of those few bytes between two builds of the same sources is not counted as one.

**The first real run of the backend (27 November, 09:32 to 09:39, an APFS clone of the
developer's 0.1.0 folder under a test root, `work/ab/ql-move`):** the move in 21 s; Steam signed
in from the moved bottle with its remembered login and Quake Live ran on the components built
that morning (the batching line without id Tech 4's table, the Space, the idtech3 row); one
watcher for the session; at the game's end Steam was quit by the rule and nothing was left
running. Not shown there: the settings carried over (that folder had no `settings.conf`; the
sandbox test covers it with a file 0.1.0's own backend wrote).

**Steam's web helper that does not come up: open, with a way round it.** In that run the first
start of Steam sat for two and a half minutes: its web helper (`steamwebhelper.exe`) wrote two
lines to `logs/webhelper.txt` and nothing more, never started its child processes or its
message loop, and Steam, which waits for it before its log-on, wrote `Timed out waiting for
webhelper init` after 127 s. A second start of Steam in the same session came up within a
second. It is the third time: 21 November (after an engine's files were installed anew), 23
November (after two builds of an engine copy), 27 November (a newly unpacked engine), each
time at the first Steam start after an engine's files were newly written, with `syspolicyd`
busy in macOS's log (it was busier still at the second start, which worked, so that is not
shown to be the cause). **The cause is not known.** What the backend does about it is a way
round, not a cure: the one process that watches a start looks once, 45 s into it, and if the
helper has not reached `Starting message loop`, Steam is not downloading an update of itself
and has not logged on anyway, it ends the session and starts Steam again with the same line,
once. `launch=steamretry` says so until that Steam is past its log-on. If the second start is
the same, the start is given up, the session ended, and `launch=steamstuck` said once. Tested
in the sandbox with Steam's logs written as a stalling helper leaves them; **not seen with a
real Steam**.

**From that run too:**
- `launch=` counts Steam as logged on only by its own connection log (the state at the head of
  its lines) since that Steam's own start, for a Steam that already ran as well: a Steam that
  merely runs may sit before its log-on. 0.1.0's backend has the old rule (a running Steam is
  taken for logged on) and keeps it.
- `stop` says that it asks Steam to quit and for how long (20 s), ends the session after that,
  and a cancel in between ends it too: a request to quit that is left with a Steam that hangs
  is taken whenever it comes back, in the middle of the next start (that is what happened).
- `play` while a start is under way and Steam runs starts nothing and answers `@done starting`.
- A start's note goes when the game has ended, also when no window asked `status` in between.
- **The game's new window after `vid_restart` stayed out of its Space** (the 0.2.0 test build,
  30 November: one `vid_restart`, then 19 minutes outside the Space; the same on 27 November).
  The game makes its window anew; the old window's Space takes about half a second to close
  (0.57 s by macOS's log, both times), the new window's one try fell into it and AppKit
  refused. `patches/wine/0003` since: a new window's try waits a second after a window of the
  program left its Space, and a try AppKit refuses is made again after 0.5, 1, 2 and 4
  seconds, then given up, each said on stderr; a window that has been in the Space and left
  stays out, as before. The components are serial 3 with it. **Compiled on a Mac without a warning
  (30 November, 14:08 to 14:10, a clone at `b648700`: glmt's 2,062 checks, 50 and 29 pixel
  checks, the six files as serial 3, `engine.zsh check` passes, the new lines are in
  `winemac.so`). **Played by the developer the same day (16:08 to 16:13, the 0.2.0 test folder,
  two `vid_restart`): "yes its fixed perfect".** The log has, both times, `left`, `waiting 811
  ms` (809 the second time), `entering`, `entered`: the wait alone took it, AppKit refused
  nothing and no retry was made. So the retries have still not run with a game.
- **The web helper's stall, seen with the retry twice more (30 November, 13:36 and 16:08):**
  both at the first Steam start after files were written into that folder's engine (unpacked
  at the move; the new components put in at a start), which makes five sightings of five
  such starts on record. Both times the watcher's look at 45 s ended the session and started
  Steam again, the second helper reached its message loop within a second, and the game drew
  about ten seconds after Steam's log-on; `launch=steamretry` was said. A second `play`
  typed meanwhile answered `@done starting` and started nothing. The cause is still open.
- The words of `launch=` are now: `steam`, `steamupdate`, `signin`, `steamretry`, `update`,
  `game`, and once each `failed`, `stalled`, `steamstuck`.

### On the developer's Mac only

There are two bottles there, the app's (Quake Live) and the scripts' (13 GB: Quake 4 with the
reference config, Quake II, Quake Live). The move above takes the app's. Quake 4 then has to
come over once: its game folder and Steam's manifest for app 2210 copied from the scripts'
bottle, or installed again by Steam and the `q4max` folder copied. That is a change to his
files and needs his word at the time. **Written as `qom.zsh adopt quake4 <bottle>`** (a copy,
on APFS a clone; the other bottle keeps its own; the same confirmation and refusals as the
move) and run in the sandbox. **Not tried: that Steam takes a copied manifest for an
installed game** (it is how a Steam library is moved by hand; here it has not run).

## 3. How the pack starts each game

- **Quake and Quake II (native):** `open -n -a <the game's bundle> --env … --args …`. A bundle
  whose executable is the compiled launcher, started through Launch Services, is what macOS's
  game policy labels as a game; the same binary started by its path from a shell is not
  (**measured** by the Quake and Quake II workers, 2026-11-23 14:05, in `gamepolicyd`'s log).
  The arguments name the shared game folder and home.
- **Quake Live and Quake 4 (Wine):** the backend, `<backend> play <game>`. It sees to the
  engine and the components, starts Steam with the platform's environment if none runs, and
  hands Steam `-applaunch <app id>` with the game's arguments. With (c) a Steam that already
  runs is right for either game. **Not tried:** Quake 4 through a Steam that already runs
  (`q4.zsh` refuses today), so neither how long that takes nor that its command line arrives
  whole that way; Quake Live's frame cap does (`scripts/ql.zsh`). Game Mode comes from the
  engine itself: its `wine` is a bundle with `LSSupportsGameMode`, and every Wine session so
  far was labelled (**read** in `gamepolicyd`'s log).
- **One backend, several callers:** `scripts/qom.zsh` with `platform.zsh` and `common.zsh`,
  and one file per game in `scripts/games/` (settings, arguments, and what a game needs around
  a session, as Quake 4's put-back of config values). An app bundles `qom.zsh` with the files
  of the games it has: a game whose file is not there is "not part of this app", but its
  running process still keeps Steam alive.
- `qom.zsh status` answers as 0.1.0's `status` does, for the shared steps and for each of the
  app's games: installed or not, running or not, and how far a start is.
- **A session's environment has nothing for one game in it** (`platform_env`): the prefix,
  glmt's log with the program's name in it, the presenter thread, batching, the Space, the
  compatdb file. Every `WINE*`, `GLMT_*` and `DYLD_*` variable of the caller is taken out, so
  a switch that would override the mouse or the capture devices for every program of the
  session cannot leak in from a terminal or an app. What a game needs that the other must not
  get is in the components, by the program's name.

### What the signed-off frames ask of the backend

Read from the exports of the design (`ad25db5`: the Quake 4 launcher, the pack, the pack with
a game that is not installed). The two commands above are not enough; these are needed too.

| In the frames | The backend has to |
|---|---|
| Quake 4's install list: "Wine", "A Windows environment", "Steam", each "Already here, shared with Quake Live"; "Graphics for Quake 4 on Metal"; "Quake 4, in Steam" | answer per step whether it is there, and install only what is missing (`status` with the steps, `install <game>`). With one set of components the graphics step is "already here" too once any app has put them in. |
| The pack's boxes: Not installed, Demo, "1,740 of 2,810 MB", Installed, running; "Install the Rest" | give each game's state and Steam's download progress (0.1.0 reads Steam's `content_log.txt` for its own); `install` for several games in one run, one after the other under the lock |
| Quake and Quake II, "Play with": Steam's copy, a folder with the pak files, the shareware or the free version | `import <game> steam | <folder> | free`: into `games/<game>/`. "Steam's copy" needs the engine, the bottle and Steam installed and the user's sign-in, for a game that then runs without Wine: `steam-copy <game>` is that ladder (the four shared steps, then Steam's install page for the game), and `status <game>` says how far Steam is (`copy`, `copy_bytes`, `copy_total`) |
| Settings: Steam in the background, Quit Steam with the game; More: Show Steam, Quit Steam | **change meaning with one Steam for several games:** "Quit Steam with the game" is asked after a game while an app is open, and never quits under another game or a download; the last app closing quits Steam whatever it says; "Quit Steam" (`stop`) asks first when a game runs or Steam downloads. `run/` (section 2) is what tells |
| Retina, "For Quake Live and Quake 4" | one shared setting (`settings/shared.conf`), applied to the prefix: not while a session runs |
| Quake 4: "Play opens" the menu or my own server; Q4Max on or off | settings of a start (`set quake4 opens menu|server`, `q4max_on on|off`, `map`, `tick`, `bots`, `warmup on|off`; the names are the Quake 4 window's). What a server of one's own sets is taken out of the saved config after the game has gone (`scripts/q4-config.zsh`), so it does not become the player's. |
| Quake 4: Lighting per light or ambient | **Decision 3 (the user's): the config decides.** The switch writes the saved config's `r_forceAmbient` once (`set quake4 lighting perlight|ambient`; the file as it was is kept in `backups/`), and no start passes the value. A value typed in the game stays until the switch is flipped; the strength the player had is remembered for the way back. Refused while Quake 4 runs: the game writes its config anew when it exits. Without a config yet, the first start sets it as a new config's value. |
| More: Repair, Uninstall | `repair` for the shared parts, with a Windows game also Steam's check of its files; `uninstall <game>` removes that game only, its configs kept in `backups/`. **Changed from the first draft:** the engine, the bottle and Steam (with its login) never go by themselves. The last game's uninstall says `@done last`, and the window can then offer `uninstall everything`. |

## 4. Open, and who settles it

| Open | Settled by |
|---|---|
| (c) or (b) | decided: (c) |
| The folder's name; 0.1.0's folder left behind | decided |
| The Lighting switch | decided: the config decides |
| Quake Live on the unified engine | one played session, his, before any release that carries it |
| Quake 4 on the unified engine, and through a Steam that already runs | one start, his word: the mouse and the microphone by the program's name have not been seen in a game |
| How a native game's nested bundle is told its data folder | settled: the backend hands `QOM_GAME_DIR` and `QOM_LOGS` (Quake), `Q2_DATA`, `Q2_HOME` and `QOM_LOGS` (Quake II) over in the environment, and both bundles' `launcher.conf` read them (`${NAME}` in its values, with the shared folder as the default for a double click). Quake II's was tried with the real game on a Mac; Quake's by its own script's test |
| Several install pages handed to Steam one after the other | a real install of two games |
| A copied Steam manifest (Quake 4 brought over) | a copy in a sandbox, then a start, on his word |
| A nested game bundle and Game Mode | measured: a nested bundle opened by its path is taken for a game. Game Mode itself switching on: one start on the display |
| A moved Wine prefix | a move of a copy of a bottle in a sandbox, then a start, on his word |
| Quake 4's put-back of config values after a session | his next Quake 4 session (never run) |

## 5. What is written, and what ran (2026-11-24, 14:30 to 14:55)

**Files, on `quake/platform`:**

| File | What it is |
|---|---|
| `scripts/platform.zsh` | the folders three ways, the games, the components (list, serial number, what each file must hold, how they go into an engine), a session's environment, what runs, the apps that are open |
| `scripts/engine.zsh` | `build`: glmt and every patch of both folders as one set, staged as a components folder with `SERIAL` and `STAMP`; `install`: into the engine of its work folder; `status` |
| `scripts/qom.zsh` | the backend: `paths`, `status [game]`, `install <game>...`, `steam-copy <game>`, `play <game>`, `steam`, `stop` / `quit-steam [auto|force]`, `app-open`, `app-close`, `after-game`, `set`, `import`, `check <game> folder <dir>`, `source <game>`, `mod`, `repair`, `uninstall`, `env`, `move-ql`, `adopt` |
| `scripts/nameprobe.zsh`, `glmt/tools/nameprobe.c` | the name gate: which OpenGL a program gets by its file name alone, asked without a context or a picture |
| `scripts/games/*.zsh` | one per game: Quake Live (frame cap), Quake 4 (mod, what Play opens, the Lighting switch, the put-back), Quake and Quake II (their data three ways, asked of `q1.zsh use` and `q2.zsh use` with their folder variables pointed at `games/`). For the native games the choice of a source is the game script's own record (`games/quake/source`, `games/quake2/data/source.conf`), the same file its bundle's first-start window goes by: a game with files and no choice is "no data" to the backend too, and the backend keeps no second record. An owner's data is copied in (on APFS a clone), so a native game does not depend on the bottle (decided 16:44) |
| `scripts/q4-config.zsh` | Quake 4's saved config against what a start sets: `get`, `record`, `putback`, and `set` (one saved value written, for the Lighting switch). zsh and awk: it was Python until 19:25 |
| `scripts/test-platform.zsh` | the whole backend in a sandbox with a Wine that only pretends |

`scripts/common.zsh`, `scripts/ql.zsh`, `scripts/q4.zsh`, `scripts/q1.zsh`, `scripts/q2.zsh`,
`patches/wine` and `app/` are unchanged. The scripts that build Quake Live's files and Quake
4's engine copy still do; `engine.zsh` has folders of its own.

**Ran on the server (Linux):**
- `make -C glmt test`: 2,062 checks, 0 failures, at the commit with the per-name defaults.
- A probe of 383 OpenGL names (every name any source file of glmt has) against the library
  before and after those changes, as eight programs (no name, `quakelive_steam.exe`,
  `Quake4.exe`, `quake4.exe`, `ezquake`, `q2pro`, `quake2.exe`, `glmtbatch.exe`): the same
  answer for every name, the same function behind it, the same extension string.
- `scripts/test-platform.zsh`: 206 checks, 0 failures (193 at 15:02; the rule for the last
  app, `after-game` and `steam-copy` since). With four faults planted one at a
  time it fails where it should: the caller's environment passed on (1 check), the lighting
  on the command line (3), an older app's components going in (5), a move onto a bottle
  folder that is there (the test stops at the move and says so).

**Ran on a Mac (M5 Max), in a scratch clone with a work folder and a bottle of its own, under
the build lock, no game running; the two installed engines' five files by hash the same before
and after:**
- `scripts/engine.zsh build` and `install` (14:49:54 to 14:50:20 with Wine's tree configured;
  the first build of all, configure included, took a minute at 14:39): the patches apply as
  one set and compile; glmt's 2,062 checks, `smoke` 50 of 50 twice, `smoke4` 29 of 29; the
  set is whole by `components_missing`. `opengl32.dll` is 1.96 MB stripped (5.9 before), and
  still names the build folder twice: `__FILE__` in `wgl.c`. A release build needs
  `-ffile-prefix-map` or a neutral folder.
- **The gates on that engine (14:50:54 to 14:52:05; Wine started for small test programs
  only, in that bottle):** Quake Live's `batchtest` `f2d9ab33` with one crossing per call and
  in batches; `batchtest4` `966d8385` both ways, with the same hash of every call glmt
  receives.
- **By the program's name alone** (no `WINE_GLMT_EXE`, the engine's own glmt, the
  environment as the backend makes it): the test program named `quakelive_steam.exe` gets
  glmt's row for id Tech 3, batches without id Tech 4's table, `f2d9ab33`, and writes
  `glmt-quakelive_steam.log`; named `quake4.exe` it gets id Tech 4's row and table,
  `966d8385`, `glmt-quake4.log`; under any other name it gets the engine's own OpenGL and no
  batching, as every other program of a session does.
- `scripts/test-platform.zsh` with macOS's tools: all of its checks pass (173 at 14:53, 193
  at 15:02 with the names below). The real shared folder was not made.

**The set built again (15:09, `82f9d08`) so that no file of it names a folder of the Mac it
was built on, and the gates on it (15:09:30 to 15:10:23):**
- **Found: the Mach-O files carry the build folder's path too.** As the linker leaves them
  they list every source and object file by its path (the debug map in the symbol table).
  `strings` does not show it and `grep -a` does: in QL on Mac 0.1.0's bundle `winemac.so` has
  the developer's home folder 52 times, `win32u.so` 92, `opengl32.so` 4 (`opengl32.dll` 44,
  as known; `libglmt.dylib` none). So a guard over built files has to use `grep -a`.
- `engine.zsh` now strips the Mach-O files' debug symbols (`strip -S`, signed anew), compiles
  the 32-bit DLL with `-ffile-prefix-map`, and refuses a set of which any file names the work
  folder, the checkout, the home folder, `/Users/` or `/private/tmp/`. The export guard's own
  pattern over the six files: no match (`grep -a` on their strings and on the raw files).
- `batchtest` `f2d9ab33` and `batchtest4` `966d8385` again, both ways each.
- **The name gate without a picture (`scripts/nameprobe.zsh`):** `quakelive_steam.exe` batches
  without id Tech 4's table and is glmt's with the id Tech 3 row; `Quake4.exe`, in Steam's
  spelling, batches with the table and is glmt's with the id Tech 4 row; another name does
  not batch, and for it no pixel format is asked for, so nothing of the engine's own OpenGL is
  set up. The control of 14:51 that drew on the engine's own OpenGL is not run again.
- The two installed engines' five files by hash the same before and after, again.

**The words the windows and the backend share (agreed with the app's Quake 4 window,
15:00):**
- `status <game>`: the shared lines (`engine`, `components`, `bottle`, `steam`, `session`,
  `steam_login`, `retina`, `retina_applied`, `steambg`, `quitsteam`, `display_pixels`,
  `display_points`, `logs`, and more), a line `shared=<the other Windows games in the
  bottle>` only when there is one, then the game's: `game` (ok, downloading, none; a native
  game: none, free, full), `game_running`, `game_bytes`, `game_total`, `launch`, and its own.
  `status` without a game has every game's lines with `<game>_` in front (the pack).
- Quake 4's own: `q4max` (none, adding, or the version), `q4max_on`, `opens`, `map`, `maps`
  (the multiplayer maps, read from the game's and the mod's pk4 files: 49 with Q4Max on the
  developer's Mac), `tick`, `bots`, `warmup`, `lighting`, and `ambient`, `config`.
- For the native games' stage in the pack: `check <game> folder <dir>` prints the game
  script's three lines (`folder=`, `folder_state=`, `folder_message=`) and writes nothing,
  with exit code 0 whatever the folder is; `import <game> <folder>` is the write. `source
  <game>` is the script's whole account (`ready`, `source`, `data`, `steam`, `folder`, `free`
  and the counters of a running step); `status <game>` carries only `game`, `source` and
  `steam_copy` of it, and the counters while a step runs.
- `set <game> <key> <value>`; the shared keys said that way are the shared ones.
  `mod quake4 <zip>`. `stop` is `quit-steam`: it answers `@confirm <question>` with exit
  code 3 while a game runs or Steam downloads, and `stop force` then does it.
- There is no `cancel` verb: a window ends the backend's process of the running command
  (as QL on Mac 0.1.0 does), and that process ends Wine if a step of its own had started it.

**What an app runs needs nothing a Mac does not have (19:25).** `/usr/bin/python3` on a Mac
without Apple's command line tools is a stub that opens their installer, as `git` is. What
used Python is rewritten: Quake 4's config helper (`scripts/q4-config.zsh`, zsh and awk; 26
cases compared with the Python one before that went: outputs, exit codes and the files left,
with CRLF and LF configs, a file without a final newline, an empty one, awkward characters,
and a note the Python one had written), and the look whether a Focus is on
(`scripts/common.zsh`, with `tr` and `grep`). `scripts/test-platform.zsh` runs everything
with a `python3` in front of the path that fails at once and writes down that it was asked:
the backend, the games' files and the two games' own scripts pass, and nothing asked. What
the backend and its scripts use on a Mac: `zsh`, `awk`, `sed`, `grep`, `tr`, `od`, `head`,
`tail`, `cp`, `mv`, `find`, `shasum`, `md5`, `curl`, `tar`, `unzip`, `pgrep`, `ps`, `df`,
`caffeinate`, `codesign`, `xattr`, `open`, `shortcuts`, `system_profiler`; the games' own
scripts add `perl` (a real program on macOS 27, and what `shasum` itself is written in).

**Not run:** any game, Steam, or a bottle with Steam on the unified engine. So not seen: Quake
4's mouse and its missing capture devices by the program's name (the driver's lines appear
when a game clips the pointer; the test programs do not), Quake Live in play on the new
files, a second game started through a Steam that already runs, a real prefix moved, the
native bundles opened by the backend, and anything of the windows.
