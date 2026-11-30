/* id Tech 4's bring-up stage (src/idtech4.c): what the game is offered so that it gets through its
 * start, and what glmt makes of it for now. */
#include <stddef.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>

#include "api.h"
#include "arbprog.h"
#include "check.h"
#include "internal.h"
#include "record.h"

static struct rec *rec;
static glmt_context *ctx;
static glmt_surface *surface;

static void begin(const char *test)
{
    current_test = test;
    rec = rec_create(1 << 20);
    glmt_set_backend(&rec->base);
    glmt_set_program_name("Quake4.exe");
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
    glmt_set_program_name(NULL);
    glmt_game_select();
}

/* A vertex of 64 bytes with everything in one struct, as the engine has them (the layout is this
 * test's, not the game's). */
struct vertex
{
    float xyz[3];
    uint8_t color[4];
    float normal[3];
    float pad[9];
    float st[2];
};

static struct vertex vertices[8];
static const uint32_t quad[6] = {4, 5, 6, 4, 6, 7};

static void set_arrays(void)
{
    for (int i = 0; i < 8; i++)
    {
        vertices[i].xyz[0] = (float)i;
        vertices[i].xyz[1] = (float)(i * 2);
        vertices[i].color[0] = (uint8_t)(i * 10);
        vertices[i].color[3] = 255;
        vertices[i].st[0] = (float)i / 8.0f;
        vertices[i].st[1] = 1.0f;
    }
    glmt_glEnableClientState(GL_VERTEX_ARRAY);
    glmt_glVertexPointer(3, GL_FLOAT, sizeof(struct vertex), vertices[0].xyz);
    glmt_glEnableClientState(GL_COLOR_ARRAY);
    glmt_glColorPointer(4, GL_UNSIGNED_BYTE, sizeof(struct vertex), vertices[0].color);
    glmt_glEnableClientState(GL_TEXTURE_COORD_ARRAY);
    glmt_glTexCoordPointer(2, GL_FLOAT, sizeof(struct vertex), vertices[0].st);
}

static void test_offer(void)
{
    static const char *const required[] = {
        "GL_ARB_multitexture", "GL_ARB_texture_env_combine", "GL_ARB_texture_cube_map", "GL_ARB_texture_env_dot3",
        "GL_ARB_texture_compression", "GL_EXT_texture_compression_s3tc", "GL_EXT_draw_range_elements",
        "GL_ARB_vertex_program", "GL_ARB_fragment_program", "GL_ARB_vertex_buffer_object",
        "GL_EXT_stencil_two_side",
    };
    /* what would move the game onto a path glmt has nothing for */
    static const char *const withheld[] = {
        "GL_ARB_shader_objects", "GL_NV_", "GL_ATI_", "EXT_depth_bounds_test",
        "GL_EXT_texture3D", "GL_ARB_texture_non_power_of_two",
    };
    const char *extensions;
    GLint value[4] = {0};
    GLfloat color[4] = {0.25f, 0.5f, 0.75f, 1.0f};

    begin("idtech4: what is offered");
    extensions = (const char *)glmt_glGetString(GL_EXTENSIONS);
    for (size_t i = 0; i < sizeof(required) / sizeof(required[0]); i++) CHECK(strstr(extensions, required[i]) != NULL);
    for (size_t i = 0; i < sizeof(withheld) / sizeof(withheld[0]); i++) CHECK(strstr(extensions, withheld[i]) == NULL);
    CHECK(glmt_get_proc_address("glDrawRangeElementsEXT") == (void *)glmt_glDrawRangeElementsEXT);
    CHECK(glmt_get_proc_address("glCompressedTexImage2DARB") != NULL);
    CHECK(glmt_get_proc_address("glBindBufferARB") == (void *)glmt_glBindBufferARB);
    /* (the name Wine's own opengl32 asks a buffer's size by, for a 32-bit program's mapping) */
    CHECK(glmt_get_proc_address("glGetBufferParameteriv") != NULL);
    CHECK(glmt_get_proc_address("glTexImage3D") == NULL);
    CHECK(glmt_get_proc_address("glBlendEquationEXT") == NULL);

    glmt_glGetIntegerv(GL_MAX_TEXTURE_UNITS, value);
    CHECK_EQ(value[0], 8);
    glmt_glGetIntegerv(GL_MAX_TEXTURE_COORDS_ARB, value);
    CHECK_EQ(value[0], 8);
    glmt_glGetIntegerv(GL_MAX_TEXTURE_IMAGE_UNITS_ARB, value);
    CHECK_EQ(value[0], 8);
    glmt_glGetIntegerv(GL_NUM_COMPRESSED_TEXTURE_FORMATS, value);
    CHECK_EQ(value[0], 4);
    glmt_glGetIntegerv(GL_COMPRESSED_TEXTURE_FORMATS, value);
    CHECK_EQ(value[0], GL_COMPRESSED_RGB_S3TC_DXT1_EXT);
    CHECK_EQ(value[3], GL_COMPRESSED_RGBA_S3TC_DXT5_EXT);

    /* eight units of state, each with its own */
    glmt_glActiveTextureARB(GL_TEXTURE0 + 7);
    glmt_glClientActiveTextureARB(GL_TEXTURE0 + 7);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    glmt_glEnable(GL_TEXTURE_CUBE_MAP);
    glmt_glEnable(GL_TEXTURE_GEN_S + 2);
    CHECK(glmt_glIsEnabled(GL_TEXTURE_CUBE_MAP) && glmt_glIsEnabled(GL_TEXTURE_GEN_S + 2));
    glmt_glMatrixMode(GL_TEXTURE);
    glmt_glTranslatef(1.0f, 2.0f, 3.0f);
    glmt_glMatrixMode(GL_MODELVIEW);
    glmt_glActiveTextureARB(GL_TEXTURE0);
    CHECK(!glmt_glIsEnabled(GL_TEXTURE_CUBE_MAP) && !glmt_glIsEnabled(GL_TEXTURE_GEN_S + 2));
    CHECK(ctx->unit[7].cube_map && ctx->unit[7].texgen[2] && !ctx->unit[7].texgen[0]);
    glmt_glActiveTextureARB(GL_TEXTURE0 + 8);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_ENUM);
    glmt_glClientActiveTextureARB(GL_TEXTURE0 + 8);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_ENUM);

    /* the combine environment is taken without an error and kept */
    glmt_glActiveTextureARB(GL_TEXTURE0 + 1);
    glmt_glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_COMBINE);
    glmt_glTexEnvi(GL_TEXTURE_ENV, GL_COMBINE_RGB, GL_MODULATE);
    glmt_glTexEnvi(GL_TEXTURE_ENV, GL_SOURCE0_RGB, GL_PREVIOUS);
    glmt_glTexEnvi(GL_TEXTURE_ENV, GL_SOURCE0_RGB + 1, GL_TEXTURE);
    glmt_glTexEnvi(GL_TEXTURE_ENV, GL_OPERAND0_RGB + 1, GL_ONE_MINUS_SRC_COLOR);
    glmt_glTexEnvi(GL_TEXTURE_ENV, GL_COMBINE_ALPHA, GL_MODULATE);
    glmt_glTexEnvi(GL_TEXTURE_ENV, GL_SOURCE0_ALPHA, GL_PREVIOUS);
    glmt_glTexEnvi(GL_TEXTURE_ENV, GL_OPERAND0_ALPHA, GL_SRC_ALPHA);
    glmt_glTexEnvi(GL_TEXTURE_ENV, GL_RGB_SCALE, 1);
    glmt_glTexEnvi(GL_TEXTURE_ENV, GL_ALPHA_SCALE, 1);
    glmt_glTexEnvfv(GL_TEXTURE_ENV, GL_TEXTURE_ENV_COLOR, color);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    CHECK_EQ(ctx->unit[1].env_mode, GL_COMBINE);
    CHECK_EQ(ctx->unit[1].combine.mode[0], GL_MODULATE);
    CHECK_EQ(ctx->unit[1].combine.source[0][1], GL_TEXTURE);
    CHECK_EQ(ctx->unit[1].combine.operand[0][1], GL_ONE_MINUS_SRC_COLOR);
    CHECK_EQ(ctx->unit[1].combine.source[1][0], GL_PREVIOUS);
    CHECK_NEAR(ctx->unit[1].env_color[2], 0.75);
    CHECK_EQ(ctx->unit[0].env_mode, GL_MODULATE);
    glmt_glTexEnvi(GL_TEXTURE_ENV, GL_TEXTURE_ENV_MODE, GL_MODULATE);
    CHECK_EQ(ctx->unit[1].env_mode, GL_MODULATE);
    glmt_glActiveTextureARB(GL_TEXTURE0);

    /* cube maps are accepted, and nothing of them is kept yet */
    glmt_glBindTexture(GL_TEXTURE_CUBE_MAP, 9);
    glmt_glTexParameteri(GL_TEXTURE_CUBE_MAP, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);

    /* generic attributes are kept for the program path */
    glmt_glVertexAttribPointerARB(11, 3, GL_FLOAT, 0, sizeof(struct vertex), vertices[0].normal);
    glmt_glEnableVertexAttribArrayARB(11);
    CHECK(ctx->attrib[11].enabled && ctx->attrib[11].size == 3 && ctx->attrib[11].stride == (GLsizei)sizeof(struct vertex));
    CHECK(ctx->attrib[11].pointer == (const void *)vertices[0].normal);
    glmt_glDisableVertexAttribArrayARB(11);
    CHECK(!ctx->attrib[11].enabled);
    glmt_glEnableVertexAttribArrayARB(16);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_VALUE);
    glmt_glVertexAttribPointerARB(3, 5, GL_FLOAT, 0, 0, vertices);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_VALUE);
    end();
}

