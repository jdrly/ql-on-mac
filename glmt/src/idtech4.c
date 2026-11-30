/* id Tech 4 (Quake 4): what the game is offered beyond the fixed-function core, so far.
 *
 * This is the bring-up stage (docs/games/q4.md): the game is to get through its start and its first
 * frames, so that a log shows what it really does. What is here takes the game's calls and keeps
 * what a draw path of its own will read; what is drawn is drawn by the fixed-function packet, which
 * knows two units and no combine environment. The game's tuned path replaces that, not this file's
 * state. */
#include <stdlib.h>
#include <string.h>

#include "api.h"
#include "arbprog.h"
#include "internal.h"

/* ---- queries, capabilities, the combine environment ---- */

int glmt_idtech4_get(struct glmt_context *c, GLenum pname, double v[16])
{
    switch (pname)
    {
    case GL_MAX_TEXTURE_COORDS_ARB:
    case GL_MAX_TEXTURE_IMAGE_UNITS_ARB: v[0] = GLMT_STATE_TEX_UNITS; return 1;
    /* (what glDrawRangeElements "prefers": no limit of glmt's) */
    case GL_MAX_ELEMENTS_VERTICES:
    case GL_MAX_ELEMENTS_INDICES: v[0] = 1 << 20; return 1;
    case GL_ARRAY_BUFFER_BINDING: v[0] = c->bound_buffer[0]; return 1;
    case GL_ELEMENT_ARRAY_BUFFER_BINDING: v[0] = c->bound_buffer[1]; return 1;
    case GL_NUM_COMPRESSED_TEXTURE_FORMATS: v[0] = 4; return 1;
    case GL_COMPRESSED_TEXTURE_FORMATS:
        for (int i = 0; i < 4; i++) v[i] = GL_COMPRESSED_RGB_S3TC_DXT1_EXT + i;
        return 4;
    default: return 0;
    }
}

bool *glmt_idtech4_capability(struct glmt_context *c, GLenum cap)
{
    struct glmt_tex_unit *unit = &c->unit[c->active_unit];

    if (cap == GL_TEXTURE_CUBE_MAP) return &unit->cube_map;
    if (cap == GL_TEXTURE_3D) return &unit->texture_3d;
    if (cap >= GL_TEXTURE_GEN_S && cap <= GL_TEXTURE_GEN_Q) return &unit->texgen[cap - GL_TEXTURE_GEN_S];
    return NULL;
}

/* ---- the frame so far, into a texture ----
 * The game copies what it has drawn into a texture (its "current render" image) and draws that
 * texture again through a program: double vision and the screen's distortions when the player is
 * hit, heat haze. It defines the texture once with glCopyTexImage2D, at the next power of two
 * above the window (so larger than the frame: what lies outside stays black), and refreshes the
 * window's part with glCopyTexSubImage2D whenever such an effect is on screen.
 *
 * With a backend that can (copy_frame, texture_create_target) the copy is made on the GPU and
 * nothing waits. Without, the frame is read back and uploaded again, which stalls the frame as
 * glReadPixels does: right, and slow while such an effect lasts. Either way the framebuffer's
 * bottom row is the texture's row at t = 0. */

/* The part of a w by h rectangle at (x, y) that lies in the frame; false if none of it does. */
static bool frame_rect(const struct glmt_context *c, GLint x, GLint y, GLsizei w, GLsizei h, int *got_w, int *got_h)
{
    if (!c->surface || x < 0 || y < 0 || x >= c->surface->width || y >= c->surface->height) return false;
    *got_w = w < c->surface->width - x ? w : c->surface->width - x;
    *got_h = h < c->surface->height - y ? h : c->surface->height - y;
    return *got_w > 0 && *got_h > 0;
}

/* That part, read back; NULL if there is none. */
static uint8_t *frame_part(struct glmt_context *c, GLint x, GLint y, GLsizei w, GLsizei h, int *got_w, int *got_h)
{
    uint8_t *rgba;

    if (!frame_rect(c, x, y, w, h, got_w, got_h) || !(rgba = malloc((size_t)*got_w * (size_t)*got_h * 4))) return NULL;
    glmt_flush_packets(c);
    c->be->read_pixels(c->be, c->surface->be_surface, x, y, *got_w, *got_h, rgba);
    /* (the game asks for a texture without alpha, GL_RGB8: what the frame has there is not it) */
    for (size_t i = 3; i < (size_t)*got_w * (size_t)*got_h * 4; i += 4) rgba[i] = 255;
    return rgba;
}

