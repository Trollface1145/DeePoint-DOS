; ============================================================
; DOS Wizard - RE (Rescue Edition) 载荷
; ORG 0x7E00，由 LBA0 载入；进入时 DS=ES=SS=0, SP=0x7C00, DL=启动盘号
; 内存：0x7E00 载荷 / 0x9000 扇区缓冲 / 0x9200 回读校验缓冲
; 定位：真机/虚拟机"引导层自己坏了"时的最后一道门
; ============================================================
BITS 16
ORG 0x7E00

AUTO_TICKS equ 36               ; 2 秒 = 36 个 BIOS tick（18.2/秒）

; ---------------- 入口 ----------------
main:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    sti
    cld
    mov [boot_dl], dl

    ; 目标盘：从软驱启动 -> 另一台软驱；从硬盘启动 -> 默认 A:
    mov al, [boot_dl]
    cmp al, 0x80
    jae .from_hd
    xor al, 1
    jmp .set_tgt
.from_hd:
    xor al, al
.set_tgt:
    mov [target], al
    call set_geom
    cmp al, 1
    je .geom_ok
    mov al, [boot_dl]
    cmp al, 0x80
    jae .fallback_a
    xor al, 1
    jmp .set_tgt2
.fallback_a:
    xor al, al
.set_tgt2:
    mov [target], al
    call set_geom

.geom_ok:

    ; ---- 引导管理器：2 秒倒计时，无按键就自动链式引导目标盘 ----
    ; 目标盘就是自己（单驱场合）时不能自举，直接进菜单
    mov al, [target]
    cmp al, [boot_dl]
    je .menu
    mov ax, [0x046C]            ; BIOS 时钟 tick（18.2 次/秒）
    mov [cd_last], ax
    mov word [cd_left], AUTO_TICKS
    mov byte [cd_shown], 0xFF   ; 强制首次绘制
.cd_loop:
    ; 只在"剩余秒数"变化时重画，避免每 tick 闪一次
    mov ax, [cd_left]
    add ax, 17
    xor dx, dx
    mov cx, 18
    div cx                      ; AL = 剩余秒数（向上取整）
    cmp al, [cd_shown]
    je .cd_no_draw
    mov [cd_shown], al
    call show_cd
.cd_no_draw:
    mov ah, 0x01                ; 查键但不取
    int 0x16
    jnz .cd_key
    mov ax, [0x046C]
    cmp ax, [cd_last]
    je .cd_loop
    mov [cd_last], ax
    dec word [cd_left]
    jnz .cd_loop
    jmp m_boot                  ; 超时：自动引导
.cd_key:
    xor ah, ah                  ; 吞掉这个键，停在本界面
    int 0x16
    call cls

.menu:
    call draw_menu
    call getkey
    mov bl, al
    cmp bl, '1'
    je m_hex
    cmp bl, '2'
    je m_sig
    cmp bl, '3'
    je m_boot
    cmp bl, '4'
    je m_drive
    cmp bl, 'E'
    je m_reboot
    cmp bl, 'e'
    je m_reboot
    jmp .menu

; ---------------- [4] 换目标盘 ----------------
m_drive:
    mov al, [target]
    cmp al, 0
    je .to1
    cmp al, 1
    je .to80
    xor al, al
    jmp .set
.to1:
    mov al, 1
    jmp .set
.to80:
    mov al, 0x80
.set:
    mov [target], al
    call set_geom
    jmp main.menu

; ---------------- [E] 重启 ----------------
m_reboot:
    call cls
    mov si, s_reboot
    call puts
    mov cx, 0x0030
.spin:
    loop .spin
    int 0x19

; ---------------- [3] 引导目标盘 ----------------
m_boot:
    call cls
    mov si, s_boot_hdr
    call puts
    call put_drive
    call newline

    xor ax, ax                  ; LBA0
    mov bx, 0x7C00
    mov dl, [target]
    mov byte [rw_op], 0x02
    call rw_sector
    jc .bad
    cmp word [0x7DFE], 0xAA55   ; 0x7C00 + 510
    jne .nosig

    mov si, s_booting
    call puts
    mov dl, [target]
    xor ax, ax
    mov es, ax
    mov ds, ax
    xor bx, bx
    mov sp, 0x7C00
    jmp 0x0000:0x7C00

