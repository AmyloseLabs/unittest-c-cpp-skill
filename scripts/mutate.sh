#!/bin/sh
# Puts small faults into a copy of the product source, one at a time, and reports the ones
# the tests do not notice. The project itself is never changed.  SPDX: MIT-0
#   sh mutate.sh -r project -t src/file.c -c "build and run command" [-n 16] [-l 10-80,95-120] [-j 4] [-s seconds]
# The command runs in the project folder. -l: only these lines of the target. Faults: mutations.txt
# Exit code: 0 every fault was noticed, 1 some survived, 2 usage or the command does not work.
root=; target=; cmd=; max=16; lines=; jobs=4; limit=120
while getopts r:t:c:n:l:j:s: o; do
    case $o in r) root=$OPTARG;; t) target=$OPTARG;; c) cmd=$OPTARG;; n) max=$OPTARG;; l) lines=$OPTARG;; j) jobs=$OPTARG;; s) limit=$OPTARG;; *) exit 2;; esac
done
rules=$(cd "$(dirname "$0")" && pwd)/mutations.txt
[ -n "$cmd" ] && [ -f "$root/$target" ] && [ -f "$rules" ] || { echo 'usage: mutate.sh -r project -t src/file.c -c "build and run command" [-n 16] [-l 10-80] [-j 4]' >&2; exit 2; }
tmp=$(mktemp -d "${TMPDIR:-/tmp}/ut-mutate.XXXXXX") || exit 2
trap 'rm -rf "$tmp"' EXIT
if command -v timeout >/dev/null 2>&1; then lim() { timeout -k 5 "$@"; } else lim() { shift; "$@"; }; fi

