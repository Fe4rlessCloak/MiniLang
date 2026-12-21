; ============================================================================
; parser.asm - Line-by-line statement grammar validation
; ============================================================================
INCLUDE Irvine32.inc
INCLUDE common.inc

.data
kwLet    BYTE "let", 0
kwSet    BYTE "set", 0
kwAdd    BYTE "add", 0
kwSub    BYTE "sub", 0
kwPrint  BYTE "print", 0
kwIf     BYTE "if", 0
kwWhile  BYTE "while", 0
kwEnd    BYTE "end", 0
kwRead   BYTE "read", 0

; Parallel keyword table: pointer, length, STMT_* kind
kwPtrs   DWORD OFFSET kwLet, OFFSET kwSet, OFFSET kwAdd, OFFSET kwSub
         DWORD OFFSET kwPrint, OFFSET kwIf, OFFSET kwWhile, OFFSET kwEnd, OFFSET kwRead
kwLens   DWORD 3, 3, 3, 3, 5, 2, 5, 3, 4
kwKinds  DWORD STMT_LET, STMT_SET, STMT_ADD, STMT_SUB
         DWORD STMT_PRINT, STMT_IF, STMT_WHILE, STMT_END, STMT_READ
KW_COUNT EQU 9

errExpectedStmt  BYTE "expected statement keyword", 0
errUnknownKw     BYTE "unknown statement keyword", 0
errExpectedId    BYTE "expected variable identifier", 0
errExpectedEq    BYTE "expected '=' after variable name", 0
errExpectedInt   BYTE "expected integer literal", 0
errExpectedOp    BYTE "expected variable or integer operand", 0
errExpectedCmp   BYTE "expected comparison operator", 0
errArgCount      BYTE "wrong number of tokens in statement", 0
errUndeclared    BYTE "undeclared variable", 0
errAlreadyDecl   BYTE "variable already declared", 0
errTooManySym    BYTE "too many variables", 0
errTooManyIR     BYTE "too many statements", 0
errBadToken      BYTE "invalid token", 0
errIntRange      BYTE "integer out of range", 0
errUnmatchedEnd  BYTE "unmatched end", 0
errUnclosedBlock BYTE "unclosed block: missing end", 0
errTooDeep       BYTE "blocks nested too deeply", 0

; Control-flow state for one compile (parser glue owns these; CompileProgram
; resets cfDepth/cfNextLabel at the start of every compile):
;   cfKinds[i] entry kind (STMT_IF / STMT_WHILE), cfStart[i] = loop-start
;   label (while only), cfEnd[i] = exit label both kinds jump/fall to.
cfKinds      DWORD MAX_BLOCK_DEPTH DUP(?)
cfStart      DWORD MAX_BLOCK_DEPTH DUP(?)
cfEnd        DWORD MAX_BLOCK_DEPTH DUP(?)
cfDepth      DWORD 0
cfNextLabel  DWORD 0

.code

; ----------------------------------------------------------------------------
; Internal helper: MatchKeyword
; Checks if token pTok (assumed TOK_IDENT) matches a MiniLang keyword.
; Returns EAX = STMT_* (1..9) on match, or 0 if it is a user identifier.
; ----------------------------------------------------------------------------
MatchKeyword PROC USES ebx ecx edx esi edi,
    pSrc:PTR BYTE, pTok:PTR TOKEN

    mov edx, pTok
    mov eax, (TOKEN PTR [edx]).len
    mov esi, pSrc
    add esi, (TOKEN PTR [edx]).srcOffset

    xor ebx, ebx                    ; keyword index 0..KW_COUNT-1
kw_next:
    cmp ebx, KW_COUNT
    jae kw_not_found
    cmp eax, kwLens[ebx * 4]
    jne kw_advance

    mov edi, kwPtrs[ebx * 4]
    mov ecx, eax                    ; byte count to compare
    push esi
    repe cmpsb
    pop esi
    je kw_matched

kw_advance:
    inc ebx
    jmp kw_next

kw_matched:
    mov eax, kwKinds[ebx * 4]
    ret

