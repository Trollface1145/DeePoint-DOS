BITS 16
ORG 0x7E00

jmp kernel_start        ; 0x7E00+0  正常入口
times 8 - ($ - $$) db 0
jmp wiz_boot_entry      ; 0x7E00+8  应急入口（boot.asm 依赖这个偏移，勿改）

; ================= 数据区 =================
msg_loaded  db 'DeePoint Kernel Loaded!', 13, 10, 0

wiz_boot    db 0            ; 1 = 由 MBR 应急入口启动

echo_flag   db 1
cmd_clear   db 'clear'
cmd_help    db 'help'
cmd_guess   db 'guess'
cmd_rps     db 'rps'
cmd_snake   db 'snake'
cmd_date    db 'date'
cmd_time    db 'time'
cmd_beep    db 'beep'
cmd_echo    db 'echo'
cmd_echo_off db 'echo off'
cmd_echo_on  db 'echo on'
cmd_shutdown db 'shutdown'
cmd_reboot   db 'reboot'
cmd_fs      db 'fs'
cmd_whoami  db 'whoami'
cmd_users   db 'users'
cmd_user    db 'user'
cmd_su      db 'su'
cmd_v       db 'deepoint -v'
cmd_pm      db 'pm'
cmd_wizard  db 'wizard'
cmd_cls     db 'cls'
cmd_ver     db 'ver'
cmd_mem     db 'mem'
cmd_uptime  db 'uptime'
cmd_color   db 'color'
cmd_sysinfo db 'sysinfo'
cmd_chkdsk  db 'chkdsk'
cmd_net     db 'net'
cmd_desk    db 'desk'
cmd_mines   db 'mines'

bad_msg     db 13, 10, 'Bad command or file name', 0
newline_msg db 13, 10, 0
msg_beep    db 13, 10, '*BEEP!*', 13, 10, 0
msg_date_prefix db 13, 10, 'Date: ', 0
msg_time_prefix db 13, 10, 'Time: ', 0
msg_load_error db 13, 10, 'Module load error!', 0
NET_LBA     equ 2700         ; net.bin 起始 LBA（= C75/H0/S1）
NET_SECS    equ 12           ; net.bin 5661 B 占 12 扇区（不跨轨）
msg_ctrl_c  db '^C', 13, 10, 0

version_msg db 13, 10, 'Copyright(C)2026 Creative Gear', 13, 10
            db 'All rights reserved', 13, 10
            db 'V0.0.10.000-261121-V', 13, 10, 0

help_msg    db 13, 10, 'Available commands:', 13, 10
            db '  help          - Show this help', 13, 10
            db '  clear         - Clear the screen', 13, 10
            db '  guess         - Play guessing game', 13, 10
            db '  rps           - Play rock paper scissors', 13, 10
            db '  snake         - Play snake game (WASD)', 13, 10
            db '  date          - Show current date', 13, 10
            db '  time          - Show current time', 13, 10
            db '  beep          - Emit a PC speaker beep', 13, 10
            db '  echo [text]   - Print text with newline', 13, 10
            db '  echo -n [text]- Print text without newline', 13, 10
            db '  echo off/on   - Hide/Show prompt', 13, 10
            db '  shutdown      - Power off (user+)', 13, 10
            db '  reboot        - Restart (user+)', 13, 10
            db '  whoami        - Show current user and level', 13, 10
            db '  users         - List accounts (admin+)', 13, 10
            db '  su <user>     - Switch account (own password)', 13, 10
            db '  user passwd   - Change own password (any level)', 13, 10
            db '  user add <n> <lvl> - Add account (admin+)', 13, 10
            db '  fs            - Enter DPFS file shell (any level)', 13, 10
            db '  cls           - Clear the screen (same as clear)', 13, 10
            db '  ver           - Show version info (same as deepoint -v)', 13, 10
            db '  mem           - Show conventional / extended memory', 13, 10
            db '  uptime        - Show time since boot (BIOS ticks)', 13, 10
            db '  sysinfo       - Show CPU vendor and disk geometry', 13, 10
            db '  color <bg><fg> - Set screen colors (hex, DOS style)', 13, 10
            db '  chkdsk        - Check DPFS structures (read-only)', 13, 10
            db '  net           - NE2000 driver self-test (MAC/ring)', 13, 10
            db '  net ping <ip> - ARP resolve + ICMP echo x3', 13, 10
            db '  net resolve <name> - DNS A query (UDP 53)', 13, 10
            db '  net http <host> - TCP connect :80 + HTTP GET', 13, 10
            db '  wizard        - DOS Wizard env (kernel level, no auth)', 13, 10
            db '  pm            - Protected mode test (GDT/A20/IDT/traps, returns)', 13, 10
            db '  desk          - Graphical desktop (VGA 13h, Esc returns)', 13, 10
            db '  mines         - Minesweeper (9x9, 10 mines, Q quits)', 13, 10
            db '  deepoint -v   - Show version info', 13, 10, 0

msg_echo_off db 13, 10, 'Echo is off.', 13, 10, 0
msg_echo_on  db 13, 10, 'Echo is on.', 13, 10, 0
msg_shutdown db 13, 10, 'Shutting down...', 13, 10, 0
msg_reboot   db 13, 10, 'Rebooting...', 13, 10, 0

