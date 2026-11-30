/* glmt's front end: the OpenGL state of a context, and what its files share. */
#ifndef GLMT_INTERNAL_H
#define GLMT_INTERNAL_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#include "backend.h"
#include "gl.h"
#include "glmt.h"

/* Texture units a context keeps state for. How many of them a program may use is its game's
 * (glmt_game->tex_units); the fixed-function packet draws with the first GLMT_MAX_TEX_UNITS. */
#define GLMT_STATE_TEX_UNITS 8
#define GLMT_VERTEX_ATTRIBS 16
#define GLMT_MODELVIEW_STACK 32
#define GLMT_PROJECTION_STACK 4
#define GLMT_TEXTURE_STACK 4
#define GLMT_MAX_TEXTURE_SIZE 16384
#define GLMT_MAX_LEVELS 15 /* 16384 down to 1 */
#define GLMT_MAX_ANISOTROPY 16
#define GLMT_PACKET_BYTES (64 * 1024)
#define GLMT_ATTRIB_STACK 16
#define GLMT_STATS_FRAMES 1024
#define GLMT_GAP_STEP_NS 25
#define GLMT_GAP_STEPS 161 /* 0 to 4 microseconds in steps, and one for the rest */
#define GLMT_GAP_LONG_NS 2000
#define GLMT_IMMEDIATE_VERTICES 4096 /* between glBegin and glEnd; where it grows (draw.c), to start with */
#define GLMT_IMMEDIATE_MAX (1u << 20)

struct glmt_matrix_stack
{
    float (*m)[16]; /* the stack's storage */
    int depth;      /* index of the top */
    int max;
};

/* One client array (glVertexPointer and the like). */
struct glmt_array
{
    bool enabled;
    GLint size;
    GLenum type;
    GLsizei stride; /* as given: 0 means tightly packed */
    const void *pointer;
    /* glLockArraysEXT found the array enabled, and its pointer was not set since: its contents
     * do not change until the unlock, so one copy serves every draw of the lock. */
    bool compiled;
    uint32_t copy_serial; /* the copy is the current one if this equals the context's copy_serial */
    uint32_t copy_offset;
    /* id Tech 4: the buffer object bound to GL_ARRAY_BUFFER when the pointer was set, 0 for none.
     * With one, `pointer` is an offset into it. */
    GLuint buffer;
};

struct glmt_tex_level
{
    int width, height;
    uint8_t *rgba; /* waits here until the texture is first drawn with */
};

struct glmt_texture
{
    GLuint name;
    uint32_t flags; /* GLMT_TEX_NO_ALPHA, GLMT_TEX_NO_COLOR */
    GLenum min_filter, mag_filter, wrap_s, wrap_t;
    float anisotropy;
    uint32_t sampler; /* GLMT_SAMPLER_*, from the five above */

    /* What the application uploaded and the backend does not have yet. */
    struct glmt_tex_level pending[GLMT_MAX_LEVELS];
    bool dirty;

    /* The backend's texture. */
    uint32_t be_texture;
    int be_width, be_height, be_levels;
    bool target; /* made by glmt_texture_make_target: the frame can be copied into it on the GPU */
    /* Level 0 was given a size and no pixels (glTexImage2D with NULL, or with nothing but zeros),
     * and nothing was written into it since: what it holds is black or undefined, so it may become a target for copies of the
     * frame (id Tech 4 allocates the texture of a frame copy this way and then copies into it). */
    bool undefined;
    int undefined_width, undefined_height;

    /* A cube map (id Tech 4): the name was bound to GL_TEXTURE_CUBE_MAP. Its six faces wait here,
     * by face and level, as `pending` does for a 2D texture. */
    struct glmt_tex_level (*cube)[GLMT_MAX_LEVELS];
};

/* Textures by name. Contexts that share (wglShareLists) use one table. */
struct glmt_share
{
    int refs;
    struct glmt_texture **slots; /* open addressing, a power of two */
    uint32_t capacity, count;
    GLuint next_name;
    /* Buffer objects by name (idtech4.c) */
    struct glmt_buffer **buffers;
    uint32_t buffer_capacity;
    GLuint next_buffer;
    /* ARB programs by name (program.c). The game binds names it never generated. */
    struct glmt_program **programs;
    uint32_t program_capacity;
    GLuint next_program;
};

