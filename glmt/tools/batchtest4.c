/* A 32-bit Windows program for Wine: does opengl32's batching table for id Tech 4
 * (patches/wine-q4/0005, WINE_GLMT_BATCH) hand glmt what one call per crossing hands it, and what
 * does a surface cost each way?
 *
 * It draws the way an id Tech 4 renderer does under vertex and fragment programs: vertices in a
 * buffer object, attribute pointers that are offsets into it, a handful of program parameters per
 * surface, a matrix, a color, stencil state, glDrawElements with indices in the program's own
 * memory. Every vector, matrix and color it hands over comes from ONE scratch array that is
 * overwritten right after the call, as a renderer's stack temporaries are: if a batch kept the
 * pointer and not the data, the picture and the call hash would differ. The programs are this
 * tool's own.
 *
 * The picture is read back and its checksum printed: the same number with batching off and on is
 * one half of the pass. The other half is glmt's own account of what it received (GLMT_CALL_HASH:
 * a hash per frame over every call's name, arguments and data), which scripts/batchtest4.zsh
 * compares between the two runs.
 *
 * It has to be named quake4.exe: by that name glmt offers the entry points of id Tech 4 and
 * opengl32 picks the table. scripts/batchtest4.zsh builds it into work/build/batch4/ and runs it;
 * it is this repository's program and has nothing of the game in it. */
#include <stdio.h>
#include <string.h>
#include <windows.h>
#include <GL/gl.h>

#define GL_ARRAY_BUFFER_ARB 0x8892
#define GL_STATIC_DRAW_ARB 0x88E4
#define GL_VERTEX_PROGRAM_ARB 0x8620
#define GL_FRAGMENT_PROGRAM_ARB 0x8804
#define GL_PROGRAM_FORMAT_ASCII_ARB 0x8875

#define SIZE 256
#define SURFACES 64

typedef ptrdiff_t glsizeiptr;

static void (WINAPI *p_glGenBuffersARB)(GLsizei n, GLuint *buffers);
static void (WINAPI *p_glBindBufferARB)(GLenum target, GLuint buffer);
static void (WINAPI *p_glBufferDataARB)(GLenum target, glsizeiptr size, const void *data, GLenum usage);
static void (WINAPI *p_glVertexAttribPointerARB)(GLuint index, GLint size, GLenum type, GLboolean normalized, GLsizei stride, const void *pointer);
static void (WINAPI *p_glEnableVertexAttribArrayARB)(GLuint index);
static void (WINAPI *p_glDisableVertexAttribArrayARB)(GLuint index);
static void (WINAPI *p_glBindProgramARB)(GLenum target, GLuint program);
static void (WINAPI *p_glProgramStringARB)(GLenum target, GLenum format, GLsizei len, const void *string);
static void (WINAPI *p_glProgramEnvParameter4fvARB)(GLenum target, GLuint index, const GLfloat *params);
static void (WINAPI *p_glProgramLocalParameter4fvARB)(GLenum target, GLuint index, const GLfloat *params);

/* the position through four rows in the environment, the color and the texture coordinate scaled */
static const char vertex_program[] =
    "!!ARBvp1.0\n"
    "DP4 result.position.x, vertex.position, program.env[0];\n"
    "DP4 result.position.y, vertex.position, program.env[1];\n"
    "DP4 result.position.z, vertex.position, program.env[2];\n"
    "DP4 result.position.w, vertex.position, program.env[3];\n"
    "MUL result.color, vertex.color, program.env[4];\n"
    "MUL result.texcoord[0], vertex.attrib[8], program.env[5];\n"
    "END";
static const char fragment_program[] =
    "!!ARBfp1.0\n"
    "TEMP texel;\n"
    "TEX texel, fragment.texcoord[0], texture[0], 2D;\n"
    "MUL texel, texel, fragment.color;\n"
    "ADD result.color, texel, program.local[0];\n"
    "END";

/* a vertex of 64 bytes, everything in one struct */
struct vertex
{
    float xyz[3];
    unsigned char color[4];
    float st[2];
    float pad[10];
};

static struct vertex vertices[SURFACES * 4];
static const unsigned int indexes[6] = {0, 1, 2, 0, 2, 3};
/* the one array every vector, matrix and color is handed over from, and written over at once */
static float scratch[16];
/* the second draw of a surface: fixed function, from arrays in the program's memory */
static float marker[4][3];

static double now_ms(void)
{
    LARGE_INTEGER count, rate;

    QueryPerformanceCounter(&count);
    QueryPerformanceFrequency(&rate);
    return (double)count.QuadPart * 1000.0 / (double)rate.QuadPart;
}

