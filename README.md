# unittest-c-cpp-skill

C, C++, 어셈블리(x86-64, ARM Cortex-M, RISC-V RV32) 유닛테스트를 작성하고 실행하는 AI 에이전트용 스킬입니다. Claude Code와 GitHub Copilot처럼 `SKILL.md` 형식을 지원하는 도구에서 씁니다.

- 필요한 도구와 버전을 자동으로 확인하고, 부족하면 승인을 받아 설치합니다.
- 외부 테스트 프레임워크, Python, 인터넷, 관리자 권한이 필요 없습니다.
- ASM 함수의 결과를 C 구현과 비교하고, 보존해야 할 레지스터를 망가뜨리는지 검사합니다.
- **CMake + GCC를 기본으로 지원합니다.** MSVC도 쓸 수 있습니다.
- 테스트용 CMake 프로젝트를 AI가 만들고 CTest로 실행합니다. 제품의 CMake 설정은 바꾸지 않습니다.
- 여러 테스트를 동시에 빌드하고 실행합니다.
- C/C++ 코드는 PC에서 바로 실행합니다. QEMU는 RV32와 Cortex-M 어셈블리를 실행할 때만 필요합니다.

**설치**: 이 저장소를 내려받은 뒤 AI에게 `INSTALL.md를 읽고 이 스킬을 설치해줘`라고 요청합니다.

**사용**: `src/filter.c의 sat_add 함수 유닛테스트해줘` — 자세한 내용은 [USAGE.md](USAGE.md)에 있습니다.

## 확인된 환경

Windows 11에서 GCC 16.2(x64), MSVC 2022, ARM GCC 16.2, RISC-V GCC 16.1, CMake 3.30, QEMU 10.2로 예제를 확인했습니다. Linux와 macOS용 스크립트와 x86-64 System V 코드는 해당 OS에서 실행해 보지 않았습니다.

## 라이선스

MIT-0. 저작자 표시 없이 자유롭게 쓸 수 있습니다.
