# CPU별 빌드와 실행

**보통은 [cmake.md](cmake.md)의 CMake 구성을 쓴다.** 아래의 직접 실행 명령은 CMake가 없거나, 옵션과 QEMU 설정의 뜻을 확인할 때 쓴다.

`<skill>`은 스킬 폴더, `test.c`는 테스트, `dut.c`와 `dut.S`는 시험 대상이다. 옵션은 프로젝트 값으로 바꾼다. `-Wextra`까지 켠 상태로 GCC 16(x64, ARM), GCC 16(RISC-V), MSVC 19.4x, QEMU 10.2에서 확인했다.

## PC에서 실행 (C/C++, x86-64 ASM)

GCC/Clang:
```sh
gcc -std=c99 -Wall -Wextra -g -I<skill>/assets test.c dut.c dut.S <skill>/assets/x64/ut_abi.S -o ut && ./ut
```
ASM이 없으면 `ut_abi.S`를 뺀다. C++은 `g++ -std=c++11` 이상을 쓴다.

MSVC (목록의 `vcvars64.bat`을 먼저 실행한 같은 `cmd` 안에서):
```bat
ml64 /nologo /c /Fo ut_abi.obj <skill>\assets\x64\ut_abi_masm.asm
ml64 /nologo /c /Fo dut_asm.obj dut.asm
cl /nologo /W4 /Zi /fsanitize=address /I<skill>\assets test.c dut.c dut_asm.obj ut_abi.obj /Fe:ut.exe && .\ut.exe
```

커버리지 (GCC): 시험 대상만 `--coverage -O0`으로 컴파일한다.
```sh
gcc --coverage -O0 -c dut.c && gcc -I<skill>/assets --coverage test.c dut.o -o ut && ./ut && gcov -b dut.c
```

**32비트 대상 코드를 64비트 PC에서 시험할 때**: `long`, 포인터, `size_t` 크기와 구조체 정렬이 다르다. 고정 폭 자료형이 아닌 코드는 결과가 달라질 수 있으므로 보고에 적고, 가능하면 대상 CPU로도 실행한다.

## RV32

```sh
riscv64-unknown-elf-gcc -march=rv32imac_zicsr -mabi=ilp32 -Wall -Wextra -g -O1 \
  -DUT_BAREMETAL -I<skill>/assets -nostartfiles -T <skill>/assets/rv32/virt.ld \
  <skill>/assets/rv32/start.S <skill>/assets/rv32/board.c <skill>/assets/rv32/ut_abi.S \
  test.c dut.c dut.S -o ut.elf
timeout 20 qemu-system-riscv32 -M virt -cpu max -bios none -display none -monitor none -serial stdio -kernel ut.elf
```

- `-march`, `-mabi`는 프로젝트 값을 쓴다. 없으면 `rv32imac_zicsr`/`ilp32`를 쓰고 그 사실을 알린다. 시작 코드에 `zicsr`이 필요하다.
- 확인한 조합: `rv32imac`/`ilp32`, `rv32e`/`ilp32e`, `rv32imafc`/`ilp32f`, `rv32imafdc`/`ilp32d`, `rv32gcv_zba_zbb_zbs`/`ilp32d`.
- 그 밖의 확장은 해당 명령 하나를 넣은 작은 파일로 **컴파일러와 QEMU를 각각** 시험한다. 어셈블이 안 되면 컴파일러가, `UT_TRAP mcause=0x2`(잘못된 명령)면 QEMU가 지원하지 않는 것이다. 이때는 "미실행"으로 보고한다.
- `-cpu max`는 QEMU가 아는 확장을 대부분 켜므로, 실제 칩에 없는 명령도 통과한다. 칩에 없는 명령을 막는 것은 `-march`를 정확히 주는 것이다. 인라인 `.word`나 `.option arch`로 넣은 명령은 막지 못한다.
- 제조사 전용 명령은 제조사 컴파일러가 필요하고, QEMU가 모르면 실행할 수 없다. "빌드만 확인"으로 보고한다.
- **라이브러리 조합**: `riscv64-unknown-elf-gcc -print-multi-lib`에 해당 `march/mabi`가 없으면 `libgcc`, `libc`를 링크할 수 없다(`file class ELFCLASS64 incompatible`). `ut.h`는 이 라이브러리가 필요 없지만, 시험 대상이 64비트 나눗셈, 소프트웨어 실수 연산, `<string.h>`, `<math.h>`를 쓰면 필요하다.
- C++은 `-fno-exceptions -fno-rtti`로 시험했다. `start.S`와 `board.c`는 `gcc`로 따로 컴파일해 링크한다.

## ARM Cortex-M

