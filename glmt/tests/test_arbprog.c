/* ARB vertex and fragment programs: the parser (src/arbprog.c) and the entry points (src/program.c).
 *
 * The programs here are written for these tests and are nobody else's: a game's programs are game
 * data and stay out of the repository, in whole and in part. What an instruction means is checked by running
 * the parsed program on the CPU (arbeval.c); the Metal text is checked for what it must contain
 * here, and by Metal's compiler on a Mac (tools/arbprog.c writes the files). */
#include <stdlib.h>
#include <string.h>

#include "api.h"
#include "arbeval.h"
#include "arbprog.h"
#include "check.h"
#include "internal.h"
#include "record.h"

static struct glmt_arb_error error;

static struct glmt_arb_program *parse(int target, const char *text) { return glmt_arb_parse(target, text, strlen(text), &error); }

/* The slot of the parameter a program reads as program.env[index] (or .local), -1 if it does not. */
static int slot_of(const struct glmt_arb_program *p, int kind, unsigned index)
{
    for (uint32_t i = 0; i < p->param_count; i++)
        if (p->params[i].kind == kind && p->params[i].index == index) return p->params[i].slot;
    return -1;
}

static int matrix_slot(const struct glmt_arb_program *p, int matrix, int modifier, unsigned row)
{
    for (uint32_t i = 0; i < p->param_count; i++)
        if (p->params[i].kind == ARB_PARAM_MATRIX && p->params[i].matrix == matrix && p->params[i].modifier == modifier &&
            p->params[i].row == row)
            return p->params[i].slot;
    return -1;
}

static void set4(float *v, float x, float y, float z, float w)
{
    v[0] = x;
    v[1] = y;
    v[2] = z;
    v[3] = w;
}

#define CHECK4(v, x, y, z, w) \
    do \
    { \
        CHECK_NEAR((v)[0], x); \
        CHECK_NEAR((v)[1], y); \
        CHECK_NEAR((v)[2], z); \
        CHECK_NEAR((v)[3], w); \
    } while (0)

/* ---- a vertex program of this test's own: the fixed-function position, the vertex pushed along
 * its normal, texture coordinates through two rows, a color scaled and offset ---- */
static const char lit_vp[] =
    "!!ARBvp1.0\n"
    "OPTION ARB_position_invariant;\n"
    "# glmt's test: no game's program\n"
    "PARAM push = program.env[4];\n"
    "PARAM tint = { 0.5, 0.5, 0.5, 1 };\n"
    "ATTRIB uv = vertex.attrib[8];\n"
    "TEMP moved, shade;\n"
    "MUL moved, vertex.normal, push.w;\n"
    "ADD moved, moved, vertex.position;\n"
    "SUB result.texcoord[0], moved, push;\n"
    "DP4 result.texcoord[1].x, uv, program.env[10];\n"
    "DP4 result.texcoord[1].y, uv, program.env[11];\n"
    "DP3 result.texcoord[2].x, vertex.attrib[9], vertex.attrib[10];\n"
    "MAD shade, vertex.color, program.env[16], program.env[17];\n"
    "MUL result.color, shade, tint;\n"
    "END\n"
    "anything after END is not the program's\n";

static void test_vertex_program(void)
{
    struct glmt_arb_program *p;
    struct arb_eval e;
    char *msl;

    current_test = "arb: a vertex program";
    p = parse(GLMT_ARB_VERTEX, lit_vp);
    CHECK(p != NULL);
    if (!p)
    {
        printf("  %d: %s\n", error.position, error.message);
        return;
    }
    CHECK_EQ(error.position, -1);
    CHECK(p->position_invariant);
    CHECK_EQ(p->ins_count, 8);
    CHECK_EQ(p->temp_count, 2);
    /* position, normal, color and three generic attributes */
    CHECK_EQ(p->inputs, (1u << 0) | (1u << 2) | (1u << 3) | (1u << 8) | (1u << 9) | (1u << 10));
    CHECK_EQ(p->outputs, (1u << ARB_VARY_POSITION) | (1u << ARB_VARY_COLOR0) | (7u << ARB_VARY_TEXCOORD0));
    /* four rows of the mvp matrix and five program.env vectors; the constant takes no slot */
    CHECK_EQ(p->slot_count, 9);
    CHECK(slot_of(p, ARB_PARAM_ENV, 4) >= 0 && slot_of(p, ARB_PARAM_ENV, 17) >= 0);
    CHECK_EQ(slot_of(p, ARB_PARAM_ENV, 5), -1);

    memset(&e, 0, sizeof(e));
    /* an mvp that doubles x, keeps y, puts z + 1 into z and w into w */
    set4(e.slot[matrix_slot(p, ARB_MATRIX_MVP, ARB_MATRIX_AS_IS, 0)], 2, 0, 0, 0);
    set4(e.slot[matrix_slot(p, ARB_MATRIX_MVP, ARB_MATRIX_AS_IS, 1)], 0, 1, 0, 0);
    set4(e.slot[matrix_slot(p, ARB_MATRIX_MVP, ARB_MATRIX_AS_IS, 2)], 0, 0, 1, 1);
    set4(e.slot[matrix_slot(p, ARB_MATRIX_MVP, ARB_MATRIX_AS_IS, 3)], 0, 0, 0, 1);
    set4(e.slot[slot_of(p, ARB_PARAM_ENV, 4)], 10, 20, 30, 2);
    set4(e.slot[slot_of(p, ARB_PARAM_ENV, 10)], 2, 0, 0, 0.25f);
    set4(e.slot[slot_of(p, ARB_PARAM_ENV, 11)], 0, 3, 0, 0.5f);
    set4(e.slot[slot_of(p, ARB_PARAM_ENV, 16)], -1, -1, -1, -1);
    set4(e.slot[slot_of(p, ARB_PARAM_ENV, 17)], 1, 1, 1, 1);
    set4(e.input[0], 1, 2, 3, 1);
    set4(e.input[2], 0, 0, 1, 0);
    set4(e.input[3], 0.25f, 0.5f, 1, 0);
    set4(e.input[8], 0.5f, 0.25f, 0, 1);
    set4(e.input[9], 1, 2, 0, 0);
    set4(e.input[10], 3, 4, 0, 0);
    arb_eval(p, &e);
    CHECK4(e.output[ARB_VARY_POSITION], 2, 2, 4, 1);
    /* the vertex two along its normal, less the parameter */
    CHECK4(e.output[ARB_VARY_TEXCOORD0], -9, -18, -25, -1);
    CHECK_NEAR(e.output[ARB_VARY_TEXCOORD0 + 2][0], 11);
    CHECK_NEAR(e.output[ARB_VARY_TEXCOORD0 + 1][0], 1.25);
    CHECK_NEAR(e.output[ARB_VARY_TEXCOORD0 + 1][1], 1.25);
    /* (1 - color) * 0.5, and alpha times 1 */
    CHECK4(e.output[ARB_VARY_COLOR0], 0.375, 0.25, 0, 1);

    msl = glmt_arb_msl(p, "lit");
    CHECK(msl != NULL);
    if (msl)
    {
        CHECK(strstr(msl, "vertex glmt_vout lit(lit_in in [[stage_in]], constant float4 *p [[buffer(30)]])") != NULL);
        CHECK(strstr(msl, "float4 a0 [[attribute(0)]];") != NULL);
        CHECK(strstr(msl, "float4 a10 [[attribute(10)]];") != NULL);
        CHECK(strstr(msl, "[[attribute(1)]]") == NULL);
        /* the fixed-function position, and OpenGL's depth range into Metal's */
        CHECK(strstr(msl, "out.position = transpose(float4x4(p[0], p[1], p[2], p[3])) * float4(in.a0.xyz, 1.0);") != NULL);
        CHECK(strstr(msl, "out.position.z = (out.position.z + out.position.w) * 0.5;") != NULL);
        CHECK(strstr(msl, "out.tc1.x = r.x;") != NULL);
        CHECK(strstr(msl, "float4(0.5, 0.5, 0.5, 1.0)") != NULL);
        /* braces and parentheses balance: the text is at least shaped like a function */
        int braces = 0, parens = 0;
        for (const char *ch = msl; *ch; ch++)
        {
            braces += *ch == '{' ? 1 : *ch == '}' ? -1 : 0;
            parens += *ch == '(' ? 1 : *ch == ')' ? -1 : 0;
        }
        CHECK_EQ(braces, 0);
        CHECK_EQ(parens, 0);
    }
    free(msl);
    glmt_arb_free(p);
}

