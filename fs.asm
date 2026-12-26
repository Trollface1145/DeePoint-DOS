; ============== 内核内 DPFS 文件系统 ==============

; leek 键盘诊断开关：1 = 左下角打印 KEY=扫描码:ASCII，0 = 关闭（默认）
; 临时开启不必改源码：nasm -D LEEK_DIAG=1 ...
%ifndef LEEK_DIAG
%define LEEK_DIAG 0
%endif
fs_loop:
    mov word [fs_cwd_id], 0
    mov byte [fs_cwd_path], 'A'
    mov byte [fs_cwd_path + 1], ':'
    mov byte [fs_cwd_path + 2], '\'
    mov byte [fs_cwd_path + 3], 0
    mov si, fs_welcome
    call print_str
fs_loop_prompt:
    call build_prompt           ; DeePoint@<级别>*<用户名><标识符>
    mov si, prompt_buf
    call print_str
    mov si, fs_cwd_path
    call print_str
    mov si, fs_prompt_suffix
    call print_str
    mov di, buffer
    mov cx, 64
    xor al, al
    rep stosb
    mov di, buffer
fs_loop_wait:
    mov ah, 0x00
    int 0x16
    test al, al
    jz fs_loop_wait
    cmp al, 0x0D
    je fs_process
    cmp al, 0x08
    je fs_backspace
    cmp al, 0x03
    je fs_loop_exit
    mov cx, di
    sub cx, buffer
    cmp cx, 62
    jae fs_loop_wait
    stosb
    mov ah, 0x0E
    mov bx, 7
    int 0x10
    jmp fs_loop_wait

fs_backspace:
    cmp di, buffer
    je fs_loop_wait
    dec di
    mov byte [di], 0
    mov al, 8
    mov ah, 0x0E
    mov bx, 7
    int 0x10
    mov al, ' '
    int 0x10
    mov al, 8
    int 0x10
    jmp fs_loop_wait

fs_process:
    mov al, 13
    call print_char
    mov al, 10
    call print_char
    cmp byte [buffer], 0
    je fs_loop_prompt

    mov si, fs_cmd_exit
    mov di, buffer
    mov cx, 4
    repe cmpsb
    je fs_loop_exit
    mov si, fs_cmd_help
    mov di, buffer
    mov cx, 4
    repe cmpsb
    je fs_help
    mov si, fs_cmd_ls
    mov di, buffer
    mov cx, 2
    repe cmpsb
    je fs_ls
    mov si, fs_cmd_pwd
    mov di, buffer
    mov cx, 3
    repe cmpsb
    je fs_pwd
    mov si, fs_cmd_cd
    mov di, buffer
    mov cx, 2
    repe cmpsb
    je fs_cd
    mov si, fs_cmd_touch
    mov di, buffer
    mov cx, 5
    repe cmpsb
    je fs_touch
    mov si, fs_cmd_mkdir
    mov di, buffer
    mov cx, 5
    repe cmpsb
    je fs_mkdir
    mov si, fs_cmd_rm
    mov di, buffer
    mov cx, 2
    repe cmpsb
    je fs_rm
    mov si, fs_cmd_cat
    mov di, buffer
    mov cx, 3
    repe cmpsb
    je fs_cat
    mov si, fs_cmd_write
    mov di, buffer
    mov cx, 5
    repe cmpsb
    je fs_write
    mov si, fs_cmd_leek
    mov di, buffer
    mov cx, 4
    repe cmpsb
    je fs_leek
    mov si, fs_cmd_ren
    mov di, buffer
    mov cx, 3
    repe cmpsb
    je fs_ren
    mov si, fs_cmd_copy
    mov di, buffer
    mov cx, 4
    repe cmpsb
    je fs_copy
    mov si, fs_cmd_del
    mov di, buffer
    mov cx, 3
    repe cmpsb
    je fs_rm
    mov si, fs_cmd_rmdir
    mov di, buffer
    mov cx, 5
    repe cmpsb
    je fs_rm
    mov si, fs_cmd_type
    mov di, buffer
    mov cx, 4
    repe cmpsb
    je fs_cat
    mov si, fs_cmd_sync
    mov di, buffer
    mov cx, 4
    repe cmpsb
    je fs_sync
    mov si, fs_cmd_diskinfo
    mov di, buffer
    mov cx, 8
    repe cmpsb
    je fs_diskinfo

    mov si, fs_err_general
    call print_str
    jmp fs_loop_prompt

fs_loop_exit:
    mov si, fs_exit_msg
    call print_str
    jmp main_loop

fs_denied:
    mov si, msg_denied
    call print_str
    jmp fs_loop_prompt

fs_help:
    mov si, fs_help_msg
    call print_str
    jmp fs_loop_prompt

fs_pwd:
    mov si, fs_cwd_path
    call print_str
    mov si, newline_msg
    call print_str
    jmp fs_loop_prompt

fs_cd:
    call fs_copy_name
    cmp byte [fs_path], 0
    je fs_bad_path
    cmp byte [fs_path], '.'
    jne fs_cd_resolve
    cmp byte [fs_path + 1], '.'
    jne fs_cd_resolve
    cmp byte [fs_path + 2], 0
    jne fs_cd_resolve
    mov ax, [fs_cwd_id]
    test ax, ax
    jz fs_cd_root
    dec ax
    mov bl, 16
    div bl
    xor ah, ah
    mov dx, ax
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_read_lba
    jc fs_disk_error
    mov ax, [fs_cwd_id]
    dec ax
    mov bl, 16
    div bl
    mov dl, al
    xor dh, dh
    mov bl, ah
    xor bh, bh
    shl bx, 5
    mov ax, [fs_sector + bx + 21]
    mov [fs_cwd_id], ax
    call fs_cd_trim_display
    jmp fs_loop_prompt

fs_cd_root:
    mov word [fs_cwd_id], 0
    mov byte [fs_cwd_path], 'A'
    mov byte [fs_cwd_path + 1], ':'
    mov byte [fs_cwd_path + 2], '\'
    mov byte [fs_cwd_path + 3], 0
    jmp fs_loop_prompt