kw_not_found:
    xor eax, eax
    ret
MatchKeyword ENDP

; ----------------------------------------------------------------------------
; Internal helper: IsUserIdent
; Returns EAX = 1 if pTok is TOK_IDENT and NOT a keyword, else 0.
; ----------------------------------------------------------------------------
IsUserIdent PROC USES edx,
    pSrc:PTR BYTE, pTok:PTR TOKEN

    mov edx, pTok
    cmp (TOKEN PTR [edx]).kind, TOK_IDENT
    jne not_ident
    INVOKE MatchKeyword, pSrc, pTok
    test eax, eax
    jnz not_ident
    mov eax, 1
    ret
not_ident:
    xor eax, eax
    ret
IsUserIdent ENDP

; ----------------------------------------------------------------------------
; Internal helper: IsOperand
; Returns EAX = 1 if pTok is TOK_INT or a non-keyword TOK_IDENT, else 0.
; ----------------------------------------------------------------------------
IsOperand PROC USES edx,
    pSrc:PTR BYTE, pTok:PTR TOKEN

    mov edx, pTok
    cmp (TOKEN PTR [edx]).kind, TOK_INT
    je is_op
    INVOKE IsUserIdent, pSrc, pTok
    ret
is_op:
    mov eax, 1
    ret
IsOperand ENDP

; ----------------------------------------------------------------------------
; ParseStatement
;   Validates one tokenized line against the MiniLang statement grammar.
;
; Inputs:
;   pFile     - PTR BYTE source filename (for Diagnostic messages)
;   pSrc      - PTR BYTE base of source buffer
;   pTokens   - PTR TOKEN array from TokenizeLine
;   tokCount  - DWORD number of tokens in pTokens
;   pStmtKind - PTR DWORD receiving STMT_* (0..9) on success
;
; Outputs:
;   EAX = STATUS_OK (0) on success, [pStmtKind] updated
;   EAX = STATUS_ERR_SYNTAX (3) on grammar error (Diagnostic printed to stderr)
;
; Preserves: EBX, ECX, EDX, ESI, EDI (STDCALL)
; ----------------------------------------------------------------------------
ParseStatement PROC USES ebx ecx edx esi edi,
    pFile:PTR BYTE, pSrc:PTR BYTE, pTokens:PTR TOKEN, tokCount:DWORD, pStmtKind:PTR DWORD

    mov ecx, tokCount
    test ecx, ecx
    jnz has_tokens
    mov edx, pStmtKind
    mov DWORD PTR [edx], STMT_NONE
    mov eax, STATUS_OK
    ret

has_tokens:
    mov esi, pTokens                ; ESI = &tokens[0]
    cmp (TOKEN PTR [esi]).kind, TOK_IDENT
    je check_kw
    lea edx, errExpectedStmt
    jmp diag_tok0

check_kw:
    INVOKE MatchKeyword, pSrc, esi
    test eax, eax
    jnz kw_ok
    lea edx, errUnknownKw
    jmp diag_tok0

kw_ok:
    mov ebx, eax                    ; EBX = STMT_* kind

    cmp ebx, STMT_LET
    je parse_let
    cmp ebx, STMT_SET
    je parse_assign_op
    cmp ebx, STMT_ADD
    je parse_assign_op
    cmp ebx, STMT_SUB
    je parse_assign_op
    cmp ebx, STMT_PRINT
    je parse_print
    cmp ebx, STMT_IF
    je parse_cond
    cmp ebx, STMT_WHILE
    je parse_cond
    cmp ebx, STMT_END
    je parse_end
    jmp parse_read

parse_let:
    cmp ecx, 4
    jne err_count
    lea edi, [esi + SIZEOF TOKEN]
    INVOKE IsUserIdent, pSrc, edi
    test eax, eax
    jz err_id_edi
    add edi, SIZEOF TOKEN
    cmp (TOKEN PTR [edi]).kind, TOK_ASSIGN
    jne err_eq_edi
    add edi, SIZEOF TOKEN
    cmp (TOKEN PTR [edi]).kind, TOK_INT
    jne err_int_edi
    jmp stmt_ok

