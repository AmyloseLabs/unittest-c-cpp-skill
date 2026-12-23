# Lists C/C++/ASM compilers, QEMU and build tools on this PC, with a small
# trial compile for each compiler it knows how to drive. Read-only apart from the
# report file and a temporary folder. No network, no admin rights.  SPDX: MIT-0
#   powershell -NoProfile -ExecutionPolicy Bypass -File detect.ps1 [-ExtraDirs dir1,dir2] [-NoSave]
# Report: <home>\.unittest-c-cpp-skill\toolchains.tsv
#   (kind, status, target, version, path, in-PATH), then one verdict line for each target:
#   READY / SETUP (usable after the listed change) / BUILD-ONLY / MISSING
# Exit code: 0 PC tests can run (READY or SETUP), 1 they cannot.
param([string[]]$ExtraDirs = @(), [switch]$NoSave)
$ErrorActionPreference = 'SilentlyContinue'
$ExtraDirs = @($ExtraDirs | ForEach-Object { $_ -split ',' })   # -File passes one string
if ($env:UT_EXTRA_DIRS) { $ExtraDirs += $env:UT_EXTRA_DIRS -split ';' }

function Invoke-Tool([string]$Exe, [string]$Arguments, [int]$TimeoutMs = 20000) {
    $si = New-Object Diagnostics.ProcessStartInfo $Exe, $Arguments
    $si.UseShellExecute = $false; $si.CreateNoWindow = $true
    $si.RedirectStandardOutput = $true; $si.RedirectStandardError = $true; $si.RedirectStandardInput = $true
    $si.WorkingDirectory = $tmp
    # compilers started by full path still need their own DLLs
    $si.EnvironmentVariables['PATH'] = (Split-Path $Exe) + ';' + $env:PATH
    try { $p = [Diagnostics.Process]::Start($si) } catch { return @{ Code = -1; Text = '' } }
    $p.StandardInput.Close()
    $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($TimeoutMs)) { $p.Kill(); return @{ Code = -2; Text = 'timeout' } }
    return @{ Code = $p.ExitCode; Text = ($o.Result + $e.Result) }
}
function Get-FirstLine([string]$t) { (($t -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1) -replace "`t", ' ').Trim() }

