; ============================================================
;  内核侧：模块加载器 + 系统调用（API）跳板
;  约定见 modapi.inc
; ============================================================
%include "modapi.inc"

WIZ_LBA   equ 2718           ; wiz.bin 所在 LBA（C75/H1/S1，整半轨，18 扇区）
WIZ_SECS  equ 18
WIZ_SEG   equ 0x2000         ; 加载到 0x2000:0000（128 KB）

DESK_LBA  equ 2736           ; desk.bin 所在 LBA（C76/H0/S1，整半轨，18 扇区）
DESK_SECS equ 18
DESK_SEG  equ 0x1000         ; 加载到 0x1000:0000（64 KB）

mod_lba     dw 0
mod_cnt     dw 0
mod_cyl     db 0
mod_head    db 0
mod_sec     db 0
mod_seg     dw 0
mod_retry   db 0
mod_farptr  dw 0x0040, 0
api_dst_off dw 0
api_dst_seg dw 0
api_lba     dw 0
wiz_ret     db 0             ; 1 = 当前 shell 是 Wizard 的 [3]Terminal
wiz_lvl_saved db 0
wiz_old_lvl   db 0
wiz_old_user  dw 0

; ------------------------------------------------------------
; API 表模板：16 项 far 指针（offset, segment=0）
; ------------------------------------------------------------
mod_apitab:
    dw api_puts,   0
    dw api_putc,   0
    dw api_getkey, 0
    dw api_cls,    0
    dw api_getlvl, 0
    dw api_setlvl, 0
    dw api_fsread, 0
    dw api_fswrite,0
    dw api_wizterm,0
    dw api_wizelev,0
    dw api_wizrest,0
    dw api_nop,    0
    dw api_reboot, 0
    dw api_hexax,  0
    dw api_hexal,  0
    dw api_mapscan,0

; ------------------------------------------------------------
; 加载并运行模块
;   入：AX = LBA, CX = 扇区数（1-18，不跨轨）, DX = 目标段
;   出：CF = 1 表示读盘失败；模块已执行完毕
; ------------------------------------------------------------
mod_load:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push es
    push ds

    mov [mod_lba], ax
    mov [mod_cnt], cx
    mov [mod_seg], dx
    xor ax, ax
    mov ds, ax                   ; 内核段，取 boot_drive / mod_apitab

    ; ---- LBA -> CHS（18 扇区/道，2 磁头）----
    mov ax, [mod_lba]
    xor dx, dx
    mov bx, 36
    div bx                       ; AX = 柱面, DX = 道内剩余
    mov [mod_cyl], al
    mov ax, dx
    xor dx, dx
    mov bx, 18
    div bx                       ; AL = 磁头, DX = 扇区-1
    mov [mod_head], al
    inc dl
    mov [mod_sec], dl

    ; ---- 读入模块 ----
    mov byte [mod_retry], 3
.read:
    mov ax, [mod_seg]
    mov es, ax
    xor bx, bx
    mov dl, [boot_drive]
    mov ch, [mod_cyl]
    mov dh, [mod_head]
    mov cl, [mod_sec]
    mov al, [mod_cnt]
    mov ah, 0x02
    int 0x13
    jnc .loaded
    xor ah, ah                   ; 复位软驱后重试
    mov dl, [boot_drive]
    int 0x13
    dec byte [mod_retry]
    jnz .read
    stc
    jmp .out

.loaded:
    ; ---- 把 API 表写进模块头部 64 字节 ----
    mov es, [mod_seg]
    xor di, di
    mov si, mod_apitab
    mov cx, API_SLOTCNT * 2      ; 16 项 x 2 字
    rep movsw

    ; ---- call far 段:0x0040 ----
    mov word [mod_farptr], 0x0040
    mov ax, [mod_seg]
    mov [mod_farptr + 2], ax
    call far [mod_farptr]

    ; ---- 兜底：模块可能忘了恢复段寄存器 ----
    xor ax, ax
    mov ds, ax
    mov es, ax
    clc
.out:
    pop ds
    pop es
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ------------------------------------------------------------
; API 实现（一律内部切 DS = 0，返回值按 ABI）
; ------------------------------------------------------------
api_puts:                        ; ES:SI = 串
    push ds
    push ax
    push si
    push es
    pop ds
    call print_str
    pop si
    pop ax
    pop ds
    retf

api_putc:                        ; AL
    push ds
    push ax
    push bx
    xor bx, bx
    mov ds, bx
    call print_char
    pop bx
    pop ax
    pop ds
    retf

api_getkey:                      ; -> AX
    push ds
    push bx
    xor bx, bx
    mov ds, bx
    xor ah, ah
    int 0x16
    pop bx
    pop ds
    retf

api_cls:
    push ds
    push ax
    push bx
    xor bx, bx
    mov ds, bx
    mov ax, 0x0003
    int 0x10
    pop bx
    pop ax
    pop ds
    retf

