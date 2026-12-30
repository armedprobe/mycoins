@echo off
setlocal
cd /d "%~dp0.."
if not exist bin mkdir bin
if not exist lib\x86_64-win64 mkdir lib\x86_64-win64
fpc -Mobjfpc -Sh -Fusrc/core -Fusrc/infra -Futest -obin/test_mycoins.exe -FUlib/x86_64-win64 test/test_mycoins.lpr
if errorlevel 1 (
  echo Build failed: test_mycoins.exe
  exit /b 1
)
echo Build OK: bin\test_mycoins.exe
