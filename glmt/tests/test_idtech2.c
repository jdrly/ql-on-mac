/* What Quake II asks of glmt that Quake Live does not (src/game.c, the idtech2 row): images on
 * texture name 0, the texture matrix, and thousands of vertices between glBegin and glEnd. The first
 * two are given by the program's name, and each is checked both ways: there for quake2.exe and
 * Q2PRO, and as it always was for Quake Live. */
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
    glmt_set_program_name(NULL);
    glmt_game_select();
}

static const float *texcoords_of(const struct rec_draw *draw, int unit)
{
    return (const float *)(draw->arena + draw->d.texcoord[unit]);
}

static void quad(void)
{
    glmt_glBegin(GL_QUADS);
    glmt_glTexCoord2f(0, 0);
    glmt_glVertex2f(0, 0);
    glmt_glTexCoord2f(1, 0);
    glmt_glVertex2f(1, 0);
    glmt_glTexCoord2f(1, 1);
    glmt_glVertex2f(1, 1);
    glmt_glTexCoord2f(0, 1);
    glmt_glVertex2f(0, 1);
    glmt_glEnd();
}

/* Quake II's cinematics (ref_gl/gl_draw.c, Draw_StretchRaw): GL_Bind(0), a 256x256 glTexImage2D
 * with internal format 3, two filters, a quad; every frame of the video again. */
static void cinematic_frame(uint8_t value)
{
    static uint8_t image[256 * 256 * 4];

    memset(image, value, sizeof(image));
    glmt_glBindTexture(GL_TEXTURE_2D, 0);
    glmt_glTexImage2D(GL_TEXTURE_2D, 0, 3, 256, 256, 0, GL_RGBA, GL_UNSIGNED_BYTE, image);
    glmt_glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_LINEAR);
    glmt_glTexParameterf(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    quad();
}

static void texture_zero(const char *program, bool has_images)
{
    begin_as(has_images ? "texture name 0 with images" : "texture name 0 without images", program);
    glmt_glEnable(GL_TEXTURE_2D);

    /* a texture of another name first, as the game has when a video starts */
    static uint8_t pixels[4 * 4 * 4];
    glmt_glBindTexture(GL_TEXTURE_2D, 1153);
    glmt_glTexImage2D(GL_TEXTURE_2D, 0, 4, 4, 4, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    quad();

    cinematic_frame(10);
    cinematic_frame(20);
    glmt_glFinish();

    CHECK_EQ(rec->draw_count, 3);
    CHECK(rec->draws[0].d.texture[0] != 0);
    if (has_images)
    {
        uint32_t id = rec->draws[1].d.texture[0];
        CHECK(id != 0 && id != rec->draws[0].d.texture[0]);
        /* the second frame of the video is the same texture with new pixels */
        CHECK_EQ(rec->draws[2].d.texture[0], id);
        CHECK(rec->draws[1].d.pipeline & GLMT_PIPE_HAS_TC0);
        CHECK_EQ(rec->textures[id].width, 256);
        CHECK_EQ(rec->textures[id].levels, 1);
        CHECK_EQ(rec->textures[id].uploads, 2);
        CHECK_EQ(rec->textures[id].first_pixel[0], 20);
        /* linear without mip levels, as the two glTexParameterf calls said of name 0 */
        CHECK(rec->draws[2].d.sampler[0] & GLMT_SAMPLER_MIN_LINEAR);
        CHECK(!(rec->draws[2].d.sampler[0] & (GLMT_SAMPLER_MIP_NEAREST | GLMT_SAMPLER_MIP_LINEAR)));
        /* internal format 3: the texture has no alpha of its own */
        const struct glmt_uniforms *u = (const struct glmt_uniforms *)(rec->draws[2].arena + rec->draws[2].d.uniforms);
        CHECK_EQ(u->tex_flags[0], GLMT_TEX_NO_ALPHA);
    }
    else
    {
        /* Quake Live: as before, nothing is kept for name 0 and the unit draws untextured */
        CHECK_EQ(rec->draws[1].d.texture[0], 0);
        CHECK_EQ(rec->draws[2].d.texture[0], 0);
        CHECK(!(rec->draws[1].d.pipeline & GLMT_PIPE_HAS_TC0));
        CHECK_EQ(rec->texture_count, 1);
    }

    /* name 0 is not a name of the application's: it is not handed out, not a texture to
     * glIsTexture, and deleting it does nothing */
    GLuint name = 0;
    glmt_glGenTextures(1, &name);
    CHECK(name != 0);
    CHECK(!glmt_glIsTexture(0));
    GLuint zero = 0;
    glmt_glDeleteTextures(1, &zero);
    rec_reset(rec);
    glmt_glBindTexture(GL_TEXTURE_2D, 0);
    quad();
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 1);
    CHECK_EQ(rec->draws[0].d.texture[0] != 0, has_images);

    /* the texture a unit had bound is deleted: the unit is back at name 0, with its image if it has one */
    rec_reset(rec);
    glmt_glBindTexture(GL_TEXTURE_2D, 1153);
    GLuint other = 1153;
    glmt_glDeleteTextures(1, &other);
    quad();
    /* and name 0 comes back from the attribute stack */
    glmt_glPushAttrib(GL_TEXTURE_BIT);
    glmt_glBindTexture(GL_TEXTURE_2D, name);
    glmt_glPopAttrib();
    quad();
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 2);
    CHECK_EQ(rec->draws[0].d.texture[0] != 0, has_images);
    CHECK_EQ(rec->draws[1].d.texture[0], rec->draws[0].d.texture[0]);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    end();
}

