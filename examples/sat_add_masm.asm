; sat_add_asm for Win64, MASM.  SPDX: MIT-0
.code
sat_add_asm proc
ifdef BREAK_ABI
  xor ebx, ebx
endif
  mov eax, ecx
  mov r8d, ecx
  sar r8d, 31
  xor r8d, 7fffffffh
  add eax, edx
ifndef BREAK_RESULT
  cmovo eax, r8d
endif
  ret
sat_add_asm endp
end
