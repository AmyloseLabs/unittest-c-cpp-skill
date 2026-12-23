#!/bin/sh
# Lists C/C++/ASM compilers, QEMU and build tools, with a small trial
# compile. Read-only apart from the report and a temporary folder. No network,
# no root.  SPDX: MIT-0
#   sh detect.sh [--no-save] [extra-dir ...]     (or UT_EXTRA_DIRS=dir1:dir2)
# Report: $HOME/.unittest-c-cpp-skill/toolchains.tsv
save=1; [ "$1" = "--no-save" ] && { save=0; shift; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ut-detect.XXXXXX") || exit 2
trap 'rm -rf "$tmp"' EXIT
printf 'int f(int a){return a+1;}\nint main(void){return f(-1);}\n' > "$tmp/t.c"
tab=$(printf '\t')
row() { printf '%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" >> "$tmp/rows"; }
: > "$tmp/rows"; : > "$tmp/dirs"
add() { [ -d "$1" ] && ! grep -Fxq -- "$1" "$tmp/dirs" && printf '%s\n' "$1" >> "$tmp/dirs"; }

oldifs=$IFS; IFS=:
for d in $PATH $UT_EXTRA_DIRS; do add "$d"; done
IFS=$oldifs
for d in "$@"; do add "$d"; add "$d/bin"; done
for d in "$HOME"/.unittest-c-cpp-skill/tools/* "$HOME"/.unittest-c-cpp-skill/tools/*/bin /usr/local/bin /opt/homebrew/bin /opt/*/bin /opt/*/*/bin /usr/local/*/bin \
    /Applications/ARM/bin /Applications/ArmGNUToolchain/*/*/bin /opt/homebrew/opt/llvm/bin \
    /opt/iarsystems/*/*/bin "$HOME"/ti/*/bin "$HOME"/ti/*/tools/compiler/*/bin \
    "$HOME"/.local/xPacks/*/*/*/.content/bin "$HOME"/Library/xPacks/*/*/*/.content/bin \
    "$HOME"/.platformio/packages/toolchain-*/bin "$HOME"/.espressif/tools/*/*/*/bin; do add "$d"; done

compiler() {
    m=$("$1" -dumpmachine 2>/dev/null </dev/null | tr -d '\r' | head -n 1)
    v=$("$1" --version 2>/dev/null </dev/null | tr -d '\r' | tr "$tab" ' ' | head -n 1)
    opt=
    case $m in
        riscv*-elf*|riscv32*) opt="-march=rv32imac -mabi=ilp32"; m="$m (rv32 tried)";;
        arm-none*) opt="-mcpu=cortex-m3 -mthumb";;
    esac
    s=compile-FAILED
    if (cd "$tmp" && "$1" $opt -c t.c -o t.o) >/dev/null 2>&1; then
        s=compile-ok
        rm -f "$tmp"/a.out "$tmp"/a.exe
        # only a native compiler produces something this machine can run
        case $m in *-none-*|*-elf*) ;; *)
            if (cd "$tmp" && "$1" t.c -o a.out && ./a.out) >/dev/null 2>&1; then
                s=run-ok
                (cd "$tmp" && "$1" -fsanitize=address t.c -o b.out && ./b.out) >/dev/null 2>&1 && s=run-ok,asan
            fi;;
        esac
    fi
    row compiler "$s" "$m" "$v" "$1"
}
while IFS= read -r d; do
    for f in "$d"/*cc "$d"/*clang "$d"/*cc.exe "$d"/*clang.exe "$d"/icc* "$d"/cl* "$d"/arm* "$d"/tiarmclang "$d"/iasm* "$d"/*asm \
             "$d"/qemu-* \
             "$d"/cmake "$d"/ctest "$d"/ninja "$d"/make "$d"/meson "$d"/gcov "$d"/gcovr "$d"/lcov "$d"/llvm-cov; do
        [ -f "$f" ] && [ -x "$f" ] || continue
        n=${f##*/}; n=${n%.exe}
        case $n in
            cc|gcc|clang|*-gcc|*-clang) compiler "$f" </dev/null;;
            iccarm|iccriscv|iccavr|icc430|armclang|armcc|cl2000|cl6x|cl430|armcl|tiarmclang) row compiler found-not-tried "$n" "" "$f";;
            nasm|yasm|iasmarm|iasmriscv|armasm) row assembler found-not-tried "$n" "" "$f";;
            qemu-system-arm|qemu-system-aarch64|qemu-system-riscv32|qemu-system-riscv64|qemu-arm|qemu-riscv32|qemu-riscv64) row emulator found-not-tried "$n" "" "$f";;
            cmake|ctest|ninja|make|meson|gcov|gcovr|lcov|llvm-cov) row tool found-not-tried "$n" "" "$f";;
        esac
    done
done < "$tmp/dirs"

{ echo "# host=$(uname -n) os=$(uname -s) date=$(date +%Y-%m-%dT%H:%M:%S)"
  printf '# kind\tstatus\ttarget\tversion\tpath\n'; sort -u "$tmp/rows"; } > "$tmp/report"
cat "$tmp/report"
if [ $save = 1 ]; then
    mkdir -p "$HOME/.unittest-c-cpp-skill" && cp "$tmp/report" "$HOME/.unittest-c-cpp-skill/toolchains.tsv" &&
        echo "# saved: $HOME/.unittest-c-cpp-skill/toolchains.tsv"
fi
grep '^compiler' "$tmp/rows" | grep -v 'compile-FAILED' >/dev/null || { echo '# NO USABLE COMPILER FOUND'; exit 1; }