static void test_draws(void)
{
    const struct rec_draw *d;

    static const uint8_t white[4] = {255, 255, 255, 255};

    begin("idtech4: range draws");
    set_arrays();
    glmt_glBindTexture(GL_TEXTURE_2D, 1);
    glmt_glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, white);
    glmt_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glmt_glEnable(GL_TEXTURE_2D);
    /* a draw that names its vertices: 4 to 7 of an interleaved array */
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 4, 7, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 1);
    d = &rec->draws[0];
    CHECK_EQ(d->d.vertex_count, 4);
    CHECK_EQ(d->d.index_count, 6);
    CHECK_EQ(d->d.base_vertex, -4);
    CHECK_NEAR(((const float *)(d->arena + d->d.position))[0], 4.0);
    CHECK_NEAR(((const float *)(d->arena + d->d.position))[1], 8.0);
    CHECK_NEAR(((const float *)(d->arena + d->d.position))[4 * 3], 7.0);
    CHECK_EQ((d->arena + d->d.color)[0], 40);
    CHECK_EQ((d->arena + d->d.color)[4 * 3], 70);
    CHECK_NEAR(((const float *)(d->arena + d->d.texcoord[0]))[2], 5.0 / 8.0);
    CHECK_EQ(((const uint32_t *)(d->arena + d->d.index_offset))[5], 7);
    /* a range wider than the indices use is the game's right; one the wrong way round is an error */
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 0, 7, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 2);
    CHECK_EQ(rec->draws[1].d.vertex_count, 8);
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 7, 4, 6, GL_UNSIGNED_INT, quad);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_VALUE);
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 4, 7, 6, GL_FLOAT, quad);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_ENUM);

    /* under a program there is no draw path yet: counted and left out, by either call */
    glmt_glEnable(GL_VERTEX_PROGRAM_ARB);
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 4, 7, 6, GL_UNSIGNED_INT, quad);
    glmt_glDisable(GL_VERTEX_PROGRAM_ARB);
    glmt_glEnable(GL_FRAGMENT_PROGRAM_ARB);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glDisable(GL_FRAGMENT_PROGRAM_ARB);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 2);
    CHECK_EQ(ctx->program_draws, 2);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 3);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    /* (with GLMT_STATS=1 in the environment the statistics name the two draws left out) */
    glmt_swap_buffers(surface, 0);
    CHECK_EQ(ctx->program_draws, 2);
    end();
}

/* Uploads one compressed image as texture `name` and draws with it, so that it reaches the backend.
 * Returns the first texel as the backend got it. */
static const uint8_t *texel(GLuint name, GLenum format, int width, int height, const uint8_t *data, int bytes)
{
    static const uint8_t none[4];
    int before = rec->texture_count;

    glmt_glBindTexture(GL_TEXTURE_2D, name);
    glmt_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glmt_glCompressedTexImage2DARB(GL_TEXTURE_2D, 0, format, width, height, 0, bytes, data);
    glmt_glEnable(GL_TEXTURE_2D);
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 4, 7, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    if (rec->texture_count == before) return none;
    CHECK_EQ(rec->textures[rec->texture_count].width, width);
    CHECK_EQ(rec->textures[rec->texture_count].height, height);
    return rec->textures[rec->texture_count].first_pixel;
}

static void test_compressed(void)
{
    /* color blocks: two 5:6:5 colors, then two bits a texel, the first texel in the lowest bits.
     * red 0xF800 and blue 0x001F, red the larger: four colors. */
    static const uint8_t four_red[8] = {0x00, 0xF8, 0x1F, 0x00, 0x00, 0, 0, 0};
    static const uint8_t four_third[8] = {0x00, 0xF8, 0x1F, 0x00, 0x02, 0, 0, 0};
    /* blue first, the smaller: three colors and, for index 3, nothing */
    static const uint8_t three_half[8] = {0x1F, 0x00, 0x00, 0xF8, 0x02, 0, 0, 0};
    static const uint8_t three_clear[8] = {0x1F, 0x00, 0x00, 0xF8, 0x03, 0, 0, 0};
    uint8_t dxt3[16], dxt5[16], two_blocks[16];
    const uint8_t *p;

    begin("idtech4: compressed textures");
    set_arrays();
    p = texel(1, GL_COMPRESSED_RGB_S3TC_DXT1_EXT, 4, 4, four_red, 8);
    CHECK(p[0] == 255 && p[1] == 0 && p[2] == 0 && p[3] == 255);
    p = texel(2, GL_COMPRESSED_RGBA_S3TC_DXT1_EXT, 4, 4, four_third, 8);
    CHECK(p[0] == 170 && p[1] == 0 && p[2] == 85 && p[3] == 255);
    p = texel(3, GL_COMPRESSED_RGBA_S3TC_DXT1_EXT, 4, 4, three_half, 8);
    CHECK(p[0] == 127 && p[1] == 0 && p[2] == 127 && p[3] == 255);
    p = texel(4, GL_COMPRESSED_RGBA_S3TC_DXT1_EXT, 4, 4, three_clear, 8);
    CHECK(p[0] == 0 && p[1] == 0 && p[2] == 0 && p[3] == 0);
    /* the format without alpha has none to lose */
    p = texel(5, GL_COMPRESSED_RGB_S3TC_DXT1_EXT, 4, 4, three_clear, 8);
    CHECK(p[0] == 0 && p[3] == 255);

    /* DXT3: four bits of alpha a texel before the colors, which always are four */
    memset(dxt3, 0, sizeof(dxt3));
    dxt3[0] = 0x0A;
    memcpy(dxt3 + 8, three_half, 8);
    p = texel(6, GL_COMPRESSED_RGBA_S3TC_DXT3_EXT, 4, 4, dxt3, 16);
    /* blue first: two thirds blue and one third red, the alpha 10 of 15 */
    CHECK(p[0] == 85 && p[2] == 170 && p[3] == 170);

    /* DXT5: two alphas and three bits a texel. 200 and 60, the first larger: eight steps */
    memset(dxt5, 0, sizeof(dxt5));
    dxt5[0] = 200;
    dxt5[1] = 60;
    dxt5[2] = 0x02; /* texel 0 is step 2: (6 * 200 + 60) / 7 */
    memcpy(dxt5 + 8, four_red, 8);
    p = texel(7, GL_COMPRESSED_RGBA_S3TC_DXT5_EXT, 4, 4, dxt5, 16);
    CHECK(p[0] == 255 && p[3] == 180);
    /* 60 and 200, the first smaller: six steps, then 0 and 255 */
    dxt5[0] = 60;
    dxt5[1] = 200;
    dxt5[2] = 0x07;
    p = texel(8, GL_COMPRESSED_RGBA_S3TC_DXT5_EXT, 4, 4, dxt5, 16);
    CHECK_EQ(p[3], 255);
    dxt5[2] = 0x06;
    p = texel(9, GL_COMPRESSED_RGBA_S3TC_DXT5_EXT, 4, 4, dxt5, 16);
    CHECK_EQ(p[3], 0);

    /* sizes that are no multiple of four still come as whole blocks: 8x2 is two blocks, 1x1 one */
    memcpy(two_blocks, four_third, 8);
    memcpy(two_blocks + 8, four_red, 8);
    p = texel(10, GL_COMPRESSED_RGB_S3TC_DXT1_EXT, 8, 2, two_blocks, 16);
    CHECK(p[0] == 170 && p[2] == 85);
    p = texel(11, GL_COMPRESSED_RGB_S3TC_DXT1_EXT, 1, 1, four_red, 8);
    CHECK(p[0] == 255);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);

    /* a size that does not match the image, and a format that is none of the four */
    glmt_glCompressedTexImage2DARB(GL_TEXTURE_2D, 0, GL_COMPRESSED_RGB_S3TC_DXT1_EXT, 8, 8, 0, 8, four_red);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_VALUE);
    glmt_glCompressedTexImage2DARB(GL_TEXTURE_2D, 0, GL_RGBA8, 4, 4, 0, 8, four_red);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_ENUM);
    /* the application's unpack state is not the decoded image's, and is left as it was */
    glmt_glPixelStorei(GL_UNPACK_ROW_LENGTH, 64);
    p = texel(12, GL_COMPRESSED_RGB_S3TC_DXT1_EXT, 4, 4, four_red, 8);
    CHECK(p[0] == 255);
    CHECK_EQ(ctx->unpack_row_length, 64);
    /* a face of a cube map is taken and, for now, not kept */
    glmt_glCompressedTexImage2DARB(0x8515, 0, GL_COMPRESSED_RGB_S3TC_DXT1_EXT, 4, 4, 0, 8, four_red);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    end();
}

