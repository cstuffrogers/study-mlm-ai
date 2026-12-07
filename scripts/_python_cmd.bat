@echo off
REM ============================================================
REM  Locate a usable Python **3** interpreter for the .bat launchers.
REM
REM  Why this exists: the old launchers only ran `where python`, which
REM  succeeds even on machines where "python" is the Microsoft Store
REM  placeholder (WindowsApps\python.exe). That placeholder prints NOTHING
REM  in a console window - it just opens the Microsoft Store - so the user
REM  saw an empty window with only "Press any key to continue".
REM  So instead of trusting `where`, we actually execute the interpreter.
REM
REM  Output (set in the caller environment):
REM    PY_CMD  command to use, e.g.  python   /  py -3  /  python3
REM    PY_VER  version string, e.g.  3.12.4
REM    PY_OLD  first non-3 interpreter found (for the error message)
REM  Exit code: 0 = found, 1 = nothing usable
REM ============================================================
set "PY_CMD="
set "PY_VER="
set "PY_OLD="
set "_PROBE=%TEMP%\xxmz_pyprobe_%RANDOM%_%RANDOM%.txt"

call :probe "python"
if defined PY_CMD goto :finish
call :probe "py -3"
if defined PY_CMD goto :finish
call :probe "python3"
if defined PY_CMD goto :finish

del "%_PROBE%" >nul 2>nul
exit /b 1

:probe
set "_V="
set "_M="
%~1 -c "import sys;v=sys.version_info;print(str(v[0])+'.'+str(v[1])+'.'+str(v[2]))" >"%_PROBE%" 2>nul
if errorlevel 1 exit /b 0
for /f "usebackq delims=" %%v in ("%_PROBE%") do if not defined _V set "_V=%%v"
if not defined _V exit /b 0
for /f "tokens=1 delims=." %%m in ("%_V%") do set "_M=%%m"
if not "%_M%"=="3" (
    if not defined PY_OLD set "PY_OLD=%~1 %_V%"
    exit /b 0
)
set "PY_CMD=%~1"
set "PY_VER=%_V%"
exit /b 0

:finish
del "%_PROBE%" >nul 2>nul
exit /b 0
