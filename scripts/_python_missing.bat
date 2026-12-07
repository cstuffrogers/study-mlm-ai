@echo off
REM ============================================================
REM  Shared "no usable Python 3" help text (called by the install/start/stop launchers).
REM  English-only on purpose: the console codepage may still be GBK here.
REM ============================================================
echo.
echo [ERROR] No usable Python 3 interpreter found on this computer.
echo.
if defined PY_OLD echo         Found only: %PY_OLD%  -^> this needs Python 3.
if defined PY_OLD echo.
echo   Most common cause: "python" on PATH is the Microsoft Store
echo   placeholder (%%LOCALAPPDATA%%\Microsoft\WindowsApps\python.exe).
echo   It prints nothing and installs nothing - it only opens the Store,
echo   which is exactly why this window looked empty.
echo.
echo   What this window could find:
where python 2>nul || echo         - no "python" command on PATH
where py 2>nul     || echo         - no "py" launcher on PATH
echo.
echo   Fix it in 4 steps:
echo     1. Install Python 3.10+ from https://www.python.org/downloads/windows/
echo     2. On the installer's FIRST screen tick "Add python.exe to PATH".
echo     3. If typing "python" opens the Microsoft Store, go to
echo        Settings - Apps - Advanced app settings - App execution aliases
echo        and switch OFF "python.exe" and "python3.exe".
echo     4. Close this window, open a NEW one (PATH edits need a new
echo        console) and run the installer again.
echo.
echo   Note: a working copy of this project can also be run on any machine
echo   that has a real Python 3; nothing here is tied to one computer.
echo.
pause
exit /b 1