; ---- 新增命令用到的文案/变量 ----
text_attr   db 0x07         ; 当前文本属性（color 命令改这里）
msg_mem_hdr db 13, 10, 'Memory: ', 0
msg_mem_ext db ' KB conventional, ', 0
msg_mem_noext db ' KB conventional, no extended memory', 0
msg_kb      db ' KB', 0
msg_uptime  db 13, 10, 'Uptime: ', 0
msg_cpu     db 13, 10, 'CPU: ', 0
msg_cpu_unknown db 'unknown (no CPUID)', 0
msg_disk    db '  Disk: ', 0
msg_si_c    db '  C=', 0
msg_si_h    db ' H=', 0
msg_si_s    db ' S=', 0
msg_si_none db '  no geometry', 0
msg_color_usage db 13, 10, 'Usage: color <bg><fg>   hex, e.g. color 1F / color 0A / color 7', 13, 10, 0
msg_color_bad   db 13, 10, 'Invalid color code', 13, 10, 0
msg_chk_hdr db 13, 10, 'DPFS check: ', 0
msg_chk_magic_ok db 'volume magic OK', 0
msg_chk_nomagic  db 'volume magic BAD (want 0x5044)', 0
msg_chk_files db ', files=', 0
msg_chk_dirs  db ', dirs=', 0
msg_chk_ok    db ', no errors', 13, 10, 0
msg_chk_badlba db 13, 10, 'ERROR: entry data LBA out of range', 13, 10, 0
msg_chk_badtype db 13, 10, 'ERROR: entry has invalid type byte', 13, 10, 0
msg_chk_io     db 13, 10, 'ERROR: disk read failure', 13, 10, 0
cpuid_buf   times 5 db 0
boot_tick   dd 0
up_hour     dw 0
up_min      dw 0
up_sec      dw 0
si_cyl      dw 0
si_heads    dw 0
si_spt      dw 0
chk_files   dw 0
chk_dirs    dw 0

; ============== 欢迎页 ==============
banner_top  db 13, 10
            db ' +==================================================+', 13, 10
            db ' |                                                  |', 13, 10
            db ' |        D e e P o i n t   D O S   V0.0.10         |', 13, 10
            db ' |     (C) 2026 Creative Gear - All rights reserved  |', 13, 10
            db ' |                                                  |', 13, 10
            db ' +==================================================+', 13, 10
            db '   Base memory: ', 0
banner_bottom db ' KB    Shell: DPFS   Help: F1 or HELP', 13, 10
            db '   Keys: Up/Down = history, Left/Right/Home/End = edit, Del = delete', 13, 10, 0

; ============== 行编辑 / 历史 ==============
line_len    dw 0            ; 当前输入长度
cur_pos     dw 0            ; 光标在 buffer 内的偏移
drawn_len   dw 0            ; 上一次已经画到屏幕上的长度（用于擦残字）
in_row      db 0            ; 输入行所在屏幕行
in_col      db 0            ; 输入区起始列（提示符之后）
hist_cnt    db 0            ; 已存历史条数（<=4）
hist_ptr    db 0            ; 下一条历史的写入位置
hist_view   db 0FFh         ; 0xFF = 不在浏览；0 = 最近一条，1 = 更早……
hist_buf    times 4*64 db 0

; ============== A:\DeePoint 系统目录种子 ==============
sys_ent     dw 0
sys_lba     dw 0
sys_id      dw 0
sys_dname   db 'DeePoint', 0, 0, 0, 0, 0, 0, 0, 0        ; 16 字节名字域
sys_n1      db 'KERNEL.SYS', 0, 0, 0, 0, 0, 0
sys_n2      db 'CONFIG.SYS', 0, 0, 0, 0, 0, 0
sys_n3      db 'VERSION.TXT', 0, 0, 0, 0, 0
sys_c1      db 'DeePoint kernel image: MBR reads LBA 1-39 into 0x7E00.', 13, 10
            db 'This node is a system marker, created at boot.', 13, 10, 0
sys_c2      db 'SHELL=A:\DeePoint\KERNEL.SYS', 13, 10
            db 'PROMPT=DeePoint@<level>*<user><flag>', 13, 10
            db 'COLOR=07', 13, 10
            db 'HISTORY=4', 13, 10
            db 'FS=DPFS', 13, 10, 0
sys_c3      db 'DeePoint DOS V0.0.10.000-261121-V', 13, 10
            db '(C) 2026 Creative Gear', 13, 10
            db 'Build: 16-bit real mode, NASM, QEMU', 13, 10, 0
sys_files   dw sys_n1, sys_c1
            dw sys_n2, sys_c2
            dw sys_n3, sys_c3
sys_file_end:

boot_drive  db 0
cmd_wiz_back  db 'exit', 0
cmd_wiz_back2 db 'back', 0
buffer      times 64 db 0

; ================= 函数区（带寄存器护盾） =================
print_char:
    push ax
    push bx
    push cx
    push dx
    mov ah, 0x0E
    mov bh, 0
    mov bl, [text_attr]         ; 颜色跟随 color 命令
    int 0x10
    pop dx
    pop cx
    pop bx
    pop ax
    ret

print_str:
    push ax
    push si
.print_str_loop:
    lodsb
    test al, al
    jz .print_str_done
    call print_char
    jmp .print_str_loop
.print_str_done:
    pop si
    pop ax
    ret

print_bcd:
    push ax
    shr al, 4
    add al, '0'
    call print_char
    pop ax
    and al, 0x0F
    add al, '0'
    call print_char
    ret

; ================= 输入行编辑 / 历史 / 欢迎页 例程 =================
get_cursor:
    mov ah, 0x03
    mov bh, 0
    int 0x10                    ; DH = 行, DL = 列
    ret

; 光标回到输入区起点
set_cursor_start:
    mov ah, 0x02
    mov bh, 0
    mov dh, [in_row]
    mov dl, [in_col]
    int 0x10
    ret

; 重画整行：内容 + 擦掉上一次多出的字符 + 摆好光标（含 80 列折行）
redraw_line:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    call set_cursor_start
    mov si, buffer
    mov cx, [line_len]
    jcxz .rd_erase
.rd_loop:
    lodsb
    call print_char
    loop .rd_loop
.rd_erase:
    mov cx, [drawn_len]
    sub cx, [line_len]
    jbe .rd_pos
.rd_blank:
    mov al, ' '
    call print_char
    loop .rd_blank
.rd_pos:
    mov ax, [line_len]
    mov [drawn_len], ax
    mov al, [in_col]
    mov ah, 0
    add ax, [cur_pos]
    mov bx, 80
    xor dx, dx
    div bx                      ; AX = 行偏移, DX = 列
    mov bl, [in_row]
    add bl, al
    mov ah, 0x02
    mov bh, 0
    mov dh, bl
    int 0x10
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; 在 cur_pos 处插入 BL 字符
insert_char:
    push ax
    push cx
    push si
    push di
    mov cx, [line_len]
    mov si, buffer
    add si, cx
    mov di, si
    dec si
    sub cx, [cur_pos]
    jz .ic_put
    std
    rep movsb
    cld
