/* C function plus its assembly version. -DNO_ASM tests the C part only. SPDX: MIT-0 */
#define UT_IMPLEMENTATION
#include "ut.h"
#include "sat_add.h"

UT_TEST(c_in_range) { UT_EQ_INT(sat_add_c(2, 3), 5); UT_EQ_INT(sat_add_c(-2, -3), -5); }
UT_TEST(c_limits) {
    UT_EQ_INT(sat_add_c(INT32_MAX, 0), INT32_MAX);
    UT_EQ_INT(sat_add_c(INT32_MAX, 1), INT32_MAX);
    UT_EQ_INT(sat_add_c(INT32_MIN, 0), INT32_MIN);
    UT_EQ_INT(sat_add_c(INT32_MIN, -1), INT32_MIN);
    UT_EQ_INT(sat_add_c(INT32_MAX, INT32_MIN), -1);
}
#ifndef NO_ASM
UT_TEST(asm_matches_c) {
    static const int32_t v[] = { 0, 1, -1, 2, -2, 1000, -1000, INT32_MAX, INT32_MAX - 1, INT32_MIN, INT32_MIN + 1 };
    const unsigned n = sizeof v / sizeof v[0];
    unsigned i, j;
    for (i = 0; i < n; i++) for (j = 0; j < n; j++) {
        uintptr_t args[UT_ABI_ARGS] = { 0 }, ret[2];
        args[0] = (uintptr_t)(intptr_t)v[i]; args[1] = (uintptr_t)(intptr_t)v[j];
        UT_ABI_OK(sat_add_asm, args, ret);
        UT_EQ_INT((int32_t)ret[0], sat_add_c(v[i], v[j]));
    }
}
#endif
int main(void) {
    UT_RUN(c_in_range);
    UT_RUN(c_limits);
#ifndef NO_ASM
    UT_RUN(asm_matches_c);
#endif
    return ut_finish();
}