fs_cd_resolve:
    call fs_resolve_parent
    jc fs_bad_path
    cmp byte [fs_name], 0
    je fs_cd_set_parent
    call fs_find_entry
    jc fs_not_found
    cmp byte [fs_sector + bx + 16], 0x10
    jne fs_bad_path
    mov ax, dx
    shl ax, 4
    mov cx, bx
    shr cx, 5
    add ax, cx
    inc ax
    mov [fs_cwd_id], ax
    jmp fs_cd_update_display

fs_cd_set_parent:
    mov ax, [fs_work_cwd]
    mov [fs_cwd_id], ax

fs_cd_update_display:
    mov si, fs_path
    cmp byte [si], 'A'
    je fs_cd_absolute
    cmp byte [si], 'a'
    je fs_cd_absolute
    cmp byte [si], '\'
    je fs_cd_absolute
    cmp byte [si], '/'
    je fs_cd_absolute
    mov di, fs_cwd_path
    mov cx, 63
    xor al, al
    repne scasb
    dec di
    mov ax, di
    sub ax, fs_cwd_path
    cmp ax, 62
    jae fs_bad_path
    cmp byte [di - 1], '\'
    je fs_cd_append
    mov byte [di], '\'
    inc di
fs_cd_append:
    mov ax, di
    sub ax, fs_cwd_path
    mov cx, 63
    sub cx, ax
    jbe fs_bad_path
fs_cd_append_loop:
    lodsb
    stosb
    test al, al
    jz fs_loop_prompt
    loop fs_cd_append_loop
    mov byte [di - 1], 0
    jmp fs_loop_prompt

fs_cd_absolute:
    mov di, fs_cwd_path
    mov byte [di], 'A'
    mov byte [di + 1], ':'
    mov byte [di + 2], '\'
    mov byte [di + 3], 0
    cmp byte [si + 1], ':'
    jne fs_cd_abs_skip_root
    add si, 2
fs_cd_abs_skip_root:
    cmp byte [si], '\'
    je fs_cd_abs_skip_sep
    cmp byte [si], '/'
    jne fs_cd_abs_copy
fs_cd_abs_skip_sep:
    inc si
fs_cd_abs_copy:
    mov di, fs_cwd_path + 3
    mov cx, 60
fs_cd_abs_copy_loop:
    lodsb
    stosb
    test al, al
    jz fs_loop_prompt
    loop fs_cd_abs_copy_loop
    mov byte [di - 1], 0
    jmp fs_loop_prompt

fs_cd_trim_display:
    mov di, fs_cwd_path
    mov cx, 63
    xor al, al
    repne scasb
    dec di
fs_cd_trim_loop:
    cmp di, fs_cwd_path + 3
    jbe fs_cd_trim_root
    dec di
    cmp byte [di], '\'
    jne fs_cd_trim_loop
    mov byte [di + 1], 0
    jmp fs_loop_prompt
fs_cd_trim_root:
    mov byte [fs_cwd_path + 3], 0
    jmp fs_loop_prompt

fs_bad_path:
    mov si, fs_err_not_found
    call print_str
    jmp fs_loop_prompt

fs_ls:
    xor dx, dx
fs_ls_sector_loop:
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_read_lba
    jc fs_disk_error
    xor bx, bx
fs_ls_entry_loop:
    cmp byte [fs_sector + bx], 0
    je fs_ls_next
    mov ax, [fs_sector + bx + 21]
    cmp ax, [fs_cwd_id]
    jne fs_ls_next
    push dx
    push bx
    mov cx, 16
    mov si, fs_sector
    add si, bx
fs_ls_name_loop:
    lodsb
    test al, al
    jz fs_ls_attr
    call print_char
    loop fs_ls_name_loop
fs_ls_attr:
    pop bx
    pop dx
    push dx
    push bx
    mov al, [fs_sector + bx + 16]
    cmp al, 0x10
    jne fs_ls_plain
    mov al, '/'
    call print_char
fs_ls_plain:
    mov al, 13
    call print_char
    mov al, 10
    call print_char
    pop bx
    pop dx
fs_ls_next:
    add bx, 32
    cmp bx, 512
    jb fs_ls_entry_loop
    inc dx
    cmp dx, 128
    jb fs_ls_sector_loop
    jmp fs_loop_prompt

fs_copy_name:
    mov di, fs_path
    mov cx, 64
    xor al, al
    rep stosb
    mov si, buffer
fs_copy_skip_loop:
    lodsb
    cmp al, 0
    je fs_copy_name_done
    cmp al, ' '
    jne fs_copy_skip_loop
    mov di, fs_path
    mov cx, 64
    xor al, al
    rep stosb
    mov di, fs_path
    mov cx, 63
fs_copy_chars_loop:
    lodsb
    cmp al, 0
    je fs_copy_name_done
    cmp al, ' '
    je fs_copy_name_done
    cmp cx, 0
    je fs_copy_name_done
    stosb
    dec cx
    jmp fs_copy_chars_loop
fs_copy_name_done:
    ret

fs_resolve_parent:
    mov ax, [fs_cwd_id]
    mov [fs_work_cwd], ax
    mov si, fs_path
    cmp byte [si], 'A'
    je fs_path_drive
    cmp byte [si], 'a'
    jne fs_path_root
fs_path_drive:
    cmp byte [si + 1], ':'
    jne fs_path_root
    cmp byte [si + 2], '\'
    je fs_path_drive_root
    cmp byte [si + 2], '/'
    jne fs_path_invalid
fs_path_drive_root:
    mov word [fs_work_cwd], 0
    add si, 2
fs_path_root:
    cmp byte [si], '\'
    je fs_path_absolute
    cmp byte [si], '/'
    jne fs_path_begin
fs_path_absolute:
    mov word [fs_work_cwd], 0
    inc si
fs_path_begin:
    mov di, fs_name
    mov cx, 16
    xor ax, ax
    rep stosb
    mov di, fs_name
    mov cx, 16
fs_path_component:
    lodsb
    test al, al
    jz fs_path_resolved
    cmp al, '\'
    je fs_path_follow_component
    cmp al, '/'
    je fs_path_follow_component
    cmp cx, 0
    je fs_path_invalid
    stosb
    dec cx
    jmp fs_path_component
fs_path_follow_component:
    cmp byte [fs_name], 0
    je fs_path_next_component
    push si
    call fs_find_entry
    pop si
    jc fs_path_invalid
    cmp byte [fs_sector + bx + 16], 0x10
    jne fs_path_invalid
    mov ax, dx
    shl ax, 4
    mov cx, bx
    shr cx, 5
    add ax, cx
    inc ax
    mov [fs_work_cwd], ax
