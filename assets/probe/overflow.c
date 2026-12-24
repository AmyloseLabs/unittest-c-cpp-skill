/* Overflows an int on purpose. SPDX: MIT-0 */
#include "quiet.h"
#include <limits.h>
#include <stdio.h>
int main(int argc, char **argv) {
    volatile int v = INT_MAX;
    (void)argv; QUIET();
    v = v + argc;
    printf("reached the end %d\n", v != 0);
    return 0;
}
