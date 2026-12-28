@echo off
setlocal
title WiFi AutoLogin
set "SETUP_FILE=%~f0"
powershell.exe -NoProfile -STA -ExecutionPolicy Bypass -Command "$t=[IO.File]::ReadAllText($env:SETUP_FILE); & ([scriptblock]::Create(($t -split '(?m)^#==(?:SETUP|FILES)==\r?$')[1]))"
set "RESULT=%ERRORLEVEL%"
if not defined AUTOLOGIN_QUIET pause
exit /b %RESULT%
#==SETUP==
$ErrorActionPreference = 'Stop'
try {
    $dir = Join-Path $env:USERPROFILE 'autologin-script'
    [void](New-Item -ItemType Directory -Force $dir)
    $parts = [regex]::Split($t, '(?m)^#==FILE (\S+)==\r?\n')
    for ($i = 1; $i -lt $parts.Count; $i += 2) {
        [IO.File]::WriteAllText((Join-Path $dir $parts[$i]), $parts[$i + 1], [Text.Encoding]::ASCII)
    }
    . (Join-Path $dir 'common.ps1')
    if (-not (Get-Portal) -or -not [AutoLogin.Native]::Load($CredTarget)) {
        & (Join-Path $dir 'change-password.ps1')
    }
    & (Join-Path $dir 'install.ps1')
    if (-not (Get-Portal) -or -not [AutoLogin.Native]::Load($CredTarget)) { Write-Host 'No login saved. Use the desktop shortcut to add it.' }
} catch {
    Write-Host "Setup failed: $($_.Exception.Message)"
    exit 1
}
#==FILES==
