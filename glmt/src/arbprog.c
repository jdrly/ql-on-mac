/* ARB vertex and fragment programs: parser, and writer of Metal Shading Language. See arbprog.h.
 *
 * The grammar is the one of the two extension specifications (ARBvp1.0, ARBfp1.0). What is left
 * out is refused with a message, not skipped: lighting, material, texgen, clip plane and point
 * state as parameters, the matrix palette, 1D and shadow texture targets, the fog options. */
#include <ctype.h>
#include <stdarg.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

#include "arbprog.h"

/* ---- instructions ---- */

#define VP 1
#define FP 2

static const struct
{
    const char *name;
    uint8_t targets; /* VP, FP */
    uint8_t sources;
    uint8_t scalar;  /* a bit per source that is a scalar operand */
} ops[ARB_OP_COUNT] = {
    [ARB_ABS] = {"ABS", VP | FP, 1, 0}, [ARB_ADD] = {"ADD", VP | FP, 2, 0}, [ARB_ARL] = {"ARL", VP, 1, 1},
    [ARB_CMP] = {"CMP", FP, 3, 0},      [ARB_COS] = {"COS", FP, 1, 1},      [ARB_DP3] = {"DP3", VP | FP, 2, 0},
    [ARB_DP4] = {"DP4", VP | FP, 2, 0}, [ARB_DPH] = {"DPH", VP | FP, 2, 0}, [ARB_DST] = {"DST", VP | FP, 2, 0},
    [ARB_EX2] = {"EX2", VP | FP, 1, 1}, [ARB_EXP] = {"EXP", VP, 1, 1},      [ARB_FLR] = {"FLR", VP | FP, 1, 0},
    [ARB_FRC] = {"FRC", VP | FP, 1, 0}, [ARB_KIL] = {"KIL", FP, 1, 0},      [ARB_LG2] = {"LG2", VP | FP, 1, 1},
    [ARB_LIT] = {"LIT", VP | FP, 1, 0}, [ARB_LOG] = {"LOG", VP, 1, 1},      [ARB_LRP] = {"LRP", FP, 3, 0},
    [ARB_MAD] = {"MAD", VP | FP, 3, 0}, [ARB_MAX] = {"MAX", VP | FP, 2, 0}, [ARB_MIN] = {"MIN", VP | FP, 2, 0},
    [ARB_MOV] = {"MOV", VP | FP, 1, 0}, [ARB_MUL] = {"MUL", VP | FP, 2, 0}, [ARB_POW] = {"POW", VP | FP, 2, 3},
    [ARB_RCP] = {"RCP", VP | FP, 1, 1}, [ARB_RSQ] = {"RSQ", VP | FP, 1, 1}, [ARB_SCS] = {"SCS", FP, 1, 1},
    [ARB_SGE] = {"SGE", VP | FP, 2, 0}, [ARB_SIN] = {"SIN", FP, 1, 1},      [ARB_SLT] = {"SLT", VP | FP, 2, 0},
    [ARB_SUB] = {"SUB", VP | FP, 2, 0}, [ARB_SWZ] = {"SWZ", VP | FP, 1, 0}, [ARB_TEX] = {"TEX", FP, 1, 0},
    [ARB_TXB] = {"TXB", FP, 1, 0},      [ARB_TXP] = {"TXP", FP, 1, 0},      [ARB_XPD] = {"XPD", VP | FP, 2, 0},
};

const char *glmt_arb_op_name(int op) { return op >= 0 && op < ARB_OP_COUNT ? ops[op].name : "?"; }

/* ---- the parser's state ---- */

enum token_type
{
    T_EOF,
    T_IDENT,
    T_NUMBER,
    T_PUNCT, /* one character */
    T_DOTDOT,
};

struct token
{
    enum token_type type;
    char text[64]; /* T_IDENT */
    double number;
    bool integer;
    char punct;
    size_t position; /* where it starts */
};

enum symbol_kind
{
    SYM_TEMP,
    SYM_INPUT,
    SYM_OUTPUT,
    SYM_PARAM,
    SYM_ADDRESS,
};

struct symbol
{
    char name[64];
    uint8_t kind;
    uint16_t index;
    uint16_t count; /* SYM_PARAM: the array's size, 0 for a single parameter */
};

struct parser
{
    const char *text;
    size_t len, at;
    struct token tok; /* the token at hand */
    struct glmt_arb_program *prog;
    struct symbol *symbols;
    uint32_t symbol_count, symbol_capacity;
    uint32_t ins_capacity;
    bool failed;
    struct glmt_arb_error *error;
};

static void fail(struct parser *ps, size_t position, const char *format, ...) __attribute__((format(printf, 3, 4)));
static void fail(struct parser *ps, size_t position, const char *format, ...)
{
    va_list args;

    if (ps->failed) return; /* the first error is the one reported */
    ps->failed = true;
    ps->error->position = (int)position;
    va_start(args, format);
    vsnprintf(ps->error->message, sizeof(ps->error->message), format, args);
    va_end(args);
}

static bool ident_start(int ch) { return isalpha(ch) || ch == '_' || ch == '$'; }
static bool ident_char(int ch) { return isalnum(ch) || ch == '_' || ch == '$'; }

static void skip_space(struct parser *ps)
{
    while (ps->at < ps->len)
    {
        unsigned char ch = (unsigned char)ps->text[ps->at];
        if (ch == '#')
            while (ps->at < ps->len && ps->text[ps->at] != '\n' && ps->text[ps->at] != '\r') ps->at++;
        else if (isspace(ch) || !ch) ps->at++;
        else break;
    }
}

/* Reads the next token into ps->tok. */
static void next(struct parser *ps)
{
    struct token *t = &ps->tok;
    unsigned char ch;

    skip_space(ps);
    memset(t, 0, sizeof(*t));
    t->position = ps->at;
    if (ps->at >= ps->len) return;
    ch = (unsigned char)ps->text[ps->at];
    if (ident_start(ch))
    {
        size_t n = 0;
        while (ps->at < ps->len && ident_char((unsigned char)ps->text[ps->at]))
        {
            if (n < sizeof(t->text) - 1) t->text[n++] = ps->text[ps->at];
            ps->at++;
        }
        t->type = T_IDENT;
    }
    else if (isdigit(ch) || (ch == '.' && ps->at + 1 < ps->len && isdigit((unsigned char)ps->text[ps->at + 1])))
    {
        /* digits, a fraction, an exponent. "0..3" is 0, a range, 3: a dot before a dot is no fraction */
        char buffer[64];
        size_t n = 0;
        bool integer = true;

#define TAKE() \
    do \
    { \
        if (n < sizeof(buffer) - 1) buffer[n++] = ps->text[ps->at]; \
        ps->at++; \
    } while (0)
#define AT(i) (ps->at + (i) < ps->len ? (unsigned char)ps->text[ps->at + (i)] : 0)
        while (isdigit(AT(0))) TAKE();
        if (AT(0) == '.' && AT(1) != '.')
        {
            integer = false;
            TAKE();
            while (isdigit(AT(0))) TAKE();
        }
        if ((AT(0) == 'e' || AT(0) == 'E') && (isdigit(AT(1)) || ((AT(1) == '+' || AT(1) == '-') && isdigit(AT(2)))))
        {
            integer = false;
            TAKE();
            TAKE();
            while (isdigit(AT(0))) TAKE();
        }
#undef TAKE
#undef AT
        buffer[n] = 0;
        t->type = T_NUMBER;
        t->number = strtod(buffer, NULL);
        t->integer = integer;
    }
    else if (ch == '.' && ps->at + 1 < ps->len && ps->text[ps->at + 1] == '.')
    {
        t->type = T_DOTDOT;
        ps->at += 2;
    }
    else
    {
        t->type = T_PUNCT;
        t->punct = (char)ch;
        ps->at++;
    }
}

