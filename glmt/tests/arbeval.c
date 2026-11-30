#include <math.h>
#include <string.h>

#include "arbeval.h"

static void read_source(const struct glmt_arb_program *p, const struct arb_eval *e, float (*temp)[4], const int *address,
                        const struct glmt_arb_src *src, float out[4])
{
    static const float zero[4];
    const float *v = zero;
    float full[4];

    switch (src->file)
    {
    case ARB_FILE_TEMP: v = temp[src->index]; break;
    case ARB_FILE_INPUT: v = e->input[src->index]; break;
    case ARB_FILE_PARAM:
    {
        unsigned index = src->index;
        const struct glmt_arb_param *param;

        if (src->relative)
        {
            int element = address[src->address] + src->offset;
            if (element < 0) element = 0;
            if (element > src->array_size - 1) element = src->array_size - 1;
            index += (unsigned)element;
        }
        param = &p->params[index];
        v = param->kind == ARB_PARAM_CONST ? param->value : e->slot[param->slot];
        break;
    }
    default: break;
    }
    memcpy(full, v, sizeof(full));
    for (int i = 0; i < 4; i++)
    {
        float c = src->swizzle[i] == ARB_SWZ_ZERO ? 0.0f : src->swizzle[i] == ARB_SWZ_ONE ? 1.0f : full[src->swizzle[i]];
        out[i] = src->negate & (1 << i) ? -c : c;
    }
}

static float dot3(const float *a, const float *b) { return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]; }
static void all(float r[4], float v) { r[0] = r[1] = r[2] = r[3] = v; }