parse_assign_op:
    cmp ecx, 3
    jne err_count
    lea edi, [esi + SIZEOF TOKEN]
    INVOKE IsUserIdent, pSrc, edi
    test eax, eax
    jz err_id_edi
    add edi, SIZEOF TOKEN
    INVOKE IsOperand, pSrc, edi
    test eax, eax
    jz err_op_edi
    jmp stmt_ok

parse_print:
    cmp ecx, 2
    jne err_count
    lea edi, [esi + SIZEOF TOKEN]
    INVOKE IsOperand, pSrc, edi
    test eax, eax
    jz err_op_edi
    jmp stmt_ok

parse_cond:
    cmp ecx, 4
    jne err_count
    lea edi, [esi + SIZEOF TOKEN]
    INVOKE IsOperand, pSrc, edi
    test eax, eax
    jz err_op_edi
    add edi, SIZEOF TOKEN
    cmp (TOKEN PTR [edi]).kind, TOK_CMP
    jne err_cmp_edi
    add edi, SIZEOF TOKEN
    INVOKE IsOperand, pSrc, edi
    test eax, eax
    jz err_op_edi
    jmp stmt_ok

parse_end:
    cmp ecx, 1
    jne err_count
    jmp stmt_ok

parse_read:
    cmp ecx, 2
    jne err_count
    lea edi, [esi + SIZEOF TOKEN]
    INVOKE IsUserIdent, pSrc, edi
    test eax, eax
    jz err_id_edi

stmt_ok:
    mov edx, pStmtKind
    mov [edx], ebx
    mov eax, STATUS_OK
    ret

err_count:
    lea edx, errArgCount
    jmp diag_tok0
err_id_edi:
    lea edx, errExpectedId
    jmp diag_edi
err_eq_edi:
    lea edx, errExpectedEq
    jmp diag_edi
err_int_edi:
    lea edx, errExpectedInt
    jmp diag_edi
err_op_edi:
    lea edx, errExpectedOp
    jmp diag_edi
err_cmp_edi:
    lea edx, errExpectedCmp
    jmp diag_edi

diag_tok0:
    mov edi, esi
diag_edi:
    INVOKE PrintDiagnostic, pFile, (TOKEN PTR [edi]).line, (TOKEN PTR [edi]).col, edx
    mov eax, STATUS_ERR_SYNTAX
    ret
ParseStatement ENDP

; ----------------------------------------------------------------------------
; DiagAtToken (internal helper): PrintDiagnostic at token's line/col.
; ----------------------------------------------------------------------------
DiagAtToken PROC USES edi, pFile:PTR BYTE, pTok:PTR TOKEN, pMsg:PTR BYTE
    mov edi, pTok
    INVOKE PrintDiagnostic, pFile, (TOKEN PTR [edi]).line, (TOKEN PTR [edi]).col, pMsg
    ret
DiagAtToken ENDP

; ----------------------------------------------------------------------------
; TokenSlice (internal helper): name slice of pTok = (pSrc+srcOffset, len).
; ----------------------------------------------------------------------------
TokenSlice PROC USES eax edx,
    pSrc:PTR BYTE, pTok:PTR TOKEN, pNamePtr:PTR DWORD, pNameLen:PTR DWORD

    mov edx, pTok
    mov eax, (TOKEN PTR [edx]).srcOffset
    add eax, pSrc
    mov edx, pNamePtr
    mov [edx], eax
    mov edx, pTok
    mov eax, (TOKEN PTR [edx]).len
    mov edx, pNameLen
    mov [edx], eax
    ret
TokenSlice ENDP

