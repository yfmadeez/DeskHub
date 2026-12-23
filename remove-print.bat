@echo off
echo Removing DeskHub printing...
powershell -NoProfile -ExecutionPolicy Bypass -File "%~dp0remove-print.ps1"
echo Done.
pause
