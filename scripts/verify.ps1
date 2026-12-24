# Builds and runs one test file with two optimization levels, checks the checklist, tries small
# faults and writes everything to UT-REPORT-<x>.md (<x> from test_<x>.c). The one command to finish a unit test.  SPDX: MIT-0
#   powershell -NoProfile -ExecutionPolicy Bypass -File verify.ps1 -Root project -Dir tests/unit
#     -Test test_x.c -Target src/x.c -Build "gcc {opt} -g -Wall -Wextra -Iut -I../../src test_x.c ../../src/x.c -o {exe}"
#     [-Setup "C:\...\vcvars64.bat"] [-Opts "-O0,-O2"] [-Lines 10-80] [-Max 16] [-Timeout 30] [-NoFaults]
# -Build runs in -Dir. {opt}: optimization, {exe}: program name. -Setup runs before building and running.
# findings-<x>.md (or findings.md) next to the test file, written by the author, is copied into the report.
# Exit code: 0 all passed, checklist complete, every fault noticed or explained; 1 otherwise; 2 usage error.
# Same report as verify.sh; keep both alike.
param([string]$Root = '.', [string]$Dir = 'tests/unit', [string]$Test, [string]$Target, [string]$Build, [string]$Setup = '',
    [string]$Opts = '-O0,-O2', [string[]]$Lines = @(), [int]$Max = 16, [int]$Timeout = 30, [switch]$NoFaults)
