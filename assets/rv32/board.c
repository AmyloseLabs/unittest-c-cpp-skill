/* Console and trap report for QEMU riscv32 'virt'. SPDX: MIT-0 */
#include "ut.h"
void ut_putc(char c) { *(volatile unsigned char *)0x10000000u = (unsigned char)c; }
static void hex(const char *k, uint32_t v) {
    int i; ut_puts(k);
    for (i = 28; i >= 0; i -= 4) ut_putc("0123456789abcdef"[(v >> i) & 15]);
}
void ut_trap_report(uint32_t cause, uint32_t epc, uint32_t tval) {
    hex("\nUT_TRAP mcause=0x", cause); hex(" mepc=0x", epc); hex(" mtval=0x", tval); ut_putc('\n');
}

/* Fallbacks for calls the compiler generates; kept even when a C library is linked. */
__attribute__((weak)) void *memcpy(void *d, const void *s, size_t n) {
    volatile unsigned char *x = (volatile unsigned char *)d; const unsigned char *y = (const unsigned char *)s;
    while (n--) *x++ = *y++;
    return d;
}
__attribute__((weak)) void *memset(void *d, int c, size_t n) {
    volatile unsigned char *x = (volatile unsigned char *)d;
    while (n--) *x++ = (unsigned char)c;
    return d;
}
