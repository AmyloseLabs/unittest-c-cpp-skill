# 테스트 프로젝트 만들기 (CMake + CTest)

사용자는 시험할 함수나 파일만 지정한다. 테스트용 CMake 프로젝트를 만들고 연결하고 확인하는 일은 AI가 끝까지 맡는다. 폴더 구조나 CMake 작성 방법을 사용자에게 묻지 않는다.

테스트 폴더는 **독립된 CMake 프로젝트**다. 제품의 `CMakeLists.txt`, 툴체인, 빌드 폴더를 수정하지 않는다.

## 만드는 순서

0. 판정이 `DIRECT build`면 이 문서 대신 [parallel.md](parallel.md)의 `ut-tests.list`를 쓴다. 복사하는 파일은 같다.
1. **이미 있는지 본다.** 프로젝트에 CTest나 GoogleTest 등의 테스트 구성이 있으면 거기에 추가하고 아래는 건너뛴다. `tests/unit/ut/cmake/ut.cmake`가 있으면 이미 만든 것이므로 `ut_add_test` 줄만 추가한다.
2. **제품 빌드 설정을 읽는다.** 대상 파일의 include 경로, `-D` 매크로, C/C++ 표준, `-march`/`-mabi`/`-mcpu`를 `compile_commands.json`, `CMakeLists.txt`, Makefile, `.vscode/`에서 찾는다.
3. **복사한다.** 기본 위치는 `tests/unit/`이다. 같은 이름의 파일이 있으면 덮어쓰지 않는다.
   ```
   tests/unit/
     CMakeLists.txt        <- <skill>/assets/cmake/template/CMakeLists.txt
     CMakePresets.json     <- <skill>/assets/cmake/template/CMakePresets.json
     .gitignore            <- "build/", "CMakeUserPresets.json", "*.obj", "*.pdb"
     ut/                   <- <skill>/assets/ 전체 (ut/cmake/template은 빼도 된다)
     test_<모듈>.c
   ```
4. **등록한다.** 모듈마다 한 줄이다. 제품 소스는 시험에 필요한 것만 넣고, 나머지 의존 함수는 테스트 파일이나 `fake_*.c`에 가짜로 만든다.
   ```cmake
   ut_add_test(filter
     SOURCES  test_filter.c ../../src/filter.c
     INCLUDES ../../include
     DEFINES  FILTER_TAPS=8)
   ```
   `EACH`는 테스트마다 따로 실행해 비정상 종료가 나도 나머지를 살린다. `GUARD`, `GUARD_MALLOC`은 버퍼 밖 읽기를 잡는다([pc-porting.md](pc-porting.md)). 제품의 C++ 표준은 `set(CMAKE_CXX_STANDARD 17)`처럼 맞춘다.
   C++을 쓰지 않고 `g++`도 없으면 `project(unit_tests C)`로 바꾸고 프리셋의 `CMAKE_CXX_COMPILER`를 지운다. C 표준은 `set(CMAKE_C_STANDARD 11)`처럼 제품과 맞춘다.
5. **RV32나 Cortex-M을 쓰면** 프리셋의 `UT_MARCH`/`UT_MABI`, 또는 `UT_CPU_FLAGS`/`UT_QEMU_MACHINE`을 제품 값으로 바꾼다. 대상 CPU의 ASM은 `if(UT_TARGET STREQUAL "rv32")` 안에 등록한다.
6. **실행해서 확인한다.** 빌드 오류는 직접 고친다. 테스트가 결함을 잡는지도 확인한다(SKILL.md 6단계).
7. **보고한다.** 만든 파일, 다시 실행하는 명령, 바꾼 설정을 알린다.

## 실행

`tests/unit/`에서 실행한다.
```
cmake --preset pc
cmake --build --preset pc
ctest --preset pc
```

| 프리셋 | 용도 |
|---|---|
| `pc` | PC용 GCC, 오류 검사 켜짐. Clang은 구성할 때 `-DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++`를 붙인다 |
| `pc-O2` | 위와 같고 최적화를 켬. `pc`와 함께 실행한다 |
| `pc-coverage` | 커버리지 측정, 오류 검사 꺼짐 |
| `rv32` | RISC-V GCC로 빌드해 QEMU에서 실행 |
| `cortex-m` | ARM GCC로 빌드해 QEMU에서 실행 |
| `pc-msvc`, `pc-msvc-O2` | MSVC, AddressSanitizer 켜짐. `vcvars64.bat`(32비트는 `vcvars32.bat`)을 실행한 `cmd`에서 쓴다. |

- C 로직은 `rv32`로 시험하더라도 `pc`로도 반드시 실행한다. QEMU에서는 배열 범위 초과 같은 오류가 드러나지 않고 통과할 수 있다.
- 동시 실행 개수는 프리셋에 8로 되어 있다. `ctest --preset pc -j 16`처럼 바꾼다.
- 일부만 실행하려면 `ctest --preset pc -R <이름>`을 쓴다.
- 프리셋은 CMake 3.21 이상과 Ninja가 필요하다. Ninja가 없으면 프리셋의 `generator`를 `MinGW Makefiles`로 바꾼다. CMake가 더 낮으면 `cmake -S . -B build/pc -G "MinGW Makefiles" -DCMAKE_C_COMPILER=gcc -DCMAKE_CXX_COMPILER=g++`을 쓴다. Windows에서 생성기를 지정하지 않으면 Visual Studio가 선택될 수 있다.
- 컴파일러가 `PATH`에 없으면 `toolchains.tsv`의 경로를 쓴다. PC는 `CMAKE_C_COMPILER`에 전체 경로를, RV32와 Cortex-M은 `-DUT_GCC_DIR=<bin 폴더>`를 준다. 개인 PC의 경로는 `CMakePresets.json`이 아니라 `CMakeUserPresets.json`에 적고 저장소에 넣지 않는다.

