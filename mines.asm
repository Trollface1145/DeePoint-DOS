; ============================================================
;  DeePoint Minesweeper (text mode, 9x9, 10 mines)
;  Loaded at 0x3000 by the kernel.  Q quits back to the shell.
;  All screen output goes through int 10h (no raw VRAM maths).
; ============================================================
BITS 16
ORG 0x3000

GW        equ 9
GH        equ 9
MINE_N    equ 10
GRID_X    equ 2
GRID_Y    equ 3
ROW_MSGS  equ 1
ROW_HELP  equ 14

mines_start:
    cli
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    mov sp, 0x7C00
    sti
    cld
    mov ax, 0x0003
    int 0x10
    mov ah, 0x01                ; hide the hardware cursor
    mov cx, 0x2607
    int 0x10
    call new_game

.play:
    call draw_board
    call draw_status
.key:
    xor ax, ax
    int 0x16
    test al, al
    jz .key
    cmp al, 'q'
    je .quit
    cmp al, 'Q'
    je .quit
    cmp al, 'w'
    je .up
    cmp al, 'W'
    je .up
    cmp al, 's'
    je .down
    cmp al, 'S'
    je .down
    cmp al, 'a'
    je .left
    cmp al, 'A'
    je .left
    cmp al, 'd'
    je .right
    cmp al, 'D'
    je .right
    cmp al, ' '
    je .dig
    cmp al, 'f'
    je .flag
    cmp al, 'F'
    je .flag
    jmp .key
.up:
    cmp byte [cur_y], 0
    je .play
    dec byte [cur_y]
    jmp .play
.down:
    cmp byte [cur_y], GH - 1
    je .play
    inc byte [cur_y]
    jmp .play
.left:
    cmp byte [cur_x], 0
    je .play
    dec byte [cur_x]
    jmp .play
.right:
    cmp byte [cur_x], GW - 1
    je .play
    inc byte [cur_x]
    jmp .play
.dig:
    call cell_index
    movzx bx, al
    call do_dig
    cmp byte [game_over], 0
    jne .over
    cmp byte [win_flag], 0
    jne .win
    jmp .play
.flag:
    call cell_index
    movzx bx, al
    cmp byte [opened + bx], 1
    je .play
    xor byte [flag + bx], 1
    cmp byte [flag + bx], 1
    jne .unflag
    inc byte [flag_cnt]
    jmp .play
.unflag:
    dec byte [flag_cnt]
    jmp .play
.over:
    call draw_board
    call draw_status
    mov si, msg_boom
    mov dh, 12
    mov dl, GRID_X
    call puts_xy
    call wait_key
    jmp .quit
.win:
    call draw_board
    call draw_status
    mov si, msg_win
    mov dh, 12
    mov dl, GRID_X
    call puts_xy
    call wait_key
.quit:
    jmp 0x0000:0x7E00

; ------------------------------------------------------------
new_game:
    pusha
    mov byte [game_over], 0
    mov byte [win_flag], 0
    mov byte [first_dig], 1
    mov byte [cur_x], 4
    mov byte [cur_y], 4
    mov byte [flag_cnt], 0
    mov di, mine
    mov cx, GW*GH
    xor al, al
    rep stosb
    mov di, opened
    mov cx, GW*GH
    xor al, al
    rep stosb
    mov di, flag
    mov cx, GW*GH
    xor al, al
    rep stosb
    mov ah, 0
    int 0x1A
    mov [seed], dx
    mov cx, MINE_N
.place:
    call rnd
    xor dx, dx
    mov bx, GW*GH
    div bx
    mov bx, dx
    cmp byte [mine + bx], 1
    je .place
    mov byte [mine + bx], 1
    loop .place
    xor bx, bx
.calc:
    cmp bx, GW*GH
    jae .done
    push bx
    call count_adj
    pop bx
    mov [adj + bx], al
    inc bx
    jmp .calc
.done:
    popa
    ret

; -> AX pseudo random
rnd:
    mov ax, [seed]
    mov dx, 25173
    mul dx
    add ax, 13849
    mov [seed], ax
    ret

; BX = index -> AL = neighbouring mines
count_adj:
    push bx
    push cx
    push dx
    push si
    mov ax, bx
    xor dx, dx
    mov cx, GW
    div cx
    mov [ca_y], al
    mov [ca_x], dl
    xor cx, cx
    mov byte [ca_dy], 0xFF
.dy:
    cmp byte [ca_dy], 1
    jg .fin
    mov byte [ca_dx], 0xFF
.dx:
    cmp byte [ca_dx], 1
    jg .nextdy
    cmp byte [ca_dy], 0
    jne .chk
    cmp byte [ca_dx], 0
    je .nextdx
.chk:
    mov al, [ca_y]
    add al, [ca_dy]
    js .nextdx
    cmp al, GH
    jae .nextdx
    mov [ca_ty], al
    mov bl, [ca_x]
    add bl, [ca_dx]
    js .nextdx
    cmp bl, GW
    jae .nextdx
    mov [ca_tx], bl
    mov al, [ca_ty]
    mov ah, GW
    mul ah
    xor ah, ah
    add al, [ca_tx]
    mov bx, ax
    cmp byte [mine + bx], 1
    jne .nextdx
    inc cx
