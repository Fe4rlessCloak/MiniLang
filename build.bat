@echo off
setlocal enabledelayedexpansion

REM ============================================================================
REM build.bat - Assemble MiniLang modules and link compiler.exe
REM Overrides: MINILANG_ML, MINILANG_LINK, IRVINE_INCLUDE, IRVINE_LIB
REM ============================================================================

set "ROOT_DIR=%~dp0"
if "%ROOT_DIR:~-1%"=="\" set "ROOT_DIR=%ROOT_DIR:~0,-1%"
set "SRC_DIR=%ROOT_DIR%\MiniLang"
set "BUILD_DIR=%ROOT_DIR%\build"

if not defined MINILANG_ML set "MINILANG_ML=ml.exe"
if not defined MINILANG_LINK set "MINILANG_LINK=link.exe"

if not exist "%BUILD_DIR%" mkdir "%BUILD_DIR%"

set "ML_INC="
if defined IRVINE_INCLUDE set "ML_INC=/I"%IRVINE_INCLUDE%""

set "LINK_LIB="
if defined IRVINE_LIB set "LINK_LIB=/LIBPATH:"%IRVINE_LIB%""

echo [build] Assembling modules...
set "OBJS="
pushd "%SRC_DIR%"
for %%F in (*.asm) do (
    echo [build]   ml.exe %%~nxF
    "%MINILANG_ML%" /nologo /c /coff /Zi %ML_INC% /I"%SRC_DIR%" /Fo"%BUILD_DIR%\%%~nF.obj" "%SRC_DIR%\%%F"
    if errorlevel 1 (
        popd
        echo [build] ERROR: Assembly failed for %%~nxF
        exit /b 1
    )
    set "OBJS=!OBJS! "%BUILD_DIR%\%%~nF.obj""
)
popd

echo [build] Linking compiler.exe...
"%MINILANG_LINK%" /nologo /MACHINE:X86 /SUBSYSTEM:CONSOLE /DEBUG %LINK_LIB% /OUT:"%ROOT_DIR%\compiler.exe" %OBJS% Irvine32.lib kernel32.lib user32.lib
if errorlevel 1 (
    echo [build] ERROR: Linking failed.
    exit /b 1
)

echo [build] Success: "%ROOT_DIR%\compiler.exe"
exit /b 0
