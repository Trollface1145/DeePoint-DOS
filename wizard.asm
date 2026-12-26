; ============================================================
;  DOS Wizard —— 独立模块（wiz.bin），加载到 0x2000:0000
;  快照区：LBA 2828 = 标记扇区('DPSNAP0')
;          LBA 2829-2868 = LBA 0-39（MBR + 内核）的副本
;  ABI 见 modapi.inc：offset 0x00-0x3F 为 API 槽，0x40 为入口
; ============================================================
BITS 16
ORG 0
%include "modapi.inc"

times 64 db 0                   ; API 表槽，由内核 mod_load 填充

wiz_mod_entry:                  ; offset 0x40
    mov ax, cs                  ; 模块自己的段：DS/ES 一律指 0x2000
    mov ds, ax
    mov es, ax
    jmp wiz_entry

WIZ_MARK_LBA  equ 2828
WIZ_DATA_LBA  equ 2829
WIZ_SYS_SECT  equ 40

wiz_line    db '=================================', 13, 10, 0
wiz_title   db 'DOS Wizard(DeePoint System Bundle Edition)', 13, 10, 0
wiz_m1      db '[1]Rollback system snapshot', 13, 10, 0
wiz_m2      db '[2]MBR boot modification (open hex Wizard editor)', 13, 10, 0
wiz_m3      db '[3]Terminal', 13, 10, 0
wiz_m4      db '[4]Backup system', 13, 10, 0
wiz_m5      db '[5]Debugger system', 13, 10, 0
wiz_m6      db '[E]Close and go back to DeePoint', 13, 10, 0
wiz_ask     db 'Please enter 1-5 or E: ', 0
wiz_crlf    db 13, 10, 0
wiz_ioerr   db 13, 10, 'Disk I/O error.', 13, 10, 0
wiz_bdone   db 13, 10, 'Backup done: LBA 0-39 -> LBA 2829.', 13, 10, 0
wiz_nodata  db 13, 10, 'No snapshot found on this disk.', 13, 10, 0
wiz_rdone   db 13, 10, 'System restored. Rebooting...', 13, 10, 0
wiz_anykey  db 13, 10, 'Press any key...', 0
wiz_hexhelp db '0-9/A-F edit  Left/Right nibble  Up/Down row  Home=0000 End=55AA  ^S write  Esc', 13, 10, 0
wiz_dbgsp   db 'Debugger  SP=', 0
wiz_dbgds   db '  DS:', 0
wiz_dbghm   db '  Home=0 End=7DFE', 0
wiz_dbghelp db 13, 10, 'Mem: 0-9/A-F write  L/R nibble  Up/Down +-16  PgUp/PgDn +-256', 13, 10, 0
wiz_wsaved  db 'MBR written to LBA 0.', 0
wiz_werr    db 'Write failed!', 0
wiz_termmsg db 'DOS Wizard Terminal - kernel level. Type exit or back to return to DOS Wizard.', 13, 10, 0

wiz_i       dw 0
wiz_pos     dw 0
wiz_base    dw 0
wiz_posmax  dw 511          ; 当前编辑器的最大字节偏移（[2]=511，[5]=0xFFFF）
wiz_nib     db 0
wiz_mem     db 0            ; 0 = 写 fs_sector 缓冲区，1 = 写绝对内存
wiz_sp      dw 0
fs_sector   times 512 db 0  ; 模块私有扇区缓冲（替代内核同名缓冲区）

; ------------------------------------------------------------
; 入口：DOS Wizard 主菜单
; ------------------------------------------------------------
wiz_entry:
    call wiz_elevate            ; 应急环境：临时提到 kernel(5) 级别
    mov [wiz_sp], sp
    call wiz_ensure