.ic_put:
    mov di, buffer
    add di, [cur_pos]
    mov [di], bl
    inc word [line_len]
    inc word [cur_pos]
    call redraw_line
    pop di
    pop si
    pop cx
    pop ax
    ret

; 删掉 cur_pos 处的一个字符
delete_at_cursor:
    push ax
    push cx
    push si
    push di
    mov si, buffer
    add si, [cur_pos]
    inc si
    mov di, si
    dec di
    mov cx, [line_len]
    sub cx, [cur_pos]
    jz .dc_zero
    cld
    rep movsb
.dc_zero:
    dec word [line_len]
    mov di, buffer
    add di, [line_len]
    mov byte [di], 0
    call redraw_line
    pop di
    pop si
    pop cx
    pop ax
    ret

; 把 hist_view 指向的那条历史读进 buffer
load_history:
    push ax
    push cx
    push si
    push di
    mov al, [hist_view]
    mov ah, [hist_ptr]
    dec ah
    sub ah, al
    and ah, 3
    mov al, 64
    mul ah
    mov si, hist_buf
    add si, ax
    mov di, buffer
    mov cx, 64
    rep movsb
    mov si, buffer
    xor cx, cx
.lh_len:
    cmp byte [si], 0
    je .lh_len_done
    inc si
    inc cx
    cmp cx, 61
    jb .lh_len
.lh_len_done:
    mov [line_len], cx
    mov [cur_pos], cx
    call redraw_line
    pop di
    pop si
    pop cx
    pop ax
    ret

; 当前 buffer 存进历史环（4 条）
save_history:
    push ax
    push cx
    push si
    push di
    mov al, [hist_ptr]
    mov ah, 64
    mul ah
    mov di, hist_buf
    add di, ax
    mov si, buffer
    mov cx, 64
    rep movsb
    mov al, [hist_ptr]
    inc al
    and al, 3
    mov [hist_ptr], al
    mov al, [hist_cnt]
    cmp al, 4
    jae .sh_done
    inc al
    mov [hist_cnt], al
.sh_done:
    pop di
    pop si
    pop cx
    pop ax
    ret

; 欢迎页
show_banner:
    mov si, banner_top
    call print_str
    int 0x12                    ; AX = 常规内存 KB
    call print_dec16
    mov si, banner_bottom
    call print_str
    ret


; MBR 应急入口（0x7E00+8）落到这里：置标志后走正常初始化
wiz_boot_entry:
    xor ax, ax
    mov ds, ax
    mov byte [wiz_boot], 1
    jmp kernel_start

kernel_start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    sti
    cld

    mov eax, [0x046C]           ; 记录开机 tick，uptime 用它做基准
    mov [boot_tick], eax

    mov si, msg_loaded
    call print_str
    call sec_init

    cmp byte [wiz_boot], 0      ; 应急启动：初始化完直接进 DOS Wizard（wiz.bin）
    je .normal_boot
    call wiz_start_module       ; 模块里 [E] 退出后 retf 回到这里，再落进 shell
.normal_boot:

    cmp byte [sec_oobe], 0      ; 首次开机：先做一次性初始化
    je .oobe_done
    call oobe_run
.oobe_done:
    call sys_seed               ; 保证 A:\DeePoint 系统目录存在（幂等）
    call show_banner            ; 欢迎页

main_loop:
    cmp byte [echo_flag], 0
    je .skip_prompt
    call build_prompt
    mov si, prompt_buf
    call print_str
.skip_prompt:
    call get_cursor             ; 记下输入区起点，重画时要用
    mov [in_row], dh
    mov [in_col], dl

    mov di, buffer
    mov cx, 64
    xor al, al
    rep stosb
    xor ax, ax
    mov [line_len], ax
    mov [cur_pos], ax
    mov [drawn_len], ax
    mov byte [hist_view], 0FFh

.wait_key:
    mov ah, 0x00
    int 0x16
    test al, al
    jz .ext_key                 ; AL=0 表示扩展键，字符在 AH（扫描码）

    cmp al, 0x03                ; Ctrl+C
    je .ctrl_c
    cmp al, 0x0D                ; Enter
    je .process_cmd
    cmp al, 0x08                ; Backspace
    je .backspace
    cmp al, 0x1B                ; Esc：清空整行
    je .clear_line
    cmp al, 0x20                ; 其余控制字符（Tab / Ctrl+字母 / 其它）
    jb .wait_key                ; 一律丢弃，禁止写进 buffer 变乱码

    cmp word [line_len], 61
    jae .wait_key

    mov bl, al
    call insert_char
    jmp .wait_key

.ext_key:
    cmp ah, 0x48                ; Up
    je .hist_prev
    cmp ah, 0x50                ; Down
    je .hist_next
    cmp ah, 0x4B                ; Left
    je .cur_left
    cmp ah, 0x4D                ; Right
    je .cur_right
    cmp ah, 0x47                ; Home
    je .cur_home
    cmp ah, 0x4F                ; End
    je .cur_end
    cmp ah, 0x53                ; Delete
    je .del_key
    cmp ah, 0x01                ; Esc（扩展组）
    je .clear_line
    cmp ah, 0x3B                ; F1 = help
    je .f1_help
    jmp .wait_key               ; 其余（F2-F12 / PgUp / PgDn / Ins / Alt+）静默丢弃

.f1_help:
    mov si, help_msg
    call print_str
    jmp main_loop

.cur_left:
    cmp word [cur_pos], 0
    je .wait_key
    dec word [cur_pos]
    call redraw_line
    jmp .wait_key

.cur_right:
    mov ax, [line_len]
    cmp [cur_pos], ax
    jae .wait_key
    inc word [cur_pos]
    call redraw_line
    jmp .wait_key

.cur_home:
    mov word [cur_pos], 0
    call redraw_line
    jmp .wait_key

.cur_end:
    mov ax, [line_len]
    mov [cur_pos], ax
    call redraw_line
    jmp .wait_key

.del_key:
    mov ax, [line_len]
    cmp [cur_pos], ax
    jae .wait_key
    call delete_at_cursor
    jmp .wait_key

.clear_line:
    xor ax, ax
    mov [line_len], ax
    mov [cur_pos], ax
    mov di, buffer
    mov cx, 64
    xor al, al
    rep stosb
    call redraw_line
    jmp .wait_key

