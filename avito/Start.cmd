@echo off
cd /d "%~dp0"
powershell.exe -NoProfile -File "%~dp0Report.ps1"
pause
