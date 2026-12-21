# MiniLang Viva & Session Notes

## Statement Pipeline Chain (maintained — update this section in the same commit whenever a stage is built or wired in)

Every statement travels the same road. Status legend: **LIVE** = runs in `compiler.exe` today · **BUILT** = implemented and tested standalone, not wired into `main` yet · **TODO** = not built.

```text
                        ┌─────────────────────────────────────────────┐
                        │  terminal: compiler.exe in.mini out.asm     │
                        └──────────────────┬──────────────────────────┘
                                           ▼
   0 ── ParseCommandLine ──► inPath / outPath                    [LIVE]
                                           │
                                           ▼
   1 ── ReadSourceFile ──► srcBuf  (whole .mini file as bytes)   [LIVE]
                                           │
                                           ▼
   2 ── line-split driver ──► one line at a time                 [LIVE]
        (lineStartOff, lineLen, lineNum — future main loop)
                                           │
                                           ▼
   3 ── TokenizeLine (+ ParseInteger for numbers)               [LIVE]
        one line ──► TOKEN[]  e.g. [let][total][=][0]
                                           │
                                           ▼
   4 ── ParseStatement ──► validated STMT_*  (e.g. STMT_LET)     [LIVE]
        └─ bad grammar ──► Diagnostic  file:line:col: error: …
                                           │
                                           ▼
   5 ── symbol table ──► name slice ──► symbol ID               [LIVE]
        pName = srcBuf + token.srcOffset ,  nameLen = token.len
        let ──► AddSymbol(name)      others ──► FindSymbol(name)
        e.g. "total" ──► ID 0        (names ↔ numbers dictionary)
                                           │
                                           ▼
   6 ── IR append ──► one IR record per statement               [LIVE]
        e.g.  SET sym0, imm0
                                           │
                                           ▼
   7 ── code generation ──► .asm text in outBuf                 [LIVE]
        e.g.  var_0 DWORD 0  +  mov var_0, 0
                                           │
                                           ▼
   8 ── WriteOutputFile ──► out.asm on disk                     [LIVE]
                                           │
                                           ▼
   9 ── compile.bat / test.sh:  ml.exe ──► link.exe ──► .exe    [LIVE]

   ┄┄ Former shortcut (Day 2 PoC CompilePrintLines, print <int> only) retired
        from main in Session 12 — stages 2–7 now run for every statement kind.
        Control flow (Session 13): if/while/end translate via a block stack to
        LABEL / BR_FALSE / JMP records, emitted by the stage-7 jump templates.
        CompilePrintLines remains in main.asm, uncalled, pending cleanup.
```

**Shorthand legend** (what the abbreviations in this diagram and the session notes mean — keep adding new ones here):

- `sym<N>` — an IR **symbol operand** with ID `N`. Shorthand only: the IR record stores *(kind = symbol, value = N)* as numbers, never the text `sym0`. E.g. `sym0` = the first declared variable.
- `imm<N>` — an IR **immediate operand**: *(kind = immediate, value = N)*, the literal number itself (e.g. `imm10`, `imm-7`).
- `var_<N>` — the **assembly variable name** code generation prints for symbol ID `N` (e.g. `var_0 DWORD 0` in `.data`). `sym0` in IR becomes `var_0` in `.asm`.
- `L_<N>` — a **generated label** (`L_0`, `L_1`, …) from `AllocLabel`'s counter, used by `LABEL`/`JMP`/`BR_FALSE` records. Never a name from the source program.
- `STMT_<KIND>` — parser output kind for a validated line: `STMT_NONE` (blank/comment), `STMT_LET`, `STMT_SET`, `STMT_ADD`, `STMT_SUB`, `STMT_PRINT`, `STMT_IF`, `STMT_WHILE`, `STMT_END`, `STMT_READ`.
- `TOK_<KIND>` — token kind from the lexer: `TOK_IDENT` (word — keyword or name, told apart later), `TOK_INT`, `TOK_ASSIGN` (`=`), `TOK_CMP` (`==`, `!=`, `<`, `<=`, `>`, `>=`).
- `srcBuf` / `outBuf` — the two big buffers in `main`: source program bytes (64 KB) and emitted assembly text (128 KB).
- `SET` / `ADD` / `SUB` / `PRINT` / `READ` / `LABEL` / `JMP` / `BR_FALSE` — the eight IR opcodes (`IR_SET=1` … `IR_BR_FALSE=8`). `BR_FALSE a, cmp, b, L_N` means "jump to `L_N` if `a cmp b` is false."
- `IR_CMP_*` — comparison stored inside a `BR_FALSE` record: `IR_CMP_EQ=1` (`==`), `NE=2` (`!=`), `LT=3` (`<`), `LE=4` (`<=`), `GT=5` (`>`), `GE=6` (`>=`); `0` = no comparison. (Codegen later inverts these for the actual jump: `==`→`JNE`, `!=`→`JE`, `<`→`JGE`, `<=`→`JG`, `>`→`JLE`, `>=`→`JL`.)
- `OPR_NONE` / `OPR_IMM` / `OPR_SYM` — operand kind tags (`0`/`1`/`2`) stored in every IR operand.

