# PC용 GCC, CMake, Ninja 설치 (Windows, 사용자 승인 후)

탐지 결과에서 `pc`가 `MISSING`일 때 한 번 제안한다. `build`가 `DIRECT`인 것은 제안할 이유가 아니다. CMake 없이도 실행할 수 있다. 회사에서 정한 컴파일러나 설치 방법이 있으면 그것이 우선이므로 먼저 묻는다. 거절하면 environment.md의 "실행할 수 없을 때"를 따른다.

**RISC-V나 ARM용 GCC로는 PC에서 테스트를 실행할 수 없다.** 그래서 PC용 GCC가 따로 필요하다. 기존 교차 컴파일러는 지우거나 바꾸지 않는다.

## 무엇을 설치하나

| 없는 것 | winget 패키지 | 라이선스 |
|---|---|---|
| **PC용 GCC** (CMake, Ninja도 들어 있음) | `BrechtSanders.WinLibs.POSIX.UCRT` | 구성 요소마다 다름. GCC는 GPL 버전 3 |
| CMake만 | `Kitware.CMake` | BSD-3-Clause |
| Ninja만 | `Ninja-build.Ninja` | Apache-2.0 |

- PC용 GCC가 없으면 WinLibs 하나로 끝난다. 내려받기 약 270MB, 설치 후 약 950MB다.
- 모두 압축을 푸는 형식이라 보통 관리자 권한이 필요 없다.
- `mingw32-make`가 있으면 Ninja가 없어도 된다. 이때는 설치를 제안하지 않는다.
- MSYS2를 이미 쓰면 `pacman -S --needed mingw-w64-ucrt-x86_64-gcc mingw-w64-ucrt-x86_64-cmake mingw-w64-ucrt-x86_64-ninja`를 제안한다. 전체 업데이트(`-Syu`)는 기존 도구의 버전을 바꾸므로 따로 승인을 받는다.

## 승인 받기

설치할 패키지, 용량, 라이선스를 보여 주고, 회사 PC면 회사의 소프트웨어 설치 규정을 따라야 한다고 알린 뒤 승인을 받는다.

## 설치

```
winget install --id <패키지> --exact --source winget --accept-source-agreements --accept-package-agreements
```

`winget`이 막혀 있거나 인터넷이 안 되면 우회하지 않는다. 회사의 반입 절차로 WinLibs 압축 파일(UCRT, POSIX threads)을 받아 달라고 안내하고, 받은 파일을 `%USERPROFILE%\.unittest-c-cpp-skill\tools\winlibs\`에 푼다. 이 폴더는 탐지 스크립트가 자동으로 찾는다.

## 설치한 뒤

1. 탐지 스크립트를 다시 실행한다. `pc`가 `READY`여야 한다.
2. `SETUP`이면 cmake.md의 "도구 상태에 맞추기"대로 처리한다. 새로 바뀐 `PATH`는 VS Code를 다시 시작해야 보인다.
3. INSTALL.md의 "확인"을 실행하고 결과를 보고한다.

## 라이선스

아래는 요약이며 법률 자문이 아니다. 회사에 오픈소스 검토 절차가 있으면 그것을 따른다.

- GCC는 GPL 버전 3이다. GPL은 프로그램을 실행하는 것을 제한하지 않으며, GCC의 런타임 라이브러리에는 GPL이 아닌 프로그램에도 연결할 수 있게 하는 예외(GCC Runtime Library Exception)가 있다.
- 여기서 만드는 실행 파일은 사내 시험용이다. 테스트 실행 파일이나 도구 자체를 회사 밖으로 배포하지 않는다.