static bool is_punct(const struct parser *ps, char ch) { return ps->tok.type == T_PUNCT && ps->tok.punct == ch; }
static bool is_ident(const struct parser *ps, const char *text) { return ps->tok.type == T_IDENT && !strcmp(ps->tok.text, text); }

static bool accept(struct parser *ps, char ch)
{
    if (!is_punct(ps, ch)) return false;
    next(ps);
    return true;
}

static void expect(struct parser *ps, char ch)
{
    if (!accept(ps, ch)) fail(ps, ps->tok.position, "'%c' expected", ch);
}

/* The token after the one at hand is the identifier `text`: for ".row" and ".primary", which look
 * like the start of a swizzle. */
static bool dot_then(struct parser *ps, const char *text)
{
    size_t at = ps->at;
    struct token tok = ps->tok;
    bool found;

    if (!is_punct(ps, '.')) return false;
    next(ps);
    found = is_ident(ps, text);
    if (found) next(ps);
    else
    {
        ps->at = at;
        ps->tok = tok;
    }
    return found;
}

/* An unsigned integer below limit. */
static unsigned integer(struct parser *ps, unsigned limit, const char *what)
{
    unsigned value = 0;

    if (ps->tok.type != T_NUMBER || !ps->tok.integer) fail(ps, ps->tok.position, "an integer expected for %s", what);
    else if (ps->tok.number >= (double)limit) fail(ps, ps->tok.position, "%s %.0f is out of range (below %u)", what, ps->tok.number, limit);
    else value = (unsigned)ps->tok.number;
    next(ps);
    return value;
}

/* [n], or nothing where the index may be left out (texcoord is texcoord[0]). */
static unsigned bracket_index(struct parser *ps, unsigned limit, const char *what, bool optional)
{
    unsigned value;

    if (optional && !is_punct(ps, '[')) return 0;
    expect(ps, '[');
    value = integer(ps, limit, what);
    expect(ps, ']');
    return value;
}

/* ---- symbols and params ---- */

static struct symbol *find_symbol(struct parser *ps, const char *name)
{
    for (uint32_t i = 0; i < ps->symbol_count; i++)
        if (!strcmp(ps->symbols[i].name, name)) return &ps->symbols[i];
    return NULL;
}

static void add_symbol(struct parser *ps, const struct token *name, uint8_t kind, uint16_t index, uint16_t count)
{
    struct symbol *s;

    if (ps->failed) return;
    if (find_symbol(ps, name->text))
    {
        fail(ps, name->position, "%s is declared twice", name->text);
        return;
    }
    if (ps->symbol_count == ps->symbol_capacity)
    {
        uint32_t capacity = ps->symbol_capacity ? ps->symbol_capacity * 2 : 64;
        struct symbol *symbols = realloc(ps->symbols, capacity * sizeof(*symbols));
        if (!symbols)
        {
            fail(ps, name->position, "out of memory");
            return;
        }
        ps->symbols = symbols;
        ps->symbol_capacity = capacity;
    }
    s = &ps->symbols[ps->symbol_count++];
    memset(s, 0, sizeof(*s));
    snprintf(s->name, sizeof(s->name), "%s", name->text);
    s->kind = kind;
    s->index = index;
    s->count = count;
}

/* The name a declaration introduces. */
static struct token declared_name(struct parser *ps)
{
    struct token name = ps->tok;

    if (name.type != T_IDENT) fail(ps, name.position, "a name expected");
    next(ps);
    return name;
}

/* Adds a param and returns its index. Params that name the same thing share a slot. */
static int add_param(struct parser *ps, const struct glmt_arb_param *param, size_t position)
{
    struct glmt_arb_program *p = ps->prog;
    struct glmt_arb_param *n;

    if (ps->failed) return 0;
    if (p->param_count == GLMT_ARB_MAX_PARAMS)
    {
        fail(ps, position, "more than %d parameters", GLMT_ARB_MAX_PARAMS);
        return 0;
    }
    n = &p->params[p->param_count];
    *n = *param;
    n->slot = -1;
    if (n->kind != ARB_PARAM_CONST)
    {
        for (uint32_t i = 0; i < p->param_count && n->slot < 0; i++)
        {
            const struct glmt_arb_param *o = &p->params[i];
            if (o->kind == n->kind && o->matrix == n->matrix && o->modifier == n->modifier && o->row == n->row && o->index == n->index)
                n->slot = o->slot;
        }
        if (n->slot < 0) n->slot = (int16_t)p->slot_count++;
    }
    return (int)p->param_count++;
}

static int add_const(struct parser *ps, float x, float y, float z, float w, size_t position)
{
    struct glmt_arb_param param = {.kind = ARB_PARAM_CONST, .value = {x, y, z, w}};
    return add_param(ps, &param, position);
}

static float signed_number(struct parser *ps)
{
    float sign = 1.0f, value = 0.0f;

    if (accept(ps, '-')) sign = -1.0f;
    else accept(ps, '+');
    if (ps->tok.type != T_NUMBER) fail(ps, ps->tok.position, "a number expected");
    else value = (float)ps->tok.number;
    next(ps);
    return sign * value;
}

/* A constant: a number (all four components), or { x [, y [, z [, w]]] } with 0, 0, 1 for what is
 * left out. The token at hand is the number, its sign or the brace. */
static int constant(struct parser *ps)
{
    size_t position = ps->tok.position;

    if (accept(ps, '{'))
    {
        float v[4] = {0.0f, 0.0f, 0.0f, 1.0f};
        int n = 0;

        do
        {
            if (n == 4)
            {
                fail(ps, ps->tok.position, "a constant has four components at most");
                break;
            }
            v[n++] = signed_number(ps);
        } while (accept(ps, ','));
        expect(ps, '}');
        return add_const(ps, v[0], v[1], v[2], v[3], position);
    }
    else
    {
        float v = signed_number(ps);
        return add_const(ps, v, v, v, v, position);
    }
}

static bool starts_constant(const struct parser *ps)
{
    return ps->tok.type == T_NUMBER || is_punct(ps, '{') || is_punct(ps, '-') || is_punct(ps, '+');
}

/* A parameter binding after "program" or "state": one param, or several where an array is being
 * filled (program.env[2..5], a whole matrix). Returns the first param's index, and how many. */
