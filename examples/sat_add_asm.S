/* sat_add_asm for RV32, Cortex-M (v7-M+/v6-M) and x86-64.  SPDX: MIT-0
 * -DBREAK_RESULT / -DBREAK_ABI plant defects that the tests must catch. */
#if defined(__riscv)
.globl sat_add_asm
sat_add_asm:
#ifdef BREAK_ABI
  li s1, 0
#endif
  add t0, a0, a1
#ifndef BREAK_RESULT
  slt t1, t0, a0
  slti t2, a1, 0
  beq t1, t2, 1f
  srai t0, a0, 31
  li t1, 0x7fffffff
  xor t0, t0, t1
1:
#endif
  mv a0, t0
  ret
#elif defined(__arm__)
.syntax unified
.thumb
.globl sat_add_asm
.thumb_func
.type sat_add_asm, %function
sat_add_asm:
#ifdef BREAK_ABI
  movs r5, #0
#endif
  adds r0, r0, r1
#ifndef BREAK_RESULT
  bvc 1f
  asrs r0, r0, #31
  movs r1, #1
  lsls r1, r1, #31
  eors r0, r1
1:
#endif
  bx lr
#elif defined(__x86_64__)
.intel_syntax noprefix
#ifdef __APPLE__
#define SYM(x) _##x
#else
#define SYM(x) x
#endif
#if defined(_WIN32) && !defined(UT_FORCE_SYSV)
#define A ecx
#define B edx
#else
#define A edi
#define B esi
#endif
.globl SYM(sat_add_asm)
SYM(sat_add_asm):
#ifdef BREAK_ABI
  xor ebx, ebx
#endif
  mov eax, A
  mov r8d, A
  sar r8d, 31
  xor r8d, 0x7fffffff
  add eax, B
#ifndef BREAK_RESULT
  cmovo eax, r8d
#endif
  ret
#if defined(__linux__) && defined(__ELF__)
.section .note.GNU-stack,"",@progbits
#endif
#endif
