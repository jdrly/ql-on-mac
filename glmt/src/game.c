/* Which game glmt runs for, decided once at glmt_init by the program's name.
 *
 * glmt was written for one game. Another game may need an extension, an entry point or a version
 * string that would move Quake Live onto a code path glmt does not have, and one Steam session
 * starts several games with one environment. So what a program is offered goes by the program's
 * file name, and a name this file does not know gets exactly what Quake Live gets.
 *
 * To add a game: an enum value in internal.h, a definition in `games`, the names of its programs in
 * `programs`. Entry points that only some games get are GL_GAME lines in gl_impl.inc, tied to a
 * GLMT_FEATURE_* bit: glmt_get_proc_address returns NULL for them in every other game. */
#include <stdlib.h>
#include <string.h>

#include "internal.h"

/* What Quake Live's renderer gets. GL_EXT_compiled_vertex_array is what puts id Tech 3 on
 * glDrawElements (r_primitives 2) instead of a glArrayElement call per index; the multitexture pair
 * gives lightmapped surfaces one pass instead of two. Nothing here promises shaders, framebuffer
 * objects or buffer objects, so the game stays on its fixed-function path.
 * tests/test_main.c compares this string and the version with literals: neither changes unnoticed. */
#define IDTECH3_EXTENSIONS \
    "GL_ARB_multitexture " \
    "GL_EXT_compiled_vertex_array " \
    "GL_EXT_texture_env_add " \
    "GL_ARB_texture_env_add " \
    "GL_EXT_texture_filter_anisotropic " \
    "GL_EXT_texture_edge_clamp " \
    "GL_SGIS_texture_edge_clamp " \
    "GL_EXT_bgra"

static const struct glmt_game_def games[] = {
    /* 1.3 is what glmt has all of for id Tech 3: multitexture and the add environment are core
     * there. */
    [GLMT_GAME_IDTECH3] = {"idtech3", "1.3 glmt", IDTECH3_EXTENSIONS, GLMT_FEATURES_IDTECH3, GLMT_MAX_TEX_UNITS},
    /* id Tech 4 (Quake 4), in stages (docs/games/q4.md): the list grows as the entry points behind a
     * name exist. So far, to get the game through its start and its first frames into a log:
     *   - the four extensions it refuses to start without (combine, cube map, dot3, multitexture)
     *     and the two Quake 4 adds (texture compression with S3TC, range draws);
     *   - ARB programs are taken, translated and kept, and a draw under a program is dropped;
     *   - cube maps are accepted and not kept, GL_COMBINE draws as GL_MODULATE.
     *   - buffer objects, which the game calls into whether they are offered or not (Quake4.exe
     *     has 44 calls of glBindBufferARB and checks before none of the ones read: without the
     *     extension that is a call through a null pointer in its first frame).
     * The version stays below what the game is known to test for. */
    [GLMT_GAME_IDTECH4] = {"idtech4", "1.3 glmt",
                           IDTECH3_EXTENSIONS
                           " GL_ARB_texture_env_combine GL_ARB_texture_cube_map GL_ARB_texture_env_dot3"
                           " GL_ARB_texture_compression GL_EXT_texture_compression_s3tc GL_EXT_draw_range_elements"
                           " GL_ARB_vertex_buffer_object"
                           " GL_ARB_vertex_program GL_ARB_fragment_program"
                           /* (shadow volumes in one draw each: r_useTwoSidedStencil, on by default) */
                           " GL_EXT_stencil_two_side",
                           GLMT_FEATURES_IDTECH4, GLMT_STATE_TEX_UNITS},
    /* ezQuake's classic renderer on its path without shaders and buffer objects (docs/games/q1.md).
     * It scales every picture whose size is not a power of two unless this extension is there;
     * glmt's textures have any size. The version stays 1.3: 1.4 would make it set up fog, which
     * glmt does not draw. Its features: the entry points and the three things inside shared entry
     * points that only it is given (GLMT_FEATURE_EZQUAKE in internal.h), and a glBegin that grows. */
    [GLMT_GAME_EZQUAKE] = {"ezquake", "1.3 glmt", IDTECH3_EXTENSIONS " GL_ARB_texture_non_power_of_two", GLMT_FEATURES_EZQUAKE,
                           GLMT_MAX_TEX_UNITS},
    /* Quake II (docs/games/q2.md). The strings are Quake Live's: the original tests for the compiled
     * vertex array name and, of what glmt lacks, for point parameters, paletted textures and SGIS
     * multitexture; Q2PRO's fixed-function renderer takes ARB multitexture, the compiled vertex
     * array pair and anisotropy. What differs is behaviour: the original's cinematics are uploads
     * to texture name 0, Q2PRO scrolls surfaces with the texture matrix, and the original draws all
     * its particles in one glBegin. */
    [GLMT_GAME_IDTECH2] = {"idtech2", "1.3 glmt", IDTECH3_EXTENSIONS,
                           GLMT_FEATURES_IDTECH2, GLMT_MAX_TEX_UNITS},
};

