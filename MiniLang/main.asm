INCLUDE Irvine32.inc

.data
msg BYTE "MASM + Irvine32 setup works!", 0

.code
main PROC
    mov edx, OFFSET msg
    call WriteString
    call Crlf
    exit
main ENDP

END main