fs_path_next_component:
    mov di, fs_name
    mov cx, 16
    xor ax, ax
    rep stosb
    mov di, fs_name
    mov cx, 16
    jmp fs_path_component
fs_path_resolved:
    clc
    ret
fs_path_invalid:
    stc
    ret

fs_find_entry:
    xor dx, dx
fs_find_sector_loop:
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    push dx
    call fs_read_lba
    pop dx
    jc fs_disk_error
    xor bx, bx
fs_find_entry_loop:
    cmp byte [fs_sector + bx], 0
    je fs_find_next
    mov cx, 16
    mov si, fs_name
    mov di, fs_sector
    add di, bx
    push bx
    repe cmpsb
    pop bx
    jne fs_find_next
    mov ax, [fs_sector + bx + 21]
    cmp ax, [fs_work_cwd]
    je fs_find_done
fs_find_next:
    add bx, 32
    cmp bx, 512
    jb fs_find_entry_loop
    inc dx
    cmp dx, 128
    jb fs_find_sector_loop
    stc
    ret
fs_find_done:
    clc
    ret

fs_find_free:
    xor dx, dx
fs_free_sector_loop:
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    push dx
    call fs_read_lba
    pop dx
    jc fs_disk_error
    xor bx, bx
fs_free_entry_loop:
    cmp byte [fs_sector + bx], 0
    je fs_free_done
    add bx, 32
    cmp bx, 512
    jb fs_free_entry_loop
    inc dx
    cmp dx, 128
    jb fs_free_sector_loop
    stc
    ret
fs_free_done:
    clc
    ret

fs_touch:
    call sec_need_user
    jc fs_denied
    call fs_copy_name
    call fs_resolve_parent
    jc fs_not_found
    cmp byte [fs_name], 0
    je fs_bad_path
    call fs_find_entry
    jnc fs_exists
    call fs_find_free
    jc fs_no_space
    mov si, fs_name
    mov di, fs_sector
    add di, bx
    mov cx, 16
    rep movsb
    mov di, fs_sector
    add di, bx
    mov byte [di + 16], 0
    mov word [di + 17], 0
    mov word [di + 19], 0
    mov ax, [fs_work_cwd]
    mov word [di + 21], ax
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_write_lba
    jc fs_disk_error
    mov si, fs_ok
    call print_str
    jmp fs_loop_prompt

fs_mkdir:
    call sec_need_user
    jc fs_denied
    call fs_copy_name
    call fs_resolve_parent
    jc fs_not_found
    cmp byte [fs_name], 0
    je fs_bad_path
    call fs_find_entry
    jnc fs_exists
    call fs_find_free
    jc fs_no_space
    mov si, fs_name
    mov di, fs_sector
    add di, bx
    mov cx, 16
    rep movsb
    mov di, fs_sector
    add di, bx
    mov byte [di + 16], 0x10
    mov word [di + 17], 0
    mov word [di + 19], 0
    mov ax, [fs_work_cwd]
    mov word [di + 21], ax
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_write_lba
    jc fs_disk_error
    mov si, fs_ok
    call print_str
    jmp fs_loop_prompt

fs_rm:
    call sec_need_user
    jc fs_denied
    call fs_copy_name
    call fs_resolve_parent
    jc fs_not_found
    cmp byte [fs_name], 0
    je fs_bad_path
    call fs_find_entry
    jc fs_not_found
    mov byte [fs_sector + bx], 0
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_write_lba
    jc fs_disk_error
    mov si, fs_ok
    call print_str
    jmp fs_loop_prompt

fs_cat:
    call fs_copy_name
    call fs_resolve_parent
    jc fs_not_found
    cmp byte [fs_name], 0
    je fs_bad_path
    call fs_find_entry
    jc fs_not_found
    mov ax, [fs_sector + bx + 17]
    mov cx, [fs_sector + bx + 19]
    test cx, cx
    jz fs_loop_prompt
fs_cat_sector_loop:
    push cx
    mov bx, fs_sector
    push ax
    call fs_read_lba
    pop ax
    pop cx
    jc fs_disk_error
    push cx
    xor si, si
fs_cat_byte_loop:
    cmp si, 512
    jae fs_cat_next
    mov al, [fs_sector + si]
    cmp al, 0
    je fs_cat_next
    call print_char
    inc si
    jmp fs_cat_byte_loop
fs_cat_next:
    pop cx
    inc ax
    dec cx
    jnz fs_cat_sector_loop
    jmp fs_loop_prompt

fs_write:
    call sec_need_user
    jc fs_denied
    call fs_copy_name
    call fs_resolve_parent
    jc fs_not_found
    cmp byte [fs_name], 0
    je fs_bad_path
    call fs_find_entry
    jnc fs_exists
    call fs_find_free
    jc fs_no_space
    mov [fs_entry_sector], dx
    mov [fs_entry_offset], bx

    mov di, fs_data
    mov cx, 512
    xor al, al
    rep stosb
    mov si, buffer
fs_write_find_name_loop:
    lodsb
    test al, al
    jz fs_write_text_done
    cmp al, ' '
    jne fs_write_find_name_loop
fs_write_find_text_loop:
    lodsb
    test al, al
    jz fs_write_text_done
    cmp al, ' '
    jne fs_write_find_text_loop
    mov di, fs_data
fs_write_copy_loop:
    lodsb
    cmp al, 0
    je fs_write_text_done
    cmp di, fs_data + 512
    jae fs_write_text_done
    stosb
    jmp fs_write_copy_loop
fs_write_text_done:
    mov ax, 192
    xor dx, dx
fs_write_scan_sector_loop:
    push ax
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_read_lba
    pop ax
    jc fs_disk_error
    xor bx, bx
fs_write_scan_entry_loop:
    cmp byte [fs_sector + bx], 0
    je fs_write_scan_next
    mov cx, [fs_sector + bx + 17]
    mov si, [fs_sector + bx + 19]
    add cx, si
    cmp cx, ax
    jbe fs_write_scan_next
    mov ax, cx
