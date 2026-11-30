/* GL_ARB_vertex_program and GL_ARB_fragment_program: program objects and their parameters.
 *
 * id Tech 4 draws its lit surfaces with these (Doom 3's GPL source, neo/renderer/draw_arb2.cpp). Its
 * programs are text files it hands over once, at start and when a material that names one is
 * parsed, under names it never generated (R_LoadARBProgram: PROG_USER + index). */
#include <stdlib.h>
#include <string.h>

#include <stdio.h>

#include "api.h"
#include "arbprog.h"
#include "internal.h"

/* Names are small numbers the game counts up itself, so the table is indexed by name. */
#define MAX_PROGRAM_NAME (1u << 16)

static int target_index(GLenum target)
{
    return target == GL_VERTEX_PROGRAM_ARB ? GLMT_PROGRAM_VERTEX : target == GL_FRAGMENT_PROGRAM_ARB ? GLMT_PROGRAM_FRAGMENT : -1;
}

struct glmt_program *glmt_program_lookup(struct glmt_share *share, GLuint name)
{
    return name && name < share->program_capacity ? share->programs[name] : NULL;
}

static struct glmt_program *program_create(struct glmt_share *share, GLuint name, GLenum target)
{
    struct glmt_program *p;

    if (name >= MAX_PROGRAM_NAME) return NULL;
    if (name >= share->program_capacity)
    {
        uint32_t capacity = share->program_capacity ? share->program_capacity : 256;
        struct glmt_program **programs;

        while (capacity <= name) capacity *= 2;
        if (!(programs = realloc(share->programs, capacity * sizeof(*programs)))) return NULL;
        memset(programs + share->program_capacity, 0, (capacity - share->program_capacity) * sizeof(*programs));
        share->programs = programs;
        share->program_capacity = capacity;
    }
    if (!(p = calloc(1, sizeof(*p)))) return NULL;
    p->name = name;
    p->target = target;
    share->programs[name] = p;
    return p;
}

void glmt_programs_release(struct glmt_share *share, struct glmt_backend *be)
{
    for (uint32_t i = 0; i < share->program_capacity; i++)
    {
        struct glmt_program *p = share->programs[i];

        if (!p) continue;
        if (p->be_program && be->program_destroy) be->program_destroy(be, p->be_program);
        glmt_arb_free(p->arb);
        free(p->msl);
        free(p);
    }
    free(share->programs);
}

void glmt_program_init(struct glmt_context *c) { c->program_error_position = -1; }

void glmt_program_destroy(struct glmt_context *c)
{
    free(c->program_env[GLMT_PROGRAM_VERTEX]);
    free(c->program_env[GLMT_PROGRAM_FRAGMENT]);
}

void glmt_glGenProgramsARB(GLsizei n, GLuint *programs)
{
    GLMT_CONTEXT();
    struct glmt_share *share = c->share;

    if (n < 0)
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    for (GLsizei i = 0; i < n; i++)
    {
        /* above the names the game makes up itself, and past any it bound already */
        if (share->next_program < 0x4000) share->next_program = 0x4000;
        while (glmt_program_lookup(share, share->next_program)) share->next_program++;
        programs[i] = share->next_program++;
    }
}

void glmt_glBindProgramARB(GLenum target, GLuint program)
{
    GLMT_CONTEXT();
    GLMT_HASH((double)target, (double)program);
    int index = target_index(target);
    struct glmt_program *p;

    GLMT_TRACE_ARGS("target 0x%04x, program %u", target, program);
    if (index < 0)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    if (program)
    {
        if (!(p = glmt_program_lookup(c->share, program)) && !(p = program_create(c->share, program, target)))
        {
            glmt_set_error(c, GL_OUT_OF_MEMORY);
            return;
        }
        /* a name stays with the target it was first bound to */
        if (p->target != target)
        {
            glmt_set_error(c, GL_INVALID_OPERATION);
            return;
        }
    }
    c->bound_program[index] = program;
}

/* GLMT_PROGRAM_DUMP=<folder>: every program the game hands over is written there as it came
 * (<hash>.vp or .fp) and as it was translated (<hash>.metal, with the prelude: a file Metal's
 * compiler takes), or with the reason it was refused (<hash>.error). */
static void dump(const struct glmt_program *p, const char *text, size_t len, const char *msl, const char *error)
{
    const char *folder = getenv("GLMT_PROGRAM_DUMP");
    char path[1024];
    FILE *f;

    if (!folder || !*folder) return;
    snprintf(path, sizeof(path), "%s/%016llx.%s", folder, (unsigned long long)p->hash, p->target == GL_VERTEX_PROGRAM_ARB ? "vp" : "fp");
    if ((f = fopen(path, "wb")))
    {
        fwrite(text, 1, len, f);
        fclose(f);
    }
    snprintf(path, sizeof(path), "%s/%016llx.%s", folder, (unsigned long long)p->hash, msl ? "metal" : "error");
    if ((f = fopen(path, "wb")))
    {
        if (msl) fprintf(f, "%s%s", glmt_arb_msl_prelude, msl);
        else fprintf(f, "%s\n", error);
        fclose(f);
    }
}

