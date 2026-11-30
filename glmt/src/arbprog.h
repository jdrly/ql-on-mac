/* ARB vertex and fragment programs (GL_ARB_vertex_program, GL_ARB_fragment_program): the text the
 * game hands to glProgramStringARB, parsed into instructions and written out as a Metal Shading
 * Language function. Portable C, no OpenGL state and no Metal: program.c is the OpenGL side.
 *
 * A program's parameters (program.env[n], program.local[n], rows of state matrices, a few other
 * pieces of state) are numbered as it is parsed. Each distinct one gets a slot, and the Metal
 * function reads `p[slot]` from one buffer of float4: for a draw, the front end fills that buffer by
 * walking the program's params. Constants are written into the function as literals. */
#ifndef GLMT_ARBPROG_H
#define GLMT_ARBPROG_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#define GLMT_ARB_VERTEX 0
#define GLMT_ARB_FRAGMENT 1

#define GLMT_ARB_MAX_TEMPS 64
#define GLMT_ARB_MAX_PARAMS 256
#define GLMT_ARB_MAX_ADDRESSES 4
#define GLMT_ARB_TEX_UNITS 16

/* Where the Metal functions find their parameters. */
#define GLMT_ARB_VERTEX_PARAM_BUFFER 30
#define GLMT_ARB_FRAGMENT_PARAM_BUFFER 1

enum glmt_arb_op
{
    ARB_ABS, ARB_ADD, ARB_ARL, ARB_CMP, ARB_COS, ARB_DP3, ARB_DP4, ARB_DPH, ARB_DST, ARB_EX2, ARB_EXP,
    ARB_FLR, ARB_FRC, ARB_KIL, ARB_LG2, ARB_LIT, ARB_LOG, ARB_LRP, ARB_MAD, ARB_MAX, ARB_MIN, ARB_MOV,
    ARB_MUL, ARB_POW, ARB_RCP, ARB_RSQ, ARB_SCS, ARB_SGE, ARB_SIN, ARB_SLT, ARB_SUB, ARB_SWZ, ARB_TEX,
    ARB_TXB, ARB_TXP, ARB_XPD,
    ARB_OP_COUNT
};

enum glmt_arb_file
{
    ARB_FILE_NONE,
    ARB_FILE_TEMP,
    ARB_FILE_INPUT,   /* a vertex program: attribute 0 to 15; a fragment program: an ARB_VARY_* */
    ARB_FILE_OUTPUT,  /* a vertex program: an ARB_VARY_*; a fragment program: ARB_FRAG_* */
    ARB_FILE_PARAM,   /* an index into glmt_arb_program.params */
    ARB_FILE_ADDRESS, /* a vertex program's address registers (ARL) */
};

/* A vertex program's inputs are numbered as the extension aliases them: vertex.position is attribute
 * 0, normal 2, color 3, secondary color 4, fog coordinate 5, texcoord[n] 8 + n, and vertex.attrib[n]
 * is n. So a draw has one source to find per number: the generic array, else the conventional one,
 * else the current value. */
#define ARB_ATTRIB_POSITION 0
#define ARB_ATTRIB_NORMAL 2
#define ARB_ATTRIB_COLOR0 3
#define ARB_ATTRIB_COLOR1 4
#define ARB_ATTRIB_FOG 5
#define ARB_ATTRIB_TEXCOORD0 8

/* What goes from the vertex stage to the fragment stage: one list for every function, whoever
 * wrote it, so that any vertex function can be paired with any fragment function. */
enum
{
    ARB_VARY_POSITION,  /* result.position; fragment.position is the window position */
    ARB_VARY_COLOR0,
    ARB_VARY_COLOR1,
    ARB_VARY_FOG,
    ARB_VARY_TEXCOORD0, /* to ARB_VARY_TEXCOORD0 + 7 */
    ARB_VARY_POINTSIZE = ARB_VARY_TEXCOORD0 + 8, /* written, and not used */
    ARB_VARY_BACK0,     /* result.color.back: written, and not used (no two-sided lighting) */
    ARB_VARY_BACK1,
    ARB_VARY_COUNT
};
#define ARB_FRAG_COLOR 0
#define ARB_FRAG_DEPTH 1

/* Swizzle entries: 0 to 3 are x to w; SWZ also has the constants. */
#define ARB_SWZ_ZERO 4
#define ARB_SWZ_ONE 5