$tmp = Join-Path ([IO.Path]::GetTempPath()) ('ut-detect-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory $tmp)
[IO.File]::WriteAllText("$tmp\t.c", "int f(int a){return a+1;}`nint main(void){return f(-1);}`n")
$rows = New-Object Collections.Generic.List[object]
$pathDirs = @{}
foreach ($p in $env:PATH -split ';') { if ($p) { $pathDirs[$p.Trim('"').TrimEnd('\').ToLower()] = $true } }
function Add-Row($kind, $status, $target, $version, $path) {
    $in = if ($pathDirs[(Split-Path $path).ToLower()]) { 'yes' } else { 'no' }
    $rows.Add([pscustomobject]@{ kind = $kind; status = $status; target = $target; version = $version; path = $path; inpath = $in })
}

# --- folders to search: PATH first, then usual install locations
$pf = @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ } | Select-Object -Unique
$globs = @("$env:USERPROFILE\.unittest-c-cpp-skill\tools\*", "$env:USERPROFILE\.unittest-c-cpp-skill\tools\*\bin",
    "$env:USERPROFILE\.unittest-c-cpp-skill\tools\*\*\bin", "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\*\*\bin", "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\*",
    'C:\msys64\*\bin', 'C:\msys64\opt\*\bin', 'C:\mingw*\bin', 'C:\w64devkit\bin',
    'C:\iar\*\*\bin', 'C:\Keil*\ARM\ARMC*\bin', 'C:\Keil*\ARM\*\ARMC*\bin', "$env:LOCALAPPDATA\Keil_v5\ARM\ARMC*\bin",
    'C:\ti\ccs*\ccs\tools\compiler\*\bin', 'C:\ti\*cgt*\bin', 'C:\ti\ccs*\tools\compiler\*\bin',
    'C:\ST\STM32CubeIDE*\STM32CubeIDE\plugins\*gnu-tools*\tools\bin',
    'C:\GCC\*\bin', 'C:\GCC\*\*\bin', 'C:\SysGCC\*\bin',
    "$env:APPDATA\xPacks\*\*\*\.content\bin", "$env:LOCALAPPDATA\xPacks\*\*\*\.content\bin",
    "$env:USERPROFILE\.platformio\packages\toolchain-*\bin", 'C:\Espressif\tools\*\*\*\bin')
foreach ($p in $pf) { $globs += "$p\LLVM\bin", "$p\qemu", "$p\CMake\bin", "$p\IAR Systems\*\*\bin", "$p\Arm GNU Toolchain*\*\bin", "$p\GNU Arm Embedded Toolchain\*\bin", "$p\NASM" }
$dirs = @($env:PATH -split ';' | ForEach-Object { $_.Trim('"') }) + $ExtraDirs + @($ExtraDirs | ForEach-Object { "$_\bin" }) +
    @(Get-Item $globs | Where-Object PSIsContainer | ForEach-Object FullName)
$seen = @{}
$dirs = @($dirs | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | ForEach-Object { (Get-Item -LiteralPath $_).FullName.TrimEnd('\') } |
    Where-Object { -not $seen[$_.ToLower()] -and ($seen[$_.ToLower()] = $true) })

$gnu = '^(cc|gcc|clang|.+-(gcc|clang))$'
$vendor = '^(iccarm|iccriscv|iccavr|icc430|iccrx|iccrl78|armclang|armcc|cl2000|cl6x|cl430|armcl|tiarmclang|ccrx|ccrl|ccrh|dcc|ctc|cctc)$'
$asm = '^(nasm|yasm|iasmarm|iasmriscv|armasm)$'
$emu = '^(qemu-system-(arm|aarch64|riscv32|riscv64|avr|tricore)|qemu-(arm|riscv32|riscv64))$'
$tool = '^(cmake|ctest|ninja|make|mingw32-make|meson|gcov|gcovr|llvm-cov|opencppcoverage)$'
foreach ($d in $dirs) {
    if ($d -like "$env:SystemRoot*") { continue }
    foreach ($f in [IO.Directory]::GetFiles($d, '*.exe')) {
        $n = [IO.Path]::GetFileNameWithoutExtension($f).ToLower()
        if ($n -match $gnu) {
            $m = (Get-FirstLine (Invoke-Tool $f '-dumpmachine').Text)
            $v = Get-FirstLine (Invoke-Tool $f '--version').Text
            $opt = ''
            if ($m -match '^riscv') { $opt = '-march=rv32imac -mabi=ilp32 '; $m = "$m (rv32 tried)" }
            elseif ($m -match '^arm-none') { $opt = '-mcpu=cortex-m3 -mthumb ' }
            $r = Invoke-Tool $f "$($opt)-c t.c -o t.o"
            $s = if ($r.Code -eq 0) { 'compile-ok' } else { 'compile-FAILED' }
            if ($r.Code -eq 0 -and $m -match 'mingw|windows|cygwin|msys') {
                $r = Invoke-Tool $f 't.c -o t.exe'
                if ($r.Code -eq 0 -and (Invoke-Tool "$tmp\t.exe" '').Code -eq 0) {
                    $s = 'run-ok'
                    if ((Invoke-Tool $f '-fsanitize=address t.c -o ta.exe').Code -eq 0) { $s = 'run-ok,asan' }
                }
            }
            Add-Row 'compiler' $s $m $v $f
        }
        elseif ($n -match $vendor) { Add-Row 'compiler' 'found-not-tried' $n '' $f }
        elseif ($n -match $asm)    { Add-Row 'assembler' 'found-not-tried' $n '' $f }
        elseif ($n -match $emu)    { $r = Invoke-Tool $f '--version'; Add-Row 'emulator' $(if ($r.Code -eq 0) { 'starts' } else { 'FAILED' }) $n (Get-FirstLine $r.Text) $f }
        elseif ($n -match $tool)   { $r = Invoke-Tool $f '--version'; Add-Row 'tool' $(if ($r.Code -eq 0) { 'starts' } else { 'FAILED' }) $n (Get-FirstLine $r.Text) $f }
    }
}

# --- Visual Studio: cl needs the environment set up by vcvars
$vw = $pf | ForEach-Object { "$_\Microsoft Visual Studio\Installer\vswhere.exe" } | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($vw) {
    foreach ($vs in (& $vw -all -products * -property installationPath)) {
        foreach ($bat in 'vcvars64.bat', 'vcvars32.bat') {
            $vc = "$vs\VC\Auxiliary\Build\$bat"
            if (-not (Test-Path $vc)) { continue }
            [IO.File]::WriteAllText("$tmp\v.bat", "@call `"$vc`" >nul 2>nul`r`n@cl /nologo t.c /Fe:v.exe >nul || exit /b 1`r`n@.\v.exe || exit /b 2`r`n@echo %VCToolsVersion%`r`n", [Text.Encoding]::Default)
            $r = Invoke-Tool "$env:SystemRoot\System32\cmd.exe" '/d /c .\v.bat' 90000
            $s = if ($r.Code -eq 0) { 'run-ok' } else { 'compile-FAILED' }
            $ver = if ($r.Code -eq 0) { 'MSVC ' + (($r.Text -split "`r?`n" | Where-Object { $_ -match '^\d+\.\d+' } | Select-Object -Last 1)) } else { 'MSVC' }
            Add-Row 'compiler' $s $(if ($bat -match '64') { 'x64-msvc (cl, ml64)' } else { 'x86-msvc (cl, ml)' }) $ver $vc
        }
    }
}
Remove-Item -LiteralPath $tmp -Recurse -Force

# --- verdicts. Rows are in search order, so the first match is the one PATH would give.
function Get-Ver($row) {
    if ($row.version -match '\)\s+(\d+(\.\d+)+)' -or $row.version -match '(\d+(\.\d+)+)') { return $Matches[1] }
    return '?'
}
# MSYS2's own usr\bin tools expect POSIX paths and do not suit a native CMake.
function Find-Row([scriptblock]$test) {
    $hit = @($rows | Where-Object path -notmatch '\\usr\\bin\\' | Where-Object $test)
    $first = $hit | Where-Object inpath -eq 'yes' | Select-Object -First 1
    if ($first) { $first } else { $hit | Select-Object -First 1 }
}
$verdict = New-Object Collections.Generic.List[string]
$bad = @(); $fix = @(); $have = @()     # shared by every CMake based target
$cmake = Find-Row { $_.kind -eq 'tool' -and $_.target -eq 'cmake' -and $_.status -eq 'starts' }
if (-not $cmake) { $bad += 'cmake not found' }
else {
    $v = Get-Ver $cmake; $have += "cmake $v"; $num = [version]'0.0'; [void][version]::TryParse($v, [ref]$num)
    if ($num -lt [version]'3.15') { $bad += "cmake $v is older than 3.15" }
    elseif ($num -lt [version]'3.21') { $fix += "cmake $v has no presets (needs 3.21): use the plain cmake -S/-B commands" }
    if ($cmake.inpath -eq 'no') { $fix += "add to PATH: $(Split-Path $cmake.path)" }
}
$ninja = Find-Row { $_.kind -eq 'tool' -and $_.target -eq 'ninja' -and $_.status -eq 'starts' }
$mk = Find-Row { $_.kind -eq 'tool' -and $_.target -eq 'mingw32-make' -and $_.status -eq 'starts' }
$gen = if ($ninja -and ($ninja.inpath -eq 'yes' -or -not $mk -or $mk.inpath -eq 'no')) { $ninja } else { $mk }
if (-not $gen) { $bad += 'neither ninja nor mingw32-make found' }
else {
    $have += "$($gen.target) $(Get-Ver $gen)"
    if ($gen.target -ne 'ninja') { $fix += 'set the preset generator to "MinGW Makefiles"' }
    if ($gen.inpath -eq 'no') { $fix += "add to PATH: $(Split-Path $gen.path)" }
}
function Add-Verdict([string]$name, [string[]]$has, [string[]]$missing, [string[]]$todo, [bool]$run = $true) {
    $s = if ($missing) { 'MISSING' } elseif (-not $run) { 'BUILD-ONLY' } elseif ($todo) { 'SETUP' } else { 'READY' }
    $text = ($has -join ', ')
    if ($missing) { $text += " | missing: $($missing -join '; ')" }
    if ($todo) { $text += " | to do: $((@($todo | Select-Object -Unique)) -join '; ')" }
    $verdict.Add("$s`t$name`t$text"); $script:last = $s
}
$gcc = Find-Row { $_.kind -eq 'compiler' -and $_.status -like 'run-ok*' -and $_.path -match '\\(gcc|[^\\]*mingw32-gcc)\.exe$' }
$b = $bad; $t = $fix; $h = @()
if (-not $gcc) { $b = @('GCC for this PC (a RISC-V or ARM GCC cannot build PC tests)') + $b }
else {
    $h = @("gcc $(Get-Ver $gcc)")
    if ($gcc.inpath -eq 'no') { $t = @("add to PATH: $(Split-Path $gcc.path)") + $t }
    if (-not (Test-Path -LiteralPath ($gcc.path -replace 'gcc\.exe$', 'g++.exe'))) { $t += 'no g++: C tests only' }
    if ($gcc.status -notlike '*asan*') { $h += 'no AddressSanitizer' }
}
Add-Verdict 'pc' ($h + $have) $b $t
$usable = $last -ne 'MISSING'
foreach ($c in @(@('rv32', '^riscv', 'qemu-system-riscv32', 'RISC-V GCC'), @('cortex-m', '^arm-none-eabi', 'qemu-system-arm', 'arm-none-eabi-gcc'))) {
    $cc = Find-Row { $_.kind -eq 'compiler' -and $_.status -eq 'compile-ok' -and $_.target -match $c[1] }
    $qe = Find-Row { $_.kind -eq 'emulator' -and $_.status -eq 'starts' -and $_.target -eq $c[2] }
    $b = $bad; $t = $fix; $h = @()
    if (-not $cc) { $b = @($c[3]) + $b }
    else { $h += "gcc $(Get-Ver $cc)"; if ($cc.inpath -eq 'no') { $t += "configure with -DUT_GCC_DIR=`"$((Split-Path $cc.path) -replace '\\', '/')`"" } }
    if (-not $qe) { $t += "$($c[2]) not found: tests are built but not run" }
    else { $h += "qemu $(Get-Ver $qe)"; if ($qe.inpath -eq 'no' -and $qe.path -notmatch '\\Program Files\\qemu\\|\\\.unittest-c-cpp-skill\\tools\\') { $t += "configure with -DUT_QEMU=`"$($qe.path -replace '\\', '/')`"" } }
    Add-Verdict $c[0] ($h + $have) $b $t ([bool]$qe)
}
$ms = Find-Row { $_.kind -eq 'compiler' -and $_.status -eq 'run-ok' -and $_.target -like 'x64-msvc*' }
if ($ms) { Add-Verdict 'pc-msvc' (@($ms.version) + $have) $bad (@("run first: $($ms.path)") + $fix); if ($last -ne 'MISSING') { $usable = $true } }

$lines = @("# host=$env:COMPUTERNAME os=windows date=$(Get-Date -Format s)", "# kind`tstatus`ttarget`tversion`tpath`tin-PATH") +
    @($rows | Sort-Object kind, target, path | ForEach-Object { $_.kind, $_.status, $_.target, $_.version, $_.path, $_.inpath -join "`t" }) +
    @('# verdicts') + $verdict
$lines
if (-not $NoSave) {
    $out = Join-Path $env:USERPROFILE '.unittest-c-cpp-skill'
    [void](New-Item -ItemType Directory -Force $out)
    [IO.File]::WriteAllLines("$out\toolchains.tsv", $lines, (New-Object Text.UTF8Encoding $false))
    "# saved: $out\toolchains.tsv"
}
if ($usable) { exit 0 }
'# PC TESTS CANNOT RUN: see the MISSING lines'
exit 1