; ---- 历史：Up 往前翻，Down 往回走，View=0 是最新一条 ----
.hist_prev:
    mov al, [hist_cnt]
    test al, al
    jz .wait_key
    mov ah, [hist_view]
    inc ah
    cmp ah, al
    jb .hp_ok
    mov ah, al
    dec ah
.hp_ok:
    mov [hist_view], ah
    call load_history
    jmp .wait_key

.hist_next:
    mov al, [hist_view]
    cmp al, 0FFh
    je .wait_key
    test al, al
    jz .hn_back_to_empty
    dec al
    mov [hist_view], al
    call load_history
    jmp .wait_key
.hn_back_to_empty:
    mov byte [hist_view], 0FFh
    jmp .clear_line

.ctrl_c:
    mov si, msg_ctrl_c
    call print_str
    jmp main_loop

.backspace:
    cmp word [cur_pos], 0
    je .wait_key
    dec word [cur_pos]
    call delete_at_cursor
    jmp .wait_key

.process_cmd:
    mov al, 0x0D
    call print_char
    mov al, 0x0A
    call print_char

    cmp byte [buffer], 0
    je main_loop

    call save_history
    mov di, buffer
    add di, [line_len]          ; 恢复 DI，后续 handler 靠它取参数

    ; ---- DOS Wizard [3]Terminal：输入 exit / back 返回 Wizard 菜单 ----
    cmp byte [wiz_ret], 0
    je .no_wiz_ret
    mov si, cmd_wiz_back
    mov di, buffer
    mov cx, 4
    repe cmpsb
    je .wiz_back
    mov si, cmd_wiz_back2
    mov di, buffer
    mov cx, 4
    repe cmpsb
    je .wiz_back
    jmp .no_wiz_ret
.wiz_back:
    mov byte [wiz_ret], 0
    retf                        ; 回到 wiz.bin 里 API_WIZTERM 的下一句（菜单重新绘制）
.no_wiz_ret:

    ; ============== 命令分发（精确匹配） ==============
    ; cmpsb 比较的是 ES:DI，而个别 BIOS 调用（如 int 13h AH=08h）会改写 ES，
    ; 所以进分发前先把 ES 拉回 DS，否则后面的命令会全部变成 Bad command。
    push ds
    pop es
    ; CMDX 宏：命令名必须完全相同，且其后紧跟空格或字符串结束符。
    ; repe cmpsb 成功后 DI 正好停在命令名后第一个字符，用它做边界判定。
    ; 这样 help 不会再吃掉 helper，su 不会再吃掉 super，pm 不会再吃掉 pmsetup。
%macro CMDX 3
    mov si, %1
    mov di, buffer
    mov cx, %2
    repe cmpsb
    jne %%next
    cmp byte [di], 0
    je %3
    cmp byte [di], ' '
    je %3
%%next:
%endmacro

    CMDX cmd_shutdown, 8, cmd_shutdown_handler
    CMDX cmd_reboot,   6, cmd_reboot_handler
    CMDX cmd_echo_off, 8, cmd_echo_off_handler
    CMDX cmd_echo_on,  7, cmd_echo_on_handler
    CMDX cmd_clear,    5, cmd_clear_handler
    CMDX cmd_cls,      3, cmd_clear_handler
    CMDX cmd_help,     4, cmd_help_handler
    CMDX cmd_guess,    5, cmd_guess_handler
    CMDX cmd_rps,      3, cmd_rps_handler
    CMDX cmd_snake,    5, cmd_snake_handler
    CMDX cmd_date,     4, cmd_date_handler
    CMDX cmd_time,     4, cmd_time_handler
    CMDX cmd_beep,     4, cmd_beep_handler
    CMDX cmd_echo,     4, cmd_echo_handler
    CMDX cmd_whoami,   6, cmd_whoami_handler
    CMDX cmd_users,    5, cmd_users_handler
    CMDX cmd_user,     4, cmd_user_handler
    CMDX cmd_su,       2, cmd_su_handler
    CMDX cmd_fs,       2, cmd_fs_handler
    CMDX cmd_v,       11, cmd_version_handler
    CMDX cmd_ver,      3, cmd_version_handler
    CMDX cmd_wizard,   6, cmd_wizard_handler
    CMDX cmd_pm,       2, cmd_pm_handler
    CMDX cmd_mem,      3, cmd_mem_handler
    CMDX cmd_uptime,   6, cmd_uptime_handler
    CMDX cmd_sysinfo,  7, cmd_sysinfo_handler
    CMDX cmd_color,    5, cmd_color_handler
    CMDX cmd_chkdsk,   6, cmd_chkdsk_handler
    CMDX cmd_net,      3, cmd_net_handler
    CMDX cmd_desk,     4, cmd_desk_handler
    CMDX cmd_mines,    5, cmd_mines_handler

    mov si, bad_msg
    call print_str
    jmp main_loop

%include "fs.asm"
%include "sec.asm"
%include "mod.asm"
%include "pm.asm"

; ============== 命令实现 ==============
cmd_fs_handler:
    ; 文件壳属于基础功能，不加级别门；写操作在 fs 内部按 user+ 校验
    jmp fs_loop

cmd_wizard_handler:
    ; 应急维护环境：不做身份/级别校验，任何级别都可进入
    ; 12/26 起 Wizard 主体搬到 wiz.bin 模块（mod.asm 的 wiz_start_module）
    call wiz_start_module
    jmp main_loop

cmd_pm_handler:
    call pm_enter               ; GDT + A20 + PE 切换，自建返回路径回实模式
    jmp main_loop

; ---- 桌面：mod.asm 载入 desk.bin 到 0x1000:0000 ----
; 桌面文件夹里点游戏时不自己跳转，而是在 0x1000:0x1000 留启动码后返回：
;   1=guess 2=rps 3=snake 4=mines
cmd_desk_handler:
    call desk_start_module
    mov ax, 0x1000
    mov es, ax
    mov al, [es:0x1000]
    mov byte [es:0x1000], 0     ; 用掉即清，避免下次 desk 直接进游戏
    xor bx, bx
    mov es, bx                  ; 恢复 ES=0（内核段）
    cmp al, 1
    je cmd_guess_handler
    cmp al, 2
    je cmd_rps_handler
    cmp al, 3
    je cmd_snake_handler
    cmp al, 4
    je cmd_mines_handler
    jmp main_loop