fs_write_scan_next:
    add bx, 32
    cmp bx, 512
    jb fs_write_scan_entry_loop
    inc dx
    cmp dx, 128
    jb fs_write_scan_sector_loop

    cmp ax, 2699
    jae fs_no_space
    mov [fs_selected_lba], ax
    mov bx, fs_data
    call fs_write_lba
    jc fs_disk_error

    mov dx, [fs_entry_sector]
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_read_lba
    jc fs_disk_error
    mov bx, [fs_entry_offset]
    mov si, fs_name
    mov di, fs_sector
    add di, bx
    mov cx, 16
    rep movsb
    mov di, fs_sector
    add di, bx
    mov byte [di + 16], 0
    mov ax, [fs_selected_lba]
    mov word [di + 17], ax
    mov word [di + 19], 1
    mov ax, [fs_work_cwd]
    mov word [di + 21], ax
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_write_lba
    jc fs_disk_error
    mov si, fs_ok
    call print_str
    jmp fs_loop_prompt

fs_leek:
    call sec_need_user
    jc fs_denied
    mov byte [fs_new_entry], 0
    call fs_copy_name
    call fs_resolve_parent
    jc fs_not_found
    cmp byte [fs_name], 0
    je fs_bad_path
    call fs_find_entry
    jnc fs_leek_existing
    call fs_find_free
    jc fs_no_space
    mov [fs_entry_sector], dx
    mov [fs_entry_offset], bx
    mov byte [fs_new_entry], 1
    call fs_allocate_data_lba
    jc fs_no_space
    mov [fs_selected_lba], ax
    mov bx, fs_data
    call fs_clear_data
    jmp fs_leek_begin

fs_leek_existing:
    cmp byte [fs_sector + bx + 16], 0x10
    je fs_bad_path
    mov [fs_entry_sector], dx
    mov [fs_entry_offset], bx
    mov ax, [fs_sector + bx + 17]
    mov cx, [fs_sector + bx + 19]
    test cx, cx
    jz fs_leek_allocate_existing
    mov [fs_selected_lba], ax
    mov bx, fs_data
    call fs_read_lba
    jc fs_disk_error
    jmp fs_leek_begin
fs_leek_allocate_existing:
    call fs_allocate_data_lba
    jc fs_no_space
    mov [fs_selected_lba], ax
    mov bx, fs_data
    call fs_clear_data
    jmp fs_leek_begin
fs_leek_empty_existing:
    mov bx, fs_data
    call fs_clear_data

fs_leek_begin:
    mov si, fs_leek_msg
    call print_str

    ; 编辑缓冲区先清零，避免旧扇区尾部残留字节被保存。
    mov di, fs_data
    mov cx, 512
    xor al, al
    rep stosb

    ; 已有文件：从数据扇区重新读取到编辑缓冲区。
    cmp byte [fs_new_entry], 0
    je fs_leek_load_existing
    jmp fs_leek_reset_cursor

fs_leek_load_existing:
    mov ax, [fs_selected_lba]
    mov bx, fs_data
    call fs_read_lba
    jc fs_disk_error

    ; 计算旧文本长度，遇到 NUL 停止。
    xor cx, cx
    mov si, fs_data
fs_leek_calc_len:
    lodsb
    test al, al
    jz fs_leek_len_done
    inc cx
    cmp cx, 511
    jb fs_leek_calc_len
fs_leek_len_done:
    mov [fs_edit_len], cx
    mov [fs_edit_pos], cx
    jmp fs_leek_redraw

fs_leek_reset_cursor:
    mov word [fs_edit_len], 0
    mov word [fs_edit_pos], 0

fs_leek_redraw:
    ; fs.asm 被包含在 kernel.asm 中，代码和数据都在同一 64KB 段。
    push cs
    pop ds

    ; 清屏后重绘整个单扇区编辑区。
    mov ah, 0x06
    mov al, 0x00
    mov bh, 0x07
    mov cx, 0x0000
    mov dx, 0x184F
    int 0x10
    mov ah, 0x02
    mov bh, 0x00
    mov dx, 0x0000
    int 0x10

    mov si, fs_leek_msg
    call print_str
    mov si, fs_leek_prompt
    call print_str
    mov al, 0x0D                ; 提示单独占一行，正文从第 2 行第 0 列开始。
    call print_char
    mov al, 0x0A
    call print_char

    ; 记录正文起点。AH=03 会改写 CX，所以先取位置，再装循环长度。
    mov ah, 0x03
    mov bh, 0x00
    int 0x10
    mov [fs_leek_start_row], dh
    mov [fs_leek_start_col], dl

    mov si, fs_data
    mov cx, [fs_edit_len]
    jcxz fs_leek_draw_done
fs_leek_draw_text:
    lodsb
    call print_char
    loop fs_leek_draw_text
fs_leek_draw_done:
    call fs_leek_place_cursor
    jmp fs_leek_input

fs_leek_place_cursor:
    ; 按 BIOS teletype 的真实排版推演，把硬件光标放到 fs_edit_pos 处。
    ; 处理 0x0D/0x0A、行尾自动换行和卷屏，因此正文含 CRLF 也不会错位。
    ; 入参：fs_leek_start_row/col（正文起点）、fs_edit_len/pos。全部寄存器保持不变。
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    mov dh, [fs_leek_start_row]
    mov dl, [fs_leek_start_col]
    cmp dh, 24
    jbe .init_ok
    mov dh, 24
.init_ok:
    mov si, fs_data
    mov cx, [fs_edit_len]
    mov bx, [fs_edit_pos]           ; BX = 距光标还需越过的字符数
    mov byte [fs_leek_pos_saved], 0

.sim_loop:
    test bx, bx
    jnz .consume
    cmp byte [fs_leek_pos_saved], 0
    jne .consume
    mov [fs_leek_cur_row], dh       ; 光标落在这个字符格上
    mov [fs_leek_cur_col], dl
    mov byte [fs_leek_pos_saved], 1
.consume:
    jcxz .finish
    lodsb
    dec cx
    test bx, bx
    jz .char_body
    dec bx
.char_body:
    cmp al, 0x0D
    je .cr
    cmp al, 0x0A
    je .down
    inc dl
    cmp dl, 80
    jb .sim_loop
    xor dl, dl
    jmp .down
.cr:
    xor dl, dl
    jmp .sim_loop