/* Programs by file name, lower case. Everything else is GLMT_GAME_IDTECH3. */
static const struct
{
    const char *exe;
    enum glmt_game game;
} programs[] = {
    {"quake4.exe", GLMT_GAME_IDTECH4},
    /* the native program's name in its bundle (ezQuake.app/Contents/MacOS/ezQuake) */
    {"ezquake", GLMT_GAME_EZQUAKE},
    {"quake2.exe", GLMT_GAME_IDTECH2},
    /* Q2PRO: the native build (the process's own name) and its Windows build */
    {"q2pro", GLMT_GAME_IDTECH2},
    {"q2pro.exe", GLMT_GAME_IDTECH2},
};

const struct glmt_game_def *glmt_game = &games[GLMT_GAME_IDTECH3];

static const char *program_override;

void glmt_set_program_name(const char *name) { program_override = name; }

/* The name of the program glmt is loaded into.
 *   - What a test or a native tool said (glmt_set_program_name, GLMT_PROGRAM). GLMT_PROGRAM is for a
 *     tool's own environment (tools/smoke.m): never set it for a Wine session, where every process
 *     would read it.
 *   - In Wine: the process's name. Wine's loader calls setprogname() with the file name of the
 *     first word of the command line the process was started with (dlls/ntdll/unix/env.c,
 *     rebuild_argv and set_process_name), which for a game Steam starts is its quoted path. The
 *     Mac driver decides by the image's path instead (patches/wine/0001), so the two can differ for
 *     a program started under another name than its file's; such a program gets the default. */
static const char *program_name(void)
{
    const char *name = program_override;

    if (!name || !*name) name = getenv("GLMT_PROGRAM");
#if defined(__APPLE__)
    if (!name || !*name) name = getprogname();
#endif
    return name && *name ? name : "";
}

/* The program's file name as glmt knows it (its path's last part), "" if it is not known. */
const char *glmt_program_file(void)
{
    const char *name = program_name(), *slash;

    if ((slash = strrchr(name, '\\'))) name = slash + 1;
    if ((slash = strrchr(name, '/'))) name = slash + 1;
    return name;
}

void glmt_game_select(void)
{
    const char *name = program_name(), *slash;
    char lower[64];
    size_t i;

    if ((slash = strrchr(name, '\\'))) name = slash + 1;
    if ((slash = strrchr(name, '/'))) name = slash + 1;
    for (i = 0; name[i] && i < sizeof(lower) - 1; i++)
        lower[i] = name[i] >= 'A' && name[i] <= 'Z' ? (char)(name[i] + 32) : name[i];
    lower[i] = 0;

#ifdef GLMT_FIXED_GAME
    /* a library built for one game (internal.h): the table of names is not asked. FEATURES has to
     * be the game's row, or the library would be compiled without something the game is given. */
    _Static_assert((uint32_t)(GLMT_FIXED_FEATURES) ==
                       (GLMT_FIXED_GAME == GLMT_GAME_IDTECH4   ? GLMT_FEATURES_IDTECH4
                        : GLMT_FIXED_GAME == GLMT_GAME_EZQUAKE ? GLMT_FEATURES_EZQUAKE
                        : GLMT_FIXED_GAME == GLMT_GAME_IDTECH2 ? GLMT_FEATURES_IDTECH2
                                                               : GLMT_FEATURES_IDTECH3),
                   "FEATURES is not this game's row in game.c: see GLMT_FEATURES_* in internal.h");
    (void)programs;
    glmt_game = &games[GLMT_FIXED_GAME];
    if (glmt_game->features != (uint32_t)(GLMT_FIXED_FEATURES))
        glmt_log("glmt: built with features 0x%x for %s, and game.c gives it 0x%x: build it again with FEATURES=0x%xu",
                 (unsigned)(GLMT_FIXED_FEATURES), glmt_game->name, (unsigned)glmt_game->features, (unsigned)glmt_game->features);
    glmt_log("glmt: built for %s (program \"%s\")", glmt_game->name, lower);
#else
    glmt_game = &games[GLMT_GAME_IDTECH3];
    for (i = 0; i < sizeof(programs) / sizeof(programs[0]); i++)
        if (!strcmp(programs[i].exe, lower)) glmt_game = &games[programs[i].game];
    glmt_log("glmt: program \"%s\": %s", lower, glmt_game->name);
#endif
}

const char *glmt_extensions(void) { return glmt_game->extensions; }