struct glmt_tex_unit
{
    bool enabled; /* GL_TEXTURE_2D */
    GLuint bound;
    struct glmt_texture *texture; /* the object bound, NULL for name 0 */
    struct glmt_texture *cube;    /* the object bound to GL_TEXTURE_CUBE_MAP (id Tech 4), or NULL */
    GLenum env_mode;
    float texcoord[2]; /* the current texture coordinate (glTexCoord, glMultiTexCoord) */
    struct glmt_array array;
    /* id Tech 4 (idtech4.c): kept until its draw path reads them. The fixed-function packet draws
     * GL_COMBINE as GL_MODULATE and none of the rest. */
    bool cube_map, texture_3d, texgen[4]; /* GL_TEXTURE_CUBE_MAP, GL_TEXTURE_3D, GL_TEXTURE_GEN_S to _Q */
    GLenum texgen_mode[4];     /* by S, T, R, Q: GL_TEXTURE_GEN_MODE, 0 for OpenGL's default (GL_EYE_LINEAR) */
    float texgen_plane[4][4];  /* by S, T, R, Q: GL_OBJECT_PLANE */
    struct glmt_combine
    {
        GLenum mode[2];       /* GL_COMBINE_RGB, GL_COMBINE_ALPHA */
        GLenum source[2][3];  /* by RGB and alpha, GL_SOURCE0 to 2 */
        GLenum operand[2][3];
        float scale[2];
    } combine;
    float env_color[4];
};

/* What glPushAttrib saves: the context's fields of that name, and per unit what GL_TEXTURE_BIT,
 * GL_ENABLE_BIT and GL_CURRENT_BIT cover. Which of it glPopAttrib puts back depends on mask. */
struct glmt_saved_attribs
{
    GLbitfield mask;
    bool alpha_test, blend, depth_test, stencil_test, cull_face, scissor_test, polygon_offset_fill, clip_plane0;
    GLenum alpha_func;
    float alpha_ref;
    GLenum blend_src, blend_dst;
    GLenum depth_func;
    bool depth_mask;
    double depth_near, depth_far;
    bool color_mask[4];
    GLenum cull_mode, front_face, polygon_mode;
    float polygon_offset_factor, polygon_offset_units;
    GLenum shade_model;
    GLenum stencil_func, stencil_sfail, stencil_zfail, stencil_zpass;
    GLint stencil_ref;
    GLuint stencil_value_mask, stencil_write_mask;
    float clip_plane_eye[4];
    GLint viewport[4], scissor[4];
    float clear_color[4];
    double clear_depth;
    GLint clear_stencil;
    GLenum draw_buffer, read_buffer;
    float line_width, point_size;
    GLenum matrix_mode;
    float color[4];
    int active_unit;
    bool unit_enabled[GLMT_STATE_TEX_UNITS];
    GLuint unit_bound[GLMT_STATE_TEX_UNITS];
    GLenum unit_env_mode[GLMT_STATE_TEX_UNITS];
    float unit_texcoord[GLMT_STATE_TEX_UNITS][2];
};

/* What glPushClientAttrib saves. */
struct glmt_saved_client
{
    GLbitfield mask;
    GLint unpack_alignment, unpack_row_length, unpack_skip_rows, unpack_skip_pixels;
    GLint pack_alignment, pack_row_length, pack_skip_rows, pack_skip_pixels;
    int client_unit;
    struct glmt_array vertex_array, color_array, texcoord_array[GLMT_STATE_TEX_UNITS];
};

