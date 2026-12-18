section .bss
    ; --- Reserve 60 bytes for saving the previous termios state and the modified one
    termios_orig            resb 60
    termios_raw             resb 60

    ; --- One byte buffer for inputs
    input_buf               resb 1

    ; --- 4 * 2 = 8 bytes for the TIOCGWINSZ struct
    ; https://man7.org/linux/man-pages/man2/TIOCSWINSZ.2const.html
    terminal_size_struct    resb 8

section .rodata
    ; --- UI Constructor ANSII codes
    cursor00_clear  db 0x1B, "[H", 0x1B, "[J"
    cursor10        db 0x1B, "[1;0H"
    cursor_save     db 0x1B, "[s"
    cursor_load     db 0x1B, "[u"

section .text
global _start

_start:
    ; --- Prologue
    call raw_mode_enter
    call setup

    ; --- Body
    call loop

    ; --- Epilogue
    call raw_mode_exit
    call exit

raw_mode_enter:
    ; --- First read the current termios state using ioctl (syscall 16)
    ; https://www.man7.org/linux/man-pages/man2/ioctl.2.html
    mov rax, 16
    mov rdi, 0
    mov rsi, 0x5401
    lea rdx, [termios_orig]
    syscall

    ; --- Copy from origin to the buffer for the modified state
    lea rsi, [termios_orig]
    lea rdi, [termios_raw]
    mov rcx, 60
    rep movsb

    ; --- Unset ISIG, ICANON and ECHO in c_lflag and IXOFF in c_iflag
    ; https://www.man7.org/linux/man-pages/man3/termios.3.html
    and dword [termios_raw + 12], ~0x0B
    and dword [termios_raw + 0], ~0x400
    ; --- Set VMIN and VTIME for timeout of read
    ; VTIME as 100ms (if no byte is read after the time, the function returns 0)
    mov byte [termios_raw + 17 + 5], 1
    ; VMIN as 0
    mov byte [termios_raw + 17 + 6], 0

    ; --- Set the modified state by calling ioctl again
    mov rax, 16
    mov rdi, 0
    mov rsi, 0x5402
    lea rdx, [termios_raw]
    syscall

    ret

raw_mode_exit:
    ; --- Load the saved initial termios state again
    mov rax, 16
    mov rdi, 0
    mov rsi, 0x5402
    lea rdx, [termios_orig]
    syscall

    ret

exit:
    ; --- Set exit code 0 (by XORing) and call exit (syscall 60)
    mov rax, 60
    xor rdi, rdi
    syscall

setup:
    ; --- Init registers
    ; r12 for escape sequence introducer state
    xor r12, r12

    ; --- Init in-editor cursor position
    mov rax, 1
    mov rdi, 1
    mov rsi, cursor10
    mov rdx, 6
    syscall

    ret

loop:
    ; --- Render
    call render

    ; --- Read one byte from stdin (syscall 0)
    ; https://www.man7.org/linux/man-pages/man2/read.2.html
    mov rax, 0
    mov rdi, 0
    mov rsi, input_buf
    mov rdx, 1
    syscall

    ; --- Check if one byte was read or function timed out
    cmp rax, 0
    jne .input
    .no_input:
        xor r12, r12
        jmp .continue

    .input:
        ; --- Load the input buffer to check for special key inputs
        mov al, [input_buf]
        ; Ctrl + Q (0x11 ascii) for exit
        cmp al, 0x11
        je .exit
        ; Use the helper function for everything else
        call handle_key_input

    .continue:
        jmp loop 

    .exit:
        ret

handle_key_input:
    ; --- Load
    mov al, [input_buf]

    ; --- Check for Control Sequence Introducer (ESC [)
    cmp al, 0x1B
    je .handle_csi_0
    cmp r12, 1
    je .handle_csi_1
    cmp r12, 2
    je .handle_csi_2
    jmp .no_csi

    .handle_csi_0:
        ; --- Read byte is ESC -> set csi state
        mov r12, 1
        jmp .exit

    .handle_csi_1:
        ; --- Check if read byte is [
        cmp al, 0x5B
        jne .no_csi
        mov r12, 2
        jmp .exit

    .handle_csi_2:
        ; --- CSI was fully found, now handle the code
        ; Arrow up = A
        cmp al, 0x41
        je .csi_a
        ; Arrow down = B
        cmp al, 0x42
        je .csi_b
        ; Arrow forward = C
        cmp al, 0x43
        je .csi_c
        ; Arrow back = D
        cmp al, 0x44
        je .csi_d

        ; --- Nothing found
        jmp .no_csi

        .csi_a:
            ; TODO: Handle arrow up
            jmp .csi_cleanup
        .csi_b:
            ; TODO: Handle arrow down
            jmp .csi_cleanup
        .csi_c:
            ; TODO: Handle arrow forward
            jmp .csi_cleanup
        .csi_d:
            ; TODO: Handle arrow back
            jmp .csi_cleanup

        .csi_cleanup:
            xor r12, r12
            jmp .exit

    ; --- Program flow continues here if no CSI is found
    .no_csi:
    ; Reset CSI state
    xor r12, r12
    ; Print everything else for now (syscall 1 -> write)
    mov rax, 1
    mov rdi, 1
    mov rsi, input_buf
    mov rdx, 1
    syscall

    .exit:
        ret

render:
    ; --- Save current cursor position
    mov rax, 1
    mov rdi, 1
    mov rsi, cursor_save
    mov rdx, 3
    syscall

    ; --- Clear Screen
    mov rax, 1
    mov rdi, 1
    mov rsi, cursor00_clear
    mov rdx, 6
    syscall

    ; --- Get terminal size using TIOCGWINSZ operation with ioctl
    mov rax, 16
    mov rdi, 0
    mov rsi, 0x5413
    lea rdx, [terminal_size_struct]
    syscall

    ; --- Load saved cursor position
    mov rax, 1
    mov rdi, 1
    mov rsi, cursor_load
    mov rdx, 3
    syscall

    ret