**Live status (Session 13):** every stage above runs in `compiler.exe` for all statement kinds — arithmetic *and* control flow. The Day 2 `CompilePrintLines` shortcut is retired from `main` (still present in `main.asm`, uncalled, pending cleanup). The remaining work is the architecture walkthrough plus final cleanup/hardening, not new wiring.

---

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
- **Viva Summary** (say it like this):
  Session 1 was the setup. We made one shared header file, `common.inc`, so every part of the compiler agrees on the same rules: how functions pass arguments, what result codes mean (`0` = OK, anything else = something failed), and the size limits. Then we made two scripts. `build.bat` builds the compiler itself. `compile.bat` uses the compiler to turn a `.mini` program into an `.exe`. Both scripts check the result of every step, and delete the old output first — so if a step fails, we stop, and a leftover file from last time can never make it look like it worked.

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
- **Viva Summary** (say it like this):
  `ParseCommandLine` asks Windows for the command line as one long piece of text (`GetCommandLineA`), then walks along it with a cursor. It calls the helper `CopyOneArg` three times: first to skip our own program name, then to copy the input file name into `inPath`, then the output file name into `outPath`. `CopyOneArg` skips spaces and tabs, understands quoted names like `"my test.mini"` (spaces inside quotes belong to the name), refuses names longer than 259 characters instead of overflowing the buffer, ends each name with a null terminator, and reports the result back in `EAX` (`0` = OK, `1` = missing argument, `4` = too long).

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
- **Viva Summary** (say it like this):
  Session 3 gave the compiler its hands: moving file contents. `ReadSourceFile` opens the input path, reads the file into `srcBuf` (leaving one byte for a null terminator), records how many bytes it read, and always closes the file — any failure returns `STATUS_ERR_IO (2)`. `CompilePrintLines` walks through `srcBuf` character by character, skipping blank lines and `;` comments; every real line must be `print <integer>`, and for each one it appends assembly text (`mov eax, <digits>`, `call WriteInt`, `call Crlf`) to `outBuf` using the helper `AppendStr`, which checks the 128 KB limit before every write. Bad input returns `STATUS_ERR_SYNTAX (3)`; a full buffer returns `STATUS_ERR_RANGE (4)`. `WriteOutputFile` then creates the output `.asm`, writes exactly the bytes asked for, and closes it. `main` runs these in order — parse names, read, compile, write — and only creates the output file after compilation succeeds, so a bad program never leaves a fake-success file behind. Proof: `poc_print42.mini` produced a runnable `.exe` printing `+42` and `-7`, while `poc_invalid.mini` (`print abc`) failed at stage 1 with no `.exe` created. Nobody types a program into the terminal — the terminal only supplies the two file names.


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
- **Viva Summary** (say it like this):
  Session 4 introduced the `TOKEN` record (24 bytes): a chunk's kind, where it lives in `srcBuf` (offset + length — the text is pointed at, never copied), its line and column, and its numeric value if it is an integer. It also added `ParseInteger`, which turns a slice of digit text like `"-42"` into the real signed 32-bit number. It reads the digits one by one (`magnitude = magnitude × 10 + digit`), remembers a leading `-` in a flag, and checks overflow three ways: the multiply spilling out of 32 bits, the add setting the carry flag, and a limit check after every digit (`7FFFFFFFh` max for positive, `80000000h` for negative — that asymmetry is exactly why `-2147483648` works). Empty input, a lone `-`, or any non-digit (including `+`) is a syntax error (`3`); a number out of range is `4`. It prints nothing itself — it just writes the value through a pointer and returns the code in `EAX`.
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
- **Viva Summary** (say it like this):
  `TokenizeLine` takes one line of `srcBuf` (start offset, length without CR/LF, line number) and chops it into labelled chunks. It walks along the line: spaces and tabs are skipped, `;` ends the line (comment). A letter or `_` starts a word, which continues over letters, digits, and `_` (`TOK_IDENT` — keywords and variable names look the same at this stage). A digit or `-` starts a number: it greedily swallows digits, letters, and `_` into one slice so `12abc` is caught as a single bad number, then hands the slice to `ParseInteger` — success becomes a `TOK_INT` carrying the real value, failure stops everything with that error code. `=` alone is `TOK_ASSIGN`, `==` is a comparison, `!` must be followed by `=` to make `!=`, and `<`/`>` take an optional `=`. Before writing each token it checks the array has room (a 17th token on one line is a range error, `4`), then fills in the kind, the chunk's offset and length back into `srcBuf`, its 1-based line and column, and the integer value. At the end it stores how many tokens it made and returns `0`.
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
- **Viva Summary** (say it like this):
  Before Session 6, errors were plain strings with no location. `PrintDiagnostic` gives every error an address: `program.mini:4:7: error: undeclared variable "total"`. It builds that line piece by piece in a 512-byte stack buffer using two helpers: `AppendDiagStr` copies text (file name, `": error: "`, the message), and `AppendDiagUInt` turns a number into decimal text by repeatedly dividing by 10. Both helpers stop at 511 bytes, so the buffer can never overflow — an over-long message is truncated, not crashed. If `line` is `0`, the `:line:col` part is left out. Finally `PrintDiagnostic` writes the finished line to standard error (`STD_ERROR_HANDLE` via `WriteFile`), not to normal output, so errors still show up when output is piped to a file. It returns `0` on success, or `STATUS_ERR_IO (2)` if even the error message could not be written.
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
- **Viva Summary** (say it like this):
  `ParseStatement` is the grammar checker: it takes one line's tokens and answers "what kind of statement is this, and is it written correctly?", writing the answer (`STMT_LET` … `STMT_READ`, or `STMT_NONE` for a blank/comment-only line) through a pointer. Three helpers do the small jobs: `MatchKeyword` compares a token's text (found via its offset into `srcBuf`) against the table of nine keywords and returns the matching statement kind, or `0` for an ordinary word; `IsUserIdent` checks a token is a word that is *not* a keyword, so keywords cannot be used as variable names; `IsOperand` checks a token is an integer or a usable name. The main procedure first handles the empty line, then requires token 0 to be a known keyword, then jumps to one shape-checker per statement kind. Each checker verifies the exact token count first (`let` needs 4 tokens, `print` needs 2, `end` needs 1), then the shape (`let` = name, `=`, integer; `if` = operand, comparison, operand). On any mismatch it calls `PrintDiagnostic` pointing at the offending token's own line and column, and returns `STATUS_ERR_SYNTAX (3)`. Note what it does *not* do: it only checks shape — whether a variable was declared (or declared twice) is the symbol-table stage, which is not built yet, and `main` does not call this chain yet either; Sessions 4–7 were proven with separate test programs.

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
- **Viva Summary** (say it like this):
  Session 8 changed no compiler code — it is tooling so the tests can run on a Mac. `test.sh` finds CrossOver and the `MiniLang` bottle (a private fake-Windows folder with the MSVC tools and Irvine inside), then translates the Mac repo path into a Windows drive path like `y:\Documents\MiniLang`. Inside the bottle it runs the same Windows scripts as on a real PC — `crossover_env.bat` to point at the tools, then `build.bat` — and stops at once if the build fails. For each `tests/<name>.mini` it deletes any old `build/<name>.exe` first, then compiles with `compile.bat`. The verdict comes from a simple convention: if `tests/<name>.expected` exists, the test is positive — it must compile, run, and print exactly that output; if there is no `.expected` file, the test is negative — compilation must fail and leave no `.exe` behind. Two Wine quirks needed workarounds: generated programs only print when attached to a real terminal, so they are run under `script` (a fake terminal) and the output is cleaned of escape codes, carriage returns, and Irvine's leading `+` before comparing; and Wine's background `wineserver` can hang a shell pipe, so output goes to temp files and the wineserver is stopped on exit. Exit codes say which thing happened: `0` = build and all tests passed, `1` = a failure, `2` = setup problem (no CrossOver or bottle). Adding a test is just dropping a `.mini` file in `tests/` — plus a `.expected` if it should succeed. The Days 3–4 lexer/parser test harnesses are not in `tests/`, so this runner covers the Day 1–2 pipeline only.

