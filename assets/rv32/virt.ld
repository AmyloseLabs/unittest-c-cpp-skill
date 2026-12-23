ENTRY(_start)
SECTIONS {
  . = 0x80000000;
  .text : { KEEP(*(.text.init)) *(.text*) }
  .rodata : { *(.rodata*) *(.srodata*) }
  .init_array : { __init_array_start = .; KEEP(*(SORT(.init_array*))) __init_array_end = .; }
  . = ALIGN(16);
  .data : { *(.data*) . = ALIGN(8); __global_pointer$ = . + 0x800; *(.sdata*) }
  .bss : { *(.sbss*) *(.bss*) *(COMMON) }
  . = ALIGN(16);
  end = .; _end = .;
  . += 0x100000;             /* 1 MiB heap and stack */
  _stack_top = .;
}
