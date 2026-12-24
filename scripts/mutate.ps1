# Puts small faults into a copy of the product source, one at a time, and reports the ones
# the tests do not notice. The project itself is never changed.  SPDX: MIT-0
#   powershell -NoProfile -ExecutionPolicy Bypass -File mutate.ps1 -Root project -Target src/file.c
#     -Command "build and run command" [-Max 16] [-Lines 10-80,95-120] [-Jobs 4] [-Timeout 120]
# The command is run by cmd in the project folder; -CommandFile reads it from a file instead. -Lines: only these lines of the target.
# Exit code: 0 every fault was noticed, 1 some survived, 2 usage or the command does not work.
# Same rules as mutate.sh (mutations.txt); keep both alike.
param([string]$Root, [string]$Target, [string]$Command, [int]$Max = 16, [string[]]$Lines = @(), [int]$Jobs = 4, [int]$Timeout = 120, [string]$CommandFile = '')
# No error windows: programs started from here inherit this. It also covers the "DLL not found"
# window, which appears before a program can turn it off itself. Not fatal where it is blocked.
try { Add-Type -Namespace Ut -Name Native -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetErrorMode(uint mode);' -ErrorAction Stop; [void][Ut.Native]::SetErrorMode(0x8003) } catch { }
function Stop-Usage([string]$m) { [Console]::Error.WriteLine("mutate: $m"); exit 2 }
if ($CommandFile) { $Command = [IO.File]::ReadAllText($CommandFile, [Text.Encoding]::UTF8) }     # keeps quotes, which PowerShell loses in arguments
if (-not $Root -or -not $Target -or -not $Command) { Stop-Usage '-Root, -Target and -Command are needed' }
$source = Join-Path $Root $Target
if (-not (Test-Path -LiteralPath $source -PathType Leaf)) { Stop-Usage "not found: $source" }
$Root = (Get-Item -LiteralPath $Root).FullName.TrimEnd('\')
$latin = [Text.Encoding]::GetEncoding(28591)        # bytes as characters: any encoding survives
$text = [IO.File]::ReadAllText($source, $latin) -split "`n"
$rules = @([IO.File]::ReadAllLines((Join-Path $PSScriptRoot 'mutations.txt')) | Where-Object { $_ -and $_ -notmatch '^#' } | ForEach-Object { , ($_ -split "`t") })
$ranges = @($Lines | ForEach-Object { $_ -split ',' } | Where-Object { $_ } | ForEach-Object { $r = $_ -split '-'; , @([int]$r[0], [int]$r[-1]) })

# same length, but comments and strings are blank
$script:inside = $false
function Hide([string]$s) {
    $b = New-Object Text.StringBuilder; $q = ''
    for ($i = 0; $i -lt $s.Length; $i++) {
        $c = $s[$i]; $d = if ($i + 1 -lt $s.Length) { $s.Substring($i, 2) } else { "$c" }
        if ($script:inside) { if ($d -eq '*/') { $script:inside = $false; [void]$b.Append('  '); $i++ } else { [void]$b.Append(' ') }; continue }
        if ($q) { if ($c -eq '\') { [void]$b.Append('  '); $i++ } else { if ($c -eq $q) { $q = '' }; [void]$b.Append(' ') }; continue }
        if ($d -eq '/*') { $script:inside = $true; [void]$b.Append('  '); $i++; continue }
        if ($d -eq '//') { [void]$b.Append(' ' * ($s.Length - $i)); break }
        if ($c -eq '"' -or $c -eq "'") { $q = "$c"; [void]$b.Append(' '); continue }
        [void]$b.Append($c)
    }
    $b.ToString()
}
$rank = @{}; $found = New-Object Collections.Generic.List[object]; $cont = $false; $no = 0
foreach ($raw in $text) {
    $no++; $cr = if ($raw.EndsWith("`r")) { "`r" } else { '' }; $line = $raw.TrimEnd("`r"); $b = Hide $line; $n = $no
    $in = -not $ranges -or @($ranges | Where-Object { $n -ge $_[0] -and $n -le $_[1] }).Count
    if ($b -match '^[ \t]*#' -or $b -match '^[ \t]*$' -or $cont -or -not $in) { $cont = $b -match '^[ \t]*#.*\\$' -or ($cont -and $b -match '\\$'); continue }
    if ($b -cmatch '(static_assert|LOG[A-Z]?|printf|assert) *\(' -or $b -cmatch '^[ \t]*(using|typedef|template|extern|class|namespace)[ \t]') { continue }
    foreach ($r in $rules) {
        $m = [regex]::Match($b, $r[1]); if (-not $m.Success) { continue }
        $part = $line.Substring($m.Index, $m.Length)
        if ($r[2] -eq '@line') { $new = ($line -replace '[^ \t].*$', '') + $r[3] }
        else {
            if ($r[2] -eq '@num') { $x = [regex]::Match($part, '0x[0-9a-fA-F]+[uUlL]*|[1-9][0-9]*[uUlL]*'); if (-not $x.Success) { continue }; $f = $x.Value; $p = $x.Index; $t = "($f + 1)" }
            else { $f = $r[2]; $t = $r[3]; $p = $part.IndexOf($f, [StringComparison]::Ordinal); if ($p -lt 0) { continue } }
            $new = $line.Substring(0, $m.Index) + $part.Substring(0, $p) + $t + $part.Substring($p + $f.Length) + $line.Substring($m.Index + $m.Length)
        }
        if ($new -cne $line) { $rank[$r[0]] = 1 + $rank[$r[0]]; $found.Add([pscustomobject]@{ Rank = $rank[$r[0]]; Line = $no; Kind = $r[0]; New = $new + $cr; Order = $found.Count; Result = '' }) }
    }
}
$list = @($found | Sort-Object Rank, Line, Order | Select-Object -First $Max)
if (-not $list) { Stop-Usage "no place for a fault found in $Target" }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('ut-mutate-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory $tmp)
function Copy-Project([string]$to) { & "$env:SystemRoot\System32\robocopy.exe" $Root $to /E /XD .git .svn build ut-out /NFL /NDL /NJH /NJS /NP /R:1 /W:1 >$null }
function Start-Command([string]$dir, [string]$out) {
    [IO.File]::WriteAllText("$out.bat", "@echo off`r`ncd /d `"$dir`"`r`n$Command`r`n", [Text.Encoding]::Default)
    $si = New-Object Diagnostics.ProcessStartInfo "$env:SystemRoot\System32\cmd.exe", "/d /c `"`"$out.bat`" >`"$out`" 2>&1 <nul`""
    $si.UseShellExecute = $false; $si.CreateNoWindow = $true; $si.EnvironmentVariables['VSCMD_SKIP_SENDTELEMETRY'] = '1'
    [pscustomobject]@{ Proc = [Diagnostics.Process]::Start($si); Watch = [Diagnostics.Stopwatch]::StartNew(); Out = $out }
}
function Wait-Command($r) {
    if ($r.Proc.HasExited) { return $true }
    if ($r.Watch.Elapsed.TotalSeconds -lt $Timeout) { return $false }
    & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $r.Proc.Id >$null 2>$null; [void]$r.Proc.WaitForExit(5000); return $true
}
function Read-Output($r) {
    $s = New-Object IO.FileStream $r.Out, ([IO.FileMode]::Open), ([IO.FileAccess]::Read), ([IO.FileShare]'ReadWrite, Delete')
    $t = New-Object IO.StreamReader $s, $latin; try { $t.ReadToEnd() } finally { $t.Dispose() }
}
# what the tests said. Only whole result lines: CTest repeats "UT_SUMMARY" in a text with times.
# Sorted, because tests may run at the same time.
# With $detail also the values of failed checks: a test that fails already can still
# notice a fault by a different value.
$script:detail = $true
function Get-Said($r, [string]$t) {
    $l = @($t -split "`r?`n" | Where-Object { $_ -cmatch '^(RUN  |PASS |FAIL |SKIP |UT_SUMMARY tests=|\[  FAILED  \] [A-Za-z0-9_./]+$)' -or ($script:detail -and $_ -cmatch '^  FAILED ') } |
        ForEach-Object { $_ -replace '^  FAILED .*[\\/]([^\\/]*:\d+: )', '  FAILED $1' } | Sort-Object)
    ($l + "exit $($r.Proc.ExitCode)") -join "`n"
}
$code = 2
try {
    Copy-Project "$tmp\w1"
    $r = Start-Command "$tmp\w1" "$tmp\base"; while (-not (Wait-Command $r)) { Start-Sleep -Milliseconds 30 }
    $t = Read-Output $r; $base = Get-Said $r $t
    if ($base -notmatch 'UT_SUMMARY|(?m)^exit 0$') { [Console]::Error.WriteLine("mutate: the command does not work on the unchanged source:`n$t"); exit 2 }
    # a result that changes by itself would look like a noticed fault
    $r0 = $r; $r = Start-Command "$tmp\w1" "$tmp\again"; while (-not (Wait-Command $r)) { Start-Sleep -Milliseconds 30 }
    $t2 = Read-Output $r; $again = Get-Said $r $t2
    if ($again -cne $base) { $script:detail = $false; $base = Get-Said $r0 $t; $again = Get-Said $r $t2 }
    if ($again -cne $base) { [Console]::Error.WriteLine("mutate: the tests give different results on the same source; fix that first:`n$base`n---`n$again"); exit 2 }
    $Jobs = [Math]::Max(1, [Math]::Min($Jobs, $list.Count)); for ($i = 2; $i -le $Jobs; $i++) { Copy-Project "$tmp\w$i" }
    $free = New-Object Collections.Queue (, @(1..$Jobs)); $busy = @(); $next = 0
    while ($next -lt $list.Count -or $busy) {
        while ($free.Count -and $next -lt $list.Count) {
            $w = $free.Dequeue(); $x = $list[$next]; $next++
            $copy = $text.Clone(); $copy[$x.Line - 1] = $x.New
            [IO.File]::WriteAllText("$tmp\w$w\$Target", ($copy -join "`n"), $latin)
            $busy += [pscustomobject]@{ Worker = $w; Item = $x; Run = (Start-Command "$tmp\w$w" "$tmp\out$next") }
        }
        Start-Sleep -Milliseconds 20
        foreach ($j in @($busy)) {
            if (-not (Wait-Command $j.Run)) { continue }
            $t = Read-Output $j.Run; $said = Get-Said $j.Run $t
            $j.Item.Result = if ($said -ceq $base) { 'SURVIVED' } elseif ($said -notmatch 'UT_SUMMARY' -and $t -match 'error( C[0-9]+)?:|undefined reference|LNK[0-9]') { 'NOT-BUILT' } else { 'noticed' }
            $busy = @($busy | Where-Object { $_ -ne $j }); $free.Enqueue($j.Worker)
        }
    }
    $o = [Console]::OpenStandardOutput()
    foreach ($x in $list) { $b = $latin.GetBytes("$($x.Result)`t${Target}:$($x.Line)`t$($x.Kind)`t$($x.New.Trim())`n"); $o.Write($b, 0, $b.Length) }
    $o.Flush()
    $c = @{}; foreach ($k in 'noticed', 'SURVIVED', 'NOT-BUILT') { $c[$k] = @($list | Where-Object Result -ceq $k).Count }
    "MUTATE_SUMMARY target=$Target tried=$($c['noticed'] + $c['SURVIVED']) noticed=$($c['noticed']) survived=$($c['SURVIVED']) not-built=$($c['NOT-BUILT']) possible=$($found.Count)"
    $code = if ($c['SURVIVED'] -eq 0 -and $c['noticed'] -gt 0) { 0 } else { 1 }
}
finally { Remove-Item -LiteralPath $tmp -Recurse -Force -ErrorAction SilentlyContinue }
exit $code