.down:
    inc dh
    cmp dh, 24
    jbe .sim_loop
    mov dh, 24
    ; 卷屏：光标已在 pos 之后，记录下的行号要跟着上移。
    cmp byte [fs_leek_pos_saved], 0
    je .sim_loop
    test bx, bx
    jnz .sim_loop
    cmp byte [fs_leek_cur_row], 0
    je .sim_loop
    dec byte [fs_leek_cur_row]
    jmp .sim_loop

.finish:
    cmp byte [fs_leek_pos_saved], 0
    jne .set_cursor
    mov [fs_leek_cur_row], dh       ; 空文本或光标在末尾
    mov [fs_leek_cur_col], dl
.set_cursor:
    mov dh, [fs_leek_cur_row]
    mov dl, [fs_leek_cur_col]
    mov bh, 0x00
    mov ah, 0x02
    int 0x10

    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

fs_leek_input:
    push cs                     ; DS 始终等于 CS（同段），不再压栈，避免每键漏 2 字节
    pop ds

    ; 直接阻塞读取一个键。当前 QEMU/BIOS 路径可能返回 AL=00，
    ; 但 AH 扫描码有效，因此下面用扫描码映射兜底。
    xor ah, ah
    int 0x16
    mov bx, ax                  ; BH=扫描码，BL=ASCII。

%if LEEK_DIAG
    ; 诊断：显示原始 AH:AL（AH=扫描码，AL=BIOS 返回 ASCII）。
    push bx
    push cx
    push dx
    mov ah, 0x02
    mov bh, 0x00
    mov dx, 0x1800
    int 0x10
    mov si, fs_leek_diag_prefix
    call print_str
    pop dx
    pop cx
    pop bx
    mov al, bh
    call fs_leek_print_byte
    mov al, 0x3A
    call print_char
    mov al, bl
    call fs_leek_print_byte

    ; 诊断把光标挪到了左下角，先把光标放回编辑位置。
    call fs_leek_place_cursor
%endif

    mov al, bl
    test al, al
    jnz fs_leek_key_dispatch

    ; AL=00：先处理扩展键，再用扫描码映射普通键。
    mov al, bh
    cmp al, 0x4B                 ; Left
    je fs_leek_cursor_left
    cmp al, 0x4D                 ; Right
    je fs_leek_cursor_right
    cmp al, 0x47                 ; Home
    je fs_leek_cursor_home
    cmp al, 0x4F                 ; End
    je fs_leek_cursor_end
    cmp al, 0x53                 ; Delete
    je fs_leek_delete_char
    call fs_leek_map_scan
    test al, al
    jz fs_leek_input
    jmp fs_leek_key_dispatch

fs_leek_key_dispatch:
    cmp al, 0x1B
    je fs_leek_cancel
    cmp al, 0x13
    je fs_leek_save
    cmp al, 0x0D
    je fs_leek_enter
    cmp al, 0x08
    je fs_leek_backspace
    cmp al, 0x7F
    je fs_leek_backspace

    ; 可打印字符：插入到当前光标位置。
    cmp al, 0x20
    jb fs_leek_input
    call fs_leek_insert_char
    jmp fs_leek_redraw

fs_leek_map_scan:
    ; 输入 BH=扫描码，输出 AL=ASCII；未映射返回 0。BX/CX 由本函数保护。
    push bx
    push cx
    mov bl, bh

    ; 修饰键状态：bit0=右 Shift，bit1=左 Shift，bit2=Ctrl，bit3=Alt。
    mov ah, 0x02
    int 0x16
    mov ch, al

    ; Ctrl+S = 保存（0x13）。Ctrl 下的其他键暂不映射。
    test ch, 0x04
    jz .no_ctrl
    cmp bl, 0x1F
    jne .no_ctrl
    mov al, 0x13
    jmp fs_leek_map_done
.no_ctrl:

    ; 规则：先给 AL 赋值，再 cmp/je，跳转时 AL 已是目标字符。
    ; 控制键。
    mov al, 0x1B
    cmp bl, 0x01                ; Esc
    je fs_leek_map_done
    mov al, 0x0D
    cmp bl, 0x1C                ; Enter
    je fs_leek_map_done
    mov al, 0x08
    cmp bl, 0x0E                ; Backspace
    je fs_leek_map_done
    mov al, 0x20
    cmp bl, 0x39                ; Space
    je fs_leek_map_done

    ; 数字行 1..0。
    mov al, '1'
    cmp bl, 0x02
    je fs_leek_map_done
    mov al, '2'
    cmp bl, 0x03
    je fs_leek_map_done
    mov al, '3'
    cmp bl, 0x04
    je fs_leek_map_done
    mov al, '4'
    cmp bl, 0x05
    je fs_leek_map_done
    mov al, '5'
    cmp bl, 0x06
    je fs_leek_map_done
    mov al, '6'
    cmp bl, 0x07
    je fs_leek_map_done
    mov al, '7'
    cmp bl, 0x08
    je fs_leek_map_done
    mov al, '8'
    cmp bl, 0x09
    je fs_leek_map_done
    mov al, '9'
    cmp bl, 0x0A
    je fs_leek_map_done
    mov al, '0'
    cmp bl, 0x0B
    je fs_leek_map_done

    ; QWERTY 字母区。
    mov al, 'q'
    cmp bl, 0x10
    je fs_leek_map_done
    mov al, 'w'
    cmp bl, 0x11
    je fs_leek_map_done
    mov al, 'e'
    cmp bl, 0x12
    je fs_leek_map_done
    mov al, 'r'
    cmp bl, 0x13
    je fs_leek_map_done
    mov al, 't'
    cmp bl, 0x14
    je fs_leek_map_done
    mov al, 'y'
    cmp bl, 0x15
    je fs_leek_map_done
    mov al, 'u'
    cmp bl, 0x16
    je fs_leek_map_done
    mov al, 'i'
    cmp bl, 0x17
    je fs_leek_map_done
    mov al, 'o'
    cmp bl, 0x18
    je fs_leek_map_done
    mov al, 'p'
    cmp bl, 0x19
    je fs_leek_map_done
    mov al, 'a'
    cmp bl, 0x1E
    je fs_leek_map_done
    mov al, 's'
    cmp bl, 0x1F
    je fs_leek_map_done
    mov al, 'd'
    cmp bl, 0x20
    je fs_leek_map_done
    mov al, 'f'
    cmp bl, 0x21
    je fs_leek_map_done
    mov al, 'g'
    cmp bl, 0x22
    je fs_leek_map_done
    mov al, 'h'
    cmp bl, 0x23
    je fs_leek_map_done
    mov al, 'j'
    cmp bl, 0x24
    je fs_leek_map_done
    mov al, 'k'
    cmp bl, 0x25
    je fs_leek_map_done
    mov al, 'l'
    cmp bl, 0x26
    je fs_leek_map_done
    mov al, 'z'
    cmp bl, 0x2C
    je fs_leek_map_done
    mov al, 'x'
    cmp bl, 0x2D
    je fs_leek_map_done
    mov al, 'c'
    cmp bl, 0x2E
    je fs_leek_map_done
    mov al, 'v'
    cmp bl, 0x2F
    je fs_leek_map_done
    mov al, 'b'
    cmp bl, 0x30
    je fs_leek_map_done
    mov al, 'n'
    cmp bl, 0x31
    je fs_leek_map_done
    mov al, 'm'
    cmp bl, 0x32
    je fs_leek_map_done

    ; 常用标点（扫描码按 set 1 修正，ASCII 用十六进制避免引号歧义）。
    mov al, 0x5B                ; '['
    cmp bl, 0x1A
    je fs_leek_map_done
    mov al, 0x5D                ; ']'
    cmp bl, 0x1B
    je fs_leek_map_done
    mov al, 0x3B                ; ';'
    cmp bl, 0x27
    je fs_leek_map_done
    mov al, 0x27                ; 单引号
    cmp bl, 0x28
    je fs_leek_map_done
    mov al, 0x60                ; 反引号
    cmp bl, 0x29
    je fs_leek_map_done
    mov al, 0x5C                ; 反斜杠
    cmp bl, 0x2B
    je fs_leek_map_done
    mov al, 0x2C                ; ','
    cmp bl, 0x33
    je fs_leek_map_done
    mov al, 0x2E                ; '.'
    cmp bl, 0x34
    je fs_leek_map_done
    mov al, 0x2F                ; '/'
    cmp bl, 0x35
    je fs_leek_map_done
    mov al, 0x2D                ; '-'
    cmp bl, 0x0C
    je fs_leek_map_done
    mov al, 0x3D                ; '='
    cmp bl, 0x0D
    je fs_leek_map_done

    ; 未匹配的扫描码：丢弃，返回 0，不输出乱码。
    xor al, al

