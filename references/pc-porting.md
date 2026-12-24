# 제품 코드를 PC에서 빌드하기

제품 소스는 고치지 않는다. 아래 방법은 모두 테스트 폴더 안에서 끝난다.

## 빌드 설정 읽기

실제 빌드 기록(`compile_commands.json`, 빌드 로그, 생성된 Makefile)이 가장 정확하다. 없으면 IDE 프로젝트를 읽는다.

| 파일 | 도구 |
|---|---|
| `.cproject` | Eclipse 계열: TI CCS, Xilinx SDK/Vitis, STM32CubeIDE, e² studio |
| `.uvprojx`, `.ewp`, `.vcxproj` | Keil, IAR, Visual Studio |

모두 XML이다. **사용 중인 구성(Debug/Release) 하나**에서 매크로, include 경로와 순서, 언어 표준, CPU 옵션, 최적화, 제외된 파일을 읽는다. 구성마다 값이 다르므로 섞지 않는다. 표준이 적혀 있지 않으면 컴파일러의 기본값이므로, 가정한 값을 보고한다.

## 없는 헤더 (Linux, RTOS, 제조사)

`termios.h`, `FreeRTOS.h`, `xparameters.h`처럼 PC에 없는 헤더는 `tests/unit/fake/`에 같은 이름과 같은 하위 경로로 만들고, 그 폴더를 include 경로 맨 앞에 둔다.

1. 빈 파일로 시작해 컴파일 오류가 요구하는 선언만 넣는다. 제품 헤더는 되도록 원본을 쓴다.
2. **상수와 구조체는 원본과 대조한다.** 원본 헤더가 없으면 대상 컴파일러로 `UT_STATIC(b115200, B115200 == 0010002);`를 컴파일해 확인한다. 확인하지 못한 값은 가정으로 보고한다.
3. 대상 컴파일러가 있으면 원본 헤더로도 제품 소스를 컴파일해 본다.
4. 상수 하나 때문에 헤더 여러 개를 가짜로 만들지 않는다. 값을 테스트에 옮기고 원본의 파일과 줄을 적는다. **제품이 실제로 쓰는 값**을 시험해야 하므로 임의의 값으로 바꾸지 않는다.
5. `#ifdef __linux__`로 갈리는 헤더는 그 헤더 하나만 감싸는 파일을 `fake/`에 두고, 거기서만 매크로를 정의한다. 전체에 정의하면 표준 헤더가 깨진다.

**`#include "x.h"`는 소스와 같은 폴더의 `x.h`를 먼저 찾는다.** `-I`와 `-iquote`로는 바꿀 수 없다. 이때는 원본과 **같은 중복 방지 매크로**를 쓰는 가짜 헤더를 먼저 넣는다. 그러면 원본의 내용은 건너뛴다. `#pragma once`를 쓰는 원본에는 듣지 않는다.
```cmake
ut_add_test(uart SOURCES test_uart.c ../../src/uart.c
  OPTIONS "SHELL:-include ${CMAKE_CURRENT_SOURCE_DIR}/fake/bsp.h")     # MSVC: /FI<파일>
```

C++ 클래스는 제품 헤더를 그대로 두고 구현(`.cpp`)만 가짜로 만들어 링크한다. 쓰지 않는 가상 함수도 정의해야 링크된다. `windows.h`는 `ERROR`, `min` 같은 매크로를 정의하므로 제품 헤더와 같은 파일에서 포함하지 않는다.

링커가 설명 없이 실패하면(종료 코드 1이나 5) 보안 차단으로 단정하지 않는다. 가짜 클래스에서 정의가 빠진 가상 함수가 흔한 원인이며 `nm`으로 찾는다.

C++의 private 함수는 되도록 public 함수를 거쳐 시험한다. 직접 불러야 하면 제품 헤더를 고치지 않는다. GCC와 Clang은 컴파일 옵션 `-fno-access-control`이면 된다. MSVC에서는 명시적 템플릿 인스턴스화를 쓴다.
```cpp
template <class M, M p> struct Open { friend M steal() { return p; } };
using Crc = uint16_t (Dut::*)(uint8_t *, uint16_t);
Crc steal();
template struct Open<Crc, &Dut::calcCrc_>;        // (dut.*steal())(data, n)
```

## 컴파일되지 않는 코드

| 증상 | 방법 |
|---|---|
| C와 C++ 소스가 섞여 있다 | `gcc {opt} … -x c ../../src/a.c -x c++ test_x.cpp -x none -lstdc++ -static -o {exe}`. `g++`는 `.c`도 C++로 컴파일하므로 쓰지 않는다. `-std=c++17`과 `-include`가 C 파일에도 걸리면 C 파일을 먼저 따로 컴파일한다. |
| 헤더에 `extern` 없는 `inline` 함수만 있어 링크가 안 된다(C) | `-fgnu89-inline` |
| `size_t &`에 `uint32_t`를 넘기는 32비트 전용 C++ 코드 | 32비트 빌드(`-m32`, `pc-msvc32`)를 쓴다. 없으면 테스트 폴더에 자료형만 맞춘 가짜 헤더를 둔다. |
| 제품이 **개편 중이라 원래 컴파일러로도 실패한다** | 먼저 원래 컴파일러로 확인해 오류를 결함 한 건으로 적는다. 옛 구조를 흉내 낸 가짜 헤더로 로직만 시험하고, 보고에 가정을 적는다. 이미 나간 제품의 결함과 개편 중인 코드의 결함을 나눠 보고한다. |
| MinGW에서 `tmpfile()`이 실패한다 | 테스트 폴더에 파일을 직접 열고 끝나면 지운다. |