/* Buffer objects: the game sets its arrays as offsets into a buffer, and an index offset into
 * another. */
static void test_buffers(void)
{
    const struct rec_draw *d;
    GLuint names[2] = {0, 0};
    GLint value = -1;
    void *pointer = NULL;
    struct vertex *mapped;
    static const uint8_t white[4] = {255, 255, 255, 255};

    begin("idtech4: buffer objects");
    set_arrays();
    glmt_glBindTexture(GL_TEXTURE_2D, 1);
    glmt_glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, white);
    glmt_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glmt_glEnable(GL_TEXTURE_2D);

    glmt_glGenBuffersARB(2, names);
    CHECK(names[0] && names[1] && names[0] != names[1]);
    CHECK(glmt_glIsBufferARB(names[0]) && !glmt_glIsBufferARB(names[1] + 100));
    glmt_glBindBufferARB(GL_ARRAY_BUFFER, names[0]);
    glmt_glGetIntegerv(GL_ARRAY_BUFFER_BINDING, &value);
    CHECK_EQ(value, names[0]);
    glmt_glGetIntegerv(GL_ELEMENT_ARRAY_BUFFER_BINDING, &value);
    CHECK_EQ(value, 0);
    /* the eight vertices, 16 bytes into the buffer */
    glmt_glBufferDataARB(GL_ARRAY_BUFFER, 16 + sizeof(vertices), NULL, GL_STATIC_DRAW);
    glmt_glBufferSubDataARB(GL_ARRAY_BUFFER, 16, sizeof(vertices), vertices);
    glmt_glGetBufferParameterivARB(GL_ARRAY_BUFFER, GL_BUFFER_SIZE, &value);
    CHECK_EQ(value, 16 + sizeof(vertices));
    glmt_glGetBufferParameteriv(GL_ARRAY_BUFFER, GL_BUFFER_SIZE, &value);
    CHECK_EQ(value, 16 + sizeof(vertices));
    glmt_glVertexPointer(3, GL_FLOAT, sizeof(struct vertex), (const void *)(16 + offsetof(struct vertex, xyz)));
    glmt_glColorPointer(4, GL_UNSIGNED_BYTE, sizeof(struct vertex), (const void *)(16 + offsetof(struct vertex, color)));
    glmt_glTexCoordPointer(2, GL_FLOAT, sizeof(struct vertex), (const void *)(16 + offsetof(struct vertex, st)));
    /* (the vertex array's offset is 16 here; with the array at the buffer's start it is address 0) */
    glmt_glBindBufferARB(GL_ARRAY_BUFFER, 0);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);

    /* client indices, vertices from the buffer: the arrays keep the buffer they were set with */
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 4, 7, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 1);
    d = &rec->draws[0];
    CHECK_EQ(d->d.vertex_count, 4);
    CHECK_NEAR(((const float *)(d->arena + d->d.position))[0], 4.0);
    CHECK_NEAR(((const float *)(d->arena + d->d.position))[4 * 3 + 1], 14.0);
    CHECK_EQ((d->arena + d->d.color)[4 * 3], 70);
    CHECK_NEAR(((const float *)(d->arena + d->d.texcoord[0]))[2], 5.0 / 8.0);
    /* after the draw the arrays are offsets again */
    CHECK(ctx->vertex_array.pointer == (const void *)(16 + offsetof(struct vertex, xyz)));
    CHECK(ctx->unit[0].array.pointer == (const void *)(16 + offsetof(struct vertex, st)));

    /* indices from an element buffer, at offset 0: an address of 0 is no reason not to draw */
    glmt_glBindBufferARB(GL_ELEMENT_ARRAY_BUFFER, names[1]);
    glmt_glBufferDataARB(GL_ELEMENT_ARRAY_BUFFER, sizeof(quad), quad, GL_STATIC_DRAW);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, NULL);
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 4, 7, 3, GL_UNSIGNED_INT, (const void *)12);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 3);
    CHECK_EQ(rec->draws[1].d.index_count, 6);
    CHECK_EQ(rec->draws[1].d.vertex_count, 4);
    CHECK_EQ(((const uint32_t *)(rec->draws[2].arena + rec->draws[2].d.index_offset))[0], 4);
    CHECK_EQ(((const uint32_t *)(rec->draws[2].arena + rec->draws[2].d.index_offset))[2], 7);
    /* indices past the buffer's end, and vertices past theirs: left out, nothing read */
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, (const void *)4);
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 4, 8, 6, GL_UNSIGNED_INT, NULL);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 3);
    CHECK(ctx->vertex_array.pointer == (const void *)(16 + offsetof(struct vertex, xyz)));
    glmt_glBindBufferARB(GL_ELEMENT_ARRAY_BUFFER, 0);

    /* a mapped buffer is the buffer's own memory until the unmap */
    glmt_glBindBufferARB(GL_ARRAY_BUFFER, names[0]);
    mapped = (struct vertex *)((uint8_t *)glmt_glMapBufferARB(GL_ARRAY_BUFFER, GL_READ_WRITE) + 16);
    glmt_glGetBufferPointervARB(GL_ARRAY_BUFFER, GL_BUFFER_MAP_POINTER, &pointer);
    CHECK(pointer == (uint8_t *)mapped - 16);
    glmt_glGetBufferParameterivARB(GL_ARRAY_BUFFER, GL_BUFFER_MAPPED, &value);
    CHECK_EQ(value, 1);
    CHECK(glmt_glMapBufferARB(GL_ARRAY_BUFFER, GL_READ_WRITE) == NULL);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_OPERATION);
    mapped[4].xyz[0] = 44.0f;
    CHECK(glmt_glUnmapBufferARB(GL_ARRAY_BUFFER));
    CHECK(!glmt_glUnmapBufferARB(GL_ARRAY_BUFFER));
    CHECK_EQ(glmt_glGetError(), GL_INVALID_OPERATION);
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 4, 7, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 4);
    CHECK_NEAR(((const float *)(rec->draws[3].arena + rec->draws[3].d.position))[0], 44.0);

    /* the engine empties a stream buffer by giving it no size: draws from it are left out */
    glmt_glBufferDataARB(GL_ARRAY_BUFFER, 0, NULL, GL_STATIC_DRAW);
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 4, 7, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 4);
    /* writes outside a buffer, a target that is none, no buffer bound */
    glmt_glBufferSubDataARB(GL_ARRAY_BUFFER, 0, 4, vertices);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_VALUE);
    glmt_glBindBufferARB(0x1234, names[0]);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_ENUM);
    glmt_glBufferDataARB(GL_ELEMENT_ARRAY_BUFFER, 4, NULL, GL_STATIC_DRAW);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_OPERATION);
    /* a deleted buffer is unbound, and arrays set from client memory draw as ever */
    glmt_glDeleteBuffersARB(2, names);
    glmt_glGetIntegerv(GL_ARRAY_BUFFER_BINDING, &value);
    CHECK_EQ(value, 0);
    CHECK(!glmt_glIsBufferARB(names[0]));
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 4, 7, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 4); /* the arrays still name the deleted buffer */
    set_arrays();
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 4, 7, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 5);
    /* a name the game made up itself is taken too */
    glmt_glBindBufferARB(GL_ARRAY_BUFFER, 4000);
    CHECK(glmt_glIsBufferARB(4000));
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    end();
}