wiz_menu:
    push ds                     ; 从 [5] 调试器回来时 ES 是 0，这里恢复成模块段
    pop es
    call wiz_clear
    mov si, wiz_line
    call print_str
    mov si, wiz_title
    call print_str
    mov si, wiz_line
    call print_str
    mov si, wiz_m1
    call print_str
    mov si, wiz_m2
    call print_str
    mov si, wiz_m3
    call print_str
    mov si, wiz_m4
    call print_str
    mov si, wiz_m5
    call print_str
    mov si, wiz_m6
    call print_str
    mov si, wiz_line
    call print_str
    mov si, wiz_ask
    call print_str
wiz_key:
    call wiz_getkey
    test al, al
    jz wiz_key
    cmp al, '1'
    je wiz_rollback
    cmp al, '2'
    je wiz_hexed
    cmp al, '3'
    je wiz_term
    cmp al, '4'
    je wiz_backup
    cmp al, '5'
    je wiz_debug
    and al, 0xDF
    cmp al, 'E'
    je wiz_exit
    jmp wiz_key
wiz_exit:
    call wiz_restore_level      ; 退出应急环境：还原进入前的身份
    xor ax, ax                  ; 交还内核：段寄存器恢复成内核段 0
    mov ds, ax
    mov es, ax
    retf                        ; 回 cmd_wizard_handler

wiz_term:
    call wiz_clear
    mov si, wiz_termmsg
    call print_str
    call far [cs:API_WIZTERM]   ; 进内核 shell，直到 exit/back 才回来
    jmp wiz_menu

; ------------------------------------------------------------
; 权限：交给内核（API 9/10），内核成对保存/还原 cur_user + cur_lvl
; 只改级别不改名字会出现 DeePoint@kernel*user% 这种错配
; ------------------------------------------------------------
wiz_elevate:
    call far [cs:API_WIZELEV]
    ret

wiz_restore_level:
    call far [cs:API_WIZREST]
    ret

; ------------------------------------------------------------
; 取键：AL = ASCII（扫描码兜底映射），AH = 扫描码；AL=0 表示不可识别
; ------------------------------------------------------------
wiz_getkey:
    push bx
    xor ah, ah
    int 0x16
    mov bx, ax
    mov al, bl
    test al, al
    jnz .keep
    call fs_leek_map_scan
.keep:
    mov ah, bh
    pop bx
    ret

wiz_clear:
    push ax
    push bx
    push cx
    push dx
    mov ah, 0x06
    xor al, al
    mov bh, 0x07
    xor cx, cx
    mov dx, 0x184F
    int 0x10
    mov ah, 0x02
    mov bh, 0
    xor dx, dx
    int 0x10
    pop dx
    pop cx
    pop bx
    pop ax
    ret

wiz_pause:
    push ax
    push si
    mov si, wiz_anykey
    call print_str
    xor ah, ah
    int 0x16
    pop si
    pop ax
    ret

; ------------------------------------------------------------
; [4] Backup system：LBA 0-39 -> 快照区
; ------------------------------------------------------------
wiz_backup:
    call wiz_clear
    mov si, wiz_title
    call print_str
    mov si, wiz_crlf
    call print_str
    call wiz_do_backup
    jc .err
    mov si, wiz_bdone
    call print_str
    call wiz_pause
    jmp wiz_menu
.err:
    mov si, wiz_ioerr
    call print_str
    call wiz_pause
    jmp wiz_menu

; 执行备份，CF=1 表示失败
wiz_do_backup:
    push ax
    push cx
    push di
    mov di, fs_sector
    mov cx, 512
    xor al, al
    rep stosb
    mov byte [fs_sector], 'D'
    mov byte [fs_sector + 1], 'P'
    mov byte [fs_sector + 2], 'S'
    mov byte [fs_sector + 3], 'N'
    mov byte [fs_sector + 4], 'A'
    mov byte [fs_sector + 5], 'P'
    mov byte [fs_sector + 6], '0'
    mov ax, WIZ_MARK_LBA
    mov bx, fs_sector
    call fs_write_lba
    jc .fail
    mov word [wiz_i], 0
