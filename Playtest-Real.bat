@echo off
rem  Playtest-Real.bat - same as Playtest.bat, but on the Real economy profile:
rem  its own save files, the normal 750 Cr start, no test bankroll.
rem  (Switch any time in Esc > Settings > Gameplay > Economy profile.)
call "%~dp0Playtest.bat" real
