#include <stdlib.h>
#include <stdio.h>
#include <string.h>

#include "record.h"

static void rec_destroy(struct glmt_backend *be) { (void)be; }

static void *rec_surface_create(struct glmt_backend *be, void *layer, int width, int height, int depth_bits,
                                int stencil_bits)
{
    struct rec *rec = (struct rec *)be;
    rec->width = width;
    rec->height = height;
    return rec;
}

static void rec_surface_destroy(struct glmt_backend *be, void *surface) {}

static void rec_surface_resize(struct glmt_backend *be, void *surface, int width, int height)
{
    struct rec *rec = (struct rec *)be;
    rec->width = width;
    rec->height = height;
}

static uint32_t rec_texture_create(struct glmt_backend *be, int width, int height, int levels)
{
    struct rec *rec = (struct rec *)be;
    struct rec_texture *t;

    if (rec->texture_count + 1 >= REC_MAX) return 0;
    t = &rec->textures[++rec->texture_count];
    t->width = width;
    t->height = height;
    t->levels = levels;
    t->pixels = calloc((size_t)width * height, 4);
    return (uint32_t)rec->texture_count;
}

static void rec_texture_upload(struct glmt_backend *be, uint32_t texture, int level, int x, int y, int width,
                               int height, const uint8_t *rgba)
{
    struct rec_texture *t = &((struct rec *)be)->textures[texture];
    t->uploads++;
    t->level = level;
    t->x = x;
    t->y = y;
    t->upload_width = width;
    t->upload_height = height;
    memcpy(t->first_pixel, rgba, 4);
    if (level == 0)
        for (int row = 0; row < height; row++)
            memcpy(t->pixels + ((size_t)(y + row) * t->width + x) * 4, rgba + (size_t)row * width * 4, (size_t)width * 4);
}

static void rec_texture_read(struct glmt_backend *be, uint32_t texture, int level, uint8_t *rgba)
{
    struct rec_texture *t = &((struct rec *)be)->textures[texture];
    if (level == 0) memcpy(rgba, t->pixels, (size_t)t->width * t->height * 4);
}

static void rec_texture_destroy(struct glmt_backend *be, uint32_t texture)
{
    if (texture < REC_MAX) ((struct rec *)be)->textures[texture].destroyed = 1;
}

static void new_arena(struct rec *rec)
{
    /* The old one stays allocated: recorded packets point into it. */
    rec->arena = calloc(1, rec->arena_bytes);
    rec->arena_used = 0;
    rec->arenas++;
}

static void *rec_arena_alloc(struct glmt_backend *be, uint32_t size, uint32_t align, uint32_t *offset)
{
    struct rec *rec = (struct rec *)be;
    uint32_t start = (rec->arena_used + align - 1) & ~(align - 1);

    if (start > rec->arena_bytes || size > rec->arena_bytes - start) return NULL;
    rec->arena_used = start + size;
    *offset = start;
    return rec->arena + start;
}

static void rec_arena_next(struct glmt_backend *be) { new_arena((struct rec *)be); }

static void rec_submit(struct glmt_backend *be, void *surface, const void *packets, uint32_t bytes)
{
    struct rec *rec = (struct rec *)be;
    const uint8_t *p = packets, *end = p + bytes;

    rec->submits++;
    while (p < end)
    {
        const struct glmt_cmd *cmd = (const struct glmt_cmd *)p;
        if (cmd->op == GLMT_CMD_DRAW && rec->draw_count < REC_MAX)
        {
            memcpy(&rec->draws[rec->draw_count].d, cmd, sizeof(struct glmt_cmd_draw));
            rec->draws[rec->draw_count++].arena = rec->arena;
        }
        else if (cmd->op == GLMT_CMD_DRAW_PROGRAM && rec->program_draw_count < REC_MAX)
        {
            memcpy(&rec->program_draws[rec->program_draw_count].d, cmd, sizeof(struct glmt_cmd_draw_program));
            rec->program_draws[rec->program_draw_count++].arena = rec->arena;
        }
        else if (cmd->op == GLMT_CMD_CLEAR && rec->clear_count < REC_MAX)
            memcpy(&rec->clears[rec->clear_count++], cmd, sizeof(struct glmt_cmd_clear));
        p += cmd->size;
    }
}

