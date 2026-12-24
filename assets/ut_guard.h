/* ut_guard.h - test memory that stops the program on a bad access. PC only.
 * For compilers without AddressSanitizer. Add ut_guard.c to the test program.
 * SPDX-License-Identifier: MIT-0
 *
 *   unsigned char *p = (unsigned char *)ut_guard_alloc(13);   p[12] is fine, p[13] stops the program
 *   ut_guard_free(p);                                         any later use of p stops the program
 *
 * The bytes end exactly at a page nobody may touch, so p is aligned only as far as the
 * size allows: use a multiple of the element size. Reads before p are not caught.
 * Each block takes whole pages; use it for test buffers, not for millions of blocks. */
#ifndef UT_GUARD_H
#define UT_GUARD_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
/* NULL when the system does not offer such memory: use UT_SKIP, do not report a pass. */
void *ut_guard_alloc(size_t size);
void  ut_guard_free(void *p);

/* Zeroed read/write memory at exactly this address, for code that uses fixed addresses
 * such as 0x80000000 or keeps pointers in uint32_t. NULL if the address is not available. */
void *ut_fixed_alloc(uintptr_t address, size_t size);

/* The malloc calls of the code under test can use the same memory (GNU linkers):
 * compile ut_guard.c with -DUT_GUARD_MALLOC and link with
 *   -Wl,--wrap=malloc -Wl,--wrap=calloc -Wl,--wrap=realloc -Wl,--wrap=free
 * Sizes are rounded up to UT_GUARD_MALLOC_ALIGN, by default the alignment malloc promises
 * (16 on 64-bit, 8 on 32-bit). An access only a few bytes past another size is therefore
 * missed; -DUT_GUARD_MALLOC_ALIGN=1 finds it, but correct code that relies on the alignment
 * may then stop too. Not thread-safe. */
#ifdef __cplusplus
}
#endif
#endif