fs_leek_map_done:
    ; 小写字母 + Shift => 大写。
    cmp al, 'a'
    jb fs_leek_map_no_shift
    cmp al, 'z'
    ja fs_leek_map_no_shift
    test ch, 0x03
    jz fs_leek_map_no_shift
    sub al, 0x20
fs_leek_map_no_shift:
    pop cx
    pop bx
    ret
fs_leek_cursor_left:
    cmp word [fs_edit_pos], 0
    je fs_leek_input
    dec word [fs_edit_pos]
    jmp fs_leek_redraw

fs_leek_cursor_right:
    mov ax, [fs_edit_pos]
    cmp ax, [fs_edit_len]
    jae fs_leek_input
    inc word [fs_edit_pos]
    jmp fs_leek_redraw

fs_leek_cursor_home:
    mov word [fs_edit_pos], 0
    jmp fs_leek_redraw

fs_leek_cursor_end:
    mov ax, [fs_edit_len]
    mov [fs_edit_pos], ax
    jmp fs_leek_redraw

fs_leek_insert_char:
    ; 输入字符在 AL 中。缓冲区最多 511 字节，保留最后一个 NUL。
    push ds
    push cs
    pop ds
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov bl, al                  ; 保存输入字符，避免后面 AX 被位置值覆盖。

    mov cx, [fs_edit_len]
    cmp cx, 511
    jae fs_leek_insert_done

    ; 从后向前移动 [pos, len) 到 [pos+1, len+1)。
    mov si, fs_data
    add si, cx
    mov di, si
    inc di
    mov ax, [fs_edit_pos]
    sub cx, ax
    jz fs_leek_insert_write
    std
fs_leek_insert_move:
    lodsb
    stosb
    loop fs_leek_insert_move
    cld
fs_leek_insert_write:
    mov di, fs_data
    add di, [fs_edit_pos]
    mov [di], bl
    inc word [fs_edit_len]
    inc word [fs_edit_pos]
    ; 维护结尾 NUL：长度上限 511，下标 511 仍在 512 字节缓冲区内。
    mov di, fs_data
    add di, [fs_edit_len]
    mov byte [di], 0
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    pop ds
    jmp fs_leek_insert_exit
fs_leek_insert_done:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    pop ds
fs_leek_insert_exit:
    ret

fs_leek_enter:
    ; 单扇区编辑器保留 CRLF；总长度不得超过 511。
    mov ax, [fs_edit_len]
    cmp ax, 509
    jae fs_leek_input
    mov al, 13
    call fs_leek_insert_char
    mov al, 10
    call fs_leek_insert_char
    jmp fs_leek_redraw

fs_leek_backspace:
    cmp word [fs_edit_pos], 0
    je fs_leek_input
    call fs_leek_delete_before
    jmp fs_leek_redraw

fs_leek_delete_char:
    mov ax, [fs_edit_pos]
    cmp ax, [fs_edit_len]
    jae fs_leek_input
    call fs_leek_delete_at
    jmp fs_leek_redraw

fs_leek_delete_before:
    push ax
    dec word [fs_edit_pos]
    pop ax
    call fs_leek_delete_at
    ret

fs_leek_delete_at:
    ; 删除 fs_data[fs_edit_pos]，后续字节前移。
    push ds
    push cs
    pop ds
    cld
    push ax
    push bx
    push cx
    push dx
    push si
    push di

    mov cx, [fs_edit_len]
    mov ax, [fs_edit_pos]
    sub cx, ax
    jz fs_leek_delete_done

    mov si, fs_data
    add si, ax
    mov di, si
    inc si
fs_leek_delete_move:
    lodsb
    stosb
    loop fs_leek_delete_move
fs_leek_delete_done:
    mov di, fs_data
    add di, [fs_edit_len]
    mov byte [di], 0
    dec word [fs_edit_len]
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    pop ds
    ret

