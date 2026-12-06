# MiniLang Viva & Session Notes

## Session 1 (Days 1–2): Toolchain, `common.inc`, Build Scripts, and CrossOver Guide

- **Date**: 2026-12-06
- **Scope**: Shared constants/prototypes (`MiniLang/common.inc`), build script (`build.bat`), end-to-end compile script (`compile.bat`), and Mac CrossOver guide (`docs/crossover-guide.md`).
- **Contract**:
  - **Calling convention**: `STDCALL` with `PROTO` / `INVOKE` across all modules.
  - **Return convention**: `EAX` holds the **Status Code** (`STATUS_OK = 0`, `STATUS_ERR_ARGS = 1`, `STATUS_ERR_IO = 2`, `STATUS_ERR_SYNTAX = 3`, `STATUS_ERR_RANGE = 4`).
  - **Buffer bounds**: `MAX_PATH_LEN = 260`, `SRC_BUF_SIZE = 65536`, `OUT_BUF_SIZE = 131072`.
  - **Scripts**: `build.bat` and `compile.bat` use `MINILANG_ML`, `MINILANG_LINK`, `IRVINE_INCLUDE`, `IRVINE_LIB` (or `PATH`/`INCLUDE`/`LIB`), never hardcoded absolute paths, and stop immediately on any non-zero exit code.
- **Changed / Added Files**:
  - `MiniLang/common.inc` (18 lines)
  - `build.bat` (43 lines)
  - `compile.bat` (58 lines)
  - `docs/crossover-guide.md` (59 lines)
- **Test Results**:
  - Windows `build.bat` (`IRVINE_INCLUDE=C:\Irvine`, `IRVINE_LIB=C:\Irvine`): **PASSED** (assembled `MiniLang/main.asm` to `build/main.obj`, linked `compiler.exe`, exit code `0`).
  - Windows `compiler.exe` smoke run: exited with code `0` (stdout not captured in redirected pipe because Irvine32 `WriteString` writes to the console handle directly).
  - Mac CrossOver smoke test: **PENDING** (see `docs/crossover-guide.md`).
- **Viva Summary**:
  Session 1 established the shared `STDCALL` interface and status-code constants in `MiniLang/common.inc`, along with environment-configurable `build.bat` and `compile.bat` scripts that separate the compiler build from compiling `.mini` programs. Every build and compile stage checks exit codes and deletes any stale output before linking so a failed build cannot look like a success.