static void garbage(void)
{
    int i;

    for (i = 0; i < 16; i++) scratch[i] = -7777.0f;
}

static void env(GLuint index, float x, float y, float z, float w)
{
    scratch[0] = x, scratch[1] = y, scratch[2] = z, scratch[3] = w;
    p_glProgramEnvParameter4fvARB(GL_VERTEX_PROGRAM_ARB, index, scratch);
    garbage();
}

/* One surface: a quad of the buffer object under the two programs, written into the stencil
 * buffer, then a small fixed-function quad on top of it where the stencil has this surface. */
static void surface(int n, GLuint buffer, GLuint texture)
{
    const char *base = (const char *)(size_t)((size_t)n * 4 * sizeof(struct vertex));
    float tint = 0.25f + (float)(n % 4) * 0.25f;
    int i;

    p_glBindBufferARB(GL_ARRAY_BUFFER_ARB, buffer);
    glVertexPointer(3, GL_FLOAT, sizeof(struct vertex), base);
    glColorPointer(4, GL_UNSIGNED_BYTE, sizeof(struct vertex), base + 12);
    p_glVertexAttribPointerARB(8, 2, GL_FLOAT, GL_FALSE, sizeof(struct vertex), base + 16);
    p_glBindBufferARB(GL_ARRAY_BUFFER_ARB, 0);
    glEnableClientState(GL_COLOR_ARRAY);
    p_glEnableVertexAttribArrayARB(8);

    /* the projection of the picture's own: x and y from pixels to the clip cube */
    env(0, 2.0f / SIZE, 0.0f, 0.0f, -1.0f);
    env(1, 0.0f, 2.0f / SIZE, 0.0f, -1.0f);
    env(2, 0.0f, 0.0f, 1.0f, 0.0f);
    env(3, 0.0f, 0.0f, 0.0f, 1.0f);
    env(4, tint, 1.0f, 1.0f - tint, 1.0f);
    env(5, 1.0f + (float)(n % 3), 1.0f, 1.0f, 1.0f);
    scratch[0] = (float)(n % 2) * 0.125f, scratch[1] = 0.0f, scratch[2] = (float)(n % 5) * 0.03125f, scratch[3] = 0.0f;
    p_glProgramLocalParameter4fvARB(GL_FRAGMENT_PROGRAM_ARB, 0, scratch);
    garbage();

    p_glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 1);
    p_glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, 2);
    glEnable(GL_VERTEX_PROGRAM_ARB);
    glEnable(GL_FRAGMENT_PROGRAM_ARB);
    glBindTexture(GL_TEXTURE_2D, texture);
    glStencilFunc(GL_ALWAYS, n + 1, 255);
    glStencilOp(GL_KEEP, GL_KEEP, GL_REPLACE);
    glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, indexes);
    glDisable(GL_VERTEX_PROGRAM_ARB);
    glDisable(GL_FRAGMENT_PROGRAM_ARB);
    p_glDisableVertexAttribArrayARB(8);
    glDisableClientState(GL_COLOR_ARRAY);

    /* the marker: a matrix and a color from the scratch array, drawn where the stencil is n + 1 */
    for (i = 0; i < 16; i++) scratch[i] = 0.0f;
    scratch[0] = scratch[5] = scratch[10] = scratch[15] = 1.0f;
    scratch[12] = (float)(n % 8) * 32.0f + 4.0f;
    scratch[13] = (float)(n / 8) * 32.0f + 4.0f;
    glLoadMatrixf(scratch);
    garbage();
    scratch[0] = 1.0f, scratch[1] = tint, scratch[2] = 0.0f, scratch[3] = 1.0f;
    glColor4fv(scratch);
    garbage();
    glStencilFunc(GL_EQUAL, n + 1, 255);
    glStencilOp(GL_KEEP, GL_KEEP, GL_KEEP);
    glDisable(GL_TEXTURE_2D);
    glVertexPointer(3, GL_FLOAT, 0, marker);
    glDrawElements(GL_TRIANGLES, 6, GL_UNSIGNED_INT, indexes);
    glEnable(GL_TEXTURE_2D);
}

static void frame(GLuint buffer, GLuint texture)
{
    int n;

    glClearColor(0.1f, 0.2f, 0.3f, 1.0f);
    glClearStencil(0);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT | GL_STENCIL_BUFFER_BIT);
    glEnable(GL_STENCIL_TEST);
    glEnable(GL_TEXTURE_2D);
    glEnableClientState(GL_VERTEX_ARRAY);
    for (n = 0; n < SURFACES; n++) surface(n, buffer, texture);
    glDisable(GL_STENCIL_TEST);
}

