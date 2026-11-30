/* Texture objects.
 *
 * id Tech 3 uploads every mip level itself with glTexImage2D, one call a level, and binds names it
 * never asked glGenTextures for. So a name becomes a texture when it is first bound, uploads wait
 * in memory, and the backend's texture is made at the first draw, when the number of levels is
 * known. Every format is stored as RGBA 8888. */
#include <stdlib.h>
#include <string.h>

#include "api.h"
#include "internal.h"

/* ---- names ---- */

static uint32_t hash_name(GLuint name) { return name * 2654435761u; }

struct glmt_share *glmt_share_create(void)
{
    struct glmt_share *share = calloc(1, sizeof(*share));
    if (!share) return NULL;
    share->refs = 1;
    share->capacity = 1024;
    share->next_name = 1;
    share->slots = calloc(share->capacity, sizeof(*share->slots));
    if (!share->slots)
    {
        free(share);
        return NULL;
    }
    return share;
}

static void free_pending(struct glmt_texture *t)
{
    for (int i = 0; i < GLMT_MAX_LEVELS; i++)
    {
        free(t->pending[i].rgba);
        t->pending[i].rgba = NULL;
    }
    t->dirty = false;
}

static void free_cube(struct glmt_texture *t)
{
    if (!t->cube) return;
    for (int face = 0; face < 6; face++)
        for (int i = 0; i < GLMT_MAX_LEVELS; i++)
        {
            free(t->cube[face][i].rgba);
            t->cube[face][i].rgba = NULL;
        }
}

static void texture_free(struct glmt_texture *t, struct glmt_backend *be)
{
    free_pending(t);
    free_cube(t);
    free(t->cube);
    if (t->be_texture) be->texture_destroy(be, t->be_texture);
    free(t);
}

void glmt_share_release(struct glmt_share *share, struct glmt_backend *be)
{
    if (--share->refs) return;
    for (uint32_t i = 0; i < share->capacity; i++)
        if (share->slots[i]) texture_free(share->slots[i], be);
    free(share->slots);
    glmt_programs_release(share, be);
    glmt_buffers_release(share);
    free(share);
}

static struct glmt_texture **find_slot(struct glmt_texture **slots, uint32_t capacity, GLuint name)
{
    uint32_t i = hash_name(name) & (capacity - 1);
    while (slots[i] && slots[i]->name != name) i = (i + 1) & (capacity - 1);
    return &slots[i];
}

static struct glmt_texture *lookup(struct glmt_share *share, GLuint name)
{
    return *find_slot(share->slots, share->capacity, name);
}

struct glmt_texture *glmt_texture_lookup(struct glmt_share *share, GLuint name)
{
    return name ? lookup(share, name) : NULL;
}

static struct glmt_texture *create(struct glmt_share *share, GLuint name);

struct glmt_texture *glmt_unit_texture(struct glmt_context *c, struct glmt_tex_unit *unit)
{
    /* Name 0 is OpenGL's default texture object. For the games that give it images it is made when
     * a unit that has it bound is first uploaded to or drawn with, and kept in the table under 0
     * (no other object can have that name: glGenTextures never returns it, glDeleteTextures and
     * glIsTexture skip it). For every other game a unit with name 0 has no texture. */
    if (!unit->texture && !unit->bound && glmt_has(GLMT_FEATURE_TEXTURE_ZERO))
        if (!(unit->texture = lookup(c->share, 0))) unit->texture = create(c->share, 0);
    return unit->texture;
}

static bool grow(struct glmt_share *share)
{
    uint32_t capacity = share->capacity * 2;
    struct glmt_texture **slots = calloc(capacity, sizeof(*slots));
    if (!slots) return false;
    for (uint32_t i = 0; i < share->capacity; i++)
        if (share->slots[i]) *find_slot(slots, capacity, share->slots[i]->name) = share->slots[i];
    free(share->slots);
    share->slots = slots;
    share->capacity = capacity;
    return true;
}

static uint32_t sampler_key(const struct glmt_texture *t);

static struct glmt_texture *create(struct glmt_share *share, GLuint name)
{
    struct glmt_texture *t;

    if ((share->count + 1) * 2 > share->capacity && !grow(share)) return NULL;
    if (!(t = calloc(1, sizeof(*t)))) return NULL;
    t->name = name;
    t->min_filter = GL_NEAREST_MIPMAP_LINEAR;
    t->mag_filter = GL_LINEAR;
    t->wrap_s = t->wrap_t = GL_REPEAT;
    t->anisotropy = 1.0f;
    t->sampler = sampler_key(t);
    *find_slot(share->slots, share->capacity, name) = t;
    share->count++;
    return t;
}

static void remove_name(struct glmt_share *share, GLuint name)
{
    uint32_t mask = share->capacity - 1;
    uint32_t i = (uint32_t)(find_slot(share->slots, share->capacity, name) - share->slots);

    if (!share->slots[i]) return;
    share->slots[i] = NULL;
    share->count--;
    /* Put back the entries that followed it, so that none is cut off from its home slot. */
    for (uint32_t j = (i + 1) & mask; share->slots[j]; j = (j + 1) & mask)
    {
        struct glmt_texture *moved = share->slots[j];
        share->slots[j] = NULL;
        *find_slot(share->slots, share->capacity, moved->name) = moved;
    }
}

