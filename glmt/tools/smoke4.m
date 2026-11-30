/* id Tech 4's draw path on this Mac without Wine: draws under ARB programs through libglmt.dylib and
 * checks the pixels, as tools/smoke.m does for the fixed-function path.
 *
 *     make -C glmt smoke4
 *
 * The programs here are this tool's own. What is pinned down: that a translated program draws at
 * all, a parameter reaching the fragment function, a 2D texture by a generic attribute's
 * coordinates, each face of a cube map, and the one the game's lighting rests on: a surface drawn
 * first by the fixed-function path (depth) and then by a program where depth is EQUAL comes out
 * lit in every pixel. */
#import <Foundation/Foundation.h>

#include <stdlib.h>
#include <string.h>

#include "gl.h"
#include "glmt.h"

#define SIZE 64

#define GL(ret, name, params) static ret (*name) params
GL(void, glClearColor, (GLclampf, GLclampf, GLclampf, GLclampf));
GL(void, glClear, (GLbitfield));
GL(void, glEnable, (GLenum));
GL(void, glDisable, (GLenum));
GL(void, glBindTexture, (GLenum, GLuint));
GL(void, glTexImage2D, (GLenum, GLint, GLint, GLsizei, GLsizei, GLint, GLenum, GLenum, const void *));
GL(void, glTexParameteri, (GLenum, GLenum, GLint));
GL(void, glActiveTextureARB, (GLenum));
GL(void, glReadPixels, (GLint, GLint, GLsizei, GLsizei, GLenum, GLenum, void *));
GL(void, glBlendFunc, (GLenum, GLenum));
GL(void, glDepthFunc, (GLenum));
GL(void, glDepthMask, (GLboolean));
GL(void, glMatrixMode, (GLenum));
GL(void, glLoadIdentity, (void));
GL(void, glRotatef, (GLfloat, GLfloat, GLfloat, GLfloat));
GL(void, glFrustum, (GLdouble, GLdouble, GLdouble, GLdouble, GLdouble, GLdouble));
GL(void, glTranslatef, (GLfloat, GLfloat, GLfloat));
GL(void, glColor4f, (GLfloat, GLfloat, GLfloat, GLfloat));
GL(void, glEnableClientState, (GLenum));
GL(void, glDisableClientState, (GLenum));
GL(void, glVertexPointer, (GLint, GLenum, GLsizei, const void *));
GL(void, glColorPointer, (GLint, GLenum, GLsizei, const void *));
GL(void, glDrawElements, (GLenum, GLsizei, GLenum, const void *));
GL(void, glDrawRangeElementsEXT, (GLenum, GLuint, GLuint, GLsizei, GLenum, const void *));
GL(void, glBindProgramARB, (GLenum, GLuint));
GL(void, glProgramStringARB, (GLenum, GLenum, GLsizei, const void *));
GL(void, glProgramEnvParameter4fvARB, (GLenum, GLuint, const GLfloat *));
GL(void, glVertexAttribPointerARB, (GLuint, GLint, GLenum, GLboolean, GLsizei, const void *));
GL(void, glEnableVertexAttribArrayARB, (GLuint));
GL(void, glBindBufferARB, (GLenum, GLuint));
GL(void, glBufferDataARB, (GLenum, GLsizeiptr, const void *, GLenum));
GL(void, glCopyTexImage2D, (GLenum, GLint, GLenum, GLint, GLint, GLsizei, GLsizei, GLint));
GL(void, glCopyTexSubImage2D, (GLenum, GLint, GLint, GLint, GLint, GLint, GLsizei, GLsizei));
GL(void, glGetIntegerv, (GLenum, GLint *));
GL(const GLubyte *, glGetString, (GLenum));
GL(void, glFinish, (void));
GL(GLenum, glGetError, (void));
GL(void, glStencilFunc, (GLenum, GLint, GLuint));
GL(void, glStencilOp, (GLenum, GLenum, GLenum));
GL(void, glColorMask, (GLboolean, GLboolean, GLboolean, GLboolean));
GL(void, glActiveStencilFaceEXT, (GLenum));
GL(void, glScissor, (GLint, GLint, GLsizei, GLsizei));
#undef GL

static glmt_surface *frame_surface; /* the surface the scenes draw to, for the ones that end a frame */

static int checks, failures;

