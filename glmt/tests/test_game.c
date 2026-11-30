/* What a program is offered goes by its name (src/game.c). Quake Live's side of it is compared with
 * literals here: a change to what Quake Live gets fails these checks and has to be meant. */
#include <string.h>

#include "api.h"
#include "check.h"
#include "internal.h"
#include "record.h"

static struct rec *rec;
static glmt_context *ctx;
static glmt_surface *surface;

static void begin_as(const char *test, const char *program)
{
    rec = rec_create(1 << 20);

    current_test = test;
    glmt_set_backend(&rec->base);
    glmt_set_program_name(program);
    glmt_init(NULL);
    ctx = glmt_context_create(NULL);
    surface = glmt_surface_create(NULL, 640, 480, 0);
    glmt_make_current(ctx, surface);
}

static void end(void)
{
    glmt_make_current(NULL, NULL);
    glmt_context_destroy(ctx);
    glmt_surface_destroy(surface);
    /* the tests after this one run as a program without a name */
    glmt_set_program_name(NULL);
    glmt_game_select();
}

/* The names only id Tech 4 gets. */
static const char *const idtech4_only[] = {
    "glBindProgramARB", "glGenProgramsARB", "glProgramStringARB", "glProgramEnvParameter4fvARB",
    "glProgramLocalParameter4fvARB", "glDrawRangeElementsEXT", "glCompressedTexImage2DARB", "glVertexAttribPointerARB",
    "glEnableVertexAttribArrayARB", "glDisableVertexAttribArrayARB", "glBindBufferARB", "glBufferDataARB",
    "glMapBufferARB", "glGetBufferParameteriv",
};

/* The OpenGL 1.1 names only ezQuake gets an implementation of; every other game keeps the stub it
 * always had for them (a function that says once that it was called). glCopyTexSubImage2D is
 * ezQuake's and id Tech 4's. */
static const struct
{
    const char *name;
    void *address;
} ezquake_only[] = {
    {"glFogf", (void *)glmt_glFogf},
    {"glFogfv", (void *)glmt_glFogfv},
    {"glFogi", (void *)glmt_glFogi},
    {"glFogiv", (void *)glmt_glFogiv},
    {"glGetTexEnviv", (void *)glmt_glGetTexEnviv},
    {"glGetTexEnvfv", (void *)glmt_glGetTexEnvfv},
    {"glGetTexLevelParameteriv", (void *)glmt_glGetTexLevelParameteriv},
    {"glGetTexLevelParameterfv", (void *)glmt_glGetTexLevelParameterfv},
    {"glGetTexImage", (void *)glmt_glGetTexImage},
};

/* Each game's row as it was on its own branch, by number: its features (the value a library for one
 * game is built with), its texture units, and which of ezQuake's names it has. */
static void row_is(const char *program, const char *name, uint32_t features, int units, bool ezquake, bool copy)
{
    GLint value = 0;

    begin_as("a game's row", program);
    CHECK(!strcmp(glmt_game->name, name));
    CHECK_EQ(glmt_game->features, features);
    CHECK_EQ(glmt_game->tex_units, units);
    glmt_glGetIntegerv(GL_MAX_TEXTURE_UNITS, &value);
    CHECK_EQ(value, units);
    for (size_t i = 0; i < sizeof(ezquake_only) / sizeof(ezquake_only[0]); i++)
    {
        void *address = glmt_get_proc_address(ezquake_only[i].name);
        /* never NULL: an OpenGL 1.1 name, which the game's loader takes without a check */
        CHECK(address != NULL);
        CHECK((address == ezquake_only[i].address) == ezquake);
    }
    CHECK(glmt_get_proc_address("glCopyTexSubImage2D") != NULL);
    CHECK((glmt_get_proc_address("glCopyTexSubImage2D") == (void *)glmt_glCopyTexSubImage2D) == copy);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    end();
}

/* What ezQuake was given inside entry points every game has stays ezQuake's: the base's answers
 * for everyone else, Quake Live first of all. */