; ----------------------------------------------------------------------------
; ResolveOperand (internal helper)
;   TOK_INT -> OPR_IMM with intVal; TOK_IDENT -> OPR_SYM via FindSymbol.
;   Returns STATUS_OK, STATUS_ERR_NOTFOUND (undeclared; caller diagnoses),
;   or STATUS_ERR_SYNTAX for other token kinds.
; ----------------------------------------------------------------------------
ResolveOperand PROC USES edx edi,
    pSrc:PTR BYTE, pTok:PTR TOKEN, pSymbols:PTR SYMBOL,
    symCount:DWORD, pOut:PTR OPERAND
    LOCAL namePtr:PTR BYTE
    LOCAL sliceLen:DWORD
    LOCAL foundId:DWORD

    mov edx, pTok
    cmp (TOKEN PTR [edx]).kind, TOK_INT
    je res_imm
    cmp (TOKEN PTR [edx]).kind, TOK_IDENT
    jne res_syntax
    INVOKE TokenSlice, pSrc, pTok, ADDR namePtr, ADDR sliceLen
    INVOKE FindSymbol, namePtr, sliceLen, pSymbols, symCount, ADDR foundId
    cmp eax, STATUS_OK
    jne res_ret                     ; NOTFOUND propagates to caller
    mov edi, pOut
    mov (OPERAND PTR [edi]).kind, OPR_SYM
    mov eax, foundId
    mov (OPERAND PTR [edi]).value, eax
    mov eax, STATUS_OK
    ret
res_imm:
    mov edi, pOut
    mov (OPERAND PTR [edi]).kind, OPR_IMM
    mov eax, (TOKEN PTR [edx]).intVal
    mov (OPERAND PTR [edi]).value, eax
    mov eax, STATUS_OK
    ret
res_syntax:
    mov eax, STATUS_ERR_SYNTAX
res_ret:
    ret
ResolveOperand ENDP

; ----------------------------------------------------------------------------
; TranslateStatement (internal)
;   Converts one validated statement (tokens + STMT_* kind) into one IR
;   record via the symbol table and EmitIR. Symbol errors print a
;   Diagnostic at the offending token and return STATUS_ERR_SYNTAX
;   (range errors return STATUS_ERR_RANGE). STMT_NONE emits nothing.
;   IF -> BR_FALSE + push(IF, -, endLabel). WHILE -> LABEL start,
;   BR_FALSE, push(WHILE, startLabel, endLabel). END -> pop, then
;   WHILE: JMP start + LABEL end; IF: LABEL end. Stack errors
;   (unmatched END, nesting > MAX_BLOCK_DEPTH) diagnose here.
; ----------------------------------------------------------------------------
TranslateStatement PROC USES ebx ecx edx esi edi,
    pFile:PTR BYTE, pSrc:PTR BYTE, pTokens:PTR TOKEN,
    stmtKind:DWORD, pSymbols:PTR SYMBOL, pSymCount:PTR DWORD,
    pRecords:PTR IR, pIRCount:PTR DWORD
    LOCAL rec:IR
    LOCAL tok1:PTR TOKEN
    LOCAL tok2:PTR TOKEN
    LOCAL tok3:PTR TOKEN
    LOCAL namePtr:PTR BYTE
    LOCAL sliceLen:DWORD
    LOCAL foundId:DWORD
    LOCAL opDst:OPERAND
    LOCAL opSrc:OPERAND
    LOCAL curSymCount:DWORD
    LOCAL errCode:DWORD
    LOCAL cmpKindVal:DWORD
    LOCAL lblStart:DWORD
    LOCAL lblEnd:DWORD
    LOCAL blkKind:DWORD
    LOCAL blkIdx:DWORD

    cmp stmtKind, STMT_NONE
    je tr_ok

    mov esi, pTokens
    lea eax, [esi + SIZEOF TOKEN]
    mov tok1, eax
    lea eax, [esi + SIZEOF TOKEN * 2]
    mov tok2, eax
    lea eax, [esi + SIZEOF TOKEN * 3]
    mov tok3, eax

    lea edi, rec
    mov ecx, SIZEOF IR
    xor eax, eax
    rep stosb                       ; Zero the whole record first
    lea edi, rec
    mov edx, pTokens
    mov eax, (TOKEN PTR [edx]).line
    mov (IR PTR [edi]).line, eax

    cmp stmtKind, STMT_LET
    je tr_let
    cmp stmtKind, STMT_SET
    je tr_assign
    cmp stmtKind, STMT_ADD
    je tr_assign
    cmp stmtKind, STMT_SUB
    je tr_assign
    cmp stmtKind, STMT_PRINT
    je tr_print
    cmp stmtKind, STMT_READ
    je tr_read
    cmp stmtKind, STMT_IF
    je tr_cond
    cmp stmtKind, STMT_WHILE
    je tr_cond
    jmp tr_endblk                   ; STMT_END is the only kind left