## 도구 상태에 맞추기

탐지 결과의 `SETUP` 줄에 적힌 `to do`를 다음과 같이 처리한다. 시스템의 `PATH`는 바꾸지 않는다.

| `to do` | 처리 |
|---|---|
| `add to PATH: <폴더>` | 아래의 `CMakeUserPresets.json`을 만든다. `cmake` 자체가 `PATH`에 없으면 전체 경로로 실행한다. |
| `set the preset generator to "MinGW Makefiles"` | `CMakePresets.json`의 `generator`를 바꾼다. |
| `cmake ... has no presets` | 위 "실행"의 `cmake -S . -B` 명령을 쓴다. 테스트는 `build/pc`에서 `ctest -j 8 --output-on-failure`로 실행한다. |
| `configure with -DUT_GCC_DIR=...`, `-DUT_QEMU=...` | 구성 명령에 붙이거나 `CMakeUserPresets.json`의 `cacheVariables`에 넣는다. |
| 판정에 `C only` | `project(unit_tests C)`로 바꾸고 프리셋의 `CMAKE_CXX_COMPILER`를 지운다. |
| `run first: ...vcvars64.bat` | `pc-msvc`를 쓸 때만 필요하다. |

`CMakeUserPresets.json`은 이 PC만의 설정이다. `.gitignore`에 추가한다. `;$penv{PATH}` 앞에 필요한 폴더를 적는다.
```json
{
  "version": 3,
  "configurePresets": [
    { "name": "pc-local", "inherits": "pc",
      "environment": { "PATH": "C:/tools/mingw64/bin;$penv{PATH}" } }
  ],
  "buildPresets": [ { "name": "pc-local", "configurePreset": "pc-local" } ],
  "testPresets": [ { "name": "pc-local", "configurePreset": "pc-local", "inherits": "base" } ]
}
```
이후 `pc` 대신 `pc-local`을 쓴다.

## 판정

`UT_SUMMARY`에 `failed=0`이 있고 통과한 테스트가 1개 이상이어야 통과다. 비정상 종료, 제한 시간(기본 60초, `TIMEOUT`으로 변경) 초과, 중간에 끝난 경우는 실패다. 파일이나 포트를 함께 쓰는 테스트에는 `SERIAL`을 붙인다.

CTest는 `UT_SUMMARY`로 판정할 때 종료 코드를 보지 않는다. 그래서 `main`은 반드시 `return ut_finish();`로 끝내고, 그 뒤에 다른 검사를 두지 않는다.

QEMU가 없으면 `Not Run (Disabled)`로 나온다. 종료 코드와 관계없이 통과가 아니라 **"빌드만 확인"**이다.

## GCC의 오류 검사

`pc` 프리셋은 컴파일러가 지원하는 검사를 골라 켜고, 구성할 때 `unit tests: runtime checks:` 줄에 표시한다. 보고에 이 내용을 적는다.

| 오류 | Linux GCC/Clang, MSVC (AddressSanitizer) | Windows MinGW GCC |
|---|---|---|
| 크기를 아는 배열의 범위 초과 | 잡음 | 잡음 |
| 스택 배열 넘쳐 쓰기 | 잡음 | 대부분 잡음 |
| 정수 오버플로, 잘못된 시프트 | GCC/Clang만 잡음 | 잡음 |
| 포인터로 받은 배열의 범위 초과 | 대부분 잡음 | **못 잡음** |
| `malloc` 메모리 범위 초과, 해제 후 사용 | 잡음 | **못 잡음** |

- MinGW에서 검사에 걸리면 설명 없이 `Exception: Illegal`로 끝난다. 위치는 `gdb`가 있으면 `gdb -batch -ex run -ex bt <실행 파일>`로 찾는다.
- MinGW에서 못 잡는 오류는 `ut_guard.h`로 잡는다([pc-porting.md](pc-porting.md)). 앞뒤에 표시값을 두고 `UT_EQ_MEM`으로 보는 방법은 넘쳐 **쓰기**만 찾고 읽기는 찾지 못한다.
- 제품이 정수 오버플로를 일부러 쓰고 `-fwrapv`로 빌드하면 `OPTIONS -fwrapv`를 준다.

## 커버리지

```
cmake --preset pc-coverage && cmake --build --preset pc-coverage && ctest --preset pc-coverage
```
그다음 `build/pc-coverage/`에서 제품 소스의 `.gcda` 파일을 찾아 `gcov -b <파일>.c.gcda`를 실행한다. 같은 소스를 여러 테스트가 쓰면 테스트마다 따로 나온다.

## VS Code

CMake Tools 확장에서 `tests/unit` 폴더를 열면 프리셋을 고르고 테스트 탐색기에서 하나씩 실행하거나 디버그할 수 있다. 제품 폴더를 연 채로 쓰려면 작업 영역 설정의 `cmake.sourceDirectory`에 `${workspaceFolder}/tests/unit`을 넣는다. 제품도 CMake를 쓰면 이 설정이 제품 구성에 영향을 주므로 **바꾸기 전에 사용자에게 묻는다.**
