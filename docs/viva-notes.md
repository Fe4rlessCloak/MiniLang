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


---

## Session 4 (Days 3–4): `TOKEN` Definitions & `ParseInteger` in `MiniLang/lexer.asm`

- **Date**: 2026-12-06
- **Procedure**: `ParseInteger` in `MiniLang/lexer.asm`, plus `TOKEN` struct and token-kind constants in `MiniLang/common.inc`.
- **Contract**:
  - **Inputs**: `pStr:PTR BYTE` (slice start), `len:DWORD` (slice length in bytes), `pOutVal:PTR SDWORD` (output pointer).
  - **Outputs**: Writes signed 32-bit value into `[pOutVal]` on success; `EAX = STATUS_OK` (`0`).
  - **Calling convention**: `STDCALL`, preserves `EBX`, `ECX`, `EDX`, `ESI`, `EDI` via `USES`.
  - **Bounds & Failure status**: `STATUS_ERR_SYNTAX` (`3`) if `len == 0`, lone `'-'`, or any non-digit character (including `'+'`); `STATUS_ERR_RANGE` (`4`) if outside `-2147483648..2147483647`.
- **Changed / Added Lines**:
  - `MiniLang/common.inc`: +19 lines (`MAX_TOKENS_PER_LINE`, `TOK_*` constants, 24-byte `TOKEN` struct, `ParseInteger PROTO`).
  - `MiniLang/lexer.asm`: 90 lines total (comments + `ParseInteger` implementation).
- **Trace Summary**:
  - Normal (`"-7"`, `len=2`): sees `'-'` (`EBX=1`, `ESI` advances, `ECX=1`), reads `'7'` -> `EDI=7 <= 80000000h`, negates `7` to `-7`, writes `[pOutVal] = -7`, returns `STATUS_OK` (`0`).
  - Boundary (`"-2147483648"`, `len=11`): accumulates magnitude `80000000h`, passes `<= 80000000h` check when `EBX=1`, `neg eax` leaves `80000000h` (`-2147483648`), returns `STATUS_OK` (`0`).
  - Invalid (`"2147483648"`, `len=10`): `EBX=0`, `80000000h > 7FFFFFFFh` (`ja err_range`), returns `STATUS_ERR_RANGE` (`4`).
- **Test Results**:
  - `build.bat` (`IRVINE_INCLUDE=C:\Irvine`, `IRVINE_LIB=C:\Irvine`): **PASSED** (assembled `lexer.asm`, `main.asm`, `utils.asm`; linked `compiler.exe`, exit code `0`).
  - `test_parseint.exe` (12 assertions: `0`, `42`, `-7`, `2147483647`, `-2147483648`, `2147483648`, `-2147483649`, `99999999999`, `"-"`, `""`, `"12abc"`, `"+42"`): **PASSED** (exit code `0`).
  - Regression: `compile.bat tests\poc_print42.mini build\poc_print42.exe` (**PASSED**, exit `0`) and `compile.bat tests\poc_invalid.mini build\poc_invalid.exe` (**PASSED**, failed at Stage 1 with exit `1`).
- **Viva Summary**:
  `ParseInteger` converts an ASCII slice matching `[ "-" ] digit { digit }` into a 32-bit signed integer using an unsigned magnitude accumulator (`EDI`) so `-2147483648` (`80000000h`) can be checked and negated without signed-overflow undefined behavior. It checks 32-bit multiplication overflow (`EDX != 0`), addition carry (`CF`), and sign-specific magnitude limits (`7FFFFFFFh` for positive, `80000000h` for negative), returning explicit `STATUS_ERR_SYNTAX` or `STATUS_ERR_RANGE` codes in `EAX`.
---

## Session 5 (Days 3–4): `TokenizeLine` in `MiniLang/lexer.asm`

- **Date**: 2026-12-06
- **Procedure**: `TokenizeLine` in `MiniLang/lexer.asm`.
- **Contract**:
  - **Inputs**: `pSrc:PTR BYTE` (source buffer base), `lineStartOff:DWORD` (byte offset of line), `lineLen:DWORD` (line length without CR/LF), `lineNum:DWORD` (1-based line), `pTokens:PTR TOKEN` (caller buffer of at least `MAX_TOKENS_PER_LINE = 16` slots), `pTokenCount:PTR DWORD`.
  - **Outputs**: Fills `pTokens` with recognized `TOKEN` records, stores count (`0..16`) in `[pTokenCount]`, returns `EAX = STATUS_OK` (`0`).
  - **Calling convention**: `STDCALL`, preserves `EBX`, `ECX`, `EDX`, `ESI`, `EDI` via `USES`.
  - **Bounds & Failure status**: `STATUS_ERR_SYNTAX` (`3`) on unrecognized characters (such as lone `'!'`) or malformed integer slices (passed through `ParseInteger`); `STATUS_ERR_RANGE` (`4`) on 32-bit integer overflow or more than `MAX_TOKENS_PER_LINE` (16) tokens on one line.