/* A draw under a vertex and a fragment program: the game's own packet. The programs are this
 * test's own. */
static const char pd_vp[] =
    "!!ARBvp1.0\n"
    "OPTION ARB_position_invariant;\n"
    "MOV result.texcoord[0], vertex.attrib[8];\n"
    "MOV result.texcoord[1], vertex.normal;\n"
    "MUL result.color, vertex.color, program.env[3];\n"
    "MOV result.texcoord[2], vertex.texcoord[1];\n"
    "END";
static const char pd_fp[] =
    "!!ARBfp1.0\n"
    "TEMP a, b;\n"
    "TEX a, fragment.texcoord[0], texture[0], CUBE;\n"
    "TEX b, fragment.texcoord[0], texture[2], 2D;\n"
    "MAD a, a, b, program.local[1];\n"
    "MUL result.color, a, fragment.color;\n"
    "END";

static void test_program_draw(void)
{
    static const float tint[4] = {0.5f, 0.25f, 1.0f, 1.0f}, add[4] = {0.1f, 0.2f, 0.3f, 0.4f};
    static const uint8_t pixel[4] = {10, 20, 30, 255};
    const struct rec_program_draw *d;
    const float *f;
    struct glmt_program *vp;

    begin("idtech4: a draw under a program");
    rec_enable_programs(rec);
    set_arrays();

    /* compiled when the game hands the program over */
    glmt_glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 5);
    glmt_glProgramStringARB(GL_VERTEX_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(pd_vp), pd_vp);
    CHECK_EQ(rec->program_count, 1);
    CHECK_EQ(rec->last_fragment, 0);
    CHECK(!strncmp(rec->last_function, "glmt_vp_", 8));
    glmt_glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, 6);
    glmt_glProgramStringARB(GL_FRAGMENT_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(pd_fp), pd_fp);
    CHECK_EQ(rec->program_count, 2);
    CHECK_EQ(rec->last_fragment, 1);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    glmt_glProgramEnvParameter4fvARB(GL_VERTEX_PROGRAM_ARB, 3, tint);
    glmt_glProgramLocalParameter4fvARB(GL_FRAGMENT_PROGRAM_ARB, 1, add);

    /* a cube map on unit 0 (six faces, two levels), a 2D texture on unit 2 */
    glmt_glBindTexture(GL_TEXTURE_CUBE_MAP, 31);
    for (int face = 0; face < 6; face++)
    {
        static const uint8_t four[16] = {1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16};
        glmt_glTexImage2D(GL_TEXTURE_CUBE_MAP_POSITIVE_X + (GLenum)face, 0, GL_RGBA8, 2, 2, 0, GL_RGBA, GL_UNSIGNED_BYTE, four);
        glmt_glTexImage2D(GL_TEXTURE_CUBE_MAP_POSITIVE_X + (GLenum)face, 1, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, four);
    }
    glmt_glTexParameteri(GL_TEXTURE_CUBE_MAP, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glmt_glActiveTextureARB(GL_TEXTURE0 + 2);
    glmt_glBindTexture(GL_TEXTURE_2D, 32);
    glmt_glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    glmt_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glmt_glActiveTextureARB(GL_TEXTURE0);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);

    /* the arrays: position and color from set_arrays, texture coordinates as attribute 8, a normal */
    glmt_glVertexAttribPointerARB(8, 2, GL_FLOAT, 0, sizeof(struct vertex), vertices[0].st);
    glmt_glEnableVertexAttribArrayARB(8);
    glmt_glNormalPointer(GL_FLOAT, sizeof(struct vertex), vertices[0].normal);
    glmt_glEnableClientState(GL_NORMAL_ARRAY);
    for (int i = 0; i < 8; i++) vertices[i].normal[2] = (float)(100 + i);
    glmt_glClientActiveTextureARB(GL_TEXTURE0 + 1);
    glmt_glMultiTexCoord2fARB(GL_TEXTURE0 + 1, 0.75f, 0.5f);
    glmt_glClientActiveTextureARB(GL_TEXTURE0);
    glmt_glEnable(GL_BLEND);
    glmt_glBlendFunc(GL_ONE, GL_ONE);
    glmt_glDepthFunc(GL_EQUAL);
    glmt_glEnable(GL_DEPTH_TEST);
    glmt_glDepthMask(0);

    glmt_glEnable(GL_VERTEX_PROGRAM_ARB);
    glmt_glEnable(GL_FRAGMENT_PROGRAM_ARB);
    glmt_glDrawRangeElementsEXT(GL_TRIANGLES, 4, 7, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 0);
    CHECK_EQ(rec->program_draw_count, 1);
    CHECK_EQ(ctx->program_draws, 0);
    d = &rec->program_draws[0];
    CHECK_EQ(d->d.vertex_program, 1);
    CHECK_EQ(d->d.fragment_program, 2);
    CHECK_EQ(d->d.vertex_count, 4);
    CHECK_EQ(d->d.index_count, 6);
    CHECK_EQ(d->d.base_vertex, -4);
    CHECK_EQ(((const uint32_t *)(d->arena + d->d.index_offset))[5], 7);
    /* the state of the moment: additive, depth equal without writes */
    CHECK(d->d.pipeline & GLMT_PIPE_BLEND);
    CHECK_EQ((d->d.pipeline >> GLMT_PIPE_SRC_SHIFT) & 15, GLMT_BLEND_ONE);
    CHECK_EQ(d->d.depth, GLMT_DEPTH_TEST | (GL_EQUAL - GL_NEVER) << GLMT_DEPTH_FUNC_SHIFT);
    CHECK_EQ(d->d.viewport[2], 640);
    /* position: three floats a vertex, the range's own */
    CHECK_EQ(d->d.attrib[0].format, GLMT_ATTRIB_FLOAT3);
    CHECK_EQ(d->d.attrib[0].stride, 12);
    f = (const float *)(d->arena + d->d.attrib[0].offset);
    CHECK_NEAR(f[0], 4.0);
    CHECK_NEAR(f[3 * 3 + 1], 14.0);
    /* the normal from glNormalPointer, the color as bytes that mean 0 to 1 */
    CHECK_EQ(d->d.attrib[2].format, GLMT_ATTRIB_FLOAT3);
    CHECK_NEAR(((const float *)(d->arena + d->d.attrib[2].offset))[2], 104.0);
    CHECK_EQ(d->d.attrib[3].format, GLMT_ATTRIB_UBYTE4_NORM);
    CHECK_EQ(d->d.attrib[3].stride, 4);
    CHECK_EQ((d->arena + d->d.attrib[3].offset)[0], 40);
    /* attribute 8 from its generic array; texcoord[1] has no array: its current value, once */
    CHECK_EQ(d->d.attrib[8].format, GLMT_ATTRIB_FLOAT2);
    CHECK_NEAR(((const float *)(d->arena + d->d.attrib[8].offset))[2], 5.0 / 8.0);
    CHECK_EQ(d->d.attrib[9].format, GLMT_ATTRIB_FLOAT4);
    CHECK_EQ(d->d.attrib[9].stride, 0);
    f = (const float *)(d->arena + d->d.attrib[9].offset);
    CHECK(f[0] == 0.75f && f[1] == 0.5f && f[2] == 0.0f && f[3] == 1.0f);
    /* what the vertex program does not read is not handed over */
    CHECK_EQ(d->d.attrib[1].format, GLMT_ATTRIB_NONE);
    CHECK_EQ(d->d.attrib[10].format, GLMT_ATTRIB_NONE);
    /* textures: the cube map made of its six faces, the 2D one, nothing on the unit between */
    CHECK_EQ(rec->cube_count, 1);
    CHECK_EQ(rec->last_cube_size, 2);
    CHECK_EQ(rec->last_cube_levels, 2);
    CHECK_EQ(rec->cube_uploads, 12);
    CHECK_EQ(d->d.target[0], GLMT_TARGET_CUBE);
    CHECK_EQ(d->d.texture[0], 1001);
    CHECK_EQ(d->d.target[2], GLMT_TARGET_2D);
    CHECK(d->d.texture[2] != 0 && d->d.texture[2] < 1000);
    CHECK_EQ(d->d.texture[1], 0);
    /* parameters: four rows of the mvp and program.env[3] for the vertex program, one local for the
     * fragment program */
    vp = glmt_program_lookup(ctx->share, 5);
    CHECK(vp && vp->arb->slot_count == 5);
    f = (const float *)(d->arena + d->d.vertex_params);
    CHECK(f[0] == 1.0f && f[5] == 1.0f && f[10] == 1.0f && f[15] == 1.0f);
    CHECK(f[16] == 0.5f && f[17] == 0.25f);
    f = (const float *)(d->arena + d->d.fragment_params);
    CHECK(f[0] == 0.1f && f[3] == 0.4f);

    /* a second draw makes no texture anew; a vertex program alone goes with fragment function 0 */
    glmt_glDisable(GL_FRAGMENT_PROGRAM_ARB);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->program_draw_count, 2);
    CHECK_EQ(rec->cube_count, 1);
    CHECK_EQ(rec->program_draws[1].d.fragment_program, 0);
    CHECK_EQ(rec->program_draws[1].d.fragment_params, GLMT_NO_OFFSET);
    CHECK_EQ(rec->program_draws[1].d.vertex_count, 4);

    /* what has no path is left out and counted: a fragment program without a vertex program, a
     * program the backend refused, an attribute of a type glmt does not hand over */
    glmt_glDisable(GL_VERTEX_PROGRAM_ARB);
    glmt_glEnable(GL_FRAGMENT_PROGRAM_ARB);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    CHECK_EQ(ctx->program_draws, 1);
    glmt_glEnable(GL_VERTEX_PROGRAM_ARB);
    glmt_glVertexAttribPointerARB(8, 2, GL_SHORT, 0, sizeof(struct vertex), vertices[0].st);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    CHECK_EQ(ctx->program_draws, 2);
    glmt_glVertexAttribPointerARB(8, 2, GL_FLOAT, 0, sizeof(struct vertex), vertices[0].st);
    rec->refuse_programs = 1;
    glmt_glProgramStringARB(GL_FRAGMENT_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(pd_fp), pd_fp);
    CHECK_EQ(rec->programs_destroyed, 1);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    CHECK_EQ(ctx->program_draws, 3);
    glmt_glFinish();
    CHECK_EQ(rec->program_draw_count, 2);
    CHECK_EQ(rec->draw_count, 0);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    end();
}

