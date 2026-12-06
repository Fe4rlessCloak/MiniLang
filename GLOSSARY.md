# MiniLang

A minimal ahead-of-time compiler written in 32-bit x86 assembly that translates MiniLang source code into a standalone Windows console program.

## Language

**Source Program**:
The `.mini` input text file written by the user in the MiniLang language.
_Avoid_: Input code, script, user file

**Intermediate Representation (IR)**:
The compiler's internal, target-independent list of instructions produced from a **Source Program** before x86 code is generated.
_Avoid_: Bytecode, AST, IR array

**Emitted Assembly**:
The MASM `.asm` text file written out by the compiler from the **Intermediate Representation (IR)**.
_Avoid_: Generated code, output ASM, target source

**Target Executable**:
The standalone Windows `.exe` program produced by assembling and linking the **Emitted Assembly**.
_Avoid_: Output binary, compiled app, output exe

**Status Code**:
The numeric result returned by a compiler procedure or process (`0` for success, non-zero for failure).
_Avoid_: Error code, return flag, exit value

**Diagnostic**:
A formatted error message reporting a failure reason and its location in the **Source Program** (`file:line:col: error: ...`).
_Avoid_: Error string, log message, exception

**Token**:
A single recognized word, signed integer, or operator from one line of a **Source Program**, recorded with its kind, line, and column.
_Avoid_: Lexeme, symbol, word

**Statement**:
One MiniLang instruction on a single line of a **Source Program** (such as `let`, `set`, `add`, `sub`, `print`, `if`, `while`, `end`, or `read`).
_Avoid_: Command, line, expression

**Operand**:
A value argument to a **Statement** or **Intermediate Representation (IR)** instruction, representing either a declared variable or a 32-bit signed integer literal.
_Avoid_: Argument, parameter, value