cmd_mines_handler:
    ; 加载扫雷模块 mines.bin（LBA 56 = C1/H1/S3，4 扇区）到 0x3000
    push ds
    push es
    mov ax, 0x0000
    mov es, ax
    mov bx, 0x3000
    mov ah, 0x02
    mov al, 4
    mov ch, 1
    mov cl, 3
    mov dh, 1
    mov dl, [boot_drive]
    int 0x13
    pop es
    pop ds
    jc .mines_load_error
    jmp 0x0000:0x3000
.mines_load_error:
    mov si, msg_load_error
    call print_str
    jmp main_loop

cmd_whoami_handler:
    mov si, [cur_user]
    call print_str
    mov al, ' '
    call print_char
    mov al, [cur_lvl]
    call print_lvl_name
    mov si, newline_msg
    call print_str
    jmp main_loop

cmd_users_handler:
    mov al, 2                   ; 用户列表要求 admin 及以上
    call check_level
    jnc .list
    mov si, msg_denied
    call print_str
    jmp main_loop
.list:
    mov si, newline_msg
    call print_str
    mov bx, usr_tab
    mov cx, USR_MAX
.next_user:
    cmp byte [bx], 0
    je .skip_user
    push cx
    push bx
    mov si, bx
    call print_str
    mov al, ' '
    call print_char
    mov al, [bx + 20]
    call print_lvl_name
    mov si, newline_msg
    call print_str
    pop bx
    pop cx
.skip_user:
    add bx, USR_SZ
    loop .next_user
    jmp main_loop

cmd_su_handler:
    mov si, di
.skip_space:
    cmp byte [si], ' '
    jne .check_name
    inc si
    jmp .skip_space
.check_name:
    cmp byte [si], 0
    je .usage
    call sec_find_user
    jc .fail
    mov [su_target], bx
    mov si, msg_pass
    call print_str
    mov di, usr_tmp
    mov cx, 8
    mov al, 1
    call sec_read_line
    mov si, usr_tmp
    mov di, [su_target]
    add di, 12
    call sec_cmp_str
    jnz .fail
    mov bx, [su_target]
    mov [cur_user], bx
    mov al, [bx + 20]
    mov [cur_lvl], al
    jmp main_loop
.fail:
    mov si, msg_badlog
    call print_str
    jmp main_loop
.usage:
    mov si, msg_usage
    call print_str
    jmp main_loop

cmd_user_handler:
    mov si, s_sub_passwd
    mov di, buffer + 5
    mov cx, 6
    repe cmpsb
    je user_passwd

    mov al, 2                   ; 其余子命令要求 admin 及以上
    call check_level
    jnc .admin_ok
    mov si, msg_denied
    call print_str
    jmp main_loop
.admin_ok:
    mov si, s_sub_add
    mov di, buffer + 5
    mov cx, 3
    repe cmpsb
    je user_add
    mov si, msg_usage_u
    call print_str
    jmp main_loop

; ---- user passwd：改自己的密码，任何级别都能用 ----
user_passwd:
    mov si, msg_newpass
    call print_str
    mov di, usr_tmp
    mov cx, 8
    mov al, 1
    call sec_read_line
    mov bx, [cur_user]
    mov di, bx
    add di, 12
    mov cx, 8
    xor al, al
    rep stosb
    mov si, usr_tmp
    mov di, bx
    add di, 12
    call sec_copy_str
    call sec_save               ; 立即落盘
    mov si, msg_ok
    call print_str
    jmp main_loop

; ---- user add <name> <level>：admin+，级别必须低于自己 ----
user_add:
    mov si, di
.skip_space:
    cmp byte [si], ' '
    jne .have_name
    inc si
    jmp .skip_space
.have_name:
    cmp byte [si], 0
    je .usage
    mov di, usr_tmp
    mov bx, 11                  ; 名字最长 11 字符，防止写穿 usr_tmp
.copy_name:
    lodsb
    cmp al, ' '
    je .name_done
    test al, al
    jz .name_done
    stosb
    dec bx
    jnz .copy_name
.name_done:
    mov byte [di], 0
    cmp byte [usr_tmp], 0
    je .usage
.skip_level:
    lodsb
    cmp al, ' '
    je .skip_level
    test al, al
    jz .usage
    sub al, '0'
    cmp al, 6
    jae .usage
    cmp al, [cur_lvl]
    jae .lvl_bad
    mov [tmp_lvl], al
    mov si, usr_tmp
    call sec_find_user
    jnc .exists
    call sec_find_free
    jc .noslot
    mov di, bx
    mov cx, USR_SZ
    xor al, al
    rep stosb
    mov si, usr_tmp
    mov di, bx
    call sec_copy_str
    mov si, msg_newpass
    call print_str
    mov di, usr_tmp
    mov cx, 8
    mov al, 1
    call sec_read_line
    mov di, bx
    add di, 12
    mov cx, 8
    xor al, al
    rep stosb
    mov si, usr_tmp
    mov di, bx
    add di, 12
    call sec_copy_str
    mov al, [tmp_lvl]
    mov [bx + 20], al
    call sec_save               ; 立即落盘
    mov si, msg_ok
    call print_str
    jmp main_loop
.usage:
    mov si, msg_usage_u
    call print_str
    jmp main_loop
.lvl_bad:
    mov si, msg_lvlbad
    call print_str
    jmp main_loop
.exists:
    mov si, msg_exists
    call print_str
    jmp main_loop
.noslot:
    mov si, msg_noslot
    call print_str
    jmp main_loop

cmd_net_handler:
    ; 网络模块在 LBA 72 起 18 扇区，一次读入 0x1000:0000
    ; 参数指针（DI 已停在命令名后的空格/结束符）传给模块
    cmp byte [di], ' '
    jne .no_arg
    inc di
