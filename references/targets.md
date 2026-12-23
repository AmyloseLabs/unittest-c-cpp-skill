# CPU별 빌드와 실행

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
- 그 밖의 확장은 해당 명령 하나를 넣은 작은 파일로 **컴파일러와 시뮬레이터를 각각** 시험한다. 어셈블이 안 되면 컴파일러가, `UT_TRAP mcause=0x2`(잘못된 명령)면 시뮬레이터가 지원하지 않는 것이다. 이때는 "미실행"으로 보고한다.
- `-cpu max`는 QEMU가 아는 확장을 대부분 켜므로, 실제 칩에 없는 명령도 통과한다. 칩에 없는 명령을 막는 것은 `-march`를 정확히 주는 것이다. 인라인 `.word`나 `.option arch`로 넣은 명령은 막지 못한다.
- 제조사 전용 명령은 제조사 컴파일러와 시뮬레이터가 필요하다.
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

## QEMU가 없을 때: 사내 시뮬레이터에서 실행

테스트 파일(`test.c`), `ut.h`, `ut_abi.S`는 그대로 쓰고 `start.S`/`board.c`/링커 스크립트만 프로젝트 것으로 바꾼다.

1. **시작 코드와 링커 스크립트**: 프로젝트의 기존 파일을 쓴다. 스킬의 것은 QEMU가 메모리를 채워 준다고 가정하므로 쓰지 않는다. 시작 코드는 `.data` 복사, `.bss` 초기화, 스택 설정 후 `main`을 호출해야 한다.
2. **출력**: `-DUT_BAREMETAL`로 빌드하고 `void ut_putc(char c)`를 시뮬레이터의 콘솔이나 UART에 연결한다. 출력 수단이 없으면 빈 함수로 둔다.
3. **종료**: `main`의 반환값을 시뮬레이터의 종료 방법으로 넘긴다. 없으면 무한 반복으로 멈추고 시뮬레이터에 최대 사이클 수를 준다.
4. **결과 읽기**: 콘솔과 종료 코드가 모두 없으면 메모리의 `ut_result`(32비트 4개)를 읽는다. 주소는 `riscv64-unknown-elf-nm ut.elf | grep ut_result`로 찾는다.

| 위치 | 뜻 |
|---|---|
| `ut_result[0]` | `0x55540001` 실행 중(중간에 멈춤), `0x5554D09E` 끝까지 실행됨 |
| `[1]` `[2]` `[3]` | 전체, 실패, 건너뜀 개수 |

통과 조건은 `[0] == 0x5554D09E`, `[2] == 0`, `[1] > [3]`이다.

처음 연결할 때는 `<skill>/examples/`를 먼저 돌려 본다. 정상 빌드는 통과하고 `-DBREAK_RESULT`, `-DBREAK_ABI` 빌드는 각각 실패해야 연결이 올바른 것이다. 시뮬레이터 실행 명령을 모르면 사용자에게 묻고, 확인된 명령은 프로젝트의 테스트 폴더에 스크립트로 남긴다.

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
