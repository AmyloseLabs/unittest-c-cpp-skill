#!/bin/sh
# Checks that test files answer the checklist and give the basis of every expected value.
# Rules: references/checklist.md, items: checklist.txt.  SPDX: MIT-0
#   sh check_tests.sh [-r project-folder] test_file...
# Exit code: 0 no problems, 1 problems, 2 usage. Same rules as check_tests.ps1; keep both alike.
root=.
[ "$1" = "-r" ] && { root=$2; shift 2; }
[ $# -gt 0 ] && [ -d "$root" ] || { echo "usage: check_tests.sh [-r project-folder] test_file..." >&2; exit 2; }
for f in "$@"; do [ -f "$f" ] || { echo "no such file: $f" >&2; exit 2; }; done
LC_ALL=C awk -v root="$root" -v list="$(dirname "$0")/checklist.txt" '
function bad(m) { print name ": " m; problems++ }
function trim(s) { gsub(/^[ \t]+|[ \t]+$/, "", s); return s }
function squeeze(s) { gsub(/[ \t]+/, " ", s); return trim(s) }
function istarget(file,   i) {
    for (i = 1; i <= ntargets; i++) if (file == targets[i] || substr(targets[i], length(targets[i]) - length(file)) == "/" file) return 1
    return 0
}
# b: file:line "words of that line"; wantcomment: code of the target does not count
function quoted(b, who, wantcomment,   p, file, no, q, path, l, k, near, code, any) {
    p = index(b, "\""); q = substr(b, p + 1); sub(/".*$/, "", q); q = squeeze(q)
    file = trim(substr(b, 1, p - 1)); no = file; sub(/^.*:/, "", no); sub(/:[0-9]+$/, "", file); gsub(/\\/, "/", file)
    if (length(q) < 4) { bad(who ": the quoted words are too short"); return }
    path = root "/" file; k = 0; near = 0; any = 0
    while ((getline l < path) > 0) {
        k++; sub(/\r$/, "", l)
        if (index(squeeze(l), q)) { any = 1; if (k >= no - 3 && k <= no + 3) { near = 1; code = l } }
    }
    close(path)
    if (!k) { bad(who ": file not found: " file); return }
    if (!any) { bad(who ": \"" q "\" is not in " file); return }
    if (!near) { bad(who ": \"" q "\" is in " file ", but not at line " no); return }
    if (wantcomment && istarget(file) && code !~ /\/\/|\/\*|^[ \t]*\*|\*\//)
        bad(who ": code of the target is not a basis; quote a comment, header or caller, or name the test current_")
}
# which conditional items does the source of the target ask for?
function scan(file,   l, k, i, inside, path, rest, p) {
    path = root "/" file; k = 0; inside = 0
    while ((getline l < path) > 0) {
        k++; sub(/\r$/, "", l)
        gsub(/"([^"\\]|\\.)*"/, "\"\"", l)
        if (inside) { if (l ~ /\*\//) { sub(/^.*\*\//, "", l); inside = 0 } else continue }
        while (match(l, /\/[*\/]/)) {       # whichever comment starts first
            if (substr(l, RSTART, 2) == "//") { l = substr(l, 1, RSTART - 1); break }
            rest = substr(l, RSTART + 2); l = substr(l, 1, RSTART - 1); p = index(rest, "*/")
            if (!p) { inside = 1; break }
            l = l " " substr(rest, p + 2)
        }
        l = tolower(l)
        # stream output and nested templates are not shifts
        if (l ~ /(^|[^a-z])(cout|cerr|clog|endl|o?ss|ofs)([^a-z]|$)|""/) gsub(/<<|>>/, " ", l)
        gsub(/<[a-z0-9_:, *]*<[a-z0-9_:, *]*>>/, " ", l)
        for (i = 1; i <= nitems; i++) if (rule[i] != "always" && !(items[i] in need) && l ~ rule[i]) need[items[i]] = file ":" k
    }
    close(path)
    if (!k) bad("target not found: " file)
}
function finish(   i, a, m, k, t, w, uses) {
    if (name == "") return
    if (!seen) bad("no UT-CHECKLIST block")
    else {
        if (!ntargets) bad("no target line")
        for (i = 1; i <= ntargets; i++) scan(targets[i])
        split("", uses)
        for (i = 1; i <= nitems; i++) {
            k = items[i]
            if (rule[i] != "always" && !(k in need) && !(k in ans)) continue
            if (!(k in ans)) { bad("checklist item missing: " k (k in need ? " (see " need[k] ")" : "")); continue }
            t = ans[k]
            if (t ~ /^test[ \t]/) {
                sub(/^test[ \t]+/, "", t); m = split(t, a, /[ \t]*,[ \t]*/)
                for (w = 1; w <= m; w++) {
                    if (!(trim(a[w]) in run)) bad(k ": no UT_RUN(" trim(a[w]) ")")
                    if (++uses[trim(a[w])] == 5) bad(trim(a[w]) ": named for more than 4 items; write tests of their own")
                }
            }
            else if (t ~ /^none[ \t]/ && rule[i] != "always" && k in need) {
                sub(/^none[ \t]+/, "", t)
                if (t !~ /^[^"]+:[0-9]+[ \t]+"[^"]*"[ \t]*[^ \t]/) bad(k ": the source shows signs of it at " need[k] "; answer with test, or none file:line \"words\" reason")
                else { quoted(t, k, 0); sub(/^[^"]*"[^"]*"[ \t]*/, "", t); if (length(t) < 12) bad(k ": give the reason, a fact seen in the code") }
            }
            else if (t ~ /^(none|found)[ \t]/) {
                sub(/^[a-z]+[ \t]+/, "", t)
                if (t ~ /^[^" \t]+:[0-9]+[ \t]+"[^"]*"/) quoted(t, k, 0)
                if (length(t) < 12) bad(k ": give the reason, a fact seen in the code")
            }
            else bad(k ": answer with test, none or found")
        }
    }
    for (i = 1; i <= ntests; i++) {
        t = test[i]
        if (!(t in run)) bad(t ": never run, UT_RUN is missing")
        if (!(t in checks)) bad(t ": contains no check")
        if (basis[t] == "") bad(t ": no basis line above UT_TEST")
        else if (basis[t] ~ /^none/) {
            if (t !~ /^current_/) bad(t ": without a basis the name must start with current_")
            m = basis[t]; sub(/^none[ \t]*/, "", m); if (length(m) < 12) bad(t ": say why the intent cannot even be guessed, or use guess")
        }
        else if (basis[t] ~ /^guess([ \t]|$)/) {
            guess++; m = basis[t]; sub(/^guess[ \t]*/, "", m)
            if (m !~ /^(high|low)[ \t]/) bad(t ": say how sure the guess is: guess high ... or guess low ...")
            sub(/^(high|low)[ \t]+/, "", m); if (length(m) < 24) bad(t ": write the guessed intent and what it is guessed from")
        }
        else if (basis[t] ~ /^conflict([ \t]|$)/) {
            conflict++; m = basis[t]; sub(/^conflict[ \t]*/, "", m)
            if (m !~ /^[^"]+:[0-9]+[ \t]+"[^"]*"[ \t]*[^ \t]/) bad(t ": conflict must be file:line \"words\" and what speaks against them")
            else { quoted(m, t, 1); sub(/^[^"]*"[^"]*"[ \t]*/, "", m); if (length(m) < 12) bad(t ": write what speaks against the quoted words") }
        }
        else if (basis[t] ~ /^(user|standard)[ \t]+[^ \t]/) { }
        else if (basis[t] ~ /^[^"]+:[0-9]+[ \t]+".*"/) quoted(basis[t], t, 1)
        else bad(t ": basis must be file:line \"words\", user ..., standard ..., guess ..., conflict ... or none")
        if (t ~ /^current_/) current++
    }
    if (!ntests) bad("no UT_TEST found")
    total += ntests; files++
}
# UT_TRUE(1), UT_EQ_INT(x, x)
function always_true(l,   a, p) {
    if (l ~ /UT_(TRUE|REQUIRE)\([ \t]*(1|true|!0)[ \t]*\)|UT_FALSE\([ \t]*(0|false)[ \t]*\)/) return 1
    while (match(l, /UT_(EQ_INT|EQ_HEX|EQ_STR|NEAR|EQ_MEM)\([^,()]*,[^,()]*[,)]/)) {
        a = substr(l, RSTART, RLENGTH); l = substr(l, RSTART + RLENGTH); sub(/^[^(]*\(/, "", a); sub(/[,)]$/, "", a); p = index(a, ",")
        if (trim(substr(a, 1, p - 1)) == trim(substr(a, p + 1))) return 1
    }
    return 0
}
BEGIN {
    while ((getline l < list) > 0) { sub(/\r$/, "", l); if (l != "" && l !~ /^#/) { p = index(l, " "); items[++nitems] = substr(l, 1, p - 1); rule[nitems] = substr(l, p + 1) } }
    if (!nitems) { print "cannot read " list; broken = 1; exit 2 }
}
FNR == 1 {
    finish(); name = FILENAME; seen = inlist = ntests = ntargets = 0; pending = ""; cur = ""
    split("", ans); split("", run); split("", test); split("", basis); split("", checks); split("", targets); split("", need)
}
{ sub(/\r$/, "") }
/UT-CHECKLIST/ { seen = inlist = 1; next }
inlist {
    l = $0; sub(/^[ \t]*(\*\/|\*|\/\/)?[ \t]*/, "", l); stop = $0 ~ /\*\//; sub(/[ \t]*\*\/.*$/, "", l)
    if (l ~ /^[a-z-]+[ \t]*:/) {
        k = l; sub(/[ \t]*:.*$/, "", k); v = l; sub(/^[a-z-]+[ \t]*:[ \t]*/, "", v); v = trim(v)
        if (k == "target") { gsub(/\\/, "/", v); targets[++ntargets] = v }
        else if (k == "survivor") { if (v !~ /^[^ \t]+:[0-9]+[ \t]+............/) bad("survivor: write file:line and the reason") }
        else ans[k] = v
    }
    if (stop) inlist = 0
    next
}
/basis:/ { pending = $0; sub(/^.*basis:[ \t]*/, "", pending); sub(/[ \t]*\*\/.*$/, "", pending); pending = trim(pending) }
{
    l = $0
    if (l !~ /^[ \t]*#/ && match(l, /UT_TEST\([ \t]*[A-Za-z0-9_]+[ \t]*\)/)) {
        cur = substr(l, RSTART + 8, RLENGTH - 9); cur = trim(cur); test[++ntests] = cur; basis[cur] = pending; pending = ""
        l = substr(l, RSTART + RLENGTH)
    }
    if (l ~ /^[ \t]*(static[ \t]+)?int[ \t]+main[ \t]*\(/) cur = ""
    if (cur != "" && l ~ /UT_(TRUE|FALSE|EQ_|NEAR|REQUIRE|ABI_OK|THROWS|NO_THROW|SKIP)|[A-Za-z0-9_]*(check|expect|assert|verify)[A-Za-z0-9_]*[ \t]*\(/) checks[cur] = 1
    if (cur != "" && always_true(l)) bad(cur ": this check can never fail: " trim(l))
    while (match(l, /(UT_)?RUN\([ \t]*[A-Za-z0-9_]+[ \t]*\)/)) {
        r = substr(l, RSTART, RLENGTH); sub(/^[A-Z_]*\(/, "", r); sub(/\)$/, "", r); run[trim(r)] = 1; l = substr(l, RSTART + RLENGTH)
    }
}
END { if (broken) exit 2; finish(); print "CHECK_SUMMARY files=" files + 0 " tests=" total + 0 " guess=" guess + 0 " conflict=" conflict + 0 " current=" current + 0 " problems=" problems + 0; exit problems > 0 }
' "$@"
