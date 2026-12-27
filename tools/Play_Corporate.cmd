@echo off
setlocal
pushd "%~dp0.." || exit /b 1
for /f "tokens=2 delims=:" %%G in ('chcp') do set "previous=%%G"
chcp 65001 >nul
if not exist ".local" mkdir ".local"
set "runtime=.local\lua54\lua54.exe"
if not exist "%runtime%" set "runtime=lua.exe"
"%runtime%" "tools\play_corporate.lua"
if errorlevel 1 pause
if defined previous chcp %previous% >nul
popd
endlocal
