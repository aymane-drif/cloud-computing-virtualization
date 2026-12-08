@echo off
REM Lance la campagne de preuves du sujet 13 sous Windows.
REM Double-cliquez ce fichier. Rien a taper.
REM
REM Prerequis : Docker Desktop demarre, et Git pour Windows installe
REM (il fournit le bash dont les scripts ont besoin).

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
echo === Campagne de preuves, sujet 13 ===
echo Moteur prefere : Docker. Verifiez que Docker Desktop est demarre.
echo.
echo Tout est journalise dans captures\texte\ et captures\campagne.log
echo.
pause

"%BASH%" -lc "./scripts/campagne.sh %1 2>&1 | tee captures/campagne-console.log"

echo.
echo === Termine. Transcrits dans captures\texte\ ===
pause
