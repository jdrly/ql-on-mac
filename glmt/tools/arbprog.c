/* arbprog: ARB vertex and fragment programs from files through glmt's translator, without a game.
 *
 *   arbprog [-o folder] file...
 *
 * A file is cut as id Tech 4 cuts it (neo/renderer/draw_arb2.cpp, R_LoadARBProgram in Doom 3's
 * source): one file may hold a vertex program and a fragment program, each from its "!!ARB" header
 * to the first "END" after it. For every program a line says what it is made of, or where and why
 * it is refused. With -o, each accepted program is written as <folder>/<file>.<vp|fp>.metal: the
 * prelude and the function, a file Metal's compiler takes (`make progcheck` on a Mac).
 *
 * It is how a game's own programs are looked at once they are unpacked into work/ (they are game
 * data and stay out of the repository). The exit code is the number of programs refused. */
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "arbprog.h"

static char *read_file(const char *path, size_t *len)
{
    FILE *f = fopen(path, "rb");
    char *data = NULL;
    long size;

    if (!f) return NULL;
    if (!fseek(f, 0, SEEK_END) && (size = ftell(f)) >= 0 && !fseek(f, 0, SEEK_SET) && (data = malloc((size_t)size + 1)))
    {
        *len = fread(data, 1, (size_t)size, f);
        data[*len] = 0;
    }
    fclose(f);
    return data;
}

/* Returns 1 if the file has such a program and it is refused. */
static int translate(const char *path, const char *text, int target, const char *folder)
{
    const char *kind = target == GLMT_ARB_VERTEX ? "vp" : "fp";
    const char *start = strstr(text, target == GLMT_ARB_VERTEX ? "!!ARBvp" : "!!ARBfp"), *end, *name;
    struct glmt_arb_program *p;
    struct glmt_arb_error error;
    char function[80], out[1024], *msl;
    unsigned textures = 0;
    size_t n = 0;

    if (!start) return 0;
    if (!(end = strstr(start, "END")))
    {
        printf("%s: %s: END not found\n", path, kind);
        return 1;
    }
    if (!(p = glmt_arb_parse(target, start, (size_t)(end - start) + 3, &error)))
    {
        int line = 1;
        for (const char *ch = start; ch < start + error.position; ch++) line += *ch == '\n';
        printf("%s: %s: REFUSED at byte %d (line %d of the program): %s\n", path, kind, error.position, line, error.message);
        return 1;
    }
    for (unsigned i = 0; i < GLMT_ARB_TEX_UNITS; i++) textures += (p->tex_units >> i) & 1;
    printf("%s: %s: %u instructions, %u temporaries, %u parameters in the buffer, inputs 0x%04x, outputs 0x%04x, %u textures%s\n",
           path, kind, p->ins_count, p->temp_count, p->slot_count, p->inputs, p->outputs, textures,
           p->position_invariant ? ", position invariant" : "");

    /* the function's name: the file's, with what is no letter or digit taken out */
    name = strrchr(path, '/') ? strrchr(path, '/') + 1 : path;
    n = (size_t)snprintf(function, sizeof(function), "%s_", kind);
    for (; *name && n < sizeof(function) - 1; name++)
        if ((*name >= 'a' && *name <= 'z') || (*name >= 'A' && *name <= 'Z') || (*name >= '0' && *name <= '9')) function[n++] = *name;
    function[n] = 0;
    if (folder && (msl = glmt_arb_msl(p, function)))
    {
        FILE *f;

        name = strrchr(path, '/') ? strrchr(path, '/') + 1 : path;
        snprintf(out, sizeof(out), "%s/%s.%s.metal", folder, name, kind);
        if ((f = fopen(out, "wb")))
        {
            fprintf(f, "%s%s", glmt_arb_msl_prelude, msl);
            fclose(f);
        }
        else printf("%s: can not be written\n", out);
        free(msl);
    }
    glmt_arb_free(p);
    return 0;
}

int main(int argc, char **argv)
{
    const char *folder = NULL;
    int refused = 0, files = 0;

    for (int i = 1; i < argc; i++)
    {
        size_t len = 0;
        char *text;

        if (!strcmp(argv[i], "-o") && i + 1 < argc)
        {
            folder = argv[++i];
            continue;
        }
        if (!(text = read_file(argv[i], &len)))
        {
            printf("%s: can not be read\n", argv[i]);
            refused++;
            continue;
        }
        files++;
        refused += translate(argv[i], text, GLMT_ARB_VERTEX, folder);
        refused += translate(argv[i], text, GLMT_ARB_FRAGMENT, folder);
        free(text);
    }
    if (!files) printf("usage: arbprog [-o folder] file...\n");
    else printf("%d files, %d programs refused\n", files, refused);
    return refused;
}