struct glmt_stats
{
    uint64_t frames;
    uint64_t calls;    /* OpenGL calls since the last report */
    uint64_t draws;
    uint64_t vertices;
    uint64_t indices;
    uint64_t clears;
    uint64_t arena_bytes;
    uint64_t texture_uploads;
    uint64_t report_frames; /* frames since the last report */
    double report_time;
    /* Frame times since the last report, to tell an even frame rate from one with hitches, and how
     * long glmt's backend took at its worst: an average hides both. */
    double last_swap;
    float frame_ms[GLMT_STATS_FRAMES];
    uint32_t frame_count;
    double worst_submit_ms, worst_present_ms;
    /* (id Tech 4) For a line per slow frame: what glmt's backend took in the frame so far, where
     * the counters stood at its start, the median of the last report, lines since that report. */
    uint64_t frame_copies; /* glCopyTexImage2D and glCopyTexSubImage2D since the last report */
    double frame_submit_ms;
    uint64_t frame_calls_mark, frame_uploads_mark;
    float last_median;
    uint32_t slow_frames_said;
    /* GLMT_PROFILE (glmt_profile_call): where a frame's time goes, seen from the entry points.
     *   gl_ms       per frame, alongside frame_ms: from the frame's first OpenGL call to its swap
     *   gap         the time from one entry into glmt to the next, counted in steps of
     *               GLMT_GAP_STEP_NS; the last step takes everything longer
     *   gap_short_s, gap_long_s   the sum of the gaps under and over GLMT_GAP_LONG_NS */
    double first_call, last_call; /* of the frame being drawn; first_call 0: none yet */
    float gl_ms[GLMT_STATS_FRAMES];
    uint32_t gap[GLMT_GAP_STEPS];
    uint64_t gap_count;
    /* (id Tech 4's line) the gaps by what they are when calls arrive in batches: under 2
     * microseconds, the next call of a batch (glmt's own work for a call); 2 to 50, a crossing
     * with the game's code between two calls; 50 and over, the game computing (and at the swap
     * glmt's backend, whose time is summed beside it to be taken off). Seconds and counts. */
    double gap_class_s[4];
    uint64_t gap_class_count[4];
    double window_submit_ms, window_present_ms;
    /* Around the swap, on the profile's clock: from the frame's last OpenGL call to glmt's swap
     * beginning (the game, Wine's way into the swap), inside glmt's swap, and from its end to
     * the next frame's first call (Wine's way back, the game). Sums, and for the last the frames
     * in which it took over half a millisecond. */
    double swap_in, swap_out;
    double before_swap_s, in_swap_s, after_swap_s, after_swap_long_s, after_swap_worst_s;
    uint64_t after_swap_long;
    double gap_short_s, gap_long_s;
};

struct glmt_surface
{
    void *be_surface;
    int width, height;
    struct glmt_pixel_format format;
};

struct glmt_context
{
    struct glmt_backend *be;
    struct glmt_surface *surface;
    struct glmt_share *share;
    GLenum error;

    /* matrices */
    GLenum matrix_mode;
    float modelview_store[GLMT_MODELVIEW_STACK][16];
    float projection_store[GLMT_PROJECTION_STACK][16];
    float texture_store[GLMT_STATE_TEX_UNITS][GLMT_TEXTURE_STACK][16];
    struct glmt_matrix_stack modelview, projection, texture_matrix[GLMT_STATE_TEX_UNITS];
    /* GL_COLOR: kept so that code which resets every matrix finds it, applied to nothing */
    float color_store[2][16];
    struct glmt_matrix_stack color_matrix;

    /* fragment and raster state */
    bool alpha_test, blend, depth_test, stencil_test, cull_face, scissor_test, polygon_offset_fill,
        clip_plane0;
    GLenum alpha_func;
    float alpha_ref;
    GLenum blend_src, blend_dst;
    GLenum depth_func;
    bool depth_mask;
    double depth_near, depth_far;
    bool color_mask[4];
    GLenum cull_mode, front_face, polygon_mode;
    float polygon_offset_factor, polygon_offset_units;
    GLenum shade_model;
    GLenum stencil_func, stencil_sfail, stencil_zfail, stencil_zpass;
    GLint stencil_ref;
    GLuint stencil_value_mask, stencil_write_mask;
    /* GL_EXT_stencil_two_side (id Tech 4): the state of back-facing polygons, which glStencilFunc,
     * glStencilOp and glStencilMask write while the active stencil face is GL_BACK, and which
     * draws use while GL_STENCIL_TEST_TWO_SIDE_EXT is on. The fields above are the front's. */
    bool stencil_two_side;
    GLenum stencil_face;
    GLenum stencil_back_func, stencil_back_sfail, stencil_back_zfail, stencil_back_zpass;
    GLint stencil_back_ref;
    GLuint stencil_back_value_mask, stencil_back_write_mask;
    float clip_plane_eye[4];
    GLint viewport[4], scissor[4];
    bool viewport_set; /* the first make current sets viewport and scissor to the surface */
    float clear_color[4];
    double clear_depth;
    GLint clear_stencil;
    GLenum draw_buffer, read_buffer;
    float line_width, point_size;
    GLint unpack_alignment, unpack_row_length, unpack_skip_rows, unpack_skip_pixels;
    GLint pack_alignment, pack_row_length, pack_skip_rows, pack_skip_pixels;

