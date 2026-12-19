@echo off
rem ---------------------------------------------------------------------------
rem  Playtest.bat - pull the latest code and launch the game in Godot 4.8.
rem
rem    Double-click            -> pull, re-import, run the game
rem    Playtest.bat edit       -> pull, re-import, open the Godot editor
rem    Playtest.bat real       -> run on the Real economy profile (own save,
rem                               no test bankroll). Playtest-Real.bat does this.
rem    (Open-Editor.bat does the "edit" version with a double-click.)
rem    The game runs with "-- --dev": F10 opens the dev tools panel
rem    (docs/DEV_TOOLS.md). Public exports never get --dev.
rem
rem  Godot location: looks for Godot_v4.8-stable_win64.exe on your Desktop.
rem  If yours is elsewhere, create godot-path.txt next to this file containing
rem  the full path to the .exe on one line (that file is git-ignored).
rem ---------------------------------------------------------------------------
setlocal
cd /d "%~dp0"

set "GODOT=%USERPROFILE%\Desktop\Godot_v4.8-stable_win64.exe"
if exist "godot-path.txt" set /p GODOT=<"godot-path.txt"

if not exist "%GODOT%" (
    echo.
    echo  Could not find Godot at:
    echo    %GODOT%
    echo.
    echo  Create a file named godot-path.txt in this folder with the full path
    echo  to your Godot .exe on one line, then run this again.
    echo.
    pause
    exit /b 1
)

rem --- 1. Pull the latest code ----------------------------------------------
where git >nul 2>nul
if errorlevel 1 (
    echo  [skip] git is not on PATH. Click "Pull origin" in GitHub Desktop first.
) else (
    echo  Pulling latest changes...
    git pull --ff-only
    if errorlevel 1 (
        echo.
        echo  [warn] git pull failed. You may have local changes, or need to sign in.
        echo         Open GitHub Desktop, fix it there, then run this again.
        echo         Continuing with the code you already have...
        echo.
    )
)

rem --- 2. Re-import so new scripts/classes are registered -------------------
echo  Importing project (a few seconds)...
"%GODOT%" --headless --path "%CD%" --import >nul 2>nul

rem --- 3. Launch -------------------------------------------------------------
if /i "%~1"=="edit" (
    echo  Opening the Godot editor...
    start "" "%GODOT%" --path "%CD%" --editor
) else if /i "%~1"=="real" (
    echo  Starting the game on the Real economy profile...
    start "" "%GODOT%" --path "%CD%" -- --dev --profile=real
) else (
    echo  Starting the game...
    start "" "%GODOT%" --path "%CD%" -- --dev
)
endlocal
