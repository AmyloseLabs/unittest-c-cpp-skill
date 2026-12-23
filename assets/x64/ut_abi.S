/* ut_abi_call for x86-64, GNU assembler. Win64 and System V.  SPDX: MIT-0
 * Bits: 0 rbx 1 rbp 2 rdi 3 rsi 4 r12 5 r13 6 r14 7 r15 8 rsp 9 direction flag
 *       10-19 xmm6-xmm15   (rdi, rsi, xmm: Win64 only) */
#if defined(_WIN32) && !defined(UT_FORCE_SYSV)
#define UT_WIN64 1
#endif
#ifdef __APPLE__
#define SYM(x) _##x
#else
#define SYM(x) x
#endif
.intel_syntax noprefix
.macro fill r, n
  mov \r, 0x5AA55AA5C33CC3\n
.endm
.macro chk r, n, bit
  mov rcx, 0x5AA55AA5C33CC3\n
  cmp \r, rcx
  je 1f
  or r11d, 1 << \bit
1:
.endm
.data
.balign 8
ut_saved_sp: .quad 0
.text
.globl SYM(ut_abi_call)
SYM(ut_abi_call):
#ifdef UT_WIN64
  mov rax, rcx
  mov r10, rdx
  mov r11, r8
#else
  mov rax, rdi
  mov r10, rsi
  mov r11, rdx
#endif
  push rbx
  push rbp
  push rdi
  push rsi
  push r12
  push r13
  push r14
  push r15
  sub rsp, 168
#ifdef UT_WIN64
.irp n, 6,7,8,9,10,11,12,13,14,15
  movups [rsp + (\n - 6) * 16], xmm\n
.endr
#endif
  push r11
  push r11
  mov [rip + ut_saved_sp], rsp
  sub rsp, 64
#ifdef UT_WIN64
  mov rcx, [r10 + 32]
  mov [rsp + 32], rcx
  mov rcx, [r10 + 40]
  mov [rsp + 40], rcx
.irp n, 6,7,8,9,10,11,12,13,14,15
  mov ecx, 0x5AA55A00 + \n
  movd xmm\n, ecx
  pshufd xmm\n, xmm\n, 0
.endr
  mov rcx, [r10]
  mov rdx, [r10 + 8]
  mov r8, [r10 + 16]
  mov r9, [r10 + 24]
  fill rdi, 03
  fill rsi, 04
#else
  mov rdi, [r10]
  mov rsi, [r10 + 8]
  mov rdx, [r10 + 16]
  mov rcx, [r10 + 24]
  mov r8, [r10 + 32]
  mov r9, [r10 + 40]
#endif
  fill rbx, 01
  fill rbp, 02
  fill r12, 05
  fill r13, 06
  fill r14, 07
  fill r15, 08
  call rax
  xor r11d, r11d
  mov r10, [rip + ut_saved_sp]
  lea rcx, [r10 - 64]
  cmp rsp, rcx
  je 1f
  or r11d, 1 << 8
1: mov rsp, r10
  pushfq
  pop rcx
  test ecx, 0x400
  je 1f
  or r11d, 1 << 9
  cld
1:
  chk rbx, 01, 0
  chk rbp, 02, 1
#ifdef UT_WIN64
  chk rdi, 03, 2
  chk rsi, 04, 3
#endif
  chk r12, 05, 4
  chk r13, 06, 5
  chk r14, 07, 6
  chk r15, 08, 7
#ifdef UT_WIN64
.irp n, 6,7,8,9,10,11,12,13,14,15
  mov ecx, 0x5AA55A00 + \n
  movd xmm0, ecx
  pshufd xmm0, xmm0, 0
  pcmpeqd xmm0, xmm\n
  pmovmskb ecx, xmm0
  cmp ecx, 0xffff
  je 1f
  or r11d, 1 << (\n + 4)
1:
.endr
#endif
  pop rcx
  pop rcx
  test rcx, rcx
  je 1f
  mov [rcx], rax
  mov [rcx + 8], rdx
1:
#ifdef UT_WIN64
.irp n, 6,7,8,9,10,11,12,13,14,15
  movups xmm\n, [rsp + (\n - 6) * 16]
.endr
#endif
  add rsp, 168
  pop r15
  pop r14
  pop r13
  pop r12
  pop rsi
  pop rdi
  pop rbp
  pop rbx
  mov eax, r11d
  ret
#if defined(__linux__) && defined(__ELF__)
.section .note.GNU-stack,"",@progbits
#endif