.nextdx:
    inc byte [ca_dx]
    jmp .dx
.nextdy:
    inc byte [ca_dy]
    jmp .dy
.fin:
    mov ax, cx
    pop si
    pop dx
    pop cx
    pop bx
    ret

; -> AL = cur_y*9 + cur_x
cell_index:
    mov al, [cur_y]
    mov ah, GW
    mul ah
    add al, [cur_x]
    ret

; BX = cell the player digs
do_dig:
    pusha
    cmp byte [flag + bx], 1
    je .ret
    cmp byte [opened + bx], 1
    je .ret
    cmp byte [first_dig], 0
    je .go
    mov byte [first_dig], 0
    cmp byte [mine + bx], 1
    jne .go
    push bx
    call move_mine
    pop bx
.go:
    cmp byte [mine + bx], 1
    jne .open
    mov byte [game_over], 1
    call reveal_all
    jmp .ret
.open:
    call flood
    call check_win
.ret:
    popa
    ret

; BX = mined cell : move that mine to the first free cell
move_mine:
    pusha
    mov byte [mine + bx], 0
    xor bx, bx
.find:
    cmp bx, GW*GH
    jae .done
    cmp byte [mine + bx], 0
    jne .next
    mov byte [mine + bx], 1
    jmp .done
.next:
    inc bx
    jmp .find
.done:
    xor bx, bx
.calc:
    cmp bx, GW*GH
    jae .out
    push bx
    call count_adj
    pop bx
    mov [adj + bx], al
    inc bx
    jmp .calc
.out:
    popa
    ret

; BX = start cell : open it and the connected blanks
flood:
    pusha
    mov word [q_head], 0
    mov word [q_tail], 0
    cmp byte [opened + bx], 1
    je .done
    mov byte [opened + bx], 1
    mov byte [flag + bx], 0
    cmp byte [adj + bx], 0
    jne .done
    mov si, [q_tail]
    mov [queue + si], bl
    inc word [q_tail]
.loop:
    mov ax, [q_head]
    cmp ax, [q_tail]
    jae .done
    mov si, ax
    movzx bx, byte [queue + si]
    inc word [q_head]
    call enq_neighbors
    jmp .loop
.done:
    popa
    ret

; BX = cell : mark the 8 neighbours, queue the blank ones
enq_neighbors:
    pusha
    mov ax, bx
    xor dx, dx
    mov cx, GW
    div cx
    mov [ca_y], al
    mov [ca_x], dl
    mov byte [ca_dy], 0xFF
.dy:
    cmp byte [ca_dy], 1
    jg .fin
    mov byte [ca_dx], 0xFF
.dx:
    cmp byte [ca_dx], 1
    jg .nextdy
    cmp byte [ca_dy], 0
    jne .chk
    cmp byte [ca_dx], 0
    je .nextdx
.chk:
    mov al, [ca_y]
    add al, [ca_dy]
    js .nextdx
    cmp al, GH
    jae .nextdx
    mov [ca_ty], al
    mov bl, [ca_x]
    add bl, [ca_dx]
    js .nextdx
    cmp bl, GW
    jae .nextdx
    mov [ca_tx], bl
    mov al, [ca_ty]
    mov ah, GW
    mul ah
    xor ah, ah
    add al, [ca_tx]
    movzx bx, al
    cmp byte [opened + bx], 1
    je .nextdx
    cmp byte [flag + bx], 1
    je .nextdx
    mov byte [opened + bx], 1
    cmp byte [adj + bx], 0
    jne .nextdx
    mov si, [q_tail]
    cmp si, 200
    jae .nextdx
    mov [queue + si], bl
    inc word [q_tail]
.nextdx:
    inc byte [ca_dx]
    jmp .dx
.nextdy:
    inc byte [ca_dy]
    jmp .dy
.fin:
    popa
    ret

reveal_all:
    pusha
    xor bx, bx
.l:
    cmp bx, GW*GH
    jae .out
    cmp byte [mine + bx], 1
    jne .next
    mov byte [opened + bx], 1
.next:
    inc bx
    jmp .l
.out:
    popa
    ret

check_win:
    pusha
    xor bx, bx
.l:
    cmp bx, GW*GH
    jae .win
    cmp byte [mine + bx], 1
    je .next
    cmp byte [opened + bx], 1
    je .next
    jmp .out
.next:
    inc bx
    jmp .l
.win:
    mov byte [win_flag], 1
.out:
    popa
    ret

; ------------------------------------------------------------
; screen helpers (all via int 10h)
; ------------------------------------------------------------
set_cursor:                     ; DH = row, DL = col
    mov ah, 0x02
    mov bh, 0
    int 0x10
    ret