/* ---- sampler ---- */

static uint32_t wrap_key(GLenum wrap)
{
    switch (wrap)
    {
    case GL_REPEAT: return GLMT_WRAP_REPEAT;
    case GL_MIRRORED_REPEAT: return GLMT_WRAP_MIRROR;
    default: return GLMT_WRAP_CLAMP;
    }
}

static uint32_t sampler_key(const struct glmt_texture *t)
{
    uint32_t key = 0;
    uint32_t aniso = t->anisotropy < 1.0f ? 1 : t->anisotropy > GLMT_MAX_ANISOTROPY ? GLMT_MAX_ANISOTROPY : (uint32_t)t->anisotropy;

    switch (t->min_filter)
    {
    case GL_LINEAR: key |= GLMT_SAMPLER_MIN_LINEAR; break;
    case GL_NEAREST_MIPMAP_NEAREST: key |= GLMT_SAMPLER_MIP_NEAREST; break;
    case GL_LINEAR_MIPMAP_NEAREST: key |= GLMT_SAMPLER_MIN_LINEAR | GLMT_SAMPLER_MIP_NEAREST; break;
    case GL_NEAREST_MIPMAP_LINEAR: key |= GLMT_SAMPLER_MIP_LINEAR; break;
    case GL_LINEAR_MIPMAP_LINEAR: key |= GLMT_SAMPLER_MIN_LINEAR | GLMT_SAMPLER_MIP_LINEAR; break;
    default: break;
    }
    if (t->mag_filter == GL_LINEAR) key |= GLMT_SAMPLER_MAG_LINEAR;
    key |= wrap_key(t->wrap_s) << GLMT_SAMPLER_WRAP_S_SHIFT;
    key |= wrap_key(t->wrap_t) << GLMT_SAMPLER_WRAP_T_SHIFT;
    key |= aniso << GLMT_SAMPLER_ANISO_SHIFT;
    return key;
}

/* ---- pixels ---- */

/* The number of components of a client format, 0 for one glmt does not read. */
static int format_components(GLenum format)
{
    switch (format)
    {
    case GL_RGBA:
    case GL_BGRA: return 4;
    case GL_RGB:
    case GL_BGR: return 3;
    case GL_LUMINANCE_ALPHA: return 2;
    case GL_LUMINANCE:
    case GL_ALPHA: return 1;
    default: return 0;
    }
}

/* What the texture's own format leaves undefined, by the internal format it was created with. */
static uint32_t internal_format_flags(GLint internal)
{
    switch (internal)
    {
    case 1:
    case 3:
    case GL_RGB:
    case GL_R3_G3_B2:
    case GL_RGB4:
    case GL_RGB5:
    case GL_RGB8:
    case GL_RGB10:
    case GL_LUMINANCE:
    case GL_LUMINANCE4:
    case GL_LUMINANCE8: return GLMT_TEX_NO_ALPHA;
    case GL_ALPHA:
    case GL_ALPHA4:
    case GL_ALPHA8: return GLMT_TEX_NO_COLOR;
    default: return 0;
    }
}

/* Converts a rectangle of client pixels to tightly packed RGBA 8888, honouring the unpack state.
 * What a format lacks reads as OpenGL defines it: alpha 1, and for an alpha texture color 1 too, so
 * that modulating by it leaves color alone. */
static void to_rgba(const struct glmt_context *c, uint8_t *out, const void *pixels, int width, int height,
                    GLenum format)
{
    int comps = format_components(format);
    int row_pixels = c->unpack_row_length > 0 ? c->unpack_row_length : width;
    int align = c->unpack_alignment > 0 ? c->unpack_alignment : 1;
    size_t row_bytes = ((size_t)row_pixels * comps + align - 1) / align * align;
    const uint8_t *base = (const uint8_t *)pixels + (size_t)c->unpack_skip_rows * row_bytes +
                          (size_t)c->unpack_skip_pixels * comps;

    for (int y = 0; y < height; y++)
    {
        const uint8_t *in = base + (size_t)y * row_bytes;
        uint8_t *o = out + (size_t)y * width * 4;

        switch (format)
        {
        case GL_RGBA: memcpy(o, in, (size_t)width * 4); break;
        case GL_BGRA:
            for (int x = 0; x < width; x++, in += 4, o += 4) o[0] = in[2], o[1] = in[1], o[2] = in[0], o[3] = in[3];
            break;
        case GL_RGB:
            for (int x = 0; x < width; x++, in += 3, o += 4) o[0] = in[0], o[1] = in[1], o[2] = in[2], o[3] = 255;
            break;
        case GL_BGR:
            for (int x = 0; x < width; x++, in += 3, o += 4) o[0] = in[2], o[1] = in[1], o[2] = in[0], o[3] = 255;
            break;
        case GL_LUMINANCE_ALPHA:
            for (int x = 0; x < width; x++, in += 2, o += 4) o[0] = o[1] = o[2] = in[0], o[3] = in[1];
            break;
        case GL_LUMINANCE:
            for (int x = 0; x < width; x++, in += 1, o += 4) o[0] = o[1] = o[2] = in[0], o[3] = 255;
            break;
        default: /* GL_ALPHA */
            for (int x = 0; x < width; x++, in += 1, o += 4) o[0] = o[1] = o[2] = 255, o[3] = in[0];
            break;
        }
    }
}