fs_leek_save:
    ; 保存前确保有效文本后全部为 NUL。
    mov di, fs_data
    add di, [fs_edit_len]
    mov cx, 512
    sub cx, [fs_edit_len]
    xor al, al
    rep stosb

    mov ax, [fs_selected_lba]
    mov bx, fs_data
    call fs_write_lba
    jc fs_disk_error

    mov dx, [fs_entry_sector]
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_read_lba
    jc fs_disk_error

    mov bx, [fs_entry_offset]
    mov di, fs_sector
    add di, bx
    mov byte [di + 16], 0
    cmp byte [fs_new_entry], 0
    je fs_leek_keep_name
    push bx
    mov si, fs_name
    mov di, fs_sector
    add di, bx
    mov cx, 16
    rep movsb
    pop bx
    mov di, fs_sector
    add di, bx
fs_leek_keep_name:
    mov ax, [fs_selected_lba]
    mov word [di + 17], ax
    mov word [di + 19], 1
    mov ax, [fs_work_cwd]
    mov word [di + 21], ax
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_write_lba
    jc fs_disk_error
    mov si, fs_ok
    call print_str
    jmp fs_loop_prompt
fs_leek_cancel:
    mov si, fs_cancel_msg
    call print_str
    jmp fs_loop_prompt

fs_leek_print_byte:
    ; 输入 AL = 字节，输出两位十六进制。
    ; 值放在 DL 里旋转：int 0x10 需要 BX=0x0007，不能占用 BL。
    push ax
    push bx
    push cx
    push dx
    mov dl, al
    mov cx, 2
fs_leek_byte_loop:
    rol dl, 4
    mov al, dl
    and al, 0x0F
    cmp al, 10
    jb fs_leek_byte_digit
    add al, 'A' - 10
    jmp fs_leek_byte_out
fs_leek_byte_digit:
    add al, '0'
fs_leek_byte_out:
    push dx
    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    pop dx
    loop fs_leek_byte_loop
    pop dx
    pop cx
    pop bx
    pop ax
    ret

fs_leek_print_hex:
    ; 输入 AX = 字，输出四位十六进制（高字节在前）。
    push ax
    push bx
    push cx
    push dx
    mov cx, 4
fs_leek_hex_loop:
    rol ax, 4
    mov dl, al
    and dl, 0x0F
    cmp dl, 10
    jb fs_leek_hex_digit
    add dl, 'A' - 10
    jmp fs_leek_hex_out
fs_leek_hex_digit:
    add dl, '0'
fs_leek_hex_out:
    push ax
    mov al, dl
    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    pop ax
    loop fs_leek_hex_loop
    pop dx
    pop cx
    pop bx
    pop ax
    ret

fs_allocate_data_lba:
    mov ax, 192
    xor dx, dx
fs_allocate_sector_loop:
    push ax
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_read_lba
    pop ax
    jc fs_disk_error
    xor bx, bx
fs_allocate_entry_loop:
    cmp byte [fs_sector + bx], 0
    je fs_allocate_next_entry
    mov cx, [fs_sector + bx + 17]
    mov si, [fs_sector + bx + 19]
    add cx, si
    cmp cx, ax
    jbe fs_allocate_next_entry
    mov ax, cx
fs_allocate_next_entry:
    add bx, 32
    cmp bx, 512
    jb fs_allocate_entry_loop
    inc dx
    cmp dx, 128
    jb fs_allocate_sector_loop
    cmp ax, 2699          ; 数据区上限：2699 以上是模块区与快照区
    jae fs_allocate_full
    clc
    ret
fs_allocate_full:
    stc
    ret

fs_clear_data:
    push ax
    push cx
    push di
    mov di, fs_data
    mov cx, 512
    xor al, al
    rep stosb
    pop di
    pop cx
    pop ax
    ret

fs_parse_two_paths:
    mov si, buffer
fs_parse_skip_command:
    lodsb
    cmp al, ' '
    jne fs_parse_skip_command
    mov di, fs_path
    mov cx, 63
    xor al, al
    rep stosb
    mov di, fs_path
    mov cx, 63
fs_parse_source_loop:
    lodsb
    cmp al, 0
    je fs_parse_done_label
    cmp al, ' '
    je fs_parse_destination_label
    cmp cx, 0
    je fs_parse_destination_label
    stosb
    dec cx
    jmp fs_parse_source_loop
fs_parse_destination_label:
    mov byte [di], 0
    mov di, fs_name2
    mov cx, 16
    xor al, al
    rep stosb
    mov di, fs_name2
    mov cx, 16
fs_parse_skip_spaces_label:
    lodsb
    cmp al, ' '
    je fs_parse_skip_spaces_label
    cmp al, 0
    je fs_parse_done_label
fs_parse_dest_chars_label:
    cmp cx, 0
    je fs_parse_done_label
    cmp al, 0
    je fs_parse_done_label
    stosb
    dec cx
    lodsb
    jmp fs_parse_dest_chars_label
fs_parse_done_label:
    mov byte [di], 0
    ret

fs_ren:
    call sec_need_user
    jc fs_denied
    call fs_parse_two_paths
    call fs_resolve_parent
    jc fs_not_found
    call fs_find_entry
    jc fs_not_found
    mov si, fs_name2
    mov di, fs_sector
    add di, bx
    mov cx, 16
    rep movsb
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_write_lba
    jc fs_disk_error
    mov si, fs_ok
    call print_str
    jmp fs_loop_prompt

fs_copy:
    call sec_need_user
    jc fs_denied
    call fs_parse_two_paths
    call fs_resolve_parent
    jc fs_not_found
    call fs_find_entry
    jc fs_not_found
    cmp byte [fs_sector + bx + 16], 0x10
    je fs_bad_path
    mov ax, [fs_sector + bx + 17]
    mov cx, [fs_sector + bx + 19]
    test cx, cx
    jz fs_copy_new_file
    mov [fs_selected_lba], ax
    mov bx, fs_data
    call fs_read_lba
    jc fs_disk_error
fs_copy_new_file:
    mov si, fs_name2
    mov di, fs_path
    mov cx, 63
    xor al, al
    rep stosb
    mov si, fs_name2
    mov di, fs_path
fs_copy_name_to_path:
    lodsb
    test al, al
    jz fs_copy_dest
    stosb
    jmp fs_copy_name_to_path
