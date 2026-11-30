/* What the test files share: the counters and the checks. */
#ifndef GLMT_TEST_CHECK_H
#define GLMT_TEST_CHECK_H

#include <math.h>
#include <stdio.h>

extern int failures, checks;
extern const char *current_test;

/* test_game.c: what a program is offered goes by its name */
void test_games(void);
/* test_arbprog.c: ARB vertex and fragment programs, parsed, run and translated */
void test_arb_programs(void);
/* test_idtech4.c: id Tech 4's bring-up stage */
void test_idtech4(void);
/* test_idtech2.c: what Quake II asks for */
void test_idtech2(void);

#define CHECK(cond) \
    do \
    { \
        checks++; \
        if (!(cond)) \
        { \
            failures++; \
            printf("FAIL %s (%s:%d): %s\n", current_test, __FILE__, __LINE__, #cond); \
        } \
    } while (0)

#define CHECK_EQ(a, b) \
    do \
    { \
        long long a_ = (long long)(a), b_ = (long long)(b); \
        checks++; \
        if (a_ != b_) \
        { \
            failures++; \
            printf("FAIL %s (%s:%d): %s is %lld, expected %lld\n", current_test, __FILE__, __LINE__, #a, a_, b_); \
        } \
    } while (0)

#define CHECK_NEAR(a, b) \
    do \
    { \
        double a_ = (double)(a), b_ = (double)(b); \
        checks++; \
        if (fabs(a_ - b_) > 1e-4) \
        { \
            failures++; \
            printf("FAIL %s (%s:%d): %s is %g, expected %g\n", current_test, __FILE__, __LINE__, #a, a_, b_); \
        } \
    } while (0)

#endif