/* The types glmt takes: bytes, and for ezQuake GL_UNSIGNED_INT_8_8_8_8_REV with the four-component
 * formats, which is the same bytes in memory on a little-endian machine (arm64, x86). ezQuake
 * uploads its lightmaps as GL_BGRA with it; for every other game the type is refused as it was. */
static bool type_is_bytes(GLenum format, GLenum type)
{
    return type == GL_UNSIGNED_BYTE ||
           (glmt_has(GLMT_FEATURE_EZQUAKE) && type == GL_UNSIGNED_INT_8_8_8_8_REV && format_components(format) == 4);
}

/* ---- the backend's texture ---- */

bool glmt_texture_realize(struct glmt_context *c, struct glmt_texture *t)
{
    int levels = 0;

    if (!t->dirty) return t->be_texture != 0;

    /* The levels from 0 that are there and halve as mip levels do. */
    while (levels < GLMT_MAX_LEVELS && t->pending[levels].rgba)
    {
        if (levels)
        {
            int w = t->pending[levels - 1].width / 2, h = t->pending[levels - 1].height / 2;
            if (t->pending[levels].width != (w ? w : 1) || t->pending[levels].height != (h ? h : 1)) break;
        }
        levels++;
    }
    if (!levels)
    {
        /* Level 0 is in the backend already and later levels came alone: upload those that fit. */
        if (t->be_texture)
            for (int i = 1; i < t->be_levels; i++)
                if (t->pending[i].rgba)
                {
                    c->be->texture_upload(c->be, t->be_texture, i, 0, 0, t->pending[i].width, t->pending[i].height,
                                          t->pending[i].rgba);
                    c->stats.texture_uploads++;
                }
        free_pending(t);
        return t->be_texture != 0;
    }

    /* Draws already in the stream use the texture as it is. */
    glmt_flush_packets(c);
    /* A texture of the same size with at least these levels keeps its other levels, as OpenGL's
     * does when one level is given again. */
    if (t->be_texture &&
        (t->be_width != t->pending[0].width || t->be_height != t->pending[0].height || t->be_levels < levels))
    {
        c->be->texture_destroy(c->be, t->be_texture);
        t->be_texture = 0;
    }
    if (!t->be_texture)
    {
        t->target = false;
        t->be_texture = c->be->texture_create(c->be, t->pending[0].width, t->pending[0].height, levels);
        t->be_width = t->pending[0].width;
        t->be_height = t->pending[0].height;
        t->be_levels = levels;
        GLMT_DEBUG("glmt: texture %u: %dx%d, %d levels%s%s", t->name, t->be_width, t->be_height, levels,
                   t->flags & GLMT_TEX_NO_ALPHA ? ", no alpha" : "", t->flags & GLMT_TEX_NO_COLOR ? ", no color" : "");
        if (glmt_has(GLMT_FEATURE_IDTECH4))
            GLMT_DEBUG("glmt:   filters of texture %u: min 0x%04x, mag 0x%04x, anisotropy %g", t->name, t->min_filter, t->mag_filter,
                       (double)t->anisotropy);
    }
    if (t->be_texture)
        for (int i = 0; i < levels; i++)
        {
            c->be->texture_upload(c->be, t->be_texture, i, 0, 0, t->pending[i].width, t->pending[i].height,
                                  t->pending[i].rgba);
            c->stats.texture_uploads++;
        }
    free_pending(t);
    return t->be_texture != 0;
}

/* (id Tech 4) The texture becomes one of one level that the backend can copy the frame into:
 * what the application uploaded before is gone, as glCopyTexImage2D defines the level anew.
 * False if the backend has no such texture. */
bool glmt_texture_make_target(struct glmt_context *c, struct glmt_texture *t, int width, int height)
{
    if (!c->be->texture_create_target || !c->be->copy_frame) return false;
    if (t->target && t->be_texture && t->be_width == width && t->be_height == height) return true;
    /* Draws already in the stream use the texture as it is. */
    glmt_flush_packets(c);
    free_pending(t);
    if (t->be_texture) c->be->texture_destroy(c->be, t->be_texture);
    t->be_texture = c->be->texture_create_target(c->be, width, height);
    t->be_width = width;
    t->be_height = height;
    t->be_levels = 1;
    t->target = t->be_texture != 0;
    GLMT_DEBUG("glmt: texture %u: %dx%d, a target for copies of the frame", t->name, width, height);
    return t->target;
}

