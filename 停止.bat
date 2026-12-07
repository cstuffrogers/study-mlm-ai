@echo off
REM  Stop the Marxist Philosophy Learning System (frees ports 8190 / 8080)
chcp 65001 >nul
cd /d "%~dp0"

REM  Prefer the venv interpreter, then any real Python 3 on PATH.
set "PYEXE="
if exist "%~dp0backend\.venv\Scripts\python.exe" (
    set PYEXE="%~dp0backend\.venv\Scripts\python.exe"
    goto run
)

call "%~dp0scripts\_python_cmd.bat"
if errorlevel 1 goto nopython
set PYEXE=%PY_CMD%

:run
%PYEXE% "%~dp0scripts\oneclick.py" stop
echo.
pause
exit /b 0

:nopython
call "%~dp0scripts\_python_missing.bat"
exit /b 1