```sh
arm-none-eabi-gcc -mcpu=cortex-m4 -mthumb -mfpu=fpv4-sp-d16 -mfloat-abi=hard -Wall -Wextra -g -O1 \
  -DUT_BAREMETAL -I<skill>/assets -nostartfiles -T <skill>/assets/cortex-m/qemu.ld \
  <skill>/assets/cortex-m/board.c <skill>/assets/cortex-m/ut_abi.S test.c dut.c dut.S -o ut.elf
timeout 20 qemu-system-arm -M mps2-an386 -display none -monitor none -serial none \
  -semihosting-config enable=on,target=native -kernel ut.elf
```

| CPU | 컴파일 옵션 | QEMU `-M` |
|---|---|---|
| M0 | `-mcpu=cortex-m0 -mfloat-abi=soft` | `microbit` |
| M3 | `-mcpu=cortex-m3 -mfloat-abi=soft` | `mps2-an385` |
| M4F | `-mcpu=cortex-m4 -mfpu=fpv4-sp-d16 -mfloat-abi=hard` | `mps2-an386` |
| M7F | `-mcpu=cortex-m7 -mfpu=fpv5-d16 -mfloat-abi=hard` | `mps2-an500` |

RAM은 기본 16KB다. mps2에서 더 필요하면 `-Wl,--defsym=UT_RAM_SIZE=0x100000`을 준다.

## 실행 수단이 없을 때

- C/C++ 로직은 PC용 컴파일러로 PC에서 시험한다. QEMU가 필요 없다.
- C 안의 인라인 ASM과 intrinsic은 그 부분만 같은 동작의 C 함수로 바꿔 나머지 로직을 PC에서 시험한다. 바꾼 부분 자체는 시험한 것이 아니므로 보고에 적는다.
- ASM 함수는 C 기준 구현과 시험 항목까지 작성하고 대상 컴파일러로 빌드만 한다. "빌드만 확인"으로 보고한다.
- 제품 옵션으로 만든 어셈블리 목록(GCC `-S`나 `objdump -d`, TI `-k`)에서 의도한 명령이 나왔는지, 보존 레지스터를 저장한 만큼 복원하는지, 스택 정렬이 맞는지 본다.
- 자료형과 구조체 배치는 실행하지 않아도 확인된다. 틀리면 컴파일이 실패한다.
  ```c
  UT_STATIC(header_size, sizeof(header_t) == 12);
  UT_STATIC(header_len,  offsetof(header_t, length) == 4);
  ```
- 이 방법으로는 연산 결과, 상태 플래그, 정렬 예외, 읽으면 지워지는 비트, 메모리 순서, 타이밍을 알 수 없다. 미실행으로 남긴다.

## 레지스터 보존 검사 (`ut_abi_call`)

`UT_ABI_OK(함수, args, ret)`는 보존 레지스터에 표시값을 넣고 함수를 호출한 뒤 바뀌었는지 본다. `args`에는 `UT_ABI_ARGS`개(RV32 8, RV32E 6, Cortex-M 4, x64 6)를 채운다. 실패하면 비트로 레지스터를 알려 준다.

| 비트 | RV32 | Cortex-M | x86-64 |
|---|---|---|---|
| 0~ | 0-11 `s0`-`s11` | 0-7 `r4`-`r11` | `rbx rbp rdi* rsi* r12 r13 r14 r15` |
| 특수 | 12 `sp`, 13 `gp`, 14 `tp` | 8 `sp` | 8 `rsp`, 9 방향 플래그 |
| 실수 | 16-27 `fs0`-`fs11` | 9 `s16`-`s31` 중 하나 이상 | 10-19 `xmm6`-`xmm15`* |

`*`는 Windows에서만 해당한다.

- 정수와 포인터 인자만 넘긴다. 실수 인자나 반환값이 있는 함수는 C에서 직접 호출해 결과를 비교하고, 레지스터 검사는 포인터로 값을 주고받는 감싸는 함수를 만들어 한다.
- `ret[0]`, `ret[1]`은 정수 반환 레지스터다(`a0`/`a1`, `r0`/`r1`, `rax`/`rdx`). 32비트 대상의 64비트 반환값은 `ret[0]`이 아래쪽이다(리틀 엔디언).
- RV32에서 하드웨어 실수 ABI가 아니면(`ilp32`) 실수 레지스터는 검사하지 않는다. 벡터 레지스터도 검사하지 않는다.
- x86-64에서 스택을 어긋나게 하고 `ret`하는 함수는 검출 전에 비정상 종료할 수 있다. `UT_SUMMARY`가 없으면 실패로 본다.
- 스택 아래로 배열을 넘겨 쓰는 오류는 배열 앞뒤에 표시값을 두어 검사한다.
- 인터럽트 처리 함수, 특수 호출 규약 함수에는 쓰지 않는다.

위에 없는 CPU는 같은 형식의 `ut_abi_call`을 새로 만들거나, 결과 비교만 하고 레지스터 검사는 "미실행"으로 보고한다.
