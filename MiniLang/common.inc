; ============================================================================
; common.inc - Shared constants, status codes, and STDCALL prototypes
; ============================================================================

STATUS_OK          EQU 0        ; Procedure or compiler succeeded
STATUS_ERR_ARGS    EQU 1        ; Bad or missing command-line arguments
STATUS_ERR_IO      EQU 2        ; File open, read, or write failure
STATUS_ERR_SYNTAX  EQU 3        ; Invalid MiniLang syntax
STATUS_ERR_RANGE   EQU 4        ; Number or buffer capacity out of range
STATUS_ERR_DUPLICATE EQU 5      ; Symbol name already declared
STATUS_ERR_NOTFOUND EQU 6       ; Symbol name not found in table

MAX_PATH_LEN       EQU 260      ; Windows MAX_PATH buffer size (bytes)
SRC_BUF_SIZE       EQU 65536    ; Max Source Program size (64 KB)
OUT_BUF_SIZE       EQU 131072   ; Max Emitted Assembly size (128 KB)
MAX_TOKENS_PER_LINE EQU 16      ; Max Tokens on a single source line
MAX_SYMBOLS        EQU 256      ; Max declared variables (symbol table slots)
MAX_IR_RECORDS     EQU 2048     ; Max IR records
MAX_BLOCK_DEPTH    EQU 32       ; Max nested if/while blocks
MAX_NAME_LEN       EQU 32       ; Symbol name bytes including null terminator

; --- Token Kinds ---
TOK_NONE           EQU 0        ; Empty / uninitialized token slot
TOK_IDENT          EQU 1        ; Word (identifier or keyword)
TOK_INT            EQU 2        ; Signed 32-bit decimal integer literal
TOK_ASSIGN         EQU 3        ; '=' operator
TOK_CMP            EQU 4        ; Comparison operator (==, !=, <, <=, >, >=)

; --- Token Structure (24 bytes) ---
TOKEN STRUCT
    kind      DWORD ?           ; TOK_* constant
    srcOffset DWORD ?           ; Byte offset into srcBuf
    len       DWORD ?           ; Token length in bytes
    line      DWORD ?           ; 1-based line number
    col       DWORD ?           ; 1-based column number
    intVal    SDWORD ?          ; Parsed value when kind == TOK_INT
TOKEN ENDS

; --- Symbol Structure (36 bytes) ---
SYMBOL STRUCT
    symName   BYTE MAX_NAME_LEN DUP(?) ; Null-terminated variable name
    id        DWORD ?                  ; Stable numeric ID (0-based)
SYMBOL ENDS

; --- Operand Kinds ---
OPR_NONE           EQU 0        ; Operand slot unused
OPR_IMM            EQU 1        ; Immediate: value is a signed literal
OPR_SYM            EQU 2        ; Symbol: value is a symbol ID

; --- IR Opcodes ---
IR_NONE            EQU 0
IR_SET             EQU 1        ; dst(A) = src(B)
IR_ADD             EQU 2        ; dst(A) += src(B)
IR_SUB             EQU 3        ; dst(A) -= src(B)
IR_PRINT           EQU 4        ; print src(A)
IR_READ            EQU 5        ; read into dst(A)
IR_LABEL           EQU 6        ; define labelId as a jump target
IR_JMP             EQU 7        ; unconditional jump to labelId
IR_BR_FALSE        EQU 8        ; if !(A cmpKind B) jump to labelId

; --- IR Comparison Kinds (for IR_BR_FALSE cmpKind) ---
IR_CMP_NONE        EQU 0        ; No comparison field
IR_CMP_EQ          EQU 1        ; ==
IR_CMP_NE          EQU 2        ; !=
IR_CMP_LT          EQU 3        ; <
IR_CMP_LE          EQU 4        ; <=
IR_CMP_GT          EQU 5        ; >
IR_CMP_GE          EQU 6        ; >=

; --- Operand Structure (8 bytes) ---
OPERAND STRUCT
    kind      DWORD ?           ; OPR_* constant
    value     SDWORD ?          ; Literal value, or symbol ID
OPERAND ENDS

; --- IR Record Structure (32 bytes) ---
IR STRUCT
    opcode    DWORD ?           ; IR_* constant
    a         OPERAND <>        ; Operand A (destination, or sole source)
    b         OPERAND <>        ; Operand B (source)
    cmpKind   DWORD ?           ; IR_CMP_* (BR_FALSE only, else IR_CMP_NONE)
    labelId   DWORD ?           ; LABEL/JMP/BR_FALSE target label ID
    line      DWORD ?           ; 1-based source line for diagnostics
IR ENDS

; --- Statement Kinds ---
STMT_NONE          EQU 0        ; Blank or comment-only line
STMT_LET           EQU 1
STMT_SET           EQU 2
STMT_ADD           EQU 3
STMT_SUB           EQU 4
STMT_PRINT         EQU 5
STMT_IF            EQU 6
STMT_WHILE         EQU 7
STMT_END           EQU 8
STMT_READ          EQU 9

; --- Procedure Prototypes (STDCALL, EAX returns Status Code) ---
ParseCommandLine PROTO pInPath:PTR BYTE, pOutPath:PTR BYTE
ReadSourceFile   PROTO pPath:PTR BYTE, pBuf:PTR BYTE, bufSize:DWORD, pBytesRead:PTR DWORD
WriteOutputFile  PROTO pPath:PTR BYTE, pBuf:PTR BYTE, byteCount:DWORD
ParseInteger     PROTO pStr:PTR BYTE, len:DWORD, pOutVal:PTR SDWORD
TokenizeLine     PROTO pSrc:PTR BYTE, lineStartOff:DWORD, lineLen:DWORD, lineNum:DWORD, pTokens:PTR TOKEN, pTokenCount:PTR DWORD
PrintDiagnostic  PROTO pFile:PTR BYTE, line:DWORD, col:DWORD, pMsg:PTR BYTE
ParseStatement   PROTO pFile:PTR BYTE, pSrc:PTR BYTE, pTokens:PTR TOKEN, tokCount:DWORD, pStmtKind:PTR DWORD
AddSymbol        PROTO pName:PTR BYTE, nameLen:DWORD, pSymbols:PTR SYMBOL, pCount:PTR DWORD, pOutId:PTR DWORD
FindSymbol       PROTO pName:PTR BYTE, nameLen:DWORD, pSymbols:PTR SYMBOL, symCount:DWORD, pOutId:PTR DWORD
EmitIR           PROTO pRec:PTR IR, pRecords:PTR IR, pCount:PTR DWORD
AllocLabel       PROTO pNextLabel:PTR DWORD, pOutLabel:PTR DWORD
GenerateCode     PROTO pOutBuf:PTR BYTE, pOutLen:PTR DWORD, pRecords:PTR IR, irCount:DWORD, symCount:DWORD
CompileProgram   PROTO pFile:PTR BYTE, pSrc:PTR BYTE, pSymbols:PTR SYMBOL, pSymCount:PTR DWORD, pRecords:PTR IR, pIRCount:PTR DWORD, pTokens:PTR TOKEN
