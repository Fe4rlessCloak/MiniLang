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

---

## Session 2 (Days 1–2): `ParseCommandLine` in `MiniLang/utils.asm`

- **Date**: 2026-12-06
- **Procedure**: `ParseCommandLine` (and internal helper `CopyOneArg`) in `MiniLang/utils.asm`, plus test harness in `MiniLang/main.asm`.
- **Contract**:
  - **Inputs**: `pInPath:PTR BYTE`, `pOutPath:PTR BYTE` (two caller-allocated buffers of at least `MAX_PATH_LEN = 260` bytes each).
  - **Outputs**: Writes null-terminated `<input.mini>` and `<output.asm>` strings into `pInPath` and `pOutPath`.
  - **Calling convention**: `STDCALL`, preserves `EBX`, `ECX`, `ESI`, `EDI` via `USES`.
  - **Failure status**: `EAX = STATUS_OK` (`0`) on success, `STATUS_ERR_ARGS` (`1`) if fewer than 2 arguments are given, `STATUS_ERR_RANGE` (`4`) if an argument reaches `MAX_PATH_LEN - 1` (259) characters.
- **Changed / Added Lines**:
  - `MiniLang/common.inc`: uncommented `ParseCommandLine PROTO`.
  - `MiniLang/utils.asm`: 105 lines total (including comments/blank lines; ~70 instructions/directives).
  - `MiniLang/main.asm`: 39 lines (Session 2 CLI test driver calling `ExitProcess` with `EAX`).
- **Test Results**:
  - `build.bat`: **PASSED** (assembled `main.asm` and `utils.asm`, linked `compiler.exe`, exit code `0`).
  - `.\compiler.exe` (0 args): exit code `1` (`STATUS_ERR_ARGS`).
  - `.\compiler.exe onlyone.mini` (1 arg): exit code `1` (`STATUS_ERR_ARGS`).
  - `.\compiler.exe "my test.mini" out.asm` (2 args, quoted path with space): exit code `0` (`STATUS_OK`).
- **Viva Summary**:
  `ParseCommandLine` calls Win32 `GetCommandLineA` to get the raw command-line string and uses a shared helper `CopyOneArg` three times: once to skip the compiler's own path and twice to extract `<input.mini>` and `<output.asm>`. `CopyOneArg` skips spaces and tabs, handles double-quoted paths containing spaces, enforces the `MAX_PATH_LEN - 1` buffer limit, and returns an explicit `Status Code` in `EAX`.

---

## Session 3 (Days 1–2): File I/O & Minimal `print <INT>` PoC Pipeline

- **Date**: 2026-12-06
- **Procedures**: `ReadSourceFile` and `WriteOutputFile` (`MiniLang/utils.asm`), `AppendStr` and `CompilePrintLines` (`MiniLang/main.asm`).
- **Contract**:
  - `ReadSourceFile(pPath, pBuf, bufSize, pBytesRead)`: `STDCALL`, preserves `EBX, ECX, EDX`; reads up to `bufSize - 1` bytes, null-terminates `pBuf`, stores count in `[pBytesRead]`; returns `STATUS_OK` (`0`) or `STATUS_ERR_IO` (`2`).
  - `WriteOutputFile(pPath, pBuf, byteCount)`: `STDCALL`, preserves `EBX, ECX, EDX`; creates/overwrites `pPath` and writes `byteCount` bytes; returns `STATUS_OK` (`0`) or `STATUS_ERR_IO` (`2`).
  - `CompilePrintLines()`: scans `srcBuf` for `;` comments, blank lines, and `print <INT>` statements; emits valid MASM into `outBuf`; returns `STATUS_OK` (`0`), `STATUS_ERR_SYNTAX` (`3`), or `STATUS_ERR_RANGE` (`4`).
- **Changed / Added Files**:
  - `MiniLang/common.inc` (+2 prototype lines)
  - `MiniLang/utils.asm` (+78 lines for `ReadSourceFile` and `WriteOutputFile`)
  - `MiniLang/main.asm` (226 lines total — PoC `AppendStr`, `CompilePrintLines`, and `main`)
  - `tests/poc_print42.mini` and `tests/poc_invalid.mini`
- **Test Results**:
  - `build.bat`: **PASSED** (exit code `0`).
  - `compile.bat tests\poc_print42.mini build\poc_print42.exe`: **PASSED** (Stages 1, 2, and 3 all succeeded, exit code `0`). Generated `.asm` verified (`mov eax, 42` + `WriteInt` + `Crlf`, `mov eax, -7` + `WriteInt` + `Crlf`). `build\poc_print42.exe` exited with `0` (console stdout from `WriteInt` is visible when run in a real console).
  - `compile.bat tests\poc_invalid.mini build\poc_invalid.exe`: **PASSED** (failed cleanly at Stage 1 with exit code `1`, `build\poc_invalid.exe` not created).
  - Mac CrossOver smoke test (`MiniLang` bottle, Issue #1): **PASSED** on 2026-12-06 (`build.bat` fixed for Wine `cmd.exe` via `pushd` + unquoted `*.asm`; `compile.bat tests\poc_print42.mini build\poc_print42.exe` succeeded and printed `+42` and `-7`; `compile.bat tests\poc_invalid.mini build\poc_invalid.exe` failed at Stage 1 with exit code `1` and did not create `build\poc_invalid.exe`).
- **Viva Summary**:
  `ReadSourceFile` and `WriteOutputFile` wrap Irvine32 file handles with explicit `INVALID_HANDLE_VALUE` and byte-count checks so I/O failures always close the handle and return `STATUS_ERR_IO`. `CompilePrintLines` proves the Days 1–2 end-to-end pipeline by reading `print <INT>` lines from a `.mini` file, emitting a standalone `.asm` program, and letting `compile.bat` assemble and link it into a runnable Windows executable.