static void shared_entry_points(const char *program, bool ezquake)
{
    static const uint8_t pixels[16];
    GLint value = -7;

    begin_as(ezquake ? "ezQuake's own inside shared entry points" : "shared entry points as they were", program);
    /* the GL_BLEND environment: taken for ezQuake, GL_MODULATE with a line in the log otherwise */
    glmt_glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_BLEND);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    glmt_glGetTexEnviv(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, &value); /* (called directly: the test's own look) */
    CHECK_EQ(value, ezquake ? GL_BLEND : GL_MODULATE);
    /* GL_BGRA in the packed byte type */
    glmt_glBindTexture(GL_TEXTURE_2D, 5);
    glmt_glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 2, 2, 0, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, pixels);
    CHECK_EQ(glmt_glGetError(), ezquake ? GL_NO_ERROR : GL_INVALID_ENUM);
    glmt_glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 2, 2, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    glmt_glTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 1, 1, GL_BGRA, GL_UNSIGNED_INT_8_8_8_8_REV, pixels);
    CHECK_EQ(glmt_glGetError(), ezquake ? GL_NO_ERROR : GL_INVALID_ENUM);
    /* GL_MAX_SAMPLES: 0 for ezQuake, a name glmt does not know otherwise (the value is left alone) */
    value = -7;
    glmt_glGetIntegerv(GL_MAX_SAMPLES, &value);
    CHECK_EQ(value, ezquake ? 0 : -7);
    CHECK_EQ(glmt_glGetError(), ezquake ? GL_NO_ERROR : GL_INVALID_ENUM);
    end();
}

static void quake_live_is_unchanged(const char *program)
{
    static const char extensions[] =
        "GL_ARB_multitexture GL_EXT_compiled_vertex_array GL_EXT_texture_env_add GL_ARB_texture_env_add "
        "GL_EXT_texture_filter_anisotropic GL_EXT_texture_edge_clamp GL_SGIS_texture_edge_clamp GL_EXT_bgra";

    begin_as("the default game", program);
    CHECK(!strcmp(glmt_extensions(), extensions));
    CHECK(!strcmp((const char *)glmt_glGetString(GL_EXTENSIONS), extensions));
    CHECK(!strcmp((const char *)glmt_glGetString(GL_VERSION), "1.3 glmt"));
    CHECK(!strcmp((const char *)glmt_glGetString(GL_VENDOR), "glmt"));
    CHECK(!strcmp((const char *)glmt_glGetString(GL_RENDERER), "glmt (OpenGL on Metal)"));
    for (size_t i = 0; i < sizeof(idtech4_only) / sizeof(idtech4_only[0]); i++)
        CHECK(glmt_get_proc_address(idtech4_only[i]) == NULL);
    CHECK(glmt_get_proc_address("glBindBufferARB") == NULL);
    /* ezQuake's extension is not Quake Live's */
    CHECK(strstr(glmt_extensions(), "non_power_of_two") == NULL);
    CHECK(glmt_get_proc_address("glLockArraysEXT") == (void *)glmt_glLockArraysEXT);
    /* a capability of another game's is none here */
    glmt_glEnable(GL_VERTEX_PROGRAM_ARB);
    CHECK(!glmt_glIsEnabled(GL_VERTEX_PROGRAM_ARB));
    GLint units = 0;
    glmt_glGetIntegerv(GL_MAX_TEXTURE_UNITS, &units);
    CHECK_EQ(units, 2);
    /* two units, as before: a third is an error, and so is the combine environment's own name */
    glmt_glGetError(); /* (the capability above was an error too, as it always was) */
    glmt_glActiveTextureARB(GL_TEXTURE0 + 2);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_ENUM);
    glmt_glClientActiveTextureARB(GL_TEXTURE0 + 2);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_ENUM);
    glmt_glTexEnvi(GL_TEXTURE_ENV, GL_COMBINE_RGB, GL_MODULATE);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_ENUM);
    glmt_glEnable(GL_TEXTURE_CUBE_MAP);
    CHECK(!glmt_glIsEnabled(GL_TEXTURE_CUBE_MAP));
    end();
}