/* The sky: a cube map on unit 0 with no program on. And the texture matrix of a fixed-function stage. */
static void test_fixed_stages(void)
{
    static const float directions[8][3] = {{0}, {0}, {0}, {0}, {1, 2, 3}, {4, 5, 6}, {7, 8, 9}, {10, 11, 12}};
    static const float scroll[16] = {0.5f, 0, 0, 0, 0, 2.0f, 0, 0, 0, 0, 1, 0, 0.25f, -1.0f, 0, 1};
    static const uint8_t pixel[4] = {10, 20, 30, 255};
    const struct rec_program_draw *d;
    const float *f;

    begin("idtech4: the sky and the texture matrix");
    rec_enable_programs(rec);
    set_arrays();
    glmt_glBindTexture(GL_TEXTURE_CUBE_MAP, 41);
    for (int face = 0; face < 6; face++)
        glmt_glTexImage2D(GL_TEXTURE_CUBE_MAP_POSITIVE_X + (GLenum)face, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    glmt_glTexParameteri(GL_TEXTURE_CUBE_MAP, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glmt_glBindTexture(GL_TEXTURE_2D, 42);
    glmt_glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
    glmt_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);

    /* the sky as the game draws it: 2D off, the cube map on, directions of three floats, a color */
    glmt_glDisable(GL_TEXTURE_2D);
    glmt_glEnable(GL_TEXTURE_CUBE_MAP);
    glmt_glDisableClientState(GL_COLOR_ARRAY);
    glmt_glColor4f(0.5f, 0.25f, 1.0f, 1.0f);
    glmt_glTexCoordPointer(3, GL_FLOAT, 0, directions);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 0);
    CHECK_EQ(rec->program_draw_count, 1);
    CHECK_EQ(ctx->program_draws, 0);
    CHECK_EQ(rec->program_count, 2); /* glmt's own two programs, made at the first such draw */
    d = &rec->program_draws[0];
    CHECK(d->d.vertex_program != 0 && d->d.fragment_program != 0);
    CHECK_EQ(d->d.target[0], GLMT_TARGET_CUBE);
    CHECK(d->d.texture[0] != 0);
    CHECK_EQ(d->d.attrib[8].format, GLMT_ATTRIB_FLOAT3);
    f = (const float *)(d->arena + d->d.attrib[8].offset);
    CHECK(f[0] == 1.0f && f[2] == 3.0f && f[9] == 10.0f);
    /* the color has no array: the current one, once */
    CHECK_EQ(d->d.attrib[3].format, GLMT_ATTRIB_FLOAT4);
    f = (const float *)(d->arena + d->d.attrib[3].offset);
    CHECK(f[0] == 0.5f && f[1] == 0.25f && f[2] == 1.0f);
    /* the game's own program state is as it was: off, nothing bound */
    CHECK(!ctx->vertex_program && !ctx->fragment_program);
    CHECK_EQ(ctx->bound_program[0], 0);
    CHECK_EQ(ctx->bound_program[1], 0);
    /* a second sky draw makes no program */
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->program_count, 2);
    CHECK_EQ(rec->program_draw_count, 2);

    /* a fixed-function stage with a texture matrix: s' = 0.5 s + 0.25, t' = 2 t - 1 */
    glmt_glDisable(GL_TEXTURE_CUBE_MAP);
    glmt_glEnable(GL_TEXTURE_2D);
    glmt_glTexCoordPointer(2, GL_FLOAT, sizeof(struct vertex), vertices[0].st);
    glmt_glMatrixMode(GL_TEXTURE);
    glmt_glLoadMatrixf(scroll);
    glmt_glMatrixMode(GL_MODELVIEW);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glMatrixMode(GL_TEXTURE);
    glmt_glLoadIdentity();
    glmt_glMatrixMode(GL_MODELVIEW);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 2);
    f = (const float *)(rec->draws[0].arena + rec->draws[0].d.texcoord[0]);
    CHECK_NEAR(f[0], 0.5 * 4.0 / 8.0 + 0.25); /* vertex 4 is the range's first */
    CHECK_NEAR(f[1], 1.0);
    CHECK_NEAR(f[6], 0.5 * 7.0 / 8.0 + 0.25);
    f = (const float *)(rec->draws[1].arena + rec->draws[1].d.texcoord[0]);
    CHECK_NEAR(f[0], 4.0 / 8.0);
    CHECK_NEAR(f[1], 1.0);

    /* generated coordinates: what the game sets is kept; a draw with them on is still drawn (with
     * the array's coordinates, and a line in the log that names the unit and the mode) */
    glmt_glActiveTextureARB(GL_TEXTURE0 + 1);
    glmt_glTexGeni(GL_S, GL_TEXTURE_GEN_MODE, GL_OBJECT_LINEAR);
    glmt_glTexGenf(GL_T, GL_TEXTURE_GEN_MODE, (GLfloat)GL_OBJECT_LINEAR);
    glmt_glTexGenfv(GL_S, GL_OBJECT_PLANE, scroll + 12);
    glmt_glActiveTextureARB(GL_TEXTURE0);
    CHECK_EQ(ctx->unit[1].texgen_mode[0], GL_OBJECT_LINEAR);
    CHECK_EQ(ctx->unit[1].texgen_mode[1], GL_OBJECT_LINEAR);
    CHECK_EQ(ctx->unit[0].texgen_mode[0], 0);
    CHECK(ctx->unit[1].texgen_plane[0][0] == 0.25f && ctx->unit[1].texgen_plane[0][3] == 1.0f);
    glmt_glTexGeni(GL_TEXTURE_2D, GL_TEXTURE_GEN_MODE, GL_OBJECT_LINEAR);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_ENUM);
    glmt_glEnable(GL_TEXTURE_GEN_S);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glDisable(GL_TEXTURE_GEN_S);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 3);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    end();
}