.no_arg:
    mov si, di
    push si
    push es
    mov ax, 0x1000
    mov es, ax
    xor bx, bx
    mov ah, 0x02
    mov al, NET_SECS
    mov ch, NET_LBA / 36              ; 柱面 = 72/36 = 2
    mov cl, ((NET_LBA % 36) % 18) + 1 ; 扇区 = 1
    mov dh, ((NET_LBA % 36) / 18)     ; 磁头 = 0
    mov dl, [boot_drive]
    int 0x13
    pop es
    pop si
    jc .net_load_error
    call 0x1000:0x0000
    jmp main_loop
.net_load_error:
    mov si, msg_load_error
    call print_str
    jmp main_loop

cmd_guess_handler:
    ; 加载 LBA 20 到 0x3000
    push ds
    push es
    mov ax, 0x0000
    mov es, ax
    mov bx, 0x3000
    mov ah, 0x02
    mov al, 4
    mov ch, 1
    mov cl, 5
    mov dh, 0
    mov dl, [boot_drive]
    int 0x13
    pop es
    pop ds
    jc .guess_load_error
    jmp 0x0000:0x3000
.guess_load_error:
    mov si, msg_load_error
    call print_str
    jmp main_loop

cmd_rps_handler:
    ; 加载 LBA 24 到 0x3000
    push ds
    push es
    mov ax, 0x0000
    mov es, ax
    mov bx, 0x3000
    mov ah, 0x02
    mov al, 4
    mov ch, 1
    mov cl, 9
    mov dh, 0
    mov dl, [boot_drive]
    int 0x13
    pop es
    pop ds
    jc .rps_load_error
    jmp 0x0000:0x3000
.rps_load_error:
    mov si, msg_load_error
    call print_str
    jmp main_loop

cmd_snake_handler:
    ; 加载 LBA 28 到 0x3000
    ; LBA 28 = 柱面0, 磁头1, 扇区11
    push ds
    push es
    mov ax, 0x0000
    mov es, ax
    mov bx, 0x3000
    mov ah, 0x02
    mov al, 8           ; 读 8 个扇区
    mov ch, 1           ; 柱面 1
    mov cl, 13          ; 扇区 13
    mov dh, 0           ; 磁头 0
    mov dl, [boot_drive]
    int 0x13
    pop es
    pop ds
    jc .snake_load_error
    jmp 0x0000:0x3000
.snake_load_error:
    mov si, msg_load_error
    call print_str
    jmp main_loop

cmd_clear_handler:
    mov ah, 0x06
    mov al, 0x00
    mov bh, [text_attr]         ; 清屏沿用当前颜色（color 设置的）
    mov cx, 0x0000
    mov dx, 0x184F
    int 0x10
    mov ah, 0x02
    mov bh, 0x00
    mov dx, 0x0000
    int 0x10
    jmp main_loop

cmd_help_handler:
    mov si, help_msg
    call print_str
    jmp main_loop

cmd_date_handler:
    mov ah, 0x04
    int 0x1A
    mov si, msg_date_prefix
    call print_str
    mov al, ch
    call print_bcd
    mov al, cl
    call print_bcd
    mov al, '-'
    call print_char
    mov al, dh
    call print_bcd
    mov al, '-'
    call print_char
    mov al, dl
    call print_bcd
    mov si, newline_msg
    call print_str
    jmp main_loop

cmd_time_handler:
    mov ah, 0x02
    int 0x1A
    mov si, msg_time_prefix
    call print_str
    mov al, ch
    call print_bcd
    mov al, ':'
    call print_char
    mov al, cl
    call print_bcd
    mov al, ':'
    call print_char
    mov al, dh
    call print_bcd
    mov si, newline_msg
    call print_str
    jmp main_loop

cmd_beep_handler:
    mov al, 0xB6
    out 0x43, al
    mov ax, 0x0533
    out 0x42, al
    mov al, ah
    out 0x42, al
    in al, 0x61
    or al, 0x03
    out 0x61, al
    mov cx, 0x004C
    mov dx, 0x4B40
    mov ah, 0x86
    int 0x15
    in al, 0x61
    and al, 0xFC
    out 0x61, al
    mov si, msg_beep
    call print_str
    jmp main_loop

cmd_echo_handler:
    ; 命令名已改为 4 字节 'echo'，这里跳过参数前的空格
    cmp byte [di], ' '
    jne .echo_arg
    inc di
.echo_arg:
    cmp byte [di], '-'
    jne .echo_regular
    cmp byte [di+1], 'n'
    jne .echo_regular
    add di, 2
    cmp byte [di], ' '
    jne .echo_no_space
    inc di
.echo_no_space:
    mov si, di
    call print_str
    jmp main_loop
.echo_regular:
    mov si, di
    call print_str
    mov si, newline_msg
    call print_str
    jmp main_loop

cmd_version_handler:
    mov si, version_msg
    call print_str
    jmp main_loop

cmd_echo_off_handler:
    mov byte [echo_flag], 0
    mov si, msg_echo_off
    call print_str
    jmp main_loop

cmd_echo_on_handler:
    mov byte [echo_flag], 1
    mov si, msg_echo_on
    call print_str
    jmp main_loop

cmd_shutdown_handler:
    mov al, 1                   ; 关机要求 user 及以上
    call check_level
    jnc .shutdown
    mov si, msg_denied
    call print_str
    jmp main_loop
.shutdown:
    mov si, msg_shutdown
    call print_str
    mov dx, 0x604
    mov ax, 0x2000
    out dx, ax
    cli
    hlt
    jmp cmd_shutdown_handler

cmd_reboot_handler:
    mov al, 1                   ; 重启要求 user 及以上
    call check_level
    jnc .reboot
    mov si, msg_denied
    call print_str
    jmp main_loop
.reboot:
    mov si, msg_reboot
    call print_str
    mov dx, 0xCF9
    mov al, 0x06
    out dx, al
    cli
    hlt
    jmp cmd_reboot_handler

; ============== 新增命令实现 ==============

; ---- 辅助：AX 十进制输出（0..65535）----
print_dec16:
    push ax
    push bx
    push cx
    push dx
    xor cx, cx
    mov bx, 10
.pd_div:
    xor dx, dx
    div bx
    push dx                     ; 余数入栈
    inc cx
    test ax, ax
    jnz .pd_div
.pd_out:
    pop ax
    add al, '0'
    call print_char
    loop .pd_out
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---- 辅助：AL 两位数定宽输出（前导 0）----
print_dec2:
    cmp al, 10
    jae .pd2_two
    push ax
    mov al, '0'
    call print_char
    pop ax
    add al, '0'
    jmp print_char
