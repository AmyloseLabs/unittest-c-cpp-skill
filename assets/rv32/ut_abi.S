/* ut_abi_call for RV32 (I/E, soft or hard float ABI).  SPDX: MIT-0
 * Bits: 0-11 s0-s11, 12 sp, 13 gp, 14 tp, 16-27 fs0-fs11 (hard-float ABIs) */
#if __riscv_xlen != 32
#error "RV32 only"
#endif
#if defined(__riscv_32e) || defined(__riscv_e)
#define SREGS 0,1
#else
#define SREGS 0,1,2,3,4,5,6,7,8,9,10,11
#endif
#define FREGS 0,1,2,3,4,5,6,7,8,9,10,11
#define FRAME 160
.bss
.balign 4
ut_saved_sp: .word 0
.text
.option push
.option norelax          /* gp may be corrupt after the call */
.balign 4
.globl ut_abi_call
.type ut_abi_call, @function
ut_abi_call:
  addi sp, sp, -FRAME
  sw ra, 0(sp)
.irp n, SREGS
  sw s\n, 4+4*\n(sp)
.endr
  sw gp, 52(sp)
  sw tp, 56(sp)
  sw a2, 60(sp)
#if defined(__riscv_float_abi_double)
.irp n, FREGS
  fsd fs\n, 64+8*\n(sp)
.endr
#elif defined(__riscv_float_abi_single)
.irp n, FREGS
  fsw fs\n, 64+8*\n(sp)
.endr
#endif
  la t0, ut_saved_sp
  sw sp, 0(t0)
.irp n, SREGS
  li s\n, 0x5A5A5A00 + \n
.endr
#if defined(__riscv_float_abi_double)
.irp n, FREGS
  fcvt.d.w fs\n, s\n
.endr
#elif defined(__riscv_float_abi_single)
.irp n, FREGS
  fmv.w.x fs\n, s\n
.endr
#endif
  mv t2, a0
  mv t0, a1
  lw a0, 0(t0)
  lw a1, 4(t0)
  lw a2, 8(t0)
  lw a3, 12(t0)
  lw a4, 16(t0)
  lw a5, 20(t0)
#if !defined(__riscv_32e) && !defined(__riscv_e)
  lw a6, 24(t0)
  lw a7, 28(t0)
#endif
  jalr t2
  li t1, 0
  la t0, ut_saved_sp
  lw t0, 0(t0)
  beq sp, t0, 1f
  li t1, 1 << 12
1: mv sp, t0
.irp n, SREGS
  li t2, 0x5A5A5A00 + \n
  beq s\n, t2, 1f
  li t2, 1 << \n
  or t1, t1, t2
1:
.endr
  lw t2, 52(sp)
  beq gp, t2, 1f
  li t2, 1 << 13
  or t1, t1, t2
1: lw t2, 56(sp)
  beq tp, t2, 1f
  li t2, 1 << 14
  or t1, t1, t2
1:
#if defined(__riscv_float_abi_double) || defined(__riscv_float_abi_single)
.irp n, FREGS
  li t2, 0x5A5A5A00 + \n
#if defined(__riscv_float_abi_double)
  fcvt.d.w ft0, t2
  feq.d t0, ft0, fs\n
  bnez t0, 1f
#else
  fmv.x.w t0, fs\n
  beq t0, t2, 1f
#endif
  li t2, 1 << (16 + \n)
  or t1, t1, t2
1:
.endr
#endif
  lw t0, 60(sp)
  beqz t0, 1f
  sw a0, 0(t0)
  sw a1, 4(t0)
1:
#if defined(__riscv_float_abi_double)
.irp n, FREGS
  fld fs\n, 64+8*\n(sp)
.endr
#elif defined(__riscv_float_abi_single)
.irp n, FREGS
  flw fs\n, 64+8*\n(sp)
.endr
#endif
.irp n, SREGS
  lw s\n, 4+4*\n(sp)
.endr
  lw gp, 52(sp)
  lw tp, 56(sp)
  lw ra, 0(sp)
  addi sp, sp, FRAME
  mv a0, t1
  ret
.option pop