/* The passes of one light, as an id Tech 4 renderer makes them when it lights per light: shadow
 * volumes into the stencil buffer under a vertex program alone, then the surfaces under a program
 * pair where the stencil says they are lit. The programs are this test's own. */
static const char volume_vp[] =
    "!!ARBvp1.0\n"
    "# a vertex with w 0 is pushed away from the light in program.env[4], one with w 1 stays\n"
    "TEMP away;\n"
    "SUB away, vertex.position, program.env[4];\n"
    "MAD away, away.wwww, program.env[4], away;\n"
    "DP4 result.position.x, away, state.matrix.mvp.row[0];\n"
    "DP4 result.position.y, away, state.matrix.mvp.row[1];\n"
    "DP4 result.position.z, away, state.matrix.mvp.row[2];\n"
    "DP4 result.position.w, away, state.matrix.mvp.row[3];\n"
    "END";

static void test_light_passes(void)
{
    static const float light[4] = {10.0f, 20.0f, 30.0f, 1.0f};
    static const float volume[8][4] = {{0}, {0}, {0}, {0}, {1, 2, 3, 1}, {4, 5, 6, 1}, {1, 2, 3, 0}, {4, 5, 6, 0}};
    static const uint8_t pixel[4] = {10, 20, 30, 255};
    const struct rec_program_draw *d;
    const float *f;

    begin("idtech4: a light's passes");
    rec_enable_programs(rec);
    set_arrays();
    glmt_glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 9);
    glmt_glProgramStringARB(GL_VERTEX_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(volume_vp), volume_vp);
    glmt_glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 5);
    glmt_glProgramStringARB(GL_VERTEX_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(pd_vp), pd_vp);
    glmt_glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, 6);
    glmt_glProgramStringARB(GL_FRAGMENT_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(pd_fp), pd_fp);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    glmt_glBindTexture(GL_TEXTURE_2D, 51);
    glmt_glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixel);

    /* the frame's clear sets the stencil buffer to the middle of its range */
    glmt_glClearStencil(128);
    glmt_glStencilMask(255);
    glmt_glClear(GL_STENCIL_BUFFER_BIT);
    glmt_glFinish();
    CHECK_EQ(rec->clear_count, 1);
    CHECK_EQ(rec->clears[0].stencil, 128);
    CHECK_EQ(rec->clears[0].stencil_mask, 255);

    /* the volume: no color, no depth write, depth LESS, the stencil counted up where the depth test
     * fails on back faces and down on front faces, positions of four components */
    glmt_glProgramEnvParameter4fvARB(GL_VERTEX_PROGRAM_ARB, 4, light);
    glmt_glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 9);
    glmt_glEnable(GL_VERTEX_PROGRAM_ARB);
    glmt_glDisableClientState(GL_COLOR_ARRAY);
    glmt_glDisableClientState(GL_TEXTURE_COORD_ARRAY);
    glmt_glVertexPointer(4, GL_FLOAT, 0, volume);
    glmt_glColorMask(GL_FALSE, GL_FALSE, GL_FALSE, GL_FALSE);
    glmt_glDepthMask(GL_FALSE);
    glmt_glEnable(GL_DEPTH_TEST);
    glmt_glDepthFunc(GL_LESS);
    glmt_glEnable(GL_STENCIL_TEST);
    glmt_glStencilFunc(GL_ALWAYS, 1, 255);
    glmt_glEnable(GL_POLYGON_OFFSET_FILL);
    glmt_glPolygonOffset(0.0f, 1.0f);
    glmt_glEnable(GL_CULL_FACE);
    glmt_glCullFace(GL_FRONT);
    glmt_glStencilOp(GL_KEEP, GL_INCR, GL_KEEP);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glCullFace(GL_BACK);
    glmt_glStencilOp(GL_KEEP, GL_DECR, GL_KEEP);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(ctx->program_draws, 0);
    CHECK_EQ(rec->program_draw_count, 2);
    d = &rec->program_draws[0];
    CHECK(d->d.vertex_program != 0);
    CHECK_EQ(d->d.fragment_program, 0);
    CHECK_EQ((d->d.pipeline >> GLMT_PIPE_MASK_SHIFT) & 15, 0);
    CHECK_EQ(d->d.depth, GLMT_DEPTH_TEST | (GL_LESS - GL_NEVER) << GLMT_DEPTH_FUNC_SHIFT);
    CHECK(d->d.stencil & GLMT_STENCIL_TEST);
    CHECK_EQ((d->d.stencil >> GLMT_STENCIL_FUNC_SHIFT) & 7, GL_ALWAYS - GL_NEVER);
    CHECK_EQ((d->d.stencil >> GLMT_STENCIL_SFAIL_SHIFT) & 7, GLMT_STENCIL_OP_KEEP);
    CHECK_EQ((d->d.stencil >> GLMT_STENCIL_ZFAIL_SHIFT) & 7, GLMT_STENCIL_OP_INCR);
    CHECK_EQ((d->d.stencil >> GLMT_STENCIL_ZPASS_SHIFT) & 7, GLMT_STENCIL_OP_KEEP);
    CHECK_EQ((d->d.stencil >> GLMT_STENCIL_WRITE_MASK_SHIFT) & 255, 255);
    CHECK((d->d.raster & (GLMT_RASTER_CULL_FRONT | GLMT_RASTER_CULL_BACK)) == GLMT_RASTER_CULL_FRONT);
    CHECK(d->d.raster & GLMT_RASTER_DEPTH_BIAS);
    CHECK_NEAR(d->d.depth_bias_units, 1.0);
    CHECK_EQ(d->d.attrib[0].format, GLMT_ATTRIB_FLOAT4);
    CHECK_EQ(d->d.attrib[0].stride, 16);
    f = (const float *)(d->arena + d->d.attrib[0].offset);
    CHECK(f[3] == 1.0f && f[2 * 4 + 3] == 0.0f && f[3 * 4] == 4.0f);
    /* the light's place is in the vertex function's parameters */
    CHECK(d->d.vertex_params != GLMT_NO_OFFSET);
    d = &rec->program_draws[1];
    CHECK_EQ((d->d.stencil >> GLMT_STENCIL_ZFAIL_SHIFT) & 7, GLMT_STENCIL_OP_DECR);
    CHECK((d->d.raster & (GLMT_RASTER_CULL_FRONT | GLMT_RASTER_CULL_BACK)) == GLMT_RASTER_CULL_BACK);

    /* the lit surfaces: added to the color where the stencil is at or above its middle, depth EQUAL */
    glmt_glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 5);
    glmt_glEnable(GL_FRAGMENT_PROGRAM_ARB);
    glmt_glVertexPointer(3, GL_FLOAT, sizeof(struct vertex), vertices[0].xyz);
    glmt_glEnableClientState(GL_COLOR_ARRAY);
    glmt_glVertexAttribPointerARB(8, 2, GL_FLOAT, 0, sizeof(struct vertex), vertices[0].st);
    glmt_glEnableVertexAttribArrayARB(8);
    glmt_glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
    glmt_glDisable(GL_POLYGON_OFFSET_FILL);
    glmt_glStencilFunc(GL_GEQUAL, 128, 255);
    glmt_glStencilOp(GL_KEEP, GL_KEEP, GL_KEEP);
    glmt_glDepthFunc(GL_EQUAL);
    glmt_glEnable(GL_BLEND);
    glmt_glBlendFunc(GL_ONE, GL_ONE);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->program_draw_count, 3);
    d = &rec->program_draws[2];
    CHECK(d->d.fragment_program != 0);
    CHECK_EQ((d->d.pipeline >> GLMT_PIPE_MASK_SHIFT) & 15, 15);
    CHECK(d->d.stencil & GLMT_STENCIL_TEST);
    CHECK_EQ((d->d.stencil >> GLMT_STENCIL_FUNC_SHIFT) & 7, GL_GEQUAL - GL_NEVER);
    CHECK_EQ((d->d.stencil >> GLMT_STENCIL_READ_MASK_SHIFT) & 255, 255);
    CHECK_EQ(d->d.stencil_ref, 128);
    CHECK_EQ((d->d.stencil >> GLMT_STENCIL_ZFAIL_SHIFT) & 7, GLMT_STENCIL_OP_KEEP);
    CHECK_EQ(d->d.depth, GLMT_DEPTH_TEST | (GL_EQUAL - GL_NEVER) << GLMT_DEPTH_FUNC_SHIFT);
    CHECK(!(d->d.raster & GLMT_RASTER_DEPTH_BIAS));
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    end();
}