- **Changed / Added Lines**:
  - `MiniLang/common.inc`: +1 line (`TokenizeLine PROTO`).
  - `MiniLang/lexer.asm`: +221 lines (`TokenizeLine` implementation).
- **Trace Summary**:
  - Normal (`"  let x = -42 ; comment"`, `lineStartOff=10`, `lineLen=23`, `lineNum=3`): skips 2 spaces, emits `TOK_IDENT` (`let`, `srcOffset=12`, `len=3`, `col=3`), `TOK_IDENT` (`x`, `srcOffset=16`, `len=1`, `col=7`), `TOK_ASSIGN` (`=`, `srcOffset=18`, `len=1`, `col=9`), calls `ParseInteger` on `"-42"` and emits `TOK_INT` (`intVal=-42`, `col=11`), then stops at `';'` and stores `tokCnt = 4`, returning `STATUS_OK` (`0`).
  - Invalid (`"let x = 12abc"`): scans `"12abc"` as a numeric slice and calls `ParseInteger`, which rejects `'a'` and returns `STATUS_ERR_SYNTAX` (`3`).
  - Boundary (`17` tokens on one line): `emit_tok` checks `tokCount >= MAX_TOKENS_PER_LINE` (`16`) before writing slot 17 and returns `STATUS_ERR_RANGE` (`4`).
- **Test Results**:
  - `build.bat` (`IRVINE_INCLUDE=C:\Irvine`, `IRVINE_LIB=C:\Irvine`): **PASSED** (exit code `0`).
  - `test_tokenize.exe` (8 test groups covering `let x = -42 ; comment`, `<=`, `!=`, comment-only line, `12abc`, lone `!`, `2147483648`, and 17-token overflow): **PASSED** (exit code `0`).
  - Regression: `test_parseint.exe` (**PASSED**, exit `0`), `compile.bat tests\poc_print42.mini build\poc_print42.exe` (**PASSED**, exit `0`), `compile.bat tests\poc_invalid.mini build\poc_invalid.exe` (**PASSED**, Stage 1 exit `1`).
- **Viva Summary**:
  `TokenizeLine` scans one line of `srcBuf` without CR/LF, skipping spaces and tabs, stopping at `;` comments, and classifying words (`TOK_IDENT`), signed numbers (`TOK_INT` via `ParseInteger`), `=` (`TOK_ASSIGN`), and comparison operators (`TOK_CMP`). Each token records its 1-based line, 1-based column, and `srcOffset` into `srcBuf`, while enforcing the `MAX_TOKENS_PER_LINE` (16) limit to prevent buffer overruns.
---

## Session 6 (Days 3–4): `PrintDiagnostic` in `MiniLang/utils.asm`

- **Date**: 2026-12-06
- **Procedures**: `PrintDiagnostic` (and internal helpers `AppendDiagStr`, `AppendDiagUInt`) in `MiniLang/utils.asm`.
- **Contract**:
  - **Inputs**: `pFile:PTR BYTE` (null-terminated file path), `line:DWORD` (1-based line, or `0` to omit `:line:col`), `col:DWORD` (1-based column), `pMsg:PTR BYTE` (null-terminated error message).
  - **Outputs**: Formats `<file>:<line>:<col>: error: <msg>\r\n` (or `<file>: error: <msg>\r\n` when `line == 0`) into a 512-byte stack buffer and writes it to Win32 `STD_ERROR_HANDLE` via `GetStdHandle` + `WriteFile`.
  - **Calling convention**: `STDCALL`, preserves `EBX`, `ECX`, `EDX`, `ESI`, `EDI` via `USES`.
  - **Bounds & Failure status**: Truncates safely at 511 bytes so `diagBuf` cannot overflow; returns `STATUS_OK` (`0`) on success or `STATUS_ERR_IO` (`2`) if `GetStdHandle` or `WriteFile` fails.