tr_let:
    INVOKE TokenSlice, pSrc, tok1, ADDR namePtr, ADDR sliceLen
    INVOKE AddSymbol, namePtr, sliceLen, pSymbols, pSymCount, ADDR foundId
    cmp eax, STATUS_OK
    je tr_let_ok
    mov errCode, eax
    cmp eax, STATUS_ERR_DUPLICATE
    jne tr_let_range
    INVOKE DiagAtToken, pFile, tok1, ADDR errAlreadyDecl
    mov eax, STATUS_ERR_SYNTAX
    ret
tr_let_range:
    INVOKE DiagAtToken, pFile, tok1, ADDR errTooManySym
    mov eax, errCode
    ret
tr_let_ok:
    lea edi, rec
    mov (IR PTR [edi]).opcode, IR_SET
    mov (IR PTR [edi]).a.kind, OPR_SYM
    mov eax, foundId
    mov (IR PTR [edi]).a.value, eax
    mov (IR PTR [edi]).b.kind, OPR_IMM
    mov edx, tok3
    mov eax, (TOKEN PTR [edx]).intVal
    mov (IR PTR [edi]).b.value, eax
    jmp tr_emit

tr_assign:
    mov edx, pSymCount
    mov eax, [edx]
    mov curSymCount, eax
    INVOKE ResolveOperand, pSrc, tok1, pSymbols, curSymCount, ADDR opDst
    cmp eax, STATUS_OK
    je tr_assign_dst
    INVOKE DiagAtToken, pFile, tok1, ADDR errUndeclared
    mov eax, STATUS_ERR_SYNTAX
    ret
tr_assign_dst:
    mov edx, pSymCount
    mov eax, [edx]
    mov curSymCount, eax
    INVOKE ResolveOperand, pSrc, tok2, pSymbols, curSymCount, ADDR opSrc
    cmp eax, STATUS_OK
    je tr_assign_src
    INVOKE DiagAtToken, pFile, tok2, ADDR errUndeclared
    mov eax, STATUS_ERR_SYNTAX
    ret
tr_assign_src:
    lea edi, rec
    mov eax, IR_SET
    cmp stmtKind, STMT_ADD
    jne tr_opcode_check
    mov eax, IR_ADD
    jmp tr_opcode_set
tr_opcode_check:
    cmp stmtKind, STMT_SUB
    jne tr_opcode_set
    mov eax, IR_SUB
tr_opcode_set:
    mov (IR PTR [edi]).opcode, eax
    lea esi, opDst
    lea edi, rec
    add edi, 4
    mov ecx, SIZEOF OPERAND
    rep movsb
    lea esi, opSrc
    lea edi, rec
    add edi, 12
    mov ecx, SIZEOF OPERAND
    rep movsb
    jmp tr_emit

tr_print:
    mov edx, pSymCount
    mov eax, [edx]
    mov curSymCount, eax
    INVOKE ResolveOperand, pSrc, tok1, pSymbols, curSymCount, ADDR opDst
    cmp eax, STATUS_OK
    je tr_print_ok
    INVOKE DiagAtToken, pFile, tok1, ADDR errUndeclared
    mov eax, STATUS_ERR_SYNTAX
    ret
tr_print_ok:
    lea edi, rec
    mov (IR PTR [edi]).opcode, IR_PRINT
    lea esi, opDst
    lea edi, rec
    add edi, 4
    mov ecx, SIZEOF OPERAND
    rep movsb
    jmp tr_emit

tr_read:
    mov edx, pSymCount
    mov eax, [edx]
    mov curSymCount, eax
    INVOKE ResolveOperand, pSrc, tok1, pSymbols, curSymCount, ADDR opDst
    cmp eax, STATUS_OK
    je tr_read_ok
    INVOKE DiagAtToken, pFile, tok1, ADDR errUndeclared
    mov eax, STATUS_ERR_SYNTAX
    ret