bool glmt_texture_realize_cube(struct glmt_context *c, struct glmt_texture *t)
{
    int levels = 0, size;

    if (!t->cube || !c->be->texture_create_cube) return false;
    if (!t->dirty) return t->be_texture != 0;
    /* The levels from 0 that all six faces have, square and halving. */
    size = t->cube[0][0].width;
    for (int edge = size; levels < GLMT_MAX_LEVELS && edge; edge /= 2, levels++)
    {
        bool whole = true;
        for (int face = 0; face < 6; face++)
            whole = whole && t->cube[face][levels].rgba && t->cube[face][levels].width == edge &&
                    t->cube[face][levels].height == edge;
        if (!whole) break;
    }
    t->dirty = false;
    if (!levels) return t->be_texture != 0;

    glmt_flush_packets(c);
    if (t->be_texture) c->be->texture_destroy(c->be, t->be_texture);
    if ((t->be_texture = c->be->texture_create_cube(c->be, size, levels)))
    {
        t->be_width = t->be_height = size;
        t->be_levels = levels;
        GLMT_DEBUG("glmt: texture %u: a cube map of %d, %d levels", t->name, size, levels);
        for (int face = 0; face < 6; face++)
            for (int i = 0; i < levels; i++)
            {
                c->be->texture_upload_cube(c->be, t->be_texture, face, i, t->cube[face][i].width, t->cube[face][i].rgba);
                c->stats.texture_uploads++;
            }
    }
    free_cube(t);
    return t->be_texture != 0;
}

/* ---- entry points ---- */

void glmt_texture_init(struct glmt_context *c)
{
    for (int u = 0; u < GLMT_STATE_TEX_UNITS; u++) c->unit[u].env_mode = GL_MODULATE;
}

/* The texture bound to the active unit. OpenGL's name 0 is a texture object of its own; id Tech 3
 * never gives it an image, and for it glmt has none: NULL, and a unit with name 0 bound draws
 * untextured. Quake II does give it images (glmt_unit_texture). */
static struct glmt_texture *bound_texture(struct glmt_context *c)
{
    return glmt_unit_texture(c, &c->unit[c->active_unit]);
}

void glmt_glGenTextures(GLsizei n, GLuint *textures)
{
    GLMT_CONTEXT();
    for (GLsizei i = 0; i < n; i++)
    {
        while (c->share->next_name == 0 || lookup(c->share, c->share->next_name)) c->share->next_name++;
        textures[i] = c->share->next_name;
        /* Reserved from here on, as an object that has no image yet. */
        if (!create(c->share, c->share->next_name)) glmt_set_error(c, GL_OUT_OF_MEMORY);
        c->share->next_name++;
    }
}

void glmt_glDeleteTextures(GLsizei n, const GLuint *textures)
{
    GLMT_CONTEXT();
    for (GLsizei i = 0; i < n; i++)
    {
        struct glmt_texture *t = textures[i] ? lookup(c->share, textures[i]) : NULL;
        if (!t) continue;
        /* Draws already in the stream still name the backend's texture. */
        if (t->be_texture) glmt_flush_packets(c);
        for (int u = 0; u < GLMT_STATE_TEX_UNITS; u++)
        {
            if (c->unit[u].texture == t)
            {
                c->unit[u].texture = NULL;
                c->unit[u].bound = 0;
            }
            if (c->unit[u].cube == t) c->unit[u].cube = NULL;
        }
        remove_name(c->share, textures[i]);
        texture_free(t, c->be);
    }
}

void glmt_glBindTexture(GLenum target, GLuint texture)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)target, (double)texture);
    struct glmt_tex_unit *unit = &c->unit[c->active_unit];
    struct glmt_texture *t = NULL;

    GLMT_TRACE_ARGS("target 0x%04x, texture %u, unit %d", target, texture, c->active_unit);
    if (target == GL_TEXTURE_CUBE_MAP && glmt_has(GLMT_FEATURE_IDTECH4))
    {
        /* a cube map is its own binding of the unit, beside the 2D one */
        if (texture && !(t = lookup(c->share, texture)) && !(t = create(c->share, texture)))
        {
            glmt_set_error(c, GL_OUT_OF_MEMORY);
            return;
        }
        if (t && !t->cube && !(t->cube = calloc(6, sizeof(*t->cube))))
        {
            glmt_set_error(c, GL_OUT_OF_MEMORY);
            return;
        }
        unit->cube = t;
        return;
    }
    if (target != GL_TEXTURE_2D)
    {
        GLMT_LOG_ONCE("glmt: glBindTexture(0x%04x): glmt has 2D textures only", target);
        return;
    }
    if (unit->bound == texture && (unit->texture || !texture)) return;
    if (texture && !(t = lookup(c->share, texture)) && !(t = create(c->share, texture)))
    {
        glmt_set_error(c, GL_OUT_OF_MEMORY);
        return;
    }
    unit->bound = texture;
    unit->texture = t;
}

GLboolean glmt_glIsTexture(GLuint texture)
{
    GLMT_CONTEXT(GL_FALSE);
    return texture && lookup(c->share, texture);
}