/* Q2PRO's fixed-function renderer (src/refresh/legacy.c, legacy_state_bits): a flowing surface is
 * glMatrixMode(GL_TEXTURE), glLoadIdentity, glTranslatef(scroll) on unit 0, drawn from arrays that
 * are locked for each draw; the lightmap's unit keeps the identity. */
static float xyz[4][3] = {{0, 0, 0}, {1, 0, 0}, {1, 1, 0}, {0, 1, 0}};
static float st[4][2] = {{0, 0}, {1, 0}, {1, 1}, {0, 1}};
static float lm[4][2] = {{0.25f, 0.25f}, {0.5f, 0.25f}, {0.5f, 0.5f}, {0.25f, 0.5f}};
static const uint16_t indices[6] = {0, 1, 2, 0, 2, 3};

static void scroll(float s, float t)
{
    glmt_glActiveTexture(GL_TEXTURE0);
    glmt_glMatrixMode(GL_TEXTURE);
    glmt_glLoadIdentity();
    if (s != 0.0f || t != 0.0f) glmt_glTranslatef(s, t, 0);
    glmt_glMatrixMode(GL_MODELVIEW);
}

static void texture_matrix(const char *program, bool applied)
{
    static uint8_t pixels[4 * 4 * 4];

    begin_as(applied ? "the texture matrix, applied" : "the texture matrix, not applied", program);
    for (int unit = 0; unit < 2; unit++)
    {
        glmt_glActiveTexture(GL_TEXTURE0 + unit);
        glmt_glClientActiveTexture(GL_TEXTURE0 + unit);
        glmt_glEnable(GL_TEXTURE_2D);
        glmt_glBindTexture(GL_TEXTURE_2D, 10 + unit);
        glmt_glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 4, 4, 0, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
        glmt_glEnableClientState(GL_TEXTURE_COORD_ARRAY);
        glmt_glTexCoordPointer(2, GL_FLOAT, 0, unit ? lm : st);
    }
    glmt_glEnableClientState(GL_VERTEX_ARRAY);
    glmt_glVertexPointer(3, GL_FLOAT, 0, xyz);

    /* identity, a scroll, another scroll under the same lock, identity again */
    scroll(0, 0);
    glmt_glLockArraysEXT(0, 4);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_SHORT, indices);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_SHORT, indices);
    scroll(0.25f, -0.5f);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_SHORT, indices);
    scroll(0.75f, 0);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_SHORT, indices);
    scroll(0, 0);
    glmt_glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_SHORT, indices);
    glmt_glUnlockArraysEXT();
    glmt_glFinish();

    CHECK_EQ(rec->draw_count, 5);
    const struct rec_draw *d = rec->draws;
    /* identity: one copy for the lock, as for Quake Live */
    CHECK_EQ(d[1].d.texcoord[0], d[0].d.texcoord[0]);
    CHECK_NEAR(texcoords_of(&d[0], 0)[2], 1.0);
    for (int i = 0; i < 5; i++)
    {
        /* the lightmap's coordinates and the positions never move */
        CHECK_EQ(d[i].d.texcoord[1], d[0].d.texcoord[1]);
        CHECK_EQ(d[i].d.position, d[0].d.position);
        CHECK_NEAR(texcoords_of(&d[i], 1)[2], 0.5);
    }
    if (applied)
    {
        CHECK(d[2].d.texcoord[0] != d[0].d.texcoord[0]);
        CHECK(d[3].d.texcoord[0] != d[2].d.texcoord[0]);
        /* vertex 1 is (1, 0), vertex 3 is (0, 1) */
        CHECK_NEAR(texcoords_of(&d[2], 0)[2], 1.25);
        CHECK_NEAR(texcoords_of(&d[2], 0)[3], -0.5);
        CHECK_NEAR(texcoords_of(&d[2], 0)[6], 0.25);
        CHECK_NEAR(texcoords_of(&d[2], 0)[7], 0.5);
        CHECK_NEAR(texcoords_of(&d[3], 0)[2], 1.75);
        CHECK_NEAR(texcoords_of(&d[3], 0)[3], 0.0);
        /* back at the identity, the lock's own copy is used again, untouched by the scrolls */
        CHECK_EQ(d[4].d.texcoord[0], d[0].d.texcoord[0]);
        CHECK_NEAR(texcoords_of(&d[4], 0)[2], 1.0);
        CHECK_NEAR(texcoords_of(&d[4], 0)[3], 0.0);
    }
    else
        for (int i = 1; i < 5; i++) CHECK_EQ(d[i].d.texcoord[0], d[0].d.texcoord[0]);

    /* the same through glBegin, and with one coordinate for every vertex of an array draw */
    rec_reset(rec);
    glmt_glActiveTexture(GL_TEXTURE0 + 1);
    glmt_glDisable(GL_TEXTURE_2D);
    scroll(0.5f, 2.0f);
    quad();
    glmt_glClientActiveTexture(GL_TEXTURE0);
    glmt_glDisableClientState(GL_TEXTURE_COORD_ARRAY);
    glmt_glTexCoord2f(0.125f, 0.25f);
    glmt_glDrawArrays(GL_TRIANGLE_FAN, 0, 4);
    glmt_glFinish();
    CHECK_EQ(rec->draw_count, 2);
    CHECK_NEAR(texcoords_of(&rec->draws[0], 0)[4], applied ? 1.5 : 1.0);
    CHECK_NEAR(texcoords_of(&rec->draws[0], 0)[5], applied ? 3.0 : 1.0);
    CHECK_NEAR(texcoords_of(&rec->draws[1], 0)[6], applied ? 0.625 : 0.125);
    CHECK_NEAR(texcoords_of(&rec->draws[1], 0)[7], applied ? 2.25 : 0.25);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    end();
}

