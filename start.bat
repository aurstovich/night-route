@echo off
setlocal
cd /d "%~dp0"
if exist "build\NightRoute.exe" (
    start "" "build\NightRoute.exe"
    exit /b 0
)
set "GODOT=E:\tools\Godot\Godot_v4.7.2-stable_win64.exe"
if not exist "%GODOT%" (
    echo Godot 4.7.2 not found at %GODOT%
    echo Run this project from the Godot editor or edit start.bat.
    pause
    exit /b 1
)
start "" "%GODOT%" --path "%~dp0"
