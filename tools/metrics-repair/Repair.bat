@echo off
setlocal
cd /d "%~dp0"
title StepMania RPC Sections v0.3.1 - Metrics Repair
powershell.exe -NoProfile -ExecutionPolicy Bypass -File "%~dp0Patcher.ps1"
if errorlevel 1 echo.
echo.
pause
