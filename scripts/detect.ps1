# Finds out what this PC can do for C/C++/ASM unit tests, in two steps:
#   survey  - lists compilers, simulators, tools and shell settings, and tries each
#             compiler with the small programs in assets/probe
#   decide  - turns that table into one line per way of testing (rules: references/environment.md)
# Only writes the report and a temporary folder. No network, no admin rights.  SPDX: MIT-0
#   powershell -NoProfile -ExecutionPolicy Bypass -File detect.ps1 [-ExtraDirs dir1,dir2] [-NoSave]
#   ... -Only dir1,dir2     look at these folders only and start nothing else; for PCs where other
#                           installed tools must not be used. "msvc" stands for Visual Studio. Not saved.
#   ... -From table.tsv     decide only, from an existing table
# Report: <home>\.unittest-c-cpp-skill\toolchains.tsv
# Exit code: 0 a test program can run on this PC, 1 it cannot.
param([string[]]$ExtraDirs = @(), [string[]]$Only = @(), [switch]$NoSave, [string]$From = '')
# No error windows: programs started from here inherit this. It also covers the "DLL not found"
# window, which appears before a program can turn it off itself. Not fatal where it is blocked.
try { Add-Type -Namespace Ut -Name Native -MemberDefinition '[DllImport("kernel32.dll")] public static extern uint SetErrorMode(uint mode);' -ErrorAction Stop; [void][Ut.Native]::SetErrorMode(0x8003) } catch { }
$ErrorActionPreference = 'SilentlyContinue'
$rows = New-Object Collections.Generic.List[object]
$columns = "# kind`tstatus`ttarget`tversion`tpath`tin-PATH`tcaps"