    /* ARB programs (program.c), for the games that have them */
    bool vertex_program, fragment_program; /* GL_VERTEX_PROGRAM_ARB, GL_FRAGMENT_PROGRAM_ARB */
    /* glVertexAttribPointerARB: `compiled` unused, `normalized` in attrib_normalized */
    struct glmt_array attrib[GLMT_VERTEX_ATTRIBS];
    bool attrib_normalized[GLMT_VERTEX_ATTRIBS];
    GLuint bound_buffer[2]; /* GL_ARRAY_BUFFER, GL_ELEMENT_ARRAY_BUFFER */
    uint64_t program_draws; /* draws dropped because a program was on: the reason is logged once per kind */
    uint64_t program_draws_reported; /* of them, in the statistics lines so far */
    GLuint bound_program[2];               /* by GLMT_PROGRAM_VERTEX, GLMT_PROGRAM_FRAGMENT */
    float (*program_env[2])[4];            /* GLMT_PROGRAM_ENV vectors each, made at first use */
    GLint program_error_position;          /* of the last glProgramStringARB: -1 for none */
    char program_error[256];

    /* current vertex attributes, textures and arrays */
    float color[4];
    int active_unit, client_unit;
    struct glmt_tex_unit unit[GLMT_STATE_TEX_UNITS];
    struct glmt_array vertex_array, color_array;
    struct glmt_array normal_array; /* kept for id Tech 4's programs; the fixed-function path has no normals */
    bool locked; /* glLockArraysEXT */
    GLint lock_first;
    GLsizei lock_count;
    uint32_t copy_serial; /* changes at every lock, unlock and new arena: older copies are stale */
    uint32_t arena_epoch; /* changes at every new arena */

    /* glBegin to glEnd */
    bool in_begin;
    GLenum begin_mode;
    uint32_t imm_count, imm_capacity;
    float (*imm_position)[4];
    uint8_t (*imm_color)[4];
    float (*imm_texcoord[GLMT_MAX_TEX_UNITS])[2];

    /* what the draw before this one sent, to send it again only when it changed */
    bool uniforms_valid;
    struct glmt_uniforms uniforms;
    uint32_t uniforms_offset;

    /* packets not submitted yet */
    uint8_t *packets;
    uint32_t packet_bytes;

    /* glPushAttrib, glPushClientAttrib */
    struct glmt_saved_attribs *attrib_stack;
    struct glmt_saved_client *client_stack;
    int attrib_depth, client_depth;
    int swap_interval; /* the last one a swap came with, -1 before the first */
    uint64_t call_hash;    /* GLMT_CALL_HASH: of the frame being drawn */
    uint32_t hashed_calls;

    struct glmt_stats stats;
};

/* ---- game.c: what the program glmt is loaded into is offered ---- */
enum glmt_game
{
    GLMT_GAME_IDTECH3, /* Quake Live, and every program game.c does not know by name */
    GLMT_GAME_IDTECH4, /* Quake 4 */
    GLMT_GAME_EZQUAKE, /* Quake (QuakeWorld) as ezQuake's classic renderer, a native program */
    GLMT_GAME_IDTECH2, /* Quake II: the original quake2.exe and Q2PRO */
};
/* Entry points and state that only some games get (GL_GAME lines in gl_impl.inc). */
#define GLMT_FEATURE_ARB_PROGRAMS 0x1u /* GL_ARB_vertex_program, GL_ARB_fragment_program */
/* Texture name 0 is a texture object like any other: it takes images and draws with them (Quake
 * II's cinematics upload each frame to name 0). Without this, uploads to name 0 are ignored. */
#define GLMT_FEATURE_TEXTURE_ZERO 0x2u
/* The texture matrix is applied to texture coordinates (Q2PRO scrolls flowing surfaces with it).
 * Without this it is kept and applied to nothing. */
#define GLMT_FEATURE_TEXTURE_MATRIX 0x4u
/* What else id Tech 4 is offered: idtech4.c. (0x2 on quake/q4, where the two bits above did not
 * exist; the value is written nowhere else.) */
#define GLMT_FEATURE_IDTECH4 0x8u
/* What ezQuake's classic renderer calls that no other game is given: the fog calls (taken, not
 * drawn), glGetTexEnv, glGetTexLevelParameter, glGetTexImage, and its own glCopyTexSubImage2D. They
 * are OpenGL 1.1 names, so every other game keeps the stub it had for them (context.c). */