int main(void)
{
    static const unsigned char texels[4][4] = {{255, 255, 255, 255}, {255, 64, 64, 255}, {64, 255, 64, 255}, {64, 64, 255, 255}};
    static unsigned char pixels[SIZE * SIZE * 4];
    PIXELFORMATDESCRIPTOR pfd;
    unsigned int sum = 2166136261u, lit = 0;
    double start, surface_ns;
    GLuint texture = 0, buffer = 0;
    HGLRC context;
    HWND window;
    int i, n, format;
    HDC dc;

    window = CreateWindowExA(0, "static", "glmt batch test 4", WS_POPUP | WS_VISIBLE, 80, 80, SIZE, SIZE, NULL, NULL, NULL, NULL);
    if (!window || !(dc = GetDC(window)))
    {
        printf("batchtest4: no window\n");
        return 2;
    }
    memset(&pfd, 0, sizeof(pfd));
    pfd.nSize = sizeof(pfd);
    pfd.nVersion = 1;
    pfd.dwFlags = PFD_DRAW_TO_WINDOW | PFD_SUPPORT_OPENGL | PFD_DOUBLEBUFFER;
    pfd.iPixelType = PFD_TYPE_RGBA;
    pfd.cColorBits = 32;
    pfd.cDepthBits = 24;
    pfd.cStencilBits = 8;
    if (!(format = ChoosePixelFormat(dc, &pfd)) || !SetPixelFormat(dc, format, &pfd) || !(context = wglCreateContext(dc)) ||
        !wglMakeCurrent(dc, context))
    {
        printf("batchtest4: no OpenGL context (error %lu)\n", GetLastError());
        return 2;
    }
    printf("batchtest4: renderer %s, version %s\n", (const char *)glGetString(GL_RENDERER), (const char *)glGetString(GL_VERSION));

    p_glGenBuffersARB = (void *)wglGetProcAddress("glGenBuffersARB");
    p_glBindBufferARB = (void *)wglGetProcAddress("glBindBufferARB");
    p_glBufferDataARB = (void *)wglGetProcAddress("glBufferDataARB");
    p_glVertexAttribPointerARB = (void *)wglGetProcAddress("glVertexAttribPointerARB");
    p_glEnableVertexAttribArrayARB = (void *)wglGetProcAddress("glEnableVertexAttribArrayARB");
    p_glDisableVertexAttribArrayARB = (void *)wglGetProcAddress("glDisableVertexAttribArrayARB");
    p_glBindProgramARB = (void *)wglGetProcAddress("glBindProgramARB");
    p_glProgramStringARB = (void *)wglGetProcAddress("glProgramStringARB");
    p_glProgramEnvParameter4fvARB = (void *)wglGetProcAddress("glProgramEnvParameter4fvARB");
    p_glProgramLocalParameter4fvARB = (void *)wglGetProcAddress("glProgramLocalParameter4fvARB");
    if (!p_glGenBuffersARB || !p_glBindBufferARB || !p_glBufferDataARB || !p_glVertexAttribPointerARB || !p_glEnableVertexAttribArrayARB ||
        !p_glDisableVertexAttribArrayARB || !p_glBindProgramARB || !p_glProgramStringARB || !p_glProgramEnvParameter4fvARB ||
        !p_glProgramLocalParameter4fvARB)
    {
        printf("batchtest4: an extension function is missing (is this program named quake4.exe?)\n");
        return 2;
    }

    /* the quads of all surfaces in one buffer object; the marker's in the program's memory */
    for (n = 0; n < SURFACES; n++)
    {
        float x = (float)(n % 8) * 32.0f, y = (float)(n / 8) * 32.0f, w = 20.0f + (float)(n % 5) * 2.0f;
        struct vertex *v = &vertices[n * 4];

        memset(v, 0, 4 * sizeof(*v));
        v[0].xyz[0] = x,     v[0].xyz[1] = y;
        v[1].xyz[0] = x + w, v[1].xyz[1] = y,     v[1].st[0] = 1.0f;
        v[2].xyz[0] = x + w, v[2].xyz[1] = y + w, v[2].st[0] = 1.0f, v[2].st[1] = 1.0f;
        v[3].xyz[0] = x,     v[3].xyz[1] = y + w, v[3].st[1] = 1.0f;
        for (i = 0; i < 4; i++)
        {
            v[i].color[0] = (unsigned char)(255 - n * 2);
            v[i].color[1] = (unsigned char)(128 + i * 30);
            v[i].color[2] = (unsigned char)(n * 3);
            v[i].color[3] = 255;
        }
    }
    marker[1][0] = 8.0f;
    marker[2][0] = 8.0f, marker[2][1] = 8.0f;
    marker[3][1] = 8.0f;
    /* (names from the driver, as the game takes them: Wine keeps a table of its own for them) */
    p_glGenBuffersARB(1, &buffer);
    glGenTextures(1, &texture);
    p_glBindBufferARB(GL_ARRAY_BUFFER_ARB, buffer);
    p_glBufferDataARB(GL_ARRAY_BUFFER_ARB, sizeof(vertices), vertices, GL_STATIC_DRAW_ARB);
    p_glBindBufferARB(GL_ARRAY_BUFFER_ARB, 0);

    p_glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 1);
    p_glProgramStringARB(GL_VERTEX_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(vertex_program), vertex_program);
    p_glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, 2);
    p_glProgramStringARB(GL_FRAGMENT_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(fragment_program), fragment_program);
    if ((i = (int)glGetError()) != GL_NO_ERROR)
    {
        printf("batchtest4: OpenGL error 0x%04x while the buffer and the programs were made\n", i);
        return 2;
    }

    glViewport(0, 0, SIZE, SIZE);
    glMatrixMode(GL_PROJECTION);
    glLoadIdentity();
    glOrtho(0, SIZE, 0, SIZE, -1, 1);
    glMatrixMode(GL_MODELVIEW);
    glLoadIdentity();
    glBindTexture(GL_TEXTURE_2D, texture);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MIN_FILTER, GL_NEAREST);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_NEAREST);
    glTexImage2D(GL_TEXTURE_2D, 0, GL_RGBA, 2, 2, 0, GL_RGBA, GL_UNSIGNED_BYTE, texels);
    glDisable(GL_DEPTH_TEST);

    /* the picture, in a frame of its own: its call hash is the one the two runs are compared by */
    SwapBuffers(dc);
    frame(buffer, texture);
    glReadPixels(0, 0, SIZE, SIZE, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    for (i = 0; i < SIZE * SIZE * 4; i++) sum = (sum ^ pixels[i]) * 16777619u;
    for (i = 0; i < SIZE * SIZE; i++) lit += pixels[i * 4] > 60 || pixels[i * 4 + 1] > 80;
    printf("batchtest4: picture checksum %08x, %u of %u pixels drawn on, GL error 0x%04x\n", sum, lit, (unsigned)(SIZE * SIZE),
           glGetError());
    printf("batchtest4: pixel (10,10) %u %u %u, (6,6) %u %u %u, (170,200) %u %u %u, (30,30) %u %u %u\n",
           pixels[(10 * SIZE + 10) * 4], pixels[(10 * SIZE + 10) * 4 + 1], pixels[(10 * SIZE + 10) * 4 + 2],
           pixels[(6 * SIZE + 6) * 4], pixels[(6 * SIZE + 6) * 4 + 1], pixels[(6 * SIZE + 6) * 4 + 2],
           pixels[(200 * SIZE + 170) * 4], pixels[(200 * SIZE + 170) * 4 + 1], pixels[(200 * SIZE + 170) * 4 + 2],
           pixels[(30 * SIZE + 30) * 4], pixels[(30 * SIZE + 30) * 4 + 1], pixels[(30 * SIZE + 30) * 4 + 2]);
    SwapBuffers(dc);

    /* whole surfaces: 1,000 frames of 64 (32 state calls and 2 draws each) */
    start = now_ms();
    for (i = 0; i < 1000; i++) frame(buffer, texture);
    glFinish();
    surface_ns = (now_ms() - start) * 1e6 / (1000.0 * SURFACES);
    printf("batchtest4: a surface (32 state calls, 2 draws) %.0f ns, so %.2f ms for a frame of 300 surfaces\n", surface_ns,
           surface_ns * 300.0 / 1e6);

    /* and the picture once more after all that, to see that the state is still what it was */
    SwapBuffers(dc);
    frame(buffer, texture);
    glReadPixels(0, 0, SIZE, SIZE, GL_RGBA, GL_UNSIGNED_BYTE, pixels);
    for (sum = 2166136261u, i = 0; i < SIZE * SIZE * 4; i++) sum = (sum ^ pixels[i]) * 16777619u;
    printf("batchtest4: picture checksum at the end %08x\n", sum);

    wglMakeCurrent(NULL, NULL);
    wglDeleteContext(context);
    ReleaseDC(window, dc);
    DestroyWindow(window);
    return 0;
}
