@echo off
REM ============================================================
REM  One-click INSTALL - Marxist Philosophy Learning System
REM  (English-only text in .bat to avoid GBK console issues;
REM   all Chinese UI text is printed by scripts\oneclick.py)
REM
REM  Flow:
REM    1. find a real Python 3 (execute candidates, do not trust `where`)
REM    2. none? download + silently install Python 3.12 (user-level, no admin)
REM    3. find again, then run scripts\oneclick.py install
REM ============================================================
chcp 65001 >nul
cd /d "%~dp0"

call "%~dp0scripts\_python_cmd.bat"
if not errorlevel 1 goto havepython

echo [INFO] No usable Python 3 on this machine.
echo        Downloading and installing Python 3.12 now (user-level, no admin,
echo        ~27 MB). Do not close this window.
echo.
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS%" set "PS=powershell"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\_install_python.ps1"
if errorlevel 1 goto nopython

echo.
echo [INFO] Re-detecting Python ...
call "%~dp0scripts\_python_cmd.bat"
if errorlevel 1 goto nopython

:havepython
echo [INFO] Python %PY_VER%  (command: %PY_CMD%)
echo.

%PY_CMD% "%~dp0scripts\oneclick.py" install %*
set "RC=%ERRORLEVEL%"

echo.
if not "%RC%"=="0" echo [ERROR] Install ended with exit code %RC%. See the messages above.
echo.
pause
exit /b %RC%

:nopython
call "%~dp0scripts\_python_missing.bat"
exit /b 1
