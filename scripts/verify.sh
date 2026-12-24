#!/bin/sh
# Builds and runs one test file with two optimization levels, checks the checklist, tries small
# faults and writes everything to UT-REPORT-<x>.md (<x> from test_<x>.c). The one command to finish a unit test.  SPDX: MIT-0
#   sh verify.sh -r project -d tests/unit -f test_x.c -t src/x.c -b "gcc {opt} -g -Wall -Wextra -Iut -I../../src test_x.c ../../src/x.c -o {exe}"
#     [-o "-O0,-O2"] [-l 10-80] [-n 16] [-s 30] [-x]
# -b runs in the -d folder. {opt}: optimization, {exe}: program name. -x: no faults.
# findings-<x>.md (or findings.md) next to the test file, written by the author, is copied into the report.
# Exit code: 0 all passed, checklist complete, every fault noticed or explained; 1 otherwise; 2 usage error.
# Same report as verify.ps1; keep both alike.
root=.; dir=tests/unit; test=; target=; build=; opts=-O0,-O2; lines=; max=16; limit=30; faults=1
while getopts r:d:f:t:b:o:l:n:s:x o; do
    case $o in r) root=$OPTARG;; d) dir=$OPTARG;; f) test=$OPTARG;; t) target=$OPTARG;; b) build=$OPTARG;; o) opts=$OPTARG;; l) lines=$OPTARG;; n) max=$OPTARG;; s) limit=$OPTARG;; x) faults=;; *) exit 2;; esac
