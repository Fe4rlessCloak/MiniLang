; ============================================================================
; codegen.asm - x86 emitter: walk IR records, append MASM text to a buffer
;   Arithmetic subset only this session: SET / ADD / SUB / PRINT / READ.
;   LABEL / JMP / BR_FALSE templates arrive with the control-flow stage.
; ============================================================================
INCLUDE Irvine32.inc
INCLUDE common.inc

.data
cgHeader   BYTE "INCLUDE Irvine32.inc", 13, 10, 0
cgDataSec  BYTE ".data", 13, 10, 0
cgVarPre   BYTE "var_", 0
cgVarSuf   BYTE " DWORD 0", 13, 10, 0
cgCodeSec  BYTE ".code", 13, 10, "main PROC", 13, 10, 0
cgMovEax   BYTE "    mov eax, ", 0
cgMov      BYTE "    mov ", 0
cgAddEax   BYTE "    add eax, ", 0
cgSubEax   BYTE "    sub eax, ", 0
cgComma    BYTE ", ", 0
cgStoreEax BYTE ", eax", 13, 10, 0
cgCrlf     BYTE 13, 10, 0
cgPrint    BYTE "    call WriteInt", 13, 10, "    call Crlf", 13, 10, 0
cgRead     BYTE "    call ReadInt", 13, 10, "    mov ", 0
cgFooter   BYTE "    exit", 13, 10, "main ENDP", 13, 10, "END main", 13, 10, 0

.code

; ----------------------------------------------------------------------------
; AppendOutChar: store one byte at [pLen] of pBuf if there is room.
; Returns STATUS_OK or STATUS_ERR_RANGE (nothing stored).
; ----------------------------------------------------------------------------
AppendOutChar PROC USES ebx ecx edx,
    pBuf:PTR BYTE, pLen:PTR DWORD, chVal:DWORD

    mov ecx, chVal
    mov ebx, pLen
    mov eax, [ebx]
    cmp eax, OUT_BUF_SIZE - 1
    jae err_range
    mov edx, pBuf
    mov [edx + eax], cl
    inc eax
    mov [ebx], eax
    mov eax, STATUS_OK
    ret
err_range:
    mov eax, STATUS_ERR_RANGE
    ret
AppendOutChar ENDP

; ----------------------------------------------------------------------------
; AppendOutStr: append null-terminated pStr to pBuf at *[pLen].
; The length is written back only on success.
; Returns STATUS_OK or STATUS_ERR_RANGE.
; ----------------------------------------------------------------------------
AppendOutStr PROC USES ecx edx esi edi,
    pBuf:PTR BYTE, pLen:PTR DWORD, pStr:PTR BYTE
    LOCAL curLen:DWORD

    mov edx, pLen
    mov eax, [edx]
    mov curLen, eax
    mov edi, pBuf
    add edi, eax
    mov ecx, eax                    ; ECX = running length
    mov esi, pStr
copy_next:
    mov al, [esi]
    test al, al
    jz copy_done
    cmp ecx, OUT_BUF_SIZE - 1
    jae err_range
    mov [edi], al
    inc esi
    inc edi
    inc ecx
    jmp copy_next
copy_done:
    mov edx, pLen
    mov [edx], ecx
    mov eax, STATUS_OK
    ret
err_range:
    mov eax, STATUS_ERR_RANGE
    ret
AppendOutStr ENDP

; ----------------------------------------------------------------------------
; AppendOutUInt: append unsigned decimal text of val to pBuf at *[pLen].
; ----------------------------------------------------------------------------
AppendOutUInt PROC USES ebx ecx edx esi,
    pBuf:PTR BYTE, pLen:PTR DWORD, val:DWORD
    LOCAL tmp[12]:BYTE
    LOCAL cnt:DWORD
    LOCAL chVal:DWORD

    mov eax, val
    lea esi, tmp
    xor ebx, ebx                    ; Digit count (stored reversed)