/* An upload of tightly packed RGBA rows, whatever the game's unpack state is. */
static void upload_rgba(struct glmt_context *c, bool whole, GLint level, GLint xoffset, GLint yoffset, int w, int h, const uint8_t *rgba)
{
    GLint alignment = c->unpack_alignment, row_length = c->unpack_row_length, skip_rows = c->unpack_skip_rows,
          skip_pixels = c->unpack_skip_pixels;

    c->unpack_alignment = 1;
    c->unpack_row_length = c->unpack_skip_rows = c->unpack_skip_pixels = 0;
    if (whole) glmt_glTexImage2D(GL_TEXTURE_2D, level, GL_RGBA8, w, h, 0, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
    else glmt_glTexSubImage2D(GL_TEXTURE_2D, level, xoffset, yoffset, w, h, GL_RGBA, GL_UNSIGNED_BYTE, rgba);
    c->unpack_alignment = alignment;
    c->unpack_row_length = row_length;
    c->unpack_skip_rows = skip_rows;
    c->unpack_skip_pixels = skip_pixels;
}

void glmt_glCopyTexImage2D(GLenum target, GLint level, GLenum internalformat, GLint x, GLint y, GLsizei width, GLsizei height,
                           GLint border)
{
    GLMT_CONTEXT();
    uint8_t *whole, *part;
    int w = 0, h = 0;

    GLMT_HASH((double)target, (double)level, (double)internalformat, (double)x, (double)y, (double)width, (double)height);
    GLMT_TRACE_ARGS("target 0x%04x, level %d, %dx%d from %d,%d", target, level, width, height, x, y);
    c->stats.frame_copies++;
    if (target != GL_TEXTURE_2D || border)
    {
        glmt_set_error(c, target != GL_TEXTURE_2D ? GL_INVALID_ENUM : GL_INVALID_VALUE);
        return;
    }
    if (width <= 0 || height <= 0) return;
    if (level == 0 && c->unit[c->active_unit].texture && glmt_texture_make_target(c, c->unit[c->active_unit].texture, width, height))
    {
        /* on the GPU: the texture cleared, the frame's part drawn into it */
        if (frame_rect(c, x, y, width, height, &w, &h))
        {
            glmt_flush_packets(c);
            c->be->copy_frame(c->be, c->surface->be_surface, c->unit[c->active_unit].texture->be_texture, 0, 0, x, y, w, h, true);
        }
        return;
    }
    if (!(whole = calloc((size_t)width * (size_t)height, 4)))
    {
        glmt_set_error(c, GL_OUT_OF_MEMORY);
        return;
    }
    for (size_t i = 3; i < (size_t)width * (size_t)height * 4; i += 4) whole[i] = 255;
    if ((part = frame_part(c, x, y, width, height, &w, &h)))
    {
        for (int row = 0; row < h; row++) memcpy(whole + (size_t)row * (size_t)width * 4, part + (size_t)row * (size_t)w * 4, (size_t)w * 4);
        free(part);
    }
    upload_rgba(c, true, level, 0, 0, width, height, whole);
    free(whole);
}

/* glCopyTexSubImage2D for id Tech 4. The entry point is in texture.c, where ezQuake's is: it has
 * counted the call and goes by the game. */
void glmt_idtech4_copy_tex_sub_image(struct glmt_context *c, GLenum target, GLint level, GLint xoffset, GLint yoffset, GLint x,
                                     GLint y, GLsizei width, GLsizei height)
{
    uint8_t *part;
    int w = 0, h = 0;

    GLMT_HASH((double)target, (double)level, (double)xoffset, (double)yoffset, (double)x, (double)y, (double)width, (double)height);
    GLMT_TRACE_ARGS("target 0x%04x, level %d, %dx%d from %d,%d to %d,%d", target, level, width, height, x, y, xoffset, yoffset);
    c->stats.frame_copies++;
    if (target != GL_TEXTURE_2D)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    if (width <= 0 || height <= 0) return;
    if (level == 0 && c->unit[c->active_unit].texture && c->unit[c->active_unit].texture->target)
    {
        const struct glmt_texture *t = c->unit[c->active_unit].texture;

        if (xoffset < 0 || yoffset < 0 || !frame_rect(c, x, y, width, height, &w, &h)) return;
        /* (and the part of it that the texture has room for) */
        if (w > t->be_width - xoffset) w = t->be_width - xoffset;
        if (h > t->be_height - yoffset) h = t->be_height - yoffset;
        if (w <= 0 || h <= 0) return;
        glmt_flush_packets(c);
        c->be->copy_frame(c->be, c->surface->be_surface, t->be_texture, xoffset, yoffset, x, y, w, h, false);
        return;
    }
    /* A texture that was given a size and no pixels (glTexImage2D with NULL or with a block of
     * zeros, which is how the engine allocates the texture of a frame copy whose size is no power
     * of two before it copies into it; the zoom's is one, found 2026-11-23 21:42): it becomes a
     * target of that size, cleared, and the copy is made on the GPU. Without this every such
     * copy was a read-back of the frame and an upload: 2.2 of them a frame while the zoom was
     * held, 18 to 20 ms a frame at 3840x2160 (measured 2026-11-23). */
    if (level == 0 && c->unit[c->active_unit].texture && c->unit[c->active_unit].texture->undefined && xoffset >= 0 &&
        yoffset >= 0)
    {
        struct glmt_texture *t = c->unit[c->active_unit].texture;
        int tw = t->undefined_width, th = t->undefined_height;

        if (glmt_texture_make_target(c, t, tw, th))
        {
            t->undefined = false;
            if (!frame_rect(c, x, y, width, height, &w, &h)) return;
            if (w > tw - xoffset) w = tw - xoffset;
            if (h > th - yoffset) h = th - yoffset;
            if (w <= 0 || h <= 0) return;
            glmt_flush_packets(c);
            c->be->copy_frame(c->be, c->surface->be_surface, t->be_texture, xoffset, yoffset, x, y, w, h, true);
            return;
        }
    }
    GLMT_LOG_ONCE("glmt: glCopyTexSubImage2D into a texture that has data: the frame is read back for it (slow)");
    if (!(part = frame_part(c, x, y, width, height, &w, &h))) return;
    if (c->unit[c->active_unit].texture) c->unit[c->active_unit].texture->undefined = false;
    upload_rgba(c, false, level, xoffset, yoffset, w, h, part);
    free(part);
}

/* ---- GL_EXT_stencil_two_side ----
 * The engine draws a shadow volume once with this, front and back faces counting in opposite
 * directions, where without it it draws every volume twice with the other faces culled (about
 * 680 volumes, 1,360 of 2,010 draws in a traced frame of a duel, 2026-11-23). */
void glmt_glActiveStencilFaceEXT(GLenum face)
{
    GLMT_CONTEXT();

    GLMT_HASH((double)face);
    GLMT_TRACE_ARGS("face 0x%04x", face);
    if (face != GL_FRONT && face != GL_BACK)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    c->stencil_face = face;
}

/* ---- generated texture coordinates: kept, not applied ----
 * The game sets the mode of every coordinate of every unit back at each frame's start, and its
 * surfaces in the maps looked at so far never turn generation on. What it sets is kept, so that a
 * draw which does have it on can say exactly what it would need (glmt_idtech4_texgen_note). */

static void tex_gen(struct glmt_context *c, GLenum coord, GLenum pname, const GLfloat *params)
{
    struct glmt_tex_unit *unit = &c->unit[c->active_unit];

    if (coord < GL_S || coord > GL_Q)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    if (pname == GL_TEXTURE_GEN_MODE) unit->texgen_mode[coord - GL_S] = (GLenum)params[0];
    else if (pname == GL_OBJECT_PLANE) memcpy(unit->texgen_plane[coord - GL_S], params, 4 * sizeof(float));
    else GLMT_LOG_ONCE("glmt: glTexGen(0x%04x, 0x%04x) is kept nowhere (an eye plane: no draw path reads it)", coord, pname);
}

void glmt_glTexGenf(GLenum coord, GLenum pname, GLfloat param)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)coord, (double)pname, (double)param);
    tex_gen(c, coord, pname, &param);
}