---

## Session 9 (Day 5): Symbol Table (`symbols.asm`)

- **Date**: 2026-12-21
- **Procedures**: `AddSymbol` and `FindSymbol` in `MiniLang/symbols.asm`, plus the `SYMBOL` struct, `MAX_SYMBOLS`/`MAX_NAME_LEN` constants, two new status codes, and prototypes in `MiniLang/common.inc`.
- **Contract**:
  - **Data**: `SYMBOL` = `symName[32]` (null-terminated, max 31 chars) + `id` DWORD = 36 bytes. Table is caller-owned: an array of `MAX_SYMBOLS (256)` slots plus a count DWORD.
  - **`AddSymbol(pName, nameLen, pSymbols, pCount, pOutId)`**: copies the name slice (points into `srcBuf`, not null-terminated), appends a null, sets `id` = old count, then increments count and writes the ID. Returns `EAX = STATUS_OK (0)`, `STATUS_ERR_SYNTAX (3)` for an empty name, `STATUS_ERR_RANGE (4)` for nameLen ≥ 32 or a full table, `STATUS_ERR_DUPLICATE (5)` if the name exists. Failures change nothing.
  - **`FindSymbol(pName, nameLen, pSymbols, symCount, pOutId)`**: linear scan; match = same length, same bytes, stored null right after. Returns `STATUS_OK (0)` with `[pOutId]` set, or `STATUS_ERR_NOTFOUND (6)` (also for empty/over-long slices).
  - **Calling convention**: `STDCALL`; `FindSymbol` preserves EBX/ECX/EDX/ESI/EDI, `AddSymbol` preserves ECX/EDX/ESI/EDI. Neither prints — callers turn codes into diagnostics.
