---
name: unittest-c-cpp-skill
description: C, C++, 어셈블리(x86-64, ARM Cortex-M, RISC-V RV32) 함수와 모듈의 유닛테스트를 작성하고 빌드·실행해 결과를 보고한다. 사용자가 특정 함수나 파일의 유닛테스트, 단위 테스트, 경계값 테스트, 커버리지 보강, 버그 재현 테스트, ASM과 C 구현의 결과 비교, 레지스터 보존 검사를 요청할 때 사용한다. Write, build and run unit tests for C/C++/assembly functions, including bare-metal RV32 and Cortex-M code on QEMU. Use when asked to unit test a C/C++/ASM function or file, reproduce a bug with a test, or compare assembly against a C reference. 설치된 컴파일러와 QEMU를 자동으로 찾으며 인터넷, 관리자 권한, 외부 테스트 프레임워크가 필요 없다.
---

# C/C++/ASM 유닛테스트

목적은 구현한 코드의 버그를 시뮬레이션이나 보드 검증으로 넘기기 **전에** 함수·모듈 단위로 잡는 것이다. 통합 시뮬레이션 실행과 정적분석은 이 스킬의 범위가 아니다.

아래에서 `<skill>`은 이 파일이 있는 폴더다.

## 반드시 지킬 것

- **실행하지 않은 테스트를 통과로 보고하지 않는다.** 결과는 통과 / 실패 / 빌드만 확인 / 미실행으로 구분한다.
- **실패를 없애려고 기대값을 바꾸지 않는다.** 기대값은 사양에서 정한다. 기대값 자체가 틀렸으면 근거를 밝히고 고친다.
- **제품 소스는 승인 없이 수정하지 않는다.** 결함을 찾으면 보고하고, 수정은 사용자가 요청할 때만 한다.
- 도구를 사용자 승인 없이 설치하거나 내려받지 않는다. 프로젝트 코드를 외부로 보내지 않는다.
- 프로젝트에 이미 테스트 프레임워크, 빌드 스크립트, 실행 방법이 있으면 그것을 따른다. 이 스킬의 `ut.h`는 없을 때만 쓴다.

## 절차

### 1. 대상 파악
- 대상 함수의 구현, 선언, 호출하는 쪽, 관련 자료형과 매크로를 읽는다.
- 기대 동작의 근거를 찾는다: 사용자 설명 → 사양서 → 헤더 주석 → 호출하는 쪽의 사용법. **구현 코드는 기대값의 근거가 아니다.** 근거가 없거나 구현과 어긋나고 그 차이가 결과를 가르면 사용자에게 묻는다.
- 빌드 설정(Makefile, CMakeLists.txt, `compile_commands.json`, IDE 프로젝트)에서 컴파일러, `-D` 매크로, include 경로, CPU 옵션(`-march`, `-mabi`, `-mcpu`)을 읽는다.

### 2. 컴파일러와 실행 수단 선택
**기본은 CMake + GCC다.** 프로젝트가 다른 구성을 정해 두지 않았으면 PC 테스트는 PC용 GCC와 CMake/CTest로 만들고 실행한다. GCC와 MSVC가 모두 있어도 GCC를 쓴다. MSVC는 PC용 GCC가 없거나 사용자가 지정할 때만 쓴다. `gcc -dumpmachine`이 `riscv...-elf`나 `arm-none-eabi`면 PC용이 아니다.

프로젝트 설정이 항상 우선한다. 설정에 없으면 `~/.unittest-c-cpp-skill/toolchains.tsv`를 읽는다. 파일이 없거나, 적힌 경로가 없어졌거나, **도구 문제로 구성·빌드가 실패하면** 다시 탐지한다.

- Windows: `powershell -NoProfile -ExecutionPolicy Bypass -File <skill>/scripts/detect.ps1`
- Linux/macOS: `sh <skill>/scripts/detect.sh`
- 스크립트 실행이 막혀 있으면 `gcc --version` 등을 직접 실행해 확인한다.
- 목록에 없는 설치 폴더는 `-ExtraDirs <폴더>`(Windows) 또는 인자(`detect.sh <폴더>`)로 넘긴다.

탐지 결과 끝의 `# verdicts` 아래에 용도별 준비 상태가 나온다. 사용자에게 도구를 직접 확인하라고 시키지 말고 이 줄대로 처리한다.

| 판정 | 처리 |
|---|---|
| `READY` | 그대로 진행한다. |
| `SETUP` | `to do`의 내용을 AI가 처리하고 진행한다. 방법은 cmake.md의 "도구 상태에 맞추기"에 있다. |
| `BUILD-ONLY` | QEMU가 없다. [설치를 제안](references/install-qemu.md)하고, 거절하면 "빌드만 확인"으로 진행한다. |
| `MISSING` | `pc`면 테스트를 실행할 수 없다. [설치를 제안](references/install-tools.md)한다. 이번 작업에 필요 없는 대상이면 무시한다. |

후보가 여럿이고 프로젝트 설정으로도 정할 수 없을 때만 사용자에게 묻는다.

**PC에서 실행할 수 있는 것은 모두 PC에서 먼저 실행한다.** 대상이 RV32나 Cortex-M용 C 코드여도 마찬가지다. QEMU는 필수가 아니다.

