; ============== 用户与权限（DeePoint Security） ==============
; 级别：0 Guest $ | 1 user > | 2 admin ! | 3 owner ? | 4 system # | 5 kernel %
; 账号记录 21 字节：名字 12 + 密码 8 + 级别 1，共 8 槽
; 出厂表：6 个空密码账号，名字就是级别名，六个标识符全都可达
; 首次开机（LBA63 无魔数）走 OOBE：给 owner 设名设密，只跑一次
; 平时开机会员沿用上一轮的 user(1)；提权 su，改密码 user passwd

USR_SZ  equ 21
USR_MAX equ 8
SEC_LBA equ 63                  ; 账号表持久化扇区（LBA 53 之后、DPFS 目录 64 之前）
SEC_MAGIC equ 0x5045            ; 'E','P' v2 表：无出厂密码 + OOBE（旧 0x5044 视为未初始化）

usr_tab:
    ; 槽 0：guest / 空 / 0
    db 'guest', 0
    times 6 db 0
    times 8 db 0
    db 0
    ; 槽 1：user / 空 / 1（日常默认账号）
    db 'user', 0
    times 7 db 0
    times 8 db 0
    db 1
    ; 槽 2：admin / 空 / 2
    db 'admin', 0
    times 6 db 0
    times 8 db 0
    db 2
    ; 槽 3：owner / 空 / 3（OOBE 改写这一槽）
    db 'owner', 0
    times 6 db 0
    times 8 db 0
    db 3
    ; 槽 4：system / 空 / 4
    db 'system', 0
    times 5 db 0
    times 8 db 0
    db 4
    ; 槽 5：kernel / 空 / 5
    db 'kernel', 0
    times 5 db 0
    times 8 db 0
    db 5
    times USR_SZ * 2 db 0

cur_user   dw usr_tab + USR_SZ * 1
cur_lvl    db 1
sec_oobe   db 0                 ; 1 = 本次开机需要跑 OOBE
prompt_buf times 40 db 0
usr_tmp    times 16 db 0
oobe_name  times 12 db 0
oobe_pass  times 9 db 0
su_target  dw 0
tmp_lvl    db 0

lvl_names  dw lvl_guest, lvl_user, lvl_admin, lvl_owner, lvl_system, lvl_kernel
lvl_guest  db 'Guest', 0
lvl_user   db 'user', 0
lvl_admin  db 'admin', 0
lvl_owner  db 'owner', 0
lvl_system db 'system', 0
lvl_kernel db 'kernel', 0
lvl_sym    db '$', '>', '!', '?', '#', '%'

s_dp         db 'DeePoint@', 0
s_sub_add    db 'add', 0
s_sub_passwd db 'passwd', 0
msg_pass     db 13, 10, 'Password: ', 0
msg_newpass  db 13, 10, 'New password: ', 0
msg_denied   db 13, 10, 'Permission denied', 13, 10, 0
msg_badlog   db 13, 10, 'Login incorrect', 13, 10, 0
msg_usage    db 13, 10, 'su <user>', 13, 10, 0
msg_usage_u  db 13, 10, 'user add <name> <level> | user passwd', 13, 10, 0
msg_ok       db 13, 10, 'OK', 13, 10, 0
msg_exists   db 13, 10, 'User exists', 13, 10, 0
msg_noslot   db 13, 10, 'No free slot', 13, 10, 0
msg_lvlbad   db 13, 10, 'Level must be lower than yours', 13, 10, 0

; ============== 以下为代码 ==============

; ---- 入参 AL=级别，出 SI=级别名 ----
sec_lvl_str:
    push bx
    mov ah, 0
    mov bx, ax
    shl bx, 1
    mov si, [lvl_names + bx]
    pop bx
    ret

; ---- 打印 AL 对应的级别名 ----
print_lvl_name:
    push bx
    mov ah, 0
    mov bx, ax
    shl bx, 1
    mov si, [lvl_names + bx]
    call print_str
    pop bx
    ret

; ---- 把 SI 指向的 NUL 串拷到 DI（不写结尾 NUL）----
sec_copy_str:
    lodsb
    test al, al
    jz .done
    stosb
    jmp sec_copy_str
.done:
    ret

; ---- 构造提示符：CRLF + DeePoint@<级别名>*<用户名><标识符> + 空格 ----
build_prompt:
    push ax
    push bx
    push si
    push di
    mov di, prompt_buf
    mov al, 13
    stosb
    mov al, 10
    stosb
    mov si, s_dp
    call sec_copy_str
    mov al, [cur_lvl]
    call sec_lvl_str
    call sec_copy_str
    mov al, '*'
    stosb
    mov si, [cur_user]
    cmp byte [si], 0            ; 记录名为空时不要印出半截提示符
    jne .name_ok
    mov al, '?'
    stosb
    jmp .name_done
.name_ok:
    call sec_copy_str
.name_done:
    mov al, [cur_lvl]
    mov ah, 0
    mov bx, ax
    mov al, [lvl_sym + bx]
    stosb
    mov al, 0x20
    stosb
    xor al, al
    stosb
    pop di
    pop si
    pop bx
    pop ax
    ret