done
here=$(cd "$(dirname "$0")" && pwd)
[ -n "$build" ] && [ -f "$root/$dir/$test" ] && [ -f "$root/$target" ] || { echo 'usage: verify.sh -r project -d tests/unit -f test_x.c -t src/x.c -b "build command with {opt} and {exe}"' >&2; exit 2; }
root=$(cd "$root" && pwd); work=$root/$dir; exe=ut_verify_$$.exe; bad=0
short=${test##*/}; short=${short%.*}; short=${short#test_}; report=$work/UT-REPORT-$short.md
notes=$work/findings-$short.md; [ -f "$notes" ] || notes=$work/findings.md
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ut-verify.XXXXXX") || exit 2
trap 'rm -rf "$tmp"; rm -f "$work/$exe"' EXIT
if command -v timeout >/dev/null 2>&1; then lim() { timeout -k 5 "$@"; } else lim() { shift; "$@"; }; fi
L() { sed -n "s/^$1=//p" "$here/report-labels.txt" | tr -d '\r'; }
command_for() { printf '%s\n' "$build" | sed "s/{opt}/$1/g; s/{exe}/$exe/g"; }
reason() { case $1 in 139|138) L c5;; 132|133|136) L c1d;; 134) L c409;; 127) if grep -q "^RUN  " "$tmp/x"; then L c409; else L c135; fi;; 124|137) L timeout;; *) echo "$(L other) ($1)";; esac; }
names=$(grep -oE 'UT_RUN\([ 	]*[A-Za-z0-9_]+[ 	]*\)' "$work/$test" | sed 's/.*([ 	]*//; s/[ 	]*)//' | awk '!s[$0]++')
awk '{sub(/\r$/,"")} /basis:/ {b=$0; sub(/^.*basis:[ \t]*/,"",b); sub(/[ \t]*\*\/.*$/,"",b)} $0 !~ /^[ \t]*#/ && match($0,/UT_TEST\([ \t]*[A-Za-z0-9_]+/) {n=substr($0,RSTART+8,RLENGTH-8); gsub(/[ \t]/,"",n); print n "\t" b; b=""}' "$work/$test" > "$tmp/basis"
leaf=${target##*/}; : > "$tmp/warn"; : > "$tmp/sum"; : > "$tmp/res"
for o in $(echo "$opts" | tr , ' '); do
    rm -f "$work/$exe"
    if ! (cd "$work" && lim 600 sh -c "$(command_for "$o")") > "$tmp/b" 2>&1 </dev/null || [ ! -f "$work/$exe" ]; then
        echo "build $o FAILED"; { grep -E 'error( [A-Z]+[0-9]+)?:|undefined reference|fatal' "$tmp/b" | head -n 15; echo ...; head -n 25 "$tmp/b"; }; bad=1; echo "| \`$o\` | $(L buildfail) | | | |" >> "$tmp/sum"; continue
    fi
    tr -d '\r' < "$tmp/b" | grep -E "$leaf[:(].*warning" | sed "s/^.*\($leaf\)/\1/" >> "$tmp/warn"
    ok=0; fail=0; stop=0; skip=0
    # one program for each test: what stops one cannot hide the others
    for t in $names; do
        (cd "$work" && lim "$limit" "./$exe" "$t") > "$tmp/r" 2>&1 </dev/null; rc=$?
        tr -d '\r' < "$tmp/r" > "$tmp/x"
        if ! grep -q '^UT_SUMMARY' "$tmp/x"; then s=STOP; stop=$((stop + 1))
        elif grep -q '^FAIL ' "$tmp/x"; then s=FAIL; fail=$((fail + 1))
        elif grep -q '^SKIP ' "$tmp/x"; then s=SKIP; skip=$((skip + 1))
        elif [ $rc = 0 ]; then s=ok; ok=$((ok + 1)); else s=STOP; stop=$((stop + 1)); fi
        echo "$o $t $s" >> "$tmp/res"
        { grep -E '^  (FAILED|SKIPPED)' "$tmp/x" | head -n 4 | sed 's/^  //; s/^FAILED .*[\/\\]\([^\/\\]*:[0-9]*: \)/\1/; s/^FAILED \([^ ]*:[0-9]*: \)/\1/'; [ $s = STOP ] && { grep -aE 'terminate called|what\(\):|stack smashing|[Aa]ssertion' "$tmp/x" | head -n 2 | sed 's/^[ 	]*//'; reason $rc; }; } > "$tmp/d.$o.$t"
    done
    echo "| \`$o\` | $ok | $fail | $stop | $skip |" >> "$tmp/sum"
    echo "tests $o: passed=$ok failed=$fail stopped=$stop skipped=$skip"
    [ $((fail + stop)) = 0 ] && [ $ok -gt 0 ] || bad=1
done
sh "$here/check_tests.sh" -r "$root" "$work/$test" > "$tmp/check" 2>&1 || bad=1
sed 's/^.*[\/\\]\([^\/\\]*: \)/\1/' "$tmp/check"
: > "$tmp/fault"
if [ -n "$faults" ] && [ -s "$tmp/res" ]; then
    cmd="cd $dir && $(command_for "${opts%%,*}") && for t in $(echo $names); do ./$exe \$t; done"
    sh "$here/mutate.sh" -r "$root" -t "$target" -c "$cmd" -n "$max" -s "$limit" ${lines:+-l "$lines"} > "$tmp/fault" 2>&1
    grep -E '^(SURVIVED|MUTATE_SUMMARY|the )' "$tmp/fault"; grep -q '^MUTATE_SUMMARY' "$tmp/fault" || bad=1
fi
# a survivor with a reason in the checklist is settled
tr -d '\r' < "$work/$test" | sed -n 's/^[ 	]*\*\{0,1\}[ 	]*survivor[ 	]*:[ 	]*//p' | sed 's/[ 	]*\*\/.*$//' > "$tmp/why"
grep '^SURVIVED' "$tmp/fault" | awk -F '\t' -v why="$tmp/why" -v none="$(L noreason)" 'BEGIN {while ((getline l < why) > 0) {p = match(l, /[ \t]/); k = substr(l, 1, p - 1); l = substr(l, p + 1); sub(/^[ \t]+/, "", l); if (!(k in r)) r[k] = l}} {print "- `" $2 "` `" $4 "`"; print "  - " ($2 in r ? r[$2] : none)}' > "$tmp/sv"
if [ -s "$tmp/sv" ]; then
    open=$(grep -cxF "  - $(L noreason)" "$tmp/sv"); echo "survivors: explained=$(($(grep -c '^- ' "$tmp/sv") - open)) open=$open"; [ "$open" = 0 ] || bad=1
fi
# results that often come from the build and not from the product
: > "$tmp/hint"; had() { cat "$tmp"/d.* 2>/dev/null | grep -qxF "$(L "$1")"; }
checked() { printf '%s' "$build" | grep -qE -- "-fsanitize=[a-z,]*(undefined|$1)" && ! printf '%s' "$build" | grep -qE -- "-fno-sanitize=[a-z,]*$1"; }
if grep -q ' STOP$' "$tmp/res"; then
    case $(uname -s) in MINGW*|MSYS*|CYGWIN*) printf '%s' "$build" | grep -qE '(g|c)\+\+' && ! printf '%s' "$build" | grep -q -- '-static' && echo hintstatic >> "$tmp/hint";; esac
    had timeout && checked bool && echo hintbool >> "$tmp/hint"
    had c1d && { checked alignment || checked shift; } && echo hinttrap >> "$tmp/hint"
