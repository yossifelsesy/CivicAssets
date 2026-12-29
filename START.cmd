@echo off
setlocal DisableDelayedExpansion
cd /d "%~dp0" || exit /b 1
call "Windows_Fixed\2_START.cmd"