static void load(void)
{
#define LOAD(name) \
    if (!(name = glmt_get_proc_address(#name))) \
    { \
        fprintf(stderr, "smoke4: no %s\n", #name); \
        exit(1); \
    }
    LOAD(glClearColor) LOAD(glClear) LOAD(glEnable) LOAD(glDisable) LOAD(glBindTexture) LOAD(glTexImage2D)
    LOAD(glTexParameteri) LOAD(glActiveTextureARB) LOAD(glReadPixels) LOAD(glBlendFunc) LOAD(glDepthFunc)
    LOAD(glDepthMask) LOAD(glMatrixMode) LOAD(glLoadIdentity) LOAD(glRotatef) LOAD(glFrustum) LOAD(glTranslatef)
    LOAD(glColor4f) LOAD(glEnableClientState) LOAD(glDisableClientState) LOAD(glVertexPointer) LOAD(glColorPointer)
    LOAD(glDrawElements) LOAD(glDrawRangeElementsEXT) LOAD(glBindProgramARB) LOAD(glProgramStringARB)
    LOAD(glProgramEnvParameter4fvARB) LOAD(glVertexAttribPointerARB) LOAD(glEnableVertexAttribArrayARB)
    LOAD(glCopyTexImage2D) LOAD(glCopyTexSubImage2D)
    LOAD(glBindBufferARB) LOAD(glBufferDataARB) LOAD(glGetIntegerv) LOAD(glGetString) LOAD(glFinish) LOAD(glGetError)
    LOAD(glStencilFunc) LOAD(glStencilOp) LOAD(glColorMask) LOAD(glActiveStencilFaceEXT) LOAD(glScissor)
#undef LOAD
}

static void expect(const char *what, int x, int y, int r, int g, int b)
{
    uint8_t p[4] = {0};

    glReadPixels(x, y, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, p);
    checks++;
    if (abs(p[0] - r) > 3 || abs(p[1] - g) > 3 || abs(p[2] - b) > 3)
    {
        failures++;
        printf("FAIL %s: pixel (%d, %d) is %d %d %d, expected %d %d %d\n", what, x, y, p[0], p[1], p[2], r, g, b);
    }
}

/* A program for the target, under a name of this tool's own. */
static void program(GLenum target, GLuint name, const char *text)
{
    GLint position = 0;

    glBindProgramARB(target, name);
    glProgramStringARB(target, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(text), text);
    glGetIntegerv(GL_PROGRAM_ERROR_POSITION_ARB, &position);
    if (glGetError() != GL_NO_ERROR || position != -1)
    {
        failures++;
        printf("FAIL program %u is refused at %d: %s\n", name, position, (const char *)glGetString(GL_PROGRAM_ERROR_STRING_ARB));
    }
}

/* A vertex of 64 bytes with everything in one struct. */
struct vertex
{
    float xyz[3];
    uint8_t color[4];
    float pad[10];
    float st[2];
};

static struct vertex quad[4] = {
    {{-1, -1, 0}, {255, 255, 255, 255}, {0}, {0, 0}},
    {{1, -1, 0}, {255, 255, 255, 255}, {0}, {1, 0}},
    {{1, 1, 0}, {255, 255, 255, 255}, {0}, {1, 1}},
    {{-1, 1, 0}, {255, 255, 255, 255}, {0}, {0, 1}},
};
static const uint32_t indices[6] = {0, 1, 2, 0, 2, 3};

static const char pass_vp[] =
    "!!ARBvp1.0\n"
    "OPTION ARB_position_invariant;\n"
    "MOV result.color, vertex.color;\n"
    "MOV result.texcoord[0], vertex.attrib[8];\n"
    "END";
static const char tint_fp[] = "!!ARBfp1.0\nMUL result.color, fragment.color, program.env[0];\nEND";
static const char texture_fp[] = "!!ARBfp1.0\nTEX result.color, fragment.texcoord[0], texture[1], 2D;\nEND";
/* (texture coordinates scaled by program.env[2]: a part of a texture over the whole quad) */
static const char scale_vp[] =
    "!!ARBvp1.0\n"
    "OPTION ARB_position_invariant;\n"
    "MOV result.color, vertex.color;\n"
    "MUL result.texcoord[0], vertex.attrib[8], program.env[2];\n"
    "END";
static const char cube_fp[] = "!!ARBfp1.0\nTEX result.color, program.env[1], texture[0], CUBE;\nEND";

static void draw_quad(void) { glDrawRangeElementsEXT(GL_TRIANGLES, 0, 3, 6, GL_UNSIGNED_INT, indices); }

static void scenes(void)
{
    static const float orange[4] = {1.0f, 0.5f, 0.0f, 1.0f}, white[4] = {1, 1, 1, 1};
    static const uint8_t texels[16] = {255, 0, 0, 255, 0, 255, 0, 255, 0, 0, 255, 255, 255, 255, 255, 255};
    static const uint8_t faces[6][4] = {{255, 0, 0, 255},   {0, 255, 0, 255},   {0, 0, 255, 255},
                                        {255, 255, 0, 255}, {255, 0, 255, 255}, {0, 255, 255, 255}};
    static const float directions[6][4] = {{1, 0, 0, 0}, {-1, 0, 0, 0}, {0, 1, 0, 0}, {0, -1, 0, 0}, {0, 0, 1, 0}, {0, 0, -1, 0}};
    static const char *const face_names[6] = {"cube +x", "cube -x", "cube +y", "cube -y", "cube +z", "cube -z"};
    GLuint buffer = 77;

    program(GL_VERTEX_PROGRAM_ARB, 1, pass_vp);
    program(GL_FRAGMENT_PROGRAM_ARB, 2, tint_fp);
    program(GL_FRAGMENT_PROGRAM_ARB, 3, texture_fp);
    program(GL_FRAGMENT_PROGRAM_ARB, 4, cube_fp);

    /* the arrays as the game sets them: offsets into a buffer object */
    glBindBufferARB(GL_ARRAY_BUFFER, buffer);
    glBufferDataARB(GL_ARRAY_BUFFER, sizeof(quad), quad, GL_STATIC_DRAW);
    glEnableClientState(GL_VERTEX_ARRAY);
    glVertexPointer(3, GL_FLOAT, sizeof(struct vertex), (const void *)offsetof(struct vertex, xyz));
    glEnableClientState(GL_COLOR_ARRAY);
    glColorPointer(4, GL_UNSIGNED_BYTE, sizeof(struct vertex), (const void *)offsetof(struct vertex, color));
    glVertexAttribPointerARB(8, 2, GL_FLOAT, 0, sizeof(struct vertex), (const void *)offsetof(struct vertex, st));
    glEnableVertexAttribArrayARB(8);
    glBindBufferARB(GL_ARRAY_BUFFER, 0);

    /* a program draws, and its parameter arrives */
    glClearColor(0, 0, 1, 1);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 1);
    glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, 2);
    glProgramEnvParameter4fvARB(GL_FRAGMENT_PROGRAM_ARB, 0, orange);
    glEnable(GL_VERTEX_PROGRAM_ARB);
    glEnable(GL_FRAGMENT_PROGRAM_ARB);
    draw_quad();
    expect("a program draws, with its parameter", 32, 32, 255, 128, 0);
    expect("a program draws, the corner", 2, 61, 255, 128, 0);

    /* a 2D texture on unit 1, by the coordinates of attribute 8 */
    glActiveTextureARB(GL_TEXTURE0 + 1);
    glBindTexture(GL_TEXTURE_2D, 5);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA8, 2, 2, 0, GL_RGBA, GL_UNSIGNED_BYTE, texels);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glActiveTextureARB(GL_TEXTURE0);
    glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, 3);
    draw_quad();
    expect("texel 0,0 bottom left", 16, 16, 255, 0, 0);
    expect("texel 1,0 bottom right", 48, 16, 0, 255, 0);
    expect("texel 0,1 top left", 16, 48, 0, 0, 255);
    expect("texel 1,1 top right", 48, 48, 255, 255, 255);

    /* a cube map: each face by its direction */
    glBindTexture(GL_TEXTURE_CUBE_MAP, 6);
    for (int face = 0; face < 6; face++)
        glTexImage2D(GL_TEXTURE_CUBE_MAP_POSITIVE_X + (GLenum)face, 0, GL_RGBA8, 1, 1, 0, GL_RGBA, GL_UNSIGNED_BYTE, faces[face]);
    glTexParameteri(GL_TEXTURE_CUBE_MAP, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_CUBE_MAP, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, 4);
    for (int face = 0; face < 6; face++)
    {
        glProgramEnvParameter4fvARB(GL_FRAGMENT_PROGRAM_ARB, 1, directions[face]);
        draw_quad();
        expect(face_names[face], 32, 32, faces[face][0], faces[face][1], faces[face][2]);
    }

    /* a vertex program alone: the color as it left the vertex function */
    glDisable(GL_FRAGMENT_PROGRAM_ARB);
    glClear(GL_COLOR_BUFFER_BIT);
    draw_quad();
    expect("a vertex program without a fragment program", 32, 32, 255, 255, 255);

    /* The lit pass over the depth pass: a slanted surface in perspective, drawn black by the
     * fixed-function path with depth written, then by a program, added, where depth is EQUAL. A
     * pixel the two disagree on by one step of depth stays black. */
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glFrustum(-0.5, 0.5, -0.5, 0.5, 1.0, 4096.0);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glTranslatef(0.13f, -0.07f, -3.7f);
    glRotatef(57.0f, 0.3f, 1.0f, 0.2f);
    glRotatef(23.0f, 1.0f, 0.1f, 0.0f);
    glClearColor(1, 0, 0, 1);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    glEnable(GL_DEPTH_TEST);
    glDepthFunc(GL_LEQUAL);
    glDisable(GL_VERTEX_PROGRAM_ARB);
    glDisableClientState(GL_COLOR_ARRAY);
    glColor4f(0, 0, 0, 1);
    draw_quad();
    glEnableClientState(GL_COLOR_ARRAY);
    glEnable(GL_VERTEX_PROGRAM_ARB);
    glEnable(GL_FRAGMENT_PROGRAM_ARB);
    glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, 2);
    glProgramEnvParameter4fvARB(GL_FRAGMENT_PROGRAM_ARB, 0, white);
    glDepthFunc(GL_EQUAL);
    glDepthMask(0);
    glEnable(GL_BLEND);
    glBlendFunc(GL_ONE, GL_ONE);
    draw_quad();
    {
        /* every pixel of the picture: red is the background, white the lit surface, black a miss */
        static uint8_t all[SIZE * SIZE * 4];
        int lit = 0, black = 0;

        glReadPixels(0, 0, SIZE, SIZE, GL_RGBA, GL_UNSIGNED_BYTE, all);
        for (int i = 0; i < SIZE * SIZE; i++)
        {
            const uint8_t *p = all + i * 4;
            if (p[0] > 250 && p[1] > 250 && p[2] > 250) lit++;
            else if (p[0] < 5 && p[1] < 5 && p[2] < 5) black++;
        }
        checks++;
        if (lit < 200 || black)
        {
            failures++;
            printf("FAIL depth EQUAL across the two paths: %d pixels lit, %d left black (of %d)\n", lit, black, SIZE * SIZE);
        }
        else printf("smoke4: depth EQUAL across the fixed-function and the program path: %d pixels lit, none missed\n", lit);
    }
    glDisable(GL_BLEND);
    glDepthMask(1);
    glDisable(GL_DEPTH_TEST);

    /* The frame so far into a texture, as the game does for double vision and heat haze
     * (glCopyTexImage2D at a size larger than the frame, glCopyTexSubImage2D to refresh), and
     * that texture drawn again. The frame: the four texels of the 2D texture, one a quadrant. */
    {
        static const float half[4] = {0.5f, 0.5f, 1, 1}, whole[4] = {1, 1, 1, 1};

        /* (the quad over the whole frame again: the scene before left a perspective) */
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glMatrixMode(GL_MODELVIEW);
        glLoadIdentity();
        program(GL_VERTEX_PROGRAM_ARB, 20, scale_vp);
        glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 1);
        glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, 3);
        glActiveTextureARB(GL_TEXTURE0 + 1);
        glBindTexture(GL_TEXTURE_2D, 5);
        glClearColor(0, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        draw_quad();
        /* (no read-back here: the copy has to take what was drawn and not yet handed over) */
        glBindTexture(GL_TEXTURE_2D, 9);
        glCopyTexImage2D(GL_TEXTURE_2D, 0, GL_RGB8, 0, 0, SIZE * 2, SIZE * 2, 0);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
        glClear(GL_COLOR_BUFFER_BIT);
        glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 20);
        glProgramEnvParameter4fvARB(GL_VERTEX_PROGRAM_ARB, 2, half);
        draw_quad();
        expect("the copied frame, bottom left", 16, 16, 255, 0, 0);
        expect("the copied frame, bottom right", 48, 16, 0, 255, 0);
        expect("the copied frame, top left (the rows the right way up)", 16, 48, 0, 0, 255);
        expect("the copied frame, top right", 48, 48, 255, 255, 255);
        /* the texture is larger than the frame: what lies outside the frame is black */
        glClearColor(0, 1, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        glProgramEnvParameter4fvARB(GL_VERTEX_PROGRAM_ARB, 2, whole);
        draw_quad();
        expect("the whole texture: the frame in its first quarter", 8, 8, 255, 0, 0);
        expect("the whole texture: black outside the frame", 48, 48, 0, 0, 0);
        expect("the whole texture: black outside the frame, to the right", 48, 8, 0, 0, 0);
        /* a refresh of a part: the frame is one color now, its lower left quarter goes to the
         * texture's lower right quarter of the frame's part */
        glClearColor(0, 0.5f, 1, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        glCopyTexSubImage2D(GL_TEXTURE_2D, 0, SIZE / 2, 0, 0, 0, SIZE / 2, SIZE / 2);
        glClearColor(0, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT);
        glProgramEnvParameter4fvARB(GL_VERTEX_PROGRAM_ARB, 2, half);
        draw_quad();
        expect("a part refreshed", 48, 16, 0, 128, 255);
        expect("a part refreshed: the rest as it was, bottom left", 16, 16, 255, 0, 0);
        expect("a part refreshed: the rest as it was, top left", 16, 48, 0, 0, 255);
        expect("a part refreshed: the rest as it was, top right", 48, 48, 255, 255, 255);
        glBindTexture(GL_TEXTURE_2D, 5);
        glActiveTextureARB(GL_TEXTURE0);
    }
    glDisable(GL_VERTEX_PROGRAM_ARB);
    glDisable(GL_FRAGMENT_PROGRAM_ARB);

    /* Two-sided stencil (GL_EXT_stencil_two_side): one draw's front-facing polygons write one
     * value and its back-facing ones another, each with its own reference. The left half is drawn
     * counterclockwise (front), the right half clockwise (back); then each value is shown in a
     * color. A backend that gave both faces the front's state, or swapped them, fails here. */
    {
        static const float left[4][3] = {{-1, -1, 0}, {0, -1, 0}, {0, 1, 0}, {-1, 1, 0}};
        static const float right[4][3] = {{0, -1, 0}, {1, -1, 0}, {1, 1, 0}, {0, 1, 0}};
        static const uint32_t clockwise[6] = {0, 2, 1, 0, 3, 2};

        glBindBufferARB(GL_ARRAY_BUFFER, 0);
        glDisable(GL_VERTEX_PROGRAM_ARB);
        glDisable(GL_FRAGMENT_PROGRAM_ARB);
        glActiveTextureARB(GL_TEXTURE0);
        glDisable(GL_TEXTURE_2D);
        glDisable(GL_BLEND);
        glDisable(GL_DEPTH_TEST);
        glDisable(GL_CULL_FACE);
        glMatrixMode(GL_PROJECTION);
        glLoadIdentity();
        glMatrixMode(GL_MODELVIEW);
        glLoadIdentity();
        glDisableClientState(GL_COLOR_ARRAY);
        glDisableClientState(GL_TEXTURE_COORD_ARRAY);
        glEnableClientState(GL_VERTEX_ARRAY);
        glClearColor(0, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
        glEnable(GL_STENCIL_TEST);
        glEnable(GL_STENCIL_TEST_TWO_SIDE_EXT);
        glActiveStencilFaceEXT(GL_BACK);
        glStencilFunc(GL_ALWAYS, 2, 255);
        glStencilOp(GL_KEEP, GL_KEEP, GL_REPLACE);
        glActiveStencilFaceEXT(GL_FRONT);
        glStencilFunc(GL_ALWAYS, 1, 255);
        glStencilOp(GL_KEEP, GL_KEEP, GL_REPLACE);
        glColorMask(GL_FALSE, GL_FALSE, GL_FALSE, GL_FALSE);
        glVertexPointer(3, GL_FLOAT, 0, left);
        glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, indices);
        glVertexPointer(3, GL_FLOAT, 0, right);
        glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, clockwise);
        glColorMask(GL_TRUE, GL_TRUE, GL_TRUE, GL_TRUE);
        glDisable(GL_STENCIL_TEST_TWO_SIDE_EXT);
        glStencilOp(GL_KEEP, GL_KEEP, GL_KEEP);
        glVertexPointer(3, GL_FLOAT, sizeof(struct vertex), quad[0].xyz);
        glStencilFunc(GL_EQUAL, 1, 255);
        glColor4f(1, 0, 0, 1);
        glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, indices);
        glStencilFunc(GL_EQUAL, 2, 255);
        glColor4f(0, 0, 1, 1);
        glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, indices);
        glDisable(GL_STENCIL_TEST);
        expect("two-sided stencil: the front faces' value (left half)", 16, 32, 255, 0, 0);
        expect("two-sided stencil: the back faces' value (right half)", 48, 32, 0, 0, 255);
    }

    /* Depth and stencil over a frame's end (end_pass in the Metal backend). A frame that began
     * with a clear of depth and stencil, under a scissor that covers the surface as the engine has
     * it, does not keep them: the next frame, which clears no depth, finds depth cleared and not
     * what the frame before drew. A frame that did not begin so keeps its depth for the next. */
    {
        static const float nearer[4][3] = {{-1, -1, 0}, {1, -1, 0}, {1, 1, 0}, {-1, 1, 0}};
        static const float farther[4][3] = {{-1, -1, 0.5f}, {1, -1, 0.5f}, {1, 1, 0.5f}, {-1, 1, 0.5f}};
        static const float farthest[4][3] = {{-1, -1, 0.8f}, {1, -1, 0.8f}, {1, 1, 0.8f}, {-1, 1, 0.8f}};

        glmt_swap_buffers(frame_surface, 0);
        /* frame 1: the engine's way, and a quad that writes depth */
        glEnable(GL_SCISSOR_TEST);
        glScissor(0, 0, SIZE, SIZE);
        glDepthMask(GL_TRUE);
        glClearColor(0, 0, 0, 1);
        glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
        glDisable(GL_SCISSOR_TEST);
        glEnable(GL_DEPTH_TEST);
        glDepthFunc(GL_LESS);
        glColor4f(1, 0, 0, 1);
        glVertexPointer(3, GL_FLOAT, 0, nearer);
        glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, indices);
        /* (no pixel is read in this frame: a read-back ends the frame's pass and keeps everything,
         * and then the swap has no pass to end) */
        glmt_swap_buffers(frame_surface, 0);
        /* frame 2: no clear of depth, a quad behind the first one's place */
        glClear(GL_COLOR_BUFFER_BIT);
        glColor4f(0, 1, 0, 1);
        glVertexPointer(3, GL_FLOAT, 0, farther);
        glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, indices);
        expect("depth not kept over the end of a frame that began by clearing it", 32, 32, 0, 255, 0);
        glmt_swap_buffers(frame_surface, 0);
        /* frame 3: frame 2 began with no such clear, so its depth is still there */
        glColor4f(0, 0, 1, 1);
        glVertexPointer(3, GL_FLOAT, 0, farthest);
        glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, indices);
        expect("depth kept over the end of a frame that did not begin by clearing it", 32, 32, 0, 255, 0);
        glDisable(GL_DEPTH_TEST);
    }
}