static int binding(struct parser *ps, bool many, unsigned *count)
{
    struct glmt_arb_param param = {0};
    size_t position = ps->tok.position;
    unsigned first = 0, last = 0;
    int index = 0;

    *count = 1;
    if (is_ident(ps, "program"))
    {
        next(ps);
        expect(ps, '.');
        if (is_ident(ps, "env")) param.kind = ARB_PARAM_ENV;
        else if (is_ident(ps, "local")) param.kind = ARB_PARAM_LOCAL;
        else fail(ps, ps->tok.position, "program.env or program.local expected");
        next(ps);
        expect(ps, '[');
        first = last = integer(ps, 1024, "the parameter");
        if (ps->tok.type == T_DOTDOT)
        {
            next(ps);
            last = integer(ps, 1024, "the parameter");
            if (!many || last < first) fail(ps, position, "a range of parameters where one is expected");
        }
        expect(ps, ']');
        for (unsigned i = first; i <= last && !ps->failed; i++)
        {
            int at;
            param.index = (uint16_t)i;
            at = add_param(ps, &param, position);
            if (i == first) index = at;
        }
        *count = last - first + 1;
        return index;
    }

    /* state.... */
    next(ps);
    expect(ps, '.');
    if (is_ident(ps, "matrix"))
    {
        bool rows = false;

        next(ps);
        expect(ps, '.');
        param.kind = ARB_PARAM_MATRIX;
        if (is_ident(ps, "modelview"))
        {
            next(ps);
            /* (the other modelview matrices are for vertex blending, which glmt does not have) */
            if (bracket_index(ps, 1, "the modelview matrix", true)) {}
            param.matrix = ARB_MATRIX_MODELVIEW;
        }
        else if (is_ident(ps, "projection"))
        {
            next(ps);
            param.matrix = ARB_MATRIX_PROJECTION;
        }
        else if (is_ident(ps, "mvp"))
        {
            next(ps);
            param.matrix = ARB_MATRIX_MVP;
        }
        else if (is_ident(ps, "texture"))
        {
            next(ps);
            param.matrix = ARB_MATRIX_TEXTURE;
            param.index = (uint16_t)bracket_index(ps, 8, "the texture matrix", true);
        }
        else if (is_ident(ps, "program"))
        {
            next(ps);
            param.matrix = ARB_MATRIX_PROGRAM;
            param.index = (uint16_t)bracket_index(ps, 8, "the program matrix", false);
        }
        else
        {
            fail(ps, ps->tok.position, "state.matrix.%s is not supported", ps->tok.type == T_IDENT ? ps->tok.text : "?");
            return 0;
        }
        if (dot_then(ps, "inverse")) param.modifier = ARB_MATRIX_INVERSE;
        else if (dot_then(ps, "transpose")) param.modifier = ARB_MATRIX_TRANSPOSE;
        else if (dot_then(ps, "invtrans")) param.modifier = ARB_MATRIX_INVTRANS;
        first = 0;
        last = 3;
        if (dot_then(ps, "row"))
        {
            rows = true;
            expect(ps, '[');
            first = last = integer(ps, 4, "the row");
            if (ps->tok.type == T_DOTDOT)
            {
                next(ps);
                last = integer(ps, 4, "the row");
            }
            expect(ps, ']');
        }
        if (last < first || (last != first && !many))
        {
            fail(ps, position, rows ? "a range of rows where one is expected" : "a whole matrix where one row is expected");
            return 0;
        }
        for (unsigned i = first; i <= last && !ps->failed; i++)
        {
            int at;
            param.row = (uint8_t)i;
            at = add_param(ps, &param, position);
            if (i == first) index = at;
        }
        *count = last - first + 1;
        return index;
    }
    if (is_ident(ps, "fog"))
    {
        next(ps);
        expect(ps, '.');
        if (is_ident(ps, "color")) param.kind = ARB_PARAM_FOG_COLOR;
        else if (is_ident(ps, "params")) param.kind = ARB_PARAM_FOG_PARAMS;
        else fail(ps, ps->tok.position, "state.fog.color or state.fog.params expected");
        next(ps);
    }
    else if (is_ident(ps, "depth"))
    {
        next(ps);
        expect(ps, '.');
        if (!is_ident(ps, "range")) fail(ps, ps->tok.position, "state.depth.range expected");
        next(ps);
        param.kind = ARB_PARAM_DEPTH_RANGE;
    }
    else if (is_ident(ps, "texenv"))
    {
        next(ps);
        param.kind = ARB_PARAM_TEXENV_COLOR;
        param.index = (uint16_t)bracket_index(ps, GLMT_ARB_TEX_UNITS, "the texture unit", true);
        expect(ps, '.');
        if (!is_ident(ps, "color")) fail(ps, ps->tok.position, "state.texenv.color expected");
        next(ps);
    }
    else
    {
        fail(ps, ps->tok.position, "state.%s is not supported", ps->tok.type == T_IDENT ? ps->tok.text : "?");
        return 0;
    }
    return add_param(ps, &param, position);
}

/* vertex.<attribute>: its number, 0 to 15. The token at hand is "vertex". */
static unsigned vertex_attribute(struct parser *ps)
{
    next(ps);
    expect(ps, '.');
    if (ps->tok.type == T_IDENT)
    {
        struct token name = ps->tok;

        next(ps);
        if (!strcmp(name.text, "position")) return ARB_ATTRIB_POSITION;
        if (!strcmp(name.text, "normal")) return ARB_ATTRIB_NORMAL;
        if (!strcmp(name.text, "fogcoord")) return ARB_ATTRIB_FOG;
        if (!strcmp(name.text, "color"))
        {
            if (dot_then(ps, "secondary")) return ARB_ATTRIB_COLOR1;
            dot_then(ps, "primary");
            return ARB_ATTRIB_COLOR0;
        }
        if (!strcmp(name.text, "texcoord")) return ARB_ATTRIB_TEXCOORD0 + bracket_index(ps, 8, "the texture coordinate", true);
        if (!strcmp(name.text, "attrib")) return bracket_index(ps, 16, "the attribute", false);
        fail(ps, name.position, "vertex.%s is not supported", name.text);
        return 0;
    }
    fail(ps, ps->tok.position, "a vertex attribute expected");
    return 0;
}

/* fragment.<attribute>: an ARB_VARY_*. The token at hand is "fragment". */
static unsigned fragment_attribute(struct parser *ps)
{
    struct token name;

    next(ps);
    expect(ps, '.');
    name = ps->tok;
    next(ps);
    if (name.type == T_IDENT)
    {
        if (!strcmp(name.text, "position")) return ARB_VARY_POSITION;
        if (!strcmp(name.text, "fogcoord")) return ARB_VARY_FOG;
        if (!strcmp(name.text, "color"))
        {
            if (dot_then(ps, "secondary")) return ARB_VARY_COLOR1;
            dot_then(ps, "primary");
            return ARB_VARY_COLOR0;
        }
        if (!strcmp(name.text, "texcoord")) return ARB_VARY_TEXCOORD0 + bracket_index(ps, 8, "the texture coordinate", true);
    }
    fail(ps, name.position, "fragment.%s is not supported", name.type == T_IDENT ? name.text : "?");
    return 0;
}

/* result.<output>: an ARB_VARY_* of a vertex program, an ARB_FRAG_* of a fragment program. The token
 * at hand is "result". */
static unsigned result_binding(struct parser *ps)
{
    bool vertex = ps->prog->target == GLMT_ARB_VERTEX;
    struct token name;

    next(ps);
    expect(ps, '.');
    name = ps->tok;
    next(ps);
    if (name.type == T_IDENT && vertex)
    {
        if (!strcmp(name.text, "position")) return ARB_VARY_POSITION;
        if (!strcmp(name.text, "fogcoord")) return ARB_VARY_FOG;
        if (!strcmp(name.text, "pointsize")) return ARB_VARY_POINTSIZE;
        if (!strcmp(name.text, "texcoord")) return ARB_VARY_TEXCOORD0 + bracket_index(ps, 8, "the texture coordinate", true);
        if (!strcmp(name.text, "color"))
        {
            bool back = dot_then(ps, "back");
            bool secondary;

            if (!back) dot_then(ps, "front");
            secondary = dot_then(ps, "secondary");
            if (!secondary) dot_then(ps, "primary");
            return back ? (secondary ? ARB_VARY_BACK1 : ARB_VARY_BACK0) : (secondary ? ARB_VARY_COLOR1 : ARB_VARY_COLOR0);
        }
    }
    else if (name.type == T_IDENT)
    {
        if (!strcmp(name.text, "color")) return ARB_FRAG_COLOR;
        if (!strcmp(name.text, "depth")) return ARB_FRAG_DEPTH;
    }
    fail(ps, name.position, "result.%s is not supported", name.type == T_IDENT ? name.text : "?");
    return 0;
}