.bp:
    mov ax, [wiz_i]
    mov bx, fs_sector
    call fs_read_lba
    jc .fail
    mov ax, [wiz_i]
    add ax, WIZ_DATA_LBA
    mov bx, fs_sector
    call fs_write_lba
    jc .fail
    inc word [wiz_i]
    cmp word [wiz_i], WIZ_SYS_SECT
    jb .bp
    clc
.done:
    pop di
    pop cx
    pop ax
    ret
.fail:
    stc
    jmp .done

; 首次进入若没有快照则自动建一份，保证 [1] 永远有内容可回滚
wiz_ensure:
    mov ax, WIZ_MARK_LBA
    mov bx, fs_sector
    call fs_read_lba
    jc wiz_do_backup
    cmp byte [fs_sector], 'D'
    jne wiz_do_backup
    cmp byte [fs_sector + 1], 'P'
    jne wiz_do_backup
    cmp byte [fs_sector + 2], 'S'
    jne wiz_do_backup
    ret

; ------------------------------------------------------------
; [1] Rollback system snapshot：快照区 -> LBA 0-39，然后重启
; ------------------------------------------------------------
wiz_rollback:
    call wiz_clear
    mov si, wiz_title
    call print_str
    mov si, wiz_crlf
    call print_str

    mov ax, WIZ_MARK_LBA
    mov bx, fs_sector
    call fs_read_lba
    jc .ioerr
    cmp byte [fs_sector], 'D'
    jne .nodata
    cmp byte [fs_sector + 1], 'P'
    jne .nodata
    cmp byte [fs_sector + 2], 'S'
    jne .nodata

    mov word [wiz_i], 0
.rp:
    mov ax, [wiz_i]
    add ax, WIZ_DATA_LBA
    mov bx, fs_sector
    call fs_read_lba
    jc .ioerr
    mov ax, [wiz_i]
    mov bx, fs_sector
    call fs_write_lba
    jc .ioerr
    inc word [wiz_i]
    cmp word [wiz_i], WIZ_SYS_SECT
    jb .rp

    mov si, wiz_rdone
    call print_str
    call wiz_pause
    mov dx, 0xCF9
    mov al, 0x06
    out dx, al
    cli
    hlt
    jmp $
.nodata:
    mov si, wiz_nodata
    call print_str
    call wiz_pause
    jmp wiz_menu
.ioerr:
    mov si, wiz_ioerr
    call print_str
    call wiz_pause
    jmp wiz_menu

; ------------------------------------------------------------
; [2] MBR hex 编辑器（LBA 0，24 行 x 16 字节，窗口滚动）
; ------------------------------------------------------------
wiz_hexed:
    call wiz_clear
    xor ax, ax
    mov bx, fs_sector
    call fs_read_lba
    jc .ioerr
    mov word [wiz_pos], 0
    mov word [wiz_base], 0
    mov word [wiz_posmax], 511
    mov byte [wiz_nib], 0
    mov byte [wiz_mem], 0       ; 编辑对象是 fs_sector 缓冲区
    mov si, wiz_hexhelp
    call print_str
    call wiz_hex_draw
.key:
    call wiz_getkey
    cmp al, 0x1B
    je wiz_menu
    cmp al, 0x13                ; Ctrl+S
    je .save
    cmp ah, 0x48                ; Up：上移一行
    je .up
    cmp ah, 0x50                ; Down：下移一行
    je .down
    cmp ah, 0x4B                ; Left：左移一个半字节
    je .left
    cmp ah, 0x4D                ; Right：右移一个半字节
    je .right
    cmp ah, 0x47                ; Home：MBR 第一个字节
    je .home
    cmp ah, 0x4F                ; End：0x1FE（55 AA）
    je .end
    call wiz_hexval
    jc .key
    call wiz_put_nib
    jmp .re
.up:
    call wiz_move_up
    jmp .re
.down:
    call wiz_move_down
    jmp .re
.left:
    call wiz_nib_left
    jmp .re
.right:
    call wiz_nib_right
    jmp .re
.home:
    mov word [wiz_pos], 0
    mov byte [wiz_nib], 0
    jmp .re
.end:
    mov word [wiz_pos], 0x1FE
    mov byte [wiz_nib], 0
