INCLUDE Irvine32.inc
INCLUDE common.inc

.data
errArgsMsg   BYTE "Usage: compiler.exe <input.mini> <output.asm>", 0
errIoMsg     BYTE "error: file I/O failed", 0
errSyntaxMsg BYTE "error: expected 'print <integer>'", 0
errRangeMsg  BYTE "error: output buffer full", 0

asmHeader    BYTE "INCLUDE Irvine32.inc", 13, 10, ".code", 13, 10, "main PROC", 13, 10, 0
asmMovEax    BYTE "    mov eax, ", 0
asmPrintTail BYTE 13, 10, "    call WriteInt", 13, 10, "    call Crlf", 13, 10, 0
asmFooter    BYTE "    exit", 13, 10, "main ENDP", 13, 10, "END main", 13, 10, 0
kwPrint      BYTE "print", 0

.data?
inPath       BYTE MAX_PATH_LEN DUP(?)
outPath      BYTE MAX_PATH_LEN DUP(?)
srcBuf       BYTE SRC_BUF_SIZE DUP(?)
outBuf       BYTE OUT_BUF_SIZE DUP(?)
bytesRead    DWORD ?
outLen       DWORD ?

.data
symCount     DWORD 0
irCount      DWORD 0
symTable     SYMBOL MAX_SYMBOLS DUP( < > )
irTable      IR MAX_IR_RECORDS DUP( < > )
tokenArr     TOKEN MAX_TOKENS_PER_LINE DUP( < > )

.code

; Appends null-terminated string pStr to outBuf (updates outLen).
; Returns STATUS_OK or STATUS_ERR_RANGE if outBuf is full.
AppendStr PROC USES ecx esi edi, pStr:PTR BYTE
    mov esi, pStr
    mov edi, OFFSET outBuf
    add edi, outLen
    mov ecx, outLen
copy_next:
    mov al, [esi]
    cmp al, 0
    je append_done
    cmp ecx, OUT_BUF_SIZE - 1
    jae append_full
    mov [edi], al
    inc esi
    inc edi
    inc ecx
    jmp copy_next
append_done:
    mov BYTE PTR [edi], 0
    mov outLen, ecx
    mov eax, STATUS_OK
    ret
append_full:
    mov eax, STATUS_ERR_RANGE
    ret
AppendStr ENDP

; Minimal Days 1-2 PoC: scans srcBuf for 'print <INT>' lines and builds outBuf.
CompilePrintLines PROC USES ebx ecx esi edi
    LOCAL numBuf[16]:BYTE

    mov outLen, 0
    INVOKE AppendStr, ADDR asmHeader
    cmp eax, STATUS_OK
    jne fail_compile

    mov esi, OFFSET srcBuf
next_line:
    mov al, [esi]
    cmp al, 0
    je emit_end
    cmp al, ' '
    je skip_char
    cmp al, 9
    je skip_char
    cmp al, 13
    je skip_char
    cmp al, 10
    je skip_char
    cmp al, ';'
    je skip_comment
    jmp match_print

skip_char:
    inc esi
    jmp next_line

skip_comment:
    mov al, [esi]
    cmp al, 0
    je emit_end
    cmp al, 10
    je next_line
    inc esi
    jmp skip_comment

match_print:
    mov edi, OFFSET kwPrint
    mov ecx, 5
cmp_kw:
    mov al, [esi]
    cmp al, [edi]
    jne syntax_err
    inc esi
    inc edi
    loop cmp_kw

    ; Require at least one space or tab after "print"
    mov al, [esi]
    cmp al, ' '
    je skip_ws_arg
    cmp al, 9
    jne syntax_err

skip_ws_arg:
    mov al, [esi]
    cmp al, ' '
    je adv_ws_arg
    cmp al, 9
    jne parse_num
adv_ws_arg:
    inc esi
    jmp skip_ws_arg

parse_num:
    INVOKE AppendStr, ADDR asmMovEax
    cmp eax, STATUS_OK
    jne fail_compile

    ; Copy optional '-' and digits into numBuf, then append to outBuf
    lea edi, numBuf
    xor ecx, ecx
    mov al, [esi]
    cmp al, '-'
    jne check_first_digit
    mov [edi], al
    inc edi
    inc esi
    inc ecx

check_first_digit:
    mov al, [esi]
    cmp al, '0'
    jb syntax_err
    cmp al, '9'
    ja syntax_err

copy_digits:
    mov al, [esi]
    cmp al, '0'
    jb finish_num
    cmp al, '9'
    ja finish_num
    cmp ecx, 14
    jae syntax_err
    mov [edi], al
    inc edi
    inc esi
    inc ecx
    jmp copy_digits

finish_num:
    mov BYTE PTR [edi], 0
    INVOKE AppendStr, ADDR numBuf
    cmp eax, STATUS_OK
    jne fail_compile

    INVOKE AppendStr, ADDR asmPrintTail
    cmp eax, STATUS_OK
    jne fail_compile

    ; Rest of line: only spaces, tabs, optional ';' comment, CR/LF, or EOF
trail_ws:
    mov al, [esi]
    cmp al, 0
    je emit_end
    cmp al, 10
    je next_line
    cmp al, 13
    je next_line
    cmp al, ';'
    je skip_comment
    cmp al, ' '
    je adv_trail
    cmp al, 9
    je adv_trail
    jmp syntax_err
adv_trail:
    inc esi
    jmp trail_ws

emit_end:
    INVOKE AppendStr, ADDR asmFooter
    ret

syntax_err:
    mov eax, STATUS_ERR_SYNTAX
fail_compile:
    ret
CompilePrintLines ENDP

main PROC
    INVOKE ParseCommandLine, ADDR inPath, ADDR outPath
    cmp eax, STATUS_OK
    je read_src
    mov edx, OFFSET errArgsMsg
    jmp print_err

read_src:
    INVOKE ReadSourceFile, ADDR inPath, ADDR srcBuf, SRC_BUF_SIZE, ADDR bytesRead
    cmp eax, STATUS_OK
    je compile_src
    mov edx, OFFSET errIoMsg
    jmp print_err

compile_src:
    INVOKE CompileProgram, ADDR inPath, ADDR srcBuf, ADDR symTable, ADDR symCount, ADDR irTable, ADDR irCount, ADDR tokenArr
    cmp eax, STATUS_OK
    je gen_src
    push eax
    call ExitProcess

gen_src:
    INVOKE GenerateCode, ADDR outBuf, ADDR outLen, ADDR irTable, irCount, symCount
    cmp eax, STATUS_OK
    je write_out
    mov edx, OFFSET errRangeMsg
    jmp print_err

write_out:
    INVOKE WriteOutputFile, ADDR outPath, ADDR outBuf, outLen
    cmp eax, STATUS_OK
    je exit_ok
    mov edx, OFFSET errIoMsg

print_err:
    push eax
    call WriteString
    call Crlf
    pop eax
    INVOKE ExitProcess, eax

exit_ok:
    INVOKE ExitProcess, STATUS_OK
main ENDP

END main