static int component(char ch)
{
    switch (ch)
    {
    case 'x': case 'r': return 0;
    case 'y': case 'g': return 1;
    case 'z': case 'b': return 2;
    case 'w': case 'a': return 3;
    default: return -1;
    }
}

/* ---- operands ---- */

/* The input an instruction reads is noted, with what reading it brings along. */
static void note_input(struct parser *ps, unsigned index, size_t position)
{
    struct glmt_arb_program *p = ps->prog;

    p->inputs |= 1u << index;
    if (p->target == GLMT_ARB_FRAGMENT && index == ARB_VARY_POSITION && p->window_param < 0)
    {
        struct glmt_arb_param param = {.kind = ARB_PARAM_WINDOW};
        p->window_param = add_param(ps, &param, position);
    }
}

/* A source operand: [-] what [.swizzle]. scalar: exactly one component is named. */
static void source(struct parser *ps, struct glmt_arb_src *src, bool scalar, bool swizzle_allowed)
{
    struct glmt_arb_program *p = ps->prog;
    size_t position = ps->tok.position;
    bool negate = false, literal = false;

    memset(src, 0, sizeof(*src));
    for (int i = 0; i < 4; i++) src->swizzle[i] = (uint8_t)i;

    if (accept(ps, '-')) negate = true;
    else accept(ps, '+');

    if (ps->tok.type == T_NUMBER || is_punct(ps, '{'))
    {
        literal = ps->tok.type == T_NUMBER;
        src->file = ARB_FILE_PARAM;
        src->index = (uint16_t)constant(ps);
    }
    else if (is_ident(ps, "vertex") && p->target == GLMT_ARB_VERTEX)
    {
        src->file = ARB_FILE_INPUT;
        src->index = (uint16_t)vertex_attribute(ps);
    }
    else if (is_ident(ps, "fragment") && p->target == GLMT_ARB_FRAGMENT)
    {
        src->file = ARB_FILE_INPUT;
        src->index = (uint16_t)fragment_attribute(ps);
    }
    else if (is_ident(ps, "program") || is_ident(ps, "state"))
    {
        unsigned count;
        src->file = ARB_FILE_PARAM;
        src->index = (uint16_t)binding(ps, false, &count);
    }
    else if (ps->tok.type == T_IDENT)
    {
        struct symbol *s = find_symbol(ps, ps->tok.text);

        if (!s)
        {
            fail(ps, position, "%s is not declared", ps->tok.text);
            return;
        }
        next(ps);
        switch (s->kind)
        {
        case SYM_TEMP: src->file = ARB_FILE_TEMP; break;
        case SYM_INPUT: src->file = ARB_FILE_INPUT; break;
        case SYM_PARAM: src->file = ARB_FILE_PARAM; break;
        default:
            fail(ps, position, "%s can not be read", s->name);
            return;
        }
        src->index = s->index;
        if (s->kind == SYM_PARAM && (s->count || is_punct(ps, '[')))
        {
            /* name[n], or name[A0.x + n] and name[A0.x - n] */
            unsigned count = s->count ? s->count : 1;

            expect(ps, '[');
            if (ps->tok.type == T_IDENT)
            {
                struct symbol *address = find_symbol(ps, ps->tok.text);
                int offset = 0;

                if (!address || address->kind != SYM_ADDRESS) fail(ps, ps->tok.position, "%s is no address register", ps->tok.text);
                else src->address = (uint8_t)address->index;
                next(ps);
                expect(ps, '.');
                if (!is_ident(ps, "x")) fail(ps, ps->tok.position, "an address register is read as .x");
                next(ps);
                if (is_punct(ps, '+') || is_punct(ps, '-'))
                {
                    bool minus = is_punct(ps, '-');
                    next(ps);
                    offset = (int)integer(ps, 64, "the offset");
                    if (minus) offset = -offset;
                }
                src->relative = 1;
                src->offset = (int16_t)offset;
                src->array_size = (uint16_t)count;
            }
            else
            {
                unsigned element = integer(ps, count, "the array element");
                src->index = (uint16_t)(s->index + element);
            }
            expect(ps, ']');
        }
    }
    else
    {
        fail(ps, position, "an operand expected");
        return;
    }
    if (ps->failed) return;
    if (src->file == ARB_FILE_INPUT) note_input(ps, src->index, position);
    src->negate = negate ? 0xf : 0;

    if (is_punct(ps, '.') && swizzle_allowed)
    {
        int n = 0, last = 0;

        next(ps);
        if (ps->tok.type != T_IDENT || strlen(ps->tok.text) > 4)
        {
            fail(ps, ps->tok.position, "a swizzle expected");
            return;
        }
        for (const char *ch = ps->tok.text; *ch; ch++, n++)
        {
            if ((last = component(*ch)) < 0)
            {
                fail(ps, ps->tok.position, "'%c' is no component", *ch);
                return;
            }
            src->swizzle[n] = (uint8_t)last;
        }
        /* One component stands for all four. Two and three are not in the grammar; drivers that
         * take them repeat the last one, and so does this. */
        for (; n < 4; n++) src->swizzle[n] = (uint8_t)last;
        if (scalar && strlen(ps->tok.text) != 1) fail(ps, ps->tok.position, "one component expected");
        next(ps);
    }
    else if (scalar && !literal) fail(ps, ps->tok.position, "a component expected: the operand is a scalar");
}

/* A destination: a temporary or an output, [.mask]. */
static void destination(struct parser *ps, struct glmt_arb_dst *dst)
{
    struct glmt_arb_program *p = ps->prog;
    size_t position = ps->tok.position;

    memset(dst, 0, sizeof(*dst));
    dst->mask = 0xf;
    if (is_ident(ps, "result"))
    {
        dst->file = ARB_FILE_OUTPUT;
        dst->index = (uint16_t)result_binding(ps);
    }
    else if (ps->tok.type == T_IDENT)
    {
        struct symbol *s = find_symbol(ps, ps->tok.text);

        if (!s || (s->kind != SYM_TEMP && s->kind != SYM_OUTPUT))
        {
            fail(ps, position, s ? "%s can not be written" : "%s is not declared", ps->tok.text);
            return;
        }
        next(ps);
        dst->file = s->kind == SYM_TEMP ? ARB_FILE_TEMP : ARB_FILE_OUTPUT;
        dst->index = s->index;
    }
    else
    {
        fail(ps, position, "a destination expected");
        return;
    }
    if (ps->failed) return;
    if (dst->file == ARB_FILE_OUTPUT)
    {
        if (p->position_invariant && p->target == GLMT_ARB_VERTEX && dst->index == ARB_VARY_POSITION)
            fail(ps, position, "result.position is written in a program with ARB_position_invariant");
        p->outputs |= 1u << dst->index;
    }
    if (accept(ps, '.'))
    {
        int last = -1;

        dst->mask = 0;
        if (ps->tok.type != T_IDENT || !ps->tok.text[0])
        {
            fail(ps, ps->tok.position, "a write mask expected");
            return;
        }
        for (const char *ch = ps->tok.text; *ch; ch++)
        {
            int c = component(*ch);
            if (c <= last)
            {
                fail(ps, ps->tok.position, "\"%s\" is no write mask", ps->tok.text);
                return;
            }
            dst->mask |= (uint8_t)(1 << c);
            last = c;
        }
        next(ps);
    }
}

/* ---- statements ---- */

static struct glmt_arb_ins *add_instruction(struct parser *ps)
{
    struct glmt_arb_program *p = ps->prog;

