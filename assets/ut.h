/* ut.h - dependency-free unit test header for C99 / C++11, hosted or bare metal.
 * SPDX-License-Identifier: MIT-0
 *
 * In exactly ONE source file:   #define UT_IMPLEMENTATION  before  #include "ut.h"
 * Bare metal: compile everything with -DUT_BAREMETAL and provide  void ut_putc(char).
 *
 *   UT_TEST(adds) { UT_EQ_INT(add(1, 2), 3); }
 *   int main(void) { UT_RUN(adds); return ut_finish(); }
 *
 * Checks evaluate each argument once and continue after a failure.
 * UT_REQUIRE leaves the current test function on failure.
 * ut_finish() prints "UT_SUMMARY ..." and returns 0 only if at least one test
 * passed and none failed. A run without a UT_SUMMARY line did not complete.
 */
#ifndef UT_H
#define UT_H
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif
void ut_run_(const char *name, void (*fn)(void));
void ut_skip_(const char *file, int line, const char *why);
int  ut_true_(int ok, const char *file, int line, const char *expr);
int  ut_int_(long long a, long long e, const char *file, int line, const char *expr);
int  ut_hex_(unsigned long long a, unsigned long long e, const char *file, int line, const char *expr);
int  ut_mem_(const void *a, const void *e, size_t n, const char *file, int line, const char *expr);
int  ut_str_(const char *a, const char *e, const char *file, int line, const char *expr);
int  ut_finish(void);
void ut_puts(const char *s);
/* For simulators without console or exit code: read this symbol from memory.
 * [0] 0x55540001 = running, 0x5554D09E = finished   [1] tests  [2] failed  [3] skipped */
extern volatile uint32_t ut_result[4];
#ifdef UT_BAREMETAL
void ut_putc(char c);
#endif

/* Calling-convention check, implemented in assets/<cpu>/ut_abi.*
 * Calls fn with UT_ABI_ARGS integer/pointer arguments taken from args[], stores
 * the integer return registers in ret[0..1] (ret may be NULL) and returns a bit
 * mask of violations: 0 = every callee-saved register was preserved.
 * Not reentrant. */
#if defined(__riscv_32e) || (defined(__riscv) && defined(__riscv_e))
#define UT_ABI_ARGS 6
#elif defined(__riscv)
#define UT_ABI_ARGS 8
#elif defined(__arm__)
#define UT_ABI_ARGS 4
#else
#define UT_ABI_ARGS 6
#endif
typedef void (*ut_fn)(void);
unsigned ut_abi_call(ut_fn fn, const uintptr_t *args, uintptr_t *ret);
#ifdef __cplusplus
}
#endif

#define UT_TEST(name)      static void name(void)
#define UT_RUN(name)       ut_run_(#name, name)
#define UT_SKIP(why)       do { ut_skip_(__FILE__, __LINE__, why); return; } while (0)
#define UT_TRUE(x)         ((void)ut_true_(!!(x), __FILE__, __LINE__, #x))
#define UT_FALSE(x)        ((void)ut_true_(!(x), __FILE__, __LINE__, "!(" #x ")"))
#define UT_REQUIRE(x)      do { if (!ut_true_(!!(x), __FILE__, __LINE__, #x)) return; } while (0)
/* actual, expected */
#define UT_EQ_INT(a, e)    ((void)ut_int_((long long)(a), (long long)(e), __FILE__, __LINE__, #a " == " #e))
#define UT_EQ_HEX(a, e)    ((void)ut_hex_((unsigned long long)(a), (unsigned long long)(e), __FILE__, __LINE__, #a " == " #e))
#define UT_EQ_MEM(a, e, n) ((void)ut_mem_((a), (e), (n), __FILE__, __LINE__, #a " == " #e))
#define UT_EQ_STR(a, e)    ((void)ut_str_((a), (e), __FILE__, __LINE__, #a " == " #e))
/* |a - e| <= tol; NaN fails. Pass float or double. */
#define UT_NEAR(a, e, tol) ((void)ut_true_(((a) - (e)) <= (tol) && ((e) - (a)) <= (tol), __FILE__, __LINE__, #a " ~= " #e " (tol " #tol ")"))
#define UT_ABI_OK(fn, args, ret) UT_EQ_HEX(ut_abi_call((ut_fn)(fn), (args), (ret)), 0)

#endif /* UT_H */

#if defined(UT_IMPLEMENTATION) && !defined(UT_IMPLEMENTED)
#define UT_IMPLEMENTED
#ifndef UT_BAREMETAL
#include <stdio.h>
static void ut_putc(char c) { putchar(c); if (c == '\n') fflush(stdout); }
#endif
static int ut_tests, ut_failed, ut_skipped, ut_cur_fail, ut_cur_skip;

