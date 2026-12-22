@echo off
chcp 65001 >nul
title 琴譜館 OpusNote 啟動器
set "DIR=%~dp0"
set "URL=http://127.0.0.1:8765/"

:: Start local PowerShell server in background if port 8765 isn't already listening
powershell -NoProfile -Command "try { (New-Object Net.Sockets.TcpClient('127.0.0.1', 8765)).Close(); exit 0 } catch { exit 1 }"
if errorlevel 1 (
  start "OpusNote Server" /MIN powershell -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "%DIR%server.ps1" -Port 8765
  timeout /t 2 /nobreak >nul
)

:: Prefer Edge or Chrome in standalone App window mode (desktop app experience)
if exist "%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe" (
  start "" "%ProgramFiles(x86)%\Microsoft\Edge\Application\msedge.exe" --app=%URL%
  exit /b 0
)
if exist "%ProgramFiles%\Microsoft\Edge\Application\msedge.exe" (
  start "" "%ProgramFiles%\Microsoft\Edge\Application\msedge.exe" --app=%URL%
  exit /b 0
)
if exist "%ProgramFiles%\Google\Chrome\Application\chrome.exe" (
  start "" "%ProgramFiles%\Google\Chrome\Application\chrome.exe" --app=%URL%
  exit /b 0
)
if exist "%LocalAppData%\Google\Chrome\Application\chrome.exe" (
  start "" "%LocalAppData%\Google\Chrome\Application\chrome.exe" --app=%URL%
  exit /b 0
)

start "" "%URL%"
