@echo off
setlocal
cd /d "%~dp0"
lazbuild mycoins.lpi
if errorlevel 1 (
  echo Build failed: mycoins.exe
  exit /b 1
)
echo Build OK: bin\mycoins.exe