void glmt_glTexGeni(GLenum coord, GLenum pname, GLint param)
{
    GLMT_CONTEXT();
    GLfloat value = (GLfloat)param;

    GLMT_HASH((double)coord, (double)pname, (double)param);
    tex_gen(c, coord, pname, &value);
}

void glmt_glTexGenfv(GLenum coord, GLenum pname, const GLfloat *params)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)coord, (double)pname);
    GLMT_HASH_DATA(params, (pname == GL_TEXTURE_GEN_MODE ? 1 : 4) * sizeof(GLfloat));
    GLMT_TRACE_ARGS("unit %d, coordinate 0x%04x, 0x%04x: %g %g %g %g", c->active_unit, coord, pname, params[0],
                    pname == GL_TEXTURE_GEN_MODE ? 0.0 : params[1], pname == GL_TEXTURE_GEN_MODE ? 0.0 : params[2],
                    pname == GL_TEXTURE_GEN_MODE ? 0.0 : params[3]);
    tex_gen(c, coord, pname, params);
}

/* A fixed-function draw with generation on for a unit it textures: drawn with the coordinates the
 * arrays give, which is wrong, and said once per unit with what was asked for. */
void glmt_idtech4_texgen_note(struct glmt_context *c)
{
    for (int u = 0; u < GLMT_STATE_TEX_UNITS; u++)
    {
        const struct glmt_tex_unit *unit = &c->unit[u];
        static bool said[GLMT_STATE_TEX_UNITS];

        if (said[u] || (!unit->enabled && !unit->cube_map)) continue;
        if (!unit->texgen[0] && !unit->texgen[1] && !unit->texgen[2] && !unit->texgen[3]) continue;
        said[u] = true;
        glmt_log("glmt: a draw with generated texture coordinates on unit %d (%s%s%s%s, mode 0x%04x, %s) is drawn without them: "
                 "no path for that yet (said once per unit)",
                 u, unit->texgen[0] ? "S" : "", unit->texgen[1] ? "T" : "", unit->texgen[2] ? "R" : "", unit->texgen[3] ? "Q" : "",
                 unit->texgen_mode[0] ? unit->texgen_mode[0] : GL_EYE_LINEAR, unit->cube_map ? "a cube map" : "a 2D texture");
    }
}

bool glmt_idtech4_tex_env(struct glmt_context *c, GLenum pname, const GLfloat *params)
{
    struct glmt_tex_unit *unit = &c->unit[c->active_unit];
    struct glmt_combine *combine = &unit->combine;
    GLenum value = (GLenum)params[0];

    if (pname == GL_TEXTURE_ENV_MODE)
    {
        /* The fixed-function packet has no combine: it draws such a unit as GL_MODULATE, which is
         * what the game's combine setups come to where the constant color is white and the vertex
         * color is not inverted. */
        if (value != GL_COMBINE) return false;
        unit->env_mode = GL_COMBINE;
        return true;
    }
    if (pname == GL_COMBINE_RGB || pname == GL_COMBINE_ALPHA) combine->mode[pname - GL_COMBINE_RGB] = value;
    else if (pname >= GL_SOURCE0_RGB && pname < GL_SOURCE0_RGB + 3) combine->source[0][pname - GL_SOURCE0_RGB] = value;
    else if (pname >= GL_SOURCE0_ALPHA && pname < GL_SOURCE0_ALPHA + 3) combine->source[1][pname - GL_SOURCE0_ALPHA] = value;
    else if (pname >= GL_OPERAND0_RGB && pname < GL_OPERAND0_RGB + 3) combine->operand[0][pname - GL_OPERAND0_RGB] = value;
    else if (pname >= GL_OPERAND0_ALPHA && pname < GL_OPERAND0_ALPHA + 3) combine->operand[1][pname - GL_OPERAND0_ALPHA] = value;
    else if (pname == GL_RGB_SCALE) combine->scale[0] = params[0];
    else if (pname == GL_ALPHA_SCALE) combine->scale[1] = params[0];
    else return false;
    return true;
}

/* ---- draws ---- */

void glmt_glDrawRangeElementsEXT(GLenum mode, GLuint start, GLuint end, GLsizei count, GLenum type, const void *indices)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)mode, (double)start, (double)end, (double)count, (double)type, (double)(uintptr_t)indices);
    GLMT_TRACE_ARGS("mode %u, %d indices in %u to %u", mode, count, start, end);
    if (end < start)
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    /* The game names the vertices the indices stay in: nothing is scanned. */
    glmt_draw_range(c, mode, start, end, count, type, indices);
}

/* ---- generic vertex attributes: kept for the program path ---- */

void glmt_glVertexAttribPointerARB(GLuint index, GLint size, GLenum type, GLboolean normalized, GLsizei stride, const void *pointer)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)index, (double)size, (double)type, (double)normalized, (double)stride, (double)(uintptr_t)pointer);
    struct glmt_array *a;

    if (index >= GLMT_VERTEX_ATTRIBS || size < 1 || size > 4 || stride < 0)
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    a = &c->attrib[index];
    a->size = size;
    a->type = type;
    a->stride = stride;
    a->pointer = pointer;
    a->buffer = c->bound_buffer[0];
    c->attrib_normalized[index] = normalized != 0;
}

static void enable_attrib(GLuint index, bool on)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)index, (double)on);
    if (index >= GLMT_VERTEX_ATTRIBS)
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    c->attrib[index].enabled = on;
}

void glmt_glEnableVertexAttribArrayARB(GLuint index) { enable_attrib(index, true); }
void glmt_glDisableVertexAttribArrayARB(GLuint index) { enable_attrib(index, false); }

/* ---- S3TC textures ----
 * Decoded to RGBA here and handed on as an ordinary upload: the fixed-function path stores
 * everything as RGBA 8888. Metal on Apple silicon takes these blocks as they are (BC1, BC2, BC3), a
 * quarter to an eighth of the memory and no work at a map's load; the game's own texture path is to
 * hand them over untouched. */