fs_copy_dest:
    call fs_resolve_parent
    jc fs_not_found
    call fs_find_entry
    jnc fs_exists
    call fs_find_free
    jc fs_no_space
    mov [fs_entry_sector], dx
    mov [fs_entry_offset], bx
    call fs_allocate_data_lba
    jc fs_no_space
    mov [fs_selected_lba], ax
    mov bx, fs_data
    call fs_write_lba
    jc fs_disk_error
    mov dx, [fs_entry_sector]
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_read_lba
    jc fs_disk_error
    mov bx, [fs_entry_offset]
    mov di, fs_sector
    add di, bx
    mov si, fs_name
    mov cx, 16
    rep movsb
    mov di, fs_sector
    add di, bx
    mov byte [di + 16], 0
    mov ax, [fs_selected_lba]
    mov word [di + 17], ax
    mov word [di + 19], 1
    mov ax, [fs_work_cwd]
    mov word [di + 21], ax
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_write_lba
    jc fs_disk_error
    mov si, fs_ok
    call print_str
    jmp fs_loop_prompt

fs_sync:
    mov si, fs_sync_msg
    call print_str
    jmp fs_loop_prompt

fs_diskinfo:
    mov si, fs_diskinfo_msg
    call print_str
    jmp fs_loop_prompt

fs_exists:
    mov si, fs_err_exists
    call print_str
    jmp fs_loop_prompt
fs_not_found:
    mov si, fs_err_not_found
    call print_str
    jmp fs_loop_prompt
fs_no_space:
    mov si, fs_err_no_space
    call print_str
    jmp fs_loop_prompt
fs_disk_error:
    mov si, fs_err_disk
    call print_str
    jmp fs_loop_prompt

fs_read_lba:
    push ax
    push bx
    push cx
    push dx
    push es
    mov [fs_io_lba], ax
    mov [fs_io_buffer], bx
    mov ax, [fs_io_lba]
    xor dx, dx
    mov bx, 18
    div bx
    inc dl
    mov [fs_io_sector], dl
    xor dx, dx
    mov bx, 2
    div bx
    mov [fs_io_cylinder], al
    mov [fs_io_head], dl
    mov dl, [boot_drive]
    mov ch, [fs_io_cylinder]
    mov dh, [fs_io_head]
    mov cl, [fs_io_sector]
    mov bx, [fs_io_buffer]
    xor ax, ax
    mov es, ax
    mov ax, 0x0201
    int 0x13
    pop es
    pop dx
    pop cx
    pop bx
    pop ax
    ret

fs_write_lba:
    push ax
    push bx
    push cx
    push dx
    push es
    mov [fs_io_lba], ax
    mov [fs_io_buffer], bx
    mov ax, [fs_io_lba]
    xor dx, dx
    mov bx, 18
    div bx
    inc dl
    mov [fs_io_sector], dl
    xor dx, dx
    mov bx, 2
    div bx
    mov [fs_io_cylinder], al
    mov [fs_io_head], dl
    mov dl, [boot_drive]
    mov ch, [fs_io_cylinder]
    mov dh, [fs_io_head]
    mov cl, [fs_io_sector]
    mov bx, [fs_io_buffer]
    xor ax, ax
    mov es, ax
    mov ax, 0x0301
    int 0x13
    pop es
    pop dx
    pop cx
    pop bx
    pop ax
    ret

fs_welcome db 'DeePoint DPFS V0.0.10.000-261121-V',13,10,0
fs_prompt_suffix db '> ',0
fs_exit_msg db 'Leaving DPFS...',13,10,0
fs_help_msg db 'ls pwd cd touch mkdir write cat leek ren copy del rmdir type sync diskinfo',13,10,'Examples: ren OLD.TXT NEW.TXT | copy A:\A.TXT A:\B.TXT',13,10,'leek <path>: Ctrl+S saves, Esc cancels | exit',13,10,'Note: guest is read-only. Writes (touch/mkdir/write/leek/ren/copy/rm) need user+.',13,10,0
fs_ok db 'OK',13,10,0
fs_err_general db 'ERR_GENERAL',13,10,0
fs_err_exists db 'ERR_EXISTS',13,10,0
fs_err_not_found db 'File not found',13,10,0
fs_err_no_space db 'ERR_NO_SPACE',13,10,0
fs_err_disk db 'ERR_DISK_READ',13,10,0
fs_leek_msg db 'leek editor: Left/Right/Home/End move, Ctrl+S saves, Esc cancels',13,10,0
fs_leek_prompt db 'Single-sector editor, max 511 bytes: ',0
%if LEEK_DIAG
fs_leek_diag_prefix db 'KEY=',0
%endif
fs_cancel_msg db 'Cancelled',13,10,0
fs_sync_msg db 'All DPFS writes are persistent.',13,10,0
fs_diskinfo_msg db 'A: DPFS 1.44MB Floppy - directory and data sectors active',13,10,0
fs_cmd_exit db 'exit',0
fs_cmd_help db 'help',0
fs_cmd_ls db 'ls',0
fs_cmd_pwd db 'pwd',0
fs_cmd_touch db 'touch',0
fs_cmd_mkdir db 'mkdir',0
fs_cmd_rm db 'rm',0
fs_cmd_cat db 'cat',0
fs_cmd_write db 'write',0
fs_cmd_ren db 'ren',0
fs_cmd_copy db 'copy',0
fs_cmd_del db 'del',0
fs_cmd_rmdir db 'rmdir',0
fs_cmd_type db 'type',0
fs_cmd_sync db 'sync',0
fs_cmd_diskinfo db 'diskinfo',0

fs_cmd_cd db 'cd',0
fs_cmd_leek db 'leek',0
fs_name times 16 db 0
fs_name2 times 16 db 0
fs_path times 64 db 0
fs_cwd_path times 64 db 0
fs_sector times 512 db 0
fs_data times 512 db 0
fs_new_entry db 0
fs_cwd_id dw 0
fs_work_cwd dw 0
fs_entry_sector dw 0
fs_entry_offset dw 0
fs_selected_lba dw 0
fs_edit_len dw 0
fs_edit_pos dw 0
fs_leek_start_row db 0
fs_leek_start_col db 0
fs_leek_cur_row db 0
fs_leek_cur_col db 0
fs_leek_pos_saved db 0
fs_io_lba dw 0
fs_io_buffer dw 0
fs_io_cylinder db 0
fs_io_head db 0
fs_io_sector db 0