- **Changed / Added Lines**:
  - `MiniLang/common.inc`: +1 line (`PrintDiagnostic PROTO`).
  - `MiniLang/utils.asm`: +119 lines (`AppendDiagStr`, `AppendDiagUInt`, `PrintDiagnostic`).
- **Trace Summary**:
  - Normal (`"program.mini"`, `4`, `7`, `"undeclared variable \"total\""`): `AppendDiagStr` copies `"program.mini"`, `line != 0` appends `':'`, `AppendDiagUInt` formats `4`, appends `':'`, `AppendDiagUInt` formats `7`, appends `": error: "` and the message plus `\r\n`, and `WriteFile` writes all bytes to `STD_ERROR_HANDLE`.
  - Boundary (`line == 0`, `"missing.mini"`, `"cannot open file"`): skips `:line:col`, formats `"missing.mini: error: cannot open file\r\n"`, writes to `STD_ERROR_HANDLE`.
  - Invalid/Failure: if `GetStdHandle` returns `INVALID_HANDLE_VALUE` or `WriteFile` returns `0`, returns `STATUS_ERR_IO` (`2`).
- **Test Results**:
  - `build.bat` (`IRVINE_INCLUDE=C:\Irvine`, `IRVINE_LIB=C:\Irvine`): **PASSED** (exit code `0`).
  - `test_diag.exe` (`2>` stderr capture): **PASSED** (exit code `0`; verified exact stderr lines `program.mini:4:7: error: undeclared variable "total"` and `missing.mini: error: cannot open file`).
  - Regression: `test_parseint.exe` (**PASSED**, exit `0`) and `test_tokenize.exe` (**PASSED**, exit `0`).
- **Viva Summary**:
  `PrintDiagnostic` formats a standardized `file:line:col: error: <msg>` **Diagnostic** into a bounded 512-byte local stack buffer using `AppendDiagStr` and `AppendDiagUInt`, then writes it directly to Win32 `STD_ERROR_HANDLE` via `WriteFile`. Writing to standard error ensures diagnostics appear in both interactive consoles and redirected test pipes without touching Irvine32's console-only output.
---

## Session 7 (Days 3–4): `ParseStatement` in `MiniLang/parser.asm`

- **Date**: 2026-12-06
- **Procedures**: `ParseStatement` (and internal helpers `MatchKeyword`, `IsUserIdent`, `IsOperand`) in `MiniLang/parser.asm`, plus `STMT_*` constants in `MiniLang/common.inc`.
- **Contract**:
  - **Inputs**: `pFile:PTR BYTE`, `pSrc:PTR BYTE`, `pTokens:PTR TOKEN`, `tokCount:DWORD`, `pStmtKind:PTR DWORD`.
  - **Outputs**: Sets `[pStmtKind]` to `STMT_NONE` (`0`) or `STMT_LET..STMT_READ` (`1..9`) and returns `EAX = STATUS_OK` (`0`).
  - **Calling convention**: `STDCALL`, preserves `EBX`, `ECX`, `EDX`, `ESI`, `EDI` via `USES`.
  - **Failure status**: `STATUS_ERR_SYNTAX` (`3`) on any grammar violation (unknown keyword, keyword used as variable name, wrong token count, missing `=`, non-integer in `let`, or missing comparison operator), printing a `file:line:col: error: <msg>` **Diagnostic** to `STD_ERROR_HANDLE` via `PrintDiagnostic`.
- **Changed / Added Lines**:
  - `MiniLang/common.inc`: +13 lines (`STMT_NONE..STMT_READ`, `ParseStatement PROTO`).
  - `MiniLang/parser.asm`: 219 lines total (keyword table, helpers, and `ParseStatement`).
- **Trace Summary**:
  - Normal (`"if n >= 0"`, line 7): `tokCount = 4`; `MatchKeyword` matches `"if"` -> `STMT_IF`; `parse_cond` checks `tok[1]` (`IsOperand` -> `n` is non-keyword `TOK_IDENT`), `tok[2]` (`TOK_CMP`), `tok[3]` (`IsOperand` -> `TOK_INT`); writes `STMT_IF` (`6`) to `[pStmtKind]`, returns `STATUS_OK` (`0`).
  - Invalid (`"let let = 5"`, line 11): `tok[0]` matches `STMT_LET`, `parse_let` calls `IsUserIdent` on `tok[1]` (`"let"`), `MatchKeyword` returns non-zero (`STMT_LET`), so `IsUserIdent` returns `0` and `ParseStatement` prints `test.mini:11:5: error: expected variable identifier` and returns `STATUS_ERR_SYNTAX` (`3`).
  - Boundary (`"   ; comment"`, `tokCount = 0`): `test ecx, ecx` skips keyword matching, writes `STMT_NONE` (`0`), returns `STATUS_OK` (`0`).
