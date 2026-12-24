---
name: unittest-c-cpp-skill
description: C, C++, 어셈블리(x86-64, ARM Cortex-M, RISC-V RV32) 함수와 모듈의 유닛테스트를 작성하고 빌드·실행해 결과를 보고한다. 사용자가 특정 함수나 파일의 유닛테스트, 단위 테스트, 경계값 테스트, 커버리지 보강, 버그 재현 테스트, ASM과 C 구현의 결과 비교, 레지스터 보존 검사를 요청할 때 사용한다. Write, build and run unit tests for C/C++/assembly functions, including bare-metal RV32 and Cortex-M code on QEMU. Use when asked to unit test a C/C++/ASM function or file, reproduce a bug with a test, or compare assembly against a C reference. PC마다 다른 컴파일러와 실행 수단을 조사해 되는 방법을 고르며 인터넷, 관리자 권한, 외부 테스트 프레임워크가 필요 없다.
---

# C/C++/ASM 유닛테스트

목적은 구현한 코드의 버그를 시뮬레이션이나 보드 검증으로 넘기기 **전에** 함수·모듈 단위로 잡는 것이다. 이 스킬은 사용자가 개발하는 제품의 결함을 찾아 고치기 위한 것이다. 경계 밖 입력을 넣는 이유는 제품이 그것을 안전하게 거부하는지 보기 위해서이며, 공격 코드는 만들지 않는다. 통합 시뮬레이션 실행과 정적분석 도구 운용은 이 스킬의 범위가 아니다. 테스트를 실행할 수 없을 때만 컴파일러에 들어 있는 분석을 보조로 쓴다.

아래에서 `<skill>`은 이 파일이 있는 폴더다.

## 반드시 지킬 것

- **실행하지 않은 테스트를 통과로 보고하지 않는다.** 결과는 통과 / 실패 / 빌드만 확인 / 미실행으로 구분한다.
- **실패를 없애려고 기대값을 바꾸지 않는다.** 기대값은 근거와 의도 추측으로 정한다. 기대값 자체가 틀렸으면 근거를 밝히고 고친다.
- **제품 소스는 승인 없이 수정하지 않는다.** 결함을 찾으면 보고하고, 수정은 사용자가 요청할 때만 한다.
- 도구를 사용자 승인 없이 설치하거나 내려받지 않는다. 프로젝트 코드를 외부로 보내지 않는다.
- 프로젝트에 이미 테스트 프레임워크, 빌드 스크립트, 실행 방법이 있으면 그것을 따른다. 이 스킬의 `ut.h`는 없을 때만 쓴다.

## 절차

### 1. 대상 파악
- 대상 함수의 구현, 선언, 호출하는 쪽, 관련 자료형과 매크로를 읽는다.
- 기대 동작을 **두 가지 방식으로 함께** 정한다. 하나만 쓰지 않는다.
  1. **근거**: 사용자 설명 → 사양서 → 헤더 주석 → 호출하는 쪽의 사용법. 구현 코드는 기대값의 근거가 아니다.
  2. **추측**: 함수 이름, 자료형, 짝이 되는 함수, 비슷한 함수, 분야의 상식으로 원래 의도를 추측한다. **주석은 오래됐거나 틀릴 수 있으므로** 근거가 있어도 추측한 의도와 비교한다.
- 둘이 같으면 근거로, 근거가 없으면 추측으로 시험한다. 둘이 어긋나면 "주석과 코드 불일치"로 시험하고 보고한다. 추측했다고 멈추거나 묻지 않는다. 쓰는 법은 checklist.md 2절에 있다.
- **제품 소스의 컴파일 경고를 먼저 읽는다.** 프로젝트의 컴파일러나 PC의 GCC로 `-O2 -Wall -Wextra`(`/W4`)를 켜고 대상 파일을 컴파일한다. `-w`로 끄지 않는다. `==` 대신 쓴 `=`, `& … ==`의 우선순위, 부호 다른 비교(`-1 > 0u`), 초기화 누락은 경고만으로 드러난다. 경고마다 결함인지 판단해 시험 항목에 넣는다. 이미 설치된 `clang-tidy`나 `cppcheck`가 있으면 함께 쓴다(이름 없는 `lock_guard`는 GCC가 경고하지 않는다).
- 빌드 설정(Makefile, CMakeLists.txt, `compile_commands.json`, IDE 프로젝트)에서 컴파일러, `-D` 매크로, include 경로, CPU 옵션(`-march`, `-mabi`, `-mcpu`)을 읽는다.

