/* ut_abi_call for Cortex-M (ARMv6-M and later).  SPDX: MIT-0
 * Bits: 0-7 r4-r11, 8 sp, 9 any of s16-s31 (when built with an FPU) */
.syntax unified
.thumb
.bss
.balign 4
ut_saved_sp: .word 0
.text
.balign 4
.globl ut_abi_call
.thumb_func
.type ut_abi_call, %function
ut_abi_call:
  push {r4-r7, lr}
  mov r4, r8
  mov r5, r9
  mov r6, r10
  mov r7, r11
  push {r2, r4-r7}
#ifdef __ARM_FP
  vpush {s16-s31}
#endif
  ldr r3, =ut_saved_sp
  mov r4, sp
  str r4, [r3]
#ifdef __ARM_FP
.irp n, 16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
  ldr r4, =0x5A5A5A00 + \n
  vmov s\n, r4
.endr
#endif
  mov r12, r0
.irp n, 8,9,10,11
  ldr r4, =0x5A5A5A00 + \n
  mov r\n, r4
.endr
.irp n, 4,5,6,7
  ldr r\n, =0x5A5A5A00 + \n
.endr
  ldr r0, [r1]
  ldr r2, [r1, #8]
  ldr r3, [r1, #12]
  ldr r1, [r1, #4]
  blx r12
  movs r2, #0
.irp n, 4,5,6,7,8,9,10,11
  ldr r3, =0x5A5A5A00 + \n
  cmp r\n, r3
  beq 1f
  movs r3, #(1 << (\n - 4))
  orrs r2, r3
1:
.endr
  ldr r3, =ut_saved_sp
  ldr r3, [r3]
  mov r4, sp
  mov sp, r3
  cmp r4, r3
  beq 1f
  ldr r3, =1 << 8
  orrs r2, r3
1:
#ifdef __ARM_FP
.irp n, 16,17,18,19,20,21,22,23,24,25,26,27,28,29,30,31
  ldr r3, =0x5A5A5A00 + \n
  vmov r4, s\n
  cmp r4, r3
  beq 1f
  ldr r3, =1 << 9
  orrs r2, r3
1:
.endr
  vpop {s16-s31}
#endif
  mov r12, r2
  pop {r2, r4-r7}
  mov r8, r4
  mov r9, r5
  mov r10, r6
  mov r11, r7
  cmp r2, #0
  beq 1f
  str r0, [r2]
  str r1, [r2, #4]
1: mov r0, r12
  pop {r4-r7, pc}
.ltorg
