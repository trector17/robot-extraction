@echo off
rem ---------------------------------------------------------------------------
rem  Ops-Dashboard.bat - start the Scrapline ops dashboard (live production
rem  dashboard + swarm command center) and open it in your browser.
rem
rem    Double-click              -> serve on http://127.0.0.1:8765/ and open it
rem    Ops-Dashboard.bat 9000    -> use another port
rem
rem  Localhost only. Close this window (or Ctrl+C) to stop the server.
rem  Python: C:\Python314\python.exe, else "py -3", else "python" on PATH.
rem  Settings: tools\ops\ops_config.json (see ops_config.example.json).
rem ---------------------------------------------------------------------------
setlocal
cd /d "%~dp0"

set "PY=C:\Python314\python.exe"
set "PYARGS="
if exist "%PY%" goto havepy
where py >nul 2>nul
if not errorlevel 1 (
    set "PY=py"
    set "PYARGS=-3"
    goto havepy
)
where python >nul 2>nul
if not errorlevel 1 (
    set "PY=python"
    goto havepy
)
echo.
echo  Could not find Python 3 (tried C:\Python314\python.exe, py -3, python).
echo  Install Python 3 from python.org, then run this again.
echo.
pause
exit /b 1

:havepy
set "PORT=8765"
if not "%~1"=="" set "PORT=%~1"

title Scrapline Ops Dashboard (port %PORT%)
echo  Starting the ops dashboard on http://127.0.0.1:%PORT%/ ...
"%PY%" %PYARGS% "%~dp0tools\ops\ops_server.py" --port %PORT% --open
if errorlevel 1 (
    echo.
    echo  The server stopped with an error (see above^).
    pause
)
endlocal
