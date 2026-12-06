# Mac CrossOver Toolchain Guide (MiniLang)

This guide explains how to build and test **MiniLang** inside a **CrossOver** Windows bottle on macOS (for you or an AI agent running on your Mac).

## 1. Prerequisites inside the CrossOver Bottle

1. Use a **Windows 10 / 11 32-bit or 64-bit bottle** with WOW64 (32-bit x86 execution) enabled.
2. Install or provision the **x86 MSVC / MASM tools** (`ml.exe`, `link.exe`, and Windows SDK x86 `kernel32.lib`, `user32.lib`).
3. Place the **Irvine32** files in a folder inside the bottle (for example, `C:\Irvine\`) containing:
   - `Irvine32.inc` (and any files it includes, such as `SmallWin.inc` and `VirtualKeys.inc`)
   - `Irvine32.lib`

## 2. Environment Variables (No Hardcoded Paths)

Our scripts (`build.bat` and `compile.bat`) never hardcode `C:\Irvine` or Visual Studio paths. Before running them inside the CrossOver `cmd.exe` shell, set:

```bat
set IRVINE_INCLUDE=C:\Irvine
set IRVINE_LIB=C:\Irvine
```

If `ml.exe` or `link.exe` are not on `PATH` inside the bottle, also set:

```bat
set MINILANG_ML=C:\path\to\HostX86\x86\ml.exe
set MINILANG_LINK=C:\path\to\HostX86\x86\link.exe
```

And ensure `INCLUDE` / `LIB` include the Windows SDK x86 library folders (or run from an x86 Developer Command Prompt inside the bottle).

## 3. Smoke-Test Checklist (Days 1–2)

Run these commands from the repo root inside CrossOver `cmd.exe`:

1. **Build `compiler.exe`**:
   ```bat
   build.bat
   ```
   Expected: `[build] Success: "...\compiler.exe"` and exit code `0`.

2. **Verify `compiler.exe` runs**:
   ```bat
   compiler.exe
   ```
   *(Once Days 1–2 PoC is complete, test with a `.mini` file via `compile.bat`.)*

3. **Test `compile.bat` on `print 42`** *(after Session 3)*:
   ```bat
   compile.bat tests\poc_print42.mini build\poc_print42.exe
   build\poc_print42.exe
   ```
   Expected output: `+42` (or `42`).

## 4. Test Log

| Date | Bottle / macOS | `build.bat` | `compile.bat` | Notes |
| --- | --- | --- | --- | --- |
| 2026-12-06 | `MiniLang` / macOS | PASS | PASS | `build.bat` updated (`pushd` + unquoted `*.asm` for Wine `cmd.exe`); `poc_print42.exe` printed `+42` and `-7`; `poc_invalid.mini` failed at Stage 1 (exit code `1`, no `.exe` produced). |
