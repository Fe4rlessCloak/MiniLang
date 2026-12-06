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

END