/* Quake II's particles (ref_gl/gl_rmain.c, GL_DrawParticles): one glBegin(GL_TRIANGLES) for all of
 * them, a color and three vertices each, up to 4,096 particles. For every game: Quake Live never
 * comes near the old limit of 4,096 vertices. */
/* grows: the game has GLMT_FEATURE_IMMEDIATE_GROWS. Without it the first GLMT_IMMEDIATE_VERTICES
 * vertices are drawn and the rest is dropped, which is what every game got before Quake II. */
static void particles(const char *program, bool grows)
{
    enum { PARTICLES = 4096 };

    begin_as(grows ? "many vertices between glBegin and glEnd" : "many vertices between glBegin and glEnd, dropped", program);
    glmt_glBegin(GL_TRIANGLES);
    for (int i = 0; i < PARTICLES; i++)
    {
        const GLubyte color[4] = {(GLubyte)(i & 255), (GLubyte)(i >> 8), 7, 255};
        glmt_glColor4ubv(color);
        glmt_glTexCoord2f(0.0625f, 0.0625f);
        glmt_glVertex3f((float)i, 0, 0);
        glmt_glTexCoord2f(1.0625f, 0.0625f);
        glmt_glVertex3f((float)i, 1, 0);
        glmt_glTexCoord2f(0.0625f, 1.0625f);
        glmt_glVertex3f((float)i, 0, 1);
    }
    glmt_glEnd();
    /* and the small draw after it is whole too */
    quad();
    glmt_glFinish();

    CHECK_EQ(rec->draw_count, 2);
    const struct rec_draw *d = &rec->draws[0];
    if (!grows)
    {
        /* 4,096 vertices: 1,365 whole triangles and one vertex over, as it always was */
        CHECK_EQ(d->d.vertex_count, 4096);
        CHECK_EQ(rec->draws[1].d.vertex_count, 4);
        CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
        end();
        return;
    }
    CHECK_EQ(d->d.vertex_count, PARTICLES * 3);
    CHECK_EQ(d->d.primitive, GLMT_PRIM_TRIANGLES);
    CHECK_EQ(d->d.index_offset, GLMT_NO_OFFSET);
    const float *position = (const float *)(d->arena + d->d.position);
    const uint8_t *color = d->arena + d->d.color;
    /* the last particle's last vertex, far beyond the first 4,096 */
    CHECK_NEAR(position[(PARTICLES * 3 - 1) * 4 + 0], PARTICLES - 1);
    CHECK_NEAR(position[(PARTICLES * 3 - 1) * 4 + 2], 1.0);
    CHECK_EQ(color[(PARTICLES * 3 - 1) * 4 + 0], (PARTICLES - 1) & 255);
    CHECK_EQ(color[(PARTICLES * 3 - 1) * 4 + 1], (PARTICLES - 1) >> 8);
    /* vertex 5,000 is the last of particle 1,666 */
    CHECK_NEAR(position[5000 * 4 + 0], 1666);
    CHECK_EQ(rec->draws[1].d.vertex_count, 4);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    end();
}