### 2. 환경 조사와 수단 선택
**특정 컴파일러를 전제로 하지 않는다.** PC에 무엇이 있고 무엇이 실제로 되는지 조사한 뒤 정한다. 프로젝트가 정한 컴파일러, 빌드, 테스트 명령이 있으면 그것이 항상 우선한다.

`~/.unittest-c-cpp-skill/toolchains.tsv`를 읽는다. 파일이 없거나, `host`가 이 PC와 다르거나, `caps` 열이 없거나, 적힌 경로가 없어졌거나, **도구 문제로 구성·빌드가 실패하면** 다시 조사한다(1분 안팎).

- Windows: `powershell -NoProfile -ExecutionPolicy Bypass -File <skill>/scripts/detect.ps1`
- Linux/macOS: `sh <skill>/scripts/detect.sh`
- 회사 규정으로 일부 도구만 쓸 수 있으면 `-Only <폴더>`(`detect.sh --only <폴더>`)로 그것만 조사한다. 규정이 저장된 판정보다 우선한다.
- 스크립트나 새 실행 파일이 막혀 있으면 [references/environment.md](references/environment.md)의 "직접 확인"을 따른다.
- 목록에 없는 설치 폴더는 `-ExtraDirs <폴더>`(Windows) 또는 인자(`detect.sh <폴더>`)로 넘긴다.

끝의 `# verdicts` 줄대로 처리한다. 사용자에게 도구를 직접 확인하라고 시키지 않는다.

| 판정 | 처리 |
|---|---|
| `READY` | 그대로 쓴다. |
| `SETUP` | `to do`를 AI가 처리하고 쓴다. 방법은 cmake.md의 "도구 상태에 맞추기"에 있다. |
| `DIRECT build` | CMake 없이 진행한다. 컴파일러를 직접 실행하거나 [run_tests](references/parallel.md)를 쓴다. |
| `BUILD-ONLY` | 실행할 수 없다. `rv32`, `cortex-m`이면 [QEMU 설치를 제안](references/install-qemu.md)하고, 거절하면 "빌드만 확인"으로 진행한다. |
| `UNTRIED` | 찾기만 했다. 필요할 때 environment.md를 보고 시험한다. WSL, 컨테이너는 먼저 묻는다. |
| `WARN` | PC 결과를 그대로 믿으면 안 된다. 보고에 적는다. |
| `MISSING pc` | PC에서 실행할 수 없다. [설치를 제안](references/install-tools.md)하고, 거절하면 environment.md의 "실행할 수 없을 때"를 따른다. |

수단은 **확인할 내용마다** 고르고 필요하면 함께 쓴다. 자세한 규칙은 environment.md에 있다.

| 확인할 내용 | 수단 |
|---|---|
| C/C++ 로직 | 대상이 RV32나 Cortex-M이어도 PC에서 먼저 실행한다. 제품 소스가 수정 없이 빌드되는 `pc-*` 중 `asan` → `guard` → 나머지 순으로 고른다. MSVC는 정수 오버플로와 잘못된 시프트를 잡지 못하므로, 정수 계산이 많으면 `trap`이 되는 GCC로도 실행한다. |
| 자료형 크기, 구조체 배치 | 대상 컴파일러가 있으면 `UT_STATIC`을 컴파일해 확인한다. |
| 다른 CPU의 ASM, 인라인 ASM, intrinsic | QEMU나 시뮬레이터에서 실행한다. 없으면 [references/targets.md](references/targets.md)대로 빌드와 목록만 확인한다. |

없는 헤더, 32비트 주소, 돌아오지 않는 함수 때문에 PC에서 빌드나 실행이 안 되면 [references/pc-porting.md](references/pc-porting.md)를 본다.

### 3. 시험 항목 정하기
**[references/checklist.md](references/checklist.md)를 반드시 읽고** 점검표의 질문마다 시험 항목을 정한다. 함께 [references/test-design.md](references/test-design.md)를 참고해 정상값, 경계값, 오류 입력, 상태 변화를 고르고, 항목과 기대값의 근거를 짧게 제시한다. 근거가 분명하면 승인을 기다리지 말고 진행한다.