- **Changed / Added Lines**:
  - `MiniLang/common.inc`: +2 status codes (`STATUS_ERR_DUPLICATE=5`, `STATUS_ERR_NOTFOUND=6`), +2 limits (`MAX_SYMBOLS=256`, `MAX_NAME_LEN=32`), +6-line `SYMBOL` struct, +2 prototypes.
  - `MiniLang/symbols.asm`: new, ~110 lines including contract comments.
- **Trace Summary**:
  - Normal: `AddSymbol("x",1)` → ID 0, count 1; `AddSymbol("total",5)` → ID 1, count 2; `FindSymbol("total",5)` → OK, ID 1; `FindSymbol("x",1)` → OK, ID 0.
  - Invalid: second `AddSymbol("x",1)` → `STATUS_ERR_DUPLICATE (5)`, count stays 2; `FindSymbol("missing",7)` → `STATUS_ERR_NOTFOUND (6)`; 32-char name → `STATUS_ERR_RANGE (4)`; empty name → `STATUS_ERR_SYNTAX (3)`; count forced to 256 → next add `STATUS_ERR_RANGE (4)`.
  - Bug found by harness + listing: field named `name` assembled as zero bytes (`SYMBOL` size 4, `id` at offset 0) — renamed to `symName`, size became 36. Also `[pCount]` passed to nested `INVOKE` handed over the count's *address*, not its value (scan ran off the table, Wine page fault) — fixed by loading through a local.
- **Test Results**:
  - `symtest.exe` harness (17 checks: add/find/duplicate/notfound/over-long/empty/full): **PASSED** (exit `0`; failures reported as a bitmask during development — final mask `0`).
  - `./test.sh` regression: **PASSED** (`2/2 tests passed`, exit `0`; `build.bat` glob-assembles `symbols.asm` into `compiler.exe`).
- **Viva Summary** (say it like this):
  The symbol table is the compiler's memory for variable names — a dictionary from name to number. `AddSymbol` writes a new name into the next free slot, copies its letters in, adds an ending null, and stamps it with the next ID number; if that name is already there, it refuses and says "duplicate." `FindSymbol` reads the dictionary back: it walks slot by slot comparing letters until the name matches exactly, then hands back that name's ID — or "not found" if the program uses a variable it never declared. These numbers are what IR will store instead of names, and what code generation later turns into `var_0`, `var_1`, and so on. Nothing calls this yet — like Days 3–4, it is built and proven on its own first; wiring it into the parser (so `let` declares and every other statement looks names up) is a later session.

---

## Session 10 (Day 5): IR Store (`ir.asm`)

- **Date**: 2026-12-21
- **Procedures**: `EmitIR` and `AllocLabel` in `MiniLang/ir.asm`, plus `OPERAND`/`IR` structs, opcode and comparison constants, `MAX_IR_RECORDS`, and prototypes in `MiniLang/common.inc`.
- **Contract**:
  - **Data**: `OPERAND` = `kind` (`OPR_NONE=0`, `OPR_IMM=1`, `OPR_SYM=2`) + `value` SDWORD = 8 bytes. `IR` record = `opcode` + operand A + operand B + `cmpKind` + `labelId` + `line` = 32 bytes. Store is caller-owned: an array of `MAX_IR_RECORDS (2048)` slots, a count DWORD, and a label-counter DWORD.
  - **Opcodes**: `IR_SET=1`, `IR_ADD=2`, `IR_SUB=3`, `IR_PRINT=4`, `IR_READ=5`, `IR_LABEL=6`, `IR_JMP=7`, `IR_BR_FALSE=8`. Comparisons: `IR_CMP_NONE=0`, `EQ=1`, `NE=2`, `LT=3`, `LE=4`, `GT=5`, `GE=6`.
  - **`EmitIR(pRec, pRecords, pCount)`**: copies the caller-built record verbatim into slot `[pCount]`, then increments count. Checks first (nothing copied on failure): opcode in `IR_SET..IR_BR_FALSE` and both operand kinds in `OPR_NONE..OPR_SYM`, else `STATUS_ERR_SYNTAX (3)`; count < 2048, else `STATUS_ERR_RANGE (4)`. Semantic/grammar validity is the caller's job (parser + symbol resolution build the record before calling).
  - **`AllocLabel(pNextLabel, pOutLabel)`**: writes current counter to `[pOutLabel]`, increments it — IDs 0, 1, 2, …, never reused. Returns `STATUS_OK (0)`, or `STATUS_ERR_RANGE (4)` only if the counter wrapped to -1.
  - **Calling convention**: `STDCALL`; `EmitIR` preserves ECX/EDX/ESI/EDI, `AllocLabel` preserves EDX. Neither prints.
