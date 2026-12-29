@echo off
setlocal DisableDelayedExpansion
cd /d "%~dp0" || exit /b 1
if not exist FixedAssets.exe (
 echo Extract the entire project before running START.cmd.
 pause
 exit /b 1
)
if not exist "%ProgramFiles%\dotnet\shared\Microsoft.AspNetCore.App\8.*" (
 echo This build requires the ASP.NET Core 8 Runtime for Windows x64.
 echo If it is installed in a custom location, the application may still start.
)
FixedAssets.exe --install-db
if errorlevel 1 echo Startup failed. See the message above and START_HERE.txt.
pause
