/* Startup for QEMU riscv32 'virt'. QEMU's ELF loader already placed .data and
 * cleared .bss, so this file is not suitable for flash-based hardware. SPDX: MIT-0
 * Exit code: main()'s return value; 99 = trap (illegal instruction, bad access). */
.section .text.init, "ax"
.globl _start
_start:
.option push
.option norelax
  la gp, __global_pointer$
.option pop
  la sp, _stack_top
  la t0, ut_trap
  csrw mtvec, t0
  li t0, 0x2200              /* enable F/D and V state */
  csrs mstatus, t0
  la s0, __init_array_start
  la s1, __init_array_end
1: bgeu s0, s1, 2f
  lw t0, 0(s0)
  jalr t0
  addi s0, s0, 4
  j 1b
2: li a0, 0
  li a1, 0
  call main
ut_exit:
  li t0, 0x100000            /* sifive_test device */
  li t1, 0x5555
  beqz a0, 3f
  slli a0, a0, 16
  li t1, 0x3333
  or t1, t1, a0
3: sw t1, 0(t0)
4: j 4b
.balign 4
ut_trap:
  la sp, _stack_top
  csrr a0, mcause
  csrr a1, mepc
  csrr a2, mtval
  call ut_trap_report
  li a0, 99
  j ut_exit