void glmt_glProgramStringARB(GLenum target, GLenum format, GLsizei len, const void *string)
{
    GLMT_CONTEXT();
    int index = target_index(target);
    struct glmt_program *p;
    struct glmt_arb_program *arb;
    struct glmt_arb_error error;
    char function[40], *msl;
    uint64_t hash = 0xcbf29ce484222325ull; /* FNV-1a */

    if (index < 0 || format != GL_PROGRAM_FORMAT_ASCII_ARB)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    /* (program 0 is the target's default program, which glmt does not keep: the game binds its own) */
    if (!(p = glmt_program_lookup(c->share, c->bound_program[index])) || len < 0 || !string)
    {
        glmt_set_error(c, GL_INVALID_OPERATION);
        return;
    }
    for (GLsizei i = 0; i < len; i++) hash = (hash ^ ((const uint8_t *)string)[i]) * 0x100000001b3ull;
    snprintf(function, sizeof(function), "glmt_%s_%016llx", index == GLMT_PROGRAM_VERTEX ? "vp" : "fp", (unsigned long long)hash);

    arb = glmt_arb_parse(index == GLMT_PROGRAM_VERTEX ? GLMT_ARB_VERTEX : GLMT_ARB_FRAGMENT, string, (size_t)len, &error);
    msl = arb ? glmt_arb_msl(arb, function) : NULL;
    if (arb && !msl)
    {
        glmt_arb_free(arb);
        glmt_set_error(c, GL_OUT_OF_MEMORY);
        return;
    }
    if (!arb)
    {
        /* The program the name had stays as it was. The game asks for the position and the text. */
        struct glmt_program refused = {.target = target, .hash = hash};

        c->program_error_position = error.position;
        snprintf(c->program_error, sizeof(c->program_error), "%s", error.message);
        glmt_log("glmt: %s program %u is refused at byte %d: %s", index == GLMT_PROGRAM_VERTEX ? "vertex" : "fragment", p->name,
                 error.position, error.message);
        dump(&refused, string, (size_t)len, NULL, error.message);
        glmt_set_error(c, GL_INVALID_OPERATION);
        return;
    }
    c->program_error_position = -1;
    c->program_error[0] = 0;
    glmt_arb_free(p->arb);
    free(p->msl);
    p->arb = arb;
    p->msl = msl;
    p->hash = hash;
    p->serial++;
    /* Compiled now, while the game loads, and never at a draw. Draws already in the stream use the
     * function the name had. */
    if (c->be->program_create)
    {
        glmt_flush_packets(c);
        if (p->be_program) c->be->program_destroy(c->be, p->be_program);
        if (!(p->be_program = c->be->program_create(c->be, index == GLMT_PROGRAM_FRAGMENT, msl, function)))
            glmt_log("glmt: %s program %u was translated, and the backend does not take the result: its draws are left out",
                     index == GLMT_PROGRAM_VERTEX ? "vertex" : "fragment", p->name);
    }
    /* (always: a traced frame names programs by number, and this line says which text a number is) */
    glmt_log("glmt: %s program %u: %u instructions, %u parameters in the buffer, function %s",
             index == GLMT_PROGRAM_VERTEX ? "vertex" : "fragment", p->name, arb->ins_count, arb->slot_count, function);
    dump(p, string, (size_t)len, msl, NULL);
}

void glmt_glProgramEnvParameter4fvARB(GLenum target, GLuint index, const GLfloat *params)
{
    GLMT_CONTEXT();
    /* (the vector and not its address: a batch hands over a copy) */
    GLMT_HASH((double)target, (double)index);
    GLMT_HASH_DATA(params, 4 * sizeof(GLfloat));
    int t = target_index(target);

    if (t < 0)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    if (index >= GLMT_PROGRAM_ENV)
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    if (!c->program_env[t] && !(c->program_env[t] = calloc(GLMT_PROGRAM_ENV, sizeof(*c->program_env[t]))))
    {
        glmt_set_error(c, GL_OUT_OF_MEMORY);
        return;
    }
    memcpy(c->program_env[t][index], params, 4 * sizeof(float));
}

void glmt_glProgramLocalParameter4fvARB(GLenum target, GLuint index, const GLfloat *params)
{
    GLMT_CONTEXT();
    /* (the vector and not its address: a batch hands over a copy) */
    GLMT_HASH((double)target, (double)index);
    GLMT_HASH_DATA(params, 4 * sizeof(GLfloat));
    int t = target_index(target);
    struct glmt_program *p;

    if (t < 0)
    {
        glmt_set_error(c, GL_INVALID_ENUM);
        return;
    }
    if (index >= GLMT_PROGRAM_LOCAL)
    {
        glmt_set_error(c, GL_INVALID_VALUE);
        return;
    }
    if (!(p = glmt_program_lookup(c->share, c->bound_program[t])))
    {
        glmt_set_error(c, GL_INVALID_OPERATION);
        return;
    }
    memcpy(p->local[index], params, 4 * sizeof(float));
}