/* ---- a fragment program of this test's own: a cube map, a 2D texture, a projected one, a
 * constant, a clamped dot product ---- */
static const char lit_fp[] =
    "!!ARBfp1.0\n"
    "OPTION ARB_precision_hint_fastest;\n"
    "# glmt's test: no game's program\n"
    "TEMP sky, base, glow;\n"
    "PARAM half = 0.5;\n"
    "TEX sky, fragment.texcoord[0], texture[0], CUBE;\n"
    "TEX base, fragment.texcoord[1], texture[1], 2D;\n"
    "TXP glow, fragment.texcoord[2], texture[3], 2D;\n"
    "SUB sky, sky, half;\n"
    "DP3_SAT sky, sky, base;\n"
    "MAD glow, glow, program.env[0], sky;\n"
    "MUL result.color.xyz, glow, fragment.color;\n"
    "END";

static void lit_sample(unsigned unit, int target, const float coord[4], float bias, float out[4])
{
    switch (unit)
    {
    case 0: /* the cube map */
        set4(out, 0.5f, 0.5f, 1.0f, 1.0f);
        break;
    case 1: /* the 2D texture */
        set4(out, 0.5f + 0.5f * 0.6f, 0.5f, 0.5f + 0.5f * 0.8f, 1.0f);
        break;
    default: /* the projected texture gives back where it was read: the projection is seen in it */
        set4(out, coord[0], coord[1], 1.0f, 1.0f);
        break;
    }
    (void)target;
    (void)bias;
}

static void test_fragment_program(void)
{
    struct glmt_arb_program *p;
    struct arb_eval e;
    char *msl;

    current_test = "arb: a fragment program";
    p = parse(GLMT_ARB_FRAGMENT, lit_fp);
    CHECK(p != NULL);
    if (!p)
    {
        printf("  %d: %s\n", error.position, error.message);
        return;
    }
    CHECK_EQ(p->tex_units, (1u << 0) | (1u << 1) | (1u << 3));
    CHECK_EQ(p->tex_target[0], ARB_TEX_CUBE);
    CHECK_EQ(p->tex_target[1], ARB_TEX_2D);
    CHECK_EQ(p->tex_target[3], ARB_TEX_2D);
    CHECK_EQ(p->slot_count, 1);
    CHECK_EQ(p->inputs, (1u << ARB_VARY_COLOR0) | (7u << ARB_VARY_TEXCOORD0));
    CHECK_EQ(p->outputs, 1u << ARB_FRAG_COLOR);
    CHECK_EQ(p->window_param, -1);

    memset(&e, 0, sizeof(e));
    e.sample = lit_sample;
    set4(e.slot[0], 1, 0.5f, 0.25f, 1);
    set4(e.input[ARB_VARY_COLOR0], 1, 1, 0.5f, 1);
    set4(e.input[ARB_VARY_TEXCOORD0 + 2], 1, 2, 0, 4);
    arb_eval(p, &e);
    /* (0, 0, 0.5) dot (0.8, 0.5, 0.9) is 0.45; the projected texture is read at (1/4, 2/4) */
    CHECK4(e.output[ARB_FRAG_COLOR], 0.25 * 1.0 + 0.45, 0.5 * 0.5 + 0.45, (1.0 * 0.25 + 0.45) * 0.5, 0);
    CHECK(!e.killed);

    msl = glmt_arb_msl(p, "lit");
    CHECK(msl != NULL);
    if (msl)
    {
        CHECK(strstr(msl, "fragment lit_out lit(glmt_fin in [[stage_in]], constant float4 *p [[buffer(1)]]") != NULL);
        CHECK(strstr(msl, "texturecube<float> tex0 [[texture(0)]], sampler smp0 [[sampler(0)]]") != NULL);
        CHECK(strstr(msl, "texture2d<float> tex3 [[texture(3)]]") != NULL);
        CHECK(strstr(msl, "tex2 ") == NULL);
        CHECK(strstr(msl, "tex0.sample(smp0, in.tc0.xyz)") != NULL);
        CHECK(strstr(msl, "tex3.sample(smp3, in.tc2.xy / in.tc2.w)") != NULL);
        CHECK(strstr(msl, "t0 = saturate(r);") != NULL);
        CHECK(strstr(msl, "color.xyz = r.xyz;") != NULL);
        CHECK(strstr(msl, "depth [[depth") == NULL);
    }
    free(msl);
    glmt_arb_free(p);
}

