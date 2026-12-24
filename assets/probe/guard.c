/* Checks ut_guard.c on this PC. SPDX: MIT-0 */
#include "quiet.h"
#include <stdio.h>
#include <string.h>
#include "ut_guard.h"
int main(int argc, char **argv) {
    volatile unsigned char *p;
    QUIET();
    if (argc > 1 && !strcmp(argv[1], "fixed")) {
        volatile uint32_t *f = (volatile uint32_t *)ut_fixed_alloc((uintptr_t)0x80000000u, 4096);
        if (!f) return 2;
        *(volatile uint32_t *)(uintptr_t)0x80000010u = 7;
        return f[4] == 7 ? 0 : 1;
    }
    p = (volatile unsigned char *)ut_guard_alloc(13);
    if (!p) return 2;
    p[0] = 1; p[12] = 1;
    if (argc > 1) printf("reached the end %d\n", p[13]);
    return 0;
}
