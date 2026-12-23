#!/bin/sh
# Builds and runs independent test programs in parallel.  SPDX: MIT-0
#   sh run_tests.sh [-j jobs] [-s sim-jobs] [-t seconds] [-o folder] ut-tests.list
# List format and result rules: references/parallel.md
# Exit code: 0 every test passed, 1 otherwise, 2 usage or list error.
die() { echo "run_tests: $*" >&2; exit 2; }

if [ "$1" = --worker ]; then        # internal: --worker <step> <out> <name>
    step=$2; dir=$3/$4; name=$4
    cd "$dir" || exit 0
    UT_OUT=$dir; export UT_OUT
    limit=600; [ "$step" = run ] && limit=$(cat timeout)
    begin=$(date +%s)
    if command -v timeout >/dev/null 2>&1; then timeout -k 5 "$limit" sh "./$step.sh" >"$step.log" 2>&1 </dev/null
    elif command -v gtimeout >/dev/null 2>&1; then gtimeout -k 5 "$limit" sh "./$step.sh" >"$step.log" 2>&1 </dev/null
    else perl -e 'my $t = shift; my $p = fork; if (!$p) { setpgrp; exec @ARGV; exit 127 }
        $SIG{ALRM} = sub { kill "KILL", -$p; waitpid $p, 0; exit 124 }; alarm $t; waitpid $p, 0;
        exit(($? & 127) ? 128 + ($? & 127) : $? >> 8)' "$limit" sh "./$step.sh" >"$step.log" 2>&1 </dev/null
    fi
    rc=$?; sec=$(($(date +%s) - begin)); status=; note=
    if [ $rc = 124 ] || { [ $rc = 137 ] && [ $sec -ge "$limit" ]; }; then status=TIMEOUT; note="$step stopped after $limit s"
    elif [ "$step" = build ]; then
        if [ $rc != 0 ]; then status=BUILD-FAIL; note="exit code $rc"
        elif [ ! -f run.sh ]; then status=BUILD-ONLY; note="not run"; fi
    else
        # n passed failed, summed over every UT_SUMMARY line
        set -- $(tr -d '\r' <run.log | LC_ALL=C sed -n 's/.*UT_SUMMARY tests=[0-9]* passed=\([0-9]*\) failed=\([0-9]*\) skipped=\([0-9]*\).*/\1 \2 \3/p' |
            awk '{n++; p+=$1; f+=$2; s+=$3} END {print n+0, p+0, f+0, s+0}')
        [ "$1" != 0 ] && note="passed=$2 failed=$3 skipped=$4 "
        if [ $rc != 0 ]; then status=FAIL; note="${note}exit code $rc"; [ "$1" = 0 ] && [ ! -f nosummary ] && note="$note, no UT_SUMMARY"
        elif [ -f nosummary ]; then status=PASS; note="${note}judged by exit code only"
        elif [ "$1" = 0 ]; then status=FAIL; note="no UT_SUMMARY: the program did not finish"
        elif [ "$3" != 0 ]; then status=FAIL
        elif [ "$2" = 0 ]; then status=FAIL; note="${note}nothing passed"
        else status=PASS; fi
    fi
    [ -n "$status" ] && { echo "$status" >status; printf '%-10s %s (%s s) %s\n' "$status" "$name" "$sec" "$note"; }
    exit 0
fi

jobs=0; sim=1; limit=60; out=
while getopts j:s:t:o: o; do
    case $o in j) jobs=$OPTARG;; s) sim=$OPTARG;; t) limit=$OPTARG;; o) out=$OPTARG;; *) exit 2;; esac
done
shift $((OPTIND - 1))
[ $# = 1 ] && [ -f "$1" ] || die "usage: run_tests.sh [-j jobs] [-s sim-jobs] [-t seconds] [-o folder] list"
for v in "$jobs" "$sim" "$limit"; do case $v in ''|*[!0-9]*) die "not a number: $v";; esac; done
[ "$sim" -gt 0 ] && [ "$limit" -gt 0 ] || die "-s and -t must be positive"
[ "$jobs" -gt 0 ] || jobs=$(getconf _NPROCESSORS_ONLN 2>/dev/null || nproc 2>/dev/null || echo 2)
self=$(cd "$(dirname "$0")" && pwd)/$(basename "$0")
UT_ROOT=$(cd "$(dirname "$1")" && pwd); export UT_ROOT
list=$UT_ROOT/$(basename "$1")
[ -n "$out" ] || out=$UT_ROOT/ut-out