    if (p->ins_count == ps->ins_capacity)
    {
        uint32_t capacity = ps->ins_capacity ? ps->ins_capacity * 2 : 64;
        struct glmt_arb_ins *ins = realloc(p->ins, capacity * sizeof(*ins));
        if (!ins)
        {
            fail(ps, ps->tok.position, "out of memory");
            return NULL;
        }
        p->ins = ins;
        ps->ins_capacity = capacity;
    }
    memset(&p->ins[p->ins_count], 0, sizeof(*p->ins));
    return &p->ins[p->ins_count++];
}

static void instruction(struct parser *ps, const struct token *name)
{
    struct glmt_arb_program *p = ps->prog;
    char base[8];
    size_t n = strlen(name->text);
    bool saturate = false;
    struct glmt_arb_ins *ins;
    int op;

    /* a fragment program's instructions may clamp their result: ADD_SAT */
    if (p->target == GLMT_ARB_FRAGMENT && n == 7 && !strcmp(name->text + 3, "_SAT"))
    {
        saturate = true;
        n = 3;
    }
    if (n != 3)
    {
        fail(ps, name->position, "%s is no instruction", name->text);
        return;
    }
    memcpy(base, name->text, 3);
    base[3] = 0;
    for (op = 0; op < ARB_OP_COUNT; op++)
        if (!strcmp(ops[op].name, base) && (ops[op].targets & (p->target == GLMT_ARB_VERTEX ? VP : FP))) break;
    if (op == ARB_OP_COUNT)
    {
        fail(ps, name->position, "%s is no instruction of a %s program", name->text, p->target == GLMT_ARB_VERTEX ? "vertex" : "fragment");
        return;
    }
    if (!(ins = add_instruction(ps))) return;
    ins->op = (uint8_t)op;
    ins->saturate = saturate;

    if (op == ARB_KIL)
    {
        source(ps, &ins->src[0], false, true);
        return;
    }
    if (op == ARB_ARL)
    {
        struct symbol *s = ps->tok.type == T_IDENT ? find_symbol(ps, ps->tok.text) : NULL;

        if (!s || s->kind != SYM_ADDRESS)
        {
            fail(ps, ps->tok.position, "an address register expected");
            return;
        }
        next(ps);
        ins->dst.file = ARB_FILE_ADDRESS;
        ins->dst.index = s->index;
        ins->dst.mask = 1;
        if (accept(ps, '.'))
        {
            if (!is_ident(ps, "x")) fail(ps, ps->tok.position, "an address register is written as .x");
            next(ps);
        }
    }
    else destination(ps, &ins->dst);

    if (op == ARB_SWZ)
    {
        /* SWZ dst, src, x, -y, 0, 1: a swizzle that may also put in 0, 1 and signs */
        expect(ps, ',');
        source(ps, &ins->src[0], false, false);
        ins->src[0].negate = 0;
        for (int i = 0; i < 4 && !ps->failed; i++)
        {
            expect(ps, ',');
            if (accept(ps, '-')) ins->src[0].negate |= (uint8_t)(1 << i);
            else accept(ps, '+');
            if (ps->tok.type == T_NUMBER && ps->tok.integer && (ps->tok.number == 0.0 || ps->tok.number == 1.0))
                ins->src[0].swizzle[i] = ps->tok.number == 0.0 ? ARB_SWZ_ZERO : ARB_SWZ_ONE;
            else if (ps->tok.type == T_IDENT && strlen(ps->tok.text) == 1 && component(ps->tok.text[0]) >= 0)
                ins->src[0].swizzle[i] = (uint8_t)component(ps->tok.text[0]);
            else fail(ps, ps->tok.position, "0, 1 or a component expected");
            next(ps);
        }
        return;
    }
    for (int i = 0; i < ops[op].sources && !ps->failed; i++)
    {
        expect(ps, ',');
        source(ps, &ins->src[i], ops[op].scalar & (1 << i), true);
    }
    if (op == ARB_TEX || op == ARB_TXB || op == ARB_TXP)
    {
        /* , texture[n], 2D: the target starts with a digit, so it is read as characters */
        char target[8];
        size_t t = 0, position;
        unsigned unit;

        expect(ps, ',');
        if (!is_ident(ps, "texture")) fail(ps, ps->tok.position, "texture[n] expected");
        next(ps);
        unit = bracket_index(ps, GLMT_ARB_TEX_UNITS, "the texture unit", true);
        if (!is_punct(ps, ',')) fail(ps, ps->tok.position, "',' expected");
        if (ps->failed) return;
        skip_space(ps);
        position = ps->at;
        while (ps->at < ps->len && isalnum((unsigned char)ps->text[ps->at]) && t < sizeof(target) - 1) target[t++] = ps->text[ps->at++];
        target[t] = 0;
        next(ps);
        ins->tex_unit = (uint8_t)unit;
        if (!strcmp(target, "2D")) ins->tex_target = ARB_TEX_2D;
        else if (!strcmp(target, "3D")) ins->tex_target = ARB_TEX_3D;
        else if (!strcmp(target, "CUBE")) ins->tex_target = ARB_TEX_CUBE;
        else if (!strcmp(target, "RECT")) ins->tex_target = ARB_TEX_RECT;
        else
        {
            fail(ps, position, "the texture target %s is not supported", target);
            return;
        }
        /* a unit has one target in a program */
        if ((p->tex_units & (1u << unit)) && p->tex_target[unit] != ins->tex_target)
            fail(ps, position, "texture[%u] is sampled as two different targets", unit);
        p->tex_units |= 1u << unit;
        p->tex_target[unit] = ins->tex_target;
    }
}

static void declare_param(struct parser *ps)
{
    struct token name = declared_name(ps);
    bool array = false;
    unsigned declared = 0, count = 0;
    int first = (int)ps->prog->param_count;

    if (accept(ps, '['))
    {
        array = true;
        if (!is_punct(ps, ']')) declared = integer(ps, GLMT_ARB_MAX_PARAMS + 1, "the array's size");
        expect(ps, ']');
    }
    expect(ps, '=');
    if (ps->failed) return;
    if (array)
    {
        expect(ps, '{');
        do
        {
            unsigned n = 1;

            if (is_ident(ps, "program") || is_ident(ps, "state")) binding(ps, true, &n);
            else if (starts_constant(ps)) constant(ps);
            else fail(ps, ps->tok.position, "a parameter expected");
            count += n;
        } while (!ps->failed && accept(ps, ','));
        expect(ps, '}');
        if (!ps->failed && declared && declared != count)
            fail(ps, name.position, "%s is declared with %u elements and given %u", name.text, declared, count);
    }
    else if (is_ident(ps, "program") || is_ident(ps, "state")) first = binding(ps, false, &count);
    else if (starts_constant(ps)) first = constant(ps);
    else fail(ps, ps->tok.position, "a parameter expected");
    add_symbol(ps, &name, SYM_PARAM, (uint16_t)first, array ? (uint16_t)count : 0);
}