### 4. 테스트 작성
- 테스트 프로젝트가 없으면 **AI가 직접 만든다.** [references/cmake.md](references/cmake.md)의 순서대로 `tests/unit/`에 독립된 CMake 프로젝트를 만든다. `build`가 `DIRECT`면 같은 폴더에 `ut-tests.list`를 만든다. 폴더 구조나 작성 방법을 사용자에게 묻지 않는다.
- 모듈마다 테스트 파일을 하나씩 두고 실행 파일도 따로 만든다. 그래야 동시에 실행할 수 있다.
- 위치는 프로젝트의 기존 테스트 폴더, 없으면 `tests/unit/`이다. 필요한 파일은 `<skill>/assets/`에서 그곳으로 복사해 저장소만으로 다시 실행할 수 있게 한다.
- 파일 맨 위에 `UT-CHECKLIST`를, `UT_TEST`마다 바로 위에 `basis:`(기대값의 근거)를 적는다. 형식은 checklist.md에 있다. 아래 예는 형식을 줄인 것이다.
- 의존 함수는 가짜 함수로 바꾸고, 하드웨어 레지스터 접근은 분리한다. 방법은 test-design.md에 있다.
- ASM 함수는 결과값과 함께 `UT_ABI_OK`로 레지스터 보존을 검사한다.

```c
#define UT_IMPLEMENTATION          /* 소스 파일 하나에만 */
#include "ut.h"
#include "sat_add.h"

UT_TEST(clamps_at_max) { UT_EQ_INT(sat_add_c(INT32_MAX, 1), INT32_MAX); }

int main(int argc, char **argv) { ut_init(argc, argv); UT_RUN(clamps_at_max); return ut_finish(); }
```

검사 매크로(실제값, 기대값 순): `UT_TRUE` `UT_FALSE` `UT_EQ_INT` `UT_EQ_HEX`(부호 없는 값) `UT_EQ_MEM` `UT_EQ_STR` `UT_NEAR`(실수), `UT_REQUIRE`(실패 시 그 테스트 중단), `UT_SKIP`. C++은 `UT_THROWS(식, 예외형)`, `UT_NO_THROW(식)`. 컴파일할 때 검사하는 것은 `UT_STATIC(이름, 조건)`. 완성된 예는 `<skill>/examples/`에 있다.

### 5. 빌드와 실행
- 경고를 켠다(`-Wall -Wextra` 또는 `/W4`). PC용 테스트에는 확인된 오류 검사도 켠다. CMake 구성은 자동으로 켜고, 직접 컴파일할 때는 `asan`이면 AddressSanitizer를, `trap`이면 `-fsanitize=undefined -fsanitize-trap=undefined -fstack-protector-strong`을 쓴다. `asan`이 없고 버퍼나 `malloc`을 다루면 `ut_guard.h`를 쓴다. **MinGW로 C++을 직접 컴파일할 때는 `-static`을 넣는다.** 빠뜨리면 다른 MinGW의 DLL을 읽어 정상 코드가 비정상 종료한다. 스레드가 `volatile bool`을 기다리는 코드에는 `-fno-sanitize=bool`을 더한다. 그 밖의 옵션은 pc-porting.md의 "검사가 엉뚱한 곳에서 멈출 때"에 있다.
- **최적화를 켜고도 실행한다**(프리셋 `pc-O2`, 직접 실행은 `-O2`, MSVC는 `/O2`). 초기화 누락과 우연히 통과한 테스트가 여기서 드러난다. 두 결과가 다르면 둘 다 보고한다.
- CTest로 실행하는 구성에서 비정상 종료가 있으면 `EACH`를 붙여 테스트를 나눈다.
- 테스트와 QEMU는 멈출 수 있으므로 **항상 제한 시간을 둔다.**
- **테스트 실행 파일이 2개 이상이면 동시에 빌드·실행한다.** CMake 구성은 `ctest --preset pc`(기존 CTest 구성은 `ctest -j`)로 실행한다. CMake가 없을 때만 `<skill>/scripts/run_tests.ps1` 또는 `run_tests.sh`를 쓴다. 방법은 [references/parallel.md](references/parallel.md)에 있다.
- 통과 조건: `UT_SUMMARY` 줄이 있고 `failed=0`이며, 종료 코드가 0이다. `UT_SUMMARY`가 없으면 중간에 끝난 것이므로 실패다. `skipped`가 0이 아니면 건너뛴 항목을 따로 보고한다.
- 종료 코드: 1~90 실패한 테스트 수, 91 실제로 통과한 테스트 없음, 99 CPU 예외, 124 제한 시간 초과(`timeout` 사용 시).

### 6. 완료 조건: `verify` (빠뜨리지 않는다)
**아래 명령을 실행하기 전에는 "테스트를 마쳤다"고 보고하지 않는다.** 두 최적화로 원래 코드를 빌드·실행하고, 점검표를 검사하고, 결과를 `UT-REPORT-<x>.md`에 저장한다(`test_<x>.c`의 `<x>`). 테스트 파일마다 한 번씩 실행하며, 이름이 달라 동시에 실행해도 된다. CMake 구성을 만들었어도 실행한다.