tr_read_ok:
    lea edi, rec
    mov (IR PTR [edi]).opcode, IR_READ
    lea esi, opDst
    lea edi, rec
    add edi, 4
    mov ecx, SIZEOF OPERAND
    rep movsb
    jmp tr_emit

; --- IF / WHILE: tokens are [kw][a][cmp][b] -------------------------------
; Resolve A (tok1) and B (tok3) like any operand, derive the IR_CMP_* kind
; from the cmp token's text (the lexer stores no comparison value), then:
; WHILE first emits LABEL start; both emit BR_FALSE -> endLabel last.
; The stack push happens before emission: an EmitIR failure aborts the
; whole compile (CompileProgram stops), so no stale stack state survives.
tr_cond:
    mov edx, pSymCount
    mov eax, [edx]
    mov curSymCount, eax
    INVOKE ResolveOperand, pSrc, tok1, pSymbols, curSymCount, ADDR opDst
    cmp eax, STATUS_OK
    je tr_cond_a
    INVOKE DiagAtToken, pFile, tok1, ADDR errUndeclared
    mov eax, STATUS_ERR_SYNTAX
    ret
tr_cond_a:
    mov edx, pSymCount
    mov eax, [edx]
    mov curSymCount, eax
    INVOKE ResolveOperand, pSrc, tok3, pSymbols, curSymCount, ADDR opSrc
    cmp eax, STATUS_OK
    je tr_cond_b
    INVOKE DiagAtToken, pFile, tok3, ADDR errUndeclared
    mov eax, STATUS_ERR_SYNTAX
    ret
tr_cond_b:
    ; cmpKind from tok2 text: len 1 -> "<" LT / ">" GT;
    ; len 2 -> "==" EQ / "!=" NE / "<=" LE / ">=" GE (first byte decides)
    mov edx, tok2
    mov esi, pSrc
    add esi, (TOKEN PTR [edx]).srcOffset     ; ESI = &cmp operator text
    cmp (TOKEN PTR [edx]).len, 1
    je cmp_kind_one
    mov al, BYTE PTR [esi]
    cmp al, '='
    je cmp_kind_eq
    cmp al, '!'
    je cmp_kind_ne
    cmp al, '<'
    je cmp_kind_le
    mov cmpKindVal, IR_CMP_GE
    jmp cmp_kind_done
cmp_kind_eq:
    mov cmpKindVal, IR_CMP_EQ
    jmp cmp_kind_done
cmp_kind_ne:
    mov cmpKindVal, IR_CMP_NE
    jmp cmp_kind_done
cmp_kind_le:
    mov cmpKindVal, IR_CMP_LE
    jmp cmp_kind_done
cmp_kind_one:
    cmp BYTE PTR [esi], '<'
    je cmp_kind_lt
    mov cmpKindVal, IR_CMP_GT
    jmp cmp_kind_done
cmp_kind_lt:
    mov cmpKindVal, IR_CMP_LT
cmp_kind_done:
    cmp cfDepth, MAX_BLOCK_DEPTH
    jb cf_stack_ok
    INVOKE DiagAtToken, pFile, pTokens, ADDR errTooDeep
    mov eax, STATUS_ERR_RANGE
    ret
cf_stack_ok:
    cmp stmtKind, STMT_WHILE
    jne cf_if_setup
    INVOKE AllocLabel, ADDR cfNextLabel, ADDR lblStart
    INVOKE AllocLabel, ADDR cfNextLabel, ADDR lblEnd
    mov eax, cfDepth                          ; Push (WHILE, start, end)
    mov edx, lblStart
    mov cfStart[eax * 4], edx
    mov edx, lblEnd
    mov cfEnd[eax * 4], edx
    mov edx, STMT_WHILE
    mov cfKinds[eax * 4], edx
    inc cfDepth
    ; Emit LABEL lblStart (the loop top) before the branch test
    lea edi, rec
    mov ecx, SIZEOF IR
    xor eax, eax
    rep stosb                                 ; Zero record again
    lea edi, rec
    mov edx, pTokens
    mov eax, (TOKEN PTR [edx]).line
    mov (IR PTR [edi]).line, eax
    mov (IR PTR [edi]).opcode, IR_LABEL
    mov eax, lblStart
    mov (IR PTR [edi]).labelId, eax
    INVOKE EmitIR, ADDR rec, pRecords, pIRCount
    cmp eax, STATUS_OK
    jne tr_emit_fail
    jmp cf_branch