- **Changed / Added Lines**:
  - `MiniLang/common.inc`: +`MAX_IR_RECORDS`, +operand-kind/opcode/comparison constants, +`OPERAND` and `IR` structs, +2 prototypes.
  - `MiniLang/ir.asm`: new, ~85 lines including contract comments.
- **Trace Summary**:
  - Normal: record `SET sym0, imm10` (line 1) → OK, count 1, slot 0 fields read back identical; `ADD sym0, sym1` (line 3) → slot 1; `BR_FALSE imm5, GE, sym1, label 7` (line 9) → slot 2 with cmp/label/line intact.
  - Invalid: opcode 99 → `STATUS_ERR_SYNTAX (3)`, count stays 3; operand kind 9 → syntax; count forced to 2048 → `STATUS_ERR_RANGE (4)`.
  - Labels: `AllocLabel` → 0, then 1, counter ends at 2.
- **Test Results**:
  - `irtest.exe` harness (26 checks: three records read back field-by-field, bad opcode, bad operand kind, full store, label sequence): **PASSED** (exit `0`, mask `0`).
  - `./test.sh` regression: **PASSED** (`2/2 tests passed`, exit `0`; `build.bat` glob-assembles `ir.asm` into `compiler.exe`).
- **Viva Summary** (say it like this):
  The IR store is a notebook of fixed-size instruction cards — 32 bytes each: what to do (opcode), operand A, operand B, a comparison or label if needed, and the source line it came from. Each operand is just two numbers: a kind tag (none, immediate number, or symbol) and a value (the literal, or the symbol-table ID). `EmitIR` is the hand that writes a card into the next slot — but only after checking the opcode and operand kinds make sense and the notebook (2048 cards) isn't full; if a check fails, nothing is written and the count doesn't move. `AllocLabel` is the label ticket machine for later `if`/`while` work: it hands out 0, 1, 2… and never hands out the same number twice. The parser doesn't write cards yet — that wiring, plus code generation reading the cards back into assembly, comes next.

---

## Session 11 (Days 6–7): Code Generator, Arithmetic Subset (`codegen.asm`)

- **Date**: 2026-12-21
- **Procedures**: `GenerateCode` plus internal helpers `AppendOutChar`, `AppendOutStr`, `AppendOutUInt`, `AppendOutInt`, `EmitOperand`, in `MiniLang/codegen.asm`; `GenerateCode` prototype in `common.inc`.
- **Contract**:
  - **Inputs**: `pOutBuf`/`pOutLen` (caller-owned output buffer, checked against `OUT_BUF_SIZE` = 128 KB on every append), `pRecords`/`irCount` (IR list from `EmitIR`), `symCount` (declared-variable count from the symbol table).
  - **Outputs**: resets `*[pOutLen]` to 0, then appends: `INCLUDE Irvine32.inc`, `.data` with `var_0 DWORD 0` … `var_<symCount-1> DWORD 0`, `.code` + `main PROC`, one template per record, footer (`exit` / `main ENDP` / `END main`). Templates this session: `SET` (imm → `mov dst, imm`; sym → `mov eax, src` + `mov dst, eax`), `ADD`/`SUB` (load dst into EAX, add/sub src, store back), `PRINT` (load src, `WriteInt`, `Crlf`), `READ` (`ReadInt`, store to dst).
  - **Operand text**: `OPR_SYM` → `var_<value>`; `OPR_IMM` → signed decimal (including `-2147483648` via unsigned magnitude).
  - **Failure status**: `EAX = STATUS_OK (0)`; `STATUS_ERR_SYNTAX (3)` for unknown opcode (LABEL/JMP/BR_FALSE arrive with control flow), bad operand kind, or non-symbol destination on SET/ADD/SUB/READ; `STATUS_ERR_RANGE (4)` when the output buffer fills.
  - **Calling convention**: `STDCALL`; helpers preserve the registers they use (`GenerateCode` preserves EBX/ECX/EDX/ESI/EDI).
- **Changed / Added Lines**:
  - `MiniLang/codegen.asm`: new, 386 lines including contract comments (checked-append helpers + signed formatting + templates).
  - `MiniLang/common.inc`: +1 prototype.