/* The game's screenshot reads the whole frame back: the frame after it is traced, one frame long. */
static void test_screenshot_trace(void)
{
    static uint8_t pixels[640 * 480 * 3];

    begin("idtech4: a screenshot gets a frame traced");
    glmt_glReadPixels(10, 10, 4, 4, GL_RGB, GL_UNSIGNED_BYTE, pixels); /* a part of the frame: no sign */
    glmt_swap_buffers(surface, 0);
    CHECK(!glmt_trace);
    glmt_glReadPixels(0, 0, 640, 480, GL_RGB, GL_UNSIGNED_BYTE, pixels);
    CHECK(!glmt_trace); /* (not the frame the read-back is in: that one is half over) */
    glmt_swap_buffers(surface, 0);
    CHECK(glmt_trace);
    glmt_glReadPixels(0, 0, 640, 480, GL_RGB, GL_UNSIGNED_BYTE, pixels); /* while one is traced: no second */
    glmt_swap_buffers(surface, 0);
    CHECK(!glmt_trace);
    glmt_swap_buffers(surface, 0);
    CHECK(!glmt_trace);
    end();
}

/* The frame so far into a texture, as the game does for its screen effects. The record backend's
 * frame reads as red x, green y, blue 7. */
static void test_frame_copy(void)
{
    const struct rec_texture *t;

    begin("idtech4: the frame into a texture");
    set_arrays();
    glmt_glBindTexture(GL_TEXTURE_2D, 61);
    glmt_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    /* defined larger than the frame (the next power of two): the frame's part is copied */
    glmt_glCopyTexImage2D(GL_TEXTURE_2D, 0, GL_RGB8, 0, 0, 1024, 512, 0);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    glmt_glEnable(GL_TEXTURE_2D);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->texture_count, 1);
    t = &rec->textures[rec->texture_count];
    CHECK_EQ(t->width, 1024);
    CHECK_EQ(t->height, 512);
    CHECK_EQ(t->upload_width, 1024);
    CHECK(t->first_pixel[0] == 0 && t->first_pixel[1] == 0 && t->first_pixel[2] == 7 && t->first_pixel[3] == 255);
    /* refreshed with a part of the frame, to a place in the texture */
    glmt_glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 4, 8, 100, 50, 16, 16);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    CHECK_EQ(t->x, 4);
    CHECK_EQ(t->y, 8);
    CHECK_EQ(t->upload_width, 16);
    CHECK_EQ(t->upload_height, 16);
    CHECK(t->first_pixel[0] == 100 && t->first_pixel[1] == 50 && t->first_pixel[2] == 7 && t->first_pixel[3] == 255);
    /* a rectangle that reaches past the frame's edge is cut to the frame (640 by 480) */
    glmt_glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 630, 470, 64, 64);
    CHECK_EQ(t->upload_width, 10);
    CHECK_EQ(t->upload_height, 10);
    CHECK(t->first_pixel[0] == (630 & 255) && t->first_pixel[1] == (470 & 255));
    /* one that lies outside altogether copies nothing, and is no error */
    glmt_glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 700, 0, 8, 8);
    CHECK_EQ(t->upload_width, 10);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    end();
}

/* GL_EXT_stencil_two_side: the stencil state of back faces is its own while the test is two-sided,
 * and a draw carries both keys. */
static void test_two_sided_stencil(void)
{
    const struct rec_draw *d;

    begin("idtech4: two-sided stencil");
    CHECK(strstr((const char *)glmt_glGetString(GL_EXTENSIONS), "GL_EXT_stencil_two_side") != NULL);
    set_arrays();
    glmt_glEnable(GL_STENCIL_TEST);
    glmt_glStencilFunc(GL_ALWAYS, 1, 255);
    glmt_glStencilOp(GL_KEEP, GL_DECR, GL_KEEP);
    /* one-sided: one key */
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    /* two-sided: the back's state is written while the back is the active face */
    glmt_glEnable(GL_STENCIL_TEST_TWO_SIDE_EXT);
    glmt_glActiveStencilFaceEXT(GL_BACK);
    glmt_glStencilFunc(GL_ALWAYS, 3, 127);
    glmt_glStencilOp(GL_KEEP, GL_INCR, GL_KEEP);
    glmt_glStencilMask(15);
    glmt_glActiveStencilFaceEXT(GL_FRONT);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    /* the test one-sided again: the front's state for both faces, the back's kept */
    glmt_glDisable(GL_STENCIL_TEST_TWO_SIDE_EXT);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glEnable(GL_STENCIL_TEST_TWO_SIDE_EXT);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glActiveStencilFaceEXT(GL_LEFT);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_ENUM);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 4);
    d = &rec->draws[0];
    CHECK(d->d.stencil & GLMT_STENCIL_TEST);
    CHECK_EQ(d->d.stencil_back, 0);
    d = &rec->draws[1];
    CHECK_EQ(d->d.stencil, rec->draws[0].d.stencil);
    CHECK_EQ((d->d.stencil >> GLMT_STENCIL_ZFAIL_SHIFT) & 7, GLMT_STENCIL_OP_DECR);
    CHECK_EQ(d->d.stencil_ref, 1);
    CHECK(d->d.stencil_back & GLMT_STENCIL_TEST);
    CHECK_EQ((d->d.stencil_back >> GLMT_STENCIL_FUNC_SHIFT) & 7, GL_ALWAYS - GL_NEVER);
    CHECK_EQ((d->d.stencil_back >> GLMT_STENCIL_ZFAIL_SHIFT) & 7, GLMT_STENCIL_OP_INCR);
    CHECK_EQ((d->d.stencil_back >> GLMT_STENCIL_READ_MASK_SHIFT) & 255, 127);
    CHECK_EQ((d->d.stencil_back >> GLMT_STENCIL_WRITE_MASK_SHIFT) & 255, 15);
    CHECK_EQ(d->d.stencil_back_ref, 3);
    CHECK_EQ((d->d.stencil >> GLMT_STENCIL_WRITE_MASK_SHIFT) & 255, 255);
    CHECK_EQ(rec->draws[2].d.stencil_back, 0);
    CHECK_EQ(rec->draws[2].d.stencil, rec->draws[0].d.stencil);
    CHECK_EQ(rec->draws[3].d.stencil_back, rec->draws[1].d.stencil_back);
    end();
}

