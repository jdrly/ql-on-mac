/* glmt's host for a native program on SDL2.
 *
 * glmt has no window code: a host gives it a CAMetalLayer and asks for OpenGL entry points by name
 * (glmt.h). Under Wine the host is the Mac driver. For a program built natively for the Mac that
 * sits on SDL2 (ezQuake, Q2PRO) it is this file: SDL's Metal view supplies the layer.
 *
 * The program compiles glmt_sdl.c into itself (it needs SDL's headers, so it is not part of
 * libglmt) and links libglmt. In place of SDL's OpenGL calls:
 *
 *   SDL_CreateWindow(..., SDL_WINDOW_OPENGL)   SDL_CreateWindow(..., GLMT_SDL_WINDOW_FLAGS)
 *   SDL_GL_CreateContext(window)               glmt_sdl_create(window)
 *   SDL_GL_GetProcAddress(name)                glmt_sdl_get_proc_address(name)
 *   SDL_GL_ExtensionSupported(name)            glmt_sdl_extension_supported(name)
 *   SDL_GL_SetSwapInterval, SDL_GL_SwapWindow  glmt_sdl_swap(host, interval)
 *   SDL_GL_GetDrawableSize                     glmt_sdl_drawable_size(host, &w, &h)
 *   SDL_GL_DeleteContext                       glmt_sdl_destroy(host)
 *
 * One window, one context, one thread: the thread that calls glmt_sdl_create draws.
 *
 * A program that also calls OpenGL functions by their names (glBegin(...), not through a pointer it
 * got from glmt_sdl_get_proc_address) is compiled with glmt_gl_names.h included before OpenGL's
 * header (-include): it turns each name glmt implements into glmt's exported function, and the
 * program must not link the system's OpenGL. A name glmt lacks then fails the link, instead of
 * binding to an OpenGL that has no context.
 *
 * How frames reach the display is glmt's own setting, GLMT_PRESENT in the environment (glmt's
 * README): tear by default, async for a presenter thread. */
#ifndef GLMT_SDL_H
#define GLMT_SDL_H

#include <SDL.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct glmt_sdl glmt_sdl;

/* The program makes its window with these flags and without SDL_WINDOW_OPENGL:
 * SDL_WINDOW_METAL | SDL_WINDOW_ALLOW_HIGHDPI. With the second the window's size is in points and
 * the drawable's in pixels: OpenGL's viewport counts in what glmt_sdl_drawable_size returns.
 * (A function, called after SDL's video is up: in a run nothing is shown from, on a video driver
 * that has no Metal, SDL's dummy one or Linux's, it leaves SDL_WINDOW_METAL out, which SDL would
 * refuse. Such a run is GLMT_BACKEND=null, or GLMT_SDL_OFFSCREEN=1 with the Metal backend.) */
Uint32 glmt_sdl_window_flags(void);
#define GLMT_SDL_WINDOW_FLAGS glmt_sdl_window_flags()

/* Starts glmt (once per process), makes the window's Metal view, a surface of the drawable's size
 * with 24 bits of depth and 8 of stencil, and a context that is current on the calling thread.
 * NULL on failure: glmt_sdl_error says why. With GLMT_BACKEND=null or GLMT_SDL_OFFSCREEN=1 a
 * window without a Metal view (SDL_VIDEODRIVER=dummy) gets a surface nothing is shown from: the
 * null backend draws nothing, the Metal backend draws into a texture of its own that glReadPixels
 * reads, so a program's screenshot can be checked on a Mac without a window on its screen. */
glmt_sdl *glmt_sdl_create(SDL_Window *window);
void glmt_sdl_destroy(glmt_sdl *host);
/* Why the last glmt_sdl_create failed. */
const char *glmt_sdl_error(void);
/* The host glmt_sdl_create made last and glmt_sdl_destroy has not taken, or NULL. */
glmt_sdl *glmt_sdl_current(void);

/* glmt's entry point of that name, or NULL. Valid at any time, also before glmt_sdl_create; what a
 * program is offered goes by its file name (glmt's game.c), which glmt reads at glmt_sdl_create. */
void *glmt_sdl_get_proc_address(const char *name);
/* 1 if the extension is in glmt's list for this program (a whole name, not a substring). */
int glmt_sdl_extension_supported(const char *name);

/* Shows the frame. interval 0: at once; 1 or more: with the display's refresh. Before it presents
 * it takes over a changed drawable size, so a program that only swaps needs no resize call. */
void glmt_sdl_swap(glmt_sdl *host, int interval);
/* Takes over the drawable's size now: after SDL_WINDOWEVENT_SIZE_CHANGED or a change of
 * fullscreen, when the program wants the new size before its next frame. */
void glmt_sdl_resize(glmt_sdl *host);
/* The drawable's size in pixels. */
void glmt_sdl_drawable_size(glmt_sdl *host, int *width, int *height);

#ifdef __cplusplus
}
#endif

#endif
