; ============================================================================
; lexer.asm - Integer parsing and line-by-line tokenization
; ============================================================================
INCLUDE Irvine32.inc
INCLUDE common.inc

.code

; ----------------------------------------------------------------------------
; ParseInteger
;   Converts an ASCII signed decimal slice into a 32-bit signed integer.
;   Grammar: [ "-" ] digit { digit }
;
; Inputs:
;   pStr    - PTR BYTE to the first character of the slice
;   len     - DWORD length of the slice in bytes
;   pOutVal - PTR SDWORD receiving the parsed 32-bit signed value on success
;
; Outputs:
;   EAX = STATUS_OK (0) on success, [pOutVal] updated
;   EAX = STATUS_ERR_SYNTAX (3) if empty, lone '-', or non-digit present
;   EAX = STATUS_ERR_RANGE (4) if outside -2147483648..2147483647
;
; Preserves: EBX, ECX, EDX, ESI, EDI (STDCALL)
; ----------------------------------------------------------------------------
ParseInteger PROC USES ebx ecx edx esi edi,
    pStr:PTR BYTE, len:DWORD, pOutVal:PTR SDWORD

    mov esi, pStr
    mov ecx, len
    test ecx, ecx
    jz err_syntax                   ; Empty slice is invalid

    xor ebx, ebx                    ; EBX = 0 (positive), 1 (negative)
    mov al, [esi]
    cmp al, '-'
    jne parse_digits_init
    mov ebx, 1
    inc esi
    dec ecx
    jz err_syntax                   ; Lone '-' with no digits is invalid

parse_digits_init:
    xor edi, edi                    ; EDI = unsigned 32-bit magnitude accumulator

digit_loop:
    movzx eax, BYTE PTR [esi]
    cmp al, '0'
    jb err_syntax
    cmp al, '9'
    ja err_syntax
    sub eax, '0'                    ; EAX = current digit (0..9)
    push eax                        ; Save digit across MUL

    mov eax, edi
    mov edx, 10
    mul edx                         ; EDX:EAX = magnitude * 10
    test edx, edx
    jnz err_range_pop               ; Overflowed 32 bits

    pop edx                         ; EDX = current digit
    add eax, edx
    jc err_range                    ; Unsigned 32-bit carry on + digit

    test ebx, ebx
    jnz check_neg_limit
    cmp eax, 7FFFFFFFh              ; Max positive = 2147483647
    ja err_range
    jmp store_accum

check_neg_limit:
    cmp eax, 80000000h              ; Max negative magnitude = 2147483648
    ja err_range

store_accum:
    mov edi, eax
    inc esi
    dec ecx
    jnz digit_loop

    mov eax, edi
    test ebx, ebx
    jz write_result
    neg eax                         ; Two's complement negate (80000000h stays -2147483648)

write_result:
    mov edx, pOutVal
    mov [edx], eax
    mov eax, STATUS_OK
    ret

err_range_pop:
    pop eax                         ; Balance stack before returning
err_range:
    mov eax, STATUS_ERR_RANGE
    ret

err_syntax:
    mov eax, STATUS_ERR_SYNTAX
    ret
ParseInteger ENDP

; ----------------------------------------------------------------------------
; TokenizeLine
;   Scans one source line (without CR/LF) into an array of TOKEN structs.
;
; Inputs:
;   pSrc         - PTR BYTE base of source buffer
;   lineStartOff - DWORD byte offset of this line in pSrc
;   lineLen      - DWORD length of this line in bytes
;   lineNum      - DWORD 1-based line number
;   pTokens      - PTR TOKEN caller buffer (at least MAX_TOKENS_PER_LINE slots)
;   pTokenCount  - PTR DWORD receiving number of tokens emitted (0..16)
;
; Outputs:
;   EAX = STATUS_OK (0) on success, [pTokenCount] updated
;   EAX = STATUS_ERR_SYNTAX (3) on invalid character or malformed number
;   EAX = STATUS_ERR_RANGE (4) on integer overflow or > MAX_TOKENS_PER_LINE
;
; Preserves: EBX, ECX, EDX, ESI, EDI (STDCALL)
; ----------------------------------------------------------------------------
TokenizeLine PROC USES ebx ecx edx esi edi,
    pSrc:PTR BYTE, lineStartOff:DWORD, lineLen:DWORD, lineNum:DWORD,
    pTokens:PTR TOKEN, pTokenCount:PTR DWORD

    LOCAL tokCount:DWORD
    LOCAL intTmp:SDWORD
    LOCAL tokStart:DWORD
    LOCAL tokLen:DWORD
    LOCAL pSlice:PTR BYTE

    mov tokCount, 0
    mov esi, pSrc
    add esi, lineStartOff           ; ESI = start of this line
    xor ebx, ebx                    ; EBX = 0-based index within line
    mov edi, pTokens                ; EDI = current TOKEN slot pointer