.bad:
    mov si, s_io_err
    call puts
    mov al, ah
    call puthex08
    jmp .wait
.nosig:
    mov si, s_nosig
    call puts
.wait:
    call newline
    mov si, s_anykey
    call puts
    call getkey
    jmp main.menu

; ---------------- [2] 修 55 AA ----------------
m_sig:
    call cls
    mov si, s_sig_hdr
    call puts

    xor ax, ax
    mov bx, 0x9000
    mov dl, [target]
    mov byte [rw_op], 0x02
    call rw_sector
    jc .ioerr

    mov si, s_sig_cur
    call puts
    mov al, [0x9000 + 510]
    call puthex08
    mov al, ' '
    call putc
    mov al, [0x9000 + 511]
    call puthex08
    call newline

    mov byte [0x9000 + 510], 0x55
    mov byte [0x9000 + 511], 0xAA

    xor ax, ax
    mov bx, 0x9000
    mov dl, [target]
    mov byte [rw_op], 0x03
    call rw_sector
    jc .ioerr

    ; 回读校验：必须真的写进去了
    xor ax, ax
    mov bx, 0x9200
    mov dl, [target]
    mov byte [rw_op], 0x02
    call rw_sector
    jc .ioerr
    cmp byte [0x9200 + 510], 0x55
    jne .vbad
    cmp byte [0x9200 + 511], 0xAA
    jne .vbad

    mov si, s_sig_ok
    call puts
    jmp .wait
.vbad:
    mov si, s_sig_vbad
    call puts
    jmp .wait
.ioerr:
    mov si, s_io_err
    call puts
    mov al, ah
    call puthex08
    call newline
.wait:
    mov si, s_anykey
    call puts
    call getkey
    jmp main.menu

; ---------------- [1] 十六进制编辑 ----------------
m_hex:
    call cls
    mov si, s_lba_prompt
    call puts
    call read_hex4
    mov [lba], ax
    xor ax, ax
    mov bx, 0x9000
    mov dl, [target]
    mov byte [rw_op], 0x02
    call rw_sector
    jc .ioerr

    mov byte [dirty], 0
    mov byte [nib], 0
    mov word [cursor], 0
    mov word [win], 0
    call edit_loop
    jmp main.menu

.ioerr:
    mov si, s_io_err
    call puts
    mov al, ah
    call puthex08
    call newline
    mov si, s_anykey
    call puts
    call getkey
    jmp main.menu

; ============================================================
; 编辑器主循环
; 键位：左右移字节 / 上下 ±16 / Home=0 / End=0x1FE
;       PgUp/PgDn ±0x100 / 十六进制数字写半字节 / ESC=存盘退出
; ============================================================
edit_loop:
    call draw_dump
    call draw_status
    call getkey
    or al, al
    jnz .ascii

    cmp ah, 0x4B
    je .left
    cmp ah, 0x4D
    je .right
    cmp ah, 0x48
    je .up
    cmp ah, 0x50
    je .down
    cmp ah, 0x47
    je .home
    cmp ah, 0x4F
    je .end
    cmp ah, 0x49
    je .pgup
    cmp ah, 0x51
    je .pgdn
    jmp edit_loop

.left:
    cmp word [cursor], 0
    je edit_loop
    dec word [cursor]
    jmp .upd
.right:
    cmp word [cursor], 511
    jae edit_loop
    inc word [cursor]
    jmp .upd
.up:
    cmp word [cursor], 16
    jb edit_loop
    sub word [cursor], 16
    jmp .upd
.down:
    cmp word [cursor], 496
    jae edit_loop
    add word [cursor], 16
    jmp .upd
.home:
    mov word [cursor], 0
    jmp .upd
.end:
    mov word [cursor], 0x01FE
    jmp .upd