int main(void)
{
    @autoreleasepool
    {
        struct glmt_host host = {GLMT_ABI_VERSION, NULL};
        glmt_context *context;
        glmt_surface *offscreen;

        /* this tool is no game: it says which game's entry points it wants (src/game.c) */
        setenv("GLMT_PROGRAM", "quake4.exe", 1);
        /* (the last scene checks the mode that does not keep depth over a frame's end, which is
         * not the default: GLMT_KEEP_DEPTH=1 in front of this tool shows its two checks fail) */
        setenv("GLMT_KEEP_DEPTH", "0", 0);
        if (glmt_init(&host))
        {
            fprintf(stderr, "smoke4: glmt_init failed\n");
            return 1;
        }
        load();
        if (!(context = glmt_context_create(NULL)) || !(offscreen = glmt_surface_create(NULL, SIZE, SIZE, 0)) ||
            glmt_make_current(context, offscreen))
        {
            fprintf(stderr, "smoke4: no context or no surface\n");
            return 1;
        }
        frame_surface = offscreen;
        scenes();
        if (glGetError() != GL_NO_ERROR)
        {
            printf("FAIL an OpenGL error was raised\n");
            failures++;
        }
        printf("smoke4: %d checks, %d failures\n", checks, failures);
        glmt_make_current(NULL, NULL);
        glmt_surface_destroy(offscreen);
        glmt_context_destroy(context);
        return failures != 0;
    }
}