# ---------------------------------------------------------------- survey
function Invoke-Survey {
$Only = @($Only | ForEach-Object { $_ -split ',' } | Where-Object { $_ })
$ExtraDirs = @($ExtraDirs | ForEach-Object { $_ -split ',' })   # -File passes one string
if ($env:UT_EXTRA_DIRS) { $ExtraDirs += $env:UT_EXTRA_DIRS -split ';' }
$tmp = Join-Path ([IO.Path]::GetTempPath()) ('ut-detect-' + [guid]::NewGuid().ToString('N'))
[void](New-Item -ItemType Directory $tmp)
$assets = Join-Path (Split-Path $PSScriptRoot) 'assets'
Copy-Item "$assets\probe\*.c", "$assets\probe\*.cpp", "$assets\probe\*.h", "$assets\ut_guard.*" $tmp

function Invoke-Tool([string]$Exe, [string]$Arguments, [int]$TimeoutMs = 20000, [string]$Dlls = '') {
    $si = New-Object Diagnostics.ProcessStartInfo $Exe, $Arguments
    $si.UseShellExecute = $false; $si.CreateNoWindow = $true
    $si.RedirectStandardOutput = $true; $si.RedirectStandardError = $true; $si.RedirectStandardInput = $true
    $si.WorkingDirectory = $tmp
    # compilers started by full path, and what they build, still need their DLLs
    if (-not $Dlls) { $Dlls = Split-Path $Exe }
    $si.EnvironmentVariables['PATH'] = $Dlls + ';' + $env:PATH
    try { $p = [Diagnostics.Process]::Start($si) } catch { return @{ Code = -1; Text = '' } }
    $p.StandardInput.Close()
    $o = $p.StandardOutput.ReadToEndAsync(); $e = $p.StandardError.ReadToEndAsync()
    if (-not $p.WaitForExit($TimeoutMs)) { $p.Kill(); return @{ Code = -2; Text = 'timeout' } }
    return @{ Code = $p.ExitCode; Text = ($o.Result + $e.Result) }
}
function Get-FirstLine([string]$t) { (($t -split "`r?`n" | Where-Object { $_.Trim() } | Select-Object -First 1) -replace "`t", ' ').Trim() }
$pathDirs = @{}
foreach ($p in $env:PATH -split ';') { if ($p) { $pathDirs[$p.Trim('"').TrimEnd('\').ToLower()] = $true } }
function Add-Row($kind, $status, $target, $version, $path, $caps = '') {
    $in = if ($path -and $pathDirs[(Split-Path $path).ToLower()]) { 'yes' } else { 'no' }
    $rows.Add([pscustomobject]@{ kind = $kind; status = $status; target = $target; version = $version; path = $path; inpath = $in; caps = $caps })
}

# --- what a GNU-style compiler for this PC can do. Every check counts only if it is seen to work.
function Test-Native([string]$cc) {
    $d = Split-Path $cc; $n = 0
    function Build([string]$a) { Remove-Item "$tmp\p.exe"; (Invoke-Tool $cc "$a -o p.exe" 60000) }
    function Run([string]$a = '') { Invoke-Tool "$tmp\p.exe" $a 10000 $d }
    if ((Build 'run.c').Code -ne 0) { return @{ Status = 'compile-FAILED'; Caps = '' } }
    if ((Run).Code -ne 0 -or (Run 'x').Code -ne 1) { return @{ Status = 'link-ok'; Caps = '' } }
    $c = @()
    $cxx = $cc -replace 'gcc\.exe$', 'g++.exe' -replace 'clang\.exe$', 'clang++.exe' -replace '\\cc\.exe$', '\c++.exe'
    if ((Test-Path -LiteralPath $cxx) -and $cxx -ne $cc) {
        Remove-Item "$tmp\p.exe"
        if ((Invoke-Tool $cxx '-std=c++11 cxx.cpp -o p.exe' 60000).Code -eq 0 -and (Run).Code -eq 0) { $c += 'cxx' }
    }
    if ((Build '-g -fsanitize=address heap.c').Code -eq 0) { $r = Run; if ($r.Code -ne 0 -and $r.Text -match 'AddressSanitizer') { $c += 'asan' } }
    if ((Build '-fsanitize=undefined -fno-sanitize-recover=all overflow.c').Code -eq 0) { $r = Run; if ($r.Code -ne 0 -and $r.Text -match 'runtime error') { $c += 'ubsan' } }
    if ($c -notcontains 'ubsan') {
        foreach ($o in '-fsanitize-trap=undefined', '-fsanitize-undefined-trap-on-error') {
            if ((Build "-fsanitize=undefined $o overflow.c").Code -eq 0) { $r = Run; if ($r.Code -ne 0 -and $r.Text -notmatch 'reached') { $c += 'trap'; break } }
        }
    }
    if ((Build 'guard.c ut_guard.c').Code -eq 0) {
        if ((Run).Code -eq 0) { $r = Run 'over'; if ($r.Code -notin 0, 1, 2 -and $r.Text -notmatch 'reached') { $c += 'guard' } }
        if ((Run 'fixed').Code -eq 0) { $c += 'fixed' }
    }
    if ($c -contains 'guard' -and (Build '-DUT_GUARD_MALLOC heap.c ut_guard.c -Wl,--wrap=malloc -Wl,--wrap=calloc -Wl,--wrap=realloc -Wl,--wrap=free').Code -eq 0) {
        $r = Run; if ($r.Code -ne 0 -and $r.Text -notmatch 'reached') { $c += 'wrap' }
    }
    if (Test-Analyzer $cc) { $c += 'analyzer' }
    if ((Build '-m32 run.c').Code -eq 0 -and (Run).Code -eq 0) { $c += 'm32' }
    if ((Build '-DUT_MODEL_PRINT model.c').Code -eq 0) { $c += Get-FirstLine (Run).Text }
    return @{ Status = 'run-ok'; Caps = $c -join ',' }
}
function Test-Analyzer([string]$cc) {
    $a = if ($cc -match 'clang') { '--analyze analyzer.c' } else { '-fanalyzer -c analyzer.c -o a.o' }
    (Invoke-Tool $cc $a 60000).Text -match 'use-after-free|after it is freed'
}
# data model of a cross compiler, from its predefined macros
function Get-Model([string]$cc, [string]$opt) {
    $t = (Invoke-Tool $cc "$opt -dM -E run.c").Text
    if ($t -notmatch '__SIZEOF_POINTER__ (\d+)') { return '' }
    $ptr = $Matches[1]
    $v = @{}; foreach ($m in [regex]::Matches($t, '#define (__CHAR_BIT__|__SIZEOF_INT__|__SIZEOF_LONG__) (\d+)')) { $v[$m.Groups[1].Value] = $m.Groups[2].Value }
    $e = if ($t -match '__BYTE_ORDER__ __ORDER_BIG') { 'big' } else { 'little' }
    $s = if ($t -match '__CHAR_UNSIGNED__') { 'uchar' } else { 'schar' }
    'char{0},int{1},long{2},ptr{3},{4},{5}' -f $v['__CHAR_BIT__'], $v['__SIZEOF_INT__'], $v['__SIZEOF_LONG__'], $ptr, $e, $s
}
# vendor compilers: one plain compile, then ask for the data model with compile-only checks
function Test-Vendor([string]$cc, [string]$name) {
    $opt = switch -regex ($name) {
        '^(cl2000|cl6x|cl430|armcl)$' { "--include_path=`"$(Split-Path (Split-Path $cc))\include`" -c"; break }
        '^(armclang)$' { '--target=arm-arm-none-eabi -mcpu=cortex-m3 -c'; break }
        '^(tiarmclang)$' { '-mcpu=cortex-m3 -c'; break }
        '^(armcc)$' { '-c'; break }
        '^icc' { ' '; break }
        default { '' }
    }
    if (-not $opt) { return @{ Status = 'found-not-tried'; Note = ''; Caps = '' } }
    $r = Invoke-Tool $cc "$opt model.c" 60000
    if ($r.Code -ne 0) { return @{ Status = 'try-FAILED'; Note = (($r.Text -split "`r?`n" | Where-Object { $_ -match 'error|licen|fail' } | Select-Object -First 1) -replace "`t", ' '); Caps = '' } }
    $c = @()
    if ($opt -match '-c$') {
        foreach ($q in @('CHAR_BIT', 'char', @(8, 16)), @('INT', 'int', @(4, 2, 1)), @('LONG', 'long', @(4, 8, 2)), @('POINTER', 'ptr', @(4, 2, 8))) {
            foreach ($n in $q[2]) { if ((Invoke-Tool $cc "$($opt -replace '-c$', '') -DUT_IS_$($q[0])=$n -c model.c" 60000).Code -eq 0) { $c += "$($q[1])$n"; break } }
        }
    }
    return @{ Status = 'compile-ok'; Note = ''; Caps = $c -join ',' }
}

# --- folders to search: PATH first, then usual install locations
$pf = @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ } | Select-Object -Unique
$globs = @("$env:USERPROFILE\.unittest-c-cpp-skill\tools\*", "$env:USERPROFILE\.unittest-c-cpp-skill\tools\*\bin",
    "$env:USERPROFILE\.unittest-c-cpp-skill\tools\*\*\bin", "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\*\*\bin", "$env:LOCALAPPDATA\Microsoft\WinGet\Packages\*",
    'C:\msys64\*\bin', 'C:\msys64\opt\*\bin', 'C:\mingw*\bin', 'C:\w64devkit\bin', 'C:\cygwin*\bin',
    'C:\iar\*\*\bin', 'C:\iar\*\common\bin', 'C:\Keil*\ARM\ARMC*\bin', 'C:\Keil*\ARM\*\ARMC*\bin', 'C:\Keil*\UV4', "$env:LOCALAPPDATA\Keil_v5\ARM\ARMC*\bin", "$env:LOCALAPPDATA\Keil_v5\UV4",
    'C:\ti\ccs*\ccs\tools\compiler\*\bin', 'C:\ti\*cgt*\bin', 'C:\ti\ccs*\tools\compiler\*\bin',
    'C:\ST\STM32CubeIDE*\STM32CubeIDE\plugins\*gnu-tools*\tools\bin', 'C:\ghs\*',
    'C:\GCC\*\bin', 'C:\GCC\*\*\bin', 'C:\SysGCC\*\bin',
    "$env:APPDATA\xPacks\*\*\*\.content\bin", "$env:LOCALAPPDATA\xPacks\*\*\*\.content\bin",
    "$env:USERPROFILE\.platformio\packages\toolchain-*\bin", 'C:\Espressif\tools\*\*\*\bin')
foreach ($p in $pf) { $globs += "$p\LLVM\bin", "$p\qemu", "$p\CMake\bin", "$p\IAR Systems\*\*\bin", "$p\Arm GNU Toolchain*\*\bin", "$p\GNU Arm Embedded Toolchain\*\bin", "$p\NASM",
    "$p\Microsoft Visual Studio\*\*\VC\Tools\Llvm\x64\bin", "$p\Microsoft Visual Studio\*\*\Common7\IDE\CommonExtensions\Microsoft\CMake\*\bin", "$p\Microsoft Visual Studio\*\*\Common7\IDE\CommonExtensions\Microsoft\CMake\Ninja",
    "$p\Microchip\xc*\*\bin", "$p\Microchip\MPLABX\*\mplab_platform\bin", "$p\TASKING\*\*\bin", "$p\Dr. Memory\bin*" }
$dirs = @($env:PATH -split ';' | ForEach-Object { $_.Trim('"') }) + $ExtraDirs + @($ExtraDirs | ForEach-Object { "$_\bin" }) +
    @(Get-Item $globs | Where-Object PSIsContainer | ForEach-Object FullName)
if ($Only) { $dirs = @($Only | Where-Object { $_ -ne 'msvc' }) + @($Only | Where-Object { $_ -ne 'msvc' } | ForEach-Object { "$_\bin" }) }
$seen = @{}
$dirs = @($dirs | Where-Object { $_ -and (Test-Path -LiteralPath $_) } | ForEach-Object { (Get-Item -LiteralPath $_).FullName.TrimEnd('\') } |
    Where-Object { -not $seen[$_.ToLower()] -and ($seen[$_.ToLower()] = $true) })

$gnu = '^(cc|gcc|clang|.+-(gcc|clang))$'
$vendor = '^(icc(arm|riscv|avr|430|rx|rl78|rh850|stm8)|armclang|armcc|cl2000|cl6x|cl430|armcl|tiarmclang|ccrx|ccrl|ccrh|dcc|ctc|cctc|xc8-cc|ccarm|ccrh850|cctri)$'
$asm = '^(nasm|yasm|iasmarm|iasmriscv|armasm)$'
$emu = '^(qemu-system-(arm|aarch64|riscv32|riscv64|avr|tricore)|qemu-(arm|aarch64|riscv32|riscv64))$'
$sim = '^(cspybat|uv4|fvp_.+|vht_.+|mdb|cubesuite\+|dbgtc|simarm|sim850|simrh850|.+-run)$'
$tool = '^(cmake|ctest|ninja|make|mingw32-make|meson|gcov|gcovr|llvm-cov|opencppcoverage|drmemory)$'
$known = @{}
foreach ($d in $dirs) {
    if ($d -like "$env:SystemRoot*") { continue }
    foreach ($f in @([IO.Directory]::GetFiles($d, '*.exe')) + @([IO.Directory]::GetFiles($d, 'mdb.bat'))) {
        $n = [IO.Path]::GetFileNameWithoutExtension($f).ToLower()
        if ($n -match $gnu) {
            $m = (Get-FirstLine (Invoke-Tool $f '-dumpmachine').Text)
            $v = Get-FirstLine (Invoke-Tool $f '--version').Text
            # cc, gcc and x86_64-w64-mingw32-gcc of one folder are the same compiler
            $key = "$d|$m|$(($v -replace '^\S+\s*', ''))"
            if ($known[$key]) { Add-Row 'compiler' $known[$key].Status $known[$key].Target $v $f $known[$key].Caps; continue }
            $opt = ''
            if ($m -match '^riscv') { $opt = '-march=rv32imac -mabi=ilp32' }
            elseif ($m -match '^arm-none') { $opt = '-mcpu=cortex-m3 -mthumb' }
            if ($m -match '^(x86_64|i\d86)-.*(mingw|windows|cygwin|msys)') { $r = Test-Native $f }
            else {
                $r = @{ Status = 'compile-FAILED'; Caps = '' }
                if ((Invoke-Tool $f "$opt -c run.c -o t.o").Code -eq 0) {
                    $c = @(); if (Test-Analyzer $f) { $c += 'analyzer' }
                    $r = @{ Status = 'compile-ok'; Caps = (@($c) + (Get-Model $f $opt)) -join ',' }
                }
            }
            if ($m -match '^riscv') { $m = "$m (rv32 tried)" }
            $known[$key] = @{ Status = $r.Status; Target = $m; Caps = $r.Caps }
            Add-Row 'compiler' $r.Status $m $v $f $r.Caps
        }
        elseif ($n -match $vendor) { $r = Test-Vendor $f $n; Add-Row 'compiler' $r.Status $n $r.Note $f $r.Caps }
        elseif ($n -match $asm)    { Add-Row 'assembler' 'found-not-tried' $n '' $f }
        elseif ($n -match $emu)    { $r = Invoke-Tool $f '--version'; Add-Row 'emulator' $(if ($r.Code -eq 0) { 'starts' } else { 'FAILED' }) $n (Get-FirstLine $r.Text) $f }
        elseif ($n -match $sim)    { Add-Row 'simulator' 'found-not-tried' $n '' $f }
        elseif ($n -match $tool)   { $r = Invoke-Tool $f '--version'; Add-Row 'tool' $(if ($r.Code -eq 0) { 'starts' } else { 'FAILED' }) $n (Get-FirstLine $r.Text) $f }
    }
}

# --- Visual Studio: cl needs the environment set up by vcvars
$vw = $pf | ForEach-Object { "$_\Microsoft Visual Studio\Installer\vswhere.exe" } | Where-Object { Test-Path $_ } | Select-Object -First 1
if ($vw -and (-not $Only -or $Only -contains 'msvc')) {
    foreach ($vs in (& $vw -all -products * -property installationPath)) {
        foreach ($bat in 'vcvars64.bat', 'vcvars32.bat') {
            $vc = "$vs\VC\Auxiliary\Build\$bat"
            if (-not (Test-Path $vc)) { continue }
            $w = if ($bat -match '64') { 'v64' } else { 'v32' }
            [void](New-Item -ItemType Directory "$tmp\$w"); Copy-Item "$tmp\*.c", "$tmp\*.cpp", "$tmp\*.h" "$tmp\$w"
            $b = @("@echo off", "cd $w", 'set VSCMD_SKIP_SENDTELEMETRY=1', "call `"$vc`" >nul 2>nul", 'echo VER %VCToolsVersion%',
                'cl /nologo run.c /Fe:p.exe >nul || exit /b 1', 'echo LINKED', '.\p.exe || exit /b 2', '.\p.exe x && exit /b 2', 'echo RUNS',
                'cl /nologo /EHsc cxx.cpp /Fe:x.exe >nul && .\x.exe && echo CAP cxx',
                'cl /nologo /Zi /fsanitize=address heap.c /Fe:h.exe >nul 2>nul && .\h.exe >h.txt 2>&1',
                'findstr /C:"ERROR: AddressSanitizer" h.txt >nul 2>nul && echo CAP asan',
                'cl /nologo guard.c ut_guard.c /Fe:g.exe >nul && (', '  .\g.exe && (.\g.exe over >g.txt 2>&1 || (findstr /C:"reached" g.txt >nul || echo CAP guard))',
                '  .\g.exe fixed && echo CAP fixed', ')',
                'cl /nologo /analyze /c analyzer.c 2>&1 | findstr /C:"C6001" >nul && echo CAP analyzer',
                'cl /nologo /DUT_MODEL_PRINT model.c /Fe:m.exe >nul && (for /f %%m in (''.\m.exe'') do echo CAP %%m)', 'exit /b 0')
            [IO.File]::WriteAllLines("$tmp\$w.bat", $b, [Text.Encoding]::Default)
            $r = Invoke-Tool "$env:SystemRoot\System32\cmd.exe" "/d /c .\$w.bat" 120000
            $s = if ($r.Text -match '(?m)^RUNS') { 'run-ok' } elseif ($r.Text -match '(?m)^LINKED') { 'link-ok' } else { 'compile-FAILED' }
            $ver = if ($r.Text -match '(?m)^VER (\d[\d.]+)') { "MSVC $($Matches[1])" } else { 'MSVC' }
            $c = @([regex]::Matches($r.Text, '(?m)^CAP (\S+)') | ForEach-Object { $_.Groups[1].Value }) -join ','
            Add-Row 'compiler' $s $(if ($w -eq 'v64') { 'x64-msvc' } else { 'x86-msvc' }) $ver $vc $c
        }
    }
}
# --- other places where tests could run. Only noted: using them is the user's decision.
$wsl = "$env:SystemRoot\System32\wsl.exe"
if (-not $Only -and (Test-Path $wsl)) {
    $r = Invoke-Tool $wsl '-l -q'
    $names = ($r.Text -replace "`0", '') -split "`r?`n" | Where-Object { $_.Trim() -and $_ -notmatch 'docker-desktop' }
    if ($r.Code -eq 0 -and $names) { Add-Row 'place' 'found-not-tried' 'wsl' (Get-FirstLine ($names -join "`n")) $wsl }
}
foreach ($n in 'docker', 'podman' | Where-Object { -not $Only }) { $x = Get-Command "$n.exe" -CommandType Application | Select-Object -First 1; if ($x) { Add-Row 'place' 'found-not-tried' $n '' $x.Path } }
foreach ($n in 'CC', 'CXX', 'MSYSTEM', 'VSCMD_VER', 'SDKTARGETSYSROOT', 'OECORE_TARGET_SYSROOT') {
    $v = [Environment]::GetEnvironmentVariable($n); if ($v) { Add-Row 'env' 'set' $n $v '' }
}
Remove-Item -LiteralPath $tmp -Recurse -Force
}

# ---------------------------------------------------------------- decide
# The same rules are in detect.sh. Keep both alike: same table in, same lines out.
function Get-Decision([object[]]$rows, [bool]$windows) {
$out = New-Object Collections.Generic.List[string]
function Get-Ver($row) {
    if ($row.version -match '\)\s+(\d+(\.\d+)+)' -or $row.version -match '(\d+(\.\d+)+)') { return $Matches[1] }
    return '?'
}
function Get-Dir([string]$p) { $p -replace '[\\/][^\\/]*$', '' }
function Get-Base([string]$p) { ($p -replace '^.*[\\/]', '') -replace '\.exe$', '' }
# first hit, but one that is in PATH goes first
function Select-Row($set) { $set = @($set); $x = $set | Where-Object inpath -eq 'yes' | Select-Object -First 1; if ($x) { $x } else { $set | Select-Object -First 1 } }
function Put([string]$s, [string]$name, [string[]]$has, [string[]]$todo = @()) {
    $t = @($has | Where-Object { $_ }) -join '; '
    if ($todo) { $t += " | to do: $($todo -join '; ')" }
    $out.Add("$s`t$name`t$t")
}
$order = 'cxx', 'asan', 'ubsan', 'trap', 'guard', 'wrap', 'fixed', 'analyzer', 'm32'
function Get-Checks($row) { $h = $row.caps -split ','; $c = @($order | Where-Object { $_ -ne 'cxx' -and $h -contains $_ }); if ($c) { "can use: $($c -join ' ')" } else { 'can use: no extra checks' } }
function Get-ModelText($row) { $m = @($row.caps -split ',' | Where-Object { $_ -match '^(char|int|long|ptr)\d+$|^(big|little|schar|uchar)$' }); if ($m) { $m -join ' ' } else { '' } }
# MSYS2's own usr\bin tools expect POSIX paths and do not suit a native CMake
$tools = @($rows | Where-Object { $_.kind -eq 'tool' -and $_.status -eq 'starts' -and -not ($windows -and $_.path -match '[\\/]usr[\\/]bin[\\/]') })

# --- how to build. No CMake is no obstacle.
$mkName = if ($windows) { 'mingw32-make' } else { 'make' }
$cmake = Select-Row ($tools | Where-Object target -eq 'cmake')
$ninja = Select-Row ($tools | Where-Object target -eq 'ninja')
$mk = Select-Row ($tools | Where-Object target -eq $mkName)
$gen = if ($ninja -and ($ninja.inpath -eq 'yes' -or -not $mk -or $mk.inpath -eq 'no')) { $ninja } else { $mk }
$why = ''; $num = [version]'0.0'
if (-not $cmake) { $why = 'no cmake' }
else { [void][version]::TryParse((Get-Ver $cmake), [ref]$num); if ($num -lt [version]'3.15') { $why = "cmake $(Get-Ver $cmake) is older than 3.15" } elseif (-not $gen) { $why = "no ninja or $mkName" } }
if ($why) { Put 'DIRECT' 'build' @("${why}: call the compiler directly or use scripts/run_tests") }
else {
    $fix = @()
    if ($num -lt [version]'3.21') { $fix += 'no presets before cmake 3.21: use the plain cmake -S/-B commands' }
    if ($cmake.inpath -eq 'no') { $fix += "add to PATH: $(Get-Dir $cmake.path)" }
    if ($gen.target -ne 'ninja') { $fix += "set the preset generator to `"$(if ($windows) { 'MinGW Makefiles' } else { 'Unix Makefiles' })`"" }
    if ($gen.inpath -eq 'no') { $fix += "add to PATH: $(Get-Dir $gen.path)" }
    Put $(if ($fix) { 'SETUP' } else { 'READY' }) 'build' @("cmake $(Get-Ver $cmake)", "$($gen.target) $(Get-Ver $gen)") $fix
}

# --- compilers whose programs run here, one line per family
function Get-Family($row) {
    if ($row.target -eq 'x64-msvc') { 'msvc' } elseif ($row.target -eq 'x86-msvc') { 'msvc32' }
    elseif ("$($row.version) $(Get-Base $row.path)" -match 'clang') { 'clang' } else { 'gcc' }
}
$usable = @(); $blocked = @()
foreach ($fam in 'gcc', 'clang', 'msvc', 'msvc32') {
    $set = @($rows | Where-Object { $_.kind -eq 'compiler' -and $_.status -in 'run-ok', 'link-ok' -and (Get-Family $_) -eq $fam })
    $c = Select-Row ($set | Where-Object status -eq 'run-ok')
    if (-not $c) {
        $c = Select-Row $set
        if ($c) { $blocked += "pc-$fam"; Put 'BUILD-ONLY' "pc-$fam" @("$fam $(Get-Ver $c)", 'builds, but the new program does not run here') }
        continue
    }
    $todo = @()
    if ($fam -like 'msvc*') { $todo += "run first: $($c.path)" }
    elseif ($c.inpath -eq 'no') { $todo += "add to PATH: $(Get-Dir $c.path)" }
    $h = $c.caps -split ','
    Put $(if ($todo) { 'SETUP' } else { 'READY' }) "pc-$fam" @("$fam $(Get-Ver $c)", $(if ($h -notcontains 'cxx') { 'C only' }), (Get-Checks $c), (Get-ModelText $c)) $todo
    $usable += [pscustomobject]@{ Name = "pc-$fam"; Score = $(if ($h -contains 'asan') { 2 } elseif ($h -contains 'guard') { 1 } else { 0 }) }
}
if ($usable) {
    $names = foreach ($s in 2, 1, 0) { $usable | Where-Object Score -eq $s | ForEach-Object { $_.Name } }
    Put 'READY' 'pc' @("tests can run on this PC with: $($names -join ', ')")
}
elseif ($blocked) { Put 'BUILD-ONLY' 'pc' @('new programs do not run here, perhaps blocked by policy: do not work around it') }
else { Put 'MISSING' 'pc' @('no compiler for this PC (a compiler for another CPU cannot build PC tests)') }

# --- compilers for other CPUs
$done = @{}
$cross = @($rows | Where-Object { $_.kind -eq 'compiler' -and $_.status -eq 'compile-ok' })
function Get-Target($row) { if ($row.target -match '^riscv.*(elf|rv32)') { 'rv32' } elseif ($row.target -match '^arm-none-eabi') { 'cortex-m' } else { "target:$($row.target)" } }
foreach ($row in $cross) {
    $name = Get-Target $row
    if ($done[$name]) { continue }; $done[$name] = $true
    $c = Select-Row ($cross | Where-Object { (Get-Target $_) -eq $name })
    $q = if ($name -eq 'rv32') { 'qemu-system-riscv32' } elseif ($name -eq 'cortex-m') { 'qemu-system-arm' } else { '' }
    $qe = if ($q) { Select-Row ($rows | Where-Object { $_.kind -eq 'emulator' -and $_.status -eq 'starts' -and $_.target -eq $q }) }
    $label = if ($c.version) { "$(Get-Family $c) $(Get-Ver $c)" } else { Get-Base $c.path }
    $todo = @()
    if ($q -and $c.inpath -eq 'no') { $todo += "configure with -DUT_GCC_DIR=`"$((Get-Dir $c.path) -replace '\\', '/')`"" }
    if ($qe -and $qe.inpath -eq 'no' -and $qe.path -notmatch '[\\/]Program Files[\\/]qemu[\\/]|[\\/]\.unittest-c-cpp-skill[\\/]tools[\\/]') { $todo += "configure with -DUT_QEMU=`"$($qe.path -replace '\\', '/')`"" }
    $s = if (-not $qe) { 'BUILD-ONLY' } elseif ($todo) { 'SETUP' } else { 'READY' }
    Put $s $name @($label, $(if ($qe) { "qemu $(Get-Ver $qe)" } else { 'nothing found to run it' }), (Get-ModelText $c)) $todo
}
foreach ($row in $rows | Where-Object { $_.kind -eq 'compiler' -and $_.status -in 'found-not-tried', 'try-FAILED' }) {
    $name = "target:$($row.target)"; if ($done[$name]) { continue }; $done[$name] = $true
    if ($row.status -eq 'try-FAILED') { Put 'UNTRIED' $name @("trial compile failed: $($row.version)", 'check the licence and use the build command of the project') }
    else { Put 'UNTRIED' $name @('found; use the build command of the project') }
}
# --- things that may help but were not tried
foreach ($k in 'simulator', 'place') {
    foreach ($row in $rows | Where-Object kind -eq $k) {
        $name = "${k}:$($row.target)"; if ($done[$name]) { continue }; $done[$name] = $true
        Put 'UNTRIED' $name @($(if ($k -eq 'simulator') { "found: $($row.path)" } else { 'found; ask the user before using it' }))
    }
}
# --- traps
foreach ($row in $cross) {
    if ($row.caps -match '(^|,)char(\d+)' -and $Matches[2] -ne '8' -and -not $done["w$($row.target)"]) {
        $done["w$($row.target)"] = $true; Put 'WARN' "target:$($row.target)" @("char has $($Matches[2]) bits: results from the PC do not carry over")
    }
}
$cc = $rows | Where-Object { $_.kind -eq 'env' -and $_.target -eq 'CC' } | Select-Object -First 1
$sdk = $rows | Where-Object { $_.kind -eq 'env' -and $_.target -in 'SDKTARGETSYSROOT', 'OECORE_TARGET_SYSROOT' } | Select-Object -First 1
if ($sdk) { Put 'WARN' 'env' @("this shell is set up for a target SDK, CC=$(if ($cc) { $cc.version }): give the PC compiler by full path") }
$out
}

# ----------------------------------------------------------------
if ($From) {
    $text = [IO.File]::ReadAllLines((Get-Item -LiteralPath $From).FullName)
    $windows = [bool]($text | Where-Object { $_ -match '^# .*\bos=windows\b' })
    foreach ($l in $text) {
        if (-not $l -or $l[0] -eq '#') { if ($l -eq '# verdicts') { break }; continue }
        $f = $l.Split("`t") + @('') * 7
        $rows.Add([pscustomobject]@{ kind = $f[0]; status = $f[1]; target = $f[2]; version = $f[3]; path = $f[4]; inpath = $f[5]; caps = $f[6] })
    }
    $verdict = @(Get-Decision $rows $windows)
    $verdict
}
else {
    Invoke-Survey
    $verdict = @(Get-Decision $rows $true)
    # kept in search order: the first of several is the one PATH would give
    $lines = @("# host=$env:COMPUTERNAME os=windows date=$(Get-Date -Format s)", $columns) +
        @($rows | ForEach-Object { $_.kind, $_.status, $_.target, $_.version, $_.path, $_.inpath, $_.caps -join "`t" }) + @('# verdicts') + $verdict
    $lines
    if (-not $NoSave -and -not $Only) {
        $dir = Join-Path $env:USERPROFILE '.unittest-c-cpp-skill'
        [void](New-Item -ItemType Directory -Force $dir)
        [IO.File]::WriteAllLines("$dir\toolchains.tsv", $lines, (New-Object Text.UTF8Encoding $false))
        "# saved: $dir\toolchains.tsv"
    }
}
if ($verdict -match "^READY`tpc`t") { exit 0 } else { exit 1 }
