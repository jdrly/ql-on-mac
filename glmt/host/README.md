# glmt's host for native programs

glmt has no window code. A host gives it a `CAMetalLayer` and asks for OpenGL entry points by
name. Under Wine the host is the Mac driver. A program built for the Mac itself needs no Wine,
and for programs that sit on SDL2 the host is this folder.

`glmt_sdl.c` is compiled into the program, because it needs SDL's headers, and the program links
`libglmt.dylib`. The program makes a Metal window, and SDL's Metal view supplies the layer.
`glmt_sdl.h` lists which call stands in for which of SDL's OpenGL calls. It is written to compile
as gnu89 too, since it is built with the program's own flags.

| In place of | The host's call |
|---|---|
| `SDL_CreateWindow(..., SDL_WINDOW_OPENGL)` | `SDL_CreateWindow(..., glmt_sdl_window_flags())` |
| `SDL_GL_CreateContext(window)` | `glmt_sdl_create(window)` |
| `SDL_GL_GetProcAddress(name)` | `glmt_sdl_get_proc_address(name)` |
| `SDL_GL_ExtensionSupported(name)` | `glmt_sdl_extension_supported(name)` |
| `SDL_GL_SetSwapInterval`, `SDL_GL_SwapWindow` | `glmt_sdl_swap(host, interval)` |
| `SDL_GL_GetDrawableSize` | `glmt_sdl_drawable_size(host, &w, &h)` |
| `SDL_GL_DeleteContext` | `glmt_sdl_destroy(host)` |

One window, one context, one thread. How frames reach the display is glmt's own setting,
`GLMT_PRESENT` in the environment.

## Programs that call OpenGL by name

Some programs call `glBegin(...)` directly and not through a pointer they asked for. Those are
compiled with `glmt_gl_names.h` included before OpenGL's header (`-include`). `make` writes it
into glmt's build folder from `src/gl_impl.inc`. It turns every name glmt implements for every
program into the function the library exports, `glmt_glBegin`. The program does not link the
system's OpenGL, so a name glmt lacks fails the link and does not bind to an OpenGL without a
context.

## A library for one game

`make GAME=EZQUAKE FEATURES=0x30u BUILD=<folder>` builds glmt for that game alone. `GAME` is the name
in `enum glmt_game` without its prefix, `FEATURES` the game's features (`GLMT_FEATURES_<GAME>` in `src/internal.h`;
a value that is not the game's row does not compile). The game is then fixed when the library is compiled: what it has is a constant, the other games' paths
compile out, and the program's name is not asked. A native program carries such a library with
it. Without `GAME` the library decides by the program's name, which is what Wine's driver loads.

## Runs without a display

With `GLMT_BACKEND=null` the host leaves the Metal window flag out where the video driver has no
Metal: SDL's dummy driver, on Linux too. That is how a new program's missing calls are found
before a Mac is involved. With `GLMT_SDL_OFFSCREEN=1` and `SDL_VIDEODRIVER=dummy` on a Mac the
Metal backend draws into a texture of its own and no window appears, so the program's own
screenshot shows what glmt drew.

## The app bundle's executable

`applauncher.c` is the executable of a native game's app bundle. It reads
`Contents/Resources/launcher.conf`, sets the game's environment and arguments from it, and
becomes the game's binary, which sits beside it in `Contents/MacOS`. The file's header lists the
directives: `run`, `env`, `home`, `log`, `need`, `arg`, `arg-unless`, `args-env`, `arg-alone`,
`arg-folder-with`.

### Folders from whoever opens the app

A value in the file may take parts from the environment, so that one bundle serves an app that
hands the game's folder over and a plain double click alike:

```
env QOM_GAME_DIR=${HOME}/Library/Application Support/Quakes on Mac/games/quake
arg -basedir
arg ${QOM_GAME_DIR}/nquake
```

- `${NAME}` is the environment's NAME. Unset or empty, it is an alert and no start: a missing
  folder must not turn `${X}/nquake` into `/nquake`.
- `${NAME:-otherwise}` is NAME, or else what follows, which may hold another `${...}` or
  nothing (`${NAME:-}` where an empty value is meant).
- The lines are filled in in the file's order, and an `env` line counts for the lines below it.
  `env` keeps the caller's value, so the two lines above give the caller's folder or else the
  one written there, and the game has the variable too.
- `${HOME}` is the user's on every line, also below a `home` line.
- The `home` line is for the game alone. A window before the game (below) keeps the user's
  `HOME`, and so does every program it starts.
- `APPLAUNCHER_FOLDER` is set before the file is read: the folder the launcher is in
  (`Contents/MacOS`).
- A line without `${` is taken as it was before.

`scripts/test-q1-bundle.zsh` runs the launcher on such files on any machine. With
`APPLAUNCHER_NO_ALERT` in the environment the launcher's alerts go to stderr only, which is how
a test starts it on a Mac.

### A window before the game

Two more directives put a window in front of the game, for a first start that has to ask where
the game's data is:

```
window FirstStart        a program in Contents/MacOS that shows the window
gate /some/file          the game starts at once only if this file exists
```

With a `window` line the launcher becomes that program in place of the game when a gate file is
missing, when Option is held while the app opens, or when the environment has
`APPLAUNCHER_WINDOW`. When the player says play, the window calls `applauncher_play(argv)` from
`applauncher_handover.h`. That is an exec back into the launcher, which then becomes the game.

The process the user opened stays the same process from the window to the game. That is what
keeps macOS's game label on it. I tested three ways of handing over with `proto/handover.m` and
`proto/handover-test.zsh` and read what the game policy daemon logged:

| Hand-over | The label |
|---|---|
| exec in place | Kept. One process from the window to the game. |
| The same bundle opened again through Launch Services, the window's process ends | Kept. The new process is found as a game again. |
| The game as a child process of the window | Lost. The child is never found. |

A launcher file without a `window` line behaves as it always did.

```sh
cc -O2 -arch arm64 -o MyGame.app/Contents/MacOS/launcher applauncher.c   # CFBundleExecutable = launcher
```

It is a program and not a shell script because of Game Mode. macOS takes a process for a game by
the executable it is started as. A bundle whose executable is a script starts as `/bin/sh`, and
the game policy daemon then never finds the game, whatever the bundle's `Info.plist` says. The
keys that matter there are `LSSupportsGameMode` and a games category in
`LSApplicationCategoryType`.