| 대상 | 실행 수단 |
|---|---|
| C/C++ 로직 | PC에서 실행. 하드웨어 접근은 가짜로 바꾼다. |
| 이 PC와 다른 CPU의 ASM, 인라인 ASM, intrinsic | QEMU가 있으면 QEMU에서 실행 |
| 위 ASM인데 QEMU가 없음 | [설치를 제안](references/install-qemu.md)한다. 거절하거나 설치할 수 없으면 대상 컴파일러로 빌드만 하고 "빌드만 확인"으로 보고 |

CPU별 명령과 QEMU가 없을 때의 방법은 [references/targets.md](references/targets.md)에 있다.

### 3. 시험 항목 정하기
[references/test-design.md](references/test-design.md)를 참고해 정상값, 경계값, 오류 입력, 상태 변화를 고르고, 항목과 기대값의 근거를 짧게 제시한다. 근거가 분명하면 승인을 기다리지 말고 진행한다.

### 4. 테스트 작성
- 테스트 프로젝트가 없으면 **AI가 직접 만든다.** [references/cmake.md](references/cmake.md)의 순서대로 `tests/unit/`에 독립된 CMake 프로젝트를 만든다. CMake가 설치되어 있지 않을 때만 컴파일러를 직접 실행한다. 폴더 구조나 CMake 작성 방법을 사용자에게 묻지 않는다.
- 모듈마다 테스트 파일을 하나씩 두고 실행 파일도 따로 만든다. 그래야 동시에 실행할 수 있다.
- 위치는 프로젝트의 기존 테스트 폴더, 없으면 `tests/unit/`이다. 필요한 파일은 `<skill>/assets/`에서 그곳으로 복사해 저장소만으로 다시 실행할 수 있게 한다.
- 의존 함수는 가짜 함수로 바꾸고, 하드웨어 레지스터 접근은 분리한다. 방법은 test-design.md에 있다.
- ASM 함수는 결과값과 함께 `UT_ABI_OK`로 레지스터 보존을 검사한다.

```c
#define UT_IMPLEMENTATION          /* 소스 파일 하나에만 */
#include "ut.h"
#include "sat_add.h"

UT_TEST(clamps_at_max) { UT_EQ_INT(sat_add_c(INT32_MAX, 1), INT32_MAX); }

int main(void) { UT_RUN(clamps_at_max); return ut_finish(); }
```

검사 매크로(실제값, 기대값 순): `UT_TRUE` `UT_FALSE` `UT_EQ_INT` `UT_EQ_HEX`(부호 없는 값) `UT_EQ_MEM` `UT_EQ_STR` `UT_NEAR`(실수), `UT_REQUIRE`(실패 시 그 테스트 중단), `UT_SKIP`. 완성된 예는 `<skill>/examples/`에 있다.

### 5. 빌드와 실행
- 경고를 켠다(`-Wall -Wextra` 또는 `/W4`). PC용 테스트에는 오류 검사도 켠다. CMake 구성은 자동으로 켜고, 직접 컴파일할 때는 목록에 `asan`이 있거나 MSVC면 AddressSanitizer를, MinGW GCC면 `-fsanitize=undefined -fsanitize-trap=undefined -fstack-protector-strong`을 쓴다.
- 테스트와 QEMU는 멈출 수 있으므로 **항상 제한 시간을 둔다.**
- **테스트 실행 파일이 2개 이상이면 동시에 빌드·실행한다.** CMake 구성은 `ctest --preset pc`(기존 CTest 구성은 `ctest -j`)로 실행한다. CMake가 없을 때만 `<skill>/scripts/run_tests.ps1` 또는 `run_tests.sh`를 쓴다. 방법은 [references/parallel.md](references/parallel.md)에 있다.
- 통과 조건: `UT_SUMMARY` 줄이 있고 `failed=0`이며, 종료 코드가 0이다. `UT_SUMMARY`가 없으면 중간에 끝난 것이므로 실패다. `skipped`가 0이 아니면 건너뛴 항목을 따로 보고한다.
- 종료 코드: 1~90 실패한 테스트 수, 91 실제로 통과한 테스트 없음, 99 CPU 예외, 124 제한 시간 초과(`timeout` 사용 시).

### 6. 테스트가 결함을 잡는지 확인
핵심 검사 하나를 골라, 제품 소스의 **임시 복사본**에 결함을 넣거나 기대값을 잠시 틀리게 해서 실제로 실패하는지 본다. 확인한 뒤 되돌린다.

### 7. 보고
- 대상, 사용한 컴파일러와 옵션, 실행 수단
- 통과 / 실패 / 빌드만 확인 / 미실행 건수. 실패는 입력, 실제값, 기대값, 원인이 제품 코드인지 테스트인지
- 측정했으면 커버리지와 시험하지 못한 분기
- 근거 없이 현재 동작을 기대값으로 삼은 항목
- 만든 파일과 다시 실행하는 명령
- 유닛테스트로 확인하지 못한 것(타이밍, 인터럽트, 실제 레지스터 동작)

문제가 생기면 [references/troubleshooting.md](references/troubleshooting.md)를 본다.