#define GLMT_FEATURE_EZQUAKE 0x10u
/* The same bit covers what ezQuake asks inside entry points every game has: the GL_BLEND texture
 * environment (its inverted lightmaps), GL_BGRA uploads in GL_UNSIGNED_INT_8_8_8_8_REV, and
 * GL_MAX_SAMPLES answered with 0. */
/* More than GLMT_IMMEDIATE_VERTICES vertices between glBegin and glEnd: the buffer grows (Quake II's
 * particles, one glBegin for all of them). Without this the rest is dropped, as it always was. */
#define GLMT_FEATURE_IMMEDIATE_GROWS 0x20u

/* Each game's features: the rows of game.c, and what a library for one game is built with
 * (make GAME=EZQUAKE FEATURES=0x30u; game.c refuses to compile if the two differ). */
#define GLMT_FEATURES_IDTECH3 0u
#define GLMT_FEATURES_IDTECH4 (GLMT_FEATURE_ARB_PROGRAMS | GLMT_FEATURE_IDTECH4)                                  /* 0x9 */
#define GLMT_FEATURES_EZQUAKE (GLMT_FEATURE_EZQUAKE | GLMT_FEATURE_IMMEDIATE_GROWS)                               /* 0x30 */
#define GLMT_FEATURES_IDTECH2 (GLMT_FEATURE_TEXTURE_ZERO | GLMT_FEATURE_TEXTURE_MATRIX | GLMT_FEATURE_IMMEDIATE_GROWS) /* 0x26 */

struct glmt_game_def
{
    const char *name;
    const char *version;    /* GL_VERSION */
    const char *extensions; /* GL_EXTENSIONS */
    uint32_t features;      /* GLMT_FEATURE_* */
    int tex_units;          /* GL_MAX_TEXTURE_UNITS: 2, or up to GLMT_STATE_TEX_UNITS */
};
/* The running program's game. Set by glmt_init (glmt_game_select); the default before. */
extern const struct glmt_game_def *glmt_game;
void glmt_game_select(void);
const char *glmt_program_file(void);
/* For tests: the program's name, in place of the process's. NULL takes it back. Before glmt_init. */
void glmt_set_program_name(const char *name);
/* A library for one game (make GAME=EZQUAKE FEATURES=0x30u): the game is fixed when glmt is compiled.
 * What the game has is then a constant, so the paths of every other game compile out, and the
 * program's name is not asked: the program that links this library is that game, whatever its
 * file is called. For a native program that carries its own libglmt (docs/games/q1.md). Without
 * GAME the library is the one for every program, by name, as Wine's driver loads it. */
#ifdef GLMT_FIXED_GAME
#ifndef GLMT_FIXED_FEATURES
#error "GLMT_FIXED_GAME needs GLMT_FIXED_FEATURES: the game's features in game.c"
#endif
#define glmt_has(feature) ((((uint32_t)(GLMT_FIXED_FEATURES)) & (feature)) != 0)
#else
static inline bool glmt_has(uint32_t feature) { return (glmt_game->features & feature) != 0; }
#endif

/* The context current on this thread. */
extern _Thread_local struct glmt_context *glmt_current;

/* GLMT_TRACE names frames: while one of them is drawn, every entry point logs its name. */
extern bool glmt_trace;
/* GLMT_PROFILE=1: every entry point reads the clock (context.c, glmt_profile_call), and the
 * statistics get a line that says where a frame's time goes. */
extern bool glmt_profile;
struct glmt_context;
void glmt_profile_call(struct glmt_context *c);

/* GLMT_CALL_HASH=1: the entry points that a batch may carry (patches/wine/0004 and 0005) add their
 * name, every argument and the data they read to a hash, and the log gets it at every swap. Two runs
 * of one fixed sequence of calls, one crossing per call and in batches, have to give the same
 * hashes: the batch then handed over the same calls, in order, with the same values. */
extern bool glmt_call_hash;
void glmt_shot_prefix(const char *prefix);
void glmt_trace_next_frame(struct glmt_context *c);
void glmt_hash_call(struct glmt_context *c, const char *name, const void *data, size_t bytes);
#define GLMT_HASH(...) \
    do \
    { \
        if (glmt_call_hash) \
        { \
            const double hashed_[] = {__VA_ARGS__}; \
            glmt_hash_call(c, __func__, hashed_, sizeof(hashed_)); \
        } \
    } while (0)
