@echo off
REM ============================================================
REM  Locate a usable Python **3** interpreter for the .bat launchers.
REM
REM  Two hard-won lessons are baked in here:
REM   1. `where python` is NOT proof: on many machines "python" is the
REM      Microsoft Store placeholder (WindowsApps\python.exe). It prints
REM      nothing and only opens the Store, so the old launchers showed an
REM      empty window with just "Press any key to continue".
REM      -> we actually EXECUTE every candidate and read sys.version_info.
REM   2. A session PATH cannot see a just-installed Python, and python.org
REM      installs to %LOCALAPPDATA%\Programs\Python\Python3xx by default.
REM      -> we also probe those folders, newest first.
REM
REM  Output (set in the caller environment):
REM    PY_CMD  ready-to-use command, quotes included, e.g.
REM              "C:\Users\me\AppData\Local\Programs\Python\Python312\python.exe"
REM              "C:\...\py.exe" -3
REM    PY_VER  version string, e.g. 3.12.10
REM    PY_OLD  first non-3 interpreter found (for the error message)
REM  Exit code: 0 = found, 1 = nothing usable
REM ============================================================
set "PY_CMD="
set "PY_VER="
set "PY_OLD="
set "_PROBE=%TEMP%\xxmz_pyprobe_%RANDOM%_%RANDOM%.txt"

REM A) everything named python/python3 on PATH, in PATH order
for /f "delims=" %%P in ('where python 2^>nul') do call :try "%%P"
if defined PY_CMD goto :finish
for /f "delims=" %%P in ('where python3 2^>nul') do call :try "%%P"
if defined PY_CMD goto :finish

REM B) the "py" launcher (asks it explicitly for Python 3)
for /f "delims=" %%P in ('where py 2^>nul') do call :try "%%P" -3
if defined PY_CMD goto :finish
if exist "%LOCALAPPDATA%\Programs\Python\Launcher\py.exe" call :try "%LOCALAPPDATA%\Programs\Python\Launcher\py.exe" -3
if defined PY_CMD goto :finish

REM C) official python.org install locations (user-level, then machine-level)
call :scan_dir "%LOCALAPPDATA%\Programs\Python"
if defined PY_CMD goto :finish
call :scan_dir "%ProgramFiles%\Python3"
if defined PY_CMD goto :finish
call :scan_dir "%ProgramFiles%\Python"

del "%_PROBE%" >nul 2>nul
exit /b 1

:scan_dir
if not exist "%~1" exit /b 0
for /f "delims=" %%D in ('dir /b /o-n "%~1\Python3*" 2^>nul') do call :try "%~1\%%D\python.exe"
exit /b 0

:try
REM  %1 = executable path (quoted), %2 = optional extra args (e.g. -3)
if defined PY_CMD exit /b 0
if not exist "%~1" exit /b 0
set "_V="
set "_M="
"%~1" %~2 -c "import sys;v=sys.version_info;print(str(v[0])+'.'+str(v[1])+'.'+str(v[2]))" >"%_PROBE%" 2>nul
if errorlevel 1 exit /b 0
for /f "usebackq delims=" %%v in ("%_PROBE%") do if not defined _V set "_V=%%v"
if not defined _V exit /b 0
for /f "tokens=1 delims=." %%m in ("%_V%") do set "_M=%%m"
if not "%_M%"=="3" (
    if not defined PY_OLD set "PY_OLD=%~1 %_V%"
    exit /b 0
)
set PY_CMD="%~1" %~2
set "PY_VER=%_V%"
exit /b 0

:finish
del "%_PROBE%" >nul 2>nul
exit /b 0