.pd2_two:
    mov ah, 0
    jmp print_dec16

; ---- 辅助：AL 十六进制字符转数值，非法置 CF=1 ----
hex_nibble:
    cmp al, '0'
    jb .hn_bad
    cmp al, '9'
    jbe .hn_digit
    cmp al, 'A'
    jb .hn_lower
    cmp al, 'F'
    jbe .hn_upper
.hn_lower:
    cmp al, 'a'
    jb .hn_bad
    cmp al, 'f'
    ja .hn_bad
    sub al, 'a' - 10
    clc
    ret
.hn_upper:
    sub al, 'A' - 10
    clc
    ret
.hn_digit:
    sub al, '0'
    clc
    ret
.hn_bad:
    stc
    ret

; ---- mem：常规内存（int 12h）+ 1MB 以上扩展内存（int 15h AH=88h）----
cmd_mem_handler:
    mov si, msg_mem_hdr
    call print_str
    int 0x12                    ; AX = 常规内存 KB
    call print_dec16
    mov ah, 0x88                ; AX = 扩展内存 KB
    int 0x15
    jc .mem_noext
    test ax, ax
    jz .mem_noext
    mov si, msg_mem_ext
    call print_str
    call print_dec16
    mov si, msg_kb
    call print_str
    jmp .mem_tail
.mem_noext:
    mov si, msg_mem_noext
    call print_str
.mem_tail:
    mov si, newline_msg
    call print_str
    jmp main_loop

; ---- uptime：BIOS tick（0x046C，18.2Hz）换算 时:分:秒 ----
cmd_uptime_handler:
    mov si, msg_uptime
    call print_str
    mov eax, [0x046C]
    sub eax, [boot_tick]        ; 扣除开机前 BIOS 已累计的 tick
    xor edx, edx
    mov ecx, 18                 ; tick -> 秒
    div ecx
    xor edx, edx
    mov ecx, 60
    div ecx                     ; EAX = 分, EDX = 秒
    mov [up_sec], dx
    xor edx, edx
    mov ecx, 60
    div ecx                     ; EAX = 时, EDX = 分
    mov [up_min], dx
    mov [up_hour], ax
    mov ax, [up_hour]
    call print_dec16
    mov al, ':'
    call print_char
    mov ax, [up_min]
    call print_dec2
    mov al, ':'
    call print_char
    mov ax, [up_sec]
    call print_dec2
    mov si, newline_msg
    call print_str
    jmp main_loop

; ---- sysinfo：CPUID 厂商串 + int 13h AH=08h 磁盘几何 ----
cmd_sysinfo_handler:
    mov si, msg_cpu
    call print_str
    pushfd                      ; CPUID 存在性检测（EFLAGS bit21 可翻转）
    pop eax
    mov ebx, eax
    xor eax, 0x00200000
    push eax
    popfd
    pushfd
    pop eax
    cmp eax, ebx
    je .si_nocpuid
    push ebx
    popfd
    xor eax, eax
    cpuid
    mov [cpuid_buf], ebx        ; 厂商串顺序：EBX, EDX, ECX
    mov byte [cpuid_buf + 4], 0
    mov si, cpuid_buf
    call print_str
    mov [cpuid_buf], edx
    mov byte [cpuid_buf + 4], 0
    mov si, cpuid_buf
    call print_str
    mov [cpuid_buf], ecx
    mov byte [cpuid_buf + 4], 0
    mov si, cpuid_buf
    call print_str
    jmp .si_disk
.si_nocpuid:
    push ebx
    popfd
    mov si, msg_cpu_unknown
    call print_str
.si_disk:
    mov si, msg_disk
    call print_str
    mov dl, [boot_drive]
    mov ah, 0x08
    xor di, di
    push es                     ; int 13h AH=08h 会改 ES:DI（回 DPT 指针），必须保护
    int 0x13                    ; CH/CL = 柱面+扇区，DH = 磁头数-1
    pop es
    jc .si_noDisk
    mov al, cl
    and al, 0x3F                ; 扇区/磁道
    mov [si_spt], al
    xor ax, ax
    mov al, dh
    inc ax
    mov [si_heads], ax
    xor ax, ax
    mov al, cl                  ; 柱面号 = CH | ((CL & 0xC0) << 2)
    and al, 0xC0
    mov ah, al
    xor al, al
    shr ax, 6
    shl ax, 8
    mov bl, ch
    xor bh, bh
    add ax, bx
    inc ax                      ; 返回的是最大柱面号，+1 才是柱面数
    mov [si_cyl], ax
    mov si, msg_si_c
    call print_str
    mov ax, [si_cyl]
    call print_dec16
    mov si, msg_si_h
    call print_str
    mov ax, [si_heads]
    call print_dec16
    mov si, msg_si_s
    call print_str
    mov ax, [si_spt]
    call print_dec16
    jmp .si_tail
.si_noDisk:
    mov si, msg_si_none
    call print_str
.si_tail:
    mov si, newline_msg
    call print_str
    jmp main_loop

; ---- color <bg><fg>：两位十六进制像 DOS；单个数字只改前景 ----
cmd_color_handler:
    cmp byte [di], ' '
    jne .color_usage
    inc di
    mov al, [di]
    call hex_nibble
    jc .color_bad
    mov bl, al
    inc di
    cmp byte [di], 0
    je .color_single
    mov al, [di]
    call hex_nibble
    jc .color_bad
    cmp byte [di + 1], 0        ; 多余字符直接报错，禁止脏参数
    jne .color_bad
    shl bl, 4
    or bl, al
    jmp .color_apply
.color_single:
    and bl, 0x0F                ; 只保留前景数字
    mov al, [text_attr]
    and al, 0xF0                ; 沿用原背景
    or bl, al
.color_apply:
    mov [text_attr], bl
    mov ah, 0x06                ; 整屏刷成新属性
    xor al, al
    mov bh, bl
    xor cx, cx
    mov dx, 0x184F
    int 0x10
    mov ah, 0x02
    xor bh, bh
    xor dx, dx
    int 0x10
    jmp main_loop