; ---- AL=最低级别；CF=1 表示当前用户权限不足 ----
check_level:
    cmp byte [cur_lvl], al
    jae .ok
    stc
    ret
.ok:
    clc
    ret

sec_need_admin:
    mov al, 2
    jmp check_level

sec_need_user:
    mov al, 1
    jmp check_level

; ---- SI 与 DI 指向的 NUL 串比较；相等 ZF=1 ----
sec_cmp_str:
    push si
    push di
.compare:
    mov al, [si]
    mov ah, [di]
    cmp al, ah
    jne .exit
    test al, al
    jz .exit
    inc si
    inc di
    jmp .compare
.exit:
    pop di
    pop si
    ret

; ---- 入参 SI=名字；出 BX=记录地址；CF=1 表示未找到 ----
sec_find_user:
    push cx
    push di
    push si
    mov bx, usr_tab
    mov cx, USR_MAX
.find_next:
    cmp byte [bx], 0
    je .skip
    mov di, bx
    call sec_cmp_str
    jz .found
.skip:
    add bx, USR_SZ
    loop .find_next
    stc
    jmp .exit
.found:
    clc
.exit:
    pop si
    pop di
    pop cx
    ret

; ---- 出 BX=空槽地址；CF=1 表示已满 ----
sec_find_free:
    push cx
    mov bx, usr_tab
    mov cx, USR_MAX
.find_free:
    cmp byte [bx], 0
    je .got
    add bx, USR_SZ
    loop .find_free
    stc
    jmp .exit
.got:
    clc
.exit:
    pop cx
    ret

; ---- 把账号表写回 LBA 63 ----
sec_save:
    push ax
    push bx
    push cx
    push si
    push di
    mov di, fs_sector
    mov cx, 512
    xor al, al
    rep stosb
    mov word [fs_sector], SEC_MAGIC
    mov si, usr_tab
    mov di, fs_sector + 4
    mov cx, USR_SZ * USR_MAX
    rep movsb
    mov ax, SEC_LBA
    mov bx, fs_sector
    call fs_write_lba
    pop di
    pop si
    pop cx
    pop bx
    pop ax
    ret

; ---- 开机载入账号表；扇区无魔数（或为旧 v1 表）时标记需要 OOBE ----
sec_init:
    push ax
    push bx
    push cx
    push si
    push di
    mov ax, SEC_LBA
    mov bx, fs_sector
    call fs_read_lba
    jc .defaults
    cmp word [fs_sector], SEC_MAGIC
    jne .defaults
    mov si, fs_sector + 4
    mov di, usr_tab
    mov cx, USR_SZ * USR_MAX
    rep movsb
    mov byte [sec_oobe], 0
    jmp .exit
.defaults:
    mov byte [sec_oobe], 1      ; 用内置空密码表，落盘交给 OOBE
.exit:
    pop di
    pop si
    pop cx
    pop bx
    pop ax
    ret

; ---- 读一行：DI=缓冲区，CX=上限，AL=1 时回显 '*' ----
sec_read_line:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov dl, al
    mov si, di
    push cx
    xor al, al
    rep stosb
    pop cx
    mov di, si
.key_wait:
    xor ah, ah
    int 0x16
    mov bx, ax
    mov al, bl
    test al, al
    jnz .got_char
    call fs_leek_map_scan       ; AL=0 时用扫描码映射兜底
    test al, al
    jz .key_wait
.got_char:
    cmp al, 0x0D
    je .done
    cmp al, 0x08
    je .backspace
    cmp al, 0x20
    jb .key_wait
    mov bx, di
    sub bx, si
    cmp bx, cx
    jae .key_wait
    stosb
    test dl, dl
    jz .echo
    mov al, '*'
.echo:
    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    jmp .key_wait
.backspace:
    cmp di, si
    je .key_wait
    dec di
    mov byte [di], 0
    mov al, 0x08
    mov ah, 0x0E
    int 0x10
    mov al, ' '
    int 0x10
    mov al, 0x08
    int 0x10
    jmp .key_wait
.done:
    mov byte [di], 0
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ==================== Setup：首次开机系统初始化（只跑一次） ====================
; 安装程序式界面：边框 + 三步 + 空密码/两次不一致校验 + 完成摘要。
; 跑完 sec_save 落盘写入魔数，以后开机不再出现。
; 结果：owner(3) 槽被命名并设密，并直接以该身份登录。
s_oobe_bar   db 0xBA, 0
s_oobe_top   db 0xC9
             times 58 db 0xCD
             db 0xBB, 0
s_oobe_mid   db 0xCC
             times 58 db 0xCD
             db 0xB9, 0
s_oobe_bot   db 0xC8
             times 58 db 0xCD
             db 0xBC, 0