scan_loop:
    cmp ebx, lineLen
    jae tok_done
    mov al, [esi + ebx]
    cmp al, ' '
    je skip_ws
    cmp al, 9                       ; Tab
    je skip_ws
    cmp al, ';'                     ; Comment to end of line
    je tok_done

    mov tokStart, ebx
    mov intTmp, 0

    ; Identifier / keyword start: [A-Za-z_]
    cmp al, '_'
    je scan_ident
    cmp al, 'A'
    jb check_num
    cmp al, 'Z'
    jbe scan_ident
    cmp al, 'a'
    jb check_num
    cmp al, 'z'
    jbe scan_ident

check_num:
    cmp al, '-'
    je scan_num_minus
    cmp al, '0'
    jb check_ops
    cmp al, '9'
    jbe scan_num_loop
    jmp check_ops

skip_ws:
    inc ebx
    jmp scan_loop

scan_ident:
    inc ebx
ident_loop:
    cmp ebx, lineLen
    jae ident_done
    mov al, [esi + ebx]
    cmp al, '_'
    je ident_next
    cmp al, '0'
    jb ident_done
    cmp al, '9'
    jbe ident_next
    cmp al, 'A'
    jb ident_done
    cmp al, 'Z'
    jbe ident_next
    cmp al, 'a'
    jb ident_done
    cmp al, 'z'
    jbe ident_next
    jmp ident_done
ident_next:
    inc ebx
    jmp ident_loop
ident_done:
    mov eax, TOK_IDENT
    jmp emit_tok

scan_num_minus:
    inc ebx
scan_num_loop:
    cmp ebx, lineLen
    jae num_done
    mov al, [esi + ebx]
    cmp al, '_'
    je num_next
    cmp al, '0'
    jb num_done
    cmp al, '9'
    jbe num_next
    cmp al, 'A'
    jb num_done
    cmp al, 'Z'
    jbe num_next
    cmp al, 'a'
    jb num_done
    cmp al, 'z'
    jbe num_next
    jmp num_done
num_next:
    inc ebx
    jmp scan_num_loop
num_done:
    mov ecx, tokStart
    mov edx, ebx
    sub edx, ecx
    mov tokLen, edx
    lea eax, [esi + ecx]
    mov pSlice, eax
    INVOKE ParseInteger, pSlice, tokLen, ADDR intTmp
    cmp eax, STATUS_OK
    jne tok_fail
    mov eax, TOK_INT
    jmp emit_tok

check_ops:
    cmp al, '='
    je op_eq
    cmp al, '!'
    je op_ne
    cmp al, '<'
    je op_cmp1
    cmp al, '>'
    je op_cmp1
    jmp err_tok_syntax

op_eq:
    inc ebx
    cmp ebx, lineLen
    jae op_assign
    cmp BYTE PTR [esi + ebx], '='
    jne op_assign
    inc ebx
    mov eax, TOK_CMP
    jmp emit_tok
op_assign:
    mov eax, TOK_ASSIGN
    jmp emit_tok

op_ne:
    inc ebx
    cmp ebx, lineLen
    jae err_tok_syntax
    cmp BYTE PTR [esi + ebx], '='
    jne err_tok_syntax
    inc ebx
    mov eax, TOK_CMP
    jmp emit_tok

op_cmp1:
    inc ebx
    cmp ebx, lineLen
    jae op_cmp_emit
    cmp BYTE PTR [esi + ebx], '='
    jne op_cmp_emit
    inc ebx
op_cmp_emit:
    mov eax, TOK_CMP

emit_tok:
    cmp tokCount, MAX_TOKENS_PER_LINE
    jae err_tok_range
    mov (TOKEN PTR [edi]).kind, eax
    mov ecx, tokStart
    mov edx, lineStartOff
    add edx, ecx
    mov (TOKEN PTR [edi]).srcOffset, edx
    mov edx, ebx
    sub edx, ecx
    mov (TOKEN PTR [edi]).len, edx
    mov edx, lineNum
    mov (TOKEN PTR [edi]).line, edx
    inc ecx                         ; 1-based column
    mov (TOKEN PTR [edi]).col, ecx
    mov edx, intTmp
    mov (TOKEN PTR [edi]).intVal, edx
    add edi, SIZEOF TOKEN
    inc tokCount
    jmp scan_loop

tok_done:
    mov edx, pTokenCount
    mov eax, tokCount
    mov [edx], eax
    mov eax, STATUS_OK
    ret

err_tok_range:
    mov eax, STATUS_ERR_RANGE
    ret

err_tok_syntax:
    mov eax, STATUS_ERR_SYNTAX
tok_fail:
    ret
TokenizeLine ENDP

END
