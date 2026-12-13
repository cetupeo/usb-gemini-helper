$ErrorActionPreference = "Stop"

$ahkCandidates = @(
    "$env:LOCALAPPDATA\Programs\AutoHotkey\v2\AutoHotkey64.exe",
    "C:\Program Files\AutoHotkey\v2\AutoHotkey64.exe"
)
$compilerCandidates = @(
    "$env:LOCALAPPDATA\Programs\AutoHotkey\Compiler\Ahk2Exe.exe",
    "C:\Program Files\AutoHotkey\Compiler\Ahk2Exe.exe"
)

$ahk = $ahkCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1
$ahk2exe = $compilerCandidates | Where-Object { Test-Path $_ } | Select-Object -First 1

if (-not $ahk) {
    Write-Error "AutoHotkey v2 (AutoHotkey64.exe) не найден. Установите AutoHotkey v2 с https://www.autohotkey.com/"
}
if (-not $ahk2exe) {
    Write-Error "Ahk2Exe.exe не найден. Установите компилятор через AutoHotkey Dash -> Compile."
}

$inFile = Join-Path $PSScriptRoot "gemini_helper.ahk"
$outFile = Join-Path $PSScriptRoot "gemini_helper.exe"

Write-Host "Компиляция $inFile -> $outFile ..."
$p = Start-Process $ahk2exe -ArgumentList "/in `"$inFile`" /out `"$outFile`" /base `"$ahk`" /silent verbose" -Wait -PassThru -NoNewWindow
if ($p.ExitCode -ne 0) {
    Write-Error "Ошибка компиляции (код $($p.ExitCode))"
}

Write-Host "Готово: $outFile"