/* Pixel (x, y) reads as red x, green y, blue 7, alpha 255. */
static void rec_read_pixels(struct glmt_backend *be, void *surface, int x, int y, int width, int height,
                            uint8_t *rgba)
{
    for (int row = 0; row < height; row++)
        for (int col = 0; col < width; col++, rgba += 4)
            rgba[0] = (uint8_t)(x + col), rgba[1] = (uint8_t)(y + row), rgba[2] = 7, rgba[3] = 255;
}

static void rec_present(struct glmt_backend *be, void *surface, int interval)
{
    struct rec *rec = (struct rec *)be;
    rec->presents++;
    rec->last_interval = interval;
    new_arena(rec);
}

struct rec *rec_create(uint32_t arena_bytes)
{
    struct rec *rec = calloc(1, sizeof(*rec));

    rec->arena_bytes = arena_bytes;
    new_arena(rec);
    rec->base.name = "record";
    rec->base.destroy = rec_destroy;
    rec->base.surface_create = rec_surface_create;
    rec->base.surface_destroy = rec_surface_destroy;
    rec->base.surface_resize = rec_surface_resize;
    rec->base.texture_create = rec_texture_create;
    rec->base.texture_upload = rec_texture_upload;
    rec->base.texture_destroy = rec_texture_destroy;
    rec->base.texture_read = rec_texture_read;
    rec->base.arena_alloc = rec_arena_alloc;
    rec->base.arena_next = rec_arena_next;
    rec->base.submit = rec_submit;
    rec->base.read_pixels = rec_read_pixels;
    rec->base.present = rec_present;
    return rec;
}

static uint32_t rec_program_create(struct glmt_backend *be, int fragment, const char *source, const char *function)
{
    struct rec *rec = (struct rec *)be;

    if (rec->refuse_programs || !strstr(source, function)) return 0;
    snprintf(rec->last_function, sizeof(rec->last_function), "%s", function);
    rec->last_fragment = fragment;
    return (uint32_t)++rec->program_count;
}

static void rec_program_destroy(struct glmt_backend *be, uint32_t program) { ((struct rec *)be)->programs_destroyed++; }

static uint32_t rec_texture_create_cube(struct glmt_backend *be, int size, int levels)
{
    struct rec *rec = (struct rec *)be;

    rec->cube_count++;
    rec->last_cube_size = size;
    rec->last_cube_levels = levels;
    /* (an id apart from the 2D textures') */
    return 1000u + (uint32_t)rec->cube_count;
}

static void rec_texture_upload_cube(struct glmt_backend *be, uint32_t texture, int face, int level, int size, const uint8_t *rgba)
{
    ((struct rec *)be)->cube_uploads++;
}

static uint32_t rec_texture_create_target(struct glmt_backend *be, int width, int height)
{
    struct rec *rec = (struct rec *)be;
    uint32_t id = rec_texture_create(be, width, height, 1);

    if (id) rec->targets++;
    return id;
}

static void rec_copy_frame(struct glmt_backend *be, void *surface, uint32_t texture, int xoffset, int yoffset, int x, int y,
                           int width, int height, int clear)
{
    struct rec *rec = (struct rec *)be;

    rec->copies++;
    rec->last_copy.texture = texture;
    rec->last_copy.xoffset = xoffset;
    rec->last_copy.yoffset = yoffset;
    rec->last_copy.x = x;
    rec->last_copy.y = y;
    rec->last_copy.width = width;
    rec->last_copy.height = height;
    rec->last_copy.clear = clear;
    rec->last_copy.draws_before = rec->draw_count;
}

void rec_enable_frame_copy(struct rec *rec)
{
    rec->base.texture_create_target = rec_texture_create_target;
    rec->base.copy_frame = rec_copy_frame;
}

void rec_enable_programs(struct rec *rec)
{
    rec->base.program_create = rec_program_create;
    rec->base.program_destroy = rec_program_destroy;
    rec->base.texture_create_cube = rec_texture_create_cube;
    rec->base.texture_upload_cube = rec_texture_upload_cube;
}

void rec_reset(struct rec *rec)
{
    rec->draw_count = rec->clear_count = rec->program_draw_count = 0;
    rec->submits = 0;
}
