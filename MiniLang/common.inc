; ============================================================================
; common.inc - Shared constants, status codes, and STDCALL prototypes
; ============================================================================

STATUS_OK          EQU 0        ; Procedure or compiler succeeded
STATUS_ERR_ARGS    EQU 1        ; Bad or missing command-line arguments
STATUS_ERR_IO      EQU 2        ; File open, read, or write failure
STATUS_ERR_SYNTAX  EQU 3        ; Invalid MiniLang syntax
STATUS_ERR_RANGE   EQU 4        ; Number or buffer capacity out of range

MAX_PATH_LEN       EQU 260      ; Windows MAX_PATH buffer size (bytes)
SRC_BUF_SIZE       EQU 65536    ; Max Source Program size (64 KB)
OUT_BUF_SIZE       EQU 131072   ; Max Emitted Assembly size (128 KB)

; --- Procedure Prototypes (STDCALL, EAX returns Status Code) ---
ParseCommandLine PROTO pInPath:PTR BYTE, pOutPath:PTR BYTE
ReadSourceFile   PROTO pPath:PTR BYTE, pBuf:PTR BYTE, bufSize:DWORD, pBytesRead:PTR DWORD
WriteOutputFile  PROTO pPath:PTR BYTE, pBuf:PTR BYTE, byteCount:DWORD
