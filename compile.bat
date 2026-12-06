@echo off
setlocal

REM ============================================================================
REM compile.bat <input.mini> <output.exe>
REM Runs compiler.exe -> ml.exe -> link.exe with exit-code checks at each step.
REM ============================================================================

if "%~2"=="" (
    echo Usage: compile.bat ^<input.mini^> ^<output.exe^>
    exit /b 1
)

set "ROOT_DIR=%~dp0"
if "%ROOT_DIR:~-1%"=="\" set "ROOT_DIR=%ROOT_DIR:~0,-1%"

for %%I in ("%~1") do set "INPUT_MINI=%%~fI"
for %%I in ("%~2") do (
    set "OUTPUT_EXE=%%~fI"
    set "BASE_NAME=%%~nI"
)

set "WORK_DIR=%ROOT_DIR%\build\compile_tmp"
if not exist "%WORK_DIR%" mkdir "%WORK_DIR%"

set "ASM_FILE=%WORK_DIR%\%BASE_NAME%_%RANDOM%.asm"
set "OBJ_FILE=%WORK_DIR%\%BASE_NAME%_%RANDOM%.obj"

if not defined MINILANG_ML set "MINILANG_ML=ml.exe"
if not defined MINILANG_LINK set "MINILANG_LINK=link.exe"

set "ML_INC="
if defined IRVINE_INCLUDE set "ML_INC=/I"%IRVINE_INCLUDE%""

set "LINK_LIB="
if defined IRVINE_LIB set "LINK_LIB=/LIBPATH:"%IRVINE_LIB%""

if not exist "%ROOT_DIR%\compiler.exe" (
    echo [compile] ERROR: compiler.exe not found. Run build.bat first.
    exit /b 1
)

if exist "%OUTPUT_EXE%" del /f /q "%OUTPUT_EXE%"

echo [compile] Stage 1: Compiling "%INPUT_MINI%" to "%ASM_FILE%"...
"%ROOT_DIR%\compiler.exe" "%INPUT_MINI%" "%ASM_FILE%"
if errorlevel 1 (
    echo [compile] ERROR: MiniLang compiler failed.
    exit /b 1
)

echo [compile] Stage 2: Assembling "%ASM_FILE%"...
"%MINILANG_ML%" /nologo /c /coff %ML_INC% /Fo"%OBJ_FILE%" "%ASM_FILE%"
if errorlevel 1 (
    echo [compile] ERROR: MASM assembly failed.
    exit /b 1
)

echo [compile] Stage 3: Linking "%OUTPUT_EXE%"...
"%MINILANG_LINK%" /nologo /MACHINE:X86 /SUBSYSTEM:CONSOLE %LINK_LIB% /OUT:"%OUTPUT_EXE%" "%OBJ_FILE%" Irvine32.lib kernel32.lib user32.lib
if errorlevel 1 (
    echo [compile] ERROR: Linker failed.
    exit /b 1
)

echo [compile] Success: "%OUTPUT_EXE%"
exit /b 0