void test_idtech2(void)
{
    static const char *const quake2[] = {"quake2.exe", "C:\\Games\\Quake 2\\QUAKE2.EXE", "q2pro", "/x/work/q2/q2pro", "q2pro.exe"};
    static const char *const others[] = {"quakelive_steam.exe", NULL, "quake4.exe", "quake2ex_steam.exe"};

    for (size_t i = 0; i < sizeof(quake2) / sizeof(quake2[0]); i++)
    {
        begin_as("id Tech 2 by name", quake2[i]);
        CHECK(!strcmp(glmt_game->name, "idtech2"));
        /* the strings are Quake Live's: nothing of what the original tests for beyond them */
        CHECK(!strcmp((const char *)glmt_glGetString(GL_VERSION), "1.3 glmt"));
        const char *extensions = (const char *)glmt_glGetString(GL_EXTENSIONS);
        CHECK(strstr(extensions, "GL_EXT_compiled_vertex_array") != NULL);
        CHECK(strstr(extensions, "GL_ARB_multitexture") != NULL);
        CHECK(!strstr(extensions, "GL_SGIS_multitexture"));
        CHECK(!strstr(extensions, "GL_EXT_point_parameters"));
        CHECK(!strstr(extensions, "GL_EXT_paletted_texture"));
        CHECK(!strstr(extensions, "program"));
        CHECK(glmt_get_proc_address("glBindProgramARB") == NULL);
        end();
    }
    texture_zero("quake2.exe", true);
    texture_matrix("q2pro", true);
    for (size_t i = 0; i < sizeof(others) / sizeof(others[0]); i++)
    {
        texture_zero(others[i], false);
        /* (id Tech 4 applies the texture matrix too, its own way: test_idtech4.c) */
        if (!others[i] || strcmp(others[i], "quake4.exe")) texture_matrix(others[i], false);
        particles(others[i], false);
    }
    particles("quake2.exe", true);
    particles("q2pro", true);
    particles("ezQuake", true);
}
