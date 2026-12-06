@echo off
REM ============================================================
REM  One-click UPLOAD: build (optional) and push the APK to
REM  Lanzou Cloud + Quark Pan.
REM
REM  This file is intentionally ASCII-only. cmd.exe decodes a .bat
REM  with the codepage active when it reads each line, so Chinese
REM  text here gets split mid-character (and can even break
REM  parenthesised blocks into bogus commands). All Chinese
REM  messages come from scripts\publish\upload_all.py instead.
REM
REM  Usage:
REM    double-click                      upload the existing APK
REM    drag an .apk onto this file       upload that file
REM    "upload.bat" --build              rebuild then upload
REM ============================================================
setlocal
cd /d "%~dp0"

set "PY=backend\.venv\Scripts\python.exe"
if not exist "%PY%" set "PY=python"

"%PY%" scripts\publish\upload_all.py %*
set "RC=%errorlevel%"

echo.
echo [exit code %RC%]  0=all ok  3=partly failed  2=config or build problem
if "%~1"=="" pause
exit /b %RC%
