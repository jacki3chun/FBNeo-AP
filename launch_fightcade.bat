@echo off
setlocal EnableExtensions
rem Launch a game in Fightcade's FBNeo with the Archipelago Lua script loaded.
rem Usage: launch_fightcade.bat [rom] [script.lua]
rem   rom     defaults to ssf2t
rem   script  defaults to lua\ap_bridge.lua (the Archipelago bridge)
rem Fightcade folder: set FIGHTCADE_DIR, or put its path in fightcade_path.txt
rem next to this file; otherwise common install folders are searched.

set "ROM=%~1"
if "%ROM%"=="" set "ROM=ssf2t"
set "SCRIPT=%~f2"
if "%~2"=="" set "SCRIPT=%~dp0lua\ap_bridge.lua"

if not exist "%SCRIPT%" (
  echo Script not found: %SCRIPT%
  goto :fail
)

rem --- Find the Fightcade install ---
if not defined FIGHTCADE_DIR if exist "%~dp0fightcade_path.txt" set /p FIGHTCADE_DIR=<"%~dp0fightcade_path.txt"
if not defined FIGHTCADE_DIR for %%D in (
  "%USERPROFILE%\Documents\Fightcade"
  "%USERPROFILE%\OneDrive\Documents\Fightcade"
  "%USERPROFILE%\Fightcade"
  "%LOCALAPPDATA%\Fightcade"
  "C:\Fightcade"
  "D:\Fightcade"
) do if not defined FIGHTCADE_DIR if exist "%%~D\emulator\fbneo\fcadefbneo.exe" set "FIGHTCADE_DIR=%%~D"

if not defined FIGHTCADE_DIR (
  echo Could not find Fightcade. Put its folder path ^(the one containing "emulator"^)
  echo in fightcade_path.txt next to this file, or set FIGHTCADE_DIR.
  goto :fail
)

set "EMU_DIR=%FIGHTCADE_DIR%\emulator\fbneo"
if not exist "%EMU_DIR%\fcadefbneo.exe" (
  echo fcadefbneo.exe not found in %EMU_DIR%
  goto :fail
)
if not exist "%EMU_DIR%\ROMs\%ROM%.zip" (
  echo ROM %ROM%.zip not found in %EMU_DIR%\ROMs
  echo Open the game once in Fightcade so it downloads the ROM, then try again.
  goto :fail
)

rem fcadefbneo exits if the script path is quoted, so pass it unquoted.
rem Use the short 8.3 form of the path in case it contains spaces.
for %%I in ("%SCRIPT%") do set "SCRIPT_ARG=%%~sI"
if not "%SCRIPT_ARG%"=="%SCRIPT_ARG: =%" (
  echo The script path contains spaces and Windows has no short name for it:
  echo   %SCRIPT%
  echo Move this folder to a path without spaces and try again.
  goto :fail
)

echo Starting %ROM% with %SCRIPT%
echo Offline only: do not use Archipelago scripts in Fightcade netplay.
rem fcadefbneo must run from its own folder to find its config and ROMs.
start "" /D "%EMU_DIR%" "%EMU_DIR%\fcadefbneo.exe" %ROM% %SCRIPT_ARG%
exit /b 0

:fail
pause
exit /b 1