- **Trace Summary**:
  - Normal: records `SET sym0,imm10 / SET sym1,imm20 / ADD sym0,sym1 / SUB sym0,imm5 / PRINT sym0` with `symCount=2` generated byte-identical text to the expected assembly (`var_0/var_1` declarations; `mov var_0, 10`; `mov eax, var_0` + `add eax, var_1` + `mov var_0, eax`; `sub eax, 5`; `mov eax, var_0` + `WriteInt` + `Crlf`).
  - Negative immediate: `SET sym0, imm-7` generated `mov var_0, -7` exactly.
  - Invalid: `IR_JMP` record → `STATUS_ERR_SYNTAX (3)`; `SET` with immediate destination → syntax.
  - Bug found by harness diff: `PRINT` template initially omitted the CRLF after the operand, joining `mov eax, var_0` and `call WriteInt` on one line — caught by dumping generated vs expected text, fixed.
- **Test Results**:
  - `cgtest.exe` harness (status + length + byte-compare for a 5-record program and a negative-immediate program, unknown-opcode and bad-destination rejections; failures as bitmask): **PASSED** (exit `0`, mask `0`).
  - `./test.sh` regression: **PASSED** (`2/2 tests passed`, exit `0`; `build.bat` glob-assembles `codegen.asm` into `compiler.exe`).
- **Viva Summary** (say it like this):
  Code generation is the reader of the IR notebook. `GenerateCode` starts with a fresh output buffer, writes the `.data` section by asking the symbol table how many variables exist, then walks the IR cards one by one. For each card it picks a fixed assembly template based on the opcode — a `SET` with a number becomes one `mov`, a `SET` from another variable goes through `EAX`, `ADD` and `SUB` load, operate, and store back, `PRINT` loads and calls `WriteInt`. Operands become text here for the first time: symbol ID 0 prints as `var_0`, immediates print as signed decimal, handled digit by digit. Every append checks the 128 KB buffer limit first, and anything this session doesn't know yet — jumps and labels — is rejected with a syntax status instead of being silently dropped. Nothing calls it yet: the last big piece is the driver in `main` that runs every statement through tokenize, validate, resolve, emit, and generate, replacing the Day 2 shortcut.

---

## Session 12 (Days 6–7): Wiring — Driver + Statement→IR Glue, Arithmetic MVP (`parser.asm` + `main.asm`)

- **Date**: 2026-12-21
- **Procedures**: `CompileProgram` (line-split driver), `TranslateStatement` (statement → IR record), `ResolveOperand`, `TokenSlice`, `DiagAtToken` — all in `MiniLang/parser.asm`; `main.asm` now owns the symbol table, IR list, and token array and calls `CompileProgram` → `GenerateCode` → `WriteOutputFile`.
- **Contract**:
  - **`CompileProgram(pFile, pSrc, pSymbols, pSymCount, pRecords, pIRCount, pTokens)`**: splits the null-terminated source into lines (LF endings, CRLF with the CR excluded, final line without newline), tracks 1-based line numbers, and per line runs `TokenizeLine` → `ParseStatement` → `TranslateStatement`. First failure stops the compile with a **Diagnostic** already printed (lexer failures are reported by the driver at that line, column 1, as "invalid token" or "integer out of range"). Returns `STATUS_OK (0)` only if every line translated.
  - **`TranslateStatement`**: `STMT_NONE` emits nothing. `let` → `AddSymbol` on token 1's slice (`srcBuf+srcOffset`, `len`), record `SET sym<new> , imm<tok3.intVal>`. `set/add/sub` → `ResolveOperand` on destination (must resolve to a symbol) and source (immediate or symbol), record `SET/ADD/SUB`. `print` → `PRINT operand`. `read` → `READ sym`. Each record carries the statement's source line and is filed via `EmitIR` (capacity checked there). Duplicate declaration → Diagnostic "variable already declared" at token 1, returns `STATUS_ERR_SYNTAX (3)`; undeclared name → "undeclared variable" at the offending token, returns 3; full symbol/IR tables → Diagnostic + `STATUS_ERR_RANGE (4)`. `if/while/end` → Diagnostic "control flow not yet supported" at token 0, returns 3 (Session 13).
  - **`main` flow**: `ParseCommandLine` → `ReadSourceFile` → `CompileProgram` (failure exits with its status code; diagnostic already on stderr) → `GenerateCode` (failure prints "error: output buffer full") → `WriteOutputFile`. `CompilePrintLines`/`AppendStr` are no longer called (dead code removal in cleanup).
  - **Calling convention**: `STDCALL` throughout; new procedures preserve the registers they use via `USES`.
