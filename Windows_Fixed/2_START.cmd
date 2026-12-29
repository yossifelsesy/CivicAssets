@echo off
setlocal EnableDelayedExpansion
cd /d "%~dp0"
call server.cmd
echo Leave this window open. Press Ctrl+C to stop the server.
echo Open http://127.0.0.1:5188 in Edge or Chrome. If necessary, wait and refresh.
start "" "http://127.0.0.1:5188"
FixedAssets.exe
pause