.re:
    call wiz_fix_base
    call wiz_hex_draw
    jmp .key
.save:
    xor ax, ax
    mov bx, fs_sector
    call fs_write_lba
    pushf
    mov ah, 0x02
    mov bh, 0
    xor dx, dx
    int 0x10
    popf
    jc .werr
    mov si, wiz_wsaved
    call print_str
    jmp .key
.werr:
    mov si, wiz_werr
    call print_str
    jmp .key
.ioerr:
    mov si, wiz_ioerr
    call print_str
    call wiz_pause
    jmp wiz_menu

wiz_hex_draw:
    push ax
    mov word [wiz_i], 0
.row:
    mov si, fs_sector
    mov ax, [wiz_i]
    shl ax, 4
    add ax, [wiz_base]
    add si, ax
    mov dh, [wiz_i]
    inc dh
    call wiz_dump16
    inc word [wiz_i]
    cmp word [wiz_i], 24
    jb .row
    ; 光标落到当前编辑位（数据区首行 = 1，紧跟帮助行）
    mov ax, [wiz_pos]
    sub ax, [wiz_base]
    mov dh, 1
    call wiz_set_cursor
    pop ax
    ret

; ------------------------------------------------------------
; 光标定位：AX = pos - base（行内偏移），DH = 数据区首行，[wiz_nib] 决定左右格
; 列 = 6 + 3*字节索引 + 半字节
; ------------------------------------------------------------
wiz_set_cursor:
    push ax
    push bx
    push cx
    push dx
    mov bx, ax
    and bx, 0x0F                ; 行内字节索引
    mov cx, 4
    shr ax, cl                  ; 行内行号
    add al, dh                  ; 屏幕行
    mov dh, al
    mov ax, bx
    add ax, bx
    add ax, bx                  ; 3*索引
    add ax, 6                   ; 起始列
    mov dl, al
    add dl, [wiz_nib]
    mov ah, 0x02
    mov bh, 0
    int 0x10
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---- 左右按半字节移动（左格 nib=0 / 右格 nib=1）----
wiz_nib_left:
    cmp byte [wiz_nib], 0
    jne .to_hi
    cmp word [wiz_pos], 0
    je .done
    dec word [wiz_pos]
    mov byte [wiz_nib], 1
    jmp .done
.to_hi:
    mov byte [wiz_nib], 0
.done:
    ret

wiz_nib_right:
    cmp byte [wiz_nib], 0
    jne .to_lo
    mov byte [wiz_nib], 1
    jmp .done
.to_lo:
    mov ax, [wiz_pos]
    cmp ax, [wiz_posmax]
    jae .done
    inc word [wiz_pos]
    mov byte [wiz_nib], 0
.done:
    ret

; ---- 上下按行移动，边界由 [wiz_posmax] 决定 ----
wiz_move_up:
    cmp word [wiz_pos], 16
    jb .done
    sub word [wiz_pos], 16
.done:
    ret

wiz_move_down:
    mov ax, [wiz_pos]
    add ax, 16
    jc .cap
    cmp ax, [wiz_posmax]
    jbe .store
.cap:
    mov ax, [wiz_posmax]
.store:
    mov [wiz_pos], ax
    ret

wiz_move_pgup:
    cmp word [wiz_pos], 256
    jb .zero
    sub word [wiz_pos], 256
    ret
.zero:
    mov word [wiz_pos], 0
    ret

wiz_move_pgdn:
    mov ax, [wiz_pos]
    add ax, 256
    jc .cap
    cmp ax, [wiz_posmax]
    jbe .store
.cap:
    mov ax, [wiz_posmax]
.store:
    mov [wiz_pos], ax
    ret

; 入参：DH=屏幕行, AX=显示的偏移, SI=16 字节数据
wiz_dump16:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov di, ax
    push dx
    mov ah, 0x02
    mov bh, 0
    xor dl, dl
    int 0x10
    pop dx
    mov ax, di
    call fs_leek_print_hex
    mov al, ':'
    call print_char
    mov al, ' '
    call print_char
    mov cx, 16
