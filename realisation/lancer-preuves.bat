@echo off
REM Rejoue uniquement les 19 preuves, sur une pile DEJA demarree.
REM A utiliser quand les conteneurs tournent et qu'on ne veut pas tout relancer.
REM Double-cliquez ce fichier.

setlocal
cd /d "%~dp0"

set BASH=
if exist "%ProgramFiles%\Git\bin\bash.exe" set BASH=%ProgramFiles%\Git\bin\bash.exe
if exist "%ProgramFiles(x86)%\Git\bin\bash.exe" set BASH=%ProgramFiles(x86)%\Git\bin\bash.exe
if exist "%LOCALAPPDATA%\Programs\Git\bin\bash.exe" set BASH=%LOCALAPPDATA%\Programs\Git\bin\bash.exe

if "%BASH%"=="" (
  echo.
  echo Git Bash introuvable. Installez Git pour Windows : https://git-scm.com/download/win
  echo.
  pause
  exit /b 1
)

echo.
echo === Campagne de preuves, pile deja demarree ===
echo.
echo Les transcrits vont dans captures\texte\
echo Ne modifiez aucun script pendant l'execution.
echo.
pause

"%BASH%" -lc "./scripts/campagne.sh preuves 2>&1 | tee captures/preuves-console.log"

echo.
echo === Termine. Transcrits dans captures\texte\ ===
pause