#define GLMT_HASH_DATA(pointer, bytes) \
    do \
    { \
        if (glmt_call_hash) glmt_hash_call(c, NULL, pointer, bytes); \
    } while (0)

/* Every OpenGL entry point starts with this. */
#define GLMT_CONTEXT(...) \
    struct glmt_context *c = glmt_current; \
    if (!c) return __VA_ARGS__; \
    c->stats.calls++; \
    if (glmt_profile) glmt_profile_call(c); \
    if (glmt_trace) glmt_log("glmt: > %s", __func__ + 5)
/* The arguments worth seeing in a traced frame, after GLMT_CONTEXT. */
#define GLMT_TRACE_ARGS(...) \
    do \
    { \
        if (glmt_trace) glmt_log("glmt:     " __VA_ARGS__); \
    } while (0)

/* context.c */
void glmt_log(const char *format, ...) __attribute__((format(printf, 1, 2)));
/* Logs once per call site. */
#define GLMT_LOG_ONCE(...) \
    do \
    { \
        static bool logged_; \
        if (!logged_) \
        { \
            logged_ = true; \
            glmt_log(__VA_ARGS__); \
        } \
    } while (0)
/* GLMT_DEBUG is set: errors, contexts, surfaces and textures are logged. */
extern bool glmt_debug;
/* Records an OpenGL error for glGetError. In debug mode the log names the entry point. */
void glmt_set_error_at(struct glmt_context *c, GLenum error, const char *function);
#define glmt_set_error(c, error) glmt_set_error_at(c, error, __func__)
/* A line of log in debug mode only. */
#define GLMT_DEBUG(...) \
    do \
    { \
        if (glmt_debug) glmt_log(__VA_ARGS__); \
    } while (0)
/* Room for a packet of size bytes (a multiple of 4), submitting first if the buffer is full. */
void *glmt_packet(struct glmt_context *c, uint16_t op, uint16_t size);
/* Submits the packets not submitted yet. */
void glmt_flush_packets(struct glmt_context *c);
/* Arena memory, after a flush and a fresh arena if the current one is full. NULL if the size can
 * not be had at all. */
void *glmt_arena(struct glmt_context *c, uint32_t size, uint32_t align, uint32_t *offset);
/* Use a backend other than the one GLMT_BACKEND names. For tests: before the first context. */
void glmt_set_backend(struct glmt_backend *be);
double glmt_now(void);

/* matrix.c */
void glmt_matrix_init(struct glmt_context *c);
void glmt_matrix_identity(float m[16]);
void glmt_matrix_multiply(float out[16], const float a[16], const float b[16]);
bool glmt_matrix_invert(float out[16], const float m[16]);
static inline const float *glmt_top(const struct glmt_matrix_stack *s) { return s->m[s->depth]; }

/* texture.c */
struct glmt_texture *glmt_texture_lookup(struct glmt_share *share, GLuint name);
struct glmt_share *glmt_share_create(void);
void glmt_share_release(struct glmt_share *share, struct glmt_backend *be);
void glmt_texture_init(struct glmt_context *c);
/* The texture object a unit draws with and uploads to, NULL for none: the one bound, or with
 * GLMT_FEATURE_TEXTURE_ZERO the object of name 0 while that is bound. */
struct glmt_texture *glmt_unit_texture(struct glmt_context *c, struct glmt_tex_unit *unit);
/* Brings the backend's texture up to date. False: the texture has nothing to draw with. */
bool glmt_texture_realize(struct glmt_context *c, struct glmt_texture *t);
/* The same for a cube map: all six faces of a level have to be there. */
bool glmt_texture_realize_cube(struct glmt_context *c, struct glmt_texture *t);