static void color_565(uint16_t c, uint8_t out[3])
{
    unsigned r = (c >> 11) & 31, g = (c >> 5) & 63, b = c & 31;

    out[0] = (uint8_t)((r << 3) | (r >> 2));
    out[1] = (uint8_t)((g << 2) | (g >> 4));
    out[2] = (uint8_t)((b << 3) | (b >> 2));
}

/* The 4x4 colors of a DXT color block. four: DXT3 and DXT5 always have four colors; DXT1 has three
 * and transparent black when the first color is not the larger one. */
static void decode_colors(const uint8_t *block, bool four, uint8_t out[16][4])
{
    uint16_t c0 = (uint16_t)(block[0] | block[1] << 8), c1 = (uint16_t)(block[2] | block[3] << 8);
    uint32_t bits = (uint32_t)block[4] | (uint32_t)block[5] << 8 | (uint32_t)block[6] << 16 | (uint32_t)block[7] << 24;
    uint8_t palette[4][4];

    color_565(c0, palette[0]);
    color_565(c1, palette[1]);
    palette[0][3] = palette[1][3] = palette[2][3] = palette[3][3] = 255;
    for (int i = 0; i < 3; i++)
    {
        if (four || c0 > c1)
        {
            palette[2][i] = (uint8_t)((2 * palette[0][i] + palette[1][i] + 1) / 3);
            palette[3][i] = (uint8_t)((palette[0][i] + 2 * palette[1][i] + 1) / 3);
        }
        else
        {
            palette[2][i] = (uint8_t)((palette[0][i] + palette[1][i]) / 2);
            palette[3][i] = 0;
        }
    }
    if (!four && c0 <= c1) palette[3][3] = 0;
    for (int i = 0; i < 16; i++, bits >>= 2) memcpy(out[i], palette[bits & 3], 4);
}

/* The 16 alpha values of a DXT5 alpha block: two ends and six or four steps between them. */
static void decode_alpha(const uint8_t *block, uint8_t out[16])
{
    unsigned a0 = block[0], a1 = block[1];
    uint64_t bits = 0;
    uint8_t palette[8];

    for (int i = 0; i < 6; i++) bits |= (uint64_t)block[2 + i] << (8 * i);
    palette[0] = (uint8_t)a0;
    palette[1] = (uint8_t)a1;
    if (a0 > a1)
        for (unsigned i = 1; i < 7; i++) palette[i + 1] = (uint8_t)(((7 - i) * a0 + i * a1 + 3) / 7);
    else
    {
        for (unsigned i = 1; i < 5; i++) palette[i + 1] = (uint8_t)(((5 - i) * a0 + i * a1 + 2) / 5);
        palette[6] = 0;
        palette[7] = 255;
    }
    for (int i = 0; i < 16; i++, bits >>= 3) out[i] = palette[bits & 7];
}

void glmt_glCompressedTexImage2DARB(GLenum target, GLint level, GLenum internalformat, GLsizei width, GLsizei height,
                                    GLint border, GLsizei imageSize, const void *data)
{
    GLMT_CONTEXT();
    bool dxt1 = internalformat == GL_COMPRESSED_RGB_S3TC_DXT1_EXT || internalformat == GL_COMPRESSED_RGBA_S3TC_DXT1_EXT;
    size_t block_bytes = dxt1 ? 8 : 16, blocks_x, blocks_y;
    const uint8_t *in = data;
    uint8_t *rgba;
    GLint row_length, skip_rows, skip_pixels;

    GLMT_TRACE_ARGS("target 0x%04x, level %d, format 0x%04x, %dx%d, %d bytes", target, level, internalformat, width, height, imageSize);
    if (internalformat < GL_COMPRESSED_RGB_S3TC_DXT1_EXT || internalformat > GL_COMPRESSED_RGBA_S3TC_DXT5_EXT)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    if (width < 0 || height < 0 || border || width > GLMT_MAX_TEXTURE_SIZE || height > GLMT_MAX_TEXTURE_SIZE)
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    blocks_x = ((size_t)width + 3) / 4;
    blocks_y = ((size_t)height + 3) / 4;
    if (imageSize < 0 || (size_t)imageSize != blocks_x * blocks_y * block_bytes || (!data && imageSize))
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    if (!width || !height) return;
    if (!(rgba = malloc((size_t)width * height * 4)))
    {
        glmt_set_error(c, GL_OUT_OF_MEMORY);
        return;
    }
    for (size_t by = 0; by < blocks_y; by++)
        for (size_t bx = 0; bx < blocks_x; bx++, in += block_bytes)
        {
            uint8_t colors[16][4], alpha[16];

            decode_colors(dxt1 ? in : in + 8, !dxt1, colors);
            if (internalformat == GL_COMPRESSED_RGBA_S3TC_DXT3_EXT)
                /* four bits of alpha a texel, in rows */
                for (int i = 0; i < 16; i++) alpha[i] = (uint8_t)(((in[i / 2] >> (4 * (i & 1))) & 15) * 17);
            else if (internalformat == GL_COMPRESSED_RGBA_S3TC_DXT5_EXT) decode_alpha(in, alpha);
            for (size_t y = 0; y < 4 && by * 4 + y < (size_t)height; y++)
                for (size_t x = 0; x < 4 && bx * 4 + x < (size_t)width; x++)
                {
                    uint8_t *out = rgba + ((by * 4 + y) * (size_t)width + bx * 4 + x) * 4;

                    memcpy(out, colors[y * 4 + x], 4);
                    if (!dxt1) out[3] = alpha[y * 4 + x];
                    else if (internalformat == GL_COMPRESSED_RGB_S3TC_DXT1_EXT) out[3] = 255;
                }
        }

    /* The decoded rows are packed: the application's unpack state is for its own pixels. */
    row_length = c->unpack_row_length;
    skip_rows = c->unpack_skip_rows;
    skip_pixels = c->unpack_skip_pixels;
    c->unpack_row_length = c->unpack_skip_rows = c->unpack_skip_pixels = 0;
    glmt_glTexImage2D(target, level, internalformat == GL_COMPRESSED_RGB_S3TC_DXT1_EXT ? GL_RGB8 : GL_RGBA8, width, height, 0,
                      GL_RGBA, GL_UNSIGNED_BYTE, rgba);
    c->unpack_row_length = row_length;
    c->unpack_skip_rows = skip_rows;
    c->unpack_skip_pixels = skip_pixels;
    /* (glmt_glTexImage2D counted itself as a call) */
    c->stats.calls--;
    free(rgba);
}