/* ---- one instruction at a time ---- */

/* Runs a vertex program whose inputs are attributes 1 and 2 and reads texcoord[0]. */
static const float *run_vp(const char *body, const float a[4], const float b[4])
{
    static struct arb_eval e;
    char text[1024];
    struct glmt_arb_program *p;

    snprintf(text, sizeof(text), "!!ARBvp1.0\nATTRIB a = vertex.attrib[1];\nATTRIB b = vertex.attrib[2];\nTEMP t, u;\n"
                                 "OUTPUT o = result.texcoord[0];\nMOV result.position, a;\n%s\nEND\n", body);
    memset(&e, 0, sizeof(e));
    p = parse(GLMT_ARB_VERTEX, text);
    CHECK(p != NULL);
    if (!p)
    {
        printf("  \"%s\": %d: %s\n", body, error.position, error.message);
        return e.output[ARB_VARY_TEXCOORD0];
    }
    memcpy(e.input[1], a, sizeof(e.input[1]));
    memcpy(e.input[2], b, sizeof(e.input[2]));
    arb_eval(p, &e);
    glmt_arb_free(p);
    return e.output[ARB_VARY_TEXCOORD0];
}

static const float *run_fp(const char *body, const float a[4], const float b[4], bool *killed)
{
    static struct arb_eval e;
    char text[1024];
    struct glmt_arb_program *p;

    snprintf(text, sizeof(text), "!!ARBfp1.0\nATTRIB a = fragment.texcoord[1];\nATTRIB b = fragment.texcoord[2];\nTEMP t, u;\n"
                                 "OUTPUT o = result.color;\n%s\nEND\n", body);
    memset(&e, 0, sizeof(e));
    p = parse(GLMT_ARB_FRAGMENT, text);
    CHECK(p != NULL);
    if (!p)
    {
        printf("  \"%s\": %d: %s\n", body, error.position, error.message);
        return e.output[ARB_FRAG_COLOR];
    }
    memcpy(e.input[ARB_VARY_TEXCOORD0 + 1], a, sizeof(e.input[0]));
    memcpy(e.input[ARB_VARY_TEXCOORD0 + 2], b, sizeof(e.input[0]));
    arb_eval(p, &e);
    if (killed) *killed = e.killed;
    glmt_arb_free(p);
    return e.output[ARB_FRAG_COLOR];
}

