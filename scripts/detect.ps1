# Lists C/C++/ASM compilers, QEMU and build tools on this PC, with a small
# trial compile for each compiler it knows how to drive. Read-only apart from the
# report file and a temporary folder. No network, no admin rights.  SPDX: MIT-0
#   powershell -NoProfile -ExecutionPolicy Bypass -File detect.ps1 [-ExtraDirs dir1,dir2] [-NoSave]
# Report: <home>\.unittest-c-cpp-skill\toolchains.tsv  (kind, status, target, version, path)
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
function Add-Row($kind, $status, $target, $version, $path) {
    $rows.Add([pscustomobject]@{ kind = $kind; status = $status; target = $target; version = $version; path = $path })
}

# --- folders to search: PATH first, then usual install locations
$pf = @($env:ProgramFiles, ${env:ProgramFiles(x86)}) | Where-Object { $_ } | Select-Object -Unique
$globs = @("$env:USERPROFILE\.unittest-c-cpp-skill\tools\*", "$env:USERPROFILE\.unittest-c-cpp-skill\tools\*\bin",
    'C:\msys64\*\bin', 'C:\msys64\opt\*\bin', 'C:\mingw*\bin', 'C:\w64devkit\bin',
    'C:\iar\*\*\bin', 'C:\Keil*\ARM\ARMC*\bin', 'C:\Keil*\ARM\*\ARMC*\bin', "$env:LOCALAPPDATA\Keil_v5\ARM\ARMC*\bin",
    'C:\ti\ccs*\ccs\tools\compiler\*\bin', 'C:\ti\*cgt*\bin', 'C:\ti\ccs*\tools\compiler\*\bin',
    'C:\ST\STM32CubeIDE*\STM32CubeIDE\plugins\*gnu-tools*\tools\bin',
    'C:\GCC\*\bin', 'C:\GCC\*\*\bin', 'C:\SysGCC\*\bin',
    "$env:APPDATA\xPacks\*\*\*\.content\bin", "$env:LOCALAPPDATA\xPacks\*\*\*\.content\bin",
    "$env:USERPROFILE\.platformio\packages\toolchain-*\bin", 'C:\Espressif\tools\*\*\*\bin')
foreach ($p in $pf) { $globs += "$p\LLVM\bin", "$p\qemu", "$p\CMake\bin", "$p\IAR Systems\*\*\bin", "$p\Arm GNU Toolchain*\*\bin", "$p\GNU Arm Embedded Toolchain\*\bin", "$p\NASM" }
$dirs = @($env:PATH -split ';') + $ExtraDirs + @($ExtraDirs | ForEach-Object { "$_\bin" }) +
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
        elseif ($n -match $emu)    { Add-Row 'emulator' 'found-not-tried' $n '' $f }
        elseif ($n -match $tool)   { Add-Row 'tool' 'found-not-tried' $n '' $f }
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

$lines = @("# host=$env:COMPUTERNAME os=windows date=$(Get-Date -Format s)", "# kind`tstatus`ttarget`tversion`tpath") +
    @($rows | Sort-Object kind, target, path | ForEach-Object { $_.kind, $_.status, $_.target, $_.version, $_.path -join "`t" })
$lines
if (-not $NoSave) {
    $out = Join-Path $env:USERPROFILE '.unittest-c-cpp-skill'
    [void](New-Item -ItemType Directory -Force $out)
    [IO.File]::WriteAllLines("$out\toolchains.tsv", $lines, (New-Object Text.UTF8Encoding $false))
    "# saved: $out\toolchains.tsv"
}
if (-not ($rows | Where-Object { $_.kind -eq 'compiler' -and $_.status -ne 'compile-FAILED' })) { '# NO USABLE COMPILER FOUND'; exit 1 }
exit 0
