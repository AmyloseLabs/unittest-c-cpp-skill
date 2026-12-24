# Checks that test files answer the checklist and give the basis of every expected value.
# Rules: references/checklist.md, items: checklist.txt.  SPDX: MIT-0
#   powershell -NoProfile -ExecutionPolicy Bypass -File check_tests.ps1 [-Root project-folder] test_file...
# Exit code: 0 no problems, 1 problems, 2 usage. Same rules as check_tests.sh; keep both alike.
param([string]$Root = '.', [Parameter(ValueFromRemainingArguments = $true)][string[]]$Files)
if (-not $Files -or -not (Test-Path -LiteralPath $Root -PathType Container)) { [Console]::Error.WriteLine('usage: check_tests.ps1 [-Root project-folder] test_file...'); exit 2 }
$script:problems = 0; $total = 0; $current = 0; $count = 0; $guess = 0; $conflict = 0
# bytes as characters, so that the encoding of the files does not matter
function Read-Lines([string]$p) {
    $l = @([IO.File]::ReadAllText((Get-Item -LiteralPath $p).FullName, [Text.Encoding]::GetEncoding(28591)) -split "`n" | ForEach-Object { $_ -replace "`r$", '' })
    if ($l.Count -gt 1 -and $l[-1] -eq '') { $l[0..($l.Count - 2)] } else { $l }
}
function Write-Bytes([string]$s) { $o = [Console]::OpenStandardOutput(); $b = [Text.Encoding]::GetEncoding(28591).GetBytes("$s`n"); $o.Write($b, 0, $b.Length); $o.Flush() }
function Bad([string]$m) { Write-Bytes "${name}: $m"; $script:problems++ }
function Squeeze([string]$s) { ($s -replace '[ \t]+', ' ').Trim() }
$items = @(Read-Lines (Join-Path $PSScriptRoot 'checklist.txt') | Where-Object { $_ -and $_ -notmatch '^#' } | ForEach-Object { $p = $_.IndexOf(' '); [pscustomobject]@{ Id = $_.Substring(0, $p); Rule = $_.Substring($p + 1) } })
function Test-Quote([string]$b, [string]$who, [bool]$wantComment) {
    if ($b -notmatch '^([^"]+):(\d+)[ \t]+"([^"]*)"') { return }
    $file = $Matches[1].Trim() -replace '\\', '/'; $no = [int]$Matches[2]; $q = Squeeze $Matches[3]
    if ($q.Length -lt 4) { Bad "${who}: the quoted words are too short"; return }
    $path = Join-Path $Root $file
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { Bad "${who}: file not found: $file"; return }
    $k = 0; $any = $false; $code = $null
    foreach ($l in Read-Lines $path) { $k++; if ((Squeeze $l).Contains($q)) { $any = $true; if ($k -ge $no - 3 -and $k -le $no + 3) { $code = $l } } }
    if (-not $any) { Bad "${who}: `"$q`" is not in $file"; return }
    if ($null -eq $code) { Bad "${who}: `"$q`" is in $file, but not at line $no"; return }
    $isTarget = @($targets | Where-Object { $file -ceq $_ -or $_.EndsWith("/$file", [StringComparison]::Ordinal) }).Count
    if ($wantComment -and $isTarget -and $code -notmatch '//|/\*|^[ \t]*\*|\*/') {
        Bad "${who}: code of the target is not a basis; quote a comment, header or caller, or name the test current_"
    }
}
# which conditional items does the source of the target ask for?
function Find-Signs([string]$file) {
    $path = Join-Path $Root $file; $k = 0; $inside = $false
    if (-not (Test-Path -LiteralPath $path -PathType Leaf)) { Bad "target not found: $file"; return }
    foreach ($l in Read-Lines $path) {
        $k++; $l = $l -replace '"([^"\\]|\\.)*"', '""'
        if ($inside) { if ($l -match '\*/') { $l = $l -replace '^.*\*/', ''; $inside = $false } else { continue } }
        while ($l -match '/[*/]') {          # whichever comment starts first
            $p = $l.IndexOf($Matches[0]); $rest = $l.Substring($p + 2); $l = $l.Substring(0, $p)
            if ($Matches[0] -eq '//') { break }
            $p = $rest.IndexOf('*/'); if ($p -lt 0) { $inside = $true; break }
            $l = $l + ' ' + $rest.Substring($p + 2)
        }
        $l = $l.ToLowerInvariant()
        # stream output and nested templates are not shifts
        if ($l -match '(^|[^a-z])(cout|cerr|clog|endl|o?ss|ofs)([^a-z]|$)|""') { $l = $l -replace '<<|>>', ' ' }
        $l = $l -replace '<[a-z0-9_:, *]*<[a-z0-9_:, *]*>>', ' '
        foreach ($i in $items) { if ($i.Rule -ne 'always' -and -not $need.ContainsKey($i.Id) -and $l -cmatch $i.Rule) { $need[$i.Id] = "${file}:$k" } }
    }
}
# UT_TRUE(1), UT_EQ_INT(x, x)
function Test-AlwaysTrue([string]$l) {
    if ($l -cmatch 'UT_(TRUE|REQUIRE)\([ \t]*(1|true|!0)[ \t]*\)|UT_FALSE\([ \t]*(0|false)[ \t]*\)') { return $true }
    foreach ($m in [regex]::Matches($l, 'UT_(?:EQ_INT|EQ_HEX|EQ_STR|NEAR|EQ_MEM)\(([^,()]*),([^,()]*)[,)]')) { if ($m.Groups[1].Value.Trim() -ceq $m.Groups[2].Value.Trim()) { return $true } }
    return $false
}
foreach ($f in $Files) {
    if (-not (Test-Path -LiteralPath $f -PathType Leaf)) { [Console]::Error.WriteLine("no such file: $f"); exit 2 }
    $name = $f; $count++
    $seen = $false; $inlist = $false; $targets = @(); $pending = ''; $cur = ''
    $ans = New-Object Collections.Hashtable; $run = New-Object Collections.Hashtable; $basis = New-Object Collections.Hashtable
    $checks = New-Object Collections.Hashtable; $need = New-Object Collections.Hashtable; $uses = New-Object Collections.Hashtable
    $tests = @()
    foreach ($line in Read-Lines $f) {
        if ($line -cmatch 'UT-CHECKLIST') { $seen = $true; $inlist = $true; continue }
        if ($inlist) {
            $stop = $line -match '\*/'
            $l = ($line -replace '^[ \t]*(\*/|\*|//)?[ \t]*', '') -replace '[ \t]*\*/.*$', ''
            if ($l -cmatch '^([a-z-]+)[ \t]*:[ \t]*(.*)$') {
                $k = $Matches[1]; $v = $Matches[2].Trim()
                if ($k -eq 'target') { $targets += $v -replace '\\', '/' }
                elseif ($k -eq 'survivor') { if ($v -notmatch '^[^ \t]+:\d+[ \t]+.{12}') { Bad 'survivor: write file:line and the reason' } }
                else { $ans[$k] = $v }
            }
            if ($stop) { $inlist = $false }
            continue
        }
        if ($line -cmatch 'basis:[ \t]*(.*)$') { $pending = ($Matches[1] -replace '[ \t]*\*/.*$', '').Trim() }
        $l = $line
        if ($l -notmatch '^[ \t]*#' -and $l -cmatch 'UT_TEST\([ \t]*([A-Za-z0-9_]+)[ \t]*\)') {
            $cur = $Matches[1]; $tests += $cur; $basis[$cur] = $pending; $pending = ''
            $l = $l.Substring($l.IndexOf($Matches[0]) + $Matches[0].Length)
        }
        if ($l -cmatch '^[ \t]*(static[ \t]+)?int[ \t]+main[ \t]*\(') { $cur = '' }
        if ($cur -and $l -cmatch 'UT_(TRUE|FALSE|EQ_|NEAR|REQUIRE|ABI_OK|THROWS|NO_THROW|SKIP)|[A-Za-z0-9_]*(check|expect|assert|verify)[A-Za-z0-9_]*[ \t]*\(') { $checks[$cur] = $true }
        if ($cur -and (Test-AlwaysTrue $l)) { Bad "${cur}: this check can never fail: $($l.Trim())" }
        foreach ($m in [regex]::Matches($l, '(?:UT_)?RUN\([ \t]*([A-Za-z0-9_]+)[ \t]*\)')) { $run[$m.Groups[1].Value] = $true }
    }
    if (-not $seen) { Bad 'no UT-CHECKLIST block' }
    else {
        if (-not $targets) { Bad 'no target line' }
        foreach ($t in $targets) { Find-Signs $t }
        foreach ($i in $items) {
            $k = $i.Id; $asked = $need.ContainsKey($k)
            if ($i.Rule -ne 'always' -and -not $asked -and -not $ans.ContainsKey($k)) { continue }
            if (-not $ans.ContainsKey($k)) { Bad "checklist item missing: $k$(if ($asked) { " (see $($need[$k]))" })"; continue }
            $v = $ans[$k]
            if ($v -cmatch '^test[ \t]+(.*)$') {
                foreach ($n in $Matches[1] -split '[ \t]*,[ \t]*') {
                    $n = $n.Trim()
                    if (-not $run.ContainsKey($n)) { Bad "${k}: no UT_RUN($n)" }
                    $uses[$n] = 1 + $uses[$n]; if ($uses[$n] -eq 5) { Bad "${n}: named for more than 4 items; write tests of their own" }
                }
            }
            elseif ($asked -and $v -cmatch '^none[ \t]+(.*)$') {
                $v = $Matches[1]
                if ($v -notmatch '^[^"]+:\d+[ \t]+"[^"]*"[ \t]*([^ \t].*)$') { Bad "${k}: the source shows signs of it at $($need[$k]); answer with test, or none file:line `"words`" reason" }
                else { $why = $Matches[1]; Test-Quote $v $k $false; if ($why.Length -lt 12) { Bad "${k}: give the reason, a fact seen in the code" } }
            }
            elseif ($v -cmatch '^(none|found)[ \t]+(.*)$') {
                $v = $Matches[2]; if ($v -match '^[^" \t]+:\d+[ \t]+"[^"]*"') { Test-Quote $v $k $false }
                if ($v.Length -lt 12) { Bad "${k}: give the reason, a fact seen in the code" } }
            else { Bad "${k}: answer with test, none or found" }
        }
    }
    foreach ($t in $tests) {
        $b = $basis[$t]
        if (-not $run.ContainsKey($t)) { Bad "${t}: never run, UT_RUN is missing" }
        if (-not $checks.ContainsKey($t)) { Bad "${t}: contains no check" }
        if (-not $b) { Bad "${t}: no basis line above UT_TEST" }
        elseif ($b -cmatch '^none[ \t]*(.*)$') {
            $why = $Matches[1]; if ($t -cnotmatch '^current_') { Bad "${t}: without a basis the name must start with current_" }
            if ($why.Length -lt 12) { Bad "${t}: say why the intent cannot even be guessed, or use guess" }
        }
        elseif ($b -cmatch '^guess(?:[ \t]+(.*))?$') {
            $guess++; $v = "$($Matches[1])"; if ($v -cnotmatch '^(high|low)[ \t]') { Bad "${t}: say how sure the guess is: guess high ... or guess low ..." }
            if (($v -creplace '^(high|low)[ \t]+', '').Length -lt 24) { Bad "${t}: write the guessed intent and what it is guessed from" }
        }
        elseif ($b -cmatch '^conflict(?:[ \t]+(.*))?$') {
            $conflict++; $v = "$($Matches[1])"
            if ($v -notmatch '^[^"]+:\d+[ \t]+"[^"]*"[ \t]*([^ \t].*)$') { Bad "${t}: conflict must be file:line `"words`" and what speaks against them" }
            else { $why = $Matches[1]; Test-Quote $v $t $true; if ($why.Length -lt 12) { Bad "${t}: write what speaks against the quoted words" } }
        }
        elseif ($b -cmatch '^(user|standard)[ \t]+\S') { }
        elseif ($b -match '^[^"]+:\d+[ \t]+".*"') { Test-Quote $b $t $true }
        else { Bad "${t}: basis must be file:line `"words`", user ..., standard ..., guess ..., conflict ... or none" }
        if ($t -cmatch '^current_') { $current++ }
    }
    if (-not $tests) { Bad 'no UT_TEST found' }
    $total += $tests.Count
}
Write-Bytes "CHECK_SUMMARY files=$count tests=$total guess=$guess conflict=$conflict current=$current problems=$($script:problems)"
if ($script:problems) { exit 1 } else { exit 0 }