cf_if_setup:
    INVOKE AllocLabel, ADDR cfNextLabel, ADDR lblEnd
    mov lblStart, 0                           ; IF has no start label
    mov eax, cfDepth                          ; Push (IF, 0, end)
    mov edx, lblEnd
    mov cfEnd[eax * 4], edx
    mov DWORD PTR cfStart[eax * 4], 0
    mov edx, STMT_IF
    mov cfKinds[eax * 4], edx
    inc cfDepth
cf_branch:
    ; Emit BR_FALSE a, cmpKind, b -> lblEnd (shared by IF and WHILE)
    lea edi, rec
    mov ecx, SIZEOF IR
    xor eax, eax
    rep stosb                                 ; Zero record again
    lea edi, rec
    mov edx, pTokens
    mov eax, (TOKEN PTR [edx]).line
    mov (IR PTR [edi]).line, eax
    mov (IR PTR [edi]).opcode, IR_BR_FALSE
    mov eax, cmpKindVal
    mov (IR PTR [edi]).cmpKind, eax
    mov eax, lblEnd
    mov (IR PTR [edi]).labelId, eax
    lea esi, opDst
    lea edi, rec
    add edi, 4
    mov ecx, SIZEOF OPERAND
    rep movsb                                 ; Copy operand A
    lea esi, opSrc
    lea edi, rec
    add edi, 12
    mov ecx, SIZEOF OPERAND
    rep movsb                                 ; Copy operand B
    jmp tr_emit

; --- END: close the innermost open block -----------------------------------
; WHILE: JMP start (loop back) then LABEL end (fall-through target).
; IF:    LABEL end only. Empty stack = "unmatched end" at this token.
tr_endblk:
    cmp cfDepth, 0
    jne endblk_ok
    INVOKE DiagAtToken, pFile, pTokens, ADDR errUnmatchedEnd
    mov eax, STATUS_ERR_SYNTAX
    ret
endblk_ok:
    mov eax, cfDepth
    dec eax                                   ; Pop: depth-1 = entry index
    mov cfDepth, eax
    mov blkIdx, eax
    mov edx, cfKinds[eax * 4]
    mov blkKind, edx
    mov edx, cfStart[eax * 4]
    mov lblStart, edx
    mov edx, cfEnd[eax * 4]
    mov lblEnd, edx
    cmp blkKind, STMT_WHILE
    jne endblk_if
    ; Emit JMP lblStart (jump back to the loop top)
    lea edi, rec
    mov ecx, SIZEOF IR
    xor eax, eax
    rep stosb                                 ; Zero record again
    lea edi, rec
    mov edx, pTokens
    mov eax, (TOKEN PTR [edx]).line
    mov (IR PTR [edi]).line, eax
    mov (IR PTR [edi]).opcode, IR_JMP
    mov eax, lblStart
    mov (IR PTR [edi]).labelId, eax
    INVOKE EmitIR, ADDR rec, pRecords, pIRCount
    cmp eax, STATUS_OK
    jne tr_emit_fail