static void test_instructions(void)
{
    static const float a[4] = {1, -2, 3, 4}, b[4] = {0.5f, 0.25f, -1, 2};
    const float *r;
    bool killed = false;

    current_test = "arb: instructions";
    /* swizzles, a negated operand, a write mask that leaves the rest alone */
    r = run_vp("MOV o, a.wzyx;", a, b);
    CHECK4(r, 4, 3, -2, 1);
    r = run_vp("MOV o, -a;", a, b);
    CHECK4(r, -1, 2, -3, -4);
    r = run_vp("MOV o, a.y;", a, b);
    CHECK4(r, -2, -2, -2, -2);
    r = run_vp("MOV o, b; MOV o.xw, a;", a, b);
    CHECK4(r, 1, 0.25, -1, 4);
    r = run_vp("MOV o, a.rgba; MOV o.g, b.a;", a, b);
    CHECK4(r, 1, 2, 3, 4);
    /* a source is read whole before the destination is written */
    r = run_vp("MOV t, a; MOV t.xy, t.yxzw; MOV o, t;", a, b);
    CHECK4(r, -2, 1, 3, 4);
    /* constants: a number is all four components, braces fill with 0, 0, 0, 1 */
    r = run_vp("MOV o, 2.5;", a, b);
    CHECK4(r, 2.5, 2.5, 2.5, 2.5);
    r = run_vp("MOV o, { 7 };", a, b);
    CHECK4(r, 7, 0, 0, 1);
    r = run_vp("PARAM c = { 1, 2, 3 }; MOV o, c;", a, b);
    CHECK4(r, 1, 2, 3, 1);
    r = run_vp("PARAM c = -.5e1; MOV o, c;", a, b);
    CHECK4(r, -5, -5, -5, -5);
    r = run_vp("ALIAS other = a; ADD o, other, { -1, 1, 0, 0 };", a, b);
    CHECK4(r, 0, -1, 3, 4);

    r = run_vp("ADD o, a, b;", a, b);
    CHECK4(r, 1.5, -1.75, 2, 6);
    r = run_vp("SUB o, a, b;", a, b);
    CHECK4(r, 0.5, -2.25, 4, 2);
    r = run_vp("MUL o, a, b;", a, b);
    CHECK4(r, 0.5, -0.5, -3, 8);
    r = run_vp("MAD o, a, b, a;", a, b);
    CHECK4(r, 1.5, -2.5, 0, 12);
    r = run_vp("MIN o, a, b;", a, b);
    CHECK4(r, 0.5, -2, -1, 2);
    r = run_vp("MAX o, a, b;", a, b);
    CHECK4(r, 1, 0.25, 3, 4);
    r = run_vp("ABS o, a;", a, b);
    CHECK4(r, 1, 2, 3, 4);
    r = run_vp("FLR o, { 1.5, -1.5, 2, -0.25 };", a, b);
    CHECK4(r, 1, -2, 2, -1);
    r = run_vp("FRC o, { 1.5, -1.25, 2, -0.25 };", a, b);
    CHECK4(r, 0.5, 0.75, 0, 0.75);
    r = run_vp("SGE o, a, b;", a, b);
    CHECK4(r, 1, 0, 1, 1);
    r = run_vp("SLT o, a, b;", a, b);
    CHECK4(r, 0, 1, 0, 0);
    r = run_vp("DP3 o, a, b;", a, b);
    CHECK4(r, -3, -3, -3, -3);
    r = run_vp("DP4 o, a, b;", a, b);
    CHECK4(r, 5, 5, 5, 5);
    r = run_vp("DPH o, a, b;", a, b);
    CHECK4(r, -1, -1, -1, -1);
    r = run_vp("DST o, a, b;", a, b);
    CHECK4(r, 1, -0.5, 3, 2);
    r = run_vp("XPD o.xyz, a, b;", a, b);
    CHECK4(r, -2 * -1 - 3 * 0.25, 3 * 0.5 - 1 * -1, 1 * 0.25 - -2 * 0.5, 0);
    /* scalar operands; RSQ takes the absolute value */
    r = run_vp("RCP o, a.w;", a, b);
    CHECK4(r, 0.25, 0.25, 0.25, 0.25);
    r = run_vp("RSQ o.x, a.w; RSQ o.y, -a.w;", a, b);
    CHECK4(r, 0.5, 0.5, 0, 0);
    r = run_vp("POW o, a.z, b.w;", a, b);
    CHECK4(r, 9, 9, 9, 9);
    r = run_vp("EX2 o.x, a.z; LG2 o.y, a.w;", a, b);
    CHECK4(r, 8, 2, 0, 0);
    r = run_vp("EXP o, { 2.5 }.x;", a, b);
    CHECK4(r, 4, 0.5, 5.656854, 1);
    r = run_vp("LOG o, { -12 }.x;", a, b);
    CHECK4(r, 3, 1.5, 3.584963, 1);
    /* LIT: ambient 1, diffuse, specular to a power, 1; no specular behind the light */
    r = run_vp("LIT o, { 0.5, 0.25, 0, 2 };", a, b);
    CHECK4(r, 1, 0.5, 0.0625, 1);
    r = run_vp("LIT o, { -0.5, 0.25, 0, 2 };", a, b);
    CHECK4(r, 1, 0, 0, 1);
    /* SWZ: components, constants and signs each on their own */
    r = run_vp("SWZ o, a, -w, 0, 1, y;", a, b);
    CHECK4(r, -4, 0, 1, -2);
    r = run_vp("SWZ o, a, x, -1, -z, 0;", a, b);
    CHECK4(r, 1, -1, -3, 0);

    /* an array of parameters, and an element chosen by an address register */
    r = run_vp("PARAM arr[4] = { { 1, 1, 1, 1 }, { 2, 2, 2, 2 }, { 3, 3, 3, 3 }, 4.0 }; MOV o, arr[2];", a, b);
    CHECK4(r, 3, 3, 3, 3);
    r = run_vp("PARAM arr[] = { { 1, 1, 1, 1 }, { 2, 2, 2, 2 }, { 3, 3, 3, 3 }, 4.0 }; ADDRESS A0; ARL A0.x, a.x; MOV o, arr[A0.x + 2];", a, b);
    CHECK4(r, 4, 4, 4, 4);
    r = run_vp("PARAM arr[] = { { 1, 1, 1, 1 }, { 2, 2, 2, 2 }, { 3, 3, 3, 3 } }; ADDRESS A0; ARL A0.x, a.z; MOV o, arr[A0.x - 2];", a, b);
    CHECK4(r, 2, 2, 2, 2);
    /* ARL rounds down */
    r = run_vp("PARAM arr[] = { { 1, 1, 1, 1 }, { 2, 2, 2, 2 } }; ADDRESS A0; ARL A0.x, { 0.9 }.x; MOV o, arr[A0.x];", a, b);
    CHECK4(r, 1, 1, 1, 1);

    /* a fragment program's own: clamped results, CMP, LRP, the circle functions, KIL */
    r = run_fp("MOV_SAT o, a;", a, b, NULL);
    CHECK4(r, 1, 0, 1, 1);
    r = run_fp("MOV o, 0.5; ADD_SAT o.yw, a, b;", a, b, NULL);
    CHECK4(r, 0.5, 0, 0.5, 1);
    r = run_fp("CMP o, a, b, { 9, 9, 9, 9 };", a, b, NULL);
    CHECK4(r, 9, 0.25, 9, 9);
    r = run_fp("LRP o, { 0.25, 0.25, 1, 0 }, a, b;", a, b, NULL);
    CHECK4(r, 0.25 * 1 + 0.75 * 0.5, 0.25 * -2 + 0.75 * 0.25, 3, 2);
    r = run_fp("SIN o.x, { 0.5 }.x; COS o.y, { 0.5 }.x; SCS t, { 0.5 }.x; MOV o.zw, t.xxxy;", a, b, NULL);
    CHECK4(r, 0.4794255, 0.8775826, 0.8775826, 0.4794255);
    run_fp("KIL a;", a, b, &killed);
    CHECK(killed);
    run_fp("KIL a.xzzw;", a, b, &killed);
    CHECK(!killed);
    run_fp("KIL -b.z;", a, b, &killed);
    CHECK(!killed);
    r = run_fp("MOV o, a; MOV result.depth.z, b.x;", a, b, NULL);
    CHECK4(r, 1, -2, 3, 4);
    /* a vertex program's instructions are none of a fragment program's, and the other way round */
    CHECK(!parse(GLMT_ARB_FRAGMENT, "!!ARBfp1.0\nTEMP t; LOG t, t.x;\nEND"));
    CHECK(strstr(error.message, "LOG") != NULL);
    CHECK(!parse(GLMT_ARB_VERTEX, "!!ARBvp1.0\nTEMP t; MOV_SAT t, t;\nEND"));
    CHECK(!parse(GLMT_ARB_VERTEX, "!!ARBvp1.0\nTEMP t; TEX t, t, texture[0], 2D;\nEND"));
}