.hex:
    call wiz_ldsb
    call fs_leek_print_byte
    mov al, ' '
    call print_char
    loop .hex
    mov al, ' '
    call print_char
    sub si, 16
    mov cx, 16
.asc:
    call wiz_ldsb
    cmp al, 0x20
    jb .dot
    cmp al, 0x7F
    jb .out
.dot:
    mov al, '.'
.out:
    call print_char
    loop .asc
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; 读一个字节：wiz_mem=1（调试器）走 ES:SI 绝对内存，否则走 DS:SI（模块缓冲）
wiz_ldsb:
    cmp byte [wiz_mem], 0
    jne .abs
    lodsb
    ret
.abs:
    es lodsb
    ret

; 入参 AL=字符；出 AL=0..15，CF=1 非十六进制字符
wiz_hexval:
    cmp al, '0'
    jb .bad
    cmp al, '9'
    jbe .dig
    and al, 0xDF
    cmp al, 'A'
    jb .bad
    cmp al, 'F'
    ja .bad
    sub al, 'A' - 10
    clc
    ret
.dig:
    sub al, '0'
    clc
    ret
.bad:
    stc
    ret

; 入参 AL=0..15，写入当前字节的当前半字节（先高后低，与光标左右一致）
wiz_put_nib:
    push ax
    push bx
    push di
    cmp byte [wiz_mem], 0
    jne .ram
    mov di, fs_sector
    jmp .addr
.ram:
    ; 绝对内存（ES=0）：目标偏移 = wiz_pos
    mov di, [wiz_pos]
    and al, 0x0F
    test byte [wiz_nib], 1
    jnz .rlow
    mov bl, al
    shl bl, 1
    shl bl, 1
    shl bl, 1
    shl bl, 1
    mov dl, [es:di]
    and dl, 0x0F
    or dl, bl
    mov [es:di], dl
    mov byte [wiz_nib], 1
    jmp .done
.rlow:
    mov bl, [es:di]
    and bl, 0xF0
    or al, bl
    mov [es:di], al
    mov byte [wiz_nib], 0
    cmp word [wiz_pos], 511
    jae .done
    inc word [wiz_pos]
    jmp .done
.addr:
    add di, [wiz_pos]
    and al, 0x0F
    test byte [wiz_nib], 1
    jnz .low
    ; nib=0：光标在左格，写高半字节
    mov bl, al
    shl bl, 1
    shl bl, 1
    shl bl, 1
    shl bl, 1
    and byte [di], 0x0F
    or [di], bl
    mov byte [wiz_nib], 1
    jmp .done
.low:
    ; nib=1：光标在右格，写低半字节并前进一字节
    mov bl, [di]
    and bl, 0xF0
    or al, bl
    mov [di], al
    mov byte [wiz_nib], 0
    cmp word [wiz_pos], 511
    jae .done
    inc word [wiz_pos]
.done:
    pop di
    pop bx
    pop ax
    ret

wiz_fix_base:
    push ax
    push bx
    push cx
    mov ax, [wiz_pos]
    mov cx, 4
    shr ax, cl
    cmp ax, 23
    jbe .up
    sub ax, 23
    shl ax, cl
    mov [wiz_base], ax
    jmp .done
.up:
    mov bx, [wiz_pos]
    cmp bx, [wiz_base]
    jae .done
    mov ax, bx
    shr ax, cl
    shl ax, cl
    mov [wiz_base], ax
.done:
    pop cx
    pop bx
    pop ax
    ret

; ------------------------------------------------------------
; [5] Debugger system：DS 段内存读写器（20 行 x 16 字节，可改）
; ------------------------------------------------------------
wiz_debug:
    xor ax, ax
    mov es, ax                  ; 绝对内存视图：ES=0，读/写 [es:pos]
    mov word [wiz_base], 0
    mov word [wiz_pos], 0
    mov word [wiz_posmax], 0xFFFF
    mov byte [wiz_nib], 0
    mov byte [wiz_mem], 1       ; 编辑对象是绝对内存