- **Changed / Added Lines**:
  - `MiniLang/parser.asm`: +7 diagnostic strings, +5 procedures (`DiagAtToken`, `TokenSlice`, `ResolveOperand`, `TranslateStatement`, `CompileProgram`).
  - `MiniLang/main.asm`: +`errRangeMsg`, +owned `symTable`/`irTable`/`tokenArr`/`symCount`/`irCount`, compile step rewired to `CompileProgram` → `GenerateCode`.
  - `MiniLang/common.inc`: +`CompileProgram` prototype.
  - `tests/`: +`arith.mini/.expected` (→ `30`), +`setcopy.mini/.expected` (→ `15`), +`undeclared.mini`, +`dup.mini` (negative fixtures, no `.expected`).
- **Trace Summary**:
  - Normal (`arith.mini`): line 1 `let x = 10` → tokens → `STMT_LET` → `AddSymbol("x")`=0 → `SET sym0,imm10`; line 2 `let y = 20` → ID 1 → `SET sym1,imm20`; line 3 `add x y` → `FindSymbol` x=0, y=1 → `ADD sym0,sym1`; line 4 `print x` → `PRINT sym0`. `GenerateCode` emitted `var_0/var_1` + `mov var_0, 10` / `mov var_1, 20` / `mov eax, var_0` + `add eax, var_1` + `mov var_0, eax` / print sequence — verified by inspecting the generated `.asm`.
  - Invalid: `dup.mini` → `tests\dup.mini:3:5: error: variable already declared`, exit `3`; `undeclared.mini` (`print missing`, line 2) → `tests\undeclared.mini:2:7: error: undeclared variable`, exit `3`. No output file is written on either failure (compile step precedes `WriteOutputFile`).
  - Bug avoided by Session 9 lesson: `[pSymCount]` passed to nested `INVOKE`s would hand over the count's *address* — counts are loaded through a local (`curSymCount`) first.
- **Test Results**:
  - `./test.sh` full suite: **PASSED** (`6/6 tests passed`, exit `0`): `poc_print42` and `poc_invalid` still pass through the new pipeline; `arith` → `30`; `setcopy` → `15`; `undeclared` and `dup` rejected with no `.exe`.
- **Viva Summary** (say it like this):
  Session 12 connected the whole chain. `main` now owns the symbol table, the IR list, and a token array, and runs one driver per program: the driver splits the source file into lines, tokenizes each line, asks the parser whether the shape is legal, and then translates it — `let` registers the new name and records a `SET` with the next ID, other statements look their names up and record `SET`/`ADD`/`SUB`/`PRINT`/`READ` with symbol IDs or immediate values. Any failure along the way — bad token, bad grammar, duplicate declaration, undeclared variable — prints a `file:line:col: error:` diagnostic pointing at the exact token and stops the compile before any output file exists. When every line is translated, the code generator turns the IR list into assembly text and that is written out. The proof is that real programs now run end-to-end: `let x = 10`, `let y = 20`, `add x y`, `print x` prints `30`, and both kinds of wrong programs — using a variable that doesn't exist, and declaring one twice — are rejected with the right message at the right place. The only statements still turned away are `if`, `while`, and `end`, which validate but are rejected as "not yet supported" until the control-flow session.

---

## Session 13 (Days 8–9): Control Flow — Block Stack, LABEL/JMP/BR_FALSE (`parser.asm` + `codegen.asm`)

- **Date**: 2026-12-21
- **Procedures**: no new procedures — `TranslateStatement` gains the `STMT_IF`/`STMT_WHILE`/`STMT_END` cases, `CompileProgram` gains the reset + unclosed-block check, and `GenerateCode` gains the `LABEL`/`JMP`/`BR_FALSE` templates. New file-scope state in `parser.asm`: `cfKinds[]`, `cfStart[]`, `cfEnd[]` (parallel stacks, `MAX_BLOCK_DEPTH = 32`), `cfDepth`, `cfNextLabel`.
- **Contract**:
  - **`if a cmp b`** (tokens `[kw][a][cmp][b]`): resolve `a`/`b` via `ResolveOperand`, derive `cmpKind` from the cmp token's **text** (`srcOffset`/`len` slice: len 1 → `<`=`LT`, `>`=`GT`; len 2 first byte `=`/`!`/`<`/`>` → `EQ`/`NE`/`LE`/`GE` — the lexer stores no comparison value in `intVal`), allocate `endLabel` via `AllocLabel`, push `(IF, 0, endLabel)`, emit `BR_FALSE a, cmpKind, b → endLabel`.
  - **`while a cmp b`**: allocate `startLabel` and `endLabel`, push `(WHILE, startLabel, endLabel)`, emit `LABEL startLabel` then the same `BR_FALSE → endLabel`.
  - **`end`**: pop entry `i = cfDepth-1`. WHILE → emit `JMP startLabel` then `LABEL endLabel`; IF → emit `LABEL endLabel` only. Empty stack → Diagnostic "unmatched end" at the `end` token, returns `STATUS_ERR_SYNTAX (3)`. Push at depth 32 → Diagnostic "blocks nested too deeply", returns `STATUS_ERR_RANGE (4)`.
  - **`CompileProgram`**: resets `cfDepth = 0` and `cfNextLabel = 0` at start (fresh label IDs `L_0, L_1, …` per compile); at end-of-file, `cfDepth != 0` → Diagnostic "unclosed block: missing end" at `(lineNum, 1)`, returns 3, no output written.
  - **Codegen**: `LABEL` → `L_<id>:` line; `JMP` → `    jmp L_<id>`; `BR_FALSE` → `mov eax, A` / `cmp eax, B` / **inverse** jump `L_<id>` (`EQ`→`JNE`, `NE`→`JE`, `LT`→`JGE`, `LE`→`JG`, `GT`→`JLE`, `GE`→`JL` — jump *out* when the condition is false). Bad/absent `cmpKind` on a branch → `STATUS_ERR_SYNTAX`.
  - **Safety note**: stack push/pop happens before record emission; an `EmitIR` failure (full IR store) aborts the whole compile in `CompileProgram`, so stack state after a failure is never used.
