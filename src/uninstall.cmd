@echo off
title Remove WiFi AutoLogin
cd /d "%TEMP%"
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0install.ps1" -Uninstall
if errorlevel 1 (
  echo Something went wrong. See the message above.
  if not defined AUTOLOGIN_QUIET pause
  exit /b 1
)
if not defined AUTOLOGIN_QUIET pause
(goto) 2>nul & del "%~f0" & rd "%~dp0." 2>nul