.color_usage:
    mov si, msg_color_usage
    call print_str
    jmp main_loop
.color_bad:
    mov si, msg_color_bad
    call print_str
    jmp main_loop

; ---- chkdsk：只读检查（卷魔数 + 目录项字段合法性）----
; DPFS 目录项布局（见 fs.asm:786-791）：
;   +0 .. +15 名字 / +16 类型(0=文件 0x10=目录) / +17 数据起始 LBA
;   +19 占用扇区数 / +21 父目录 ID
cmd_chkdsk_handler:
    mov si, msg_chk_hdr
    call print_str
    mov ax, 63                  ; 卷信息扇区
    mov bx, fs_sector
    call fs_read_lba
    jc .chk_io
    cmp word [fs_sector], 0x5044
    jne .chk_nomagic
    mov si, msg_chk_magic_ok
    call print_str
    mov ax, 64                  ; 目录区首扇区
    mov bx, fs_sector
    call fs_read_lba
    jc .chk_io
    xor bx, bx
    xor cx, cx                  ; 文件数
    xor dx, dx                  ; 目录数
.chk_loop:
    cmp bx, 512
    jae .chk_end
    cmp byte [fs_sector + bx], 0
    je .chk_end
    cmp byte [fs_sector + bx + 16], 0x10
    je .chk_dir
    cmp byte [fs_sector + bx + 16], 0
    jne .chk_badtype
    mov ax, [fs_sector + bx + 19]   ; 占用扇区数
    test ax, ax
    jz .chk_file_count              ; 空文件尚未分配数据区，跳过地址检查
    mov si, ax
    mov ax, [fs_sector + bx + 17]   ; 数据起始 LBA
    cmp ax, 192                     ; 数据区下界
    jb .chk_badlba
    add ax, si                      ; 末扇区不得越过快照区
    cmp ax, 2828
    ja .chk_badlba
.chk_file_count:
    inc cx
    jmp .chk_next
.chk_dir:
    inc dx
.chk_next:
    add bx, 32
    jmp .chk_loop
.chk_end:
    mov [chk_files], cx
    mov [chk_dirs], dx
    mov si, msg_chk_files
    call print_str
    mov ax, [chk_files]
    call print_dec16
    mov si, msg_chk_dirs
    call print_str
    mov ax, [chk_dirs]
    call print_dec16
    mov si, msg_chk_ok
    call print_str
    jmp main_loop
.chk_nomagic:
    mov si, msg_chk_nomagic
    call print_str
    jmp .chk_tail
.chk_badtype:
    mov si, msg_chk_badtype
    call print_str
    jmp .chk_tail
.chk_badlba:
    mov si, msg_chk_badlba
    call print_str
    jmp .chk_tail
.chk_io:
    mov si, msg_chk_io
    call print_str
.chk_tail:
    mov si, newline_msg
    call print_str
    jmp main_loop

; ============== A:\DeePoint 系统目录种子 ==============
; 幂等：根目录里已有 DeePoint 目录就直接返回，没有就建目录 + 3 个系统文件。
; 目录项布局：+0..15 名字 / +16 类型 / +17 数据 LBA / +19 扇区数 / +21 父目录 ID
; 子目录 ID = 全局目录项序号 + 1（与 fs.asm 的 fs_cd_resolve 一致）。
sys_seed:
    xor ax, ax
    mov ds, ax
    mov es, ax                  ; 后面有 rep cmpsb / rep stosw，DS:ES 都必须是 0
    mov ax, 64
    mov bx, fs_sector
    call fs_read_lba
    jc .sd_done
    xor bx, bx
.sd_scan:
    cmp bx, 512
    jae .sd_make
    cmp byte [fs_sector + bx], 0
    je .sd_next
    cmp byte [fs_sector + bx + 16], 0x10
    jne .sd_next
    cmp word [fs_sector + bx + 21], 0
    jne .sd_next
    push bx
    mov si, sys_dname
    mov di, fs_sector
    add di, bx
    mov cx, 16
    repe cmpsb
    pop bx
    je .sd_done                 ; 已存在，直接走
.sd_next:
    add bx, 32
    jmp .sd_scan

.sd_make:
    call fs_find_free           ; BX = 槽偏移, DX = 扇区索引, fs_sector 已加载
    jc .sd_done
    mov si, sys_dname
    mov di, fs_sector
    add di, bx
    mov cx, 16
    rep movsb
    mov di, fs_sector
    add di, bx
    mov byte [di + 16], 0x10
    mov word [di + 17], 0
    mov word [di + 19], 0
    mov word [di + 21], 0
    mov ax, bx
    shr ax, 5
    shl dx, 4                   ; 扇区索引 * 16
    add ax, dx
    inc ax
    mov [sys_id], ax
    mov ax, 64
    mov bx, fs_sector
    call fs_write_lba
    jc .sd_done

    mov si, sys_files
.sd_file:
    cmp si, sys_file_end
    jae .sd_done
    mov [sys_ent], si
    call fs_allocate_data_lba   ; AX = 分配到的数据 LBA
    jc .sd_done
    mov [sys_lba], ax
    mov di, fs_sector           ; 清 512 字节缓冲
    mov cx, 256
    xor ax, ax
    rep stosw
    mov si, [sys_ent]
    mov si, [si + 2]            ; 内容指针
    mov di, fs_sector
.sd_copy:
    lodsb
    test al, al
    jz .sd_copied
    stosb
    jmp .sd_copy
.sd_copied:
    mov ax, [sys_lba]
    mov bx, fs_sector
    call fs_write_lba
    jc .sd_done
    call fs_find_free
    jc .sd_done
    mov si, [sys_ent]
    mov si, [si]                ; 名字指针
    mov di, fs_sector
    add di, bx
    mov cx, 16
    rep movsb
    mov di, fs_sector
    add di, bx
    mov byte [di + 16], 0
    mov ax, [sys_lba]
    mov [di + 17], ax
    mov word [di + 19], 1
    mov ax, [sys_id]
    mov [di + 21], ax
    mov ax, 64
    add ax, dx
    mov bx, fs_sector
    call fs_write_lba
    jc .sd_done
    mov si, [sys_ent]
    add si, 4
    jmp .sd_file

.sd_done:
    ret