- **Changed / Added Lines**:
  - `MiniLang/parser.asm`: +3 diagnostics (replacing `errNoControl`), +block-stack/label state, `tr_cond` + `tr_endblk` translation blocks, `tr_emit_fail` tail shared by multi-record statements, `CompileProgram` reset + EOF depth check.
  - `MiniLang/codegen.asm`: +9 jump/label text constants, dispatch for `IR_LABEL`/`IR_JMP`/`IR_BR_FALSE`, three new templates (`do_label`, `do_jmp`, `do_brfalse`).
  - `MiniLang/common.inc`: +`MAX_BLOCK_DEPTH EQU 32`.
  - `tests/`: +`loop.mini/.expected` (sum → `15`), +`iftrue.mini/.expected` (`1`,`0`), +`iffalse.mini/.expected` (`0`), +`nested.mini/.expected` (count → `6`), +`unmatched_end.mini`, +`unclosed.mini` (negative fixtures).
- **Trace Summary**:
  - Normal (`loop.mini`): `while i <= 5` → allocate `L_0` (start) + `L_1` (end), push, emit `LABEL L_0`, `BR_FALSE sym0, LE, imm5 → L_1`; body records; `end` pops WHILE → `JMP L_0`, `LABEL L_1`. Generated asm verified by inspection: `L_0:` / `mov eax, var_0` / `cmp eax, 5` / `jg L_1` (inverse of `<=`) / body / `jmp L_0` / `L_1:`.
  - Invalid: `unmatched_end.mini` (`end` on line 3, empty stack) → `tests\unmatched_end.mini:3:1: error: unmatched end`, exit `3`; `unclosed.mini` (EOF inside `while`, reported at line 6) → `error: unclosed block: missing end`, exit `3`. Neither produces an `.exe`.
  - Bug found & fixed during testing: first run emitted `jne L_L_1` — the jump-mnemonic strings already end in `L_`, and `do_brfalse` appended the label prefix again (MASM `A2006: undefined symbol: L_L_1`). Removed the duplicate append; all tests then passed.
- **Test Results**:
  - `./test.sh` full suite: **PASSED** (`12/12 tests passed`, exit `0`): `loop` → `15`, `iftrue` → `1`/`0`, `iffalse` → `0`, `nested` → `6`, `unmatched_end`/`unclosed` rejected; all Session 12 arithmetic tests still pass.
- **Viva Summary** (say it like this):
  Session 13 added control flow using the same road as everything else — no new pipeline stage. When the translator meets `if` or `while`, it resolves the two operands, reads the comparison operator's text to get a comparison kind, asks `AllocLabel` for fresh label numbers, and pushes an entry onto a block stack that remembers what kind of block is open and where it starts and ends. An `if` becomes a single branch-if-false record aimed at its end label; a `while` additionally emits a label at the top so the body can jump back to it. An `end` pops the stack: for a loop it emits a jump back to the start label plus the end label, for an `if` just the end label — which is why nesting works, because the stack always knows the innermost open block. The code generator turns branch-if-false into a compare plus the *inverse* jump — condition `<=` exits on `jg`, because we only fall through into the body when the condition is true. Bad structure is caught at translation time: an `end` with nothing open is "unmatched end" at that line, and reaching end-of-file with the stack non-empty is "unclosed block". The proof: the sum loop `while i <= 5` prints `15` with exactly the label-and-jump shape you'd expect, both directions of `if` behave correctly, and nested loops count to `6`.