## 검사가 엉뚱한 곳에서 멈출 때

`-fsanitize=undefined`는 그대로 두고, **원인을 확인한 검사 하나만** 끈다. 끈 검사와 이유를 보고에 적는다.

| 증상 | 원인 | 옵션 |
|---|---|---|
| `-O2`에서만 제한 시간 초과. 코드에 `while (!flag);` | GCC가 `volatile bool` 검사를 넣으면서 반복을 끝나지 않게 만든다(GCC 16에서 확인) | `-fno-sanitize=bool` |
| `#pragma pack` 구조체나 그 멤버의 참조에서 멈춤 | 정렬 검사. x86과 ARM Cortex-A는 대개 문제없지만, **정렬되지 않은 접근을 못 하는 대상이면 제품 결함이다** | `-fno-sanitize=alignment` |
| 레지스터 값을 만드는 `1 << 31`, `uint16_t << 16`에서 멈춤 | 부호 있는 정수의 시프트. GCC, Clang, MSVC에서는 의도대로 동작한다 | `-fno-sanitize=shift-base`. 폭을 넘는 시프트 검사는 남는다 |

어느 줄인지 모르면 위 옵션을 하나씩 넣어 보거나 `gdb -batch -ex run -ex bt <실행 파일>`을 쓴다.

드물게 멈추는 스레드 코드는 한 번 실행해서는 드러나지 않는다. 테스트 안에서 생성과 종료를 수천 번 반복한다.

## 초기화 누락

우연히 0인 메모리에서는 드러나지 않는다. 값을 채운 메모리에서 실행한다.

```cpp
alignas(Dut) static unsigned char mem[sizeof(Dut)];
memset(mem, 0xA5, sizeof mem);
Dut *d = new (mem) Dut();          // 초기화하지 않은 멤버는 0xA5로 남는다
```
- **반드시 `-fno-lifetime-dse`를 넣는다.** 없으면 GCC가 `-O2`에서 `memset`을 지워 결함이 있어도 통과한다.
- 지역 변수는 `-ftrivial-auto-var-init=pattern`(GCC 12, Clang 16 이상)으로 채운다. `bool`은 0으로 채워져 드러나지 않으므로 `-O2 -Wall -Wextra`의 `maybe-uninitialized` 경고와 코드로 확인한다.

## 32비트 주소

- **고정 주소**(`(volatile uint32_t *)0x80000000`): `ut_fixed_alloc(0x80000000u, 크기)`로 그 주소에 메모리를 둔다. `NULL`이면 주소 매크로를 바꾸거나 접근 함수를 가짜로 만든다.
- **포인터를 `uint32_t`에 넣는 코드**: 버퍼를 `ut_fixed_alloc`으로 낮은 주소에 만든다. 함수 주소라면 32비트 빌드(`m32`, `pc-msvc32`)를 쓰거나, MinGW에서는 실행 파일을 4GB 아래에 둔다.
  ```cmake
  LIBS -Wl,--image-base,0x10000000 -Wl,--disable-dynamicbase -Wl,--disable-high-entropy-va
  ```
- 정수와 포인터 크기가 다르다는 경고는 64비트 PC에서만 나온다. 이유를 적고 남겨 둔다.

## 돌아오지 않는 함수

`for(;;)`로 끝나는 오류 처리 함수는 반복 안에서 부르는 함수(지연, 워치독)를 가짜로 바꾸고, 정한 횟수 뒤에 빠져나온다. C는 `longjmp`, C++은 테스트 전용 예외를 던진다. C++에서 `longjmp`를 쓰면 소멸자가 불리지 않는다. 반복 안에 부르는 함수가 없으면 시험할 수 없으므로 미실행으로 보고한다.

## 메모리 검사 (`ut_guard.h`)

AddressSanitizer가 없을 때 쓴다.
```c
#include "ut_guard.h"
unsigned char *p = (unsigned char *)ut_guard_alloc(13);   /* p[13]을 읽기만 해도 비정상 종료 */
UT_REQUIRE(p != NULL);
```
```cmake
ut_add_test(parser SOURCES test_parser.c ../../src/parser.c GUARD_MALLOC EACH)
```
- `GUARD`는 위 함수만, `GUARD_MALLOC`은 제품의 `malloc`까지 검사한다(GNU 링커).
- 입력 버퍼는 **시험할 길이만큼만** 할당한다. 넉넉한 배열에 넣으면 밖을 읽어도 드러나지 않는다.
- 전역 배열과 구조체 안의 배열은 자동으로 검사되지 않는다. 객체를 통째로 `ut_guard_alloc`한 메모리에 두면(C++은 placement new) 끝을 넘는 접근을 찾는다.
- `GUARD_MALLOC`은 크기를 16(32비트는 8)의 배수로 올리므로, 그 배수가 아닌 크기에서 몇 바이트 넘는 접근은 놓칠 수 있다.
- 비정상 종료하는 테스트가 있으면 `EACH`로 나눠 나머지를 살린다. `main`이 `ut_init(argc, argv)`를 불러야 한다.