static bool all_zero(const uint8_t *bytes, size_t count)
{
    return count == 0 || (bytes[0] == 0 && !memcmp(bytes, bytes + 1, count - 1));
}

void glmt_glTexImage2D(GLenum target, GLint level, GLint internalformat, GLsizei width, GLsizei height,
                       GLint border, GLenum format, GLenum type, const void *pixels)
{
    GLMT_CONTEXT();
    struct glmt_texture *t = bound_texture(c);
    struct glmt_tex_level *pending;
    bool face = glmt_has(GLMT_FEATURE_IDTECH4) && target >= GL_TEXTURE_CUBE_MAP_POSITIVE_X &&
                target < GL_TEXTURE_CUBE_MAP_POSITIVE_X + 6;

    if (face) t = c->unit[c->active_unit].cube;
    if ((target != GL_TEXTURE_2D && !face) || !t)
    {
        GLMT_LOG_ONCE("glmt: glTexImage2D(target 0x%04x) with %s is ignored", target,
                      t ? "a target that is not 2D" : "texture 0 bound");
        return;
    }
    if (level < 0 || level >= GLMT_MAX_LEVELS || width < 0 || height < 0 || border ||
        width > GLMT_MAX_TEXTURE_SIZE || height > GLMT_MAX_TEXTURE_SIZE)
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    if (!format_components(format) || !type_is_bytes(format, type))
    {
        glmt_log("glmt: glTexImage2D(format 0x%04x, type 0x%04x) is not supported", format, type);
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }

    pending = face ? &t->cube[target - GL_TEXTURE_CUBE_MAP_POSITIVE_X][level] : &t->pending[level];
    free(pending->rgba);
    pending->rgba = NULL;
    if (!width || !height) return;
    if (!(pending->rgba = malloc((size_t)width * height * 4)))
    {
        glmt_set_error(c, GL_OUT_OF_MEMORY);
        return;
    }
    pending->width = width;
    pending->height = height;
    /* Without pixels the image is undefined: make it black, so a later glTexSubImage2D has a
     * level to write into. */
    if (pixels) to_rgba(c, pending->rgba, pixels, width, height, format);
    else memset(pending->rgba, 0, (size_t)width * height * 4);
    if (level == 0) t->flags = internal_format_flags(internalformat);
    if (level == 0 && !face)
    {
        /* (all zeros counts as no pixels: id Tech 4 gives the texture of a frame copy a block of
         * zeros when the frame's size is no power of two, 4096x4096 for 3840x2160, and then copies
         * into it every frame. Real pixels end this scan at their first byte that is not 0.) */
        t->undefined = !pixels || (glmt_has(GLMT_FEATURE_IDTECH4) && all_zero(pending->rgba, (size_t)width * height * 4));
        t->undefined_width = width;
        t->undefined_height = height;
    }
    t->dirty = true;
}

