@echo off
REM ============================================================================
REM crossover_env.bat - Configure MiniLang toolchain env vars for CrossOver
REM Run once per CrossOver cmd.exe session before build.bat / compile.bat.
REM ============================================================================

set "MINILANG_ML=C:\MSVC\x86 MSVC\ml.exe"
set "MINILANG_LINK=C:\MSVC\x86 MSVC\link.exe"
set "LIB=C:\MSVC\x86;%LIB%"
set "IRVINE_INCLUDE=C:\Irvine"
set "IRVINE_LIB=C:\Irvine"

if not exist "%MINILANG_ML%" (
    echo [env] ERROR: ml.exe not found at "%MINILANG_ML%"
    exit /b 1
)
if not exist "%MINILANG_LINK%" (
    echo [env] ERROR: link.exe not found at "%MINILANG_LINK%"
    exit /b 1
)
if not exist "%IRVINE_INCLUDE%\Irvine32.inc" (
    echo [env] ERROR: Irvine32.inc not found in "%IRVINE_INCLUDE%"
    exit /b 1
)

echo [env] MINILANG_ML=%MINILANG_ML%
echo [env] MINILANG_LINK=%MINILANG_LINK%
echo [env] IRVINE_INCLUDE=%IRVINE_INCLUDE%
echo [env] IRVINE_LIB=%IRVINE_LIB%
echo [env] Ready.
exit /b 0
