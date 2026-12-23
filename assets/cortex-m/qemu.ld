/* Code at 0, RAM at 0x20000000. RAM size: -Wl,--defsym=UT_RAM_SIZE=0x10000 */
ENTRY(ut_reset)
SECTIONS {
  . = 0;
  .text : { KEEP(*(.vectors)) *(.text*) *(.rodata*) }
  .ARM.exidx : { *(.ARM.exidx*) }
  .ARM.extab : { *(.ARM.extab*) }
  .init_array : { __init_array_start = .; KEEP(*(SORT(.init_array*))) __init_array_end = .; }
  . = 0x20000000;
  .data : { *(.data*) }
  .bss : { *(.bss*) *(COMMON) }
  end = ALIGN(8); _end = ALIGN(8);
  _stack_top = 0x20000000 + (DEFINED(UT_RAM_SIZE) ? UT_RAM_SIZE : 0x4000);
  ASSERT(end + 0x400 <= _stack_top, "not enough RAM for the test image")
}
