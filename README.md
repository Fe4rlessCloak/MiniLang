# MiniLang

A minimal ahead-of-time (AOT) compiler written in 32-bit x86 assembly (MASM) that compiles a custom line-oriented integer language (`.mini`) into MASM x86 assembly (`.asm`), which is then assembled and linked into standalone 32-bit Windows console executables (`.exe`).

> **Project Status:** Early setup / specification stage. The repository currently contains the Visual Studio solution (`MiniLang.slnx`, `MiniLang/MiniLang.vcxproj`), a MASM + Irvine32 setup verification program (`MiniLang/main.asm`), and the technical design documents in `docs/`. The full multi-module compiler, scripts, and test suite described below follow the [MiniLang Technical Design Document v1.2](docs/MiniLang_Technical_Design_v1.2.docx).

---

## Goals & Scope

| Milestone | Scope |
| :--- | :--- |
| **Proof of Concept** | Read `print 42` from a source file; emit, assemble, and run a valid program. |
| **MVP (Required)** | Variables, assignment, integer arithmetic, printing, source-file input, IR, x86 output, and diagnostics. |
| **Final COAL Target** | `if` and `while` blocks, signed comparisons, nested blocks, and optional `read` integer input. |
| **Stretch Only** | ARM64 backend, multiplication, richer expressions, and expandable storage. |

### Non-Goals
- No custom assembler, linker, virtual machine, JIT, or optimization passes.
- No functions, recursion, strings, GUI, or arbitrary-precision arithmetic.
- Finite 32-bit signed integer storage; Turing completeness is not a goal of this release.

---

## Language Specification

MiniLang uses a **line-oriented, case-sensitive** syntax with one statement per line and spaces/tabs separating tokens. Blank lines and `;`-to-end-of-line comments are ignored, and both `CRLF` and `LF` line endings (including a final line without a newline) are supported.

### Grammar

```ebnf
program   := { line }
line      := [ statement ] [ comment ] NEWLINE
statement := "let" ID "=" INT
           | "set" ID operand
           | "add" ID operand
           | "sub" ID operand
           | "print" operand
           | "if" operand CMP operand
           | "while" operand CMP operand
           | "end"
           | "read" ID                         (* optional *)
operand   := ID | INT
CMP       := "==" | "!=" | "<" | "<=" | ">" | ">="
ID        := letter_or_underscore { letter_digit_or_underscore }
INT       := [ "-" ] digit { digit }
```

### Semantics
- **Types & Range:** All values are signed 32-bit integers (`-2147483648` to `2147483647`). `add` and `sub` wrap modulo $2^{32}$, and comparisons are signed.
- **Declarations:** `let` declares a global variable at top level and initializes it when executed. Variables must be declared before use, and duplicate declarations are rejected. Keywords cannot be used as identifiers.
- **Statements:** `set` assigns an existing variable; `add` and `sub` modify the destination in place; `print` outputs a signed decimal integer followed by a newline; `if` and `while` support nesting and are closed by `end` (no `else` initially); `read` (if implemented) reads a signed integer into an existing variable.

### Example Program

```text
let n = 5
let sum = 0
while n > 0
    add sum n
    sub n 1
end
print sum
```

Expected output: `15`.

---

## Compiler Architecture

MiniLang compiles source files through a multi-stage pipeline without evaluating user programs at compile time:

```text
Source (.mini)
  -> File reader
  -> Lexer
  -> Parser + Symbol table
  -> IR instruction array
  -> x86 emitter
  -> Output (.asm)
  -> MASM (ml.exe) + Linker (link.exe)
  -> Native executable (.exe)
```

### Planned Modules

