@echo off
REM Runs the full benchmark sweep and leaves the results in results\.
REM
REM Godot is looked for in this order:
REM   1. the GODOT environment variable, if you have it set
REM   2. "godot" on the PATH
REM If it is not found either way, it warns and exits instead of failing
REM with a system error halfway through.
REM
REM Uses %~dp0 so it does not depend on paths with accents.

setlocal
cd /d "%~dp0"
if not exist results mkdir results

if defined GODOT goto :tengo_godot
where godot >nul 2>&1 && (set "GODOT=godot" & goto :tengo_godot)
echo Godot was not found.
echo Put the path to the executable in the GODOT variable, for example:
echo     set GODOT=C:\path\to\Godot_v4.7.1-stable_win64_console.exe
echo or make "godot" reachable from the PATH.
exit /b 1

:tengo_godot
echo Using Godot: %GODOT%
echo This takes several hours. Progress: type results\barrido.log
"%GODOT%" --headless --path . res://game/benchmark_runner.tscn -- --repeats 5 --parallel 16 --speed 60 --out res://results > results\barrido.log 2>&1
echo FINISHED_WITH_CODE_%ERRORLEVEL% >> results\barrido.log
type results\barrido.log | findstr /C:"rows recorded" /C:"FINISHED_WITH_CODE"
endlocal