.pgup:
    cmp word [cursor], 0x0100
    jb .home
    sub word [cursor], 0x0100
    jmp .upd
.pgdn:
    cmp word [cursor], 0x0100
    jae .end
    add word [cursor], 0x0100
    jmp .upd
.upd:
    mov ax, [cursor]
    cmp ax, 0x0100
    jb .w0
    mov word [win], 0x0100
    jmp edit_loop
.w0:
    mov word [win], 0
    jmp edit_loop

.ascii:
    cmp al, 0x1B                ; ESC
    je .esc
    call hexval
    cmp al, 0xFF
    je edit_loop
    mov dl, al                  ; 半字节值
    mov bx, [cursor]
    add bx, 0x9000
    cmp byte [nib], 0
    jne .lownib
    mov al, [bx]
    and al, 0x0F
    shl dl, 4
    or al, dl
    mov [bx], al
    mov byte [nib], 1
    mov byte [dirty], 1
    jmp edit_loop
.lownib:
    mov al, [bx]
    and al, 0xF0
    or al, dl
    mov [bx], al
    mov byte [nib], 0
    mov byte [dirty], 1
    cmp word [cursor], 511
    jae edit_loop
    inc word [cursor]
    jmp .upd

.esc:
    cmp byte [dirty], 0
    je .leave
    call cur24
    mov si, s_save_q
    call puts
    call getkey
    cmp al, 'Y'
    je .save
    cmp al, 'y'
    je .save
    jmp .leave

.save:
    call cur24
    mov si, s_writing
    call puts
    mov ax, [lba]
    mov bx, 0x9000
    mov dl, [target]
    mov byte [rw_op], 0x03
    call rw_sector
    jc .werr

    mov ax, [lba]
    mov bx, 0x9200
    mov dl, [target]
    mov byte [rw_op], 0x02
    call rw_sector
    jc .werr

    push es
    push ds
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov si, 0x9000
    mov di, 0x9200
    mov cx, 256
    repe cmpsw
    pop ds
    pop es
    jne .wdiff

    call cur24
    mov si, s_write_ok
    call puts
    call getkey
    ret

.wdiff:
    call cur24
    mov si, s_write_diff
    call puts
    call getkey
    ret
.werr:
    call cur24
    mov si, s_io_err
    call puts
    mov al, ah
    call puthex08
    call getkey
    ret
.leave:
    ret

; ============================================================
; 画 16 行 dump（直接写 0xB800，光标字节反显）
; ============================================================
draw_dump:
    push es
    mov word [dd_row], 0
    mov ax, [win]
    add ax, 0x9000
    mov [dd_si], ax
    mov ax, 0xB800
    mov es, ax
.rowloop:
    mov ax, [dd_row]
    add ax, 6                   ; dump 从第 6 行开始
    mov bx, 80
    mul bx
    shl ax, 1
    mov di, ax

    ; 行首偏移
    mov ax, [dd_row]
    mov cl, 4
    shl ax, cl
    add ax, [win]
    mov [dd_off], ax

    mov al, ' '
    mov ah, 0x17
    stosw
    stosw
    mov al, '0'
    stosw
    mov al, 'x'
    stosw

    mov bx, [dd_off]
    mov al, bh
    and al, 0x0F                ; 第 1 位 = (off >> 8) & 0xF
    call hexdig
    mov ah, 0x17
    stosw
    mov al, bl
    shr al, 4                   ; 第 2 位 = (off >> 4) & 0xF
    call hexdig
    stosw
    mov al, bl
    and al, 0x0F                ; 第 3 位 = off & 0xF
    call hexdig
    stosw
    mov al, ':'
    stosw
    mov al, ' '
    stosw

    ; 16 字节
    mov si, [dd_si]
    mov cx, 16
.bl:
    lodsb
    mov bl, al
    mov dx, si
    dec dx
    sub dx, 0x9000
    mov ah, 0x17
    cmp dx, [cursor]
    jne .nb
    mov ah, 0x70