# --- candidates: rank in its kind, line, kind, new text of the line
LC_ALL=C awk -v rules="$rules" -v only="$lines" '
function wanted(n,   i, a, m, r) {
    if (only == "") return 1
    m = split(only, a, ",")
    for (i = 1; i <= m; i++) { split(a[i], r, "-"); if (n >= r[1] + 0 && n <= (r[2] == "" ? r[1] : r[2]) + 0) return 1 }
    return 0
}
# same length, but comments and strings are blank
function blank(s,   i, c, d, out, q) {
    out = ""; q = ""
    for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1); d = substr(s, i, 2)
        if (inside) { if (d == "*/") { inside = 0; out = out "  "; i++ } else out = out " "; continue }
        if (q != "") { if (c == "\\") { out = out "  "; i++ } else { if (c == q) q = ""; out = out " " }; continue }
        if (d == "/*") { inside = 1; out = out "  "; i++; continue }
        if (d == "//") { while (i++ <= length(s)) out = out " "; break }
        if (c == "\"" || c == "\047") { q = c; out = out " "; continue }
        out = out c
    }
    return out
}
BEGIN { FS = "\t"; while ((getline l < rules) > 0) { sub(/\r$/, "", l); if (l !~ /^#/ && split(l, a, "\t") >= 4) { nr++; kind[nr] = a[1]; re[nr] = a[2]; from[nr] = a[3]; to[nr] = a[4] } } }
{
    cr = sub(/\r$/, "") ? "\r" : ""; b = blank($0)
    if (b ~ /^[ \t]*#/ || b ~ /^[ \t]*$/ || cont || !wanted(FNR)) { cont = b ~ /^[ \t]*#.*\\$/ || (cont && b ~ /\\$/); next }
    if (b ~ /(static_assert|LOG[A-Z]?|printf|assert) *\(/ || b ~ /^[ \t]*(using|typedef|template|extern|class|namespace)[ \t]/) next
    for (i = 1; i <= nr; i++) if (match(b, re[i])) {
        s = RSTART; n = RLENGTH; part = substr($0, s, n)
        if (from[i] == "@line") { ind = $0; sub(/[^ \t].*$/, "", ind); new = ind to[i] }
        else {
            if (from[i] == "@num") { if (!match(part, /0x[0-9a-fA-F]+[uUlL]*|[1-9][0-9]*[uUlL]*/)) continue; f = substr(part, RSTART, RLENGTH); p = RSTART; r = "(" f " + 1)" }
            else { f = from[i]; r = to[i]; p = index(part, f); if (!p) continue }
            new = substr($0, 1, s - 1) substr(part, 1, p - 1) r substr(part, p + length(f)) substr($0, s + n)
        }
        if (new != $0) printf "%d\t%d\t%s\t%s%s\n", ++rank[kind[i]], FNR, kind[i], new, cr
    }
}' "$root/$target" > "$tmp/every"
sort -s -t "$(printf '\t')" -k1,1n -k2,2n "$tmp/every" | head -n "$max" > "$tmp/list"
total=$(wc -l < "$tmp/list"); [ "$total" -gt 0 ] || { echo "no place for a fault found in $target" >&2; exit 2; }
[ "$jobs" -gt "$total" ] && jobs=$total

# --- one copy of the project for each worker
copy() { mkdir "$1" && (cd "$root" && tar cf - --exclude=.git --exclude=build --exclude=ut-out --exclude=.svn . 2>/dev/null) | (cd "$1" && tar xf -); }
run() { (cd "$1" && lim "$limit" sh -c "$cmd") > "$2" 2>&1 </dev/null; echo "exit $?" >> "$2"; }
# what the tests said. Only whole result lines: CTest repeats "UT_SUMMARY" in a text with times.
# Sorted, because tests may run at the same time.
# With detail=1 also the values of failed checks: a test that fails already can still
# notice a fault by a different value.
detail=1
said() {
    tr -d '\r' < "$1" | LC_ALL=C grep -aE '^(RUN  |PASS |FAIL |SKIP |UT_SUMMARY tests=|\[  FAILED  \] [A-Za-z0-9_./]+$|exit |  FAILED )' |
        LC_ALL=C sed 's/^  FAILED .*[\/\\]\([^\/\\]*:[0-9]*: \)/  FAILED \1/' | if [ $detail = 1 ]; then cat; else grep -v '^  FAILED '; fi | LC_ALL=C sort
}
copy "$tmp/w1"; run "$tmp/w1" "$tmp/base"; said "$tmp/base" > "$tmp/base.s"
grep -qE 'UT_SUMMARY|^exit 0$' "$tmp/base.s" || { echo "the command does not work on the unchanged source:" >&2; tail -n 15 "$tmp/base" >&2; exit 2; }
# a result that changes by itself would look like a noticed fault
run "$tmp/w1" "$tmp/again"; said "$tmp/again" > "$tmp/again.s"
cmp -s "$tmp/base.s" "$tmp/again.s" || { detail=0; said "$tmp/base" > "$tmp/base.s"; said "$tmp/again" > "$tmp/again.s"; }
cmp -s "$tmp/base.s" "$tmp/again.s" || { echo "the tests give different results on the same source; fix that first:" >&2; diff "$tmp/base.s" "$tmp/again.s" >&2; exit 2; }
work() {
    [ -d "$tmp/w$1" ] || copy "$tmp/w$1"
    n=0; f=$tmp/w$1/$target
    while IFS= read -r l; do
        n=$((n + 1)); [ $((n % jobs)) = $(($1 % jobs)) ] || continue
        line=$(printf '%s\n' "$l" | cut -f2); kind=$(printf '%s\n' "$l" | cut -f3)
        printf '%s\n' "$l" | cut -f4- > "$tmp/new$1"
        LC_ALL=C awk -v n="$line" -v new="$tmp/new$1" 'NR == n { getline < new } { print }' "$root/$target" > "$f"
        run "$tmp/w$1" "$tmp/out$n"; said "$tmp/out$n" > "$tmp/out$n.s"
        if cmp -s "$tmp/base.s" "$tmp/out$n.s"; then r=SURVIVED
        elif ! grep -q UT_SUMMARY "$tmp/out$n.s" && grep -qaE 'error( C[0-9]+)?:|undefined reference|LNK[0-9]' "$tmp/out$n"; then r=NOT-BUILT
        else r=noticed; fi
        printf '%s\t%s\t%s\t%s\n' "$r" "$target:$line" "$kind" "$(sed 's/^[ 	]*//' "$tmp/new$1" | tr -d '\r')" > "$tmp/res$n"
    done < "$tmp/list"
}
i=1; while [ $i -le "$jobs" ]; do work $i & i=$((i + 1)); done; wait
i=1; while [ $i -le "$total" ]; do cat "$tmp/res$i"; i=$((i + 1)); done > "$tmp/all"
cat "$tmp/all"
c() { grep -c "^$1" "$tmp/all"; }
echo "MUTATE_SUMMARY target=$target tried=$(($(c noticed) + $(c SURVIVED))) noticed=$(c noticed) survived=$(c SURVIVED) not-built=$(c NOT-BUILT) possible=$(($(wc -l < "$tmp/every")))"
[ "$(c SURVIVED)" = 0 ] && [ "$(c noticed)" -gt 0 ]
