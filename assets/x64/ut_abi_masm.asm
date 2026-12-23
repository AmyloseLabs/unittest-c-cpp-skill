; ut_abi_call for Win64, MASM (ml64). Same bits as ut_abi.S.  SPDX: MIT-0
.data
ut_saved_sp dq 0
.code
PAT equ 5AA55AA5C33CC300h
chk macro r, n, b
  local ok
  mov rcx, PAT + n
  cmp r, rcx
  je ok
  or r11d, 1 SHL b
ok:
endm
ut_abi_call proc
  mov rax, rcx
  mov r10, rdx
  mov r11, r8
  push rbx
  push rbp
  push rdi
  push rsi
  push r12
  push r13
  push r14
  push r15
  sub rsp, 168
  for n, <6,7,8,9,10,11,12,13,14,15>
    movups xmmword ptr [rsp + (n - 6) * 16], xmm&n
  endm
  push r11
  push r11
  mov ut_saved_sp, rsp
  sub rsp, 64
  mov rcx, [r10 + 32]
  mov [rsp + 32], rcx
  mov rcx, [r10 + 40]
  mov [rsp + 40], rcx
  for n, <6,7,8,9,10,11,12,13,14,15>
    mov ecx, 5AA55A00h + n
    movd xmm&n, ecx
    pshufd xmm&n, xmm&n, 0
  endm
  mov rcx, [r10]
  mov rdx, [r10 + 8]
  mov r8, [r10 + 16]
  mov r9, [r10 + 24]
  mov rbx, PAT + 1
  mov rbp, PAT + 2
  mov rdi, PAT + 3
  mov rsi, PAT + 4
  mov r12, PAT + 5
  mov r13, PAT + 6
  mov r14, PAT + 7
  mov r15, PAT + 8
  call rax
  xor r11d, r11d
  mov r10, ut_saved_sp
  lea rcx, [r10 - 64]
  cmp rsp, rcx
  je sp_ok
  or r11d, 100h
sp_ok:
  mov rsp, r10
  pushfq
  pop rcx
  test ecx, 400h
  je df_ok
  or r11d, 200h
  cld
df_ok:
  chk rbx, 1, 0
  chk rbp, 2, 1
  chk rdi, 3, 2
  chk rsi, 4, 3
  chk r12, 5, 4
  chk r13, 6, 5
  chk r14, 7, 6
  chk r15, 8, 7
  for n, <6,7,8,9,10,11,12,13,14,15>
    mov ecx, 5AA55A00h + n
    movd xmm0, ecx
    pshufd xmm0, xmm0, 0
    pcmpeqd xmm0, xmm&n
    pmovmskb ecx, xmm0
    xor ecx, 0FFFFh
    neg ecx
    sbb ecx, ecx
    and ecx, 1 SHL (n + 4)
    or r11d, ecx
  endm
  pop rcx
  pop rcx
  test rcx, rcx
  je no_ret
  mov [rcx], rax
  mov [rcx + 8], rdx
no_ret:
  for n, <6,7,8,9,10,11,12,13,14,15>
    movups xmm&n, xmmword ptr [rsp + (n - 6) * 16]
  endm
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
ut_abi_call endp
end
