/* Saturating signed 32-bit add: results outside int32_t clamp to its limits. SPDX: MIT-0 */
#ifndef SAT_ADD_H
#define SAT_ADD_H
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
int32_t sat_add_c(int32_t a, int32_t b);
int32_t sat_add_asm(int32_t a, int32_t b);
#ifdef __cplusplus
}
#endif
#endif