div_loop:
    xor edx, edx
    mov ecx, 10
    div ecx                         ; EAX = quotient, EDX = remainder
    add dl, '0'
    mov [esi + ebx], dl
    inc ebx
    test eax, eax
    jnz div_loop
    mov cnt, ebx
emit_loop:
    dec ebx
    js emit_done
    movzx eax, BYTE PTR [esi + ebx]
    mov chVal, eax
    INVOKE AppendOutChar, pBuf, pLen, chVal
    cmp eax, STATUS_OK
    jne emit_fail
    jmp emit_loop
emit_done:
    mov eax, STATUS_OK
emit_fail:
    ret
AppendOutUInt ENDP

; ----------------------------------------------------------------------------
; AppendOutInt: append signed decimal text of val (handles -2147483648
; by formatting its 80000000h magnitude as unsigned).
; ----------------------------------------------------------------------------
AppendOutInt PROC,
    pBuf:PTR BYTE, pLen:PTR DWORD, val:DWORD
    LOCAL mag:DWORD

    mov eax, val
    test eax, eax
    jns mag_copy
    INVOKE AppendOutChar, pBuf, pLen, '-'
    cmp eax, STATUS_OK
    jne int_fail
    mov eax, val
    neg eax
    mov mag, eax
    INVOKE AppendOutUInt, pBuf, pLen, mag
    ret
mag_copy:
    mov mag, eax
    INVOKE AppendOutUInt, pBuf, pLen, mag
int_fail:
    ret
AppendOutInt ENDP

; ----------------------------------------------------------------------------
; EmitOperand: append operand text - "var_<id>" for OPR_SYM,
; signed decimal for OPR_IMM. STATUS_ERR_SYNTAX for OPR_NONE/other.
; ----------------------------------------------------------------------------
EmitOperand PROC USES edx,
    pBuf:PTR BYTE, pLen:PTR DWORD, pOperand:PTR OPERAND
    LOCAL tmpVal:DWORD

    mov edx, pOperand
    mov eax, (OPERAND PTR [edx]).value
    mov tmpVal, eax
    cmp (OPERAND PTR [edx]).kind, OPR_SYM
    je emit_sym
    cmp (OPERAND PTR [edx]).kind, OPR_IMM
    je emit_imm
    mov eax, STATUS_ERR_SYNTAX
    ret
emit_sym:
    INVOKE AppendOutStr, pBuf, pLen, ADDR cgVarPre
    cmp eax, STATUS_OK
    jne emit_fail
    INVOKE AppendOutUInt, pBuf, pLen, tmpVal
    ret
emit_imm:
    INVOKE AppendOutInt, pBuf, pLen, tmpVal
emit_fail:
    ret
EmitOperand ENDP

; ----------------------------------------------------------------------------
; GenerateCode
;   Resets *[pOutLen] to 0, then appends to pOutBuf: program header,
;   .data declarations var_0..var_<symCount-1>, .code/main PROC, one
;   template per IR record (SET/ADD/SUB/PRINT/READ), and the footer.
;   Destinations of SET/ADD/SUB/READ must be OPR_SYM operands.
;   Returns STATUS_OK, STATUS_ERR_SYNTAX (unknown opcode, bad operand
;   kind, or non-symbol destination), or STATUS_ERR_RANGE (out of space).
;   STDCALL, preserves EBX, ECX, EDX, ESI, EDI.
; ----------------------------------------------------------------------------
GenerateCode PROC USES ebx ecx edx esi edi,
    pOutBuf:PTR BYTE, pOutLen:PTR DWORD, pRecords:PTR IR,
    irCount:DWORD, symCount:DWORD
    LOCAL idx:DWORD
    LOCAL opA:PTR OPERAND
    LOCAL opB:PTR OPERAND
    LOCAL opStr:PTR BYTE
    LOCAL curId:DWORD

    mov edx, pOutLen
    mov DWORD PTR [edx], 0

    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgHeader
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgDataSec
    cmp eax, STATUS_OK
    jne gen_fail

    mov curId, 0
