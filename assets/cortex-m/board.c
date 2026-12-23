/* Startup, console and exit for Cortex-M on QEMU with semihosting. QEMU's ELF
 * loader fills .data directly, so this is not a flash startup file. SPDX: MIT-0
 * Exit code: main()'s return value; 99 = fault. */
#include "ut.h"
extern int main(void);
extern uint32_t _stack_top[];
extern void (*__init_array_start[])(void);
extern void (*__init_array_end[])(void);

static int semihost(int op, const void *arg) {
    register int r0 __asm__("r0") = op;
    register const void *r1 __asm__("r1") = arg;
    __asm__ volatile("bkpt 0xab" : "+r"(r0) : "r"(r1) : "memory");
    return r0;
}
static void finish(int code) {
    uint32_t block[2];
    block[0] = 0x20026; block[1] = (uint32_t)code;   /* SYS_EXIT_EXTENDED */
    semihost(0x20, block);
    for (;;) { }
}
void ut_putc(char c) { semihost(0x03, &c); }

void ut_reset(void) {
    void (**f)(void);
#ifdef __ARM_FP
    *(volatile uint32_t *)0xE000ED88u |= 0xFu << 20;  /* enable CP10/CP11 */
    __asm__ volatile("dsb\n isb");
#endif
    for (f = __init_array_start; f < __init_array_end; f++) (*f)();
    finish(main());
}
static void fault(void) { ut_puts("\nUT_TRAP Cortex-M fault\n"); finish(99); }

__attribute__((section(".vectors"), used))
const struct { uint32_t *sp; void (*handler[15])(void); } ut_vectors = {
    _stack_top, { ut_reset, fault, fault, fault, fault, fault,
    0, 0, 0, 0, fault, fault, 0, fault, fault }
};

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