/* ---- buffer objects ----
 * In the bring-up's form: a buffer is memory of glmt's, and an array set with a buffer bound is
 * read from there at a draw and copied as a client array is. The game's own path is to keep them
 * as Metal buffers and draw from them without a copy.
 *
 * Mapping for a 32-bit program: Wine's opengl32 takes the address glmt returns and, as it lies
 * above 4 GB, gives the program a copy below and copies back at the unmap (wow64_map_buffer). So
 * the address has to stay good until the unmap, and glGetBufferParameteriv has to answer. */

#define MAX_BUFFER_NAME (1u << 20)

struct glmt_buffer
{
    GLuint name;
    size_t size;
    uint8_t *data;
    GLenum usage;
    bool mapped;
};

static struct glmt_buffer *buffer_lookup(struct glmt_share *share, GLuint name)
{
    return name && name < share->buffer_capacity ? share->buffers[name] : NULL;
}

static struct glmt_buffer *buffer_create(struct glmt_share *share, GLuint name)
{
    struct glmt_buffer *b;

    if (name >= MAX_BUFFER_NAME) return NULL;
    if (name >= share->buffer_capacity)
    {
        uint32_t capacity = share->buffer_capacity ? share->buffer_capacity : 1024;
        struct glmt_buffer **buffers;

        while (capacity <= name) capacity *= 2;
        if (!(buffers = realloc(share->buffers, capacity * sizeof(*buffers)))) return NULL;
        memset(buffers + share->buffer_capacity, 0, (capacity - share->buffer_capacity) * sizeof(*buffers));
        share->buffers = buffers;
        share->buffer_capacity = capacity;
    }
    if (!(b = calloc(1, sizeof(*b)))) return NULL;
    b->name = name;
    b->usage = GL_STATIC_DRAW;
    share->buffers[name] = b;
    return b;
}

void glmt_buffers_release(struct glmt_share *share)
{
    for (uint32_t i = 0; i < share->buffer_capacity; i++)
        if (share->buffers[i])
        {
            free(share->buffers[i]->data);
            free(share->buffers[i]);
        }
    free(share->buffers);
}

static int buffer_target(GLenum target) { return target == GL_ARRAY_BUFFER ? 0 : target == GL_ELEMENT_ARRAY_BUFFER ? 1 : -1; }

/* The buffer bound to target, with the error OpenGL has for none. */
static struct glmt_buffer *bound_buffer(struct glmt_context *c, GLenum target, const char *function)
{
    int t = buffer_target(target);
    struct glmt_buffer *b;

    if (t < 0)
    {
        glmt_set_error_at(c, GL_INVALID_ENUM, function);
        return NULL;
    }
    if (!(b = buffer_lookup(c->share, c->bound_buffer[t]))) glmt_set_error_at(c, GL_INVALID_OPERATION, function);
    return b;
}

void glmt_glBindBufferARB(GLenum target, GLuint buffer)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)target, (double)buffer);
    int t = buffer_target(target);

    GLMT_TRACE_ARGS("target 0x%04x, buffer %u", target, buffer);
    if (t < 0)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    if (buffer && !buffer_lookup(c->share, buffer) && !buffer_create(c->share, buffer))
    {
        glmt_set_error(c, GL_OUT_OF_MEMORY);
        return;
    }
    c->bound_buffer[t] = buffer;
}

void glmt_glGenBuffersARB(GLsizei n, GLuint *buffers)
{
    GLMT_CONTEXT();
    struct glmt_share *share = c->share;

    for (GLsizei i = 0; i < n; i++)
    {
        if (!share->next_buffer) share->next_buffer = 1;
        while (buffer_lookup(share, share->next_buffer)) share->next_buffer++;
        /* a generated name is taken at once, so that the next call does not hand it out again */
        buffers[i] = buffer_create(share, share->next_buffer) ? share->next_buffer : 0;
        share->next_buffer++;
    }
}

void glmt_glDeleteBuffersARB(GLsizei n, const GLuint *buffers)
{
    GLMT_CONTEXT();
    for (GLsizei i = 0; i < n; i++)
    {
        struct glmt_buffer *b = buffer_lookup(c->share, buffers[i]);

        if (!b) continue;
        for (int t = 0; t < 2; t++)
            if (c->bound_buffer[t] == b->name) c->bound_buffer[t] = 0;
        c->share->buffers[b->name] = NULL;
        free(b->data);
        free(b);
    }
}

GLboolean glmt_glIsBufferARB(GLuint buffer)
{
    GLMT_CONTEXT(GL_FALSE);
    return buffer_lookup(c->share, buffer) != NULL;
}

void glmt_glBufferDataARB(GLenum target, GLsizeiptr size, const void *data, GLenum usage)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)target, (double)size, (double)(uintptr_t)data, (double)usage);
    if (data && size > 0) GLMT_HASH_DATA(data, (size_t)size);
    struct glmt_buffer *b = bound_buffer(c, target, __func__);
    uint8_t *memory = NULL;

    GLMT_TRACE_ARGS("target 0x%04x, %lld bytes, %s", target, (long long)size, data ? "with data" : "no data");
    if (!b) return;
    if (size < 0)
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    /* (without data the contents are undefined: zero) */
    if (size && !(memory = calloc(1, (size_t)size)))
    {
        glmt_set_error(c, GL_OUT_OF_MEMORY);
        return;
    }
    if (size && data) memcpy(memory, data, (size_t)size);
    free(b->data);
    b->data = memory;
    b->size = (size_t)size;
    b->usage = usage;
    b->mapped = false;
}

static bool in_buffer(const struct glmt_buffer *b, GLintptr offset, GLsizeiptr size)
{
    return offset >= 0 && size >= 0 && (size_t)offset <= b->size && (size_t)size <= b->size - (size_t)offset;
}

void glmt_glBufferSubDataARB(GLenum target, GLintptr offset, GLsizeiptr size, const void *data)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)target, (double)offset, (double)size, (double)(uintptr_t)data);
    if (data && size > 0) GLMT_HASH_DATA(data, (size_t)size);
    struct glmt_buffer *b = bound_buffer(c, target, __func__);

    if (!b) return;
    if (!in_buffer(b, offset, size))
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    if (size) memcpy(b->data + offset, data, (size_t)size);
}