void glmt_glTexSubImage2D(GLenum target, GLint level, GLint xoffset, GLint yoffset, GLsizei width, GLsizei height,
                          GLenum format, GLenum type, const void *pixels)
{
    GLMT_CONTEXT();
    struct glmt_texture *t = bound_texture(c);
    uint8_t *rgba;

    if (target != GL_TEXTURE_2D || !t || level < 0 || level >= GLMT_MAX_LEVELS) return;
    if (!format_components(format) || !type_is_bytes(format, type))
    {
        glmt_log("glmt: glTexSubImage2D(format 0x%04x, type 0x%04x) is not supported", format, type);
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    if (width <= 0 || height <= 0 || !pixels) return;
    if (level == 0) t->undefined = false;

    if (t->pending[level].rgba)
    {
        /* The level has not reached the backend: write into the waiting copy. */
        struct glmt_tex_level *pending = &t->pending[level];
        if (xoffset < 0 || yoffset < 0 || xoffset + width > pending->width || yoffset + height > pending->height)
        {
            glmt_set_error(c, GL_INVALID_VALUE);
            return;
        }
        if (xoffset == 0 && width == pending->width)
            to_rgba(c, pending->rgba + (size_t)yoffset * pending->width * 4, pixels, width, height, format);
        else
        {
            if (!(rgba = malloc((size_t)width * height * 4))) return;
            to_rgba(c, rgba, pixels, width, height, format);
            for (int y = 0; y < height; y++)
                memcpy(pending->rgba + ((size_t)(yoffset + y) * pending->width + xoffset) * 4,
                       rgba + (size_t)y * width * 4, (size_t)width * 4);
            free(rgba);
        }
        return;
    }

    if (!t->be_texture || level >= t->be_levels)
    {
        glmt_set_error(c, GL_INVALID_OPERATION);
        return;
    }
    if (xoffset < 0 || yoffset < 0 || xoffset + width > (t->be_width >> level ? t->be_width >> level : 1) ||
        yoffset + height > (t->be_height >> level ? t->be_height >> level : 1))
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    if (!(rgba = malloc((size_t)width * height * 4)))
    {
        glmt_set_error(c, GL_OUT_OF_MEMORY);
        return;
    }
    to_rgba(c, rgba, pixels, width, height, format);
    /* Draws already in the stream use the texture as it was. */
    glmt_flush_packets(c);
    c->be->texture_upload(c->be, t->be_texture, level, xoffset, yoffset, width, height, rgba);
    c->stats.texture_uploads++;
    free(rgba);
}

static void tex_parameter(struct glmt_context *c, GLenum target, GLenum pname, float param)
{
    struct glmt_texture *t = bound_texture(c);

    if (target == GL_TEXTURE_CUBE_MAP && glmt_has(GLMT_FEATURE_IDTECH4)) t = c->unit[c->active_unit].cube;
    else if (target != GL_TEXTURE_2D) return;
    if (!t) return;
    switch (pname)
    {
    case GL_TEXTURE_MIN_FILTER: t->min_filter = (GLenum)param; break;
    case GL_TEXTURE_MAG_FILTER: t->mag_filter = (GLenum)param; break;
    case GL_TEXTURE_WRAP_S: t->wrap_s = (GLenum)param; break;
    case GL_TEXTURE_WRAP_T: t->wrap_t = (GLenum)param; break;
    case GL_TEXTURE_MAX_ANISOTROPY_EXT: t->anisotropy = param; break;
    /* Accepted and not applied. */
    case GL_TEXTURE_PRIORITY:
    case GL_TEXTURE_BORDER_COLOR:
    case GL_TEXTURE_BASE_LEVEL:
    case GL_TEXTURE_MAX_LEVEL:
    case GL_TEXTURE_LOD_BIAS:
        /* (id Tech 4 only, so that no other game's log changes) said once if the game asks for
         * something that would show: a level range or a bias other than the default */
        if (glmt_has(GLMT_FEATURE_IDTECH4) && ((pname == GL_TEXTURE_LOD_BIAS && param != 0.0f) ||
                                               (pname == GL_TEXTURE_BASE_LEVEL && param != 0.0f) ||
                                               (pname == GL_TEXTURE_MAX_LEVEL && param < 1000.0f)))
            GLMT_LOG_ONCE("glmt: glTexParameter(0x%04x) = %g is accepted and not applied (said once)", pname, param);
        return;
    case GL_GENERATE_MIPMAP:
        if (param != 0.0f) glmt_log("glmt: GL_GENERATE_MIPMAP is not supported");
        return;
    default:
        glmt_log("glmt: glTexParameter(0x%04x) is not known", pname);
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    t->sampler = sampler_key(t);
}

void glmt_glTexParameteri(GLenum target, GLenum pname, GLint param)
{
    GLMT_CONTEXT();
    tex_parameter(c, target, pname, (float)param);
}

void glmt_glTexParameterf(GLenum target, GLenum pname, GLfloat param)
{
    GLMT_CONTEXT();
    tex_parameter(c, target, pname, param);
}

void glmt_glTexParameteriv(GLenum target, GLenum pname, const GLint *params)
{
    GLMT_CONTEXT();
    tex_parameter(c, target, pname, (float)params[0]);
}

void glmt_glTexParameterfv(GLenum target, GLenum pname, const GLfloat *params)
{
    GLMT_CONTEXT();
    tex_parameter(c, target, pname, params[0]);
}

static void tex_env(struct glmt_context *c, GLenum target, GLenum pname, GLenum param)
{
    if (target != GL_TEXTURE_ENV) return;
    if (glmt_has(GLMT_FEATURE_IDTECH4))
    {
        GLfloat value = (GLfloat)param;
        if (glmt_idtech4_tex_env(c, pname, &value)) return;
    }
    /* Read by GL_BLEND only, which glmt draws with the default color, 0 (tex_env_color). */
    if (pname == GL_TEXTURE_ENV_COLOR) return;
    if (pname != GL_TEXTURE_ENV_MODE)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    if (param != GL_MODULATE && param != GL_REPLACE && param != GL_DECAL && param != GL_ADD &&
        !(param == GL_BLEND && glmt_has(GLMT_FEATURE_EZQUAKE)))
    {
        /* GL_COMBINE: no game uses it on this path (id Tech 4's is taken above). GL_BLEND is
         * Quake's lightmap unit in ezQuake and taken for ezQuake alone; id Tech 3 does not use it
         * and gets what it always got. */
        glmt_log("glmt: texture environment mode 0x%04x is not supported, GL_MODULATE is used", param);
        param = GL_MODULATE;
    }
    c->unit[c->active_unit].env_mode = param;
}

/* GL_TEXTURE_ENV_COLOR: glmt's GL_BLEND environment is drawn with the default, (0, 0, 0, 0). */
static void tex_env_color(GLenum target, GLenum pname, float r, float g, float b, float a)
{
    if (target != GL_TEXTURE_ENV || pname != GL_TEXTURE_ENV_COLOR || !glmt_has(GLMT_FEATURE_EZQUAKE)) return;
    if (r != 0.0f || g != 0.0f || b != 0.0f || a != 0.0f)
        GLMT_LOG_ONCE("glmt: a texture environment color other than 0 (%g %g %g %g) is not supported: GL_BLEND draws with 0", r, g, b, a);
}

void glmt_glTexEnvi(GLenum target, GLenum pname, GLint param)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)target, (double)pname, (double)param);
    GLMT_TRACE_ARGS("0x%04x, 0x%04x, 0x%04x, unit %d", target, pname, (unsigned)param, c->active_unit);
    tex_env(c, target, pname, (GLenum)param);
}

