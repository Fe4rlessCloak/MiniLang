#!/usr/bin/env bash
# ============================================================================
# test.sh - Build MiniLang and run the test suite inside a CrossOver bottle
#           on macOS (no Windows PC required).
#
# Usage:
#   ./test.sh                 Build compiler.exe, then run every test case.
#   ./test.sh poc_print42     Run only the named test case(s).
#
# Test case convention (in tests/):
#   <name>.mini               MiniLang source program.
#   <name>.expected           Present -> compile.bat and the Target Executable
#                             must succeed, and stdout must match this file
#                             (CR and an optional leading '+' are ignored).
#                             Absent  -> the program must be rejected at
#                             compile time (non-zero exit, no .exe produced).
#
# Environment overrides:
#   CX_BOTTLE   CrossOver bottle name (default: MiniLang).
#   CX_ROOT     CrossOver tool directory (auto-detected from the usual spots).
#   WINEPREFIX  Bottle directory (default: CrossOver's standard bottle path).
#
# Two Wine quirks this script handles for you:
#   1. Irvine32 writes console output through the Windows console API, so the
#      generated .exe only prints when attached to a pseudo-terminal. Test
#      executables are run under `script` (a pty) and the terminal escape
#      codes are stripped.
#   2. Wine's background wineserver can hold a shell pipe open after the
#      command finished. Output goes to temp files instead of pipes, and the
#      wineserver for the bottle is stopped on exit.
# ============================================================================
set -u

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

# --- Locate CrossOver -------------------------------------------------------
if [ -z "${CX_ROOT:-}" ]; then
    for candidate in \
        "$HOME/Applications/CrossOver.app/Contents/SharedSupport/CrossOver" \
        "/Applications/CrossOver.app/Contents/SharedSupport/CrossOver"; do
        if [ -x "$candidate/bin/wine" ]; then
            CX_ROOT="$candidate"
            break
        fi
    done
fi
if [ -z "${CX_ROOT:-}" ] || [ ! -x "$CX_ROOT/bin/wine" ]; then
    echo "[test] ERROR: CrossOver not found." >&2
    echo "[test]        Set CX_ROOT to .../CrossOver.app/Contents/SharedSupport/CrossOver" >&2
    exit 2
fi

export CX_BOTTLE="${CX_BOTTLE:-MiniLang}"
if [ -z "${WINEPREFIX:-}" ]; then
    WINEPREFIX="$HOME/Library/Application Support/CrossOver/Bottles/$CX_BOTTLE"
fi
export WINEPREFIX

if [ ! -d "$WINEPREFIX/drive_c" ]; then
    echo "[test] ERROR: CrossOver bottle not found at: $WINEPREFIX" >&2
    exit 2
fi

WINE="$CX_ROOT/bin/wine"
WINESERVER="$CX_ROOT/bin/wineserver"