.nb:
    mov al, bl
    shr al, 4
    call hexdig
    stosw
    mov al, bl
    and al, 0x0F
    call hexdig
    stosw
    mov al, ' '
    stosw
    loop .bl

    ; ASCII（属性强制回常态，避免光标在行末时把边框也反显）
    mov al, '|'
    mov ah, 0x17
    stosw
    mov si, [dd_si]
    mov cx, 16
.al:
    lodsb
    cmp al, 32
    jae .p1
    mov al, '.'
.p1:
    cmp al, 127
    jb .p2
    mov al, '.'
.p2:
    mov ah, 0x17
    stosw
    loop .al
    mov al, '|'
    stosw

    mov ax, [dd_si]
    add ax, 16
    mov [dd_si], ax
    inc word [dd_row]
    cmp word [dd_row], 16
    jb .rowloop
    pop es
    ret

; ============================================================
; 状态行（第 24 行，走 BIOS，避免和 dump 抢显存）
; ============================================================
draw_status:
    call cur24
    mov si, s_st_lba
    call puts
    mov ax, [lba]
    call puthex16
    mov si, s_st_off
    call puts
    mov ax, [cursor]
    call puthex16
    mov si, s_st_byte
    call puts
    mov bx, [cursor]
    mov al, [bx + 0x9000]
    call puthex08
    cmp byte [dirty], 0
    je .st2
    mov si, s_st_mod
    call puts
.st2:
    mov si, s_st_tail
    call puts
    ret

; 定位到第 24 行并把该行清空（清空用窗口滚动，避免把整屏 dump 顶上去）
cur24:
    call clrline24
    mov ah, 0x02
    xor bh, bh
    mov dh, 24
    xor dl, dl
    int 0x10
    ret

clrline24:
    push ax
    push bx
    push cx
    push dx
    mov ax, 0x0600
    mov bh, 0x17
    mov cx, 0x1800
    mov dx, 0x184F
    int 0x10
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ============================================================
; 菜单
; ============================================================
draw_menu:
    call cls
    mov si, s_t1
    call puts
    mov si, s_t2
    call puts
    mov si, s_t3
    call puts
    mov si, s_tgt
    call puts
    call put_drive
    mov si, s_geo
    call puts
    mov ax, [geom_cyl]
    call puthex16
    mov si, s_geo_h
    call puts
    mov al, [geom_heads]
    call puthex08
    mov si, s_geo_s
    call puts
    mov al, [geom_spt]
    call puthex08
    call newline
    mov si, s_i1
    call puts
    mov si, s_i2
    call puts
    mov si, s_i3
    call puts
    mov si, s_i4
    call puts
    mov si, s_ie
    call puts
    mov si, s_prompt
    call puts
    ret

put_drive:
    mov al, [target]
    cmp al, 0
    je .a
    cmp al, 1
    je .b
    mov si, s_hd
    jmp puts
.a:
    mov si, s_a
    jmp puts
.b:
    mov si, s_b
    jmp puts

; ============================================================
; 倒计时那一行（第 14 行）；AL = 剩余秒数
; ============================================================
show_cd:
    push ax
    push bx
    push cx
    push dx
    mov ax, 0x0600
    mov bh, 0x17
    mov cx, 0x0E00
    mov dx, 0x0E4F
    int 0x10
    mov ah, 0x02
    xor bh, bh
    mov dh, 14
    xor dl, dl
    int 0x10
    pop dx
    pop cx
    pop bx
    pop ax
    push ax
    mov si, s_cd1
    call puts
    call put_drive
    mov si, s_cd2
    call puts
    pop ax
    add al, '0'
    call putc
    mov si, s_cd3
    call puts
    ret

; ============================================================
; 读盘几何（int 13h AH=08），失败给 1.44MB 默认值
; 返回 AL=1 查询成功 / AL=0 用了默认值
; ============================================================
set_geom:
    pusha
    push es
    push di
    mov dl, [target]
    mov ah, 0x08
    int 0x13
    jc .fail
    mov al, cl
    and al, 0x3F
    jz .fail
    mov [geom_spt], al
    mov al, dh
    inc al
    mov [geom_heads], al
    mov al, ch
    mov ah, cl
    shr ah, 6
    inc ax                      ; 显示柱面数（AH=08 给的是最大柱面号）
    mov [geom_cyl], ax
    or ax, ax
    jnz .ok
