@echo off
powershell.exe -NoProfile -ExecutionPolicy Bypass -STA -File "%~dp0build-launcher.ps1" -ChooseIcon
if errorlevel 1 pause