/* ---- what a program may name as a parameter ---- */
static void test_parameters(void)
{
    static const char skinned[] =
        "!!ARBvp1.0\n"
        "# three rows per joint, the joint's number in an attribute\n"
        "PARAM joints[12] = { program.env[20..31] };\n"
        "PARAM mvp[4] = { state.matrix.mvp };\n"
        "ADDRESS A0;\n"
        "TEMP pos;\n"
        "ARL A0.x, vertex.attrib[1].x;\n"
        "DP4 pos.x, joints[A0.x + 0], vertex.position;\n"
        "DP4 pos.y, joints[A0.x + 1], vertex.position;\n"
        "DP4 pos.z, joints[A0.x + 2], vertex.position;\n"
        "MOV pos.w, vertex.position.w;\n"
        "DP4 result.position.x, mvp[0], pos;\n"
        "DP4 result.position.y, mvp[1], pos;\n"
        "DP4 result.position.z, mvp[2], pos;\n"
        "DP4 result.position.w, mvp[3], pos;\n"
        "END";
    static const char state[] =
        "!!ARBvp1.0\n"
        "PARAM mv[4] = { state.matrix.modelview };\n"
        "PARAM it[2] = { state.matrix.modelview.invtrans.row[1..2] };\n"
        "PARAM tex = state.matrix.texture[1].row[3];\n"
        "PARAM prog = state.matrix.program[2].transpose.row[0];\n"
        "PARAM proj = state.matrix.projection.inverse.row[2];\n"
        "TEMP t;\n"
        "DP4 t.x, state.matrix.mvp.row[0], vertex.position;\n"
        "DP4 t.y, state.matrix.mvp.row[0].xyzw, vertex.position;\n"
        "ADD t, mv[0], it[1]; ADD t, tex, prog; ADD t, t, proj;\n"
        "ADD t, t, program.local[3]; ADD t, t, program.local[3].wzyx;\n"
        "ADD t, t, state.fog.color; ADD t, t, state.fog.params; ADD t, t, state.depth.range;\n"
        "ADD t, t, state.texenv[2].color; ADD t, t, state.texenv.color;\n"
        "MOV result.position, t;\n"
        "MOV result.color.secondary, t; MOV result.color.back, t; MOV result.color.back.secondary, t;\n"
        "MOV result.fogcoord, t; MOV result.pointsize, t; MOV result.texcoord, t; MOV result.texcoord[7], t;\n"
        "END";
    struct glmt_arb_program *p;
    struct arb_eval e;
    char *msl;

    current_test = "arb: parameters";
    p = parse(GLMT_ARB_VERTEX, skinned);
    CHECK(p != NULL);
    if (!p) printf("  %d: %s\n", error.position, error.message);
    if (p)
    {
        CHECK_EQ(p->slot_count, 16);
        CHECK_EQ(p->address_count, 1);
        CHECK_EQ(slot_of(p, ARB_PARAM_ENV, 20), 0);
        CHECK_EQ(slot_of(p, ARB_PARAM_ENV, 31), 11);
        CHECK_EQ(matrix_slot(p, ARB_MATRIX_MVP, ARB_MATRIX_AS_IS, 3), 15);
        memset(&e, 0, sizeof(e));
        /* joint 0 leaves the vertex where it is, joint 1 (three rows on) moves it by 10 in y */
        for (int joint = 0; joint < 2; joint++)
            for (int row = 0; row < 3; row++)
            {
                set4(e.slot[joint * 3 + row], row == 0, row == 1, row == 2, joint && row == 1 ? 10 : 0);
            }
        for (int row = 0; row < 4; row++) set4(e.slot[12 + row], row == 0, row == 1, row == 2, row == 3);
        set4(e.input[0], 1, 2, 3, 1);
        set4(e.input[1], 3, 0, 0, 0);
        arb_eval(p, &e);
        CHECK4(e.output[ARB_VARY_POSITION], 1, 12, 3, 1);
        msl = glmt_arb_msl(p, "skinned");
        CHECK(msl && strstr(msl, "const float4 array0[12] = {p[0], p[1], ") != NULL);
        CHECK(msl && strstr(msl, "addr0 = int(floor(in.a1.xxxx.x));") != NULL);
        CHECK(msl && strstr(msl, "array0[clamp(addr0 + (1), 0, 11)]") != NULL);
        /* declared once, however often it is read */
        CHECK(msl && strstr(strstr(msl, "const float4 array0") + 1, "const float4 array0") == NULL);
        free(msl);
        glmt_arb_free(p);
    }

    p = parse(GLMT_ARB_VERTEX, state);
    CHECK(p != NULL);
    if (!p) printf("  %d: %s\n", error.position, error.message);
    if (p)
    {
        CHECK(matrix_slot(p, ARB_MATRIX_MODELVIEW, ARB_MATRIX_AS_IS, 3) >= 0);
        CHECK(matrix_slot(p, ARB_MATRIX_MODELVIEW, ARB_MATRIX_INVTRANS, 1) >= 0);
        CHECK(matrix_slot(p, ARB_MATRIX_MODELVIEW, ARB_MATRIX_INVTRANS, 2) >= 0);
        CHECK_EQ(matrix_slot(p, ARB_MATRIX_MODELVIEW, ARB_MATRIX_INVTRANS, 0), -1);
        CHECK(matrix_slot(p, ARB_MATRIX_TEXTURE, ARB_MATRIX_AS_IS, 3) >= 0);
        CHECK(matrix_slot(p, ARB_MATRIX_PROGRAM, ARB_MATRIX_TRANSPOSE, 0) >= 0);
        CHECK(matrix_slot(p, ARB_MATRIX_PROJECTION, ARB_MATRIX_INVERSE, 2) >= 0);
        /* the same parameter named twice is one slot: 4 + 2 + 3 matrix rows, one row of the mvp,
         * one local, fog color and params, the depth range, two texture environment colors */
        CHECK_EQ(p->slot_count, 4 + 2 + 3 + 1 + 1 + 2 + 1 + 2);
        CHECK_EQ(slot_of(p, ARB_PARAM_LOCAL, 3), 10);
        msl = glmt_arb_msl(p, "state");
        CHECK(msl && strstr(msl, "float4 back0 = float4(0.0);") != NULL);
        CHECK(msl && strstr(msl, "out.fog = r;") != NULL);
        CHECK(msl && strstr(msl, "out.tc7 = r;") != NULL);
        free(msl);
        glmt_arb_free(p);
    }

    /* fragment.position is OpenGL's, from the bottom left: the function needs the surface's height */
    p = parse(GLMT_ARB_FRAGMENT, "!!ARBfp1.0\nTEMP t;\nMUL t, fragment.position, program.env[1];\n"
                                 "TXB result.color, t, texture[2], RECT;\nMOV result.depth.z, t.z;\nEND");
    CHECK(p != NULL);
    if (p)
    {
        CHECK(p->window_param >= 0);
        CHECK_EQ(p->params[p->window_param].kind, ARB_PARAM_WINDOW);
        CHECK_EQ(p->slot_count, 2);
        msl = glmt_arb_msl(p, "screen");
        CHECK(msl && strstr(msl, "float4 window = float4(in.position.x, p[0].y - in.position.y, in.position.z, in.position.w);") != NULL);
        CHECK(msl && strstr(msl, "tex2.sample(smp2, (t0.xy) / float2(tex2.get_width(), tex2.get_height()), bias(t0.w))") != NULL);
        CHECK(msl && strstr(msl, "float depth [[depth(any)]];") != NULL);
        CHECK(msl && strstr(msl, "out.depth = depth.z;") != NULL);
        free(msl);
        glmt_arb_free(p);
    }
}