static void statement(struct parser *ps)
{
    struct glmt_arb_program *p = ps->prog;
    struct token word = ps->tok;

    next(ps);
    if (!strcmp(word.text, "OPTION"))
    {
        struct token option = ps->tok;

        next(ps);
        if (option.type == T_IDENT && !strcmp(option.text, "ARB_position_invariant") && p->target == GLMT_ARB_VERTEX)
        {
            struct glmt_arb_param param = {.kind = ARB_PARAM_MATRIX, .matrix = ARB_MATRIX_MVP};

            p->position_invariant = true;
            p->inputs |= 1u << ARB_ATTRIB_POSITION;
            p->outputs |= 1u << ARB_VARY_POSITION;
            for (int row = 0; row < 4; row++)
            {
                param.row = (uint8_t)row;
                p->mvp_param[row] = (uint16_t)add_param(ps, &param, option.position);
            }
        }
        else if (option.type == T_IDENT && p->target == GLMT_ARB_FRAGMENT &&
                 (!strcmp(option.text, "ARB_precision_hint_fastest") || !strcmp(option.text, "ARB_precision_hint_nicest")))
        {
            /* nothing to do: a Metal function has one precision */
        }
        else fail(ps, option.position, "the option %s is not supported", option.type == T_IDENT ? option.text : "?");
    }
    else if (!strcmp(word.text, "TEMP") || !strcmp(word.text, "ADDRESS"))
    {
        bool temp = word.text[0] == 'T';

        do
        {
            struct token name = declared_name(ps);
            uint32_t *count = temp ? &p->temp_count : &p->address_count;

            if (*count == (temp ? GLMT_ARB_MAX_TEMPS : GLMT_ARB_MAX_ADDRESSES))
                fail(ps, name.position, "more than %d %s", temp ? GLMT_ARB_MAX_TEMPS : GLMT_ARB_MAX_ADDRESSES, temp ? "temporaries" : "address registers");
            add_symbol(ps, &name, temp ? SYM_TEMP : SYM_ADDRESS, (uint16_t)*count, 0);
            if (!ps->failed) (*count)++;
        } while (!ps->failed && accept(ps, ','));
    }
    else if (!strcmp(word.text, "ATTRIB"))
    {
        struct token name = declared_name(ps);
        unsigned index = 0;

        expect(ps, '=');
        if (is_ident(ps, "vertex") && p->target == GLMT_ARB_VERTEX) index = vertex_attribute(ps);
        else if (is_ident(ps, "fragment") && p->target == GLMT_ARB_FRAGMENT) index = fragment_attribute(ps);
        else fail(ps, ps->tok.position, "an attribute expected");
        add_symbol(ps, &name, SYM_INPUT, (uint16_t)index, 0);
    }
    else if (!strcmp(word.text, "OUTPUT"))
    {
        struct token name = declared_name(ps);
        unsigned index = 0;

        expect(ps, '=');
        if (is_ident(ps, "result")) index = result_binding(ps);
        else fail(ps, ps->tok.position, "a result expected");
        add_symbol(ps, &name, SYM_OUTPUT, (uint16_t)index, 0);
    }
    else if (!strcmp(word.text, "PARAM")) declare_param(ps);
    else if (!strcmp(word.text, "ALIAS"))
    {
        struct token name = declared_name(ps);
        struct symbol *old;

        expect(ps, '=');
        if (ps->tok.type != T_IDENT || !(old = find_symbol(ps, ps->tok.text))) fail(ps, ps->tok.position, "a declared name expected");
        else
        {
            struct symbol copy = *old;
            add_symbol(ps, &name, copy.kind, copy.index, copy.count);
        }
        next(ps);
    }
    else instruction(ps, &word);
    expect(ps, ';');
}

struct glmt_arb_program *glmt_arb_parse(int target, const char *text, size_t len, struct glmt_arb_error *error)
{
    static const char *const headers[] = {"!!ARBvp1.0", "!!ARBfp1.0"};
    struct parser ps = {.text = text, .len = len, .error = error};
    struct glmt_arb_program *p;
    bool ended = false;

    memset(error, 0, sizeof(*error));
    error->position = -1;
    if (!(p = calloc(1, sizeof(*p))))
    {
        error->position = 0;
        snprintf(error->message, sizeof(error->message), "out of memory");
        return NULL;
    }
    p->target = target;
    p->window_param = -1;
    ps.prog = p;

    if (len < strlen(headers[target]) || memcmp(text, headers[target], strlen(headers[target])))
        fail(&ps, 0, "the program does not start with %s", headers[target]);
    ps.at = strlen(headers[target]);
    next(&ps);
    while (!ps.failed)
    {
        if (ps.tok.type == T_EOF)
        {
            fail(&ps, ps.tok.position, "the program has no END");
            break;
        }
        if (ps.tok.type != T_IDENT)
        {
            fail(&ps, ps.tok.position, "a statement expected");
            break;
        }
        if (!strcmp(ps.tok.text, "END"))
        {
            ended = true;
            break;
        }
        statement(&ps);
    }
    free(ps.symbols);
    if (ps.failed || !ended)
    {
        glmt_arb_free(p);
        return NULL;
    }
    /* A vertex program has to say where the vertex is, and a fragment program what color it has. */
    if (target == GLMT_ARB_VERTEX && !(p->outputs & (1u << ARB_VARY_POSITION)))
    {
        error->position = 0;
        snprintf(error->message, sizeof(error->message), "the program does not write result.position");
        glmt_arb_free(p);
        return NULL;
    }
    return p;
}

void glmt_arb_free(struct glmt_arb_program *program)
{
    if (!program) return;
    free(program->ins);
    free(program);
}

/* ---- Metal Shading Language ---- */

/* The two structs every function shares. A vertex function writes all of the first (what a program
 * does not write is 0), a fragment function reads what it needs of the second: Metal pairs them by
 * the names in user(). The position is marked invariant because id Tech 4 draws a surface once to
 * fill depth and again, with another function, to light it where depth is equal: both must come to
 * the same position from the same arithmetic. (The library has to be compiled with
 * preserveInvariance for the mark to count.) */
const char glmt_arb_msl_prelude[] =
    "#include <metal_stdlib>\n"
    "using namespace metal;\n"
    "struct glmt_vout\n"
    "{\n"
    "    float4 position [[position, invariant]];\n"
    "    float4 c0 [[user(c0)]];\n"
    "    float4 c1 [[user(c1)]];\n"
    "    float4 fog [[user(fog)]];\n"
    "    float4 tc0 [[user(tc0)]];\n"
    "    float4 tc1 [[user(tc1)]];\n"
    "    float4 tc2 [[user(tc2)]];\n"
    "    float4 tc3 [[user(tc3)]];\n"
    "    float4 tc4 [[user(tc4)]];\n"
    "    float4 tc5 [[user(tc5)]];\n"
    "    float4 tc6 [[user(tc6)]];\n"
    "    float4 tc7 [[user(tc7)]];\n"
    "};\n"
    "struct glmt_fin\n"
    "{\n"
    "    float4 position [[position]];\n"
    "    float4 c0 [[user(c0)]];\n"
    "    float4 c1 [[user(c1)]];\n"
    "    float4 fog [[user(fog)]];\n"
    "    float4 tc0 [[user(tc0)]];\n"
    "    float4 tc1 [[user(tc1)]];\n"
    "    float4 tc2 [[user(tc2)]];\n"
    "    float4 tc3 [[user(tc3)]];\n"
    "    float4 tc4 [[user(tc4)]];\n"
    "    float4 tc5 [[user(tc5)]];\n"
    "    float4 tc6 [[user(tc6)]];\n"
    "    float4 tc7 [[user(tc7)]];\n"
    "};\n";

struct text
{
    char *data;
    size_t used, capacity;
    bool failed;
};

static void put(struct text *t, const char *format, ...) __attribute__((format(printf, 2, 3)));
static void put(struct text *t, const char *format, ...)
{
    va_list args;
    int n;

    if (t->failed) return;
    for (;;)
    {
        va_start(args, format);
        n = vsnprintf(t->data + t->used, t->capacity - t->used, format, args);
        va_end(args);
        if (n >= 0 && (size_t)n < t->capacity - t->used) break;
        {
            size_t capacity = t->capacity ? t->capacity * 2 : 4096;
            char *data = realloc(t->data, capacity);
            if (!data)
            {
                t->failed = true;
                return;
            }
            t->data = data;
            t->capacity = capacity;
        }
    }
    t->used += (size_t)n;
}

