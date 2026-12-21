; ============================================================================
; symbols.asm - Variable name table: insert/search names, assign stable IDs
; ============================================================================
INCLUDE Irvine32.inc
INCLUDE common.inc

.code

; ----------------------------------------------------------------------------
; FindSymbol
;   Linear search for name slice (pName, nameLen) in pSymbols[0..symCount).
;   Match = same length and same bytes, with the stored null terminator
;   right after them. On match writes the symbol ID to [pOutId].
;   Returns EAX = STATUS_OK, or STATUS_ERR_NOTFOUND (also for empty or
;   over-long slices, which can never match a stored name).
;   STDCALL, preserves EBX, ECX, EDX, ESI, EDI. Prints nothing.
; ----------------------------------------------------------------------------
FindSymbol PROC USES ebx ecx edx esi edi,
    pName:PTR BYTE, nameLen:DWORD, pSymbols:PTR SYMBOL,
    symCount:DWORD, pOutId:PTR DWORD

    mov esi, pName
    mov ecx, nameLen
    test ecx, ecx
    jz fs_notfound                  ; Empty name can never match
    cmp ecx, MAX_NAME_LEN
    jae fs_notfound                 ; Too long to be stored

    xor ebx, ebx                    ; EBX = slot index
    mov edi, pSymbols               ; EDI = current SYMBOL slot pointer
fs_loop:
    cmp ebx, symCount
    jae fs_notfound
    xor edx, edx                    ; EDX = byte index within name
fs_cmp:
    cmp edx, ecx
    jae fs_term
    mov al, [esi + edx]
    cmp al, [edi + edx]
    jne fs_next
    inc edx
    jmp fs_cmp
fs_term:
    cmp BYTE PTR [edi + edx], 0     ; Stored name must end exactly here
    jne fs_next
    mov eax, (SYMBOL PTR [edi]).id
    mov edx, pOutId
    mov [edx], eax
    mov eax, STATUS_OK
    ret
fs_next:
    add edi, SIZEOF SYMBOL
    inc ebx
    jmp fs_loop
fs_notfound:
    mov eax, STATUS_ERR_NOTFOUND
    ret
FindSymbol ENDP

; ----------------------------------------------------------------------------
; AddSymbol
;   Appends name slice (pName, nameLen) as a new SYMBOL: copies the bytes,
;   adds a null terminator, sets id = old count, then increments [pCount]
;   and writes the new ID to [pOutId].
;   Returns EAX = STATUS_OK, STATUS_ERR_SYNTAX (empty name),
;   STATUS_ERR_RANGE (nameLen >= MAX_NAME_LEN or table full), or
;   STATUS_ERR_DUPLICATE (name already present). On failure the table and
;   count are unchanged. STDCALL, preserves ECX, EDX, ESI, EDI.
; ----------------------------------------------------------------------------
AddSymbol PROC USES ecx edx esi edi,
    pName:PTR BYTE, nameLen:DWORD, pSymbols:PTR SYMBOL,
    pCount:PTR DWORD, pOutId:PTR DWORD
    LOCAL foundId:DWORD
    LOCAL curCount:DWORD
    LOCAL newId:DWORD

    mov eax, nameLen
    test eax, eax
    jz err_syntax                   ; Empty name
    cmp eax, MAX_NAME_LEN
    jae err_range                   ; Name plus null would not fit

    mov edx, pCount
    mov eax, [edx]                  ; Current count (value, not address)
    mov curCount, eax
    INVOKE FindSymbol, pName, nameLen, pSymbols, curCount, ADDR foundId
    cmp eax, STATUS_OK
    je err_dup                      ; Already declared

    mov edx, pCount
    mov eax, [edx]                  ; EAX = current count = new ID
    cmp eax, MAX_SYMBOLS
    jae err_range                   ; Table full
    mov newId, eax

    mov edi, eax
    imul edi, SIZEOF SYMBOL
    add edi, pSymbols               ; EDI = &pSymbols[newId].name[0]
    mov (SYMBOL PTR [edi]).id, eax

    mov esi, pName
    mov ecx, nameLen
    rep movsb                       ; Copy name bytes into the slot
    mov BYTE PTR [edi], 0           ; Null-terminate inside the slot

    mov edx, pCount
    inc DWORD PTR [edx]             ; Count grows only on success

    mov edx, pOutId
    mov eax, newId
    mov [edx], eax
    mov eax, STATUS_OK
    ret
err_syntax:
    mov eax, STATUS_ERR_SYNTAX
    ret
err_range:
    mov eax, STATUS_ERR_RANGE
    ret
err_dup:
    mov eax, STATUS_ERR_DUPLICATE
    ret
AddSymbol ENDP

END