void glmt_glGetBufferSubDataARB(GLenum target, GLintptr offset, GLsizeiptr size, void *data)
{
    GLMT_CONTEXT();
    struct glmt_buffer *b = bound_buffer(c, target, __func__);

    if (!b) return;
    if (!in_buffer(b, offset, size))
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    if (size) memcpy(data, b->data + offset, (size_t)size);
}

void *glmt_glMapBufferARB(GLenum target, GLenum access)
{
    GLMT_CONTEXT(NULL);
    struct glmt_buffer *b = bound_buffer(c, target, __func__);

    (void)access;
    if (!b) return NULL;
    if (b->mapped || !b->data)
    {
        glmt_set_error(c, GL_INVALID_OPERATION);
        return NULL;
    }
    b->mapped = true;
    return b->data;
}

GLboolean glmt_glUnmapBufferARB(GLenum target)
{
    GLMT_CONTEXT(GL_FALSE);
    struct glmt_buffer *b = bound_buffer(c, target, __func__);

    if (!b) return GL_FALSE;
    if (!b->mapped)
    {
        glmt_set_error(c, GL_INVALID_OPERATION);
        return GL_FALSE;
    }
    b->mapped = false;
    return 1;
}

void glmt_glGetBufferParameterivARB(GLenum target, GLenum pname, GLint *params)
{
    GLMT_CONTEXT();
    struct glmt_buffer *b = bound_buffer(c, target, __func__);

    if (!b) return;
    switch (pname)
    {
    case GL_BUFFER_SIZE: *params = (GLint)b->size; break;
    case GL_BUFFER_USAGE: *params = (GLint)b->usage; break;
    case GL_BUFFER_ACCESS: *params = GL_READ_WRITE; break;
    case GL_BUFFER_MAPPED: *params = b->mapped; break;
    default: glmt_set_error(c, GL_INVALID_ENUM); break;
    }
}

void glmt_glGetBufferParameteriv(GLenum target, GLenum pname, GLint *params)
{
    glmt_glGetBufferParameterivARB(target, pname, params);
}

void glmt_glGetBufferPointervARB(GLenum target, GLenum pname, void **params)
{
    GLMT_CONTEXT();
    struct glmt_buffer *b = bound_buffer(c, target, __func__);

    if (!b) return;
    if (pname != GL_BUFFER_MAP_POINTER)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    *params = b->mapped ? b->data : NULL;
}

/* One array for a draw: its offset to an address, or back. */
static bool array_in_buffer(struct glmt_context *c, struct glmt_array *a, bool on, uint32_t last, size_t element)
{
    struct glmt_buffer *b;
    size_t offset, stride;

    if (!a->buffer || !a->enabled) return true;
    if (!(b = buffer_lookup(c->share, a->buffer))) return !on;
    if (!on)
    {
        /* (only an address inside the buffer is one this put there) */
        if ((const uint8_t *)a->pointer >= b->data && (const uint8_t *)a->pointer <= b->data + b->size)
            a->pointer = (const void *)(uintptr_t)((const uint8_t *)a->pointer - b->data);
        return true;
    }
    offset = (size_t)(uintptr_t)a->pointer;
    stride = a->stride ? (size_t)a->stride : element;
    if (!b->data || offset > b->size || (size_t)last * stride + element > b->size - offset)
    {
        GLMT_LOG_ONCE("glmt: a draw reads past the end of buffer %u (%zu bytes): left out", b->name, b->size);
        return false;
    }
    a->pointer = b->data + offset;
    return true;
}

static size_t element_bytes(const struct glmt_array *a)
{
    size_t component = a->type == GL_UNSIGNED_BYTE || a->type == GL_BYTE ? 1 : a->type == GL_SHORT || a->type == GL_UNSIGNED_SHORT ? 2 : 4;
    return component * (size_t)(a->size ? a->size : 4);
}

bool glmt_idtech4_arrays(struct glmt_context *c, bool on, uint32_t last)
{
    bool ok = true;

    /* (on: stop at the first that fails; off: all of them, each putting back only what is its) */
    ok = array_in_buffer(c, &c->vertex_array, on, last, element_bytes(&c->vertex_array)) && ok;
    if (ok || !on) ok = array_in_buffer(c, &c->color_array, on, last, element_bytes(&c->color_array)) && ok;
    if (ok || !on) ok = array_in_buffer(c, &c->normal_array, on, last, element_bytes(&c->normal_array)) && ok;
    for (int i = 0; i < GLMT_VERTEX_ATTRIBS && (ok || !on); i++)
        ok = array_in_buffer(c, &c->attrib[i], on, last, element_bytes(&c->attrib[i])) && ok;
    for (int u = 0; u < GLMT_STATE_TEX_UNITS && (ok || !on); u++)
        ok = array_in_buffer(c, &c->unit[u].array, on, last, element_bytes(&c->unit[u].array)) && ok;
    return ok;
}

const void *glmt_idtech4_indices(struct glmt_context *c, const void *indices, size_t bytes)
{
    struct glmt_buffer *b;
    size_t offset = (size_t)(uintptr_t)indices;

    if (!c->bound_buffer[1]) return indices;
    if (!(b = buffer_lookup(c->share, c->bound_buffer[1])) || !b->data || offset > b->size || bytes > b->size - offset) return NULL;
    return b->data + offset;
}

/* ---- the draw under a program ----
 * One packet a draw, with everything the two functions read:
 *   - each attribute the vertex program names, from the array the game set for it: the generic one
 *     of that number if it is enabled, else the conventional one the number stands for (position,
 *     normal, color, texture coordinate), else the current value as one value for every vertex;
 *   - the textures of the units the fragment program samples, as the targets it samples them as;
 *   - both programs' parameters, worked out from the state of this moment.
 * In this first form the range of every array is copied into the arena for each draw, as the
 * fixed-function path does. The game draws a surface once per light with the same arrays, so the
 * form to come keeps a buffer object as a Metal buffer and copies nothing. */