void glmt_glTexEnvf(GLenum target, GLenum pname, GLfloat param)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)target, (double)pname, (double)param);
    tex_env(c, target, pname, (GLenum)param);
}

void glmt_glTexEnviv(GLenum target, GLenum pname, const GLint *params)
{
    GLMT_CONTEXT();
    tex_env_color(target, pname, (float)params[0], (float)params[1], (float)params[2], (float)params[3]);
    tex_env(c, target, pname, (GLenum)params[0]);
}

void glmt_glTexEnvfv(GLenum target, GLenum pname, const GLfloat *params)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)target, (double)pname, (double)(uintptr_t)params);
    if (pname == GL_TEXTURE_ENV_COLOR) GLMT_HASH_DATA(params, 4 * sizeof(GLfloat));
    if (glmt_has(GLMT_FEATURE_IDTECH4) && target == GL_TEXTURE_ENV && pname == GL_TEXTURE_ENV_COLOR)
    {
        memcpy(c->unit[c->active_unit].env_color, params, sizeof(c->unit[0].env_color));
        return;
    }
    tex_env_color(target, pname, params[0], params[1], params[2], params[3]);
    tex_env(c, target, pname, (GLenum)params[0]);
}

void glmt_glGetTexEnviv(GLenum target, GLenum pname, GLint *params)
{
    GLMT_CONTEXT();
    if (target != GL_TEXTURE_ENV || (pname != GL_TEXTURE_ENV_MODE && pname != GL_TEXTURE_ENV_COLOR))
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    if (pname == GL_TEXTURE_ENV_MODE) params[0] = (GLint)c->unit[c->active_unit].env_mode;
    else params[0] = params[1] = params[2] = params[3] = 0;
}

void glmt_glGetTexEnvfv(GLenum target, GLenum pname, GLfloat *params)
{
    GLMT_CONTEXT();
    if (target != GL_TEXTURE_ENV || (pname != GL_TEXTURE_ENV_MODE && pname != GL_TEXTURE_ENV_COLOR))
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    if (pname == GL_TEXTURE_ENV_MODE) params[0] = (GLfloat)c->unit[c->active_unit].env_mode;
    else params[0] = params[1] = params[2] = params[3] = 0.0f;
}

/* ---- reading a texture back ---- */

/* The size of a level of the bound texture: of the upload that waits, else of the backend's
 * texture. False for a level that is not there. */
static bool level_size(const struct glmt_texture *t, GLint level, int *width, int *height)
{
    if (level < 0 || level >= GLMT_MAX_LEVELS) return false;
    if (t->pending[level].rgba)
    {
        *width = t->pending[level].width;
        *height = t->pending[level].height;
        return true;
    }
    if (!t->be_texture || level >= t->be_levels) return false;
    *width = t->be_width >> level ? t->be_width >> level : 1;
    *height = t->be_height >> level ? t->be_height >> level : 1;
    return true;
}

static void tex_level_parameter(struct glmt_context *c, GLenum target, GLint level, GLenum pname, GLint *value)
{
    struct glmt_texture *t = bound_texture(c);
    int width = 0, height = 0;
    bool there;

    *value = 0;
    if (target != GL_TEXTURE_2D)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    there = t && level_size(t, level, &width, &height);
    switch (pname)
    {
    case GL_TEXTURE_WIDTH: *value = width; break;
    case GL_TEXTURE_HEIGHT: *value = height; break;
    case GL_TEXTURE_BORDER: break;
    /* every texture is stored as RGBA 8888 */
    case GL_TEXTURE_INTERNAL_FORMAT: *value = there ? GL_RGBA8 : 1; break;
    case GL_TEXTURE_RED_SIZE:
    case GL_TEXTURE_GREEN_SIZE:
    case GL_TEXTURE_BLUE_SIZE:
    case GL_TEXTURE_ALPHA_SIZE: *value = there ? 8 : 0; break;
    default: glmt_set_error(c, GL_INVALID_ENUM); break;
    }
}

void glmt_glGetTexLevelParameteriv(GLenum target, GLint level, GLenum pname, GLint *params)
{
    GLMT_CONTEXT();
    tex_level_parameter(c, target, level, pname, params);
}

void glmt_glGetTexLevelParameterfv(GLenum target, GLint level, GLenum pname, GLfloat *params)
{
    GLMT_CONTEXT();
    GLint value;

    tex_level_parameter(c, target, level, pname, &value);
    *params = (GLfloat)value;
}

/* A level of the bound texture as the application's format, honouring the pack state. ezQuake
 * builds its atlas of HUD pictures from textures it reads back. What comes back is what glmt
 * stores, RGBA 8888: a texture uploaded without alpha reads alpha 255. */
