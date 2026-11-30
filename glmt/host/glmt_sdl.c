/* glmt's host for a native program on SDL2: see glmt_sdl.h. Plain C: SDL hands the CAMetalLayer
 * over as a void pointer, and glmt takes it as one. Written to compile as C89 with GNU extensions
 * too, since it is built with the program's own flags (ezQuake's are -std=gnu89). */
#include "glmt_sdl.h"

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include <SDL_metal.h>

#include "glmt.h"

struct glmt_sdl
{
    SDL_Window *window;
    SDL_MetalView view; /* NULL: no Metal view, a surface nothing is shown from */
    glmt_surface *surface;
    glmt_context *context;
    int width, height;
};

static glmt_sdl *current;
static int started;
static char error[256] = "";

const char *glmt_sdl_error(void) { return error; }
glmt_sdl *glmt_sdl_current(void) { return current; }

/* A run nothing is shown from: the null backend, or GLMT_SDL_OFFSCREEN=1 with the Metal backend
 * (glmt then draws into a texture of its own, and glReadPixels reads it). */
static int offscreen(void)
{
    const char *backend = getenv("GLMT_BACKEND"), *off = getenv("GLMT_SDL_OFFSCREEN");
    return (backend && !strcmp(backend, "null")) || (off && *off && strcmp(off, "0"));
}

Uint32 glmt_sdl_window_flags(void)
{
    const char *driver = SDL_GetCurrentVideoDriver();

    if (offscreen() && (!driver || (strcmp(driver, "cocoa") && strcmp(driver, "uikit"))))
        return SDL_WINDOW_ALLOW_HIGHDPI;
    return SDL_WINDOW_METAL | SDL_WINDOW_ALLOW_HIGHDPI;
}

void *glmt_sdl_get_proc_address(const char *name) { return glmt_get_proc_address(name); }

int glmt_sdl_extension_supported(const char *name)
{
    const char *list = glmt_extensions(), *at;
    size_t len = name ? strlen(name) : 0;

    if (!len || strchr(name, ' ')) return 0;
    for (at = list; (at = strstr(at, name)); at += len)
        if ((at == list || at[-1] == ' ') && (at[len] == ' ' || !at[len])) return 1;
    return 0;
}

/* The drawable's size: the Metal view's in pixels, or the window's own where there is no view. */
static void drawable_size(glmt_sdl *host, int *width, int *height)
{
    *width = *height = 0;
    if (host->view) SDL_Metal_GetDrawableSize(host->window, width, height);
    if (*width <= 0 || *height <= 0) SDL_GetWindowSize(host->window, width, height);
    if (*width <= 0) *width = 1;
    if (*height <= 0) *height = 1;
}

/* The first of glmt's formats with alpha, 24 bits of depth, stencil and two buffers. */
static int pick_format(unsigned int *index)
{
    struct glmt_pixel_format format;
    unsigned int i;

    for (i = 0; i < glmt_pixel_format_count(); i++)
        if (!glmt_describe_pixel_format(i, &format) && format.alpha_bits && format.depth_bits >= 24 &&
            format.stencil_bits && format.double_buffer)
        {
            *index = i;
            return 1;
        }
    return 0;
}

glmt_sdl *glmt_sdl_create(SDL_Window *window)
{
    unsigned int format = 0;
    void *layer = NULL;
    glmt_sdl *host;

    error[0] = 0;
    if (!window)
    {
        snprintf(error, sizeof(error), "no window");
        return NULL;
    }
    if (current)
    {
        snprintf(error, sizeof(error), "glmt_sdl has one window at a time, and one exists");
        return NULL;
    }
    if (!started)
    {
        struct glmt_host info = {GLMT_ABI_VERSION, NULL};

        if (glmt_init(&info))
        {
            snprintf(error, sizeof(error), "glmt did not start (its log says why: GLMT_LOG, or stderr)");
            return NULL;
        }
        started = 1;
    }
    if (!pick_format(&format))
    {
        snprintf(error, sizeof(error), "glmt has no pixel format with depth and stencil");
        return NULL;
    }
    if (!(host = calloc(1, sizeof(*host))))
    {
        snprintf(error, sizeof(error), "out of memory");
        return NULL;
    }
    host->window = window;

    if (SDL_GetWindowFlags(window) & SDL_WINDOW_METAL)
        if ((host->view = SDL_Metal_CreateView(window))) layer = SDL_Metal_GetLayer(host->view);
    if (!layer && !offscreen())
    {
        snprintf(error, sizeof(error), "SDL made no Metal view for the window (%s): was it created with SDL_WINDOW_METAL?",
                 SDL_GetError());
        goto fail;
    }

    drawable_size(host, &host->width, &host->height);
    if (!(host->surface = glmt_surface_create(layer, host->width, host->height, format)))
    {
        snprintf(error, sizeof(error), "glmt made no surface of %dx%d", host->width, host->height);
        goto fail;
    }
    if (!(host->context = glmt_context_create(NULL)) || glmt_make_current(host->context, host->surface))
    {
        snprintf(error, sizeof(error), "glmt made no context");
        goto fail;
    }
    current = host;
    return host;

fail:
    if (host->context) glmt_context_destroy(host->context);
    if (host->surface) glmt_surface_destroy(host->surface);
    if (host->view) SDL_Metal_DestroyView(host->view);
    free(host);
    return NULL;
}

void glmt_sdl_destroy(glmt_sdl *host)
{
    if (!host) return;
    glmt_make_current(NULL, NULL);
    glmt_context_destroy(host->context);
    glmt_surface_destroy(host->surface);
    if (host->view) SDL_Metal_DestroyView(host->view);
    if (current == host) current = NULL;
    free(host);
}

void glmt_sdl_resize(glmt_sdl *host)
{
    int width, height;

    if (!host) return;
    drawable_size(host, &width, &height);
    if (width == host->width && height == host->height) return;
    host->width = width;
    host->height = height;
    glmt_surface_resize(host->surface, width, height);
}

void glmt_sdl_drawable_size(glmt_sdl *host, int *width, int *height)
{
    int w = 0, h = 0;

    if (host) drawable_size(host, &w, &h);
    if (width) *width = w;
    if (height) *height = h;
}

void glmt_sdl_swap(glmt_sdl *host, int interval)
{
    if (!host) return;
    glmt_sdl_resize(host);
    glmt_swap_buffers(host->surface, interval < 0 ? 1 : interval);
}
