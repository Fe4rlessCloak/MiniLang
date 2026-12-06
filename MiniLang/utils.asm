INCLUDE Irvine32.inc
INCLUDE common.inc

.code

; ----------------------------------------------------------------------------
; CopyOneArg (internal helper)
; Reads one command-line argument (quoted or unquoted) starting at pCursor.
; If pDst != 0, copies it (max MAX_PATH_LEN - 1 chars) and null-terminates it.
; Stores the updated scan position into [pNextCursor].
; Returns EAX = STATUS_OK, STATUS_ERR_ARGS (missing), or STATUS_ERR_RANGE.
; ----------------------------------------------------------------------------
CopyOneArg PROC USES ebx ecx esi edi,
    pCursor:PTR BYTE,
    pDst:PTR BYTE,
    pNextCursor:PTR DWORD

    mov esi, pCursor
    mov edi, pDst
    xor ecx, ecx                ; ECX = number of characters copied

skip_ws:
    mov al, [esi]
    cmp al, ' '
    je advance_ws
    cmp al, 9                   ; Tab character
    jne check_end
advance_ws:
    inc esi
    jmp skip_ws

check_end:
    cmp al, 0
    je err_missing

    xor bl, bl                  ; BL = 0 (not inside quotes)
    cmp al, '"'
    jne copy_loop
    mov bl, 1                   ; BL = 1 (inside double quotes)
    inc esi                     ; Skip opening quote

copy_loop:
    mov al, [esi]
    cmp al, 0
    je done_token
    cmp bl, 1
    je check_close_quote
    cmp al, ' '
    je done_token
    cmp al, 9
    je done_token
    jmp store_char

check_close_quote:
    cmp al, '"'
    jne store_char
    inc esi                     ; Consume closing quote
    jmp done_token

store_char:
    cmp edi, 0
    je next_src_char            ; Skipping argv[0]: do not write to buffer
    cmp ecx, MAX_PATH_LEN - 1
    jae err_too_long
    mov [edi], al
    inc edi
    inc ecx

next_src_char:
    inc esi
    jmp copy_loop

done_token:
    cmp edi, 0
    je save_cursor
    mov BYTE PTR [edi], 0       ; Null-terminate destination string

save_cursor:
    mov eax, pNextCursor
    mov [eax], esi
    mov eax, STATUS_OK
    ret

err_missing:
    mov eax, STATUS_ERR_ARGS
    ret

err_too_long:
    mov eax, STATUS_ERR_RANGE
    ret
CopyOneArg ENDP

; ----------------------------------------------------------------------------
; ParseCommandLine
; Extracts <input.mini> and <output.asm> from the process command line.
; Returns EAX = STATUS_OK on success, or STATUS_ERR_ARGS / STATUS_ERR_RANGE.
; ----------------------------------------------------------------------------
ParseCommandLine PROC USES esi,
    pInPath:PTR BYTE,
    pOutPath:PTR BYTE
    LOCAL cursor:DWORD

    INVOKE GetCommandLineA      ; Returns pointer to command line string in EAX
    mov cursor, eax

    ; Skip argument 0 (the compiler executable path itself)
    INVOKE CopyOneArg, cursor, 0, ADDR cursor
    cmp eax, STATUS_OK
    jne fail_exit

    ; Read argument 1 (<input.mini>)
    INVOKE CopyOneArg, cursor, pInPath, ADDR cursor
    cmp eax, STATUS_OK
    jne fail_exit

    ; Read argument 2 (<output.asm>)
    INVOKE CopyOneArg, cursor, pOutPath, ADDR cursor

fail_exit:
    ret
ParseCommandLine ENDP

; ----------------------------------------------------------------------------
; ReadSourceFile
; Opens pPath, reads up to bufSize - 1 bytes into pBuf, and null-terminates.
; Stores bytes read into [pBytesRead]. Returns STATUS_OK or STATUS_ERR_IO.
; ----------------------------------------------------------------------------
ReadSourceFile PROC USES ebx ecx edx,
    pPath:PTR BYTE,
    pBuf:PTR BYTE,
    bufSize:DWORD,
    pBytesRead:PTR DWORD
    LOCAL hFile:DWORD

    mov edx, pPath
    call OpenInputFile
    cmp eax, INVALID_HANDLE_VALUE
    je io_err
    mov hFile, eax

    mov ecx, bufSize
    dec ecx                     ; Reserve 1 byte for null terminator
    mov edx, pBuf
    call ReadFromFile
    jc close_err                ; Carry flag set means ReadFromFile failed

    mov ebx, pBuf
    mov BYTE PTR [ebx + eax], 0 ; Null-terminate source buffer
    mov ebx, pBytesRead
    mov [ebx], eax

    mov eax, hFile
    call CloseFile
    mov eax, STATUS_OK
    ret

