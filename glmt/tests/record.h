/* A backend for the tests: keeps every packet, texture call and arena, so a test can read what the
 * front end made of a sequence of OpenGL calls. */
#ifndef GLMT_TEST_RECORD_H
#define GLMT_TEST_RECORD_H

#include "backend.h"

#define REC_MAX 256

struct rec_draw
{
    struct glmt_cmd_draw d;
    const uint8_t *arena; /* the arena the packet's offsets are in */
};

struct rec_texture
{
    int width, height, levels;
    int uploads;
    int destroyed;
    /* the last upload */
    int level, x, y, upload_width, upload_height;
    uint8_t first_pixel[4];
    uint8_t *pixels; /* level 0 as uploaded so far, width * height * 4 bytes: what texture_read gives */
};

struct rec
{
    struct glmt_backend base;
    uint32_t arena_bytes; /* the size of each arena */
    uint8_t *arena;
    uint32_t arena_used;
    int arenas; /* arenas opened so far */

    struct rec_draw draws[REC_MAX];
    int draw_count;
    struct glmt_cmd_clear clears[REC_MAX];
    int clear_count;
    struct rec_texture textures[REC_MAX]; /* by id */
    int texture_count;
    int submits, presents, last_interval;
    int width, height;

    /* id Tech 4's packets and objects, once rec_enable_programs was called */
    struct rec_program_draw
    {
        struct glmt_cmd_draw_program d;
        const uint8_t *arena;
    } program_draws[REC_MAX];
    int program_draw_count;
    int program_count, programs_destroyed; /* ids are 1 to program_count */
    int refuse_programs;                   /* program_create returns 0 */
    char last_function[64];
    int last_fragment;
    int cube_count, cube_uploads, last_cube_size, last_cube_levels;

    /* copies of the frame into a texture, once rec_enable_frame_copy was called */
    int targets, copies;
    struct
    {
        uint32_t texture;
        int xoffset, yoffset, x, y, width, height, clear;
        int draws_before; /* draws submitted when the copy was made: a copy has what was drawn before it */
    } last_copy;
};

/* Gives the backend the two functions for copies of the frame on the GPU (without them the front
 * end reads the frame back and uploads it). */
void rec_enable_frame_copy(struct rec *rec);

/* Gives the backend the functions for programs and cube maps (without them it is a backend that
 * has none, and the front end leaves draws under a program out). */
void rec_enable_programs(struct rec *rec);

/* A fresh recording backend whose arenas hold arena_bytes each. */
struct rec *rec_create(uint32_t arena_bytes);
/* Forgets the packets recorded so far (textures stay). */
void rec_reset(struct rec *rec);

#endif