#ifdef __cplusplus
extern "C" {
#endif
volatile uint32_t ut_result[4];
void ut_puts(const char *s) { while (*s) ut_putc(*s++); }

/* No 64-bit division: some RV32 toolchains ship no matching libgcc. */
static void ut_putx_(unsigned long long v) {
    int i = 60;
    while (i > 0 && !((v >> i) & 15)) i -= 4;
    for (; i >= 0; i -= 4) ut_putc("0123456789abcdef"[(v >> i) & 15]);
}
static void ut_putu_(unsigned long long v) {
    int i, started = 0;
    for (i = 19; i >= 0; i--) {
        unsigned long long p = 1; int k; char d = '0';
        for (k = 0; k < i; k++) p = (p << 3) + (p << 1);
        while (v >= p) { v -= p; d++; }
        if (d != '0' || started || i == 0) { ut_putc(d); started = 1; }
    }
}
static void ut_puti_(long long v) {
    if (v < 0) { ut_putc('-'); ut_putu_(0ULL - (unsigned long long)v); }
    else ut_putu_((unsigned long long)v);
}
static void ut_where_(const char *tag, const char *file, int line, const char *text) {
    ut_puts(tag); ut_puts(file); ut_putc(':'); ut_puti_(line); ut_puts(": "); ut_puts(text);
}
static void ut_fail_(const char *file, int line, const char *expr) {
    ut_cur_fail = 1; ut_where_("  FAILED ", file, line, expr);
}
void ut_run_(const char *name, void (*fn)(void)) {
    ut_cur_fail = ut_cur_skip = 0;
    ut_tests++;
    ut_result[0] = 0x55540001u;
    ut_puts("RUN  "); ut_puts(name); ut_putc('\n');
    fn();
    if (ut_cur_fail) ut_failed++; else if (ut_cur_skip) ut_skipped++;
    ut_puts(ut_cur_fail ? "FAIL " : ut_cur_skip ? "SKIP " : "PASS ");
    ut_puts(name); ut_putc('\n');
}
void ut_skip_(const char *file, int line, const char *why) {
    ut_cur_skip = 1; ut_where_("  SKIPPED ", file, line, why); ut_putc('\n');
}
int ut_true_(int ok, const char *file, int line, const char *expr) {
    if (!ok) { ut_fail_(file, line, expr); ut_putc('\n'); }
    return ok;
}
int ut_int_(long long a, long long e, const char *file, int line, const char *expr) {
    if (a == e) return 1;
    ut_fail_(file, line, expr); ut_puts(" | actual "); ut_puti_(a);
    ut_puts(", expected "); ut_puti_(e); ut_putc('\n');
    return 0;
}
int ut_hex_(unsigned long long a, unsigned long long e, const char *file, int line, const char *expr) {
    if (a == e) return 1;
    ut_fail_(file, line, expr); ut_puts(" | actual 0x"); ut_putx_(a);
    ut_puts(", expected 0x"); ut_putx_(e); ut_putc('\n');
    return 0;
}
int ut_mem_(const void *a, const void *e, size_t n, const char *file, int line, const char *expr) {
    const unsigned char *x = (const unsigned char *)a, *y = (const unsigned char *)e;
    size_t i;
    if (!x || !y) {
        if (x == y || n == 0) return 1;
        ut_fail_(file, line, expr); ut_puts(" | null pointer\n");
        return 0;
    }
    for (i = 0; i < n; i++) if (x[i] != y[i]) {
        ut_fail_(file, line, expr); ut_puts(" | byte "); ut_putu_(i);
        ut_puts(": actual 0x"); ut_putx_(x[i]); ut_puts(", expected 0x"); ut_putx_(y[i]);
        ut_putc('\n');
        return 0;
    }
    return 1;
}
int ut_str_(const char *a, const char *e, const char *file, int line, const char *expr) {
    const char *x = a, *y = e;
    if (x && y) { while (*x && *x == *y) { x++; y++; } if (*x == *y) return 1; }
    else if (x == y) return 1;
    ut_fail_(file, line, expr); ut_puts(" | actual \""); ut_puts(a ? a : "(null)");
    ut_puts("\", expected \""); ut_puts(e ? e : "(null)"); ut_puts("\"\n");
    return 0;
}
int ut_finish(void) {
    int passed = ut_tests - ut_failed - ut_skipped;
    ut_puts("UT_SUMMARY tests="); ut_puti_(ut_tests);
    ut_puts(" passed="); ut_puti_(passed);
    ut_puts(" failed="); ut_puti_(ut_failed);
    ut_puts(" skipped="); ut_puti_(ut_skipped); ut_putc('\n');
    ut_result[1] = (uint32_t)ut_tests; ut_result[2] = (uint32_t)ut_failed;
    ut_result[3] = (uint32_t)ut_skipped; ut_result[0] = 0x5554D09Eu;
    if (ut_failed) return ut_failed > 90 ? 90 : ut_failed;
    return passed > 0 ? 0 : 91; /* 91: nothing was actually tested */
}
#ifdef __cplusplus
}
#endif
#endif /* UT_IMPLEMENTATION */
