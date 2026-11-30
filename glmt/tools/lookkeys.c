/* lookkeys: presses keys for a game inside a Wine session. A small 32-bit Windows program.
 *
 * What it is for: the looks an agent takes at a game it started itself on a server of its own
 * (scripts/q4.zsh look), where nobody sits at the keyboard: ready up, follow a player as a
 * spectator, fire, change weapon, show the scoreboard.
 *
 * What it is not for: NEVER with a game that is connected to somebody else's server. It is input
 * made by a program, and on a public server that is what a cheat is. scripts/q4.zsh keys refuses
 * unless the session is a look on a server of its own; do not run this any other way.
 *
 * What it touches: Wine's own input queue (SendInput), which reaches the window that has the
 * focus inside the Wine session. Nothing of macOS: the Mac's keyboard and its frontmost
 * application are not involved. And it sends nothing unless that window belongs to the program
 * named in its first argument.
 *
 *   lookkeys.exe quake4.exe STEP...
 *     NAME     press and release (held 80 ms)
 *     +NAME    press and hold        -NAME    release
 *     123      wait so many milliseconds
 *     MOVE:DX:DY   move the mouse by so many counts (relative, in steps of 5 counts every 2 ms:
 *                  Wine doubles an injected step of more than 6 counts, as Windows' pointer
 *                  acceleration does, win32u's update_mouse_coords)
 *     M1 M2 M3     a mouse button (left, right, middle), with + and - as for keys
 *   names: RCTRL LCTRL TAB SPACE ENTER ESC UP DOWN LEFT RIGHT F1 to F12, a digit as D0 to D9,
 *          a letter as itself (A to Z)
 */
#include <windows.h>

#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static int key_of(const char *name, int *extended)
{
    static const struct
    {
        const char *name;
        int vk, extended;
    } keys[] = {
        {"RCTRL", VK_RCONTROL, 1}, {"LCTRL", VK_LCONTROL, 0}, {"TAB", VK_TAB, 0},   {"SPACE", VK_SPACE, 0},
        {"ENTER", VK_RETURN, 0},   {"ESC", VK_ESCAPE, 0},     {"UP", VK_UP, 1},     {"DOWN", VK_DOWN, 1},
        {"LEFT", VK_LEFT, 1},      {"RIGHT", VK_RIGHT, 1},
    };

    *extended = 0;
    for (size_t i = 0; i < sizeof(keys) / sizeof(keys[0]); i++)
        if (!_stricmp(name, keys[i].name))
        {
            *extended = keys[i].extended;
            return keys[i].vk;
        }
    if ((name[0] == 'F' || name[0] == 'f') && name[1] && atoi(name + 1) >= 1 && atoi(name + 1) <= 12) return VK_F1 + atoi(name + 1) - 1;
    if ((name[0] == 'D' || name[0] == 'd') && name[1] >= '0' && name[1] <= '9' && !name[2]) return '0' + (name[1] - '0');
    if (!name[1] && ((name[0] >= 'A' && name[0] <= 'Z') || (name[0] >= 'a' && name[0] <= 'z'))) return name[0] & ~0x20;
    return 0;
}

static void press(int vk, int extended, int up)
{
    INPUT in;

    memset(&in, 0, sizeof(in));
    in.type = INPUT_KEYBOARD;
    in.ki.wVk = (WORD)vk;
    /* (the scan code too: a game that reads the keyboard through DirectInput goes by it) */
    in.ki.wScan = (WORD)MapVirtualKeyA((UINT)(vk == VK_RCONTROL ? VK_CONTROL : vk), MAPVK_VK_TO_VSC);
    in.ki.dwFlags = (extended ? KEYEVENTF_EXTENDEDKEY : 0) | (up ? KEYEVENTF_KEYUP : 0);
    SendInput(1, &in, sizeof(in));
}

