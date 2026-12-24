# 여러 테스트를 동시에 실행하기

테스트 파일마다 실행 파일을 따로 만들고, 각각 별도 프로세스와 별도 작업 폴더에서 실행한다. 한 실행 파일 안의 테스트를 스레드로 나누지 않는다. `ut.h`와 `ut_abi_call`은 전역 변수를 쓴다.

CMake가 있으면 [cmake.md](cmake.md)의 구성으로 `ctest --preset pc`를 쓴다. 이미 있는 CTest 구성은 `ctest -j <개수> --timeout <초> --output-on-failure`로 실행한다. 아래 실행기는 CMake가 없을 때 쓴다.

## 실행

`scripts/run_tests.ps1`(Windows)이나 `scripts/run_tests.sh`(Linux/macOS, Windows의 Git Bash)를 테스트 폴더로 복사하고, 같은 곳에 `ut-tests.list`를 만든다.

```
powershell -NoProfile -ExecutionPolicy Bypass -File run_tests.ps1 -List ut-tests.list
sh run_tests.sh ut-tests.list
```

| Windows | Linux/macOS | 뜻 | 기본값 |
|---|---|---|---|
| `-Jobs N` | `-j N` | 동시에 빌드·실행할 개수 | CPU 코어 수 |
| `-Timeout 초` | `-t 초` | 테스트마다 적용할 실행 제한 시간 | 60 |
| `-Out 폴더` | `-o 폴더` | 결과 폴더 | 목록 옆의 `ut-out` |

## 목록 파일

```
# 주석
[filter]
build = gcc -std=c99 -Wall -Wextra -I"{root}" "{root}/test_filter.c" "{root}/../../src/filter.c" -o ut
run = "{out}/ut"

[filter_rv32]
timeout = 120
build = riscv64-unknown-elf-gcc ... -o ut.elf
run = qemu-system-riscv32 ... -kernel ut.elf
```

- `{root}`는 목록 파일이 있는 폴더, `{out}`은 그 테스트만의 작업 폴더다. 명령은 `{out}`에서 실행되므로 소스는 `{root}`로 가리킨다. 공백이 있는 경로를 위해 큰따옴표로 감싼다.
- `build`와 `run`은 여러 줄을 쓸 수 있고 순서대로 실행하다 처음 실패한 곳에서 멈춘다. Windows에서는 `cmd`, 그 밖에는 `sh`가 해석한다.
- 최적화마다 항목을 나눈다(`[filter]`, `[filter_O2]`).
- MSVC는 `build`와 `run`의 첫 줄에 각각 `vcvars64.bat`을 둔다. 설정은 같은 단계의 다음 줄까지만 이어지고, AddressSanitizer의 DLL은 실행할 때도 필요하다.
  ```
  [filter]
  build = "C:\...\VC\Auxiliary\Build\vcvars64.bat" >nul
  build = cl /nologo /W4 /utf-8 /Zi /EHsc /fsanitize=address /I"{root}/ut" "{root}/test_filter.c" "{root}/../../src/filter.c" /Fe:ut.exe
  run = "C:\...\VC\Auxiliary\Build\vcvars64.bat" >nul
  run = "{out}/ut"
  ```
- 커버리지는 GCC에서 제품 소스를 `--coverage -O0`으로 컴파일하고 `{out}`에서 `gcov -b`를 실행한다([targets.md](targets.md)). MSVC만 있으면 측정하지 못한 것으로 보고한다.
- `mode`
  - `parallel`(기본): 다른 테스트와 동시에 실행한다. PC용 테스트와 QEMU에 쓴다.
  - `serial`: 다른 테스트가 모두 끝난 뒤 하나씩 실행한다. 빌드는 다른 테스트와 동시에 한다. 같은 파일, 포트, 보드를 함께 쓰거나 시간을 재는 테스트에 쓴다.
- `timeout`: 이 테스트만의 실행 제한 시간(초). 빌드 제한 시간은 600초로 고정이다.
- `summary = no`: `ut.h`를 쓰지 않는 테스트. 종료 코드만으로 판정한다.

## 판정

| 상태 | 조건 |
|---|---|
| `PASS` | 종료 코드 0, `UT_SUMMARY`에 `failed=0`, 통과한 테스트가 1개 이상 |
| `FAIL` | 위 조건을 만족하지 않음(비정상 종료, `UT_SUMMARY` 없음 포함) |
| `TIMEOUT` | 제한 시간을 넘어 강제 종료함 |
| `BUILD-FAIL` | 빌드 실패 |
| `BUILD-ONLY` | `run`이 없어 실행하지 않음. "빌드만 확인"으로 보고한다. |

하나가 실패하거나 멈춰도 나머지는 끝까지 실행한다. 모두 `PASS`일 때만 종료 코드가 0이다. `BUILD-ONLY`만 있어도 1이므로 `RUN_SUMMARY`의 `build-fail`로 구분한다. 출력은 테스트별로 `ut-out/<이름>/build.log`, `run.log`에 저장되고, 통과하지 못한 것은 마지막 20줄을 화면에 보여 준다. `PASS`라도 `skipped`가 0이 아니면 보고한다.

## 주의

- 결과 폴더는 실행할 때마다 비운다. 이 실행기가 만든 폴더(`.ut-out` 표시 파일이 있음)가 아니고 비어 있지도 않으면 거부한다. `ut-out/`은 저장소에 넣지 않는다.
- 동시에 실행할 때만 실패하면 테스트끼리 파일이나 포트를 공유하는지 본다. `serial`로 바꾸는 것은 원인을 확인한 다음이다.
- 스크립트 실행이 막혀 있으면 우회하지 말고 하나씩 실행한다.