close_err:
    mov eax, hFile
    call CloseFile
io_err:
    mov eax, STATUS_ERR_IO
    ret
ReadSourceFile ENDP

; ----------------------------------------------------------------------------
; WriteOutputFile
; Creates/overwrites pPath and writes byteCount bytes from pBuf.
; Returns STATUS_OK or STATUS_ERR_IO.
; ----------------------------------------------------------------------------
WriteOutputFile PROC USES ebx ecx edx,
    pPath:PTR BYTE,
    pBuf:PTR BYTE,
    byteCount:DWORD
    LOCAL hFile:DWORD

    mov edx, pPath
    call CreateOutputFile
    cmp eax, INVALID_HANDLE_VALUE
    je write_err
    mov hFile, eax

    mov ecx, byteCount
    mov edx, pBuf
    call WriteToFile
    cmp eax, byteCount
    jne write_close_err

    mov eax, hFile
    call CloseFile
    mov eax, STATUS_OK
    ret

write_close_err:
    mov eax, hFile
    call CloseFile
write_err:
    mov eax, STATUS_ERR_IO
    ret
WriteOutputFile ENDP

; ----------------------------------------------------------------------------
; Internal helper: AppendDiagStr
; Appends null-terminated pStr to [EDI] while ECX < 511. Updates EDI, ECX.
; ----------------------------------------------------------------------------
AppendDiagStr PROC USES eax esi, pStr:PTR BYTE
    mov esi, pStr
    test esi, esi
    jz done_str
next_ch:
    mov al, [esi]
    test al, al
    jz done_str
    cmp ecx, 511
    jae done_str
    mov [edi], al
    inc esi
    inc edi
    inc ecx
    jmp next_ch
done_str:
    ret
AppendDiagStr ENDP

; ----------------------------------------------------------------------------
; Internal helper: AppendDiagUInt
; Formats unsigned DWORD val as decimal ASCII into [EDI] while ECX < 511.
; ----------------------------------------------------------------------------
AppendDiagUInt PROC USES eax ebx edx esi, val:DWORD
    LOCAL tmp[12]:BYTE

    mov eax, val
    lea esi, tmp
    xor ebx, ebx                    ; digit count
div_loop:
    xor edx, edx
    mov esi, 10
    div esi                         ; EAX = quotient, EDX = remainder
    add dl, '0'
    mov tmp[ebx], dl
    inc ebx
    test eax, eax
    jnz div_loop

emit_digits:
    dec ebx
    cmp ecx, 511
    jae done_uint
    mov al, tmp[ebx]
    mov [edi], al
    inc edi
    inc ecx
    test ebx, ebx
    jnz emit_digits
done_uint:
    ret
AppendDiagUInt ENDP

; ----------------------------------------------------------------------------
; PrintDiagnostic
; Formats "<file>:<line>:<col>: error: <msg>\r\n" (or "<file>: error: <msg>\r\n"
; when line == 0) into a 512-byte stack buffer and writes it to STD_ERROR_HANDLE.
; Returns STATUS_OK (0) or STATUS_ERR_IO (2).
; ----------------------------------------------------------------------------
PrintDiagnostic PROC USES ebx ecx edx esi edi,
    pFile:PTR BYTE, line:DWORD, col:DWORD, pMsg:PTR BYTE
    LOCAL diagBuf[512]:BYTE
    LOCAL hErr:DWORD
    LOCAL written:DWORD

    lea edi, diagBuf
    xor ecx, ecx                    ; byte count in diagBuf

    INVOKE AppendDiagStr, pFile
    cmp line, 0
    je emit_err_prefix
    mov BYTE PTR [edi], ':'
    inc edi
    inc ecx
    INVOKE AppendDiagUInt, line
    mov BYTE PTR [edi], ':'
    inc edi
    inc ecx
    INVOKE AppendDiagUInt, col

emit_err_prefix:
    .data
    diagErrTag BYTE ": error: ", 0
    .code
    INVOKE AppendDiagStr, ADDR diagErrTag
    INVOKE AppendDiagStr, pMsg

    cmp ecx, 510
    jae write_diag
    mov BYTE PTR [edi], 13
    inc edi
    mov BYTE PTR [edi], 10
    inc edi
    add ecx, 2

write_diag:
    push ecx
    INVOKE GetStdHandle, STD_ERROR_HANDLE
    pop ecx
    cmp eax, INVALID_HANDLE_VALUE
    je diag_io_err
    mov hErr, eax

    lea edx, diagBuf
    INVOKE WriteFile, hErr, edx, ecx, ADDR written, 0
    test eax, eax
    jz diag_io_err
    mov eax, STATUS_OK
    ret

diag_io_err:
    mov eax, STATUS_ERR_IO
    ret
PrintDiagnostic ENDP

END
