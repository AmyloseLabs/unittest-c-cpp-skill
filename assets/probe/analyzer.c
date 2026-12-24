/* Use after free on purpose, to be found without running. SPDX: MIT-0 */
#include <stdlib.h>
int f(void) {
    int *p = (int *)malloc(sizeof(int)), v;
    if (!p) return 0;
    *p = 1;
    free(p);
    v = *p;
    return v;
}
