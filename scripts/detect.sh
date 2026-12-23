#!/bin/sh
# Lists C/C++/ASM compilers, QEMU and build tools, with a small trial
# compile. Read-only apart from the report and a temporary folder. No network,
# no root.  SPDX: MIT-0
#   sh detect.sh [--no-save] [extra-dir ...]     (or UT_EXTRA_DIRS=dir1:dir2)
# Report: $HOME/.unittest-c-cpp-skill/toolchains.tsv
#   (kind, status, target, version, path, in-PATH), then one verdict line for each target:
#   READY / SETUP (usable after the listed change) / BUILD-ONLY / MISSING
# Exit code: 0 PC tests can run (READY or SETUP), 1 they cannot.
save=1; [ "$1" = "--no-save" ] && { save=0; shift; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ut-detect.XXXXXX") || exit 2
trap 'rm -rf "$tmp"' EXIT
printf 'int f(int a){return a+1;}\nint main(void){return f(-1);}\n' > "$tmp/t.c"
tab=$(printf '\t')
row() { printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$inpath" >> "$tmp/rows"; }
# program with a --version option
versioned() {
    if v=$("$3" --version 2>/dev/null </dev/null); then s=starts; else s=FAILED; fi
    row "$1" $s "$2" "$(printf '%s\n' "$v" | tr -d '\r' | tr "$tab" ' ' | head -n 1)" "$3"
}
: > "$tmp/rows"; : > "$tmp/dirs"
add() { [ -d "$1" ] && ! grep -Fxq -- "$1" "$tmp/dirs" && printf '%s\n' "$1" >> "$tmp/dirs"; }

oldifs=$IFS; IFS=:
for d in $PATH; do add "$d"; done
frompath=$(wc -l < "$tmp/dirs"); no=0
for d in $UT_EXTRA_DIRS; do add "$d"; done
IFS=$oldifs
for d in "$@"; do add "$d"; add "$d/bin"; done
for d in "$HOME"/.unittest-c-cpp-skill/tools/* "$HOME"/.unittest-c-cpp-skill/tools/*/bin "$HOME"/.unittest-c-cpp-skill/tools/*/*/bin /usr/local/bin /opt/homebrew/bin /opt/*/bin /opt/*/*/bin /usr/local/*/bin \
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
    no=$((no + 1)); if [ $no -le "$frompath" ]; then inpath=yes; else inpath=no; fi
    for f in "$d"/*cc "$d"/*clang "$d"/*cc.exe "$d"/*clang.exe "$d"/icc* "$d"/cl* "$d"/arm* "$d"/tiarmclang "$d"/iasm* "$d"/*asm \
             "$d"/qemu-* \
             "$d"/cmake "$d"/ctest "$d"/ninja "$d"/make "$d"/mingw32-make "$d"/meson "$d"/gcov "$d"/gcovr "$d"/lcov "$d"/llvm-cov; do
        [ -f "$f" ] && [ -x "$f" ] || continue
        n=${f##*/}; n=${n%.exe}
        case $n in
            cc|gcc|clang|*-gcc|*-clang) compiler "$f" </dev/null;;
            iccarm|iccriscv|iccavr|icc430|armclang|armcc|cl2000|cl6x|cl430|armcl|tiarmclang) row compiler found-not-tried "$n" "" "$f";;
            nasm|yasm|iasmarm|iasmriscv|armasm) row assembler found-not-tried "$n" "" "$f";;
            qemu-system-arm|qemu-system-aarch64|qemu-system-riscv32|qemu-system-riscv64|qemu-arm|qemu-riscv32|qemu-riscv64) versioned emulator "$n" "$f";;
            cmake|ctest|ninja|make|mingw32-make|meson|gcov|gcovr|lcov|llvm-cov) versioned tool "$n" "$f";;
        esac
    done
done < "$tmp/dirs"