s_oobe_t1    db 'DeePoint Setup   System Initialization', 0
s_oobe_s1    db 'Step 1 of 3   Account name', 0
s_oobe_h1    db 'First account owns this machine. Empty = owner', 0
s_oobe_lbl1  db 'Name: ', 0
s_oobe_s2    db 'Step 2 of 3   Password (1-8 chars, hidden)', 0
s_oobe_lbl2  db 'Password: ', 0
s_oobe_s3    db 'Step 3 of 3   Confirm password', 0
s_oobe_lbl3  db 'Again: ', 0
s_oobe_e1    db 'Password must not be empty. Try again.', 0
s_oobe_e2    db 'Passwords do not match. Re-enter password.', 0
s_oobe_done  db 'Setup complete. System account created.', 0
s_oobe_sum1  db 'Account : ', 0
s_oobe_sum2  db 'Level   : owner   symbol ?', 0
s_oobe_any   db 'Press any key to start DeePoint...', 0
oobe_row     db 0

; DH=行, DL=列
oobe_xy:
    push ax
    push bx
    mov ah, 0x02
    mov bh, 0
    int 0x10
    pop bx
    pop ax
    ret

; 擦除正文区（col 11-68），DH=行
oobe_blank:
    push ax
    push bx
    push cx
    push dx
    mov dl, 11
    mov ah, 0x02
    mov bh, 0
    int 0x10
    mov cx, 58
.loop:
    mov ax, 0x0E20
    mov bx, 0x0007
    int 0x10
    loop .loop
    pop dx
    pop cx
    pop bx
    pop ax
    ret

oobe_run:
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    mov ax, 0x0003              ; 清屏，蓝图式安装界面
    int 0x10

    mov dh, 2
    mov dl, 10
    call oobe_xy
    mov si, s_oobe_top
    call print_str
    mov dh, 22
    mov dl, 10
    call oobe_xy
    mov si, s_oobe_bot
    call print_str

    mov byte [oobe_row], 3
.side:
    mov dh, [oobe_row]
    cmp dh, 22
    jae .sides_done
    mov dl, 10
    call oobe_xy
    mov si, s_oobe_bar
    call print_str
    mov dh, [oobe_row]
    mov dl, 69
    call oobe_xy
    mov si, s_oobe_bar
    call print_str
    inc byte [oobe_row]
    jmp .side
.sides_done:

    mov dh, 3
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_t1
    call print_str
    mov dh, 4
    mov dl, 10
    call oobe_xy
    mov si, s_oobe_mid
    call print_str

    ; ---------------- Step 1/3 账号名 ----------------
    mov dh, 6
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_s1
    call print_str
    mov dh, 7
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_h1
    call print_str
    mov dh, 9
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_lbl1
    call print_str
    mov dh, 9
    mov dl, 18
    call oobe_xy
    mov di, oobe_name
    mov cx, 11
    xor al, al
    call sec_read_line
    cmp byte [oobe_name], 0
    jne .name_ok
    mov si, lvl_owner           ; 直接回车就用 owner
    mov di, oobe_name
    call sec_copy_str
.name_ok:

    ; ---------------- Step 2/3 密码 ----------------
.step2:
    mov dh, 12
    call oobe_blank
    mov dh, 11
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_s2
    call print_str
    mov dh, 12
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_lbl2
    call print_str
    mov dh, 12
    mov dl, 22
    call oobe_xy
    mov di, usr_tmp
    mov cx, 8
    mov al, 1
    call sec_read_line
    cmp byte [usr_tmp], 0
    jne .step3
    mov dh, 17
    call oobe_blank
    mov dh, 17
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_e1
    call print_str
    jmp .step2

    ; ---------------- Step 3/3 确认 ----------------
.step3:
    mov dh, 15
    call oobe_blank
    mov dh, 14
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_s3
    call print_str
    mov dh, 15
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_lbl3
    call print_str
    mov dh, 15
    mov dl, 19
    call oobe_xy
    mov di, oobe_pass
    mov cx, 8
    mov al, 1
    call sec_read_line
    mov si, usr_tmp
    mov di, oobe_pass
    call sec_cmp_str
    jz .create
    mov dh, 17
    call oobe_blank
    mov dh, 17
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_e2
    call print_str
    jmp .step2

    ; ---------------- 建号 + 摘要 ----------------
.create:
    mov di, usr_tab + USR_SZ * 3
    mov cx, USR_SZ
    xor al, al
    rep stosb
    mov si, oobe_name
    mov di, usr_tab + USR_SZ * 3
    call sec_copy_str
    mov si, usr_tmp
    mov di, usr_tab + USR_SZ * 3 + 12
    call sec_copy_str
    mov byte [usr_tab + USR_SZ * 3 + 20], 3
    mov word [cur_user], usr_tab + USR_SZ * 3
    mov byte [cur_lvl], 3
    mov byte [sec_oobe], 0
    call sec_save               ; 落盘后才算“只跑一次”

    mov dh, 12
    call oobe_blank
    mov dh, 15
    call oobe_blank
    mov dh, 17
    call oobe_blank
    mov dh, 17
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_done
    call print_str
    mov dh, 19
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_sum1
    call print_str
    mov si, oobe_name
    call print_str
    mov dh, 20
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_sum2
    call print_str
    mov dh, 21
    mov dl, 12
    call oobe_xy
    mov si, s_oobe_any
    call print_str

    xor ah, ah
    int 0x16                    ; 等按键，读完摘要再进系统
    mov ax, 0x0003
    int 0x10
.ret:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
