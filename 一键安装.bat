@echo off
REM ============================================================
REM  One-click INSTALL - Marxist Philosophy Learning System
REM  (English-only text in .bat to avoid GBK console issues;
REM   all Chinese UI text is printed by scripts\oneclick.py)
REM
REM  Flow:
REM    1. find a real Python 3 (execute candidates, do not trust `where`)
REM    2. none? install it automatically: winget, else download the official
REM       installer from 3 mirrors and run it silently (user-level, no admin)
REM    3. find again, then run scripts\oneclick.py install
REM  Everything is appended to .xxmz-install.log next to this file.
REM ============================================================
chcp 65001 >nul
cd /d "%~dp0"

set "LOG=%~dp0.xxmz-install.log"
>>"%LOG%" echo.
>>"%LOG%" echo ================ one-click install %DATE% %TIME% ================

call "%~dp0scripts\_python_cmd.bat"
set "PR=%ERRORLEVEL%"
>>"%LOG%" echo [probe] rc=%PR% PY_CMD=%PY_CMD% PY_VER=%PY_VER% PY_OLD=%PY_OLD%
if "%PR%"=="0" goto havepython

echo.
echo [INFO] No usable Python 3 on this machine - installing it automatically,
echo        no admin rights needed. Do not close this window (1-3 minutes).
echo.
set "PS=%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe"
if not exist "%PS%" set "PS=powershell"
"%PS%" -NoProfile -ExecutionPolicy Bypass -File "%~dp0scripts\_install_python.ps1"
set "P1=%ERRORLEVEL%"
>>"%LOG%" echo [installer] rc=%P1%
if not "%P1%"=="0" goto nopython

echo.
echo [INFO] Re-detecting Python ...
call "%~dp0scripts\_python_cmd.bat"
set "PR2=%ERRORLEVEL%"
>>"%LOG%" echo [probe2] rc=%PR2% PY_CMD=%PY_CMD% PY_VER=%PY_VER%
if not "%PR2%"=="0" goto nopython

:havepython
echo [INFO] Python %PY_VER%  (command: %PY_CMD%)
>>"%LOG%" echo [use] PY_CMD=%PY_CMD% PY_VER=%PY_VER%
echo.

%PY_CMD% "%~dp0scripts\oneclick.py" install %*
set "RC=%ERRORLEVEL%"
>>"%LOG%" echo [oneclick] rc=%RC%

echo.
if "%RC%"=="0" goto ok
echo [ERROR] Install ended with exit code %RC%. See the messages above.

:ok
echo Log saved to: %LOG%
echo.
pause
exit /b %RC%

:nopython
echo Log saved to: %LOG%
call "%~dp0scripts\_python_missing.bat"
exit /b 1
