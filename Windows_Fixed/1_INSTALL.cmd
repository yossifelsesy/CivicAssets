@echo off
setlocal EnableDelayedExpansion
cd /d "%~dp0" || exit /b 1
echo Fresh installation only. Use a separate SQL instance without FixedAssetManagementDB.
call server.cmd
cd /d "%~dp0..\Source" || exit /b 1
"%~dp0FixedAssets.exe" --install-db
if errorlevel 1 (
 echo Setup failed. Check the message above before proceeding.
 pause
 exit /b 1
)
echo Start with 2_START.cmd and enter the same instance.
pause