| Module | Responsibility |
| :--- | :--- |
| `main.asm` | Parse input/output paths, coordinate compilation phases, and propagate exit status. |
| `lexer.asm` | Scan source bytes, recognize identifiers, keywords, signed integers, and operators; track line/column numbers. |
| `parser.asm` | Validate grammar, resolve symbols, manage the `if`/`while` block stack, and emit IR. |
| `symbols.asm` | Insert/search variable names and assign stable numeric IDs. |
| `ir.asm` | Store typed IR instructions and allocate unique label IDs. |
| `codegen.asm` | Emit `.data` declarations (`var_0`, ...), x86 instruction templates, and program footer. |
| `utils.asm` / `common.inc` | Checked buffer operations, numeric formatting, shared structs, constants, and diagnostics. |

### Intermediate Representation (IR)

| Instruction | Meaning |
| :--- | :--- |
| `SET dst, src` | Assign literal or symbol value to destination. |
| `ADD dst, src` / `SUB dst, src` | Modify destination variable in place at runtime. |
| `PRINT src` / `READ dst` | Runtime signed integer console output / optional input. |
| `LABEL id` | Define a generated control-flow target (`L_0`, ...). |
| `JMP id` | Unconditional branch. |
| `BR_FALSE a, cmp, b, id` | Branch to `id` if comparison evaluates false. |

### Resource Limits & Diagnostics
- **Proposed Limits:** 64 KiB source buffer, 32-byte identifiers (including terminator), 256 symbols, 2,048 IR records, and 32 nested blocks. Capacities are checked before writes, and over-limit input is rejected explicitly.
- **Error Reporting:** First-error termination with source location, e.g.:
  ```text
  program.mini:4:7: error: undeclared variable "total"
  ```
- **Phase Boundary:** Input is parsed completely before opening the output `.asm` file; failed compilations do not report success or produce executables.

---

## Toolchain & Requirements

- **Target & Implementation:** 32-bit x86 MASM (`ml.exe` / `link.exe`)
- **Runtime Library:** [Irvine32](http://asmirvine.com/) (statically linked for standalone PE32 console executables)
- **Build Environment:** Windows with Visual Studio Build Tools (x86 tools and Windows SDK), or a compatible x86 MASM toolchain (e.g., Visual Studio `MiniLang.slnx` / x86 Developer Command Prompt)

### Planned CLI & Scripts
Once implemented, the build and compilation workflow uses:
- `build.bat` — Assembles all seven source modules and links `compiler.exe` (honoring `MINILANG_ML`, `MINILANG_LINK`, `IRVINE_INCLUDE`, `IRVINE_LIB`, or `PATH`/`INCLUDE`/`LIB`).
- `compile.bat <input.mini> <output.exe>` — Runs `compiler.exe`, `ml.exe /c /coff`, and `link.exe /MACHINE:X86 /SUBSYSTEM:CONSOLE` in sequence, checking each exit code.
- `compiler.exe "<input.mini>" "<output.asm>"` — Emits MASM assembly directly from a MiniLang source file.

---

## Testing & Acceptance Criteria

- **Valid Programs:** Compile, assemble, link, execute, and compare console output (normalizing optional leading `+` from Irvine32 `WriteInt`) across arithmetic, 32-bit wraparound, `set` variable-to-variable copies, `if`/`while` nesting, comments, and `CRLF`/`LF`/no-trailing-newline inputs.
- **Invalid Programs:** Verify nonzero exit status and line-numbered diagnostics for unknown keywords, missing operands, undeclared/duplicate variables, out-of-range literals, capacity overflows, unmatched `end` / unclosed blocks, and I/O failures.

---

## Repository Structure

```text
MiniLang/
├── MiniLang.slnx                       # Visual Studio solution
├── MiniLang/
│   ├── MiniLang.vcxproj                # MSBuild project configuration
│   └── main.asm                        # Current MASM + Irvine32 setup smoke test
├── docs/
│   ├── MiniLang_Technical_Design-V1.docx
│   ├── MiniLang_Technical_Design_v1.1.docx
│   └── MiniLang_Technical_Design_v1.2.docx
└── README.md
```