api_getlvl:                      ; -> AL
    push ds
    push bx
    xor bx, bx
    mov ds, bx
    mov al, [cur_lvl]
    pop bx
    pop ds
    retf

api_setlvl:                      ; AL
    push ds
    push bx
    push ax
    xor bx, bx
    mov ds, bx
    mov [cur_lvl], al
    pop ax
    pop bx
    pop ds
    retf

; ---- 读扇区到调用者缓冲：AX=LBA, ES:BX=目标 ----
api_fsread:
    push ds
    push es
    push ax
    push bx
    push cx
    push si
    push di
    push ax
    xor ax, ax
    mov ds, ax                   ; DS = 0（内核段）
    pop ax
    mov [api_lba], ax
    mov [api_dst_off], bx
    mov [api_dst_seg], es
    mov bx, fs_sector
    call fs_read_lba
    jc .fail
    mov si, fs_sector
    mov di, [api_dst_off]
    mov es, [api_dst_seg]
    mov cx, 256
    rep movsw                    ; DS:SI = 0:内核缓冲 -> ES:DI = 调用者缓冲
    clc
    jmp .out
.fail:
    stc
.out:
    pop di
    pop si
    pop cx
    pop bx
    pop ax
    pop es
    pop ds
    retf

; ---- 写扇区：AX=LBA, ES:BX=源 ----
api_fswrite:
    push ds
    push es
    push ax
    push bx
    push cx
    push si
    push di
    push ax
    xor ax, ax
    mov ds, ax
    pop ax
    mov [api_lba], ax
    mov [api_dst_off], bx
    mov [api_dst_seg], es
    ; 调用者缓冲 -> 内核 fs_sector
    mov ax, [api_dst_seg]
    mov si, [api_dst_off]
    mov ds, ax                   ; DS = 源段
    xor ax, ax
    mov es, ax                   ; ES = 0
    mov di, fs_sector
    mov cx, 256
    rep movsw
    ; 落盘
    xor ax, ax
    mov ds, ax
    mov ax, [api_lba]
    mov bx, fs_sector
    call fs_write_lba
    jc .fail
    clc
    jmp .out
.fail:
    stc
.out:
    pop di
    pop si
    pop cx
    pop bx
    pop ax
    pop es
    pop ds
    retf

api_nop:
    retf

api_hexax:                       ; AX -> 4 位十六进制（内核例程不碰 DS）
    call fs_leek_print_hex
    retf

api_hexal:                       ; AL -> 2 位十六进制
    call fs_leek_print_byte
    retf

api_mapscan:                     ; BH=扫描码 -> AL=ASCII
    call fs_leek_map_scan
    retf

api_reboot:
    mov ax, 0x0000
    mov ds, ax
    mov word [0x0472], 0x0000
    jmp 0xFFFF:0x0000

; ---- Wizard 身份：成对保存/还原（名字 + 级别）----
api_wizelev:
    push ds
    push ax
    push bx
    push si
    xor ax, ax
    mov ds, ax
    cmp byte [wiz_lvl_saved], 0
    jne .set
    mov al, [cur_lvl]
    mov [wiz_old_lvl], al
    mov ax, [cur_user]
    mov [wiz_old_user], ax
    mov byte [wiz_lvl_saved], 1
.set:
    mov si, lvl_kernel
    call sec_find_user
    jc .lvl
    mov [cur_user], bx
.lvl:
    mov byte [cur_lvl], 5
    pop si
    pop bx
    pop ax
    pop ds
    retf

api_wizrest:
    push ds
    push ax
    xor ax, ax
    mov ds, ax
    cmp byte [wiz_lvl_saved], 0
    je .done
    mov al, [wiz_old_lvl]
    mov [cur_lvl], al
    mov ax, [wiz_old_user]
    mov [cur_user], ax
    mov byte [wiz_lvl_saved], 0
.done:
    pop ax
    pop ds
    retf

; ---- 进入内核 shell，直到输入 exit / back；返回时停在 retf 上直接回模块 ----
api_wizterm:
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov byte [wiz_ret], 1
    jmp main_loop

; ------------------------------------------------------------
; 命令入口：跑 DOS Wizard 模块
; ------------------------------------------------------------
wiz_start_module:
    mov ax, WIZ_LBA
    mov cx, WIZ_SECS
    mov dx, WIZ_SEG
    call mod_load
    jnc .done
    mov si, msg_mod_fail
    call print_str
.done:
    ret

; ------------------------------------------------------------
; 命令入口：跑桌面模块
; ------------------------------------------------------------
desk_start_module:
    mov ax, DESK_LBA
    mov cx, DESK_SECS
    mov dx, DESK_SEG
    call mod_load
    jnc .done
    mov si, msg_mod_fail
    call print_str
.done:
    ret

; ------------------------------------------------------------
msg_mod_fail db 0Dh,0Ah,'Module load failed (wiz.bin missing?)',0Dh,0Ah,0