static const char *const varying_names[ARB_VARY_COUNT] = {
    "position", "c0", "c1", "fog", "tc0", "tc1", "tc2", "tc3", "tc4", "tc5", "tc6", "tc7", "psize", "back0", "back1",
};

/* A float as Metal reads it back to the same value. */
static void put_float(struct text *t, float value)
{
    char buffer[40];

    snprintf(buffer, sizeof(buffer), "%.9g", (double)value);
    put(t, "%s", buffer);
    /* "1" would be an int, "1e+10" and "1.5" are floats already */
    if (!strpbrk(buffer, ".en")) put(t, ".0");
}

static void put_param(struct text *t, const struct glmt_arb_program *p, unsigned index)
{
    const struct glmt_arb_param *param = &p->params[index];

    if (param->kind != ARB_PARAM_CONST)
    {
        put(t, "p[%d]", param->slot);
        return;
    }
    put(t, "float4(");
    for (int i = 0; i < 4; i++)
    {
        if (i) put(t, ", ");
        put_float(t, param->value[i]);
    }
    put(t, ")");
}

/* A source operand as a float4 expression. */
static void put_source(struct text *t, const struct glmt_arb_program *p, const struct glmt_arb_src *src)
{
    static const char xyzw[] = "xyzw";
    bool identity = src->swizzle[0] == 0 && src->swizzle[1] == 1 && src->swizzle[2] == 2 && src->swizzle[3] == 3;
    bool vertex = p->target == GLMT_ARB_VERTEX;

    if (src->negate) put(t, "(-");
    switch (src->file)
    {
    case ARB_FILE_TEMP: put(t, "t%u", src->index); break;
    case ARB_FILE_INPUT:
        if (vertex) put(t, "in.a%u", src->index);
        else if (src->index == ARB_VARY_POSITION) put(t, "window");
        else put(t, "in.%s", varying_names[src->index]);
        break;
    default:
        if (src->relative) put(t, "array%u[clamp(addr%u + (%d), 0, %u)]", src->index, src->address, src->offset, src->array_size - 1u);
        else if (identity) put_param(t, p, src->index);
        else
        {
            /* (a literal float4(...) takes a swizzle, but only in parentheses is it plain to read) */
            put(t, "(");
            put_param(t, p, src->index);
            put(t, ")");
        }
        break;
    }
    if (!identity) put(t, ".%c%c%c%c", xyzw[src->swizzle[0]], xyzw[src->swizzle[1]], xyzw[src->swizzle[2]], xyzw[src->swizzle[3]]);
    if (src->negate) put(t, ")");
}

/* SWZ's operand: each component the source's, 0 or 1, with its own sign. */
static void put_extended_swizzle(struct text *t, const struct glmt_arb_program *p, const struct glmt_arb_src *src)
{
    static const char xyzw[] = "xyzw";
    struct glmt_arb_src plain = *src;

    plain.negate = 0;
    for (int i = 0; i < 4; i++) plain.swizzle[i] = (uint8_t)i;
    put(t, "float4(");
    for (int i = 0; i < 4; i++)
    {
        if (i) put(t, ", ");
        if (src->negate & (1 << i)) put(t, "-");
        if (src->swizzle[i] == ARB_SWZ_ZERO) put(t, "0.0");
        else if (src->swizzle[i] == ARB_SWZ_ONE) put(t, "1.0");
        else
        {
            put_source(t, p, &plain);
            put(t, ".%c", xyzw[src->swizzle[i]]);
        }
    }
    put(t, ")");
}

static void put_instruction(struct text *t, const struct glmt_arb_program *p, const struct glmt_arb_ins *ins)
{
    static const char xyzw[] = "xyzw";
    char mask[6] = "";
    int n = 0;

#define A put_source(t, p, &ins->src[0])
#define B put_source(t, p, &ins->src[1])
#define C put_source(t, p, &ins->src[2])
    put(t, "    ");
    if (ins->op == ARB_KIL)
    {
        put(t, "if (any(");
        A;
        put(t, " < float4(0.0))) discard_fragment();\n");
        return;
    }
    if (ins->op == ARB_ARL)
    {
        put(t, "addr%u = int(floor(", ins->dst.index);
        A;
        put(t, ".x));\n");
        return;
    }

    /* r is the instruction's result as a float4; the destination takes the masked part */
    put(t, "r = ");
    switch (ins->op)
    {
    case ARB_ABS: put(t, "abs("); A; put(t, ")"); break;
    case ARB_ADD: A; put(t, " + "); B; break;
    case ARB_SUB: A; put(t, " - "); B; break;
    case ARB_MUL: A; put(t, " * "); B; break;
    case ARB_MAD: A; put(t, " * "); B; put(t, " + "); C; break;
    case ARB_MIN: put(t, "min("); A; put(t, ", "); B; put(t, ")"); break;
    case ARB_MAX: put(t, "max("); A; put(t, ", "); B; put(t, ")"); break;
    case ARB_MOV: A; break;
    case ARB_FLR: put(t, "floor("); A; put(t, ")"); break;
    case ARB_FRC: put(t, "fract("); A; put(t, ")"); break;
    /* a < 0 ? b : c, per component */
    case ARB_CMP: put(t, "select("); C; put(t, ", "); B; put(t, ", "); A; put(t, " < float4(0.0))"); break;
    /* a * b + (1 - a) * c */
    case ARB_LRP: put(t, "mix("); C; put(t, ", "); B; put(t, ", "); A; put(t, ")"); break;
    case ARB_DP3: put(t, "float4(dot("); A; put(t, ".xyz, "); B; put(t, ".xyz))"); break;
    case ARB_DP4: put(t, "float4(dot("); A; put(t, ", "); B; put(t, "))"); break;
    case ARB_DPH: put(t, "float4(dot("); A; put(t, ".xyz, "); B; put(t, ".xyz) + "); B; put(t, ".w)"); break;
    case ARB_DST: put(t, "float4(1.0, "); A; put(t, ".y * "); B; put(t, ".y, "); A; put(t, ".z, "); B; put(t, ".w)"); break;
    case ARB_XPD: put(t, "float4(cross("); A; put(t, ".xyz, "); B; put(t, ".xyz), 0.0)"); break;
    case ARB_SGE: put(t, "float4("); A; put(t, " >= "); B; put(t, ")"); break;
    case ARB_SLT: put(t, "float4("); A; put(t, " < "); B; put(t, ")"); break;
    case ARB_EX2: put(t, "float4(exp2("); A; put(t, ".x))"); break;
    case ARB_LG2: put(t, "float4(log2("); A; put(t, ".x))"); break;
    case ARB_RCP: put(t, "float4(1.0 / "); A; put(t, ".x)"); break;
    case ARB_RSQ: put(t, "float4(rsqrt(abs("); A; put(t, ".x)))"); break;
    case ARB_POW: put(t, "float4(pow("); A; put(t, ".x, "); B; put(t, ".x))"); break;
    case ARB_SIN: put(t, "float4(sin("); A; put(t, ".x))"); break;
    case ARB_COS: put(t, "float4(cos("); A; put(t, ".x))"); break;
    case ARB_SCS: put(t, "float4(cos("); A; put(t, ".x), sin("); A; put(t, ".x), 0.0, 0.0)"); break;
    case ARB_EXP: put(t, "glmt_exp("); A; put(t, ".x)"); break;
    case ARB_LOG: put(t, "glmt_log("); A; put(t, ".x)"); break;
    case ARB_LIT: put(t, "glmt_lit("); A; put(t, ")"); break;
    case ARB_SWZ: put_extended_swizzle(t, p, &ins->src[0]); break;
    case ARB_TEX:
    case ARB_TXB:
    case ARB_TXP:
    {
        unsigned unit = ins->tex_unit;
        const char *coords = ins->tex_target == ARB_TEX_2D || ins->tex_target == ARB_TEX_RECT ? "xy" : "xyz";

        put(t, "tex%u.sample(smp%u, ", unit, unit);
        if (ins->tex_target == ARB_TEX_RECT) put(t, "(");
        A;
        put(t, ".%s", coords);
        if (ins->op == ARB_TXP)
        {
            put(t, " / ");
            A;
            put(t, ".w");
        }
        /* a rectangle texture is addressed in texels */
        if (ins->tex_target == ARB_TEX_RECT) put(t, ") / float2(tex%u.get_width(), tex%u.get_height())", unit, unit);
        if (ins->op == ARB_TXB)
        {
            put(t, ", bias(");
            A;
            put(t, ".w)");
        }
        put(t, ")");
        break;
    }
    default: put(t, "float4(0.0)"); break;
    }
    put(t, ";\n    ");
#undef A
#undef B
#undef C

    for (int i = 0; i < 4; i++)
        if (ins->dst.mask & (1 << i)) mask[n++] = xyzw[i];
    mask[n] = 0;
    if (ins->dst.file == ARB_FILE_TEMP) put(t, "t%u", ins->dst.index);
    else if (p->target == GLMT_ARB_FRAGMENT) put(t, "%s", ins->dst.index == ARB_FRAG_COLOR ? "color" : "depth");
    else if (ins->dst.index >= ARB_VARY_POINTSIZE) put(t, "%s", varying_names[ins->dst.index]);
    else put(t, "out.%s", varying_names[ins->dst.index]);
    if (n == 4) put(t, ins->saturate ? " = saturate(r);\n" : " = r;\n");
    else put(t, ins->saturate ? ".%s = saturate(r).%s;\n" : ".%s = r.%s;\n", mask, mask);
}