/* ---- what is refused, and where ---- */
static void refused(int target, const char *text, const char *at, const char *message)
{
    struct glmt_arb_program *p = parse(target, text);

    CHECK(p == NULL);
    glmt_arb_free(p);
    if (at) CHECK_EQ(error.position, strstr(text, at) - text);
    CHECK(strstr(error.message, message) != NULL);
    if (!strstr(error.message, message)) printf("  got \"%s\", expected \"%s\"\n", error.message, message);
}

static void test_errors(void)
{
    current_test = "arb: errors";
    refused(GLMT_ARB_VERTEX, "!!ARBfp1.0\nEND", "!!", "does not start with !!ARBvp1.0");
    refused(GLMT_ARB_FRAGMENT, "", NULL, "does not start with");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nMOV result.position, vertex.position;\n", NULL, "no END");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nTEMP t;\nMOV t, vertex.position;\nEND", NULL, "does not write result.position");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nMOV result.position, nothing;\nEND", "nothing", "nothing is not declared");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nTEMP t, t;\nEND", "t;", "declared twice");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nFOO result.position, vertex.position;\nEND", "FOO", "no instruction");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nMOV result.position vertex.position;\nEND", "vertex", "',' expected");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nMOV result.position, vertex.position\nEND", "END", "';' expected");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nMOV result.position, vertex.position.xq;\nEND", "xq", "no component");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nMOV result.position.yx, vertex.position;\nEND", "yx", "no write mask");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nRCP result.position, vertex.position;\nEND", ";", "scalar");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nATTRIB a = vertex.position;\nMOV a, a;\nEND", "a, a", "can not be written");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nOUTPUT o = result.position;\nMOV o, o;\nEND", "o;", "can not be read");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nOPTION ARB_position_invariant;\nMOV result.position, vertex.position;\nEND", "result",
            "ARB_position_invariant");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nPARAM a[3] = { program.env[0..1] };\nEND", "a[3]", "3 elements and given 2");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nPARAM a[2] = { program.env[0..1] };\nMOV result.position, a[2];\nEND", "2];", "out of range");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nMOV result.position, state.matrix.mvp;\nEND", "state", "whole matrix");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nMOV result.position, program.env[0..2];\nEND", "program", "range");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nMOV result.position, vertex.attrib[16];\nEND", "16", "out of range");
    /* what glmt does not translate is named, never taken and drawn wrongly */
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nMOV result.position, state.light[0].position;\nEND", "light", "state.light is not supported");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nMOV result.position, state.matrix.palette[0].row[0];\nEND", "palette",
            "state.matrix.palette is not supported");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nMOV result.position, vertex.weight[0];\nEND", "weight", "vertex.weight is not supported");
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nOPTION NV_vertex_program2;\nEND", "NV_", "option NV_vertex_program2 is not supported");
    refused(GLMT_ARB_FRAGMENT, "!!ARBfp1.0\nOPTION ARB_fog_exp;\nEND", "ARB_fog", "option ARB_fog_exp is not supported");
    refused(GLMT_ARB_FRAGMENT, "!!ARBfp1.0\nTEX result.color, fragment.texcoord, texture[0], 1D;\nEND", "1D", "target 1D is not supported");
    refused(GLMT_ARB_FRAGMENT, "!!ARBfp1.0\nTEX result.color, fragment.texcoord, texture[0], SHADOW2D;\nEND", "SHADOW2D", "not supported");
    refused(GLMT_ARB_FRAGMENT, "!!ARBfp1.0\nTEX result.color, fragment.texcoord, texture[16], 2D;\nEND", "16", "out of range");
    refused(GLMT_ARB_FRAGMENT, "!!ARBfp1.0\nTEMP t;\nTEX t, fragment.texcoord, texture[0], 2D;\n"
                               "TEX result.color, t, texture[0], CUBE;\nEND", "CUBE", "two different targets");
    refused(GLMT_ARB_FRAGMENT, "!!ARBfp1.0\nMOV result.color, fragment.normal;\nEND", "normal", "fragment.normal is not supported");
    refused(GLMT_ARB_FRAGMENT, "!!ARBfp1.0\nMOV result.position, fragment.color;\nEND", "position", "result.position is not supported");
    /* only the first error is reported */
    refused(GLMT_ARB_VERTEX, "!!ARBvp1.0\nMOV one, two;\nMOV three, four;\nEND", "one", "one is not declared");

    /* the length is honoured: what follows it is not read, and a program cut short has no END */
    {
        static const char text[] = "!!ARBvp1.0\nMOV result.position, vertex.position;\nEND\nGARBAGE [[[ 1e";
        struct glmt_arb_program *p = glmt_arb_parse(GLMT_ARB_VERTEX, text, strstr(text, "END") - text + 3, &error);
        CHECK(p != NULL);
        glmt_arb_free(p);
        p = glmt_arb_parse(GLMT_ARB_VERTEX, text, strstr(text, "END") - text + 2, &error);
        CHECK(p == NULL);
        glmt_arb_free(p);
        /* comments, Windows line ends and no space where none is needed */
        p = parse(GLMT_ARB_VERTEX, "!!ARBvp1.0#c\r\nTEMP a,b;#c;;\r\nMOV a,vertex.position;MOV b,a;\r\n\tMOV result.position,b;END");
        CHECK(p != NULL);
        if (p) CHECK_EQ(p->ins_count, 3);
        glmt_arb_free(p);
    }
}

