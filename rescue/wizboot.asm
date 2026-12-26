; ============================================================
; DOS Wizard - RE (Rescue Edition) 引导扇区
; LBA0 / ORG 0x7C00 / 512B
; 职责：保存启动盘号 -> 读 LBA1..(1+PAYLOAD_SECS-1) 到 0x7E00 -> 跳转
; 不依赖 kernel.bin / fs.asm / sec.asm，任何一项都没有也能跑
; ============================================================
BITS 16
ORG 0x7C00

PAYLOAD_SECS equ 6
PAYLOAD_ORG  equ 0x7E00

boot_start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    sti
    cld

    mov [boot_dl], dl           ; BIOS 给的启动盘号必须先存下来，后面 int 13h 会改它

    ; LBA1 = 柱0 头0 扇2，5 扇区不跨磁道（每道 18 扇区）
    mov ah, 0x02
    mov al, PAYLOAD_SECS
    mov ch, 0
    mov cl, 2
    mov dh, 0
    mov dl, [boot_dl]
    mov bx, PAYLOAD_ORG
    int 0x13
    jc  boot_fail

    mov dl, [boot_dl]           ; 把盘号原样交给载荷
    jmp 0x0000:PAYLOAD_ORG

boot_fail:
    mov si, msg_rd_fail
    call b_puts
    cli
    hlt
    jmp $

b_puts:
    lodsb
    or al, al
    jz .done
    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    jmp b_puts
.done:
    ret

boot_dl     db 0
msg_rd_fail db 'WIZ-RE: payload read error', 13, 10, 0

times 510 - ($ - $$) db 0
dw 0xAA55