```
powershell -NoProfile -ExecutionPolicy Bypass -File <skill>/scripts/verify.ps1 -Root <프로젝트> -Dir tests/unit -Test test_x.c -Target src/x.c -Build "gcc {opt} -g -Wall -Wextra -fsanitize=undefined -fsanitize-trap=undefined -Iut -I../../src test_x.c ../../src/x.c ut/ut_guard.c -o {exe}"
sh <skill>/scripts/verify.sh -r <프로젝트> -d tests/unit -f test_x.c -t src/x.c -b "<위와 같은 빌드 명령>"
```

- `{opt}`와 `{exe}`는 그대로 적는다. MSVC는 `-Setup "<vcvars64.bat 경로>" -Opts "/Od,/O2"`를 더하고 `/Fe:{exe}`로 끝낸다. 컴파일러를 바꿔 다시 실행하면 보고서를 덮어쓰므로, 대표로 남길 것을 마지막에 실행한다.
- **테스트 실행 파일을 직접 실행하거나 실행용 스크립트를 새로 만들지 않는다.** `verify`가 테스트를 하나씩 실행하므로, 비정상 종료가 있어도 나머지 결과가 나오고 오류 창이 뜨지 않는다.
- **본 작업은 원래 코드의 결함을 찾는 것이다.** 결함 주입(`MUTATE_SUMMARY`)은 테스트가 믿을 만한지 보는 보조 확인이며, 제품 소스의 **복사본**만 바꾼다. 테스트를 새로 만들거나 바꿨을 때 한 번 한다. 테스트는 그대로 두고 제품 코드를 고치며 반복할 때는 `-NoFaults`(`verify.sh`는 `-x`)로 생략한다.
- `CHECK_SUMMARY`가 `problems=0`이 될 때까지 고친다. `SURVIVED`마다 테스트를 보강하거나, 결과가 같아지는 변경인 이유를 점검표의 `survivor`에 적는다. 이유를 적은 것은 `explained`로 세고 실패로 보지 않는다. 형식은 checklist.md에 있다.
- 제품 결함을 찾을 때마다 **바로** `tests/unit/findings-<x>.md`에 한 줄씩 적는다(위치, 입력, 실제값, 기대값, 영향). `verify`가 보고서에 넣는다. 작업이 중간에 끊겨도 결과가 남는다.

- `hint:` 줄이 나오면 **제품 결함으로 보고하기 전에** 보고서의 안내대로 옵션을 바꿔 다시 확인한다. 대표적인 비정상 종료와 멈춤은 빌드 옵션 때문일 수 있다.
- 결함 주입은 빌드를 16번 되풀이하므로 C++에서는 몇 분이 걸린다. 백그라운드로 실행하거나 `-Lines`로 시험한 함수만 지정한다.

통과한 테스트의 수는 품질의 근거가 아니다. 스크립트가 막혀 있으면 같은 내용을 직접 확인하고, 실행할 수 없으면 environment.md의 "실행할 수 없을 때"를 따른다.

### 7. 보고
자세한 내용은 `UT-REPORT-<x>.md`에 있으므로 옮겨 적지 않는다. 그 경로와 아래를 짧게 알린다.
- 대상, 사용한 컴파일러와 옵션, 실행 수단. **그 수단을 고른 이유**와 쓰지 못한 수단
- 통과 / 실패 / 빌드만 확인 / 미실행 건수. 어디서 실행했는지 함께 적는다(예: `통과(PC, ASan)`). 실패는 입력, 실제값, 기대값, 원인이 제품 코드인지 테스트인지
- `CHECK_SUMMARY`와 `MUTATE_SUMMARY` 줄 그대로. 결함 주입을 생략했으면 그 이유. 살아남은 결함과 점검표의 `found`(의심)
- 측정했으면 커버리지와 시험하지 못한 분기
- **결함 / 결함 의심(추측) / 주석과 코드 불일치**를 나눠서 건수와 내용. 추측은 확신 정도(높음/낮음)와 이유를 한 줄로 적는다
- 추측할 단서도 없어 현재 동작만 기록한 항목(`current_`로 시작하는 테스트)
- 대상과 PC의 자료형 차이(포인터, `long`, 정렬, 엔디언, `char`의 부호)가 결과에 영향을 줄 수 있는지
- 만든 파일과 다시 실행하는 명령
- 유닛테스트로 확인하지 못한 것(타이밍, 인터럽트, 실제 레지스터 동작)

문제가 생기면 [references/troubleshooting.md](references/troubleshooting.md)를 본다.
