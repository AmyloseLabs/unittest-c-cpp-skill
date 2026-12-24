# 문제 해결

| 증상 | 원인과 조치 |
|---|---|
| `MISSING pc` | 특이한 위치에 설치했는지 묻고 `-ExtraDirs`로 넘긴다. 정말 없으면 install-tools.md에 따라 설치를 제안한다. 거절하면 environment.md의 "실행할 수 없을 때"를 따른다. |
| `BUILD-ONLY pc` | 빌드는 되지만 새 실행 파일이 실행되지 않는다. 보안 정책일 수 있으므로 우회하지 않는다. 임시 폴더만 막힌 경우도 있으니 프로젝트의 빌드 폴더에서 한 번 확인한다. |
| `trial compile failed` | 보통 라이선스나 필수 옵션 문제다. 뒤에 적힌 오류를 보고 프로젝트의 빌드 명령으로 다시 시험한다. |
| `No such file: FreeRTOS.h`, `termios.h` 등 | PC에 없는 헤더다. pc-porting.md의 "없는 헤더"를 따른다. |
| 목록에 `found-not-tried` | 이름만 찾았고 시험 빌드는 하지 않았다. IAR, Keil, TI, 제조사 컴파일러는 라이선스와 옵션이 필요하므로 프로젝트 빌드 명령을 따른다. |
| GCC 확장을 모르는 컴파일러 | `ut.h`는 표준 C99로 작성했다. `ut_abi.S`와 `board.c`는 GNU 문법이므로 그 컴파일러용으로 옮기거나 레지스터 검사를 "미실행"으로 둔다. |
| `gcc`가 아무 메시지 없이 실패 (Windows) | 컴파일러 폴더의 DLL을 못 찾았다. 그 `bin` 폴더를 `PATH` 맨 앞에 둔다. |
| `cannot find -lasan` | MinGW GCC에는 AddressSanitizer가 없다. cmake.md의 "GCC의 오류 검사"에 있는 옵션을 쓴다. |
| `Exception: Illegal`, 종료 코드 `0xC000001D` 또는 132 | 오류 검사가 정의되지 않은 동작을 잡은 것이다. `gdb`가 있으면 `gdb -batch -ex run -ex bt <실행 파일>`로 위치를 찾는다. |
| CMake가 Visual Studio 생성기를 고름 | 프리셋을 쓰거나 `-G Ninja`, `-G "MinGW Makefiles"`를 지정한다. 생성기를 바꾸면 새 빌드 폴더를 쓴다. |
| `ELFCLASS64 incompatible with ELFCLASS32` | 그 `-march/-mabi`용 라이브러리가 없다. targets.md의 "라이브러리 조합"을 본다. |
| `extension 'zicsr' required` | `-march`에 `_zicsr`을 붙인다. |
| `LOAD segment with RWX permissions` 경고 | 테스트용 링커 스크립트 때문이며 무시해도 된다. |
| `undefined reference to _exit, _write, _sbrk` | 시험 대상이 `printf`나 `malloc`을 쓴다. 가짜 함수로 바꾸거나 `--specs=nosys.specs`를 더한다. |
| `not enough RAM for the test image` | `UT_RAM_SIZE`를 늘리거나 테스트를 나눈다. |
| 출력 없이 제한 시간 초과 | 시작 코드, 링커 주소, QEMU `-M`이 맞는지 본다. 하드웨어 준비 비트를 기다리는 반복문도 흔한 원인이다. |
| `UT_TRAP mcause=0x2` | 지원하지 않는 명령이다. `mepc`를 `addr2line -e ut.elf <주소>`로 찾는다. |
| `UT_TRAP mcause=0x5`, `0x7` | 잘못된 주소를 읽거나 썼다. 하드웨어 레지스터 접근이 가짜로 바뀌었는지 본다. |
| QEMU가 `could not load kernel` | Windows의 QEMU는 한글 등이 든 경로를 열지 못한다. 실행 파일이 있는 폴더로 옮겨 파일 이름만 넘긴다. CMake 구성은 이미 그렇게 한다. |
| `-O2`에서만 멈추거나 정상으로 보이는 C++ 코드가 비정상 종료 | 빌드 옵션 때문일 수 있다. 보고서의 "제품 결함으로 단정하기 전에 확인할 것"과 pc-porting.md의 "검사가 엉뚱한 곳에서 멈출 때"를 따른다. |
| Git Bash의 종료 코드 127 | 스택 손상, abort, 예외, DLL 문제가 모두 127로 나온다. `RUN` 줄이 있으면 앞의 셋, 없으면 DLL이다. `verify`는 구분해서 적는다. |
| `UT_SUMMARY`가 없음 | 중간에 비정상 종료했다. 마지막 `RUN` 줄의 테스트가 원인이다. |
| Windows 오류 창이 뜬다("메모리를 참조했습니다", "DLL이 없어...") | 누를 때까지 테스트가 멈춘다. `ut.h`를 쓰는 테스트와 이 스킬의 스크립트는 창을 끈다. 실행 파일을 직접 실행했거나 `ut.h`를 쓰지 않는 프로그램이면 `verify`나 `run_tests`로 실행한다. Windows 전체 설정은 바꾸지 않는다. |
| AI 서비스가 요청을 거절하거나 작업이 중단됨 | 우회하려고 내용을 숨기거나 바꿔 말하지 않는다. `findings-<x>.md`와 `UT-REPORT-<x>.md`에 남은 결과로 이어서 진행하거나, 다른 모델에 맡기거나, 서비스 제공자에게 접근 권한을 요청한다. |
| 처리되지 않은 예외 | `exception left the test`로 나온다. 그 테스트만 실패하고 나머지는 계속된다. |
| 최적화 옵션에 따라 결과가 다름 | 정의되지 않은 동작이나 `volatile` 누락일 가능성이 크다. `-O0`, `-O2` 결과를 모두 보고한다. |
| PowerShell에 `timeout` 명령이 다름 | `$p = Start-Process <실행 파일> -ArgumentList '<인자>' -NoNewWindow -PassThru; $null = $p.Handle; if (-not $p.WaitForExit(20000)) { $p.Kill() }; $p.ExitCode`를 쓴다. |
| PowerShell에서 `-Wl,...`이나 `-specs=...`가 쪼개짐 | 인자를 작은따옴표로 감싼다. |
| 회사 PC에 Visual Studio Community가 있음 | Community 약관(2022)은 조직과 계열사를 합쳐 PC나 사용자가 250을 넘거나 연 매출이 100만 달러를 넘으면 "enterprise"로 보고, 오픈소스나 교육 등 일부 예외 외에는 애플리케이션 개발과 테스트에 쓰지 못하게 한다. 사용자에게 알리고 Professional/Enterprise 라이선스나 GCC를 쓴다. 라이선스 판단은 회사가 한다. |
