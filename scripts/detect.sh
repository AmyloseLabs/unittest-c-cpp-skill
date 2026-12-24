#!/bin/sh
# Finds out what this PC can do for C/C++/ASM unit tests, in two steps:
#   survey  - lists compilers, simulators, tools and shell settings, and tries each
#             compiler with the small programs in assets/probe
#   decide  - turns that table into one line per way of testing (rules: references/environment.md)
# Only writes the report and a temporary folder. No network, no root.  SPDX: MIT-0
#   sh detect.sh [--no-save] [extra-dir ...]     (or UT_EXTRA_DIRS=dir1:dir2)
#   sh detect.sh --only dir ...                  look at these folders only and start nothing else; for
#                                                PCs where other installed tools must not be used. Not saved.
#   sh detect.sh --from table.tsv                decide only, from an existing table
# Report: $HOME/.unittest-c-cpp-skill/toolchains.tsv
# Exit code: 0 a test program can run on this PC, 1 it cannot.
save=1; from=; only=
[ "$1" = "--no-save" ] && { save=0; shift; }
[ "$1" = "--only" ] && { only=1; save=0; shift; }
[ "$1" = "--from" ] && { from=$2; save=0; [ -f "$from" ] || { echo "no such table: $from" >&2; exit 2; }; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ut-detect.XXXXXX") || exit 2
trap 'rm -rf "$tmp"' EXIT
tab=$(printf '\t')

# ---------------------------------------------------------------- survey
assets=$(cd "$(dirname "$0")/../assets" 2>/dev/null && pwd)
if command -v timeout >/dev/null 2>&1; then lim() { timeout "$@"; } else lim() { shift; "$@"; }; fi
row() { printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" "$5" "$inpath" "$6" >> "$tmp/rows"; }
line1() { tr -d '\r' | tr "$tab" ' ' | grep . | head -n 1; }
# program with a --version option
versioned() {
    if v=$("$3" --version 2>/dev/null </dev/null); then s=starts; else s=FAILED; fi
    row "$1" $s "$2" "$(printf '%s\n' "$v" | line1)" "$3"
}
# What a GNU-style compiler for this PC can do. Every check counts only if it is seen to work.
# built <options and files>: compiles to p.exe; ran [argument]: runs it, output in p.txt
built() { rm -f p.exe; lim 60 "$cc" "$@" -o p.exe >c.txt 2>&1 </dev/null && [ -f p.exe ]; }
ran() { lim 10 ./p.exe "$@" >p.txt 2>&1 </dev/null; }
cap() { caps="$caps${caps:+,}$1"; }
stopped() { ! grep -q reached p.txt; }
analyzer() {
    case $("$cc" --version 2>/dev/null </dev/null) in *clang*) set -- --analyze analyzer.c;; *) set -- -fanalyzer -c analyzer.c -o a.o;; esac
    lim 60 "$cc" "$@" 2>&1 </dev/null | grep -Eq 'use-after-free|after it is freed'
}
native() {  # sets s and caps
    s=compile-FAILED; caps=
    built run.c || return
    s=link-ok
    ran || return
    ran x; [ $? = 1 ] || return
    s=run-ok
    c=$cc
    case $cc in *clang) cxx=${cc}++;; *clang.exe) cxx=${cc%.exe}++.exe;; *gcc) cxx=${cc%gcc}g++;; *gcc.exe) cxx=${cc%gcc.exe}g++.exe;; */cc) cxx=${cc%cc}c++;; */cc.exe) cxx=${cc%cc.exe}c++.exe;; *) cxx=;; esac
    if [ -n "$cxx" ] && [ -x "$cxx" ]; then cc=$cxx; built -std=c++11 cxx.cpp && ran && cap cxx; cc=$c; fi
    built -g -fsanitize=address heap.c && { ran || { grep -q AddressSanitizer p.txt && cap asan; }; }
    if built -fsanitize=undefined -fno-sanitize-recover=all overflow.c && { ! ran; } && grep -q 'runtime error' p.txt; then cap ubsan
    else
        for o in -fsanitize-trap=undefined -fsanitize-undefined-trap-on-error; do
            built -fsanitize=undefined $o overflow.c && { ! ran; } && stopped && { cap trap; break; }
        done
    fi
    if built guard.c ut_guard.c; then
        g=; ran && { ran over; [ $? -gt 2 ] && stopped && { cap guard; g=1; }; }
        w='-Wl,--wrap=malloc -Wl,--wrap=calloc -Wl,--wrap=realloc -Wl,--wrap=free'
        f=; ran fixed && f=1
        [ -n "$g" ] && built -DUT_GUARD_MALLOC heap.c ut_guard.c $w && { ran || { stopped && cap wrap; }; }
        [ -n "$f" ] && cap fixed
    fi
    analyzer && cap analyzer
    built -m32 run.c && ran && cap m32
    built -DUT_MODEL_PRINT model.c && ran && cap "$(line1 <p.txt)"
}
# data model of a cross compiler, from its predefined macros
model() {
    "$cc" $opt -dM -E run.c 2>/dev/null </dev/null | tr -d '\r' | awk '
        $2 == "__CHAR_BIT__" {c = $3} $2 == "__SIZEOF_INT__" {i = $3} $2 == "__SIZEOF_LONG__" {l = $3} $2 == "__SIZEOF_POINTER__" {p = $3}
        $2 == "__BYTE_ORDER__" {b = $3} $2 == "__CHAR_UNSIGNED__" {u = 1}
        END {if (p) printf "char%s,int%s,long%s,ptr%s,%s,%s", c, i, l, p, b ~ /BIG/ ? "big" : "little", u ? "uchar" : "schar"}'
}
compiler() {
    cc=$1
    m=$("$cc" -dumpmachine 2>/dev/null </dev/null | line1)
    v=$("$cc" --version 2>/dev/null </dev/null | line1)
    # cc, gcc and x86_64-linux-gnu-gcc of one folder are the same compiler
    key="${cc%/*}|$m|${v#* }"
    old=$(awk -F '\t' -v k="$key" '$1 == k {print $2 "\t" $3; exit}' "$tmp/known")
    if [ -n "$old" ]; then s=${old%%"$tab"*}; caps=${old#*"$tab"}
    else
        opt=
        case $m in riscv*-elf*|riscv32*) opt="-march=rv32imac -mabi=ilp32";; arm-none*) opt="-mcpu=cortex-m3 -mthumb";; esac
        host=$(uname -m); here=
        case $m in "$host"-*|i?86-*) case $(uname -s):$m in
            *:*-none-*|*:*-elf*|*:*poky*|*:*-oe-*) ;;
            Linux:*linux*|Darwin:*darwin*|*BSD:*bsd*|MINGW*:*mingw*|MINGW*:*windows*|MSYS*:*mingw*|MSYS*:*msys*|CYGWIN*:*cygwin*) here=1;; esac;;
            arm64-apple-*|aarch64-*linux*) case $host in arm64|aarch64) here=1;; esac;;
        esac
        cd "$tmp/w" || return
        if [ -n "$here" ]; then native
        else
            s=compile-FAILED; caps=
            if "$cc" $opt -c run.c -o t.o >/dev/null 2>&1 </dev/null; then s=compile-ok; analyzer && cap analyzer; cap "$(model)"; fi
        fi
        cd "$tmp" || return
        printf '%s\t%s\t%s\n' "$key" "$s" "$caps" >> "$tmp/known"
    fi
    case $m in riscv*-elf*|riscv32*) m="$m (rv32 tried)";; esac
    row compiler "$s" "$m" "$v" "$1" "$caps"
}
# vendor compilers: one plain compile, then ask for the data model with compile-only checks
vendor() {
    n=$1; cc=$2; caps=
    case $n in
        cl2000|cl6x|cl430|armcl) set -- "--include_path=${cc%/*/*}/include";;
        armclang) set -- --target=arm-arm-none-eabi -mcpu=cortex-m3;;
        tiarmclang) set -- -mcpu=cortex-m3;;
        armcc|icc*) set -- ;;
        *) row compiler found-not-tried "$n" "" "$cc"; return;;
    esac
    c=-c; case $n in icc*) c=;; esac
    cd "$tmp/w" || return
    if ! lim 60 "$cc" "$@" $c model.c >c.txt 2>&1 </dev/null; then
        cd "$tmp"; row compiler try-FAILED "$n" "$(grep -iE 'error|licen|fail' "$tmp/w/c.txt" | line1)" "$cc"; return
    fi
    if [ -n "$c" ]; then
        for q in CHAR_BIT:char:8:16 INT:int:4:2:1 LONG:long:4:8:2 POINTER:ptr:4:2:8; do
            k=${q%%:*}; q=${q#*:}; t=${q%%:*}; q=${q#*:}
            for x in $(echo "$q" | tr : ' '); do lim 60 "$cc" "$@" -DUT_IS_$k=$x -c model.c >/dev/null 2>&1 </dev/null && { cap "$t$x"; break; }; done
        done
    fi
    cd "$tmp"; row compiler compile-ok "$n" "" "$cc" "$caps"
}
survey() {
: > "$tmp/rows"; : > "$tmp/dirs"; : > "$tmp/known"
mkdir "$tmp/w" && cp "$assets"/probe/*.c "$assets"/probe/*.cpp "$assets"/probe/*.h "$assets"/ut_guard.* "$tmp/w/"
add() { [ -d "$1" ] && ! grep -Fxq -- "$1" "$tmp/dirs" && printf '%s\n' "$1" >> "$tmp/dirs"; }
no=0; frompath=0
if [ -n "$only" ]; then for d in "$@"; do add "$d"; add "$d/bin"; done
else
oldifs=$IFS; IFS=:
for d in $PATH; do add "$d"; done
frompath=$(wc -l < "$tmp/dirs")
for d in $UT_EXTRA_DIRS; do add "$d"; done
IFS=$oldifs
for d in "$@"; do add "$d"; add "$d/bin"; done
for d in "$HOME"/.unittest-c-cpp-skill/tools/* "$HOME"/.unittest-c-cpp-skill/tools/*/bin "$HOME"/.unittest-c-cpp-skill/tools/*/*/bin /usr/local/bin /opt/homebrew/bin /opt/*/bin /opt/*/*/bin /usr/local/*/bin \
    /opt/rh/*/root/usr/bin /usr/lib/llvm*/bin \
    /Applications/ARM/bin /Applications/ArmGNUToolchain/*/*/bin /opt/homebrew/opt/llvm/bin \
    /opt/iarsystems/*/*/bin /opt/iarsystems/*/common/bin /opt/microchip/xc*/*/bin /opt/microchip/mplabx/*/mplab_platform/bin /usr/ghs/* "$HOME"/ti/*/bin "$HOME"/ti/*/tools/compiler/*/bin \
    "$HOME"/.local/xPacks/*/*/*/.content/bin "$HOME"/Library/xPacks/*/*/*/.content/bin \
    "$HOME"/.platformio/packages/toolchain-*/bin "$HOME"/.espressif/tools/*/*/*/bin; do add "$d"; done
fi
while IFS= read -r d; do
    no=$((no + 1)); if [ $no -le "$frompath" ]; then inpath=yes; else inpath=no; fi
    for f in "$d"/*cc "$d"/*clang "$d"/*cc.exe "$d"/*clang.exe "$d"/icc* "$d"/cl* "$d"/arm* "$d"/cc* "$d"/ctc "$d"/dcc "$d"/tiarmclang "$d"/iasm* "$d"/*asm \
             "$d"/qemu-* "$d"/cspybat* "$d"/FVP_* "$d"/VHT_* "$d"/mdb.sh "$d"/dbgtc "$d"/sim* "$d"/*-run "$d"/*-run.exe \
             "$d"/cmake "$d"/ctest "$d"/ninja "$d"/make "$d"/mingw32-make "$d"/meson "$d"/gcov "$d"/gcovr "$d"/lcov "$d"/llvm-cov "$d"/valgrind; do
        [ -f "$f" ] && [ -x "$f" ] || continue
        n=${f##*/}; n=${n%.exe}
        grep -Fxq -- "$f" "$tmp/files" 2>/dev/null && continue; printf '%s\n' "$f" >> "$tmp/files"
        case $n in
            cc|gcc|clang|*-gcc|*-clang) compiler "$f" </dev/null;;
            iccarm|iccriscv|iccavr|icc430|iccrx|iccrl78|iccrh850|iccstm8|armclang|armcc|cl2000|cl6x|cl430|armcl|tiarmclang|ccrx|ccrl|ccrh|dcc|ctc|cctc|xc8-cc|ccarm|ccrh850|cctri) vendor "$n" "$f";;
            nasm|yasm|iasmarm|iasmriscv|armasm) row assembler found-not-tried "$n" "" "$f";;
            qemu-system-arm|qemu-system-aarch64|qemu-system-riscv32|qemu-system-riscv64|qemu-arm|qemu-aarch64|qemu-riscv32|qemu-riscv64) versioned emulator "$n" "$f";;
            cspybat*|FVP_*|VHT_*|mdb.sh|dbgtc|simarm|sim850|simrh850|*-run) row simulator found-not-tried "$(echo "${n%.sh}" | tr '[:upper:]' '[:lower:]')" "" "$f";;
            cmake|ctest|ninja|make|mingw32-make|meson|gcov|gcovr|lcov|llvm-cov|valgrind) versioned tool "$n" "$f";;
        esac
    done