static const struct glmt_array *attrib_source(struct glmt_context *c, unsigned index)
{
    const struct glmt_array *a = &c->attrib[index];

    if (a->enabled) return a;
    if (index == ARB_ATTRIB_POSITION) a = &c->vertex_array;
    else if (index == ARB_ATTRIB_NORMAL) a = &c->normal_array;
    else if (index == ARB_ATTRIB_COLOR0) a = &c->color_array;
    else if (index >= ARB_ATTRIB_TEXCOORD0) a = &c->unit[index - ARB_ATTRIB_TEXCOORD0].array;
    else return NULL;
    return a->enabled ? a : NULL;
}

/* The format of an array's elements for the vertex function, GLMT_ATTRIB_NONE for one glmt can not
 * hand over yet. */
static uint8_t attrib_format(const struct glmt_context *c, const struct glmt_array *a, unsigned index)
{
    if (a->type == GL_FLOAT && a->size >= 1 && a->size <= 4) return (uint8_t)(GLMT_ATTRIB_FLOAT1 + a->size - 1);
    if (a->type == GL_UNSIGNED_BYTE && a->size == 4)
        /* a color is 0 to 1 by definition; a generic attribute says which it is */
        return a == &c->attrib[index] && !c->attrib_normalized[index] ? GLMT_ATTRIB_UBYTE4 : GLMT_ATTRIB_UBYTE4_NORM;
    return GLMT_ATTRIB_NONE;
}

/* The current value of an attribute that has no array. */
static void attrib_constant(const struct glmt_context *c, unsigned index, float v[4])
{
    v[0] = v[1] = v[2] = 0.0f;
    v[3] = 1.0f;
    if (index == ARB_ATTRIB_COLOR0) memcpy(v, c->color, 4 * sizeof(float));
    else if (index >= ARB_ATTRIB_TEXCOORD0)
    {
        v[0] = c->unit[index - ARB_ATTRIB_TEXCOORD0].texcoord[0];
        v[1] = c->unit[index - ARB_ATTRIB_TEXCOORD0].texcoord[1];
    }
}

bool glmt_idtech4_draw_program(struct glmt_context *c, GLenum mode, uint32_t first, uint32_t count, const void *indices,
                               GLenum index_type, uint32_t index_count)
{
    struct glmt_program *vp = c->vertex_program ? glmt_program_lookup(c->share, c->bound_program[GLMT_PROGRAM_VERTEX]) : NULL;
    struct glmt_program *fp = c->fragment_program ? glmt_program_lookup(c->share, c->bound_program[GLMT_PROGRAM_FRAGMENT]) : NULL;
    uint32_t texture[GLMT_PROGRAM_TEXTURES] = {0}, sampler[GLMT_PROGRAM_TEXTURES] = {0};
    uint8_t target[GLMT_PROGRAM_TEXTURES] = {0};

    /* A fragment program over fixed-function vertices is a combination the game does not make, and
     * one without a path here. */
    if (!c->be->program_create) return false; /* (a backend without programs: the count in the statistics says it) */
    if (!c->vertex_program)
    {
        GLMT_LOG_ONCE("glmt: a draw under fragment program %u without a vertex program is left out (no path for that)",
                      c->bound_program[GLMT_PROGRAM_FRAGMENT]);
        return false;
    }
    if (!vp || !vp->be_program)
    {
        GLMT_LOG_ONCE("glmt: a draw under vertex program %u, which %s: left out (said once, for the first such program)",
                      c->bound_program[GLMT_PROGRAM_VERTEX], vp ? "the backend did not take" : "was never loaded");
        return false;
    }
    if (c->fragment_program && (!fp || !fp->be_program))
    {
        GLMT_LOG_ONCE("glmt: a draw under fragment program %u, which %s: left out (said once, for the first such program)",
                      c->bound_program[GLMT_PROGRAM_FRAGMENT], fp ? "the backend did not take" : "was never loaded");
        return false;
    }
    if (mode != GL_TRIANGLES || !indices || !count)
    {
        GLMT_LOG_ONCE("glmt: a draw under a program with mode 0x%04x%s is left out", mode, indices ? "" : " and no indices");
        return false;
    }
    /* every array the vertex program reads has to be one glmt can hand over */
    for (unsigned i = 0; i < GLMT_PROGRAM_ATTRIBS; i++)
    {
        const struct glmt_array *a;

        if (!(vp->arb->inputs & (1u << i)) || !(a = attrib_source(c, i))) continue;
        if (!a->pointer || attrib_format(c, a, i) == GLMT_ATTRIB_NONE)
        {
            GLMT_LOG_ONCE("glmt: attribute %u of a draw under a program has type 0x%04x and %d components: left out", i, a->type, a->size);
            return false;
        }
    }
    /* the textures first: making one sends the packets so far */
    if (fp)
        for (unsigned u = 0; u < GLMT_PROGRAM_TEXTURES; u++)
        {
            struct glmt_texture *t;

            if (!(fp->arb->tex_units & (1u << u))) continue;
            if (fp->arb->tex_target[u] == ARB_TEX_CUBE)
            {
                target[u] = GLMT_TARGET_CUBE;
                if ((t = c->unit[u].cube) && glmt_texture_realize_cube(c, t)) texture[u] = t->be_texture, sampler[u] = t->sampler;
            }
            else if ((t = c->unit[u].texture) && glmt_texture_realize(c, t)) texture[u] = t->be_texture, sampler[u] = t->sampler;
        }

    /* If the arena fills up halfway, what was put into it so far is in the old one: once more, in the
     * new one. */
    for (int attempt = 0; attempt < 2; attempt++)
    {
        uint32_t epoch = c->arena_epoch;
        struct glmt_attrib attrib[GLMT_PROGRAM_ATTRIBS];
        uint32_t vertex_params = GLMT_NO_OFFSET, fragment_params = GLMT_NO_OFFSET, index_offset = 0, *out;
        struct glmt_cmd_draw_program *d;
        struct glmt_draw_keys k;
        bool ok = true;
        void *memory;

        memset(attrib, 0, sizeof(attrib));
        for (unsigned i = 0; ok && i < GLMT_PROGRAM_ATTRIBS; i++)
        {
            const struct glmt_array *a;

            if (!(vp->arb->inputs & (1u << i))) continue;
            if ((a = attrib_source(c, i)))
            {
                size_t element = (a->type == GL_FLOAT ? 4u : 1u) * (size_t)a->size;
                size_t stride = a->stride ? (size_t)a->stride : element;
                const uint8_t *in = (const uint8_t *)a->pointer + first * stride;
                uint8_t *copy;

                if (!(copy = glmt_arena(c, (uint32_t)(element * count), 16, &attrib[i].offset))) ok = false;
                else if (stride == element) memcpy(copy, in, element * count);
                else
                    for (uint32_t v = 0; v < count; v++) memcpy(copy + v * element, in + v * stride, element);
                attrib[i].stride = (uint16_t)element;
                attrib[i].format = attrib_format(c, a, i);
                c->stats.arena_bytes += element * count;
            }
            else if ((memory = glmt_arena(c, 16, 16, &attrib[i].offset)))
            {
                attrib_constant(c, i, memory);
                attrib[i].format = GLMT_ATTRIB_FLOAT4;
            }
            else ok = false;
        }
        if (ok && vp->arb->slot_count)
        {
            if ((memory = glmt_arena(c, vp->arb->slot_count * 16, 16, &vertex_params))) glmt_program_parameters(c, vp, memory);
            else ok = false;
        }
        if (ok && fp && fp->arb->slot_count)
        {
            if ((memory = glmt_arena(c, fp->arb->slot_count * 16, 16, &fragment_params))) glmt_program_parameters(c, fp, memory);
            else ok = false;
        }
        if (ok && (out = glmt_arena(c, index_count * 4, 16, &index_offset)))
            for (uint32_t i = 0; i < index_count; i++)
                out[i] = index_type == GL_UNSIGNED_INT ? ((const uint32_t *)indices)[i]
                         : index_type == GL_UNSIGNED_SHORT ? ((const uint16_t *)indices)[i]
                                                           : ((const uint8_t *)indices)[i];
        else ok = false;
        if (ok && c->arena_epoch != epoch) continue;
        if (!ok)
        {
            GLMT_LOG_ONCE("glmt: a draw under a program of %u vertices fills more than one frame arena and is left out", count);
            return false;
        }

        if (!(d = glmt_packet(c, GLMT_CMD_DRAW_PROGRAM, sizeof(*d)))) return true; /* (no surface: nothing to draw to) */
        glmt_draw_state(c, &k);
        d->vertex_program = vp->be_program;
        d->fragment_program = fp ? fp->be_program : 0;
        d->pipeline = k.pipeline;
        d->depth = k.depth;
        d->stencil = k.stencil;
        d->stencil_ref = k.stencil_ref;
        d->stencil_back = k.stencil_back;
        d->stencil_back_ref = k.stencil_back_ref;
        d->raster = k.raster;
        d->depth_bias_factor = k.depth_bias_factor;
        d->depth_bias_units = k.depth_bias_units;
        memcpy(d->viewport, k.viewport, sizeof(d->viewport));
        memcpy(d->depth_range, k.depth_range, sizeof(d->depth_range));
        memcpy(d->scissor, k.scissor, sizeof(d->scissor));
        memcpy(d->attrib, attrib, sizeof(d->attrib));
        memcpy(d->texture, texture, sizeof(d->texture));
        memcpy(d->sampler, sampler, sizeof(d->sampler));
        memcpy(d->target, target, sizeof(d->target));
        d->vertex_params = vertex_params;
        d->fragment_params = fragment_params;
        d->primitive = GLMT_PRIM_TRIANGLES;
        d->vertex_count = count;
        d->index_offset = index_offset;
        d->index_count = index_count;
        d->base_vertex = -(int32_t)first;
        c->stats.draws++;
        c->stats.vertices += count;
        c->stats.indices += index_count;
        c->stats.arena_bytes += index_count * 4;
        return true;
    }
    return false;
}