putc_at:                        ; AL = char, BL = attr, DH = row, DL = col
    push ax
    push bx
    push cx
    push dx
    mov [pc_ch], al
    mov [pc_at], bl
    mov [pc_row], dh
    mov [pc_col], dl
    mov bh, 0
    mov dh, [pc_row]
    mov dl, [pc_col]
    mov ah, 0x02
    int 0x10
    mov al, [pc_ch]
    mov bl, [pc_at]
    mov bh, 0
    mov cx, 1
    mov ah, 0x09
    int 0x10
    pop dx
    pop cx
    pop bx
    pop ax
    ret

puts_xy:                        ; SI = NUL string, DH = row, DL = col
    pusha
.l:
    lodsb
    test al, al
    jz .done
    mov bl, 0x07
    call putc_at
    inc dl
    jmp .l
.done:
    popa
    ret

draw_board:
    pusha
    ; ---- blank the 9 x 27 playfield ----
    xor si, si
.clr:
    cmp si, GH
    jae .cells
    mov ax, si
    add al, GRID_Y
    mov dh, al
    mov dl, GRID_X
    call set_cursor
    mov bx, 0x0007
    mov cx, GW*3
    mov ax, 0x0920
    int 0x10
    inc si
    jmp .clr
.cells:
    xor si, si
.l:
    cmp si, GW*GH
    jae .out
    mov ax, si
    xor dx, dx
    mov cx, GW
    div cx
    mov [d_y], al
    mov [d_x], dl
    mov bx, si
    call cell_char             ; -> AL char, AH attr
    mov [d_ch], al
    mov [d_at], ah
    mov al, [d_y]
    add al, GRID_Y
    mov dh, al
    mov al, [d_x]
    mov ah, 3
    mul ah
    add al, GRID_X + 1
    mov dl, al
    mov al, [d_ch]
    mov bl, [d_at]
    call putc_at
    inc si
    jmp .l
.out:
    popa
    ret

; BX = cell -> AL = char, AH = attr
cell_char:
    mov al, '#'
    mov ah, 0x07
    cmp byte [opened + bx], 1
    je .op
    cmp byte [flag + bx], 1
    jne .cur
    mov al, 'F'
    mov ah, 0x0C
    jmp .cur
.op:
    cmp byte [mine + bx], 1
    jne .num
    mov al, '*'
    mov ah, 0x0C
    jmp .cur
.num:
    mov al, [adj + bx]
    test al, al
    jz .blank
    add al, '0'
    mov ah, 0x0F
    jmp .cur
.blank:
    mov al, ' '
    mov ah, 0x0F
.cur:
    mov [tmp_ch], al
    mov al, [cur_y]
    cmp al, [d_y]
    jne .done
    mov al, [cur_x]
    cmp al, [d_x]
    jne .done
    xor ah, 0x70
.done:
    mov al, [tmp_ch]
    ret

draw_status:
    pusha
    mov si, msg_title
    mov dh, 0
    mov dl, 0
    call puts_xy
    mov si, msg_mines
    mov dh, ROW_MSGS
    mov dl, 0
    call puts_xy
    mov al, [flag_cnt]
    xor ah, ah
    mov bl, 10
    div bl
    mov [pd_a], al
    mov [pd_b], ah
    mov al, [pd_a]
    add al, '0'
    mov dh, ROW_MSGS
    mov dl, 19
    mov bl, 0x07
    call putc_at
    mov al, [pd_b]
    add al, '0'
    mov dh, ROW_MSGS
    mov dl, 20
    mov bl, 0x07
    call putc_at
    mov si, msg_flags
    mov dh, ROW_MSGS
    mov dl, 21
    call puts_xy
    mov si, msg_help
    mov dh, ROW_HELP
    mov dl, GRID_X
    call puts_xy
    popa
    ret

wait_key:
    xor ax, ax
    int 0x16
    ret

; ------------------------------------------------------------
msg_title   db "=== DeePoint Minesweeper ===", 0
msg_mines   db "Mines: 10   Flags: ", 0
msg_flags   db "   (Q = quit)", 0
msg_help    db "WASD move  Space dig  F flag", 0
msg_boom    db "*** BOOM - mine hit. Press any key. ***", 0
msg_win     db "*** Cleared! Press any key. ***", 0

cur_x       db 4
cur_y       db 4
game_over   db 0
win_flag    db 0
first_dig   db 1
flag_cnt    db 0
seed        dw 0
q_head      dw 0
q_tail      dw 0
ca_x        db 0
ca_y        db 0
ca_dx       db 0
ca_dy       db 0
ca_tx       db 0
ca_ty       db 0
d_x         db 0
d_y         db 0
d_ch        db 0
d_at        db 0
tmp_ch      db 0
pd_a        db 0
pd_b        db 0
pc_ch       db 0
pc_at       db 0
pc_row      db 0
pc_col      db 0
mine        times GW*GH db 0
opened      times GW*GH db 0
flag        times GW*GH db 0
adj         times GW*GH db 0
queue       times 210 db 0