void arb_eval(const struct glmt_arb_program *p, struct arb_eval *e)
{
    float temp[GLMT_ARB_MAX_TEMPS][4];
    int address[GLMT_ARB_MAX_ADDRESSES] = {0};

    memset(temp, 0, sizeof(temp));
    memset(e->output, 0, sizeof(e->output));
    e->killed = false;
    if (p->target == GLMT_ARB_VERTEX && p->position_invariant)
        for (int row = 0; row < 4; row++)
        {
            const float *m = e->slot[p->params[p->mvp_param[row]].slot], *v = e->input[ARB_ATTRIB_POSITION];
            e->output[ARB_VARY_POSITION][row] = dot3(m, v) + m[3] * v[3];
        }

    for (uint32_t n = 0; n < p->ins_count; n++)
    {
        const struct glmt_arb_ins *ins = &p->ins[n];
        float a[4] = {0}, b[4] = {0}, c[4] = {0}, r[4] = {0}, *dst;

        read_source(p, e, temp, address, &ins->src[0], a);
        read_source(p, e, temp, address, &ins->src[1], b);
        read_source(p, e, temp, address, &ins->src[2], c);
        switch (ins->op)
        {
        case ARB_ABS: for (int i = 0; i < 4; i++) r[i] = fabsf(a[i]); break;
        case ARB_ADD: for (int i = 0; i < 4; i++) r[i] = a[i] + b[i]; break;
        case ARB_SUB: for (int i = 0; i < 4; i++) r[i] = a[i] - b[i]; break;
        case ARB_MUL: for (int i = 0; i < 4; i++) r[i] = a[i] * b[i]; break;
        case ARB_MAD: for (int i = 0; i < 4; i++) r[i] = a[i] * b[i] + c[i]; break;
        case ARB_MIN: for (int i = 0; i < 4; i++) r[i] = a[i] < b[i] ? a[i] : b[i]; break;
        case ARB_MAX: for (int i = 0; i < 4; i++) r[i] = a[i] > b[i] ? a[i] : b[i]; break;
        case ARB_MOV:
        case ARB_SWZ: memcpy(r, a, sizeof(r)); break;
        case ARB_FLR: for (int i = 0; i < 4; i++) r[i] = floorf(a[i]); break;
        case ARB_FRC: for (int i = 0; i < 4; i++) r[i] = a[i] - floorf(a[i]); break;
        case ARB_CMP: for (int i = 0; i < 4; i++) r[i] = a[i] < 0.0f ? b[i] : c[i]; break;
        case ARB_LRP: for (int i = 0; i < 4; i++) r[i] = a[i] * b[i] + (1.0f - a[i]) * c[i]; break;
        case ARB_SGE: for (int i = 0; i < 4; i++) r[i] = a[i] >= b[i] ? 1.0f : 0.0f; break;
        case ARB_SLT: for (int i = 0; i < 4; i++) r[i] = a[i] < b[i] ? 1.0f : 0.0f; break;
        case ARB_DP3: all(r, dot3(a, b)); break;
        case ARB_DP4: all(r, dot3(a, b) + a[3] * b[3]); break;
        case ARB_DPH: all(r, dot3(a, b) + b[3]); break;
        case ARB_DST: r[0] = 1.0f; r[1] = a[1] * b[1]; r[2] = a[2]; r[3] = b[3]; break;
        case ARB_XPD:
            r[0] = a[1] * b[2] - a[2] * b[1];
            r[1] = a[2] * b[0] - a[0] * b[2];
            r[2] = a[0] * b[1] - a[1] * b[0];
            break;
        case ARB_EX2: all(r, exp2f(a[0])); break;
        case ARB_LG2: all(r, log2f(a[0])); break;
        case ARB_RCP: all(r, 1.0f / a[0]); break;
        case ARB_RSQ: all(r, 1.0f / sqrtf(fabsf(a[0]))); break;
        case ARB_POW: all(r, powf(a[0], b[0])); break;
        case ARB_SIN: all(r, sinf(a[0])); break;
        case ARB_COS: all(r, cosf(a[0])); break;
        case ARB_SCS: r[0] = cosf(a[0]); r[1] = sinf(a[0]); break;
        case ARB_EXP: r[0] = exp2f(floorf(a[0])); r[1] = a[0] - floorf(a[0]); r[2] = exp2f(a[0]); r[3] = 1.0f; break;
        case ARB_LOG:
        {
            float x = fabsf(a[0]), exponent = floorf(log2f(x));
            r[0] = exponent; r[1] = x / exp2f(exponent); r[2] = log2f(x); r[3] = 1.0f;
            break;
        }
        case ARB_LIT:
        {
            float power = a[3] < -128.0f ? -128.0f : a[3] > 128.0f ? 128.0f : a[3];
            r[0] = 1.0f;
            r[1] = a[0] > 0.0f ? a[0] : 0.0f;
            r[2] = a[0] > 0.0f ? powf(a[1] > 0.0f ? a[1] : 0.0f, power) : 0.0f;
            r[3] = 1.0f;
            break;
        }
        case ARB_KIL:
            if (a[0] < 0.0f || a[1] < 0.0f || a[2] < 0.0f || a[3] < 0.0f) e->killed = true;
            continue;
        case ARB_ARL:
            address[ins->dst.index] = (int)floorf(a[0]);
            continue;
        case ARB_TEX:
        case ARB_TXB:
        case ARB_TXP:
        {
            float coord[4] = {a[0], a[1], a[2], a[3]};
            if (ins->op == ARB_TXP)
                for (int i = 0; i < 3; i++) coord[i] /= a[3];
            if (e->sample) e->sample(ins->tex_unit, ins->tex_target, coord, ins->op == ARB_TXB ? a[3] : 0.0f, r);
            break;
        }
        default: break;
        }
        dst = ins->dst.file == ARB_FILE_TEMP ? temp[ins->dst.index] : e->output[ins->dst.index];
        for (int i = 0; i < 4; i++)
            if (ins->dst.mask & (1 << i)) dst[i] = ins->saturate ? (r[i] < 0.0f ? 0.0f : r[i] > 1.0f ? 1.0f : r[i]) : r[i];
    }
}