# start clean, but only ever empty a folder this script made
if [ -d "$out" ] && [ ! -f "$out/.ut-out" ] && [ -n "$(ls -A "$out")" ]; then die "output folder is not empty and was not made by run_tests: $out"; fi
mkdir -p "$out" && out=$(cd "$out" && pwd) && [ "$out" != / ] || die "cannot use the output folder"
: >"$out/.ut-out"
for d in "$out"/*; do [ -e "$d" ] && rm -rf "$d"; done

name=; no=0; cr=$(printf '\r')
: >"$out/order"
add() {  # append one command to a step script, stopping at the first failure
    printf '%s\n' "$2" | sed 's/{root}/$UT_ROOT/g; s/{out}/$UT_OUT/g' >>"$out/$name/$1.sh"
    echo 'ut_rc=$?; [ $ut_rc = 0 ] || exit $ut_rc' >>"$out/$name/$1.sh"
}
while IFS= read -r line || [ -n "$line" ]; do
    no=$((no + 1)); line=${line%"$cr"}
    line=$(printf '%s\n' "$line" | sed 's/^[[:space:]]*//; s/[[:space:]]*$//')
    case $line in
        ''|'#'*) continue;;
        '['*']')
            name=${line#?}; name=${name%?}
            case $name in ''|[.-]*|*[!A-Za-z0-9_.-]*) die "line $no: bad test name '$name'";; esac
            awk -v n="$name" 'tolower($0) == tolower(n) {f = 1} END {exit !f}' "$out/order" && die "line $no: duplicate test '$name'"
            mkdir "$out/$name" || exit 2
            echo "$name" >>"$out/order"; echo parallel >"$out/$name/mode"; echo "$limit" >"$out/$name/timeout"; continue;;
    esac
    [ -n "$name" ] || die "line $no: cannot read '$line'"
    key=$(printf '%s\n' "$line" | sed -n 's/^\([a-z]*\)[[:space:]]*=.*/\1/p')
    val=$(printf '%s\n' "$line" | sed 's/^[a-z]*[[:space:]]*=[[:space:]]*//')
    [ -n "$val" ] || die "line $no: cannot read '$line'"
    case $key:$val in
        build:*|run:*) add "$key" "$val";;
        mode:parallel|mode:sim|mode:serial) echo "$val" >"$out/$name/mode";;
        timeout:0*|timeout:*[!0-9]*) die "line $no: bad value '$line'";;
        timeout:*) echo "$val" >"$out/$name/timeout";;
        summary:yes) rm -f "$out/$name/nosummary";;
        summary:no) : >"$out/$name/nosummary";;
        *) die "line $no: cannot read '$line'";;
    esac
done <"$list"
[ -s "$out/order" ] || die "the list has no tests"
while read -r n; do [ -f "$out/$n/build.sh" ] || [ -f "$out/$n/run.sh" ] || die "test '$n' has neither build nor run"; done <"$out/order"

pick() {  # names that still need <step>, optionally of one mode
    while read -r n; do
        [ -f "$out/$n/$1.sh" ] && [ ! -f "$out/$n/status" ] || continue
        [ -z "$2" ] || [ "$(cat "$out/$n/mode")" = "$2" ] || continue
        echo "$n"
    done <"$out/order"
}
phase() { pick "$1" "$3" >"$out/queue"; [ -s "$out/queue" ] && xargs -n 1 -P "$2" sh "$self" --worker "$1" "$out" <"$out/queue"; }
begin=$(date +%s)
phase build "$jobs" ""
phase run "$jobs" parallel
phase run "$sim" sim
phase run 1 serial

total=0; pass=0; fail=0; late=0; bfail=0; bonly=0
while read -r n; do
    total=$((total + 1)); s=$(cat "$out/$n/status" 2>/dev/null)
    case $s in
        PASS) pass=$((pass + 1)); continue;;
        TIMEOUT) late=$((late + 1));; BUILD-FAIL) bfail=$((bfail + 1));; BUILD-ONLY) bonly=$((bonly + 1));;
        *) fail=$((fail + 1));;
    esac
    log=$out/$n/run.log; [ -f "$log" ] || log=$out/$n/build.log
    echo "--- $n: $log"; tail -n 20 "$log" 2>/dev/null
done <"$out/order"
echo "RUN_SUMMARY programs=$total pass=$pass fail=$fail timeout=$late build-fail=$bfail build-only=$bonly jobs=$jobs sim-jobs=$sim time=$(($(date +%s) - begin))s"
[ $pass = $total ]