# No error windows: programs started from here inherit this. It also covers the "DLL not found"
# window, which appears before a program can turn it off itself. Not fatal where it is blocked.
try { Add-Type -Namespace Ut -Name Native -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetErrorMode(uint mode);' -ErrorAction Stop; [void][Ut.Native]::SetErrorMode(0x8003) } catch { }
function Stop-Usage([string]$m) { [Console]::Error.WriteLine("verify: $m"); exit 2 }
if (-not $Test -or -not $Target -or -not $Build) { Stop-Usage '-Test, -Target and -Build are needed' }
$work = Join-Path $Root $Dir
foreach ($p in (Join-Path $work $Test), (Join-Path $Root $Target)) { if (-not (Test-Path -LiteralPath $p -PathType Leaf)) { Stop-Usage "not found: $p" } }
$work = (Get-Item -LiteralPath $work).FullName; $rootFull = (Get-Item -LiteralPath $Root).FullName
$utf8 = New-Object Text.UTF8Encoding $false
$Label = @{}; foreach ($l in [IO.File]::ReadAllLines((Join-Path $PSScriptRoot 'report-labels.txt'), $utf8)) { $i = $l.IndexOf('='); if ($i -gt 0) { $Label[$l.Substring(0, $i)] = $l.Substring($i + 1) } }
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('ut-verify-' + [guid]::NewGuid().ToString('N')); [void](New-Item -ItemType Directory $tmp)
if ($Setup -and (Test-Path -LiteralPath $Setup.Trim('"'))) { $Setup = "call `"$($Setup.Trim('"'))`"" }     # a path alone is enough
$exe = "ut_verify_$PID.exe"
$short = [IO.Path]::GetFileNameWithoutExtension($Test) -creplace '^test_', ''; $report = Join-Path $work "UT-REPORT-$short.md"
$ff = Join-Path $work "findings-$short.md"; if (-not (Test-Path -LiteralPath $ff)) { $ff = Join-Path $work 'findings.md' }
$prefix = if ($Setup) { "$Setup >nul 2>nul`r`n" } else { '' }
function Invoke-Line([string]$line, [int]$sec) {
    [IO.File]::WriteAllText("$tmp\c.bat", "@echo off`r`ncd /d `"$work`"`r`n$prefix$line`r`n", [Text.Encoding]::Default)
    $si = New-Object Diagnostics.ProcessStartInfo "$env:SystemRoot\System32\cmd.exe", "/d /c `"`"$tmp\c.bat`" >`"$tmp\c.out`" 2>&1 <nul`""
    $si.UseShellExecute = $false; $si.CreateNoWindow = $true; $si.EnvironmentVariables['VSCMD_SKIP_SENDTELEMETRY'] = '1'
    $p = [Diagnostics.Process]::Start($si); $code = 124
    if ($p.WaitForExit($sec * 1000)) { $code = $p.ExitCode } else { & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $p.Id >$null 2>$null; [void]$p.WaitForExit(5000) }
    $s = New-Object IO.FileStream "$tmp\c.out", ([IO.FileMode]::Open), ([IO.FileAccess]::Read), ([IO.FileShare]'ReadWrite, Delete')
    $r = New-Object IO.StreamReader $s, $utf8; try { $t = $r.ReadToEnd() } finally { $r.Dispose() }
    @{ Code = $code; Lines = @($t -split "`r?`n") }
}
function Get-Reason([int]$c) { switch ($c) { -1073741819 { $Label.c5; break } 139 { $Label.c5; break } -1073741795 { $Label.c1d; break } 132 { $Label.c1d; break } -1073740791 { $Label.c409; break } 134 { $Label.c409; break } -1073741515 { $Label.c135; break } -1073741511 { $Label.c135; break } -1073741701 { $Label.c135; break } 124 { $Label.timeout; break } default { "$($Label.other) ($c)" } } }
$names = @([regex]::Matches([IO.File]::ReadAllText((Join-Path $work $Test)), 'UT_RUN\([ \t]*([A-Za-z0-9_]+)[ \t]*\)') | ForEach-Object { $_.Groups[1].Value } | Select-Object -Unique)
$basis = @{}; $b = ''; foreach ($l in [IO.File]::ReadAllLines((Join-Path $work $Test), $utf8)) { if ($l -cmatch 'basis:[ \t]*(.*)$') { $b = ($Matches[1] -replace '[ \t]*\*/.*$', '').Trim() }; if ($l -notmatch '^[ \t]*#' -and $l -cmatch 'UT_TEST\([ \t]*([A-Za-z0-9_]+)') { $basis[$Matches[1]] = $b; $b = '' } }
$optList = @($Opts -split ','); $res = @{}; $warn = @(); $bad = $false; $sum = @()
$leaf = [regex]::Escape((Split-Path $Target -Leaf))
try {
    foreach ($o in $optList) {
        Remove-Item -LiteralPath "$work\$exe" -ErrorAction SilentlyContinue
        $r = Invoke-Line ($Build.Replace('{opt}', $o).Replace('{exe}', $exe)) 600
        if ($r.Code -ne 0 -or -not (Test-Path -LiteralPath "$work\$exe")) { "build $o FAILED"; $r.Lines | Where-Object { $_ -cmatch 'error( [A-Z]+[0-9]+)?:|undefined reference|fatal' } | Select-Object -First 15; '...'; $r.Lines | Select-Object -First 25; $bad = $true; $sum += "| ``$o`` | $($Label.buildfail) | | | |"; continue }
        $warn += @($r.Lines | Where-Object { $_ -match "$leaf[:(].*warning" } | ForEach-Object { $_ -replace "^.*?($leaf)", '$1' })
        $n = @{ ok = 0; FAIL = 0; STOP = 0; SKIP = 0 }
        # one program for each test: what stops one cannot hide the others
        foreach ($t in $names) {
            $r = Invoke-Line ".\$exe $t" $Timeout; $x = $r.Lines
            $s = if (-not ($x -match '^UT_SUMMARY')) { 'STOP' } elseif ($x -match '^FAIL ') { 'FAIL' } elseif ($x -match '^SKIP ') { 'SKIP' } elseif ($r.Code -eq 0) { 'ok' } else { 'STOP' }
            $detail = @($x | Where-Object { $_ -cmatch '^  (FAILED|SKIPPED)' } | Select-Object -First 4 | ForEach-Object { $_.Trim() -replace '^FAILED .*?([^\\/]+:\d+: )', '$1' })
            if ($s -eq 'STOP') { $detail += @($x | Where-Object { $_ -cmatch 'terminate called|what\(\):|stack smashing|[Aa]ssertion' } | Select-Object -First 2 | ForEach-Object { $_.TrimStart() }); $detail += Get-Reason $r.Code }
            $n[$s]++; $res["$o $t"] = @{ S = $s; D = $detail }
        }
        $sum += "| ``$o`` | $($n.ok) | $($n.FAIL) | $($n.STOP) | $($n.SKIP) |"
        "tests ${o}: passed=$($n.ok) failed=$($n.FAIL) stopped=$($n.STOP) skipped=$($n.SKIP)"
        if ($n.FAIL + $n.STOP -or -not $n.ok) { $bad = $true }
    }
    $check = @(& powershell -NoProfile -ExecutionPolicy Bypass -File (Join-Path $PSScriptRoot 'check_tests.ps1') -Root $rootFull (Join-Path $work $Test)); $check | ForEach-Object { $_ -replace '^.*[\\/]([^\\/]+: )', '$1' }
    if ($check[-1] -notmatch 'problems=0$') { $bad = $true }
    $fault = @()
    if (-not $NoFaults -and $res.Count) {
        $cmd = "cd $($Dir -replace '/', '\') && " + $(if ($Setup) { "$Setup >nul 2>nul && " }) + $Build.Replace('{opt}', $optList[0]).Replace('{exe}', $exe) + " && for %%t in ($($names -join ' ')) do @.\$exe %%t"
        [IO.File]::WriteAllText("$tmp\cmd.txt", $cmd, $utf8)
        $a = @{ Root = $rootFull; Target = $Target; CommandFile = "$tmp\cmd.txt"; Max = $Max; Timeout = $Timeout }; if ($Lines) { $a.Lines = $Lines }
        $argv = @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', (Join-Path $PSScriptRoot 'mutate.ps1')); foreach ($k in $a.Keys) { $argv += "-$k"; $argv += "$($a[$k] -join ',')" }
        $fault = @(& powershell @argv); $fault | Where-Object { $_ -match '^(SURVIVED|MUTATE_SUMMARY)' }
        if (-not ($fault -match '^MUTATE_SUMMARY')) { $bad = $true }
    }
    # a survivor with a reason in the checklist is settled
    $sv = @($fault | Where-Object { $_ -match '^SURVIVED' }); $svText = @(); $open = 0
    if ($sv) {
        $why = @{}; foreach ($l in [IO.File]::ReadAllLines((Join-Path $work $Test), $utf8)) { if ($l -cmatch '^[ \t]*\*?[ \t]*survivor[ \t]*:[ \t]*(\S+)[ \t]+(.*)$' -and -not $why.ContainsKey($Matches[1])) { $why[$Matches[1]] = $Matches[2] -replace '[ \t]*\*/.*$', '' } }
        foreach ($l in $sv) { $c = $l -split "`t"; $svText += "- ``$($c[1])`` ``$($c[3])``"; if ($why.ContainsKey($c[1])) { $svText += "  - $($why[$c[1]])" } else { $svText += "  - $($Label.noreason)"; $open++ } }
        "survivors: explained=$($sv.Count - $open) open=$open"; if ($open) { $bad = $true }
    }
    # results that often come from the build and not from the product
    $hint = @(); $stops = @($res.Values | Where-Object { $_.S -eq 'STOP' } | ForEach-Object { $_.D })
    function Test-Checked([string]$k) { $Build -cmatch "-fsanitize=[a-z,]*(undefined|$k)" -and $Build -cnotmatch "-fno-sanitize=[a-z,]*$k" }
    if ($stops) {
        if ($Build -cmatch '(g|c)\+\+' -and $Build -cnotmatch '-static') { $hint += 'hintstatic' }
        if ($stops -ccontains $Label.timeout -and (Test-Checked 'bool')) { $hint += 'hintbool' }
        if ($stops -ccontains $Label.c1d -and ((Test-Checked 'alignment') -or (Test-Checked 'shift'))) { $hint += 'hinttrap' }
        if ($hint) { "hint: a stop may come from the build options, not from the product; the report says what to try first" }
    }
    $out = @("# $($Label.title): $Target", '', $Label.purpose, '', "- $($Label.target): ``$Target``", "- $($Label.tests): ``$Dir/$Test``", "- $($Label.build): ``$Build``", '', "## $($Label.summary)", '', "| | $($Label.passed) | $($Label.failed) | $($Label.stopped) | $($Label.skipped) |", '|---|---|---|---|---|') + $sum + @('', '```') + @($check[-1]) + @($fault | Where-Object { $_ -match '^MUTATE_SUMMARY' }) + @('```', '')
    if ($hint) { $out += "## $($Label.hints)", ''; $out += $hint | ForEach-Object { "- $($Label[$_])" }; $out += '' }
    $out += "## $($Label.findings)", ''
    if (Test-Path -LiteralPath $ff) { $out += [IO.File]::ReadAllText($ff, $utf8).TrimEnd() } else { $out += $Label.nofindings }
    # failures by the kind of basis: given, guessed, or comment against guess
    $differ = @(); $part = @{ failures = @(); guesshigh = @(); guesslow = @(); conflicts = @() }
    foreach ($t in $names) {
        $first = $null; foreach ($o in $optList) { $x = $res["$o $t"]; if (-not $x) { continue }
            if ($null -eq $first) { $first = $x.S } elseif ($first -ne $x.S) { $differ += "$t ($(($optList | ForEach-Object { "$_ $($res["$_ $t"].S)" }) -join ', '))"; break } }
        $x = $optList | ForEach-Object { $res["$_ $t"] } | Where-Object { $_ -and $_.S -in 'FAIL', 'STOP' } | Select-Object -First 1
        $b = "$($basis[$t])"
        if ($b -cmatch '^conflict[ \t]*(.*)$') {
            $part.conflicts += "- **$t**", "  - $($Matches[1])"
            if ($x) { $part.conflicts += "  - $($Label.notsame)"; $part.conflicts += $x.D | ForEach-Object { "  - $_" } } else { $part.conflicts += "  - $($Label.same)" }
        }
        elseif ($x) {
            $k = 'failures'; $w = $Label.basis; if ($b -cmatch '^guess(?:[ \t]+(high|low))?[ \t]*(.*)$') { $k = if ($Matches[1] -eq 'low') { 'guesslow' } else { 'guesshigh' }; $w = $Label.guessed; $b = $Matches[2] }
            $part[$k] += "- **$t**"; $part[$k] += $x.D | ForEach-Object { "  - $_" }; if ($b) { $part[$k] += "  - ${w}: $b" }
        }
    }
    foreach ($k in 'failures', 'guesshigh', 'guesslow', 'conflicts') {
        if ($part[$k] -or $k -eq 'failures') { $out += '', "## $($Label[$k])", ''; if ($part[$k]) { $out += $part[$k] } elseif ($res.Count) { $out += $Label.nofailures } else { $out += $Label.nottested } }
    }
    if ($differ) { $out += '', "## $($Label.differ)", ''; $out += $differ | ForEach-Object { "- $_" } }
    if ($warn) { $out += '', "## $($Label.warnings)", ''; $out += $warn | Select-Object -Unique | ForEach-Object { "- ``$_``" } }
    $found = @([IO.File]::ReadAllLines((Join-Path $work $Test), $utf8) | Where-Object { $_ -cmatch '^[ \t]*\*?[ \t]*[a-z-]+[ \t]*:[ \t]*found[ \t]' } | ForEach-Object { ($_ -replace '^[ \t*]+', '') -replace ':[ \t]*found[ \t]+', ': ' })
    if ($found) { $out += '', "## $($Label.suspects)", ''; $out += $found | ForEach-Object { "- $_" } }
    $cur = @($names | Where-Object { $_ -cmatch '^current_' }); if ($cur) { $out += '', "## $($Label.current)", ''; $out += $cur | ForEach-Object { "- $_" } }
    if ($svText) { $out += '', "## $($Label.survivors)", ''; $out += $svText }
    [IO.File]::WriteAllText($report, ($out -join "`n") + "`n", $utf8)
    "report: $report"
}
finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue; Remove-Item -LiteralPath "$work\$exe" -ErrorAction SilentlyContinue }
if ($bad) { exit 1 } else { exit 0 }
