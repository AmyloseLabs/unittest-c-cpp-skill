# Builds and runs independent test programs in parallel.  SPDX: MIT-0
#   powershell -NoProfile -ExecutionPolicy Bypass -File run_tests.ps1 -List ut-tests.list
#     [-Jobs N] [-Timeout seconds] [-Out folder]
# List format and result rules: references/parallel.md
# Exit code: 0 every test passed, 1 otherwise, 2 usage or list error.
param([Parameter(Mandatory = $true)][string]$List, [int]$Jobs = 0, [int]$Timeout = 60, [string]$Out = '')
# No error windows: programs started from here inherit this. It also covers the "DLL not found"
# window, which appears before a program can turn it off itself. Not fatal where it is blocked.
try { Add-Type -Namespace Ut -Name Native -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetErrorMode(uint mode);' -ErrorAction Stop; [void][Ut.Native]::SetErrorMode(0x8003) } catch { }
$ErrorActionPreference = 'Stop'
function Stop-Usage([string]$m) { [Console]::Error.WriteLine("run_tests: $m"); exit 2 }
if (-not (Test-Path -LiteralPath $List -PathType Leaf)) { Stop-Usage "list not found: $List" }
$List = (Get-Item -LiteralPath $List).FullName
$root = Split-Path $List
if ($Jobs -le 0) { $Jobs = [Environment]::ProcessorCount }
if ($Timeout -le 0) { Stop-Usage '-Timeout must be positive' }
if (-not $Out) { $Out = Join-Path $root 'ut-out' }
$Out = $ExecutionContext.SessionState.Path.GetUnresolvedProviderPathFromPSPath($Out)

# --- read the list
$tests = @(); $t = $null; $no = 0
foreach ($raw in [IO.File]::ReadAllLines($List)) {
    $no++; $line = $raw.Trim()
    if (-not $line -or $line[0] -eq '#') { continue }
    if ($line -match '^\[([A-Za-z0-9_][A-Za-z0-9_.-]*)\]$') {
        $name = $Matches[1]
        if ($tests | Where-Object { $_.Name -eq $name }) { Stop-Usage "line ${no}: duplicate test '$name'" }
        $t = [pscustomobject]@{ Name = $name; Build = @(); Run = @(); Mode = 'parallel'; Timeout = $Timeout; Summary = 'yes'
            Dir = (Join-Path $Out $name); Status = ''; Note = ''; Sec = 0.0 }
        $tests += $t; continue
    }
    if (-not $t -or $line -notmatch '^(build|run|mode|timeout|summary)\s*=\s*(.+)$') { Stop-Usage "line ${no}: cannot read '$line'" }
    $k = $Matches[1]; $v = $Matches[2]
    if ($k -eq 'build') { $t.Build += $v }
    elseif ($k -eq 'run') { $t.Run += $v }
    elseif ($k -eq 'mode' -and $v -cmatch '^(parallel|serial)$') { $t.Mode = $v }
    elseif ($k -eq 'timeout' -and $v -match '^[1-9]\d{0,5}$') { $t.Timeout = [int]$v }
    elseif ($k -eq 'summary' -and $v -cmatch '^(yes|no)$') { $t.Summary = $v }
    else { Stop-Usage "line ${no}: bad value '$line'" }
}
if (-not $tests) { Stop-Usage 'the list has no tests' }
foreach ($x in $tests) { if (-not $x.Build -and -not $x.Run) { Stop-Usage "test '$($x.Name)' has neither build nor run" } }

# --- output folder: start clean, but only ever empty a folder this script made
$marker = Join-Path $Out '.ut-out'
if (Test-Path -LiteralPath $Out) {
    if (Test-Path -LiteralPath $marker -PathType Leaf) { Get-ChildItem -LiteralPath $Out -Force | Where-Object Name -ne '.ut-out' | Remove-Item -Recurse -Force }
    elseif (Get-ChildItem -LiteralPath $Out -Force | Select-Object -First 1) { Stop-Usage "output folder is not empty and was not made by run_tests: $Out" }
}
[void](New-Item -ItemType Directory -Force $Out); [IO.File]::WriteAllText($marker, '')
foreach ($x in $tests) { [void](New-Item -ItemType Directory $x.Dir) }

# A program started by a test may still hold its log open (vcvars leaves one behind).
function Read-Log([string]$path) {
    $s = New-Object IO.FileStream $path, ([IO.FileMode]::Open), ([IO.FileAccess]::Read), ([IO.FileShare]'ReadWrite, Delete')
    $r = New-Object IO.StreamReader $s, ([Text.Encoding]::Default)
    try { $r.ReadToEnd() } finally { $r.Dispose() }
}
$running = New-Object Collections.ArrayList
function Start-Step($x, [string]$step) {
    $cmds = if ($step -eq 'build') { $x.Build } else { $x.Run }
    $bat = @('@echo off')
    foreach ($c in $cmds) {
        if ($c -match '^("[^"]+\.(bat|cmd)"|\S+\.(bat|cmd))(\s|$)') { $c = "call $c" }
        $bat += $c.Replace('{root}', '%UT_ROOT%').Replace('{out}', '%UT_OUT%'), 'if not %errorlevel%==0 exit /b %errorlevel%'
    }
    [IO.File]::WriteAllLines("$($x.Dir)\$step.bat", $bat, [Text.Encoding]::Default)
    $si = New-Object Diagnostics.ProcessStartInfo "$env:SystemRoot\System32\cmd.exe", "/d /c `".\$step.bat >$step.log 2>&1 <nul`""
    $si.UseShellExecute = $false; $si.CreateNoWindow = $true; $si.WorkingDirectory = $x.Dir
    $si.EnvironmentVariables['UT_ROOT'] = $root; $si.EnvironmentVariables['UT_OUT'] = $x.Dir; $si.EnvironmentVariables['VSCMD_SKIP_SENDTELEMETRY'] = '1'
    $limit = if ($step -eq 'build') { 600 } else { $x.Timeout }
    [void]$running.Add([pscustomobject]@{ Test = $x; Step = $step; Limit = $limit; Watch = [Diagnostics.Stopwatch]::StartNew(); Proc = [Diagnostics.Process]::Start($si) })
}
function Stop-Tree($p) { if (-not $p.HasExited) { & "$env:SystemRoot\System32\taskkill.exe" /T /F /PID $p.Id >$null; [void]$p.WaitForExit(5000) } }
function Complete-Step($r, [bool]$late) {
    $x = $r.Test; $x.Sec = $r.Watch.Elapsed.TotalSeconds
    if ($late) { $x.Status = 'TIMEOUT'; $x.Note = "$($r.Step) stopped after $($r.Limit) s"; return }
    $rc = $r.Proc.ExitCode
    if ($r.Step -eq 'build') {
        if ($rc -ne 0) { $x.Status = 'BUILD-FAIL'; $x.Note = "exit code $rc" }
        elseif (-not $x.Run) { $x.Status = 'BUILD-ONLY'; $x.Note = 'not run' }
        return
    }
    $passed = 0; $failed = 0; $skipped = 0; $n = 0
    foreach ($m in [regex]::Matches((Read-Log "$($x.Dir)\run.log"), 'UT_SUMMARY tests=\d+ passed=(\d+) failed=(\d+) skipped=(\d+)')) {
        $n++; $passed += [int]$m.Groups[1].Value; $failed += [int]$m.Groups[2].Value; $skipped += [int]$m.Groups[3].Value
    }
    $x.Note = if ($n) { "passed=$passed failed=$failed skipped=$skipped" } else { '' }
    if ($rc -ne 0) { $x.Status = 'FAIL'; $x.Note = ("$($x.Note) exit code $rc" + $(if ($rc -eq -1073741515) { ' (a DLL was not found)' }) + $(if (-not $n -and $x.Summary -eq 'yes') { ', no UT_SUMMARY' })).Trim() }
    elseif ($x.Summary -eq 'no') { $x.Status = 'PASS'; $x.Note = "$($x.Note) judged by exit code only".Trim() }
    elseif (-not $n) { $x.Status = 'FAIL'; $x.Note = 'no UT_SUMMARY: the program did not finish' }
    elseif ($failed) { $x.Status = 'FAIL' }
    elseif (-not $passed) { $x.Status = 'FAIL'; $x.Note += ' nothing passed' }
    else { $x.Status = 'PASS' }
}
function Invoke-Phase($set, [string]$step, [int]$max) {
    $queue = New-Object Collections.Queue (, @($set))
    while ($queue.Count -or $running.Count) {
        while ($queue.Count -and $running.Count -lt $max) { Start-Step $queue.Dequeue() $step }
        Start-Sleep -Milliseconds 20
        foreach ($r in @($running)) {
            $done = $r.Proc.HasExited
            if (-not $done -and $r.Watch.Elapsed.TotalSeconds -lt $r.Limit) { continue }
            if (-not $done) { Stop-Tree $r.Proc }
            $running.Remove($r); Complete-Step $r (-not $done)
            if ($r.Test.Status) { '{0,-10} {1} ({2:0.0} s) {3}' -f $r.Test.Status, $r.Test.Name, $r.Test.Sec, $r.Test.Note | Out-Host }
        }
    }
}
$all = [Diagnostics.Stopwatch]::StartNew()
try {
    Invoke-Phase @($tests | Where-Object Build) 'build' $Jobs
    Invoke-Phase @($tests | Where-Object { -not $_.Status -and $_.Mode -eq 'parallel' }) 'run' $Jobs
    Invoke-Phase @($tests | Where-Object { -not $_.Status -and $_.Mode -eq 'serial' }) 'run' 1
}
finally { foreach ($r in @($running)) { Stop-Tree $r.Proc } }

foreach ($x in $tests | Where-Object { $_.Status -ne 'PASS' }) {
    $log = if (Test-Path -LiteralPath "$($x.Dir)\run.log") { "$($x.Dir)\run.log" } else { "$($x.Dir)\build.log" }
    "--- $($x.Name): $log"
    (Read-Log $log).TrimEnd() -split "`r?`n" | Select-Object -Last 20
}
$count = { param($s) @($tests | Where-Object Status -eq $s).Count }
$ok = & $count 'PASS'
'RUN_SUMMARY programs={0} pass={1} fail={2} timeout={3} build-fail={4} build-only={5} jobs={6} time={7:0.0}s' -f `
    $tests.Count, $ok, (& $count 'FAIL'), (& $count 'TIMEOUT'), (& $count 'BUILD-FAIL'), (& $count 'BUILD-ONLY'), $Jobs, $all.Elapsed.TotalSeconds
if ($ok -eq $tests.Count) { exit 0 } else { exit 1 }
