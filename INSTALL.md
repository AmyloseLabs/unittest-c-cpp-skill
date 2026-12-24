# 설치 안내 (설치를 맡은 AI용)

사용자가 이 스킬의 설치를 요청하면 아래를 직접 수행한다. 사용자에게 경로나 명령을 묻지 말고, 정말 정할 수 없는 것만 묻는다.

## 1. 설치 위치 정하기

자신이 어떤 도구인지에 따라 **개인용 스킬 폴더**를 고른다. 아래는 알려진 위치이며, 자신의 도구 문서나 설정이 다르게 안내하면 그것을 따른다.

| 도구 | 개인용 | 저장소 공유용 |
|---|---|---|
| Claude Code | `~/.claude/skills/` | `.claude/skills/` |
| GitHub Copilot (VS Code, CLI) | `~/.copilot/skills/` | `.github/skills/` |
| OpenAI Codex | `~/.agents/skills/` | `.agents/skills/` |

- 저장소 공유용은 사용자가 요청할 때만 쓴다.
- 사용자가 여러 도구에 설치해 달라고 하면 각각의 폴더에 복사한다.
- VS Code의 Copilot은 1.108 이상이어야 한다. `code --version`으로 확인하고, 낮으면 알린다.

## 2. 복사

- 이 폴더 전체를 `<설치 위치>/unittest-c-cpp-skill/`로 복사한다. `.git`은 빼도 된다. **폴더 이름을 바꾸지 않는다.** `SKILL.md`의 `name`과 다르면 인식되지 않을 수 있다.
- 같은 이름의 폴더가 이미 있으면 내용을 비교해 사용자에게 알리고, 덮어써도 되는지 묻는다.

## 3. 컴파일러 탐지

- Windows: `powershell -NoProfile -ExecutionPolicy Bypass -File <설치된 폴더>\scripts\detect.ps1`
- Linux/macOS: `sh <설치된 폴더>/scripts/detect.sh`

결과는 `~/.unittest-c-cpp-skill/toolchains.tsv`에 저장된다. 끝에 나오는 `# verdicts` 줄이 이 PC에서 가능한 방법이다. 뜻은 `references/environment.md`에 있다. **사용자에게 도구나 버전을 직접 확인하라고 시키지 않는다.**

- `pc`가 `MISSING`이면 `references/install-tools.md`에 따라 설치를 제안한다. `BUILD-ONLY`면 새 실행 파일이 막힌 것이므로 우회하지 말고 알린다.
- `DIRECT build`는 문제가 아니다. CMake 없이 진행한다.
- `SETUP`이면 테스트 프로젝트를 만들 때 AI가 처리할 수 있으므로 설치를 멈추지 않는다. 무엇이 필요한지만 보고한다.

 사내 컴파일러가 목록에 없으면 설치 폴더를 사용자에게 물어 `-ExtraDirs`(Windows) 또는 인자(Linux/macOS)로 넘긴다. 회사 정책이 스크립트 실행을 막으면 우회하지 말고, 알려진 컴파일러를 직접 실행해 확인한다.

승인 없이 새 도구를 설치하지 않는다. QEMU는 C/C++만 시험하면 필요 없다. 사용자가 RV32나 Cortex-M 어셈블리를 시험한다고 했는데 QEMU가 없으면 `references/install-qemu.md`에 따라 설치를 제안한다.

회사 PC에서 Visual Studio **Community**가 탐지되면 `references/troubleshooting.md`의 라이선스 항목을 알린다.

## 4. 확인

판정에 나온 PC 컴파일러와 빌드 방법으로 `examples/`를 실행한다. `build`가 `READY`나 `SETUP`이면 `references/cmake.md`의 순서대로 임시 폴더에 테스트 프로젝트를 만들고, `DIRECT`면 `references/targets.md`의 명령으로 직접 빌드한다.

- `test_sat_add.c`: 통과해야 한다. 어셈블리를 지원하지 않는 환경이면 `-DNO_ASM`을 붙이고 `sat_add.c`만 링크한다.
- 같은 테스트를 `BREAK_RESULT`를 정의해 빌드하면 **실패해야** 한다. (`-DNO_ASM`일 때는 해당 없음)
- RV32나 Cortex-M 컴파일러와 QEMU가 모두 있으면 그쪽도 확인한다.

## 5. 보고

설치한 위치, 용도별 준비 상태(`READY` 등)와 부족한 도구, 확인 결과(통과/실패/미실행)를 알린다. 스킬이 바로 보이지 않으면 새 대화를 열거나 도구를 다시 시작하도록 안내하고, 자세한 사용법은 `USAGE.md`에 있다고 알린다.