char *glmt_arb_msl(const struct glmt_arb_program *p, const char *function)
{
    struct text text = {0}, *t = &text;
    bool vertex = p->target == GLMT_ARB_VERTEX;
    bool uses[ARB_OP_COUNT] = {false};

    for (uint32_t i = 0; i < p->ins_count; i++) uses[p->ins[i].op] = true;

    /* the three instructions that are more than an expression */
    if (uses[ARB_LIT])
        put(t, "static float4 glmt_lit(float4 v)\n{\n"
               "    return float4(1.0, max(v.x, 0.0), v.x > 0.0 ? pow(max(v.y, 0.0), clamp(v.w, -128.0, 128.0)) : 0.0, 1.0);\n}\n");
    if (uses[ARB_EXP])
        put(t, "static float4 glmt_exp(float x)\n{\n    return float4(exp2(floor(x)), x - floor(x), exp2(x), 1.0);\n}\n");
    if (uses[ARB_LOG])
        put(t, "static float4 glmt_log(float x)\n{\n"
               "    float e = floor(log2(abs(x)));\n    return float4(e, abs(x) / exp2(e), log2(abs(x)), 1.0);\n}\n");

    if (vertex)
    {
        put(t, "struct %s_in\n{\n", function);
        for (unsigned i = 0; i < 16; i++)
            if (p->inputs & (1u << i)) put(t, "    float4 a%u [[attribute(%u)]];\n", i, i);
        put(t, "};\n");
        put(t, "vertex glmt_vout %s(%s_in in [[stage_in]], constant float4 *p [[buffer(%d)]])\n{\n", function, function,
            GLMT_ARB_VERTEX_PARAM_BUFFER);
        put(t, "    glmt_vout out = {};\n");
        for (unsigned i = ARB_VARY_POINTSIZE; i < ARB_VARY_COUNT; i++)
            if (p->outputs & (1u << i)) put(t, "    float4 %s = float4(0.0);\n", varying_names[i]);
    }
    else
    {
        put(t, "struct %s_out\n{\n    float4 color [[color(0)]];\n", function);
        if (p->outputs & (1u << ARB_FRAG_DEPTH)) put(t, "    float depth [[depth(any)]];\n");
        put(t, "};\n");
        put(t, "fragment %s_out %s(glmt_fin in [[stage_in]], constant float4 *p [[buffer(%d)]]", function, function,
            GLMT_ARB_FRAGMENT_PARAM_BUFFER);
        for (unsigned i = 0; i < GLMT_ARB_TEX_UNITS; i++)
        {
            static const char *const types[] = {"", "texture2d", "texture3d", "texturecube", "texture2d"};
            if (p->tex_units & (1u << i))
                put(t, ",\n    %s<float> tex%u [[texture(%u)]], sampler smp%u [[sampler(%u)]]", types[p->tex_target[i]], i, i, i, i);
        }
        put(t, ")\n{\n");
        put(t, "    float4 color = float4(0.0), depth = float4(0.0);\n");
        /* fragment.position has its origin at the bottom left in OpenGL, at the top left in Metal */
        if (p->window_param >= 0)
            put(t, "    float4 window = float4(in.position.x, p[%d].y - in.position.y, in.position.z, in.position.w);\n",
                p->params[p->window_param].slot);
    }
    put(t, "    float4 r;\n");
    for (uint32_t i = 0; i < p->temp_count; i++) put(t, "    float4 t%u = float4(0.0);\n", i);
    for (uint32_t i = 0; i < p->address_count; i++) put(t, "    int addr%u = 0;\n", i);
    /* arrays read through an address register, as local arrays of their params */
    for (uint32_t i = 0; i < p->ins_count; i++)
        for (int s = 0; s < 3; s++)
        {
            const struct glmt_arb_src *src = &p->ins[i].src[s];
            bool declared = false;

            if (!src->relative) continue;
            for (uint32_t j = 0; j <= i && !declared; j++)
                for (int k = 0; k < (j == i ? s : 3); k++)
                    if (p->ins[j].src[k].relative && p->ins[j].src[k].index == src->index) declared = true;
            if (declared) continue;
            put(t, "    const float4 array%u[%u] = {", src->index, src->array_size);
            for (unsigned e = 0; e < src->array_size; e++)
            {
                if (e) put(t, ", ");
                put_param(t, p, src->index + e);
            }
            put(t, "};\n");
        }

    /* The fixed-function position, written as the fixed-function vertex function writes it (a
     * matrix times the vertex, shaders.metal): a surface drawn once by each has to come to the same
     * depth, and the same expression on the same numbers is the way to that. The parameters are the
     * matrix's rows, Metal's matrices are made of columns. */
    if (vertex && p->position_invariant)
        put(t, "    out.position = transpose(float4x4(p[%d], p[%d], p[%d], p[%d])) * float4(in.a0.xyz, 1.0);\n",
            p->params[p->mvp_param[0]].slot, p->params[p->mvp_param[1]].slot, p->params[p->mvp_param[2]].slot,
            p->params[p->mvp_param[3]].slot);
    for (uint32_t i = 0; i < p->ins_count; i++) put_instruction(t, p, &p->ins[i]);

    if (vertex)
    {
        /* OpenGL's clip space has z from -w to w, Metal's from 0 to w */
        put(t, "    out.position.z = (out.position.z + out.position.w) * 0.5;\n    return out;\n}\n");
    }
    else
    {
        put(t, "    %s_out out;\n    out.color = color;\n", function);
        if (p->outputs & (1u << ARB_FRAG_DEPTH)) put(t, "    out.depth = depth.z;\n");
        put(t, "    return out;\n}\n");
    }
    if (text.failed)
    {
        free(text.data);
        return NULL;
    }
    return text.data;
}