.fail:
    mov byte [geo_ok], 0
    mov byte [geom_spt], 18
    mov byte [geom_heads], 2
    mov word [geom_cyl], 80
    jmp .out
.ok:
    mov byte [geo_ok], 1
.out:
    pop di
    pop es
    popa
    mov al, [geo_ok]
    ret

; ============================================================
; 扇区读写：AX=LBA, BX=缓冲偏移(ES=0), DL=盘号
; byte [rw_op] = 0x02 读 / 0x03 写
; 出参 CF=1 失败，AH=BIOS 错误码；带 3 次重试 + 复位
; ============================================================
rw_sector:
    pusha
    mov [rw_lba], ax
    mov [rw_dl], dl
    mov [rw_bx], bx

    ; track = heads * spt
    mov ax, 0
    mov al, [geom_heads]
    mov cx, 0
    mov cl, [geom_spt]
    mul cx
    mov si, ax                  ; SI = 每道扇区数
    test si, si
    jz .fail

    mov ax, [rw_lba]
    xor dx, dx
    div si                      ; AX = 柱面, DX = 道内偏移
    cmp ax, 1023
    ja .fail
    mov [tmp_ch], al
    shr ax, 8
    shl al, 6                   ; 柱面高 2 位
    mov [tmp_clhi], al

    mov ax, dx
    xor dx, dx
    div word [geom_spt]         ; AX = 磁头, DX = 扇区-1
    mov [tmp_dh], al
    inc dx
    mov al, dl
    and al, 0x3F
    or al, [tmp_clhi]
    mov [tmp_cl], al

    mov byte [rw_try], 3
.try:
    mov ah, [rw_op]
    mov al, 1
    mov ch, [tmp_ch]
    mov cl, [tmp_cl]
    mov dh, [tmp_dh]
    mov dl, [rw_dl]
    mov bx, [rw_bx]
    int 0x13
    jnc .ok
    mov [rw_err], ah
    xor ah, ah                  ; 复位驱动器再试
    mov dl, [rw_dl]
    int 0x13
    dec byte [rw_try]
    jnz .try
.fail:
    mov byte [rw_err], 0xFF
.ok:
    mov al, [rw_err]
    mov [rw_err2], al
    popa
    cmp byte [rw_err], 0
    jne .err
    clc
    ret
.err:
    mov ah, [rw_err]
    stc
    ret

; ============================================================
; 基础 IO
; ============================================================
cls:
    mov ax, 0x0600
    mov bh, 0x17
    xor cx, cx
    mov dx, 0x184F
    int 0x10
    mov ah, 0x02
    xor bh, bh
    xor dx, dx
    int 0x10
    ret

puts:
    push ax
    push bx
.l:
    lodsb
    or al, al
    jz .d
    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    jmp .l
.d:
    pop bx
    pop ax
    ret

putc:
    push ax
    push bx
    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    pop bx
    pop ax
    ret

newline:
    push ax
    mov al, 13
    call putc
    mov al, 10
    call putc
    pop ax
    ret

hexdig:
    cmp al, 10
    jb .num
    add al, 7
.num:
    add al, '0'
    ret

putdig:
    call hexdig
    jmp putc

puthex08:
    push ax
    mov ah, al
    shr al, 4
    call putdig
    mov al, ah
    and al, 0x0F
    call putdig
    pop ax
    ret

puthex16:
    push ax
    mov al, ah
    call puthex08
    pop ax
    call puthex08
    ret

hexval:
    cmp al, '0'
    jb .bad
    cmp al, '9'
    jbe .num
    or al, 0x20
    cmp al, 'a'
    jb .bad
    cmp al, 'f'
    ja .bad
    sub al, 'a' - 10
    ret
.num:
    sub al, '0'
    ret
.bad:
    mov al, 0xFF
    ret

getkey:
    xor ah, ah
    int 0x16
    ret

