@echo off
REM ============================================================
REM  One-click INSTALL - Marxist Philosophy Learning System
REM  (English-only text in .bat to avoid GBK console issues;
REM   all Chinese UI text is printed by scripts\oneclick.py)
REM ============================================================
chcp 65001 >nul
cd /d "%~dp0"

REM  Actually run the candidate interpreter instead of trusting `where python`:
REM  on many machines "python" is only the Microsoft Store placeholder, which
REM  prints nothing and makes this window look empty.
call "%~dp0scripts\_python_cmd.bat"
if errorlevel 1 goto nopython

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