- **Test Results**:
  - `build.bat` (`IRVINE_INCLUDE=C:\Irvine`, `IRVINE_LIB=C:\Irvine`): **PASSED** (assembled `lexer.asm`, `main.asm`, `parser.asm`, `utils.asm`; linked `compiler.exe`, exit `0`).
  - `test_parser.exe` (17 tests: all 10 `STMT_*` forms + 7 malformed inputs): **PASSED** (exit code `0`; verified all 7 `stderr` diagnostics).
  - Regression: `test_parseint.exe` (**PASSED**, exit `0`), `test_tokenize.exe` (**PASSED**, exit `0`), `test_diag.exe` (**PASSED**, exit `0`).
- **Viva Summary**:
  `ParseStatement` validates a tokenized line against all nine MiniLang **Statement** rules using a parallel keyword table (`MatchKeyword`) and shared `IsUserIdent` / `IsOperand` helpers so keywords cannot be misused as variable names. On any grammar mismatch, it calls `PrintDiagnostic` with the offending token's exact line and column before returning `STATUS_ERR_SYNTAX`.

---

## Session 8 (Tooling): macOS CrossOver Test Runner (`test.sh`)

- **Date**: 2026-12-21
- **Scope**: `test.sh` (repo root) and `tests/poc_print42.expected`, plus documentation in `docs/crossover-guide.md`. No `.asm` files changed.
- **Contract**:
  - **Usage**: `./test.sh [test-name ...]` from the repo root; environment overrides `CX_BOTTLE` (default `MiniLang`), `CX_ROOT`, `WINEPREFIX`.
  - **Inputs**: `tests/<name>.mini`; optional `tests/<name>.expected` (normalized stdout: CR removed, optional leading `+` removed).
  - **Outputs**: Builds `compiler.exe` and `build/<name>.exe` via existing `crossover_env.bat`, `build.bat`, `compile.bat`; prints `[PASS]`/`[FAIL]` per test and `passed/total`; exit code `0` only if build and all selected tests pass (`1` on failure, `2` on setup error).
  - **Convention**: with `.expected` -> compile and run must succeed and output must match; without `.expected` -> compile must fail (non-zero exit) and produce no `.exe`.
- **Changed / Added Files**:
  - `test.sh` (new, executable; CrossOver/bottle auto-detection, Windows path mapping, pty output capture, assertion loop).
  - `tests/poc_print42.expected` (new: `42`, `-7`).
  - `docs/crossover-guide.md` (test log row + Section 5 usage).
- **Trace Summary**:
  - Normal (`./test.sh`): detects `CrossOver.app` in `~/Applications`, bottle `MiniLang`, repo as `y:\Documents\MiniLang`; build PASS; `poc_invalid` has no `.expected` so compile exit `1` and no `build\poc_invalid.exe` -> PASS; `poc_print42` compiles, runs under `script` pty, pty escape codes and leading `+` stripped -> output `42`/`-7` matches `.expected` -> PASS; exit `0`.
  - Failure (`zz_tmp.mini` printing `1` with `.expected` = `2`): reported `[FAIL] zz_tmp: output mismatch`, `0/1 tests passed`, exit `1` (temporary files removed).
- **Test Results**:
  - `./test.sh` on 2026-12-21 (`MiniLang` bottle, CrossOver 26.3.0): **PASSED** (`2/2 tests passed`, exit `0`).
  - `./test.sh poc_print42` (filtered run): **PASSED** (`1/1 tests passed`, exit `0`).
  - Deliberate mismatch case: **detected as FAIL** with exit `1`.
- **Viva Summary**:
  `test.sh` wraps the existing Windows batch pipeline in a macOS test runner that discovers the CrossOver bottle, maps the repo to a Windows drive, and asserts compile/run behaviour from tiny declarative files in `tests/`. It works around two Wine behaviours: generated executables only show Irvine32 console output on a pseudo-terminal (`script`), and the background `wineserver` can hold shell pipes open, so output is captured via temp files and the bottle's wineserver is stopped on exit.
