/* Prototypes of glmt's OpenGL entry points, from gl_impl.inc. */
#ifndef GLMT_API_H
#define GLMT_API_H

#include "gl.h"
#include "glmt.h"

/* The entry points are exported under their glmt_ names too: a native program that calls OpenGL
 * by name links them directly (host/glmt_sdl.h, tools/gen-gl-names.py), the ones every program gets
 * and the ones of its own game (a library built for that game, make GAME=...). Wine's driver asks
 * glmt_get_proc_address as before, which gives a game only what is its own. */
#define GL_IMPL(ret, name, params) GLMT_API ret glmt_##name params;
#define GL_GAME(feature, ret, name, params) GLMT_API ret glmt_##name params;
#include "gl_impl.inc"
#undef GL_IMPL
#undef GL_GAME

#endif