; 读 4 位十六进制（回车结束，退格可删），返回 AX
read_hex4:
    push bx
    push cx
    push dx
    xor bx, bx
    xor cx, cx
.l:
    call getkey
    cmp al, 0x0D
    je .done
    cmp al, 0x08
    je .bs
    call hexval
    cmp al, 0xFF
    je .l
    cmp cx, 4
    jae .l
    mov dl, al
    shl bx, 4
    xor ah, ah
    mov al, dl
    or bx, ax
    inc cx
    mov al, dl
    call putdig
    jmp .l
.bs:
    test cx, cx
    jz .l
    shr bx, 4
    dec cx
    mov al, 0x08
    call putc
    mov al, ' '
    call putc
    mov al, 0x08
    call putc
    jmp .l
.done:
    mov ax, bx
    pop dx
    pop cx
    pop bx
    ret

; ============================================================
; 数据
; ============================================================
s_t1        db '=======================================', 13, 10, 0
s_t2        db ' DOS Wizard - RE (Rescue Edition)', 13, 10, 0
s_t3        db '=======================================', 13, 10, 13, 10, 0
s_tgt       db 'Target : ', 0
s_a         db 'A: (0x00)', 0
s_b         db 'B: (0x01)', 0
s_hd        db 'HD (0x80)', 0
s_geo       db '   C=', 0
s_geo_h     db ' H=', 0
s_geo_s     db ' S=', 0
s_i1        db 13, 10, '[1] Hex edit sector', 13, 10, 0
s_i2        db '[2] Restore 55 AA boot signature', 13, 10, 0
s_i3        db '[3] Boot target disk', 13, 10, 0
s_i4        db '[4] Change target drive (A:/B:/HD)', 13, 10, 0
s_ie        db '[E] Reboot', 13, 10, 13, 10, 0
s_prompt    db '> ', 0
s_cd1       db 'Auto-boot ', 0
s_cd2       db ' in ', 0
s_cd3       db 's   (any key = stay in menu)', 0

s_lba_prompt db 'Sector LBA (hex, Enter = 0000): ', 0
s_io_err    db 'I/O ERROR, BIOS AH=', 0
s_anykey    db 'Press any key...', 0
s_boot_hdr  db 'Boot target: ', 0
s_booting   db 'Booting...', 13, 10, 0
s_nosig     db 'No 55 AA signature, use [2] first.', 0
s_sig_hdr   db 'Restore boot signature on target LBA0', 13, 10, 13, 10, 0
s_sig_cur   db 'Current bytes 1FE:1FF = ', 0
s_sig_ok    db 13, 10, 'OK: 55 AA written and verified.', 13, 10, 0
s_sig_vbad  db 13, 10, 'VERIFY FAILED: read back mismatch!', 13, 10, 0
s_save_q    db 'Modified. Write sector back? (Y/N) ', 0
s_writing   db 'Writing...                    ', 0
s_write_ok  db 'OK: written and verified. Press any key.   ', 0
s_write_diff db 'VERIFY FAILED: read back mismatch! Key...   ', 0
s_reboot    db 'Rebooting...', 13, 10, 0

s_st_lba    db 'LBA=0x', 0
s_st_off    db '  OFF=0x', 0
s_st_byte   db '  BYTE=', 0
s_st_mod    db '  [MODIFIED]', 0
s_st_tail   db '   ESC=save/exit', 0

boot_dl     db 0
target      db 0
geo_ok      db 0
geom_spt    db 18
geom_heads  db 2
geom_cyl    dw 80
rw_op       db 0
rw_lba      dw 0
rw_dl       db 0
rw_bx       dw 0
rw_try      db 0
rw_err      db 0
rw_err2     db 0
tmp_ch      db 0
tmp_cl      db 0
tmp_dh      db 0
tmp_clhi    db 0

lba         dw 0
cd_left     dw 0
cd_last     dw 0
cd_shown    db 0
cursor      dw 0
win         dw 0
nib         db 0
dirty       db 0
dd_row      dw 0
dd_si       dw 0
dd_off      dw 0
