# QEMU 설치 (Windows, 사용자 승인 후)

## 언제 제안하나

**모두** 해당할 때만 한 번 제안한다.
- RV32나 Cortex-M의 ASM, 인라인 ASM, intrinsic을 실행해야 한다. C/C++ 로직만 시험하면 PC에서 실행하므로 제안하지 않는다.
- 다시 탐지해도 `toolchains.tsv`에 필요한 `qemu-system-riscv32` 또는 `qemu-system-arm`이 없다.

거절하면 같은 대화에서 다시 묻지 않고 "빌드만 확인"으로 진행한다. 이미 QEMU가 있으면 버전이 낮아도 임의로 올리지 않는다.

## 승인 받기

다음을 보여 주고 승인을 받은 뒤에만 설치한다.
- 설치할 것: QEMU (winget 패키지 `SoftwareFreedomConservancy.QEMU`), 내려받기 약 200MB, 설치 후 약 1GB
- 관리자 승인 창이 나올 수 있다는 것
- 라이선스: GPL 버전 2(일부 구성 요소는 별도 라이선스). 아래 "라이선스"의 내용
- 회사 PC면 회사의 소프트웨어 설치 규정을 따라야 한다는 것

## 방법 A: winget (기본)

```
winget install --id SoftwareFreedomConservancy.QEMU --exact --source winget --accept-source-agreements --accept-package-agreements
```

관리자 승인 창은 사용자가 직접 누른다. 보통 `C:\Program Files\qemu`에 설치되며 `PATH`에 없어도 탐지된다.

## 방법 B: 관리자 권한 없이 폴더에 풀기

회사 규정이 허용하고 7-Zip이 있을 때 쓴다. 방법 A가 정책으로 막혔을 때 그것을 피하려고 쓰지 않는다.

```
winget download --id SoftwareFreedomConservancy.QEMU --exact --source winget --accept-source-agreements --accept-package-agreements -d <임시 폴더>
& 'C:\Program Files\7-Zip\7z.exe' x <임시 폴더>\<받은 파일>.exe "-o$env:USERPROFILE\.unittest-c-cpp-skill\tools\qemu"
```

`winget`이 파일의 해시를 확인한다. 회사 안에서 제공하는 설치 파일이 있으면 그것을 쓴다. `.unittest-c-cpp-skill\tools\` 아래 폴더는 탐지 스크립트가 자동으로 찾는다.

인터넷이나 `winget`이 막혀 있으면 우회하지 말고, 회사의 반입 절차로 QEMU for Windows 설치 파일을 받아 달라고 안내한다.

## 설치한 뒤

1. `scripts/detect.ps1`을 다시 실행해 `emulator` 줄에 나오는지 본다.
2. targets.md의 명령으로 `examples/`를 실행한다. 정상 빌드는 통과하고 `-DBREAK_RESULT` 빌드는 실패해야 한다.
3. 설치한 버전, 위치, 확인 결과를 보고한다. 실패하면 오류를 그대로 알리고 "빌드만 확인"으로 진행한다.

## 라이선스

아래는 원문 요약이며 법률 자문이 아니다. 회사에 오픈소스 검토 절차가 있으면 그것을 따른다.

- QEMU는 GPL 버전 2로 배포된다. GPL 버전 2 0조는 프로그램을 **실행하는 행위를 제한하지 않으며**, 출력물은 그 내용이 프로그램의 저작물에 해당할 때만 적용된다고 적고 있다. 따라서 QEMU에서 테스트를 실행한 것만으로 회사 코드를 공개할 의무가 생기지는 않는다.
- QEMU를 **제품에 포함하거나 회사 밖으로 배포하면** GPL의 의무(소스 제공 등)가 생긴다. 저장소나 납품물에 QEMU 파일을 넣지 않는다.
- 이 스킬에는 QEMU가 들어 있지 않다.