fi
[ -s "$tmp/hint" ] && echo "hint: a stop may come from the build options, not from the product; the report says what to try first"
basis_of() { awk -F '\t' -v t="$1" '$1 == t {print $2; exit}' "$tmp/basis"; }
first() { awk -v t="$1" '$2 == t && ($3 == "FAIL" || $3 == "STOP") {print $1; exit}' "$tmp/res"; }
{
    echo "# $(L title): $target"; echo; L purpose; echo
    echo "- $(L target): \`$target\`"; echo "- $(L tests): \`$dir/$test\`"; echo "- $(L build): \`$build\`"; echo
    echo "## $(L summary)"; echo; echo "| | $(L passed) | $(L failed) | $(L stopped) | $(L skipped) |"; echo '|---|---|---|---|---|'; cat "$tmp/sum"
    echo; echo '```'; tail -n 1 "$tmp/check"; grep '^MUTATE_SUMMARY' "$tmp/fault"; echo '```'; echo
    [ -s "$tmp/hint" ] && { echo "## $(L hints)"; echo; while read -r h; do echo "- $(L "$h")"; done < "$tmp/hint"; echo; }
    echo "## $(L findings)"; echo; if [ -f "$notes" ]; then cat "$notes"; else L nofindings; fi; echo
    # failures by the kind of basis: given, guessed, or comment against guess
    for k in failures guesshigh guesslow; do
        : > "$tmp/part"
        for t in $names; do o=$(first "$t"); [ -n "$o" ] || continue; b=$(basis_of "$t")
            case $b in conflict*) continue;; guess*) case $b in "guess low"*) c=guesslow;; *) c=guesshigh;; esac; [ $k = $c ] || continue; b=${b#guess}; b=${b# high}; b=${b# low}; w=guessed;; *) [ $k = failures ] || continue; b=" $b"; w=basis;; esac
            { echo "- **$t**"; sed 's/^/  - /' "$tmp/d.$o.$t"; [ -n "$b" ] && [ "$b" != " " ] && echo "  - $(L $w):$b"; } >> "$tmp/part"
        done
        [ $k = failures ] || [ -s "$tmp/part" ] || continue
        [ $k = failures ] || echo
        echo "## $(L $k)"; echo; if [ -s "$tmp/part" ]; then cat "$tmp/part"; elif [ -s "$tmp/res" ]; then L nofailures; else L nottested; fi
    done
    : > "$tmp/part"
    for t in $names; do b=$(basis_of "$t"); case $b in conflict*) ;; *) continue;; esac
        o=$(first "$t"); echo "- **$t**"; echo "  -${b#conflict}"; if [ -n "$o" ]; then echo "  - $(L notsame)"; sed 's/^/  - /' "$tmp/d.$o.$t"; else echo "  - $(L same)"; fi; done > "$tmp/part"
    [ -s "$tmp/part" ] && { echo; echo "## $(L conflicts)"; echo; cat "$tmp/part"; }
    awk '{s[$2] = s[$2] (s[$2] == "" ? "" : ", ") $1 " " $3; if (!($2 in f)) {f[$2] = $3; n[++k] = $2} else if (f[$2] != $3) d[$2] = 1} END {for (i = 1; i <= k; i++) if (n[i] in d) print "- " n[i] " (" s[n[i]] ")"}' "$tmp/res" > "$tmp/differ"
    [ -s "$tmp/differ" ] && { echo; echo "## $(L differ)"; echo; cat "$tmp/differ"; }
    [ -s "$tmp/warn" ] && { echo; echo "## $(L warnings)"; echo; awk '!s[$0]++ {print "- `" $0 "`"}' "$tmp/warn"; }
    tr -d '\r' < "$work/$test" | grep -E '^[ 	]*\*?[ 	]*[a-z-]+[ 	]*:[ 	]*found[ 	]' | sed 's/^[ 	*]*//; s/:[ 	]*found[ 	]*/: /; s/^/- /' > "$tmp/found"
    [ -s "$tmp/found" ] && { echo; echo "## $(L suspects)"; echo; cat "$tmp/found"; }
    printf '%s\n' "$names" | grep '^current_' | sed 's/^/- /' > "$tmp/cur"; [ -s "$tmp/cur" ] && { echo; echo "## $(L current)"; echo; cat "$tmp/cur"; }
    [ -s "$tmp/sv" ] && { echo; echo "## $(L survivors)"; echo; cat "$tmp/sv"; }
} > "$report"
echo "report: $report"
exit $bad