/* ---- the entry points, as id Tech 4's loader uses them (R_LoadARBProgram) ---- */
static void test_entry_points(void)
{
    struct rec *rec = rec_create(1 << 16);
    glmt_context *ctx, *second;
    glmt_surface *surface;
    struct glmt_program *program;
    GLint position = 0;
    GLuint names[2] = {0, 0};
    static const float light[4] = {1, 2, 3, 4}, local[4] = {5, 6, 7, 8};
    static const char broken[] = "!!ARBvp1.0\nMOV result.position, vertex.position;\nMOV result.color, state.light[1].diffuse;\nEND";

    current_test = "arb: entry points";
    glmt_set_backend(&rec->base);
    glmt_set_program_name("Quake4.exe");
    glmt_init(NULL);
    ctx = glmt_context_create(NULL);
    surface = glmt_surface_create(NULL, 640, 480, 0);
    glmt_make_current(ctx, surface);

    /* a name the game made up itself, never generated */
    glmt_glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 37);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    glmt_glProgramStringARB(GL_VERTEX_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(lit_vp), lit_vp);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    glmt_glGetIntegerv(GL_PROGRAM_ERROR_POSITION_ARB, &position);
    CHECK_EQ(position, -1);
    program = glmt_program_lookup(ctx->share, 37);
    CHECK(program && program->arb && program->msl);
    if (program && program->msl)
    {
        /* the function is named by the text's hash: the same text is the same function */
        char name[64];
        snprintf(name, sizeof(name), "vertex glmt_vout glmt_vp_%016llx(", (unsigned long long)program->hash);
        CHECK(strstr(program->msl, name) != NULL);
        CHECK_EQ(program->serial, 1);
    }

    /* a program that is refused: the error, where, and why; the name keeps the program it had */
    {
        struct glmt_arb_program *before = program ? program->arb : NULL;

        glmt_glProgramStringARB(GL_VERTEX_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(broken), broken);
        CHECK_EQ(glmt_glGetError(), GL_INVALID_OPERATION);
        glmt_glGetIntegerv(GL_PROGRAM_ERROR_POSITION_ARB, &position);
        CHECK_EQ(position, strstr(broken, "light") - broken);
        CHECK(strstr((const char *)glmt_glGetString(GL_PROGRAM_ERROR_STRING_ARB), "state.light is not supported") != NULL);
        CHECK(program && program->arb == before && program->serial == 1);
        /* and a good one after it clears both */
        glmt_glProgramStringARB(GL_VERTEX_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(lit_vp), lit_vp);
        CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
        glmt_glGetIntegerv(GL_PROGRAM_ERROR_POSITION_ARB, &position);
        CHECK_EQ(position, -1);
        CHECK_EQ(strlen((const char *)glmt_glGetString(GL_PROGRAM_ERROR_STRING_ARB)), 0);
        CHECK(program && program->serial == 2);
    }

    /* a name belongs to the target it was first bound to */
    glmt_glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, 37);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_OPERATION);
    glmt_glBindProgramARB(GL_FRAGMENT_PROGRAM_ARB, 38);
    glmt_glProgramStringARB(GL_FRAGMENT_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(lit_fp), lit_fp);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    CHECK(glmt_program_lookup(ctx->share, 38) && glmt_program_lookup(ctx->share, 38)->arb->target == GLMT_ARB_FRAGMENT);
    /* a vertex program's text is no fragment program */
    glmt_glProgramStringARB(GL_FRAGMENT_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(lit_vp), lit_vp);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_OPERATION);
    glmt_glGetIntegerv(GL_PROGRAM_ERROR_POSITION_ARB, &position);
    CHECK_EQ(position, 0);
    glmt_glProgramStringARB(0x1234, GL_PROGRAM_FORMAT_ASCII_ARB, 0, "");
    CHECK_EQ(glmt_glGetError(), GL_INVALID_ENUM);
    glmt_glProgramStringARB(GL_VERTEX_PROGRAM_ARB, 0x1234, 0, "");
    CHECK_EQ(glmt_glGetError(), GL_INVALID_ENUM);

    /* parameters: the environment's are the context's, the local ones the program's */
    glmt_glProgramEnvParameter4fvARB(GL_VERTEX_PROGRAM_ARB, 4, light);
    glmt_glProgramEnvParameter4fvARB(GL_FRAGMENT_PROGRAM_ARB, 0, local);
    glmt_glProgramLocalParameter4fvARB(GL_VERTEX_PROGRAM_ARB, 2, local);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    CHECK(ctx->program_env[GLMT_PROGRAM_VERTEX] && ctx->program_env[GLMT_PROGRAM_VERTEX][4][2] == 3.0f);
    CHECK(ctx->program_env[GLMT_PROGRAM_FRAGMENT] && ctx->program_env[GLMT_PROGRAM_FRAGMENT][0][0] == 5.0f);
    CHECK(program && program->local[2][3] == 8.0f);
    glmt_glProgramEnvParameter4fvARB(GL_VERTEX_PROGRAM_ARB, GLMT_PROGRAM_ENV, light);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_VALUE);
    glmt_glProgramLocalParameter4fvARB(GL_VERTEX_PROGRAM_ARB, GLMT_PROGRAM_LOCAL, light);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_VALUE);
    glmt_glProgramEnvParameter4fvARB(0x1234, 0, light);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_ENUM);

    /* no program bound: nothing to give a string or a local parameter to */
    glmt_glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 0);
    glmt_glProgramStringARB(GL_VERTEX_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(lit_vp), lit_vp);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_OPERATION);
    glmt_glProgramLocalParameter4fvARB(GL_VERTEX_PROGRAM_ARB, 0, light);
    CHECK_EQ(glmt_glGetError(), GL_INVALID_OPERATION);

    /* generated names are none the game is using, and differ */
    glmt_glGenProgramsARB(2, names);
    CHECK(names[0] && names[1] && names[0] != names[1] && names[0] != 37 && names[0] != 38);
    CHECK(!glmt_program_lookup(ctx->share, names[0]));

    /* programs are shared between contexts that share (wglShareLists) */
    second = glmt_context_create(ctx);
    glmt_make_current(second, surface);
    CHECK(glmt_program_lookup(second->share, 37) == program);
    glmt_glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 37);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    /* ... the environment's parameters are not */
    CHECK(second->program_env[GLMT_PROGRAM_VERTEX] == NULL);

    glmt_make_current(NULL, NULL);
    glmt_context_destroy(second);
    glmt_context_destroy(ctx);
    glmt_surface_destroy(surface);
    glmt_set_program_name(NULL);
    glmt_game_select();
}

