@echo off
REM ============================================================
REM  One-click START - Marxist Philosophy Learning System
REM ============================================================
chcp 65001 >nul
cd /d "%~dp0"

REM  Prefer the interpreter inside backend\.venv (that is where the deps are).
set "PYEXE="
if exist "%~dp0backend\.venv\Scripts\python.exe" (
    set PYEXE="%~dp0backend\.venv\Scripts\python.exe"
    goto run
)

REM  No venv yet: fall back to any real Python 3 (see scripts\_python_cmd.bat).
call "%~dp0scripts\_python_cmd.bat"
if errorlevel 1 goto nopython
set PYEXE=%PY_CMD%

:run
REM  Optional flag: --rebuild forces a frontend rebuild even if build/web exists
%PYEXE% "%~dp0scripts\oneclick.py" start %*
set "RC=%ERRORLEVEL%"
echo.
if not "%RC%"=="0" echo [ERROR] Start ended with exit code %RC%. See the messages above.
echo.
pause
exit /b %RC%

:nopython
call "%~dp0scripts\_python_missing.bat"
exit /b 1