done < "$tmp/dirs"
# other places where tests could run. Only noted: using them is the user's decision.
inpath=yes
[ -n "$only" ] || for n in docker podman; do f=$(command -v $n 2>/dev/null) && row place found-not-tried $n "" "$f"; done
inpath=no
for n in CC CXX MSYSTEM WSL_DISTRO_NAME SDKTARGETSYSROOT OECORE_TARGET_SYSROOT; do
    eval "v=\$$n"; [ -n "$v" ] && row env set $n "$(printf '%s\n' "$v" | line1)" ""
done
}

# ---------------------------------------------------------------- decide
# The same rules are in detect.ps1. Keep both alike: same table in, same lines out.
decide() {  # table on stdin
LC_ALL=C awk -F '\t' '
function ver(s) {
    if (match(s, /\)[ ]+[0-9]+(\.[0-9]+)+/)) { s = substr(s, RSTART + 1, RLENGTH - 1); sub(/^ +/, "", s); return s }
    if (match(s, /[0-9]+(\.[0-9]+)+/)) return substr(s, RSTART, RLENGTH)
    return "?"
}
function dir(p) { sub(/[\\\/][^\\\/]*$/, "", p); return p }
function base(p) { sub(/^.*[\\\/]/, "", p); sub(/\.exe$/, "", p); return p }
function slash(p) { gsub(/\\/, "/", p); return p }
function join(a, b, sep) { return a == "" ? b : b == "" ? a : a sep b }
function has(i, c) { return index("," cap[i] ",", "," c ",") > 0 }
function put(s, name, text, todo) { printf "%s\t%s\t%s%s\n", s, name, text, todo != "" ? " | to do: " todo : "" }
# first row that fits, but one that is in PATH goes first. k, t: kind and target; s: status
function pick(k, s, t, fam,   i, first) {
    first = 0
    for (i = 1; i <= n; i++) {
        if (kind[i] != k || stat[i] != s || (t != "" && targ[i] != t) || (fam != "" && family(i) != fam)) continue
        if (k == "tool" && windows && path[i] ~ /[\\\/]usr[\\\/]bin[\\\/]/) continue
        if (inp[i] == "yes") return i
        if (!first) first = i
    }
    return first
}
function family(i) {
    if (targ[i] == "x64-msvc") return "msvc"
    if (targ[i] == "x86-msvc") return "msvc32"
    return (vers[i] " " base(path[i])) ~ /clang/ ? "clang" : "gcc"
}
function checks(i,   k, m, a, r) {
    m = split("asan ubsan trap guard wrap fixed analyzer m32", a, " ")
    for (k = 1; k <= m; k++) if (has(i, a[k])) r = join(r, a[k], " ")
    return "can use: " (r == "" ? "no extra checks" : r)
}
function modelof(i,   k, m, a, r) {
    m = split(cap[i], a, ",")
    for (k = 1; k <= m; k++) if (a[k] ~ /^(char|int|long|ptr)[0-9]+$/ || a[k] ~ /^(big|little|schar|uchar)$/) r = join(r, a[k], " ")
    return r
}
function target(t) { return t ~ /^riscv.*(elf|rv32)/ ? "rv32" : t ~ /^arm-none-eabi/ ? "cortex-m" : "target:" t }
{ sub(/\r$/, "") }
/^# verdicts/ { exit }
/^#/ { if ($0 ~ / os=windows( |$)/) windows = 1; next }
$0 != "" { n++; kind[n] = $1; stat[n] = $2; targ[n] = $3; vers[n] = $4; path[n] = $5; inp[n] = $6; cap[n] = $7 }
END {
    # --- how to build. No CMake is no obstacle.
    mk = windows ? "mingw32-make" : "make"
    c = pick("tool", "starts", "cmake", ""); j = pick("tool", "starts", "ninja", ""); m = pick("tool", "starts", mk, "")
    g = (j && (inp[j] == "yes" || !m || inp[m] == "no")) ? j : m
    why = ""; num = 0
    if (!c) why = "no cmake"
    else {
        split(ver(vers[c]), a, "."); num = a[1] * 1000 + a[2]
        if (num < 3015) why = "cmake " ver(vers[c]) " is older than 3.15"
        else if (!g) why = "no ninja or " mk
    }
    if (why != "") put("DIRECT", "build", why ": call the compiler directly or use scripts/run_tests", "")
    else {
        fix = ""
        if (num < 3021) fix = "no presets before cmake 3.21: use the plain cmake -S/-B commands"
        if (inp[c] == "no") fix = join(fix, "add to PATH: " dir(path[c]), "; ")
        if (targ[g] != "ninja") fix = join(fix, "set the preset generator to \"" (windows ? "MinGW Makefiles" : "Unix Makefiles") "\"", "; ")
        if (inp[g] == "no") fix = join(fix, "add to PATH: " dir(path[g]), "; ")
        put(fix != "" ? "SETUP" : "READY", "build", "cmake " ver(vers[c]) "; " targ[g] " " ver(vers[g]), fix)
    }
    # --- compilers whose programs run here, one line per family
    nf = split("gcc clang msvc msvc32", fams, " "); usable = 0; blocked = 0
    for (f = 1; f <= nf; f++) {
        fam = fams[f]
        c = pick("compiler", "run-ok", "", fam)
        if (!c) {
            c = pick("compiler", "link-ok", "", fam)
            if (c) { blocked++; put("BUILD-ONLY", "pc-" fam, fam " " ver(vers[c]) "; builds, but the new program does not run here", "") }
            continue
        }
        todo = ""
        if (fam ~ /^msvc/) todo = "run first: " path[c]
        else if (inp[c] == "no") todo = "add to PATH: " dir(path[c])
        text = fam " " ver(vers[c])
        if (!has(c, "cxx")) text = text "; C only"
        text = join(text "; " checks(c), modelof(c), "; ")
        put(todo != "" ? "SETUP" : "READY", "pc-" fam, text, todo)
        usable++; score = has(c, "asan") ? 2 : has(c, "guard") ? 1 : 0
        byscore[score] = join(byscore[score], "pc-" fam, ", ")
    }
    if (usable) put("READY", "pc", "tests can run on this PC with: " join(join(byscore[2], byscore[1], ", "), byscore[0], ", "), "")
    else if (blocked) put("BUILD-ONLY", "pc", "new programs do not run here, perhaps blocked by policy: do not work around it", "")
    else put("MISSING", "pc", "no compiler for this PC (a compiler for another CPU cannot build PC tests)", "")
    # --- compilers for other CPUs
    for (i = 1; i <= n; i++) {
        if (kind[i] != "compiler" || stat[i] != "compile-ok") continue
        name = target(targ[i])
        if (name in done) continue
        done[name] = 1
        c = i       # one in PATH goes first here too, also under another triple
        if (inp[i] != "yes") for (k = i + 1; k <= n; k++)
            if (kind[k] == "compiler" && stat[k] == "compile-ok" && inp[k] == "yes" && target(targ[k]) == name) { c = k; break }
        q = name == "rv32" ? "qemu-system-riscv32" : name == "cortex-m" ? "qemu-system-arm" : ""
        qe = q == "" ? 0 : pick("emulator", "starts", q, "")
        text = vers[c] != "" ? family(c) " " ver(vers[c]) : base(path[c])
        todo = ""
        if (q != "" && inp[c] == "no") todo = "configure with -DUT_GCC_DIR=\"" slash(dir(path[c])) "\""
        if (qe && inp[qe] == "no" && path[qe] !~ /[\\\/]Program Files[\\\/]qemu[\\\/]/ && path[qe] !~ /[\\\/]\.unittest-c-cpp-skill[\\\/]tools[\\\/]/)
            todo = join(todo, "configure with -DUT_QEMU=\"" slash(path[qe]) "\"", "; ")
        text = text "; " (qe ? "qemu " ver(vers[qe]) : "nothing found to run it")
        put(!qe ? "BUILD-ONLY" : todo != "" ? "SETUP" : "READY", name, join(text, modelof(c), "; "), todo)
    }
    for (i = 1; i <= n; i++) {
        if (kind[i] != "compiler" || (stat[i] != "found-not-tried" && stat[i] != "try-FAILED")) continue
        name = "target:" targ[i]; if (name in done) continue
        done[name] = 1
        if (stat[i] == "try-FAILED") put("UNTRIED", name, "trial compile failed: " vers[i] "; check the licence and use the build command of the project", "")
        else put("UNTRIED", name, "found; use the build command of the project", "")
    }
    # --- things that may help but were not tried
    split("simulator place", ks, " ")
    for (k = 1; k <= 2; k++) for (i = 1; i <= n; i++) {
        if (kind[i] != ks[k]) continue
        name = ks[k] ":" targ[i]; if (name in done) continue
        done[name] = 1
        put("UNTRIED", name, k == 1 ? "found: " path[i] : "found; ask the user before using it", "")
    }
    # --- traps
    for (i = 1; i <= n; i++) {
        if (kind[i] != "compiler" || stat[i] != "compile-ok" || !match("," cap[i], /,char[0-9]+/)) continue
        bits = substr("," cap[i], RSTART + 5, RLENGTH - 5)
        if (bits == "8" || ("w" targ[i]) in done) continue
        done["w" targ[i]] = 1
        put("WARN", "target:" targ[i], "char has " bits " bits: results from the PC do not carry over", "")
    }
    ccv = ""; sdk = 0
    for (i = 1; i <= n; i++) if (kind[i] == "env") {
        if (targ[i] == "CC" && ccv == "") ccv = vers[i]
        if (targ[i] == "SDKTARGETSYSROOT" || targ[i] == "OECORE_TARGET_SYSROOT") sdk = 1
    }
    if (sdk) put("WARN", "env", "this shell is set up for a target SDK, CC=" ccv ": give the PC compiler by full path", "")
}'
}

# ----------------------------------------------------------------
if [ -n "$from" ]; then
    decide < "$from" | tee "$tmp/verdicts"
else
    survey "$@"
    os=$(uname -s); case $os in MINGW*|MSYS*|CYGWIN*) os="windows shell=$os";; esac
    { echo "# host=$(uname -n) os=$os date=$(date +%Y-%m-%dT%H:%M:%S)"
      # kept in search order: the first of several is the one PATH would give
      printf '# kind\tstatus\ttarget\tversion\tpath\tin-PATH\tcaps\n'; cat "$tmp/rows"; } > "$tmp/report"
    decide < "$tmp/report" > "$tmp/verdicts"
    { echo '# verdicts'; cat "$tmp/verdicts"; } >> "$tmp/report"
    cat "$tmp/report"
    if [ $save = 1 ]; then
        mkdir -p "$HOME/.unittest-c-cpp-skill" && cp "$tmp/report" "$HOME/.unittest-c-cpp-skill/toolchains.tsv" &&
            echo "# saved: $HOME/.unittest-c-cpp-skill/toolchains.tsv"
    fi
fi
grep -q "^READY${tab}pc${tab}" "$tmp/verdicts"