/* Whether the window with the focus in this Wine session belongs to the named program. */
static int focus_is(const char *program)
{
    HWND window = GetForegroundWindow();
    char path[MAX_PATH] = "", title[128] = "";
    DWORD pid = 0, size = sizeof(path);
    HANDLE process;
    const char *base;

    if (!window)
    {
        printf("lookkeys: no window has the focus in this Wine session: nothing sent\n");
        return 0;
    }
    GetWindowThreadProcessId(window, &pid);
    GetWindowTextA(window, title, sizeof(title));
    if ((process = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid)))
    {
        QueryFullProcessImageNameA(process, 0, path, &size);
        CloseHandle(process);
    }
    base = strrchr(path, '\\') ? strrchr(path, '\\') + 1 : path;
    if (_stricmp(base, program))
    {
        printf("lookkeys: the focus is with \"%s\" (%s), not with %s: nothing sent\n", title, base[0] ? base : "an unknown program", program);
        return 0;
    }
    return 1;
}

/* A mouse button: 1 left, 2 right, 3 middle. */
static void button(int n, int up)
{
    static const DWORD down_flag[] = {MOUSEEVENTF_LEFTDOWN, MOUSEEVENTF_RIGHTDOWN, MOUSEEVENTF_MIDDLEDOWN};
    static const DWORD up_flag[] = {MOUSEEVENTF_LEFTUP, MOUSEEVENTF_RIGHTUP, MOUSEEVENTF_MIDDLEUP};
    INPUT in;

    memset(&in, 0, sizeof(in));
    in.type = INPUT_MOUSE;
    in.mi.dwFlags = up ? up_flag[n - 1] : down_flag[n - 1];
    SendInput(1, &in, sizeof(in));
}

/* Relative mouse movement in steps of 5 counts every 2 ms (a larger step would be doubled by
 * Wine's pointer acceleration for injected moves: measured 2026-11-23, 88 degrees where the game
 * turns 44 for 1,000 counts in steps of 20). */
static void move(int dx, int dy)
{
    int steps = (abs(dx) > abs(dy) ? abs(dx) : abs(dy)) / 5 + 1, done_x = 0, done_y = 0;

    for (int i = 1; i <= steps; i++)
    {
        INPUT in;

        memset(&in, 0, sizeof(in));
        in.type = INPUT_MOUSE;
        in.mi.dwFlags = MOUSEEVENTF_MOVE;
        in.mi.dx = dx * i / steps - done_x;
        in.mi.dy = dy * i / steps - done_y;
        done_x += in.mi.dx;
        done_y += in.mi.dy;
        if (in.mi.dx || in.mi.dy) SendInput(1, &in, sizeof(in));
        Sleep(2);
    }
}

int main(int argc, char **argv)
{
    int sent = 0;

    if (argc < 3)
    {
        printf("usage: lookkeys.exe PROGRAM.exe STEP...   (see the head of lookkeys.c; never with an online game)\n");
        return 2;
    }
    if (!focus_is(argv[1])) return 3;
    for (int i = 2; i < argc; i++)
    {
        const char *step = argv[i];
        int extended, vk;

        if (step[0] >= '0' && step[0] <= '9')
        {
            Sleep((DWORD)atoi(step));
            continue;
        }
        if (!strncmp(step, "MOVE:", 5))
        {
            int dx = 0, dy = 0;

            if (sscanf(step + 5, "%d:%d", &dx, &dy) < 1)
            {
                printf("lookkeys: no movement in \"%s\"\n", step);
                return 2;
            }
            if (!focus_is(argv[1])) return 3;
            move(dx, dy);
            sent++;
            continue;
        }
        {
            const char *name = step + (step[0] == '+' || step[0] == '-');

            if (name[0] == 'M' && name[1] >= '1' && name[1] <= '3' && !name[2])
            {
                if (!focus_is(argv[1])) return 3;
                if (step[0] != '-') button(name[1] - '0', 0);
                if (step[0] != '+' && step[0] != '-') Sleep(80);
                if (step[0] != '+') button(name[1] - '0', 1);
                sent++;
                continue;
            }
        }
        if (!(vk = key_of(step + (step[0] == '+' || step[0] == '-'), &extended)))
        {
            printf("lookkeys: no key \"%s\"\n", step);
            return 2;
        }
        /* (the focus may have moved while this waited) */
        if (!focus_is(argv[1])) return 3;
        if (step[0] != '-') press(vk, extended, 0);
        if (step[0] != '+' && step[0] != '-') Sleep(80);
        if (step[0] != '+') press(vk, extended, 1);
        sent++;
    }
    printf("lookkeys: %d steps sent to %s\n", sent, argv[1]);
    return 0;
}