endblk_if:
    ; Emit LABEL lblEnd (where the block's BR_FALSE lands)
    lea edi, rec
    mov ecx, SIZEOF IR
    xor eax, eax
    rep stosb                                 ; Zero record again
    lea edi, rec
    mov edx, pTokens
    mov eax, (TOKEN PTR [edx]).line
    mov (IR PTR [edi]).line, eax
    mov (IR PTR [edi]).opcode, IR_LABEL
    mov eax, lblEnd
    mov (IR PTR [edi]).labelId, eax
    jmp tr_emit

tr_emit:
    INVOKE EmitIR, ADDR rec, pRecords, pIRCount
    cmp eax, STATUS_OK
    je tr_ok
    jmp tr_emit_fail
tr_emit_fail:
    mov errCode, eax
    mov edx, pTokens
    INVOKE DiagAtToken, pFile, edx, ADDR errTooManyIR
    mov eax, errCode
    ret
tr_ok:
    mov eax, STATUS_OK
    ret
TranslateStatement ENDP

; ----------------------------------------------------------------------------
; CompileProgram
;   Driver: splits pSrc (null-terminated) into lines, and per line runs
;   TokenizeLine -> ParseStatement -> TranslateStatement. First failure
;   stops the compile; a Diagnostic has been printed for that failure
;   (lexer errors are reported here at line start, column 1).
;   Returns STATUS_OK only if every line translated successfully.
; ----------------------------------------------------------------------------
CompileProgram PROC USES ebx ecx edx esi edi,
    pFile:PTR BYTE, pSrc:PTR BYTE, pSymbols:PTR SYMBOL,
    pSymCount:PTR DWORD, pRecords:PTR IR, pIRCount:PTR DWORD,
    pTokens:PTR TOKEN
    LOCAL lineStart:DWORD
    LOCAL lineNum:DWORD
    LOCAL lineLen:DWORD
    LOCAL scanLen:DWORD
    LOCAL tokCount:DWORD
    LOCAL stmtKind:DWORD
    LOCAL errCode:DWORD
    LOCAL pMsg:PTR BYTE

    mov lineStart, 0
    mov lineNum, 1
    mov cfDepth, 0                            ; Fresh block stack + labels
    mov cfNextLabel, 0                        ; for this compile
line_loop:
    mov esi, pSrc
    add esi, lineStart
    cmp BYTE PTR [esi], 0
    je compile_done
    xor ecx, ecx                    ; ECX = scan index within line
scan_loop:
    cmp BYTE PTR [esi + ecx], 0
    je scan_done
    cmp BYTE PTR [esi + ecx], 10
    je scan_done
    inc ecx
    jmp scan_loop
scan_done:
    mov scanLen, ecx
    mov lineLen, ecx
    test ecx, ecx
    jz have_line
    cmp BYTE PTR [esi + ecx - 1], 13
    jne have_line
    dec lineLen                     ; Exclude CR of CRLF endings
have_line:
    INVOKE TokenizeLine, pSrc, lineStart, lineLen, lineNum, pTokens, ADDR tokCount
    cmp eax, STATUS_OK
    je tokens_ok
    mov errCode, eax
    lea eax, errBadToken
    cmp errCode, STATUS_ERR_RANGE
    jne diag_lex
    lea eax, errIntRange
diag_lex:
    mov pMsg, eax
    INVOKE PrintDiagnostic, pFile, lineNum, 1, pMsg
    mov eax, errCode
    ret
tokens_ok:
    INVOKE ParseStatement, pFile, pSrc, pTokens, tokCount, ADDR stmtKind
    cmp eax, STATUS_OK
    jne compile_fail_ret
    INVOKE TranslateStatement, pFile, pSrc, pTokens, stmtKind, pSymbols, pSymCount, pRecords, pIRCount
    cmp eax, STATUS_OK
    jne compile_fail_ret
    ; Advance past LF, or finish at null terminator
    mov edi, pSrc
    add edi, lineStart
    add edi, scanLen
    cmp BYTE PTR [edi], 0
    je compile_done
    mov eax, lineStart
    add eax, scanLen
    inc eax
    mov lineStart, eax
    inc lineNum
    jmp line_loop
compile_fail_ret:
    ret                             ; EAX already holds the failure code
compile_done:
    cmp cfDepth, 0                            ; Every block must be closed
    je compile_ok
    INVOKE PrintDiagnostic, pFile, lineNum, 1, ADDR errUnclosedBlock
    mov eax, STATUS_ERR_SYNTAX
    ret
compile_ok:
    mov eax, STATUS_OK
    ret
CompileProgram ENDP

END