struct glmt_arb_src
{
    uint8_t file;
    uint8_t negate;     /* a bit per component: 0xf for a negated operand; SWZ may differ per component */
    uint8_t swizzle[4]; /* a scalar operand has its one component four times */
    uint16_t index;
    /* name[A0.x + offset]: index is the array's first param, the element is
     * clamp(address + offset, 0, array_size - 1) */
    uint8_t relative, address;
    int16_t offset;
    uint16_t array_size;
};

struct glmt_arb_dst
{
    uint8_t file;
    uint8_t mask; /* bit 0: x */
    uint16_t index;
};

enum glmt_arb_tex_target
{
    ARB_TEX_NONE,
    ARB_TEX_2D,
    ARB_TEX_3D,
    ARB_TEX_CUBE,
    ARB_TEX_RECT,
};

struct glmt_arb_ins
{
    uint8_t op;
    uint8_t saturate;
    uint8_t tex_unit, tex_target;
    struct glmt_arb_dst dst;
    struct glmt_arb_src src[3];
};

enum glmt_arb_param_kind
{
    ARB_PARAM_CONST,
    ARB_PARAM_ENV,          /* program.env[index] */
    ARB_PARAM_LOCAL,        /* program.local[index] */
    ARB_PARAM_MATRIX,       /* a row of a state matrix */
    ARB_PARAM_FOG_COLOR,
    ARB_PARAM_FOG_PARAMS,   /* density, start, end, 1 / (end - start) */
    ARB_PARAM_DEPTH_RANGE,  /* near, far, far - near, 0 */
    ARB_PARAM_TEXENV_COLOR, /* state.texenv[index].color */
    ARB_PARAM_WINDOW,       /* width, height, 0, 0 of the surface: for fragment.position (see arbprog.c) */
};

enum glmt_arb_matrix
{
    ARB_MATRIX_MODELVIEW,
    ARB_MATRIX_PROJECTION,
    ARB_MATRIX_MVP,
    ARB_MATRIX_TEXTURE, /* [index] */
    ARB_MATRIX_PROGRAM, /* [index] */
};

enum glmt_arb_matrix_modifier
{
    ARB_MATRIX_AS_IS,
    ARB_MATRIX_INVERSE,
    ARB_MATRIX_TRANSPOSE,
    ARB_MATRIX_INVTRANS,
};

struct glmt_arb_param
{
    uint8_t kind;
    uint8_t matrix, modifier, row; /* ARB_PARAM_MATRIX */
    uint16_t index;
    int16_t slot;   /* in the function's parameter buffer; -1 for a constant */
    float value[4]; /* ARB_PARAM_CONST */
};

struct glmt_arb_program
{
    int target; /* GLMT_ARB_VERTEX, GLMT_ARB_FRAGMENT */
    /* OPTION ARB_position_invariant: the position is the fixed-function one, mvp times
     * vertex.position, from the four params in mvp_param */
    bool position_invariant;
    uint16_t mvp_param[4];
    int window_param; /* the ARB_PARAM_WINDOW param of a program that reads fragment.position, else -1 */

    struct glmt_arb_ins *ins;
    uint32_t ins_count;
    struct glmt_arb_param params[GLMT_ARB_MAX_PARAMS];
    uint32_t param_count;
    uint32_t slot_count;
    uint32_t temp_count, address_count;
    uint32_t inputs;  /* a bit per input read */
    uint32_t outputs; /* a bit per output written */
    uint32_t tex_units;                       /* a bit per texture unit sampled */
    uint8_t tex_target[GLMT_ARB_TEX_UNITS];   /* enum glmt_arb_tex_target of each */
};

struct glmt_arb_error
{
    int position; /* a byte offset into the text: GL_PROGRAM_ERROR_POSITION_ARB */
    char message[200];
};

/* text: len bytes, starting with !!ARBvp1.0 or !!ARBfp1.0. Returns the program, or NULL with error
 * filled in. A construct glmt does not translate is an error too, and the message names it: a
 * program is never accepted and then drawn wrongly in silence. */
struct glmt_arb_program *glmt_arb_parse(int target, const char *text, size_t len, struct glmt_arb_error *error);
void glmt_arb_free(struct glmt_arb_program *program);

/* The program as a Metal function of that name, to be compiled after glmt_arb_msl_prelude. The
 * caller frees it. NULL if memory is short. */
char *glmt_arb_msl(const struct glmt_arb_program *program, const char *function);
/* What every such function needs before it: the structs that go between the stages. */
extern const char glmt_arb_msl_prelude[];

const char *glmt_arb_op_name(int op);

#endif