/* ---- a program's parameter buffer, filled from the context's state, and the program run on it ---- */
static void test_parameter_buffer(void)
{
    static const char vp[] =
        "!!ARBvp1.0\n"
        "OPTION ARB_position_invariant;\n"
        "PARAM mv[4] = { state.matrix.modelview };\n"
        "TEMP eye;\n"
        "DP4 eye.x, mv[0], vertex.position;\n"
        "DP4 eye.y, mv[1], vertex.position;\n"
        "DP4 eye.z, mv[2], vertex.position;\n"
        "MOV eye.w, 1.0;\n"
        "ADD result.texcoord[0], eye, program.env[5];\n"
        "MUL result.texcoord[1], program.local[3], state.depth.range;\n"
        "MOV result.texcoord[2], state.matrix.projection.inverse.row[0];\n"
        "MOV result.texcoord[3], state.matrix.modelview.transpose.row[3];\n"
        "MOV result.texcoord[4], state.matrix.texture[2].row[1];\n"
        "END";
    static const float env5[4] = {100, 200, 300, 0}, local3[4] = {2, 4, 8, 16};
    struct rec *rec = rec_create(1 << 16);
    glmt_context *ctx;
    glmt_surface *surface;
    struct glmt_program *p;
    static struct arb_eval e;
    uint32_t slots;

    current_test = "arb: the parameter buffer";
    glmt_set_backend(&rec->base);
    glmt_set_program_name("Quake4.exe");
    glmt_init(NULL);
    ctx = glmt_context_create(NULL);
    surface = glmt_surface_create(NULL, 640, 480, 0);
    glmt_make_current(ctx, surface);

    glmt_glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 7);
    glmt_glProgramStringARB(GL_VERTEX_PROGRAM_ARB, GL_PROGRAM_FORMAT_ASCII_ARB, (GLsizei)strlen(vp), vp);
    CHECK_EQ(glmt_glGetError(), GL_NO_ERROR);
    glmt_glProgramEnvParameter4fvARB(GL_VERTEX_PROGRAM_ARB, 5, env5);
    glmt_glProgramLocalParameter4fvARB(GL_VERTEX_PROGRAM_ARB, 3, local3);
    /* a view moved by (10, 20, 30), a projection that doubles x and halves y */
    glmt_glMatrixMode(GL_PROJECTION);
    glmt_glScalef(2.0f, 0.5f, 1.0f);
    glmt_glMatrixMode(GL_MODELVIEW);
    glmt_glTranslatef(10.0f, 20.0f, 30.0f);
    glmt_glActiveTextureARB(GL_TEXTURE0 + 2);
    glmt_glMatrixMode(GL_TEXTURE);
    glmt_glTranslatef(0.0f, 7.0f, 0.0f);
    glmt_glMatrixMode(GL_MODELVIEW);
    glmt_glActiveTextureARB(GL_TEXTURE0);
    glmt_glDepthRange(0.0, 0.5);

    p = glmt_program_lookup(ctx->share, 7);
    CHECK(p && p->arb);
    memset(&e, 0, sizeof(e));
    slots = p ? glmt_program_parameters(ctx, p, e.slot) : 0;
    CHECK_EQ(slots, p && p->arb ? p->arb->slot_count : 99);
    if (p && p->arb)
    {
        set4(e.input[0], 1, 2, 3, 1);
        arb_eval(p->arb, &e);
        /* projection times modelview times the vertex */
        CHECK4(e.output[ARB_VARY_POSITION], (1 + 10) * 2, (2 + 20) * 0.5, 3 + 30, 1);
        CHECK4(e.output[ARB_VARY_TEXCOORD0], 11 + 100, 22 + 200, 33 + 300, 1);
        /* near, far, far - near, 0 */
        CHECK4(e.output[ARB_VARY_TEXCOORD0 + 1], 0, 2, 4, 0);
        CHECK4(e.output[ARB_VARY_TEXCOORD0 + 2], 0.5, 0, 0, 0);
        /* the last row of the transpose is the translation */
        CHECK4(e.output[ARB_VARY_TEXCOORD0 + 3], 10, 20, 30, 1);
        CHECK4(e.output[ARB_VARY_TEXCOORD0 + 4], 0, 1, 0, 7);
    }
    /* a name without an accepted string has no parameters */
    glmt_glBindProgramARB(GL_VERTEX_PROGRAM_ARB, 8);
    CHECK_EQ(glmt_program_parameters(ctx, glmt_program_lookup(ctx->share, 8), e.slot), 0);

    glmt_make_current(NULL, NULL);
    glmt_context_destroy(ctx);
    glmt_surface_destroy(surface);
    glmt_set_program_name(NULL);
    glmt_game_select();
}

void test_arb_programs(void)
{
    test_vertex_program();
    test_fragment_program();
    test_instructions();
    test_parameters();
    test_errors();
    test_entry_points();
    test_parameter_buffer();
}