wiz_dbg_draw:
    call wiz_clear
    mov si, wiz_dbgsp
    call print_str
    mov ax, [wiz_sp]
    call fs_leek_print_hex
    mov si, wiz_dbgds
    call print_str
    mov ax, [wiz_base]
    call fs_leek_print_hex
    mov si, wiz_dbghm
    call print_str
    mov si, wiz_dbghelp
    call print_str
    mov word [wiz_i], 0
.row:
    mov ax, [wiz_i]
    shl ax, 4
    add ax, [wiz_base]
    mov si, ax
    mov dh, [wiz_i]
    add dh, 2
    call wiz_dump16
    inc word [wiz_i]
    cmp word [wiz_i], 20
    jb .row
    mov ax, [wiz_pos]
    sub ax, [wiz_base]
    mov dh, 2
    call wiz_set_cursor
wiz_dbg_key:
    call wiz_getkey
    cmp al, 0x1B
    je wiz_menu
    cmp ah, 0x48
    je .up
    cmp ah, 0x50
    je .down
    cmp ah, 0x49
    je .pgup
    cmp ah, 0x51
    je .pgdn
    cmp ah, 0x4B
    je .left
    cmp ah, 0x4D
    je .right
    cmp ah, 0x47
    je .home
    cmp ah, 0x4F
    je .end
    call wiz_hexval
    jc wiz_dbg_key
    call wiz_put_nib
    jmp .re
.up:
    call wiz_move_up
    jmp .re
.down:
    call wiz_move_down
    jmp .re
.pgup:
    call wiz_move_pgup
    jmp .re
.pgdn:
    call wiz_move_pgdn
    jmp .re
.left:
    call wiz_nib_left
    jmp .re
.right:
    call wiz_nib_right
    jmp .re
.home:
    mov word [wiz_pos], 0
    mov byte [wiz_nib], 0
    jmp .re
.end:
    mov word [wiz_pos], 0x7DFE  ; 内存中 MBR 副本的 55 AA（0x7C00 + 0x1FE）
    mov byte [wiz_nib], 0
.re:
    call wiz_dbg_fix_base
    jmp wiz_dbg_draw

; ---- [5] 的滚动：保证 pos 落在 20 行窗口内，base 按 16 对齐 ----
wiz_dbg_fix_base:
    mov cx, 4
    mov ax, [wiz_pos]
    shr ax, cl
    cmp ax, 19
    jbe .up
    sub ax, 19
    shl ax, cl
    mov [wiz_base], ax
    ret
.up:
    mov bx, [wiz_pos]
    cmp bx, [wiz_base]
    jae .done
    mov ax, bx
    shr ax, cl
    shl ax, cl
    mov [wiz_base], ax
.done:
    ret

; ============================================================
;  模块侧跳板：名字与内核例程一致，正文零改动
;  DS/ES 进模块后都是模块段，远指针按 CS:槽 取
; ============================================================
print_str:                          ; SI = 模块内偏移
    push es
    push ds
    pop es                          ; ES:SI = 模块段:偏移
    call far [cs:API_PUTS]
    pop es
    ret

print_char:                         ; AL
    call far [cs:API_PUTC]
    ret

fs_read_lba:                        ; AX = LBA，目标固定为本模块 fs_sector
    push es
    push ds
    pop es
    mov bx, fs_sector
    call far [cs:API_FSREAD]
    pop es
    ret

fs_write_lba:                       ; AX = LBA，源固定为本模块 fs_sector
    push es
    push ds
    pop es
    mov bx, fs_sector
    call far [cs:API_FSWRITE]
    pop es
    ret

fs_leek_print_hex:                  ; AX
    call far [cs:API_PUTHEX]
    ret

fs_leek_print_byte:                 ; AL
    call far [cs:API_PUTBYTE]
    ret

fs_leek_map_scan:                   ; BH=扫描码 -> AL=ASCII
    call far [cs:API_MAPSCAN]
    ret