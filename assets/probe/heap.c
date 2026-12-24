/* Reads one byte past a malloc block on purpose. SPDX: MIT-0 */
#include "quiet.h"
#include <stdio.h>
#include <stdlib.h>
int main(int argc, char **argv) {
    volatile unsigned char *p = (volatile unsigned char *)malloc(16);
    int v;
    (void)argv; QUIET();
    if (!p) return 3;
    p[0] = 1;
    v = p[15 + argc];
    printf("reached the end %d\n", v >= 0);
    return 0;
}