/* ---- a program's parameters for a draw ---- */

/* A state matrix as OpenGL stores it (columns), by the names a program gives it. */
static void state_matrix(struct glmt_context *c, const struct glmt_arb_param *param, float m[16])
{
    float inverse[16];

    switch (param->matrix)
    {
    case ARB_MATRIX_MODELVIEW: memcpy(m, glmt_top(&c->modelview), 16 * sizeof(float)); break;
    case ARB_MATRIX_PROJECTION: memcpy(m, glmt_top(&c->projection), 16 * sizeof(float)); break;
    /* the same product, in the same order, as the fixed-function path's: a surface drawn once by
     * each has to land on the same depth */
    case ARB_MATRIX_MVP: glmt_matrix_multiply(m, glmt_top(&c->projection), glmt_top(&c->modelview)); break;
    case ARB_MATRIX_TEXTURE:
        if (param->index < GLMT_STATE_TEX_UNITS) memcpy(m, glmt_top(&c->texture_matrix[param->index]), 16 * sizeof(float));
        else glmt_matrix_identity(m);
        break;
    /* (the program matrices, glMatrixMode(GL_MATRIX0_ARB + n): glmt keeps none, they are identity) */
    default: glmt_matrix_identity(m); break;
    }
    if (param->modifier == ARB_MATRIX_INVERSE || param->modifier == ARB_MATRIX_INVTRANS)
    {
        if (glmt_matrix_invert(inverse, m)) memcpy(m, inverse, sizeof(inverse));
        else glmt_matrix_identity(m);
    }
    if (param->modifier == ARB_MATRIX_TRANSPOSE || param->modifier == ARB_MATRIX_INVTRANS)
        for (int i = 0; i < 4; i++)
            for (int j = i + 1; j < 4; j++)
            {
                float t = m[i * 4 + j];
                m[i * 4 + j] = m[j * 4 + i];
                m[j * 4 + i] = t;
            }
}

uint32_t glmt_program_parameters(struct glmt_context *c, const struct glmt_program *p, float (*out)[4])
{
    const struct glmt_arb_program *arb = p ? p->arb : NULL;
    int target;
    /* a program names a matrix four times, a row each: worked out once */
    const struct glmt_arb_param *cached = NULL;
    float m[16];

    if (!arb) return 0;
    target = arb->target == GLMT_ARB_VERTEX ? GLMT_PROGRAM_VERTEX : GLMT_PROGRAM_FRAGMENT;
    for (uint32_t i = 0; i < arb->param_count; i++)
    {
        const struct glmt_arb_param *param = &arb->params[i];
        float *v;

        if (param->slot < 0) continue;
        v = out[param->slot];
        switch (param->kind)
        {
        case ARB_PARAM_ENV:
            if (param->index < GLMT_PROGRAM_ENV && c->program_env[target]) memcpy(v, c->program_env[target][param->index], 4 * sizeof(float));
            else memset(v, 0, 4 * sizeof(float));
            break;
        case ARB_PARAM_LOCAL:
            if (param->index < GLMT_PROGRAM_LOCAL) memcpy(v, p->local[param->index], 4 * sizeof(float));
            else memset(v, 0, 4 * sizeof(float));
            break;
        case ARB_PARAM_MATRIX:
            if (!cached || cached->matrix != param->matrix || cached->modifier != param->modifier || cached->index != param->index)
            {
                state_matrix(c, param, m);
                cached = param;
            }
            /* row r of a matrix stored by columns */
            for (int col = 0; col < 4; col++) v[col] = m[col * 4 + param->row];
            break;
        case ARB_PARAM_DEPTH_RANGE:
            v[0] = (float)c->depth_near;
            v[1] = (float)c->depth_far;
            v[2] = (float)(c->depth_far - c->depth_near);
            v[3] = 0.0f;
            break;
        case ARB_PARAM_TEXENV_COLOR:
            if (param->index < GLMT_STATE_TEX_UNITS) memcpy(v, c->unit[param->index].env_color, 4 * sizeof(float));
            else memset(v, 0, 4 * sizeof(float));
            break;
        case ARB_PARAM_WINDOW:
            v[0] = c->surface ? (float)c->surface->width : 0.0f;
            v[1] = c->surface ? (float)c->surface->height : 0.0f;
            v[2] = v[3] = 0.0f;
            break;
        /* glFog is not kept by glmt: OpenGL's initial fog, black, density 1, from 0 to 1 */
        case ARB_PARAM_FOG_PARAMS:
            v[0] = 1.0f, v[1] = 0.0f, v[2] = 1.0f, v[3] = 1.0f;
            break;
        default: memset(v, 0, 4 * sizeof(float)); break;
        }
    }
    return arb->slot_count;
}
