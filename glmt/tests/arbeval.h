/* Runs a parsed ARB program on the CPU, for the tests: what the instructions mean, apart from how
 * they are written in Metal's language. The reference is the two extension specifications. */
#ifndef GLMT_TEST_ARBEVAL_H
#define GLMT_TEST_ARBEVAL_H

#include "arbprog.h"

struct arb_eval
{
    float input[16][4];                  /* by attribute number, or by ARB_VARY_* */
    float slot[GLMT_ARB_MAX_PARAMS][4];  /* the parameter buffer, by slot */
    float output[16][4];                 /* by ARB_VARY_*, or by ARB_FRAG_* */
    bool killed;                         /* KIL discarded the fragment */
    /* TEX, TXP, TXB: coord is what the texture is addressed with (TXP's division done) */
    void (*sample)(unsigned unit, int target, const float coord[4], float bias, float out[4]);
};

void arb_eval(const struct glmt_arb_program *p, struct arb_eval *e);

#endif