/* program.c */
#define GLMT_PROGRAM_VERTEX 0
#define GLMT_PROGRAM_FRAGMENT 1
#define GLMT_PROGRAM_ENV 256  /* program.env[n] per target */
#define GLMT_PROGRAM_LOCAL 64 /* program.local[n] per program */
struct glmt_arb_program;
struct glmt_program
{
    GLuint name;
    GLenum target; /* GL_VERTEX_PROGRAM_ARB or GL_FRAGMENT_PROGRAM_ARB: the first bind decides */
    /* What the last accepted glProgramStringARB made of the text (arbprog.h): the instructions, and
     * the Metal function they were translated to at that moment, never at a draw. NULL before. */
    struct glmt_arb_program *arb;
    char *msl;
    uint64_t hash;     /* of the text: the function's name, and what a cache on disk goes by */
    uint32_t serial;   /* counts the accepted strings */
    uint32_t be_program; /* the backend's compiled function, made when the string was accepted; 0: none */
    float local[GLMT_PROGRAM_LOCAL][4]; /* program.local[n] */
};
void glmt_program_init(struct glmt_context *c);
void glmt_program_destroy(struct glmt_context *c);
void glmt_programs_release(struct glmt_share *share, struct glmt_backend *be);
/* The program a name stands for, NULL for a name that was never bound. */
struct glmt_program *glmt_program_lookup(struct glmt_share *share, GLuint name);
/* The parameter buffer of a program for a draw with the context's state as it is now: one float4
 * for each slot of the program (glmt_arb_program.slot_count of them). Returns the number of slots
 * written, 0 for a program without an accepted string. */
uint32_t glmt_program_parameters(struct glmt_context *c, const struct glmt_program *p, float (*out)[4]);

/* idtech4.c */
/* A texture environment parameter of GL_ARB_texture_env_combine. False: not one. */
bool glmt_idtech4_tex_env(struct glmt_context *c, GLenum pname, const GLfloat *params);
/* A query only id Tech 4 makes. Returns the number of values, 0: not one. */
int glmt_idtech4_get(struct glmt_context *c, GLenum pname, double v[16]);
/* The flag of a capability only id Tech 4 has, or NULL. */
bool *glmt_idtech4_capability(struct glmt_context *c, GLenum cap);
/* Buffer objects, in the bring-up's form: memory of glmt's that the arrays are read from.
 *   arrays, on: every enabled array that was set with a buffer bound gets the address its offset
 *     stands for, for vertices up to `last`. False: a buffer is gone or too small, and the draw is
 *     to be left out. off: the offsets are put back.
 *   indices: the address of an index offset into the bound element buffer, NULL if it does not
 *     hold `bytes` from there; the pointer itself when no element buffer is bound. */
bool glmt_idtech4_arrays(struct glmt_context *c, bool on, uint32_t last);
const void *glmt_idtech4_indices(struct glmt_context *c, const void *indices, size_t bytes);
/* A draw under a vertex program (and a fragment program, or none): the game's own packet. The arrays
 * are addresses already (glmt_idtech4_arrays). False: it could not be drawn, and is to be counted
 * as left out. */
void glmt_idtech4_texgen_note(struct glmt_context *c);
bool glmt_texture_make_target(struct glmt_context *c, struct glmt_texture *t, int width, int height);
bool glmt_idtech4_draw_cube(struct glmt_context *c, GLenum mode, uint32_t first, uint32_t count, const void *indices,
                            GLenum index_type, uint32_t index_count);
bool glmt_idtech4_draw_program(struct glmt_context *c, GLenum mode, uint32_t first, uint32_t count, const void *indices,
                               GLenum index_type, uint32_t index_count);
void glmt_buffers_release(struct glmt_share *share);
/* id Tech 4's glCopyTexSubImage2D, after the entry point's GLMT_CONTEXT (texture.c) */
void glmt_idtech4_copy_tex_sub_image(struct glmt_context *c, GLenum target, GLint level, GLint xoffset, GLint yoffset, GLint x,
                                     GLint y, GLsizei width, GLsizei height);

/* draw.c */
/* What a draw packet carries of the fixed-function state (the fields of that name in backend.h).
 * pipeline: the blend bits and the color mask only. */
struct glmt_draw_keys
{
    uint32_t pipeline, depth, stencil, stencil_ref, raster;
    uint32_t stencil_back, stencil_back_ref;
    float depth_bias_factor, depth_bias_units;
    int32_t viewport[4];
    float depth_range[2];
    int32_t scissor[4];
};
void glmt_draw_state(struct glmt_context *c, struct glmt_draw_keys *k);
/* glDrawElements where the caller knows the lowest and highest index (glDrawRangeElementsEXT). */
void glmt_draw_range(struct glmt_context *c, GLenum mode, uint32_t first, uint32_t last, GLsizei count, GLenum type,
                     const void *indices);
void glmt_draw_init(struct glmt_context *c);
void glmt_draw_destroy(struct glmt_context *c);
/* Every copy made under a lock, and the last uniforms, are in an arena that is gone. */
void glmt_draw_invalidate(struct glmt_context *c);

#endif