/* ---- a cube map without a program: the sky ----
 * The game draws its sky with fixed function: a cube map enabled on unit 0, texture coordinates of
 * three components (the direction from the eye, worked out by the game), the color. The fixed-
 * function packet has no cube map, so the draw goes through the program path with two programs of
 * glmt's own, in the language the game's are in: the same translator, the same packet, and the
 * position that is the fixed-function one. Their names are far from any the game uses. */

#define GLMT_OWN_PROGRAM 0xfff0u /* (under program.c's highest name) */

static const char cube_vp[] = "!!ARBvp1.0\n"
                              "OPTION ARB_position_invariant;\n"
                              "MOV result.texcoord[0], vertex.texcoord[0];\n"
                              "MOV result.color, vertex.color;\n"
                              "END\n";
static const char cube_fp[] = "!!ARBfp1.0\n"
                              "TEMP texel;\n"
                              "TEX texel, fragment.texcoord[0], texture[0], CUBE;\n"
                              "MUL result.color, texel, fragment.color;\n"
                              "END\n";

bool glmt_idtech4_draw_cube(struct glmt_context *c, GLenum mode, uint32_t first, uint32_t count, const void *indices,
                            GLenum index_type, uint32_t index_count)
{
    static const GLenum targets[2] = {GL_VERTEX_PROGRAM_ARB, GL_FRAGMENT_PROGRAM_ARB};
    static const char *const text[2] = {cube_vp, cube_fp};
    GLuint bound[2] = {c->bound_program[0], c->bound_program[1]};
    bool ok;

    for (int i = 0; i < 2; i++)
    {
        if (glmt_program_lookup(c->share, GLMT_OWN_PROGRAM + (GLuint)i)) continue;
        glmt_glBindProgramARB(targets[i], GLMT_OWN_PROGRAM + (GLuint)i);
        glmt_glProgramStringARB(targets[i], GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(text[i]), text[i]);
    }
    c->bound_program[GLMT_PROGRAM_VERTEX] = GLMT_OWN_PROGRAM;
    c->bound_program[GLMT_PROGRAM_FRAGMENT] = GLMT_OWN_PROGRAM + 1;
    c->vertex_program = c->fragment_program = true;
    ok = glmt_idtech4_draw_program(c, mode, first, count, indices, index_type, index_count);
    c->vertex_program = c->fragment_program = false;
    c->bound_program[0] = bound[0];
    c->bound_program[1] = bound[1];
    return ok;
}