# --- verdicts. Rows are in search order, so the first match is the one PATH would give.
case $(uname -s) in MINGW*|MSYS*|CYGWIN*) mk=mingw32-make; gen="MinGW Makefiles";; *) mk=make; gen="Unix Makefiles";; esac
LC_ALL=C awk -F '\t' -v mk="$mk" -v gen="$gen" '
function ver(s) {
    if (match(s, /\) +[0-9]+(\.[0-9]+)+/)) { s = substr(s, RSTART + 1, RLENGTH - 1); sub(/^ +/, "", s); return s }
    if (match(s, /[0-9]+(\.[0-9]+)+/)) return substr(s, RSTART, RLENGTH)
    return "?"
}
function dir(p) { sub(/\/[^\/]*$/, "", p); return p }
function join(a, b, sep) { return a == "" ? b : b == "" ? a : a sep b }
# keep the first hit, but prefer one that is in PATH
function keep(k) { if (!(k in P) || (I[k] == "no" && $6 == "yes")) { P[k] = $5; V[k] = ver($4); I[k] = $6; S[k] = $2 } }
function put(name, has, miss, todo, run) {
    st = miss != "" ? "MISSING" : !run ? "BUILD-ONLY" : todo != "" ? "SETUP" : "READY"
    printf "%s\t%s\t%s%s%s\n", st, name, has, miss != "" ? " | missing: " miss : "", todo != "" ? " | to do: " todo : ""
}
function cross(name, k, q, label,   h, m, t) {
    h = m = ""; t = fix
    if (k in P) { h = "gcc " V[k]; if (I[k] == "no") t = join(t, "configure with -DUT_GCC_DIR=\"" dir(P[k]) "\"", "; ") } else m = label
    if (q in P) { h = join(h, "qemu " V[q], ", "); if (I[q] == "no" && P[q] !~ /\/\.unittest-c-cpp-skill\/tools\//) t = join(t, "configure with -DUT_QEMU=\"" P[q] "\"", "; ") }
    else t = join(t, q " not found: tests are built but not run", "; ")
    put(name, join(h, have, ", "), join(m, bad, "; "), t, q in P)
}
# On Windows, MSYS2 usr/bin tools expect POSIX paths and do not suit a native CMake.
$1 == "tool" && $2 == "starts" && !(mk == "mingw32-make" && $5 ~ /\/usr\/bin\//) { keep($3) }
$1 == "emulator" && $2 == "starts" { keep($3) }
$1 == "compiler" && $2 ~ /^run-ok/ { n = $5; sub(/.*\//, "", n); sub(/\.exe$/, "", n); if (n ~ /^(gcc|.*mingw32-gcc)$/) keep("pc"); else keep("other") }
$1 == "compiler" && $2 == "compile-ok" && $3 ~ /^riscv/ { keep("rv") }
$1 == "compiler" && $2 == "compile-ok" && $3 ~ /^arm-none-eabi/ { keep("cm") }
END {
    if (!("cmake" in P)) bad = "cmake not found"
    else {
        have = "cmake " V["cmake"]; split(V["cmake"], c, "."); n = c[1] * 1000 + c[2]
        if (n < 3015) bad = "cmake " V["cmake"] " is older than 3.15"
        else if (n < 3021) fix = "cmake " V["cmake"] " has no presets (needs 3.21): use the plain cmake -S/-B commands"
        if (I["cmake"] == "no") fix = join(fix, "add to PATH: " dir(P["cmake"]), "; ")
    }
    g = ("ninja" in P) && (I["ninja"] == "yes" || !(mk in P) || I[mk] == "no") ? "ninja" : mk
    if (!(g in P)) bad = join(bad, "neither ninja nor " mk " found", "; ")
    else {
        have = join(have, g " " V[g], ", ")
        if (g != "ninja") fix = join(fix, "set the preset generator to \"" gen "\"", "; ")
        if (I[g] == "no") fix = join(fix, "add to PATH: " dir(P[g]), "; ")
    }
    h = m = ""; t = fix; k = ("pc" in P) ? "pc" : "other"
    if (!(k in P)) m = "GCC for this PC (a RISC-V or ARM GCC cannot build PC tests)"
    else {
        h = (k == "pc" ? "gcc " : P[k] " ") V[k]
        if (I[k] == "no") t = join("add to PATH: " dir(P[k]), t, "; ")
        if (k == "other") t = join(t, "set CMAKE_C_COMPILER and CMAKE_CXX_COMPILER in the pc preset to this compiler", "; ")
        else { x = P[k]; sub(/gcc(\.exe)?$/, "g++", x); if (system("command -v \"" x "\" >/dev/null 2>&1") != 0) t = join(t, "no g++: C tests only", "; ") }
        if (S[k] !~ /asan/) h = h ", no AddressSanitizer"
    }
    put("pc", join(h, have, ", "), join(m, bad, "; "), t, 1)
    cross("rv32", "rv", "qemu-system-riscv32", "RISC-V GCC")
    cross("cortex-m", "cm", "qemu-system-arm", "arm-none-eabi-gcc")
}' "$tmp/rows" > "$tmp/verdicts"

{ echo "# host=$(uname -n) os=$(uname -s) date=$(date +%Y-%m-%dT%H:%M:%S)"
  printf '# kind\tstatus\ttarget\tversion\tpath\tin-PATH\n'; sort -u "$tmp/rows"
  echo '# verdicts'; cat "$tmp/verdicts"; } > "$tmp/report"
cat "$tmp/report"
if [ $save = 1 ]; then
    mkdir -p "$HOME/.unittest-c-cpp-skill" && cp "$tmp/report" "$HOME/.unittest-c-cpp-skill/toolchains.tsv" &&
        echo "# saved: $HOME/.unittest-c-cpp-skill/toolchains.tsv"
fi
awk '$2 == "pc" && $1 != "MISSING" {ok = 1} END {exit !ok}' "$tmp/verdicts" || { echo '# PC TESTS CANNOT RUN: see the MISSING lines'; exit 1; }