# --- Map the repo path to a Windows drive path inside the bottle ------------
to_win_path() {
    local path="$1" dev name letter target best="" best_len=0
    for dev in "$WINEPREFIX"/dosdevices/*; do
        [ -L "$dev" ] || continue
        name="$(basename "$dev")"
        case "$name" in
            *::) continue ;;   # skip CD-ROM style entries like d::
            ?:)  letter="${name%:}" ;;
            *)   continue ;;
        esac
        target="$(cd "$dev" 2>/dev/null && pwd -P)" || continue
        if [ "$path" = "$target" ] || [ "${path#"$target"/}" != "$path" ]; then
            if [ "${#target}" -gt "$best_len" ]; then
                best="$target"
                best_len="${#target}"
                best_letter="$letter"
            fi
        fi
    done
    if [ -z "$best" ]; then
        return 1
    fi
    local rel="${path#"$best"}"
    rel="${rel#/}"
    if [ -z "$rel" ]; then
        printf '%s:\\' "$best_letter"
    else
        printf '%s:\\%s' "$best_letter" "${rel//\//\\}"
    fi
}

WIN_ROOT="$(to_win_path "$ROOT_DIR")" || {
    echo "[test] ERROR: could not map $ROOT_DIR to a drive inside the bottle." >&2
    exit 2
}
case "$WIN_ROOT" in
    *" "*)
        echo "[test] ERROR: repo path contains spaces, which CrossOver's cmd.exe 'cd /d' rejects: $WIN_ROOT" >&2
        exit 2
        ;;
esac

# --- Temp files & cleanup ---------------------------------------------------
OUT_FILE="$(mktemp "${TMPDIR:-/tmp}/minilang_out.XXXXXX")"
TTY_FILE="$(mktemp "${TMPDIR:-/tmp}/minilang_tty.XXXXXX")"
CLEAN_FILE="$(mktemp "${TMPDIR:-/tmp}/minilang_clean.XXXXXX")"
EXPECT_FILE="$(mktemp "${TMPDIR:-/tmp}/minilang_expect.XXXXXX")"

cleanup() {
    rm -f "$OUT_FILE" "$TTY_FILE" "$CLEAN_FILE" "$EXPECT_FILE"
    "$WINESERVER" -k >/dev/null 2>&1 || true
}
trap cleanup EXIT

# --- Helpers ----------------------------------------------------------------
# Run a cmd.exe command line inside the repo directory. Output (stdout and
# stderr, including Win32 WriteFile output) is captured in $OUT_FILE.
run_win() {
    "$WINE" cmd /c "cd /d $WIN_ROOT && $1" >"$OUT_FILE" 2>&1
}

# Run a command attached to a pseudo-terminal, because Irvine32 console output
# is only visible on a real console. Returns the command's exit status.
run_win_tty() {
    : >"$TTY_FILE"
    script -q -e "$TTY_FILE" "$WINE" cmd /c "cd /d $WIN_ROOT && $1" >/dev/null 2>&1
}

# Strip terminal control codes, CR, and an optional leading '+' from integers.
clean_stream() {
    perl -0777 -pe '
        s/\e\[[0-9;?]*[A-Za-z]//g;
        s/^\^D\x08\x08//;
        s/[\x04\x08]//g;
        s/\r//g;
        s/^\+(\d)/$1/gm;
    ' "$1"
}

show_output() {
    if [ -s "$OUT_FILE" ]; then
        sed 's/\r$//' "$OUT_FILE" | sed 's/^/    | /'
    fi
}

# --- Banner -----------------------------------------------------------------
echo "[test] CrossOver:  $CX_ROOT"
echo "[test] Bottle:     $CX_BOTTLE ($WINEPREFIX)"
echo "[test] Repo (win): $WIN_ROOT"
echo

# --- Build compiler.exe -----------------------------------------------------
echo "=== Build ==="
if run_win 'call crossover_env.bat >nul && call build.bat'; then
    build_rc=0
else
    build_rc=$?
fi
if [ "$build_rc" -ne 0 ] || [ ! -f "$ROOT_DIR/compiler.exe" ]; then
    echo "[FAIL] build compiler.exe (exit code $build_rc)"
    show_output
    echo
    echo "Build failed; stopping before tests."
    exit 1
fi
echo "[PASS] build compiler.exe"
echo

# --- Collect test cases -----------------------------------------------------
all_tests=()
for f in "$ROOT_DIR"/tests/*.mini; do
    [ -f "$f" ] || continue
    base="$(basename "$f" .mini)"
    all_tests+=("$base")
done

if [ "${#all_tests[@]}" -eq 0 ]; then
    echo "[test] No tests/*.mini files found."
    exit 1
fi

if [ "$#" -gt 0 ]; then
    selected=()
    for want in "$@"; do
        want="${want%.mini}"
        if [ ! -f "$ROOT_DIR/tests/$want.mini" ]; then
            echo "[test] ERROR: unknown test '$want' (no tests/$want.mini)" >&2
            exit 2
        fi
        selected+=("$want")
    done
else
    selected=("${all_tests[@]}")
fi

# --- Run tests --------------------------------------------------------------
echo "=== Tests ==="
passed=0
failed=0

for name in "${selected[@]}"; do
    mini_file="$ROOT_DIR/tests/$name.mini"
    expected_file="$ROOT_DIR/tests/$name.expected"
    exe_rel="build\\$name.exe"
    exe_file="$ROOT_DIR/build/$name.exe"
    rm -f "$exe_file"

    # Relative paths avoid Wine cmd.exe quoting quirks with backslash-quote.
    if run_win "call crossover_env.bat >nul && call compile.bat tests\\$name.mini build\\$name.exe"; then
        compile_rc=0
    else
        compile_rc=$?
    fi

    if [ -f "$expected_file" ]; then
        # Positive test: must compile, run, and print the expected output.
        if [ "$compile_rc" -ne 0 ] || [ ! -f "$exe_file" ]; then
            echo "[FAIL] $name: compile failed (exit code $compile_rc)"
            show_output
            failed=$((failed + 1))
            continue
        fi

        if run_win_tty "$exe_rel"; then
            run_rc=0
        else
            run_rc=$?
        fi
        clean_stream "$TTY_FILE" >"$CLEAN_FILE"
        clean_stream "$expected_file" >"$EXPECT_FILE"

        if [ "$run_rc" -ne 0 ]; then
            echo "[FAIL] $name: executable exited with code $run_rc"
            sed 's/^/    | /' "$CLEAN_FILE"
            failed=$((failed + 1))
        elif ! cmp -s "$CLEAN_FILE" "$EXPECT_FILE"; then
            echo "[FAIL] $name: output mismatch"
            echo "  expected:"
            sed 's/^/    | /' "$EXPECT_FILE"
            echo "  actual:"
            sed 's/^/    | /' "$CLEAN_FILE"
            failed=$((failed + 1))
        else
            echo "[PASS] $name: compile + run, output matches tests/$name.expected"
            passed=$((passed + 1))
        fi
    else
        # Negative test: must be rejected at compile time and leave no .exe.
        if [ "$compile_rc" -eq 0 ]; then
            echo "[FAIL] $name: expected compile failure, but it succeeded"
            show_output
            failed=$((failed + 1))
        elif [ -f "$exe_file" ]; then
            echo "[FAIL] $name: compile failed but build/$name.exe was still produced"
            failed=$((failed + 1))
        else
            echo "[PASS] $name: rejected (exit code $compile_rc, no .exe produced)"
            passed=$((passed + 1))
        fi
    fi
done

echo
echo "$passed/$((passed + failed)) tests passed."
[ "$failed" -eq 0 ]
