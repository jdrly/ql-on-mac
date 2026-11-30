/* nameprobe: which OpenGL a program gets by its file name alone, said without an OpenGL context
 * and without a picture. A 32-bit Windows program; scripts/nameprobe.zsh copies it under the
 * names to ask about and runs each copy under the engine's Wine.
 *
 * Two lists in the engine decide by the program's name (patches/wine, patches/wine-q4):
 *   - opengl32's: whether the program's OpenGL calls cross in batches, and with which table.
 *     Wine's opengl32 says so on stderr when it is loaded; linking it is all this needs.
 *   - the Mac driver's: whether the program's OpenGL is glmt's. The driver decides when the
 *     first pixel format is asked for; glmt then writes the program's name and its row to its
 *     log (GLMT_LOG, with the name in it).
 *
 *   nameprobe.exe           loads opengl32 and asks a window that is never shown for its
 *                           pixel formats: both lists answer
 *   nameprobe.exe load      loads opengl32 only: for a name that must NOT be glmt's, so that
 *                           nothing of the engine's own OpenGL is even set up
 *
 * It makes no context, calls no gl function and shows no window. */
#include <windows.h>
#include <stdio.h>
#include <string.h>

int main(int argc, char **argv)
{
    PIXELFORMATDESCRIPTOR pfd;
    HWND window;
    HDC dc;

    /* (a call into opengl32, so that the DLL is loaded whatever the linker would drop) */
    if (wglGetCurrentContext()) return 3;
    if (argc > 1 && !strcmp(argv[1], "load"))
    {
        printf("nameprobe: opengl32 is loaded; no pixel format was asked for\n");
        return 0;
    }
    window = CreateWindowExA(0, "static", "glmt name probe", WS_POPUP, 0, 0, 16, 16, NULL, NULL, NULL, NULL);
    if (!window || !(dc = GetDC(window)))
    {
        printf("nameprobe: no window\n");
        return 2;
    }
    memset(&pfd, 0, sizeof(pfd));
    printf("nameprobe: %d pixel formats\n", DescribePixelFormat(dc, 1, sizeof(pfd), &pfd));
    return 0;
}