void test_games(void)
{
    /* Quake Live by name, a program glmt does not know, a path, and no name at all */
    quake_live_is_unchanged("quakelive_steam.exe");
    quake_live_is_unchanged("quake3e.exe");
    quake_live_is_unchanged("C:\\Program Files (x86)\\Steam\\steamapps\\common\\Quake Live\\quakelive_steam.exe");
    quake_live_is_unchanged(NULL);
    /* a name that only contains Quake 4's is not Quake 4 */
    quake_live_is_unchanged("notquake4.exe");

    /* ezQuake, the native program: by its name in the bundle, by a path */
    static const char *const ezquake_names[] = {"ezQuake", "ezquake", "/x/ezQuake.app/Contents/MacOS/ezQuake"};
    for (size_t n = 0; n < sizeof(ezquake_names) / sizeof(ezquake_names[0]); n++)
    {
        begin_as("ezQuake by name", ezquake_names[n]);
        CHECK(!strcmp(glmt_game->name, "ezquake"));
        const char *extensions = (const char *)glmt_glGetString(GL_EXTENSIONS);
        CHECK(strstr(extensions, "GL_ARB_texture_non_power_of_two") != NULL);
        CHECK(strstr(extensions, "GL_ARB_multitexture") != NULL);
        CHECK(!strcmp((const char *)glmt_glGetString(GL_VERSION), "1.3 glmt"));
        /* nothing of id Tech 4's */
        CHECK(strstr(extensions, "GL_ARB_vertex_program") == NULL);
        for (size_t i = 0; i < sizeof(idtech4_only) / sizeof(idtech4_only[0]); i++)
            CHECK(glmt_get_proc_address(idtech4_only[i]) == NULL);
        end();
    }
    /* the Windows program is not the native one: it gets what Quake Live gets */
    quake_live_is_unchanged("ezquake.exe");

    /* The rows by number. A changed value here changes what a game is given, and for the two native
     * games the FEATURES their scripts build with (scripts/q1.zsh, scripts/q2.zsh). */
    row_is("quakelive_steam.exe", "idtech3", 0x0u, 2, false, false);
    row_is(NULL, "idtech3", 0x0u, 2, false, false);
    row_is("Quake4.exe", "idtech4", 0x9u, 8, false, true);
    row_is("ezQuake", "ezquake", 0x30u, 2, true, true);
    row_is("quake2.exe", "idtech2", 0x26u, 2, false, false);
    row_is("q2pro", "idtech2", 0x26u, 2, false, false);
    shared_entry_points("quakelive_steam.exe", false);
    shared_entry_points(NULL, false);
    shared_entry_points("q2pro", false);
    shared_entry_points("ezQuake", true);

    /* Quake 4, in the spellings a command line may have */
    static const char *const names[] = {"Quake4.exe", "quake4.exe", "C:\\Games\\Quake 4\\QUAKE4.EXE", "/x/Quake4.exe"};
    for (size_t n = 0; n < sizeof(names) / sizeof(names[0]); n++)
    {
        begin_as("id Tech 4 by name", names[n]);
        CHECK(!strcmp(glmt_game->name, "idtech4"));
        const char *extensions = (const char *)glmt_glGetString(GL_EXTENSIONS);
        CHECK(strstr(extensions, "GL_ARB_vertex_program") != NULL);
        CHECK(strstr(extensions, "GL_ARB_fragment_program") != NULL);
        /* everything Quake Live is offered is still there */
        CHECK(strstr(extensions, "GL_EXT_compiled_vertex_array") != NULL);
        for (size_t i = 0; i < sizeof(idtech4_only) / sizeof(idtech4_only[0]); i++)
            CHECK(glmt_get_proc_address(idtech4_only[i]) != NULL);
        glmt_glEnable(GL_VERTEX_PROGRAM_ARB);
        CHECK(glmt_glIsEnabled(GL_VERTEX_PROGRAM_ARB));
        CHECK(!glmt_glIsEnabled(GL_FRAGMENT_PROGRAM_ARB));
        glmt_glDisable(GL_VERTEX_PROGRAM_ARB);
        CHECK(!glmt_glIsEnabled(GL_VERTEX_PROGRAM_ARB));
        CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
        end();
    }
}