var_loop:
    mov eax, curId
    cmp eax, symCount
    jae var_done
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgVarPre
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutUInt, pOutBuf, pOutLen, curId
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgVarSuf
    cmp eax, STATUS_OK
    jne gen_fail
    inc curId
    jmp var_loop
var_done:
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgCodeSec
    cmp eax, STATUS_OK
    jne gen_fail

    mov esi, pRecords               ; ESI = current IR record
    mov idx, 0
rec_loop:
    mov eax, idx
    cmp eax, irCount
    jae rec_done
    lea eax, [esi + 4]
    mov opA, eax                    ; &record.a (offset 4)
    lea eax, [esi + 12]
    mov opB, eax                    ; &record.b (offset 12)

    mov eax, (IR PTR [esi]).opcode
    cmp eax, IR_SET
    je do_set
    cmp eax, IR_ADD
    je do_arith
    cmp eax, IR_SUB
    je do_arith
    cmp eax, IR_PRINT
    je do_print
    cmp eax, IR_READ
    je do_read
    mov eax, STATUS_ERR_SYNTAX      ; Jumps/labels: later session
    ret

do_set:
    cmp (IR PTR [esi]).a.kind, OPR_SYM
    jne gen_syntax
    cmp (IR PTR [esi]).b.kind, OPR_IMM
    je set_imm
    cmp (IR PTR [esi]).b.kind, OPR_SYM
    jne gen_syntax
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgMovEax
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE EmitOperand, pOutBuf, pOutLen, opB
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgCrlf
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgMov
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE EmitOperand, pOutBuf, pOutLen, opA
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgStoreEax
    cmp eax, STATUS_OK
    jne gen_fail
    jmp rec_next
set_imm:
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgMov
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE EmitOperand, pOutBuf, pOutLen, opA
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgComma
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE EmitOperand, pOutBuf, pOutLen, opB
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgCrlf
    cmp eax, STATUS_OK
    jne gen_fail
    jmp rec_next

do_arith:
    cmp (IR PTR [esi]).a.kind, OPR_SYM
    jne gen_syntax
    mov edx, (IR PTR [esi]).opcode
    cmp edx, IR_ADD
    jne arith_sub
    LEA edx, cgAddEax
    jmp arith_emit
arith_sub:
    LEA edx, cgSubEax
arith_emit:
    mov opStr, edx
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgMovEax
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE EmitOperand, pOutBuf, pOutLen, opA
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgCrlf
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, opStr
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE EmitOperand, pOutBuf, pOutLen, opB
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgCrlf
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgMov
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE EmitOperand, pOutBuf, pOutLen, opA
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgStoreEax
    cmp eax, STATUS_OK
    jne gen_fail
    jmp rec_next

do_print:
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgMovEax
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE EmitOperand, pOutBuf, pOutLen, opA
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgCrlf
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgPrint
    cmp eax, STATUS_OK
    jne gen_fail
    jmp rec_next

do_read:
    cmp (IR PTR [esi]).a.kind, OPR_SYM
    jne gen_syntax
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgRead
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE EmitOperand, pOutBuf, pOutLen, opA
    cmp eax, STATUS_OK
    jne gen_fail
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgStoreEax
    cmp eax, STATUS_OK
    jne gen_fail
    jmp rec_next

rec_next:
    add esi, SIZEOF IR
    inc idx
    jmp rec_loop

rec_done:
    INVOKE AppendOutStr, pOutBuf, pOutLen, ADDR cgFooter
    cmp eax, STATUS_OK
    jne gen_fail
    mov eax, STATUS_OK
gen_fail:
    ret
gen_syntax:
    mov eax, STATUS_ERR_SYNTAX
    ret
GenerateCode ENDP

END