/* The same with a backend that copies on the GPU: no read-back, no upload, and the copy is made
 * after the draws before it. */
static void test_frame_copy_gpu(void)
{
    begin("idtech4: the frame into a texture, on the GPU");
    rec_enable_frame_copy(rec);
    set_arrays();
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad); /* (still with the front end) */
    glmt_glBindTexture(GL_TEXTURE_2D, 62);
    glmt_glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glmt_glCopyTexImage2D(GL_TEXTURE_2D, 0, GL_RGB8, 0, 0, 1024, 512, 0);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    CHECK_EQ(rec->targets, 1);
    CHECK_EQ(rec->copies, 1);
    CHECK_EQ(rec->last_copy.draws_before, 1);
    CHECK_EQ(rec->textures[rec->last_copy.texture].width, 1024);
    CHECK_EQ(rec->textures[rec->last_copy.texture].height, 512);
    CHECK_EQ(rec->textures[rec->last_copy.texture].uploads, 0);
    /* the frame's part of the rectangle (640 by 480), and the rest cleared */
    CHECK(rec->last_copy.width == 640 && rec->last_copy.height == 480 && rec->last_copy.clear == 1);
    CHECK(rec->last_copy.xoffset == 0 && rec->last_copy.yoffset == 0 && rec->last_copy.x == 0 && rec->last_copy.y == 0);
    /* a draw samples it: the texture is the target, nothing is made anew */
    glmt_glEnable(GL_TEXTURE_2D);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, quad);
    glmt_glFinish();
    CHECK_EQ(rec->texture_count, 1);
    CHECK_EQ(rec->draws[1].d.texture[0], rec->last_copy.texture);
    /* the refresh: the same texture, no clear, after the two draws */
    glmt_glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, 640, 480);
    CHECK_EQ(rec->targets, 1);
    CHECK_EQ(rec->copies, 2);
    CHECK(rec->last_copy.clear == 0 && rec->last_copy.draws_before == 2);
    /* cut at the frame's edge, and at the texture's */
    glmt_glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 4, 8, 630, 470, 64, 64);
    CHECK(rec->last_copy.width == 10 && rec->last_copy.height == 10 && rec->last_copy.xoffset == 4 && rec->last_copy.yoffset == 8);
    glmt_glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 1000, 500, 0, 0, 64, 64);
    CHECK(rec->last_copy.width == 24 && rec->last_copy.height == 12);
    /* outside the frame: nothing */
    glmt_glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 700, 0, 8, 8);
    CHECK_EQ(rec->copies, 4);
    /* defined anew at another size: a new target; at the same size: the same one */
    glmt_glCopyTexImage2D(GL_TEXTURE_2D, 0, GL_RGB8, 0, 0, 1024, 512, 0);
    CHECK_EQ(rec->targets, 1);
    glmt_glCopyTexImage2D(GL_TEXTURE_2D, 0, GL_RGB8, 0, 0, 2048, 1024, 0);
    CHECK_EQ(rec->targets, 2);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    /* a texture allocated without pixels and then copied into (how the engine makes the texture
     * of a frame copy): a target of the allocated size, cleared, no read-back and no upload */
    CHECK_EQ(rec->copies, 6);
    glmt_glBindTexture(GL_TEXTURE_2D, 63);
    glmt_glTexImage2D(GL_TEXTURE_2D, 0, GL_RGB8, 512, 256, 0, GL_RGB, GL_UNSIGNED_BYTE, NULL);
    glmt_glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 16, 32, 512, 256);
    CHECK_EQ(rec->targets, 3);
    CHECK_EQ(rec->copies, 7);
    CHECK_EQ(rec->textures[rec->last_copy.texture].width, 512);
    CHECK_EQ(rec->textures[rec->last_copy.texture].height, 256);
    CHECK_EQ(rec->textures[rec->last_copy.texture].uploads, 0);
    CHECK(rec->last_copy.clear == 1 && rec->last_copy.x == 16 && rec->last_copy.y == 32 && rec->last_copy.width == 512);
    /* the next frame's copy: the same target, no clear */
    glmt_glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 16, 32, 512, 256);
    CHECK_EQ(rec->targets, 3);
    CHECK(rec->last_copy.clear == 0);
    /* allocated with a block of zeros (the engine's way when the frame's size is no power of
     * two): a target too */
    {
        static const unsigned char zeros[8 * 8 * 4] = {0};

        glmt_glBindTexture(GL_TEXTURE_2D, 65);
        glmt_glTexImage2D(GL_TEXTURE_2D, 0, GL_RGB8, 8, 8, 0, GL_RGBA, GL_UNSIGNED_BYTE, zeros);
        glmt_glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, 8, 8);
        CHECK_EQ(rec->targets, 4);
        CHECK(rec->last_copy.clear == 1 && rec->last_copy.width == 8);
        CHECK_EQ(rec->textures[rec->last_copy.texture].uploads, 0);
    }
    /* a texture that was given pixels keeps them: the copy is read back and written into it */
    {
        static const unsigned char texel[4 * 4 * 4] = {0, 0, 0, 255, 9};
        int copies = rec->copies;

        glmt_glBindTexture(GL_TEXTURE_2D, 64);
        glmt_glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 4, 4, 0, GL_RGBA, GL_UNSIGNED_BYTE, texel);
        glmt_glCopyTexSubImage2D(GL_TEXTURE_2D, 0, 0, 0, 0, 0, 4, 4);
        CHECK_EQ(rec->copies, copies);
        CHECK_EQ(rec->targets, 4);
    }
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    end();
}

/* GLMT_SHOT: a frame of glmt's own surface as a file, when a file asks for it. */
static void test_shot(void)
{
    char prefix[64], trigger[80], name[96];
    uint8_t header[54], pixel[3];
    FILE *file;

    begin("shot");
    /* (in the temporary folder: the build folder is the Makefile's BUILD, which need not be
     * "build" and need not exist where the test is run from) */
    {
        const char *tmp = getenv("TMPDIR");

        snprintf(prefix, sizeof(prefix), "%s/glmt-test-shot-%d", tmp && *tmp ? tmp : "/tmp", (int)getpid());
    }
    snprintf(trigger, sizeof(trigger), "%s.now", prefix);
    snprintf(name, sizeof(name), "%s-17.bmp", prefix);
    glmt_shot_prefix(prefix);
    for (int i = 0; i < 16; i++) glmt_swap_buffers(surface, 0); /* nothing asked for: nothing written */
    CHECK(access(name, F_OK) != 0);
    CHECK((file = fopen(trigger, "w")) != NULL);
    if (file) fclose(file);
    glmt_swap_buffers(surface, 0); /* frame 17: looked for at every 16th swap */
    CHECK(access(trigger, F_OK) != 0);
    CHECK((file = fopen(name, "rb")) != NULL);
    if (file)
    {
        CHECK_EQ(fread(header, 1, sizeof(header), file), sizeof(header));
        CHECK(header[0] == 'B' && header[1] == 'M' && header[28] == 24);
        CHECK_EQ(header[18] | header[19] << 8, 640);
        CHECK_EQ(header[22] | header[23] << 8, 480);
        /* the record backend's pixel (x, y) is red x, green y, blue 7: pixel (5, 3), stored blue first */
        fseek(file, (long)sizeof(header) + 3 * 640 * 3 + 5 * 3, SEEK_SET);
        CHECK_EQ(fread(pixel, 1, 3, file), 3);
        CHECK(pixel[0] == 7 && pixel[1] == 3 && pixel[2] == 5);
        fseek(file, 0, SEEK_END);
        CHECK_EQ(ftell(file), 54 + 640 * 480 * 3);
        fclose(file);
    }
    remove(name);
    glmt_shot_prefix(NULL);
    end();
}

void test_idtech4(void)
{
    test_offer();
    test_draws();
    test_compressed();
    test_buffers();
    test_program_draw();
    test_fixed_stages();
    test_light_passes();
    test_screenshot_trace();
    test_frame_copy();
    test_two_sided_stencil();
    test_frame_copy_gpu();
    test_shot();
}