void glmt_glGetTexImage(GLenum target, GLint level, GLenum format, GLenum type, void *pixels)
{
    GLMT_CONTEXT();
    struct glmt_texture *t = bound_texture(c);
    int comps = format == GL_RGBA || format == GL_BGRA ? 4 : format == GL_RGB || format == GL_BGR ? 3 : 0;
    bool swap = format == GL_BGR || format == GL_BGRA;
    int width, height, row_pixels, align;
    size_t row_bytes;
    uint8_t *rgba, *base;
    const uint8_t *source;

    if (target != GL_TEXTURE_2D || !comps || !type_is_bytes(format, type))
    {
        GLMT_LOG_ONCE("glmt: glGetTexImage(target 0x%04x, format 0x%04x, type 0x%04x) is not supported", target, format, type);
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    if (!pixels) return;
    if (!t || !level_size(t, level, &width, &height))
    {
        glmt_set_error(c, GL_INVALID_OPERATION);
        return;
    }

    rgba = NULL;
    if (t->pending[level].rgba) source = t->pending[level].rgba;
    else
    {
        if (!(rgba = calloc((size_t)width * height, 4)))
        {
            glmt_set_error(c, GL_OUT_OF_MEMORY);
            return;
        }
        if (c->be->texture_read) c->be->texture_read(c->be, t->be_texture, level, rgba);
        else GLMT_LOG_ONCE("glmt: the %s backend keeps no texture pixels: glGetTexImage reads black", c->be->name);
        source = rgba;
    }

    row_pixels = c->pack_row_length > 0 ? c->pack_row_length : width;
    align = c->pack_alignment > 0 ? c->pack_alignment : 1;
    row_bytes = ((size_t)row_pixels * comps + align - 1) / align * align;
    base = (uint8_t *)pixels + (size_t)c->pack_skip_rows * row_bytes + (size_t)c->pack_skip_pixels * comps;
    for (int row = 0; row < height; row++)
    {
        const uint8_t *in = source + (size_t)row * width * 4;
        uint8_t *out = base + (size_t)row * row_bytes;

        for (int i = 0; i < width; i++, in += 4, out += comps)
        {
            out[0] = in[swap ? 2 : 0];
            out[1] = in[1];
            out[2] = in[swap ? 0 : 2];
            if (comps == 4) out[3] = in[3];
        }
    }
    free(rgba);
}

/* A rectangle of the framebuffer into a level of the bound texture (ezQuake's bloom): read back
 * and uploaded, so it stalls the frame as glReadPixels does. The framebuffer's bottom row is the
 * texture's row at t = 0, which is the order read_pixels gives. */
void glmt_glCopyTexSubImage2D(GLenum target, GLint level, GLint xoffset, GLint yoffset, GLint x, GLint y,
                              GLsizei width, GLsizei height)
{
    GLMT_CONTEXT();
    struct glmt_texture *t;
    int level_width, level_height;
    uint8_t *rgba;

    /* id Tech 4 has its own (idtech4.c): the frame into a texture on the GPU, for its double vision
     * and heat haze. What follows is ezQuake's. No other game is given the name (gl_impl.inc). */
    if (glmt_has(GLMT_FEATURE_IDTECH4))
    {
        glmt_idtech4_copy_tex_sub_image(c, target, level, xoffset, yoffset, x, y, width, height);
        return;
    }
    t = bound_texture(c);
    if (target != GL_TEXTURE_2D)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    if (width <= 0 || height <= 0 || !c->surface) return;
    if (!t || !level_size(t, level, &level_width, &level_height))
    {
        glmt_set_error(c, GL_INVALID_OPERATION);
        return;
    }
    if (xoffset < 0 || yoffset < 0 || xoffset + width > level_width || yoffset + height > level_height)
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    if (!(rgba = malloc((size_t)width * height * 4)))
    {
        glmt_set_error(c, GL_OUT_OF_MEMORY);
        return;
    }
    glmt_flush_packets(c);
    c->be->read_pixels(c->be, c->surface->be_surface, x, y, width, height, rgba);
    if (t->pending[level].rgba)
    {
        struct glmt_tex_level *pending = &t->pending[level];

        for (int row = 0; row < height; row++)
            memcpy(pending->rgba + ((size_t)(yoffset + row) * pending->width + xoffset) * 4,
                   rgba + (size_t)row * width * 4, (size_t)width * 4);
    }
    else
    {
        c->be->texture_upload(c->be, t->be_texture, level, xoffset, yoffset, width, height, rgba);
        c->stats.texture_uploads++;
    }
    free(rgba);
}

void glmt_glActiveTexture(GLenum texture)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)texture);
    if (texture < GL_TEXTURE0 || texture >= GL_TEXTURE0 + (GLenum)glmt_game->tex_units)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    c->active_unit = (int)(texture - GL_TEXTURE0);
}

void glmt_glActiveTextureARB(GLenum texture) { glmt_glActiveTexture(texture); }
