# The games on the launcher kit

Each folder here is one game's (or one window's) Swift on the [launcher kit](../kit/README.md):
its model, its art and its views. An app compiles the kit, the folders it shows, and its own
part. The pack compiles all of them (Quake Live's without its 0.1.0 model).

| Folder | What | State (2026-11-24) |
|---|---|---|
| `ql/` | Quake Live on the shared backend: its window, its stage for the pack, and the move of a QL on Mac 0.1.0 install | In the Quake Live launcher (`../src/native`, `../build.zsh`, [`../README.md`](../README.md)) and in the pack. Its model runs against the backend in a sandbox (`../scripts/test-window.zsh`). |
| `q4/` | Quake 4: its window and its stage | A window on the shared backend. No app yet, so its window has never been opened. `q4/render.zsh` draws it, `q4/test-window.zsh` drives its model. |
| `firststart/` | The first start of Quake and Quake II: which game files to play with | A program for the native games' bundles. `firststart/build.zsh` builds it. Not yet in a bundle; its window has never been opened. |
| `pack/` | The pack: all four games in one window | The window on the shared backend, and in an app ([`../pack`](../pack/README.md)) whose window has never been opened. `pack/render.zsh` draws it, `pack/test-window.zsh` drives its model. |

A Steam game's window (Quake Live, Quake 4) is put together from the kit's pieces in
`../kit/Sources/SteamGame.swift`; the game's folder adds its art and its own settings.

## Quake 4 on the shared backend

`QuakeFourModel` is a game on the shared backend (`scripts/qom.zsh`, `docs/platform.md`):
`../kit/Sources/PlatformGame.swift` has what every Steam game shares there (the status, Install
and Repair with their steps, Play with the stages of a start, Steam's window, the question
before Steam is quit under a game, the settings, that an app's window is open), and the game's
own file adds how Play starts it, Q4Max and the lighting. The model keeps no folder's path: the
backend says where the logs are.

`q4/test-window.zsh` (on a Mac, after `q4/render.zsh`) runs that model against the backend in
the sandbox of `scripts/test-platform.zsh`, without a window: install, the wait for Steam, each
setting through the backend and back, the lighting switch taken and refused under a running
game, a file that is not Q4Max, Q4Max's lines and a server of one's own, a whole start stage by
stage, the question before Steam is quit, the app's window said open and closed, a start that
fails, Uninstall. Not covered: clicks, the file chooser, a real Q4Max archive, a real Wine
session.

## The pack

`PackModel` asks the shared backend for one status of all four games (`qom.zsh status`) and
hands it on. Nothing else in the window keeps a timer.

- **Quake 4 and Quake Live** are their own models (`QuakeFourModel`, `QuakeLivePlatformModel`),
  fed from that status, and their stages are the views their own windows use.
- **Quake and Quake II** show the three rows of their first-start window: `FirstStartModel`
  with the backend as its transport (`source <game>`, `check <game> folder <dir>`,
  `import <game> steam|free|<dir>` on Play, `play <game>`, `steam-copy <game>`). A folder is
  looked at when it is chosen and taken on Play, as there. Play opens the game's own app and
  the pack stays open. The panel is asked again only while its game is on the stage or it is
  at work.
- **A game that is not installed has its stage too.** A Steam game: Download on Steam, and the
  install's five steps with the shared ones done where another game put them there; its own
  model runs that install (`PlatformGame.run`), as in its own window. Quake or Quake II: the
  three rows with nothing in use, and Download on Steam while Steam's copy is chosen and not
  there, else Install, which makes the chosen source the game's and starts nothing. Install in
  a Steam game's box starts its install; in Quake's or Quake II's box it puts the game on the
  stage, where the person says which files to play with.
- **A QL on Mac 0.1.0 install on the same Mac** (its bottle, not moved, and no bottle shared
  yet) is asked about before anything here makes a second Steam: update QL on Mac first, or go
  on with a new Steam (`../kit/Sources/OldInstall.swift`). The question has the stage while no
  game is on it, comes back at an install that needs Steam after "Not Now", and is gone by
  itself once QL on Mac has moved its bottle or a shared Steam is there. Quake Live's box says
  "In QL on Mac" meanwhile. The Quake 4 window asks the same, in its own width. Nothing but
  QL on Mac itself moves or uses that bottle; "Open QL on Mac" only opens the app.
- **An install of several games is the pack's**: all four, or the ones missing (`install
  <game>...`). The design's five rows stand in the order the backend takes them, each marked by
  which of the backend's steps it covers (`PackModel.installRows`, the one place that knows).
  Quake and Quake II get their free data and can be played at once; an owner switches to
  Steam's copy in the game's panel. An install that also fetched Steam's copies would add its
  steps in that one function.
- **Every question to the person goes through `PackModel.ask`** (and `PlatformGame.ask` for
  the Steam games' own), so that a test answers them and nothing is put on screen.

`pack/test-window.zsh` (on a Mac, after `pack/render.zsh`) runs that model against the backend
in the sandbox of `scripts/test-platform.zsh`, without a window: Install All Four step by step,
Quake's free data caught on its way (the test slows the fetch, and the bytes in the box and in
the fifth row are checked against the sum of the list's sizes), quitting in the middle of that
(asked about, refused, then taken: the install stops and the backend is told), the rest
installed, the boxes' states, Quake's panel (its source, Play through the backend, a folder looked at
without anything written and then taken by Play, Download on Steam up to Steam's page), each
Steam game's stage and a setting of each through the backend, a shared setting, a running game
and the question before Steam is quit under it, one game uninstalled and installed again alone,
everything uninstalled; then, with a QL on Mac 0.1.0 install put beside the sandbox, the
question (Not Now, Open QL on Mac through a stand-in that opens nothing, Start with a New Steam and the install
that waited, on Quake 4's own stage) and Quake installed from its panel. The tool refuses to run unless every stand-in of the sandbox is named,
`open` among them: outside it an install would download and Play would open a game.

What it leaves open:

- **How far Steam is with a native game's copy** the panel reads from the game script's
  `steam=` line, which in the sandbox stays at `no-engine` (the script's own look at the engine
  is the real one). Only the backend's side of "Download on Steam" is checked there.
- **The two menus** (More, and a game's own) are the system's and are in no picture.
- **"126 MB download"** under the install's first row is a line of the window's own, not a
  number the backend gives.
- Not covered by anything: clicks, the real window, a real install, a real game started.

## The first-start window in a game's bundle

`FirstStart` is the program a native game's launcher shows before the game (the `window` line of
`launcher.conf`, see `glmt/host`). To put it into a bundle:

- `firststart/.build/FirstStart` to `Contents/MacOS/FirstStart`;
- `Fonts/` and the game's two pictures in `Art/` to `Contents/Resources/`;
- `Contents/Resources/first-start.conf`: `game=quake` (or `quake2`), `script=<the game's
  script>` and, where the bundle carries the shared backend, `backend=<qom.zsh>` for "Get It
  from Steam"; both paths from Resources;
- `window FirstStart` in the bundle's `launcher.conf`.

It follows the game's script through `source`, looks at a folder with `check folder`, takes a
source with `use`, and on Play becomes the game: `applauncher_play`, an exec in place, at once,
with the window still open. The app ends when the window is closed by hand; Play never closes
it, so that cannot happen before the exec. The window passes its own environment on to the
script, so what the launcher's `launcher.conf` sets reaches it.

### What is checked, and against what

- **The window's states** are rendered for both games and laid beside the design's frames.
- **The status the model reads** was taken from the real `scripts/q1.zsh` on 2026-11-24, in a
  scratch folder: nothing chosen, a folder without the file, a folder with a wrong file, a good
  folder while the free files download and after, `use steam` without Steam's copy, `use none`.
  The model was changed to what that showed (below). `check folder` was run the same way for
  both games, and Quake II's `source` with nothing chosen: the same lines, with Steam's and
  the free files' sizes printed all the time, which the window shows only while they download.
  Quake II's `use` was not run here.
- **The hand-over and the rest of what the buttons do**: `firststart/test-handover.zsh` (on a
  Mac, after `build.zsh`) drives the program without a window, against stand-ins for the
  script, the backend and the launcher. Play runs `use`, the status is followed until the
  source is the game's, and the process becomes the launcher with `APPLAUNCHER_PLAY` set and
  its arguments one by one. A folder is looked at without anything being written and taken
  only by Play, also when another folder was the game's before. Download on Steam calls the
  backend with the game's name, follows Steam to the copy and comes back to the choices
  without starting the game. A `use` or a backend that fails, a missing launcher and a
  launcher that cannot be run start nothing and say why.
- **Not checked by anything:** the real window and a click in it; a real launcher and game
  after the hand-over; "Download on Steam" against the real backend; `check folder` and
  Quake II's script as they really answer (their workers tested those).

### How it treats a source

- **A folder is looked at when it is chosen and taken on Play.** Choose… runs `check folder`,
  which writes nothing: the row says what the folder holds, and the launcher's gate stays as
  it was. Play runs `use folder`, which copies the file and writes the choice.
- **Any source fetches the game's free files first** if they are not there. While that runs
  Play's place says "Downloading nQuake…" with the amount, whichever source is being set up.
- **A source made ready in this window is not "In use".** That mark is for a window opened
  again (Option held) on the source the game already ran on.
- **Download on Steam** asks the backend first whether a QL on Mac 0.1.0 install has a Steam of
  its own (`status`: `old_ql`, `bottle`). If so the question of `../kit/README.md` ("A QL on
  Mac 0.1.0 install") takes the choices' place, and the download goes on after "Start with a
  New Steam".
- **Download on Steam** then runs the shared backend's `steam-copy <game>`. Its five rows are read
  from the script's `steam=` (how far Steam is), with the backend's own download in the first.
  A bundle without the backend says that getting the game from Steam is not in this build.

### What it does where the design leaves room

- **Play with the free version chosen** downloads it first if it is not there, shows that in
  Play's place, and then starts the game by itself: the person pressed Play.
- **Download on Steam** ends back at the choices, with Steam's copy found and Play ready. It
  does not start the game by itself after a download of minutes the person may have left.
