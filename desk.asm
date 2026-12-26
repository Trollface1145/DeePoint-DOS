; ============================================================
; desk.asm - DeePoint Desktop  (G1: VGA 13h shell)
;   module loaded by mod.asm at segment 0x1000
;   layout: 8x16 font | dotted desktop | icon grid | status bar | soft cursor
;   keys: arrows move pointer, Space = hit test, Esc = back to shell
; ============================================================
BITS 16
ORG 0

%include "modapi.inc"

times 64 db 0                       ; API table slot (injected by mod_load)

desk_mod_entry:
    mov ax, cs
    mov ds, ax
    mov es, ax
    jmp desk_main

; ------------------------------------------------------------
VGA_SEG     equ 0xA000
SCR_W       equ 320
SCR_H       equ 200

; ---- Win98 palette (DAC indices, each RGB must stay <= 63) ----
C_BLACK     equ 0               ; 0,0,0        black / borders
C_TEAL      equ 1               ; 0,32,32      desktop  #008080
C_FACE      equ 2               ; 48,48,48     button face #C0C0C0
C_HI        equ 3               ; 63,63,63     highlight #FFFFFF
C_SHADOW    equ 4               ; 32,32,32     shadow #808080
C_NAVY      equ 5               ; 0,0,32       title / selection #000080
C_BLUE      equ 6               ; 0,0,50
C_YELLOW    equ 7               ; 63,63,0
C_DKYELLOW  equ 8               ; 34,34,0
C_GREEN     equ 9               ; 0,42,0
C_RED       equ 10              ; 44,0,0
C_CYAN      equ 11              ; 0,42,42
C_SKY       equ 12              ; 14,40,60
C_LTGRAY    equ 13              ; 56,56,56
C_DKGRAY    equ 14              ; 16,16,16
C_WHITE     equ 15              ; 63,63,63

PAL_N       equ 16
BAR_Y       equ 176             ; taskbar 176..200
MENU_X      equ 2
MENU_Y      equ 88
MENU_W      equ 118
MENU_H      equ 86
MENU_N      equ 5

; ------------------------------------------------------------
desk_main:
    pusha
    push es
    mov ax, cs
    mov es, ax
    mov di, win_id
    xor ax, ax
    mov cx, WIN_N*3                 ; win_id / win_x / win_y
    rep stosw
    pop es
    popa
    mov ax, 0x0013                  ; VGA 320x200x256
    int 0x10
    call pal_load
    call ms_init                    ; PS/2 mouse: failure leaves ms_ok=0
    call desk_draw_all
    mov word [cur_x], 120
    mov word [cur_y], 24
    call mcur_show

.main:
    sti
    cmp byte [desk_exit], 0
    jne .quit
    call ms_poll
    mov ah, 0x01                    ; key pending?
    int 0x16
    jz .main

    mov ah, 0x00
    int 0x16                        ; AL = ascii, AH = scan
    test al, al
    jz .ext

    cmp al, 0x1B                    ; Esc
    je .quit
    cmp al, 0x20                    ; Space: click at cursor
    je .click
    cmp al, 0x0D                    ; Enter: same as click
    je .click
    cmp byte [win_focus], 1         ; Notes focused -> type
    jne .main
    call note_input
    jmp .main

.ext:
    cmp ah, 0x01                    ; Esc scan
    je .quit
    cmp ah, 0x48                    ; Up
    je .k_up
    cmp ah, 0x50                    ; Down
    je .k_down
    cmp ah, 0x4B                    ; Left
    je .k_left
    cmp ah, 0x4D                    ; Right
    je .k_right
    jmp .main

.k_up:
    mov ax, 0
    mov bx, -4
    call shift_boost
    call cursor_move
    jmp .main
.k_down:
    mov ax, 0
    mov bx, 4
    call shift_boost
    call cursor_move
    jmp .main
.k_left:
    mov ax, -4
    mov bx, 0
    call shift_boost
    call cursor_move
    jmp .main
.k_right:
    mov ax, 4
    mov bx, 0
    call shift_boost
    call cursor_move
    jmp .main

.click:
    call desk_click
    jmp .main

.quit:
    call mcur_hide
    call ms_shutdown                ; stop mouse reporting + restore PIC/keyboard
    mov ax, 0x0003                  ; back to text 80x25
    int 0x10
    xor ax, ax
    mov ds, ax
    mov es, ax
    retf

; ------------------------------------------------------------
; Shift held -> 4x cursor step (16 px instead of 4)
; ------------------------------------------------------------
shift_boost:
    push ax
    push bx
    mov ah, 0x02                    ; int 16h AH=02 -> AL = shift flags
    int 0x16
    mov [shf_tmp], al
    pop bx
    pop ax
    test byte [shf_tmp], 0x03       ; left or right shift
    jz .no
    shl ax, 1
    shl ax, 1
    shl bx, 1
    shl bx, 1
.no:
    ret

; ------------------------------------------------------------
; PS/2 mouse over the 8042 controller (polled, no IRQ12)
;   keyboard IRQ1 stays enabled -> BIOS ISR keeps draining key bytes,
;   so we only read 0x60 when status bit5 says the byte came from AUX.
; ------------------------------------------------------------
MS_DATA     equ 0x60
MS_STAT     equ 0x64

ms_wait_in:                         ; wait IBF clear; CF=1 on timeout
    push cx
    push dx
    mov dx, 8
.outer:
    mov cx, 0xFFFF
.w:
    in al, MS_STAT
    test al, 0x02
    jz .ok
    loop .w
    dec dx
    jnz .outer
    stc
    pop dx
    pop cx
    ret
.ok:
    clc
    pop dx
    pop cx
    ret

ms_cmd:                             ; AL -> 0x64
    push ax
    call ms_wait_in
    jc .x
    pop ax
    out MS_STAT, al
    ret
.x:
    pop ax
    ret

ms_wdata:                           ; AL -> 0x60
    push ax
    call ms_wait_in
    jc .x
    pop ax
    out MS_DATA, al
    ret
.x:
    pop ax
    ret

ms_read:                            ; AL <- 0x60, waits OBF; CF=1 timeout
    push cx
    push dx
    mov dx, 8
.outer:
    mov cx, 0xFFFF
.w:
    in al, MS_STAT
    test al, 0x01
    jnz .got
    loop .w
    dec dx
    jnz .outer
    stc
    pop dx
    pop cx
    ret
.got:
    in al, MS_DATA
    clc
    pop dx
    pop cx
    ret

ms_flush:                           ; drop stale output bytes
    pusha
    mov cx, 16
.l:
    in al, MS_STAT
    test al, 0x01
    jz .out
    in al, MS_DATA
    loop .l
.out:
    popa
    ret

ms_to_aux:                          ; AL = byte for the mouse
    push ax
    mov al, 0xD4                    ; next 0x60 write goes to aux port
    call ms_cmd
    pop ax
    call ms_wdata
    ret

ms_delay:                           ; crude ~2-4 ms busy wait
    push cx
    push dx
    mov dx, 0x20
.o:
    mov cx, 0xFFFF
.i:
    loop .i
    dec dx
    jnz .o
    pop dx
    pop cx
    ret

ms_init:
    pusha
    mov byte [ms_ok], 0
    call ms_flush

    in al, MS_STAT
    mov [ms_dbg], al                ; 0: status at entry

    in al, 0xA1                     ; mask IRQ12 so SeaBIOS' mouse
    mov [ms_imr], al                ;    handler cannot eat our packets
    or  al, 0x10
    out 0xA1, al

    mov al, 0xA8                    ; enable auxiliary (mouse) port
    call ms_cmd
    call ms_delay
    in al, MS_STAT
    mov [ms_dbg+1], al              ; 1: status after 0xA8 + delay

    mov al, 0xD4                    ; next 0x60 byte -> mouse
    call ms_cmd
    mov al, 0xF4                    ; enable data reporting
    call ms_wdata
    call ms_delay
    in al, MS_STAT
    mov [ms_dbg+2], al              ; 2: status after F4 + delay
    call ms_read
    jc .done
    mov [ms_dbg+3], al              ; 3: ack from F4
    cmp al, 0xFA
    jne .done
    mov byte [ms_ok], 1
.done:
    popa
    ret

ms_poll:                            ; pull pending mouse bytes
    cmp byte [ms_ok], 0
    je .out
    mov cx, 8
.lp:
    in al, MS_STAT
    test al, 0x01                   ; OBF?
    jz .out
    test al, 0x20                   ; bit5 set = AUX (mouse)
    jz .out                         ; key byte: leave it for BIOS IRQ1
    in al, MS_DATA
    call ms_byte
    dec cx
    jnz .lp
.out:
    ret

ms_byte:                            ; AL = one packet byte
    pusha
    mov bl, [ms_cyc]
    test bl, bl
    jne .not0
    test al, 0x08                   ; byte0 must carry bit3, else resync
    jz .out
    mov [ms_b0], al
    mov byte [ms_cyc], 1
    jmp .out
.not0:
    cmp bl, 1
    jne .last
    mov [ms_b1], al
    mov byte [ms_cyc], 2
    jmp .out
.last:
    mov [ms_b2], al
    mov byte [ms_cyc], 0
    call ms_apply
.out:
    popa
    ret

ms_apply:
    pusha
    mov al, [ms_b0]
    test al, 0xC0                   ; x/y overflow: drop the packet
    jnz .out
    movzx bx, byte [ms_b1]
    test al, 0x10
    jz .sx
    sub bx, 0x100
.sx:
    movzx cx, byte [ms_b2]
    test al, 0x20
    jz .sy
    sub cx, 0x100
.sy:
    neg cx                          ; PS/2 +dy = up, screen +y = down
    mov ax, bx
    mov bx, cx
    call cursor_move

    mov al, [ms_b0]                 ; left button
    and al, 0x01
    mov ah, [ms_btn]
    mov [ms_btn], al
    test al, al
    jz .release
    test ah, ah
    jnz .out
    call desk_click                 ; press edge
    jmp .out
.release:
    mov byte [win_drag], 0xFF       ; drop any window drag
.out:
    popa
    ret

; ------------------------------------------------------------
; ------------------------------------------------------------
; ms_shutdown : leave the machine in a state where BIOS keyboard
;               works again.  A reporting mouse keeps pushing bytes
;               into the 8042 output buffer; SeaBIOS' IRQ1 handler
;               then eats them as scan codes -> dead keyboard.
;   1) F5 = disable data reporting
;   2) drop stale bytes
;   3) restore slave PIC mask (IRQ12)
;   4) drain BIOS keyboard buffer
; ------------------------------------------------------------
ms_shutdown:
    pusha
    cmp byte [ms_ok], 0
    je .flush
    mov al, 0xF5                    ; disable data reporting
    call ms_to_aux
    call ms_read                    ; eat ACK (ignore timeout)
.flush:
    call ms_flush
    mov al, [ms_imr]                ; restore slave PIC mask
    out 0xA1, al
    mov cx, 64                      ; drop keys queued while in graphics
.kb:
    mov ah, 0x01
    int 0x16
    jz .done
    mov ah, 0x00
    int 0x16
    loop .kb
.done:
    popa
    ret

; ------------------------------------------------------------
; palette (DAC 0..15)
; ------------------------------------------------------------
pal_load:
    pusha
    mov dx, 0x3C8
    xor al, al
    out dx, al
    inc dx                          ; 0x3C9
    mov si, pal_data
    mov cx, PAL_N * 3
.pl:
    lodsb
    out dx, al
    loop .pl
    popa
    ret

pal_data:
    db  0, 0, 0                     ; 0  black
    db  0,32,32                     ; 1  desktop teal   #008080
    db 48,48,48                     ; 2  button face    #C0C0C0
    db 63,63,63                     ; 3  highlight      #FFFFFF
    db 32,32,32                     ; 4  shadow         #808080
    db  0, 0,32                     ; 5  navy           #000080
    db  0, 0,50                     ; 6  blue
    db 63,63, 0                     ; 7  yellow
    db 34,34, 0                     ; 8  dark yellow
    db  0,42, 0                     ; 9  green
    db 44, 0, 0                     ; 10 red
    db  0,42,42                     ; 11 cyan
    db 14,40,60                     ; 12 sky blue
    db 56,56,56                     ; 13 light gray
    db 16,16,16                     ; 14 dark gray
    db 63,63,63                     ; 15 white

; ------------------------------------------------------------
; fill_rect : [fr_x] [fr_y] [fr_w] [fr_h] [fr_c]
; ------------------------------------------------------------
fill_rect:
    pusha
    push es
    mov ax, VGA_SEG
    mov es, ax
    mov ax, [fr_y]
    mov di, ax
    shl di, 6                       ; y*64
    mov bx, ax
    shl bx, 8                       ; y*256
    add di, bx                      ; y*320
    add di, [fr_x]
    mov bl, [fr_c]
    mov bh, [fr_h]
    test bh, bh
    jz .done
.row:
    push di
    mov cx, [fr_w]
    mov al, bl
    mov ah, bl
    mov dx, cx
    shr cx, 1
    rep stosw
    test dl, 1
    jz .next
    stosb
.next:
    pop di
    add di, SCR_W
    dec bh
    jnz .row
.done:
    pop es
    popa
    ret

; ------------------------------------------------------------
; draw_char : AL=char  [dc_x] [dc_y] [dc_c]
; ------------------------------------------------------------
draw_char:
    pusha
    push es
    mov bl, al
    sub bl, 0x20
    cmp bl, 95
    jae .done
    movzx ax, bl
    shl ax, 4
    mov si, font8x16
    add si, ax
    mov ax, VGA_SEG
    mov es, ax
    mov ax, [dc_y]
    mov di, ax
    shl di, 6
    mov bx, ax
    shl bx, 8
    add di, bx
    add di, [dc_x]
    mov bl, [dc_c]
    mov cx, 16
.row:
    mov al, [si]
    inc si
    mov ah, 8
.bit:
    test al, 0x80
    jz .skip
    mov [es:di], bl
.skip:
    shl al, 1
    inc di
    dec ah
    jnz .bit
    sub di, 8
    add di, SCR_W
    dec cx
    jnz .row
.done:
    pop es
    popa
    ret

; ------------------------------------------------------------
; draw_str : SI=str  DX=x  CX=y  AL=color
; ------------------------------------------------------------
draw_str:
    pusha
    mov [ds_col], al
    mov [ds_yy], cx
.lp:
    mov al, [si]
    inc si
    test al, al
    jz .out
    mov [dc_x], dx
    push ax
    mov ax, [ds_yy]
    mov [dc_y], ax
    mov al, [ds_col]
    mov [dc_c], al
    pop ax
    call draw_char
    add dx, 8
    jmp .lp
.out:
    popa
    ret

; ------------------------------------------------------------
; desk background : flat Win98 teal
; ------------------------------------------------------------
desk_bg:
    pusha
    push es
    mov ax, VGA_SEG
    mov es, ax
    xor di, di
    mov al, C_TEAL
    mov ah, al
    mov cx, BAR_Y * 160
    rep stosw
    pop es
    popa
    ret

; ------------------------------------------------------------
; box3d : [b3_x] [b3_y] [b3_w] [b3_h]  AL=0 raised / 1 sunken
; ------------------------------------------------------------
box3d:
    pusha
    mov [b3_s], al

    mov ax, [b3_x]                  ; ---- top edge ----
    mov [fr_x], ax
    mov ax, [b3_y]
    mov [fr_y], ax
    mov ax, [b3_w]
    mov [fr_w], ax
    mov word [fr_h], 1
    mov al, C_HI
    cmp byte [b3_s], 0
    je .top
    mov al, C_SHADOW
.top:
    mov [fr_c], al
    call fill_rect

    mov ax, [b3_x]                  ; ---- left edge ----
    mov [fr_x], ax
    mov ax, [b3_y]
    mov [fr_y], ax
    mov word [fr_w], 1
    mov ax, [b3_h]
    mov [fr_h], ax
    mov al, C_HI
    cmp byte [b3_s], 0
    je .left
    mov al, C_SHADOW
.left:
    mov [fr_c], al
    call fill_rect

    mov ax, [b3_x]                  ; ---- bottom edge ----
    mov [fr_x], ax
    mov ax, [b3_y]
    add ax, [b3_h]
    dec ax
    mov [fr_y], ax
    mov ax, [b3_w]
    mov [fr_w], ax
    mov word [fr_h], 1
    mov al, C_SHADOW
    cmp byte [b3_s], 0
    je .bot
    mov al, C_HI
.bot:
    mov [fr_c], al
    call fill_rect

    mov ax, [b3_x]                  ; ---- right edge ----
    add ax, [b3_w]
    dec ax
    mov [fr_x], ax
    mov ax, [b3_y]
    mov [fr_y], ax
    mov word [fr_w], 1
    mov ax, [b3_h]
    mov [fr_h], ax
    mov al, C_SHADOW
    cmp byte [b3_s], 0
    je .right
    mov al, C_HI
.right:
    mov [fr_c], al
    call fill_rect
    popa
    ret

; ------------------------------------------------------------
; str_len : SI=str -> CX=length (SI is advanced, pass a copy)
; ------------------------------------------------------------
str_len:
    push ax
    push si
    xor cx, cx
.l:
    lodsb
    test al, al
    jz .out
    inc cx
    jmp .l
.out:
    pop si
    pop ax
    ret

; ------------------------------------------------------------
; icon_art : paint the 32x32 picture of [ic_kind] at [ic_x]:[ic_y]
;            records: dx,dy,w,h,colour  (colour 0xFF = end)
; ------------------------------------------------------------
icon_art:
    pusha
    mov ax, [ic_kind]
    shl ax, 1
    mov si, art_tab
    add si, ax
    mov si, [si]
.lp:
    mov al, [si]                    ; record terminator = 0xFF in dx
    cmp al, 0xFF
    je .out
    mov ax, [ic_x]
    movzx bx, byte [si]
    add ax, bx
    mov [fr_x], ax
    mov ax, [ic_y]
    movzx bx, byte [si+1]
    add ax, bx
    mov [fr_y], ax
    movzx bx, byte [si+2]
    mov [fr_w], bx
    movzx bx, byte [si+3]
    mov [fr_h], bx
    mov al, [si+4]
    mov [fr_c], al
    call fill_rect
    add si, 5
    jmp .lp
.out:
    popa
    ret

; ------------------------------------------------------------
; desk_icon : BX=x  AX=y  SI=label  [ic_kind] already set
; ------------------------------------------------------------
desk_icon:
    pusha
    mov [ic_x], bx
    mov [ic_y], ax
    mov [ic_lbl], si
    call icon_art

    mov si, [ic_lbl]                ; label centered under the icon
    call str_len
    mov ax, cx
    shl ax, 2                       ; half of 8*cx
    mov dx, [ic_x]
    add dx, 16
    sub dx, ax
    mov cx, [ic_y]
    add cx, 34

    push dx
    push cx
    mov si, [ic_lbl]
    inc dx                          ; 1px black drop shadow
    inc cx
    mov al, C_BLACK
    call draw_str
    pop cx
    pop dx
    mov si, [ic_lbl]
    mov al, C_WHITE
    call draw_str

    popa
    ret

; ------------------------------------------------------------
; desk_taskbar : Win98 style bar with Start button, task button
;                and a sunken tray holding PS/2 state + clock
; ------------------------------------------------------------
desk_taskbar:
    pusha
    mov word [fr_x], 0              ; bar face
    mov word [fr_y], BAR_Y
    mov word [fr_w], SCR_W
    mov word [fr_h], SCR_H - BAR_Y
    mov byte [fr_c], C_FACE
    call fill_rect

    mov word [fr_h], 1              ; top highlight
    mov byte [fr_c], C_HI
    call fill_rect
    mov word [fr_y], SCR_H - 1      ; bottom shadow
    mov byte [fr_c], C_SHADOW
    call fill_rect

    mov word [b3_x], 2              ; Start button (raised)
    mov word [b3_y], BAR_Y + 4
    mov word [b3_w], 48
    mov word [b3_h], 16
    xor al, al
    call box3d

    mov si, s_start                 ; Start text, black
    mov dx, 6
    mov cx, BAR_Y + 4
    mov al, C_BLACK
    call draw_str

    ; ---- task buttons: one per open window, left to right in z order ----
    mov word [tb_i], 0
    xor si, si
.tb_l:
    cmp si, WIN_N*2
    jae .tb_done
    cmp word [win_id + si], 0
    je .tb_next
    mov ax, [tb_i]
    mov bx, 42
    mul bx
    add ax, 54
    mov [tb_x], ax
    mov [b3_x], ax
    mov word [b3_y], BAR_Y + 4
    mov word [b3_w], 40
    mov word [b3_h], 16
    xor al, al
    call box3d
    push si
    mov ax, [win_id + si]
    dec ax
    shl ax, 1
    mov si, ax
    mov si, [win_short_tab + si]
    mov dx, [b3_x]
    add dx, 3
    mov cx, BAR_Y + 4
    mov al, C_BLACK
    call draw_str
    pop si
    inc word [tb_i]
.tb_next:
    add si, 2
    jmp .tb_l
.tb_done:
.tray:
    mov word [b3_x], 228            ; tray (sunken)
    mov word [b3_y], BAR_Y + 4
    mov word [b3_w], 90
    mov word [b3_h], 16
    mov al, 1
    call box3d

    mov si, s_ps2_no                ; mouse state
    mov al, C_RED
    cmp byte [ms_ok], 0
    je .ms
    mov si, s_ps2_ok
    mov al, C_GREEN
.ms:
    mov dx, 231
    mov cx, BAR_Y + 4
    call draw_str

    call desk_clock
    popa
    ret

; ------------------------------------------------------------
; desk_clock : HH:MM from BIOS RTC into the tray
; ------------------------------------------------------------
desk_clock:
    pusha
    mov ah, 0x02
    int 0x1A                        ; CH=h BCD, CL=m BCD
    mov [clk_h], ch
    mov [clk_m], cl
    mov dx, 284                     ; x
    mov al, [clk_h]                 ; hour tens
    shr al, 4
    add al, '0'
    call .pc
    mov al, [clk_h]                 ; hour ones
    and al, 0x0F
    add al, '0'
    call .pc
    mov al, ':'
    call .pc
    mov al, [clk_m]
    shr al, 4
    add al, '0'
    call .pc
    mov al, [clk_m]
    and al, 0x0F
    add al, '0'
    call .pc
    popa
    ret
.pc:
    mov [dc_x], dx
    mov word [dc_y], BAR_Y + 4
    mov byte [dc_c], C_BLACK
    push dx
    call draw_char
    pop dx
    add dx, 8
    ret

; ------------------------------------------------------------
desk_draw_all:
    pusha
    call desk_bg

    mov si, icon_tab
    mov cx, ICON_N
.il:
    push cx
    mov bx, [si]
    mov ax, [si+2]
    mov dx, [si+4]
    mov [ic_kind], dx
    push si
    mov si, [si+6]
    call desk_icon
    pop si
    add si, 8
    pop cx
    loop .il

    call desk_taskbar
    popa
    ret

; ------------------------------------------------------------
; icon_tab : x, y, kind, label  (kind indexes art_tab)
; ------------------------------------------------------------
icon_tab:
    dw 16,  6, 6, s_i_comp          ; My Computer
    dw 80,  6, 7, s_i_web           ; Browser
    dw 16, 62, 4, s_i_notes         ; Notes
    dw 80, 62, 8, s_i_games         ; Games folder
    dw 16,118, 2, s_i_wizard        ; DOS Wizard
    dw 80,118, 0, s_i_term          ; Terminal
ICON_N equ 6

art_tab:
    dw art_term
    dw art_files
    dw art_wizard
    dw art_setup
    dw art_notes
    dw art_info
    dw art_comp
    dw art_web
    dw art_games

; each record: dx, dy, w, h, colour   (0xFF colour terminates)
art_term:
    db  2, 1,28,22, C_BLACK         ; monitor outline
    db  3, 2,26,20, C_FACE          ; bezel
    db  3, 2,26, 1, C_HI
    db  5, 4,22,13, C_BLACK         ; screen
    db  6, 6,12, 2, C_GREEN         ; prompt text
    db  6, 9,18, 2, C_GREEN
    db  6,12, 9, 2, C_GREEN
    db 10,23,12, 3, C_SHADOW        ; stand
    db 10,23,12, 1, C_LTGRAY
    db  4,26,24, 3, C_DKGRAY        ; base
    db  4,26,24, 1, C_SHADOW
    db 0xFF

art_files:
    db  2, 5, 8, 5, C_BLACK         ; tab outline
    db  3, 6, 7, 3, C_YELLOW
    db  2, 8,28,20, C_BLACK         ; folder outline
    db  3, 9,26,18, C_YELLOW
    db  3, 9,26, 2, C_HI            ; folded top
    db  5,13,22,12, C_HI            ; paper
    db  7,16,16, 1, C_SHADOW
    db  7,19,16, 1, C_SHADOW
    db  7,22,10, 1, C_SHADOW
    db 0xFF

art_wizard:
    db  3, 3,26,26, C_BLACK
    db  4, 4,24,24, C_NAVY
    db  4, 4,24, 2, C_BLUE
    db 14, 6, 4,20, C_WHITE         ; star cross
    db  6,14,20, 4, C_WHITE
    db 14,14, 4, 4, C_YELLOW        ; core
    db 0xFF

art_setup:
    db  2, 4,28,22, C_BLACK         ; case
    db  3, 5,26,20, C_FACE
    db  3, 5,26, 1, C_HI
    db  5, 8,22,12, C_BLACK         ; screen
    db  6, 9,20,10, C_NAVY
    db  7,11,14, 1, C_WHITE
    db  7,13,10, 1, C_WHITE
    db  7,15,12, 1, C_WHITE
    db  9,26,14, 3, C_SHADOW        ; base
    db 0xFF

art_notes:
    db  7, 2,18,28, C_BLACK         ; pad outline
    db  8, 3,16,26, C_WHITE
    db  8, 3,16, 4, C_YELLOW        ; binding
    db  8, 7,16, 1, C_DKYELLOW
    db 10,10,12, 1, C_NAVY
    db 10,13,12, 1, C_NAVY
    db 10,16,12, 1, C_NAVY
    db 10,19,12, 1, C_NAVY
    db 10,22, 8, 1, C_NAVY
    db 0xFF

art_info:
    db  6, 2,20,20, C_BLACK
    db  7, 3,18,18, C_NAVY
    db 14, 6, 4, 4, C_WHITE         ; dot of the i
    db 14,11, 4, 9, C_WHITE         ; stem
    db 0xFF

art_comp:                           ; monitor + case
    db  3, 3,20,14, C_BLACK
    db  4, 4,18,12, C_FACE
    db  4, 4,18, 1, C_HI
    db  6, 6,14, 8, C_NAVY
    db  7, 8,12, 1, C_HI
    db  7,10, 9, 1, C_HI
    db 11,17, 4, 2, C_SHADOW
    db  2,20,22, 9, C_BLACK
    db  3,21,20, 7, C_FACE
    db  3,21,20, 1, C_HI
    db  5,23,10, 1, C_SHADOW
    db  5,25,14, 1, C_SHADOW
    db 17,24, 3, 1, C_GREEN
    db 0xFF

art_web:                            ; globe
    db  4, 3,24,26, C_BLACK
    db  5, 4,22,24, C_NAVY
    db  6, 4,20, 1, C_BLUE
    db  7, 9,18, 2, C_WHITE         ; latitudes
    db  6,15,20, 2, C_WHITE
    db 14, 5, 4,22, C_WHITE         ; meridian
    db  9, 5, 1,22, C_SKY
    db 22, 5, 1,22, C_SKY
    db 0xFF

art_games:                          ; folder + gamepad
    db  1, 4,10, 5, C_BLACK
    db  2, 5, 9, 3, C_YELLOW
    db  1, 7,30,22, C_BLACK
    db  2, 8,28,20, C_YELLOW
    db  2, 8,28, 1, C_HI
    db  7,13,18,11, C_BLACK
    db  8,14,16, 9, C_FACE
    db  8,14,16, 1, C_HI
    db 10,17, 4, 1, C_BLACK         ; d-pad
    db 11,16, 1, 4, C_BLACK
    db 18,16, 2, 2, C_RED
    db 20,18, 2, 2, C_GREEN
    db 0xFF

; ------------------------------------------------------------
; desk_hit : soft-cursor position -> highlight icon + task button
; ------------------------------------------------------------
desk_hit:
    pusha
    mov si, icon_tab
    mov cx, ICON_N
.hl:
    push cx
    mov ax, [cur_x]
    mov bx, [cur_y]
    mov dx, [si]
    cmp ax, dx
    jl .next
    add dx, 34
    cmp ax, dx
    jg .next
    mov dx, [si+2]
    cmp bx, dx
    jl .next
    add dx, 44
    cmp bx, dx
    jg .next

    mov ax, [si+6]                  ; keep label ptr before SI is reused
    mov [hit_lbl], ax
    mov ax, [si]                    ; remember icon origin
    mov [hit_x], ax
    mov ax, [si+2]
    mov [hit_y], ax
    mov ax, [si+4]
    mov [hit_kind], ax

    ; ---- double click (same icon within ~8 ticks) opens its window ----
    push es
    mov ax, 0x40
    mov es, ax
    mov ax, [es:0x6C]               ; BIOS tick counter (18.2 Hz)
    pop es
    mov dx, ax
    sub ax, [click_tick]
    cmp ax, 15
    ja .single
    mov ax, [hit_kind]
    cmp ax, [click_kind]
    jne .single
    mov [click_tick], dx
    mov si, ax
    mov al, [icon_win_id + si]
    test al, al
    jz .single
    call win_open
    pop cx
    popa
    ret
.single:
    mov [click_tick], dx
    mov ax, [hit_kind]
    mov [click_kind], ax

    ; ---- invert the icon label (navy bar, white text) ----
    mov si, [hit_lbl]
    call str_len
    mov [hit_len], cx
    mov ax, cx
    shl ax, 2
    mov dx, [hit_x]
    add dx, 16
    sub dx, ax
    dec dx
    mov word [fr_x], 0
    mov [fr_x], dx
    mov ax, [hit_y]
    add ax, 33
    mov [fr_y], ax
    mov ax, [hit_len]
    shl ax, 3
    add ax, 2
    mov [fr_w], ax
    mov word [fr_h], 16
    mov byte [fr_c], C_NAVY
    call fill_rect

    mov dx, [fr_x]
    inc dx
    mov ax, [hit_y]
    add ax, 34
    mov cx, ax
    mov si, [hit_lbl]
    mov al, C_WHITE
    call draw_str

    ; ---- task button text ----
    mov word [fr_x], 55
    mov word [fr_y], BAR_Y + 5
    mov word [fr_w], 168
    mov word [fr_h], 14
    mov byte [fr_c], C_FACE
    call fill_rect

    mov si, s_selected
    mov dx, 58
    mov cx, BAR_Y + 4
    mov al, C_BLACK
    call draw_str

    mov si, [hit_lbl]
    mov dx, 138
    mov cx, BAR_Y + 4
    mov al, C_BLACK
    call draw_str

    pop cx
    popa
    ret
.next:
    add si, 8
    pop cx
    dec cx
    jnz .again
    popa
    ret
.again:
    jmp .hl
    popa
    ret

; ------------------------------------------------------------
; G3 window manager : up to WIN_N windows, array order = z order
;   (last entry is topmost)
; ------------------------------------------------------------
WIN_N       equ 4

win_dim:                            ; per id: w, h  (id*4)
    dw 0, 0
    dw 208, 122                     ; 1 Notes
    dw 176,  96                     ; 2 Games
    dw 192, 104                     ; 3 My Computer
    dw 232, 132                     ; 4 Browser

win_def:                            ; per id: x, y  (id*4)
    dw 0, 0
    dw 50, 20
    dw 72, 38
    dw 60, 26
    dw 40, 16

win_title_tab:
    dw 0
    dw s_t_notes
    dw s_t_games
    dw s_t_comp
    dw s_t_web

win_id    times WIN_N dw 0
win_x     times WIN_N dw 0
win_y     times WIN_N dw 0

; AL = index -> SI = index*2
win_off:
    movzx si, al
    shl si, 1
    ret

; AL = id -> AL = index (FF if none)
win_find_id:
    push cx
    push si
    push dx
    movzx dx, al
    mov si, win_id
    xor cx, cx
.l:
    cmp [si], dx
    je .hit
    add si, 2
    inc cx
    cmp cx, WIN_N
    jb .l
    mov al, 0xFF
    jmp .out
.hit:
    mov al, cl
.out:
    pop dx
    pop si
    pop cx
    ret

; -> AL = free index (FF if full)
win_find_free:
    push cx
    push si
    mov si, win_id
    xor cx, cx
.l:
    cmp word [si], 0
    je .hit
    add si, 2
    inc cx
    cmp cx, WIN_N
    jb .l
    mov al, 0xFF
    jmp .out
.hit:
    mov al, cl
.out:
    pop si
    pop cx
    ret

; AL = id : open a window (or raise it if already open)
win_open:
    pusha
    mov [wo_id], al
    call win_find_id
    cmp al, 0xFF
    jne .raise
    call win_find_free
    cmp al, 0xFF
    je .done                        ; no slot
    mov [wo_i], al
    call win_off
    movzx dx, byte [wo_id]
    mov [win_id + si], dx
    mov si, dx
    shl si, 2
    mov ax, [win_dim + si]
    mov [wo_w], ax
    mov ax, [win_dim + si + 2]
    mov [wo_h], ax
    mov ax, [win_def + si]
    mov [wo_x], ax
    mov ax, [win_def + si + 2]
    mov [wo_y], ax
    mov al, [wo_i]
    call win_off
    mov ax, [wo_x]
    mov [win_x + si], ax
    mov ax, [wo_y]
    mov [win_y + si], ax
    mov al, [wo_id]
    mov [win_focus], al
    mov byte [win_drag], 0xFF
    call win_repaint
    jmp .done
.raise:
    call win_raise
    mov al, [wo_id]
    mov [win_focus], al
    call win_repaint
.done:
    popa
    ret

; AL = index : move window to the top of the z order
win_raise:
    pusha
    mov [wo_i], al
    call win_off
    mov ax, [win_id + si]
    mov [wo_id], ax
    mov ax, [win_x + si]
    mov [wo_x], ax
    mov ax, [win_y + si]
    mov [wo_y], ax
    movzx bx, byte [wo_i]
    mov cx, WIN_N - 1
    cmp bx, cx
    jae .done                       ; already top
.sh:
    mov dx, [win_id + si + 2]
    mov [win_id + si], dx
    mov dx, [win_x + si + 2]
    mov [win_x + si], dx
    mov dx, [win_y + si + 2]
    mov [win_y + si], dx
    add si, 2
    inc bx
    cmp bx, cx
    jb .sh
    mov ax, [wo_id]
    mov [win_id + si], ax
    mov ax, [wo_x]
    mov [win_x + si], ax
    mov ax, [wo_y]
    mov [win_y + si], ax
.done:
    popa
    ret

; AL = index : close and compact the array
win_close:
    pusha
    movzx bx, al
    mov si, bx
    shl si, 1
    mov cx, WIN_N - 1
.sh:
    cmp bx, cx
    jae .last
    mov dx, [win_id + si + 2]
    mov [win_id + si], dx
    mov dx, [win_x + si + 2]
    mov [win_x + si], dx
    mov dx, [win_y + si + 2]
    mov [win_y + si], dx
    add si, 2
    inc bx
    jmp .sh
.last:
    mov word [win_id + si], 0
    mov byte [win_focus], 0
    mov si, (WIN_N - 1) * 2
    mov ax, [win_id + si]
    mov [win_focus], al
    mov byte [win_drag], 0xFF
    call win_repaint
    popa
    ret

; full screen repaint: background + icons + taskbar + windows
win_repaint:
    pusha
    call desk_draw_all
    call win_draw_all
    call menu_draw
    popa
    ret

; AX=screen x  BX=screen y -> AL=index+1 (0 = none)  AH=1 title 2 close 3 client
win_hit_test:
    push bx
    push cx
    push dx
    push si
    mov cx, WIN_N
.lp:
    cmp cx, 0
    je .none
    dec cx
    mov si, cx
    shl si, 1
    mov dx, [win_id + si]
    test dx, dx
    jz .lp
    push si
    mov si, dx
    shl si, 2
    mov dx, [win_dim + si]
    mov [ht_w], dx
    mov dx, [win_dim + si + 2]
    mov [ht_h], dx
    pop si
    mov dx, [win_x + si]
    mov [ht_x], dx
    mov dx, [win_y + si]
    mov [ht_y], dx

    mov ax, [cur_x]
    cmp ax, [ht_x]
    jl .lp
    mov dx, [ht_x]
    add dx, [ht_w]
    cmp ax, dx
    jge .lp
    mov bx, [cur_y]
    cmp bx, [ht_y]
    jl .lp
    mov dx, [ht_y]
    add dx, [ht_h]
    cmp bx, dx
    jge .lp

    mov al, cl                      ; index+1
    inc al
    mov ah, 3                       ; client
    mov dx, [ht_y]
    add dx, 16
    cmp bx, dx
    jge .out                        ; below title bar -> client
    mov ah, 1                       ; title bar
    mov dx, [ht_x]
    add dx, [ht_w]
    sub dx, 14
    mov bx, [cur_x]
    cmp bx, dx
    jl .out
    mov ah, 2                       ; close box
    jmp .out
.none:
    xor ax, ax
.out:
    pop si
    pop dx
    pop cx
    pop bx
    ret

; drag the window under [win_drag] so its corner follows the cursor
win_drag_update:
    pusha
    mov al, [win_drag]
    cmp al, 0xFF
    je .out
    call win_off
    mov ax, [cur_x]
    sub ax, [drag_dx]
    jge .x1
    xor ax, ax
.x1:
    mov dx, [win_id + si]
    push si
    mov si, dx
    shl si, 2
    mov dx, [win_dim + si]
    pop si
    mov bx, SCR_W
    sub bx, dx
    cmp ax, bx
    jle .x2
    mov ax, bx
.x2:
    mov [win_x + si], ax

    mov ax, [cur_y]
    sub ax, [drag_dy]
    jge .y1
    xor ax, ax
.y1:
    mov bx, BAR_Y
    sub bx, 16
    cmp ax, bx
    jle .y2
    mov ax, bx
.y2:
    mov [win_y + si], ax
    call win_repaint
.out:
    popa
    ret

; ------------------------------------------------------------
; BX = index*2 : paint one window
; ------------------------------------------------------------
draw_window:
    pusha
    mov [dw_off], bx
    mov si, bx
    mov ax, [win_x + si]
    mov [dw_x], ax
    mov ax, [win_y + si]
    mov [dw_y], ax
    mov ax, [win_id + si]
    mov [dw_id], ax
    mov si, ax
    shl si, 2
    mov ax, [win_dim + si]
    mov [dw_w], ax
    mov ax, [win_dim + si + 2]
    mov [dw_h], ax

    mov ax, [dw_x]                  ; drop shadow
    add ax, 2
    mov [fr_x], ax
    mov ax, [dw_y]
    add ax, 2
    mov [fr_y], ax
    mov ax, [dw_w]
    mov [fr_w], ax
    mov ax, [dw_h]
    mov [fr_h], ax
    mov byte [fr_c], C_BLACK
    call fill_rect

    mov ax, [dw_x]                  ; face
    mov [fr_x], ax
    mov ax, [dw_y]
    mov [fr_y], ax
    mov ax, [dw_w]
    mov [fr_w], ax
    mov ax, [dw_h]
    mov [fr_h], ax
    mov byte [fr_c], C_FACE
    call fill_rect

    mov ax, [dw_x]                  ; raised frame
    mov [b3_x], ax
    mov ax, [dw_y]
    mov [b3_y], ax
    mov ax, [dw_w]
    mov [b3_w], ax
    mov ax, [dw_h]
    mov [b3_h], ax
    xor al, al
    call box3d

    mov ax, [dw_x]                  ; title bar
    inc ax
    mov [fr_x], ax
    mov ax, [dw_y]
    inc ax
    mov [fr_y], ax
    mov ax, [dw_w]
    sub ax, 2
    mov [fr_w], ax
    mov word [fr_h], 16
    mov byte [fr_c], C_NAVY
    call fill_rect

    mov si, [dw_id]                 ; title text
    shl si, 1
    mov si, [win_title_tab + si]
    mov dx, [dw_x]
    add dx, 4
    mov cx, [dw_y]
    inc cx
    mov al, C_WHITE
    call draw_str

    mov ax, [dw_x]                  ; close box
    add ax, [dw_w]
    sub ax, 14
    mov [b3_x], ax
    mov ax, [dw_y]
    add ax, 2
    mov [b3_y], ax
    mov word [b3_w], 12
    mov word [b3_h], 12
    xor al, al
    call box3d
    mov ax, [b3_x]
    add ax, 2
    mov [dc_x], ax
    mov ax, [b3_y]
    add ax, 2
    mov [dc_y], ax
    mov byte [dc_c], C_BLACK
    call draw_x8

    mov ax, [dw_x]                  ; client rect
    inc ax
    mov [cl_x], ax
    mov ax, [dw_y]
    add ax, 17
    mov [cl_y], ax
    mov ax, [dw_w]
    sub ax, 2
    mov [cl_w], ax
    mov ax, [dw_h]
    sub ax, 18
    mov [cl_h], ax

    mov ax, [cl_x]                  ; client face
    mov [fr_x], ax
    mov ax, [cl_y]
    mov [fr_y], ax
    mov ax, [cl_w]
    mov [fr_w], ax
    mov ax, [cl_h]
    mov [fr_h], ax
    mov byte [fr_c], C_WHITE
    call fill_rect

    mov ax, [cl_x]                  ; sunken client border
    mov [b3_x], ax
    mov ax, [cl_y]
    mov [b3_y], ax
    mov ax, [cl_w]
    mov [b3_w], ax
    mov ax, [cl_h]
    mov [b3_h], ax
    mov al, 1
    call box3d

    mov al, [dw_id]
    call draw_client
    popa
    ret

; ------------------------------------------------------------
; paint every window bottom to top
; ------------------------------------------------------------
win_draw_all:
    pusha
    mov cx, WIN_N
    mov bx, 0
.l:
    mov si, bx
    mov ax, [win_id + si]
    test ax, ax
    jz .next
    call draw_window
.next:
    add bx, 2
    loop .l
    popa
    ret

; ------------------------------------------------------------
; AL = window id : paint the client area
; ------------------------------------------------------------
draw_client:
    pusha
    cmp al, 1
    je .notes
    cmp al, 2
    je .games
    cmp al, 3
    je .comp
    cmp al, 4
    je .web
    jmp .out
.notes:
    call draw_notes
    jmp .out
.games:
    call draw_games
    jmp .out
.comp:
    call draw_comp
    jmp .out
.web:
    call draw_web
.out:
    popa
    ret

; ---- Notes: text buffer + caret -----------------------------
draw_notes:
    pusha
    mov ax, [cl_x]
    add ax, 4
    mov [nt_px], ax
    mov ax, [cl_y]
    add ax, 2
    mov [nt_py], ax
    mov word [nt_cnt], 0
    mov ax, [notes_len]
    mov [nt_cx], ax
    mov word [nt_si], notes_buf
.l:
    mov cx, [nt_cx]
    test cx, cx
    jz .out
    dec cx
    mov [nt_cx], cx
    mov si, [nt_si]
    lodsb
    mov [nt_si], si
    cmp al, 0x0A
    je .nl
    mov dx, [nt_py]
    add dx, 16
    mov bx, [cl_y]
    add bx, [cl_h]
    cmp dx, bx
    jge .out
    mov [nt_ch], al
    mov ax, [nt_px]
    mov [dc_x], ax
    mov ax, [nt_py]
    mov [dc_y], ax
    mov byte [dc_c], C_BLACK
    mov al, [nt_ch]
    call draw_char
    add word [nt_px], 8
    inc word [nt_cnt]
    cmp word [nt_cnt], 24
    jb .l
    call note_nl
    jmp .l
.nl:
    call note_nl
    jmp .l
.out:
    mov ax, [nt_px]                 ; caret
    mov [fr_x], ax
    mov ax, [nt_py]
    add ax, 14
    mov [fr_y], ax
    mov word [fr_w], 6
    mov word [fr_h], 1
    mov byte [fr_c], C_BLACK
    mov dx, [fr_y]
    mov bx, [cl_y]
    add bx, [cl_h]
    cmp dx, bx
    jge .done
    call fill_rect
.done:
    popa
    ret

note_nl:
    mov ax, [cl_x]
    add ax, 4
    mov [nt_px], ax
    add word [nt_py], 16
    mov word [nt_cnt], 0
    ret

; ---- Games: short program list ------------------------------
draw_games:
    pusha
    mov ax, [cl_y]
    add ax, 2
    mov [gi_y], ax
    mov si, game_tab
    mov cx, 4
.l:
    push cx
    push si
    mov ax, [cl_x]
    add ax, 8
    mov [fr_x], ax
    mov ax, [gi_y]
    add ax, 4
    mov [fr_y], ax
    mov word [fr_w], 6
    mov word [fr_h], 6
    mov byte [fr_c], C_NAVY
    call fill_rect
    pop si
    push si
    mov si, [si]
    mov dx, [cl_x]
    add dx, 22
    mov cx, [gi_y]
    mov al, C_BLACK
    call draw_str
    pop si
    add si, 2
    add word [gi_y], 17
    pop cx
    loop .l
    popa
    ret

; ---- My Computer: live DPFS browser -------------------------
COMP_ROW0   equ 22
COMP_PITCH  equ 14
COMP_VIS    equ 5

draw_comp:
    pusha
    push es
    mov ax, cs
    mov es, ax
    ; --- re-derive the client rect of the window being painted ---
    mov si, [dw_off]
    mov ax, [win_x + si]
    inc ax
    mov [cl_x], ax
    mov ax, [win_y + si]
    add ax, 17
    mov [cl_y], ax
    mov ax, [win_id + si]
    shl ax, 2
    mov bx, ax
    mov ax, [win_dim + bx]
    sub ax, 2
    mov [cl_w], ax
    mov ax, [win_dim + bx + 2]
    sub ax, 18
    mov [cl_h], ax
    ; ---- freeze the rect for this paint pass ----
    mov ax, [cl_x]
    mov [cp_x], ax
    mov ax, [cl_y]
    mov [cp_y], ax
    mov ax, [cl_w]
    mov [cp_w], ax
    ; path strip
    mov ax, [cl_x]
    add ax, 2
    mov [fr_x], ax
    mov ax, [cl_y]
    add ax, 2
    mov [fr_y], ax
    mov ax, [cl_w]
    sub ax, 4
    mov [fr_w], ax
    mov word [fr_h], 14
    mov byte [fr_c], C_LTGRAY
    call fill_rect
    mov dx, [cl_x]
    add dx, 6
    mov cx, [cl_y]
    add cx, 3
    mov si, comp_path
    mov al, C_NAVY
    call draw_str
    ; listing
    mov byte [comp_mode], 0
    mov byte [comp_row], 0
    mov byte [comp_total], 0
    call comp_scan
    cmp byte [comp_total], 0
    jne .out
    mov dx, [cp_x]
    add dx, 12
    mov cx, [cp_y]
    add cx, COMP_ROW0 + 6
    mov si, s_empty
    mov al, C_BLACK
    call draw_str
.out:
    pop es
    popa
    ret
; AX = LBA -> read one sector into dir_buf, CF = 1 on error
comp_read:
    pusha
    push es
    mov [cr_lba], ax
    mov ax, cs
    mov es, ax
    mov bx, dir_buf
    mov ax, [cr_lba]
    mov byte [cr_err], 1
    call far [cs:API_FSREAD]
    jnc .ok
    jmp .mark
.ok:
    mov byte [cr_err], 0
.mark:
    pop es
    popa
    cmp byte [cr_err], 0
    je .clr
    stc
    ret
.clr:
    clc
    ret

; ------------------------------------------------------------
; comp_scan : walk the DPFS directory area
;   mode 0 -> paint the visible rows      mode 1 -> pick row [comp_sel]
;   fills comp_total / comp_row, sets comp_hit (1 = entry, 2 = go up)
; ------------------------------------------------------------
comp_scan:
    pusha
    push es
    mov ax, cs
    mov es, ax
    mov byte [comp_hit], 0
    cmp word [comp_dir], 0
    je .noskip
    ; ---- synthetic ".." row ----
    cmp byte [comp_mode], 1
    jne .draw_up
    cmp byte [comp_sel], 0
    jne .skip_up
    mov byte [comp_hit], 2
    jmp .fin
.skip_up:
    inc byte [comp_row]
    inc byte [comp_total]
    jmp .noskip
.draw_up:
    mov si, s_up
    mov al, C_YELLOW
    call comp_draw_row
.noskip:
    mov word [comp_idx], 0
    mov word [comp_lba], 64
.sector:
    cmp word [comp_lba], 192
    jae .fin
    mov ax, [comp_lba]
    call comp_read
    jc .fin
    mov byte [comp_slot], 0
.slot:
    cmp byte [comp_slot], 16
    jae .nextsec
    movzx bx, byte [comp_slot]
    shl bx, 5
    mov di, dir_buf
    add di, bx
    cmp byte [di], 0
    je .fin
    inc word [comp_idx]
    mov ax, [di+21]
    cmp ax, [comp_dir]
    jne .slotnext
    call comp_entry
    cmp byte [comp_hit], 2
    jne .slotnext
    jmp .fin
.slotnext:
    inc byte [comp_slot]
    jmp .slot
.nextsec:
    inc word [comp_lba]
    jmp .sector
.fin:
    pop es
    popa
    ret
; DI = entry
comp_entry:
    pusha
    inc byte [comp_total]
    cmp byte [comp_mode], 1
    je .pick
    cmp byte [comp_row], COMP_VIS
    jae .out
    ; ---- name -> ce_buf ----
    mov al, [di+16]
    mov [ce_attr], al
    push di
    mov si, di
    mov di, ce_buf
    mov cx, 14
.copy:
    lodsb
    test al, al
    jz .pad
    stosb
    loop .copy
.pad:
    cmp byte [ce_attr], 0x10
    jne .term
    mov byte [di], '\'
    inc di
.term:
    mov byte [di], 0
    pop di
    mov si, ce_buf
    mov al, C_WHITE
    cmp byte [ce_attr], 0x10
    jne .dfile
    mov al, C_YELLOW
.dfile:
    call comp_draw_row
.out:
    popa
    ret
.pick:
    mov al, [comp_row]
    cmp al, [comp_sel]
    jne .picknext
    mov al, [di+16]
    mov [comp_hit_attr], al
    mov ax, [comp_idx]
    mov [comp_hit_id], ax
    push di
    mov si, di
    mov di, comp_hit_name
    mov cx, 16
.ncopy:
    lodsb
    stosb
    test al, al
    jz .ndone
    loop .ncopy
    mov byte [di], 0
.ndone:
    pop di
    mov byte [comp_hit], 1
    popa
    ret
.picknext:
    inc byte [comp_row]
    inc byte [comp_total]
    popa
    ret

; SI = text, AL = icon colour : paint one row at comp_row
comp_draw_row:
    pusha
    cmp byte [comp_row], COMP_VIS
    jae .out
    cmp byte [comp_mode], 1
    je .out
    mov [cd_str], si
    mov [cd_icon], al
    movzx ax, byte [comp_row]
    mov bx, COMP_PITCH
    mul bx
    add ax, [cp_y]
    add ax, COMP_ROW0
    mov [cd_y], ax
    ; row background
    mov ax, [cp_x]
    add ax, 2
    mov [fr_x], ax
    mov ax, [cd_y]
    dec ax
    mov [fr_y], ax
    mov ax, [cp_w]
    sub ax, 4
    mov [fr_w], ax
    mov word [fr_h], 13
    mov al, C_FACE
    mov bx, [comp_row]
    cmp bl, [comp_sel]
    jne .bg
    mov al, C_NAVY
.bg:
    mov [fr_c], al
    call fill_rect
    ; icon
    mov ax, [cp_x]
    add ax, 4
    mov [fr_x], ax
    mov ax, [cd_y]
    inc ax
    mov [fr_y], ax
    mov word [fr_w], 6
    mov word [fr_h], 6
    mov al, [cd_icon]
    mov [fr_c], al
    call fill_rect
    ; text
    mov dx, [cp_x]
    add dx, 16
    mov cx, [cd_y]
    mov si, [cd_str]
    mov al, C_BLACK
    mov bx, [comp_row]
    cmp bl, [comp_sel]
    jne .txt
    mov al, C_WHITE
.txt:
    call draw_str
    inc byte [comp_row]
.out:
    popa
    ret
; fill comp_path "A:\<name>\" + comp_parent from [comp_dir]
comp_locate:
    pusha
    push es
    mov ax, cs
    mov es, ax
    mov byte [comp_name], 0
    mov word [comp_parent], 0
    mov byte [comp_path], 'A'
    mov byte [comp_path+1], ':'
    mov byte [comp_path+2], '\'
    mov byte [comp_path+3], 0
    mov ax, [comp_dir]
    test ax, ax
    jz .out
    ; sector = 64 + (id-1)/16 , slot = (id-1)%16
    dec ax
    xor dx, dx
    mov bx, 16
    div bx
    mov [cl_tmp], ax               ; sector delta
    mov [cl_slot], dl
    mov ax, [cl_tmp]
    add ax, 64
    mov bx, dir_buf
    call far [cs:API_FSREAD]
    jc .out
    movzx bx, byte [cl_slot]
    shl bx, 5
    mov si, dir_buf
    add si, bx
    mov di, comp_name
    mov cx, 16
.cp:
    lodsb
    stosb
    test al, al
    jz .built
    loop .cp
    mov byte [di], 0
.built:
    mov ax, [si-1]                 ; keep si sane
    mov si, dir_buf
    add si, bx
    mov ax, [si+21]
    mov [comp_parent], ax
    ; path = "A:\" + name + "\"
    mov si, comp_name
    mov di, comp_path
    add di, 3
.p2:
    lodsb
    test al, al
    jz .p3
    stosb
    jmp .p2
.p3:
    mov byte [di], '\'
    mov byte [di+1], 0
.out:
    pop es
    popa
    ret

; ---- Browser: address bar + placeholder page ----------------
draw_web:
    pusha
    mov ax, [cl_x]                  ; address field
    add ax, 4
    mov [b3_x], ax
    mov [fr_x], ax
    mov ax, [cl_y]
    add ax, 4
    mov [b3_y], ax
    mov [fr_y], ax
    mov ax, [cl_w]
    sub ax, 8
    mov [b3_w], ax
    mov [fr_w], ax
    mov word [b3_h], 16
    mov word [fr_h], 16
    mov byte [fr_c], C_WHITE
    call fill_rect
    mov al, 1
    call box3d

    mov dx, [b3_x]
    add dx, 3
    mov cx, [b3_y]
    mov si, s_http
    mov al, C_BLACK
    call draw_str

    mov dx, [cl_x]
    add dx, 6
    mov cx, [cl_y]
    add cx, 26
    mov si, s_w1
    mov al, C_NAVY
    call draw_str

    mov dx, [cl_x]
    add dx, 6
    mov cx, [cl_y]
    add cx, 46
    mov si, s_w2
    mov al, C_BLACK
    call draw_str

    mov dx, [cl_x]
    add dx, 6
    mov cx, [cl_y]
    add cx, 66
    mov si, s_w3
    mov al, C_BLACK
    call draw_str
    popa
    ret

; ------------------------------------------------------------
; draw_x8 : 8x8 'X' glyph at [dc_x]:[dc_y] colour [dc_c]
; ------------------------------------------------------------
x8_bmp: db 0x81,0x42,0x24,0x18,0x18,0x24,0x42,0x81

draw_x8:
    pusha
    push es
    mov ax, VGA_SEG
    mov es, ax
    mov ax, [dc_y]
    mov di, ax
    shl di, 6
    mov bx, ax
    shl bx, 8
    add di, bx
    add di, [dc_x]
    mov si, x8_bmp
    mov cx, 8
.row:
    mov al, [si]
    inc si
    mov ah, 8
.bit:
    test al, 0x80
    jz .skip
    mov dl, [dc_c]
    mov [es:di], dl
.skip:
    shl al, 1
    inc di
    dec ah
    jnz .bit
    sub di, 8
    add di, SCR_W
    dec cx
    jnz .row
    pop es
    popa
    ret

; ------------------------------------------------------------
; draw_dec4 : AX -> four decimal digits at [dc_x]:[dc_y]
; ------------------------------------------------------------
draw_dec4:
    pusha
    mov [dc_num], ax
    mov bx, 1000
    mov ax, [dc_num]
    xor dx, dx
    div bx
    call .p
    mov ax, dx
    mov bx, 100
    xor dx, dx
    div bx
    call .p
    mov ax, dx
    mov bx, 10
    xor dx, dx
    div bx
    call .p
    mov ax, dx
    call .p
    popa
    ret
.p:
    add al, '0'
    call draw_char
    add word [dc_x], 8
    ret

; ------------------------------------------------------------
; desk_click : left button press at [cur_x]:[cur_y]
; ------------------------------------------------------------
desk_click:
    pusha
    call menu_click                  ; start menu eats the click first
    test al, al
    jnz .out
    call win_hit_test
    test al, al
    jz .no_win
    dec al
    mov [wo_i], al
    cmp ah, 3
    je .client
    cmp ah, 2
    je .close
    ; ---- title bar : raise + start dragging ----
    call win_raise
    mov al, [wo_i]
    call win_off
    mov ax, [cur_x]
    sub ax, [win_x + si]
    mov [drag_dx], ax
    mov ax, [cur_y]
    sub ax, [win_y + si]
    mov [drag_dy], ax
    mov al, [wo_i]
    mov [win_drag], al
    call win_off
    mov ax, [win_id + si]
    mov [win_focus], al
    call win_repaint
    jmp .out
.client:
    mov al, [wo_i]
    call win_off
    mov ax, [win_id + si]
    mov [win_focus], al
    mov dx, [win_y + si]
    mov [ht_y], dx
    mov dx, [win_x + si]
    mov [ht_x], dx
    cmp al, 2                       ; Games folder: item click launches a game
    je .client_games
    cmp al, 3                       ; My Computer: file browser
    je .client_comp
    mov al, [wo_i]
    call win_raise
    call win_repaint
    jmp .out
.client_games:
    ; rows start at win_y+19, pitch 17
    mov ax, [ht_y]
    add ax, 17 + 2
    mov bx, [cur_y]
    sub bx, ax
    jb .cg_repaint
    mov ax, bx
    xor dx, dx
    mov bx, 17
    div bx
    cmp ax, 4
    jae .cg_repaint
    inc al                          ; 1 guess / 2 rps / 3 snake / 4 mines
    push ds
    push es
    mov dx, 0x1000
    mov es, dx
    mov bx, 0x1000
    mov [es:bx], al
    pop es
    pop ds
    mov byte [desk_exit], 1
.cg_repaint:
    mov al, [wo_i]
    call win_raise
    call win_repaint
    jmp .out
.client_comp:
    mov ax, [cur_y]
    mov bx, [ht_y]
    add bx, 17 + COMP_ROW0
    sub ax, bx
    jb .cc_repaint
    xor dx, dx
    mov bx, COMP_PITCH
    div bx
    cmp ax, COMP_VIS
    jae .cc_repaint
    mov [comp_sel], al
    mov byte [comp_row], 0          ; mode-1 scan counts rows from the top
    mov byte [comp_mode], 1
    call comp_scan
    mov al, [comp_hit]
    test al, al
    jz .cc_repaint
    cmp al, 2
    je .cc_up
    cmp byte [comp_hit_attr], 0x10
    jne .cc_repaint
    mov ax, [comp_hit_id]
    mov [comp_dir], ax
    mov byte [comp_sel], 0
    call comp_locate
    jmp .cc_repaint
.cc_up:
    mov ax, [comp_parent]
    mov [comp_dir], ax
    mov byte [comp_sel], 0
    call comp_locate
.cc_repaint:
    mov al, [wo_i]
    call win_raise
    call win_repaint
    jmp .out
.close:
    call win_close
    jmp .out
.no_win:
    mov ax, [cur_y]
    cmp ax, BAR_Y
    jge .taskbar
    mov byte [win_focus], 0
    mov byte [win_drag], 0xFF
    call desk_hit
    jmp .out
.taskbar:
    call taskbar_click
.out:
    popa
    ret

; ------------------------------------------------------------
; taskbar_click : start button / task buttons / tray
; ------------------------------------------------------------
; ------------------------------------------------------------
; start menu (Win98 style pop-up above the Start button)
; ------------------------------------------------------------
menu_toggle:
    pusha
    xor byte [menu_on], 1
    call win_repaint
    popa
    ret

menu_draw:
    pusha
    cmp byte [menu_on], 0
    je .out
    mov word [fr_x], MENU_X + 2     ; drop shadow
    mov word [fr_y], MENU_Y + 2
    mov word [fr_w], MENU_W
    mov word [fr_h], MENU_H
    mov byte [fr_c], C_BLACK
    call fill_rect
    mov word [fr_x], MENU_X
    mov word [fr_y], MENU_Y
    mov word [fr_w], MENU_W
    mov word [fr_h], MENU_H
    mov byte [fr_c], C_FACE
    call fill_rect
    mov word [b3_x], MENU_X
    mov word [b3_y], MENU_Y
    mov word [b3_w], MENU_W
    mov word [b3_h], MENU_H
    xor al, al
    call box3d
    mov al, C_NAVY                  ; left banner strip
    mov word [fr_x], MENU_X + 1
    mov word [fr_y], MENU_Y + 1
    mov word [fr_w], 6
    mov word [fr_h], MENU_H - 2
    mov [fr_c], al
    call fill_rect

    mov word [mn_i], 0
.item:
    mov ax, [mn_i]
    cmp ax, MENU_N
    jae .out
    mov bx, ax
    shl bx, 1
    mov si, [menu_tab + bx]
    mov bx, 16
    mul bx                          ; DX:AX clobbered, so set dx after
    add ax, MENU_Y + 4
    mov cx, ax
    mov dx, MENU_X + 12
    mov al, C_BLACK
    call draw_str
    inc word [mn_i]
    jmp .item
.out:
    popa
    ret

; AX=x BX=y -> AL=1 if the click was eaten by the menu
menu_click:
    pusha
    cmp byte [menu_on], 0
    je .notme
    mov ax, [cur_x]
    cmp ax, MENU_X
    jl .close
    mov dx, MENU_X + MENU_W
    cmp ax, dx
    jg .close
    mov ax, [cur_y]
    cmp ax, MENU_Y
    jl .close
    mov dx, MENU_Y + MENU_H
    cmp ax, dx
    jg .close

    ; ---- which item ----
    sub ax, MENU_Y + 4
    jns .pos
    xor ax, ax
.pos:
    xor dx, dx
    mov bx, 16
    div bx
    cmp ax, MENU_N
    jb .got
    mov ax, MENU_N - 1
.got:
    mov [mn_i], ax
    mov byte [menu_on], 0
    mov ax, [mn_i]
    mov bx, ax
    shl bx, 1
    mov ax, [menu_act + bx]
    test ax, ax
    jz .repaint
    cmp ax, 0xFFFF
    je .quit
    call win_open
    jmp .repaint
.quit:
    mov byte [desk_exit], 1
    jmp .repaint
.close:
    mov byte [menu_on], 0
.repaint:
    call win_repaint
    mov byte [mn_res], 1
    jmp .out
.notme:
    mov byte [mn_res], 0
.out:
    popa
    mov al, [mn_res]
    ret

; ------------------------------------------------------------
; taskbar_click : start button / task buttons / tray
; ------------------------------------------------------------
taskbar_click:
    pusha
    mov ax, [cur_x]
    cmp ax, 2
    jl .out
    cmp ax, 50
    jg .try_task
    call menu_toggle                 ; Start button
    jmp .out
.try_task:
    ; ---- task buttons: 40 px wide, 42 px pitch; n-th open window ----
    cmp ax, 54
    jl .out
    cmp ax, 221
    jg .out
    sub ax, 54
    xor dx, dx
    mov bx, 42
    div bx
    mov [tb_i], ax                  ; wanted button slot
    xor cx, cx
    xor si, si
.find:
    cmp si, WIN_N*2
    jae .out
    cmp word [win_id + si], 0
    je .fnext
    cmp cx, [tb_i]
    je .found
    inc cx
.fnext:
    add si, 2
    jmp .find
.found:
    mov ax, si
    shr ax, 1
    mov [wo_i], al
    mov al, [win_id + si]
    mov [win_focus], al
    mov al, [wo_i]
    call win_raise
    call win_repaint
.out:
    popa
    ret

; ------------------------------------------------------------
; note_input : AL = key from the keyboard while Notes is focused
; ------------------------------------------------------------
note_input:
    pusha
    mov bl, al
    cmp al, 0x08
    je .bs
    cmp al, 0x0D
    je .nl
    cmp al, 0x20
    jb .out
    cmp al, 0x7E
    ja .out
    mov cx, [notes_len]
    cmp cx, 200
    jae .out
    mov si, notes_buf
    add si, cx
    mov [si], bl
    inc cx
    mov [notes_len], cx
    jmp .redraw
.nl:
    mov cx, [notes_len]
    cmp cx, 200
    jae .out
    mov si, notes_buf
    add si, cx
    mov byte [si], 0x0A
    inc cx
    mov [notes_len], cx
    jmp .redraw
.bs:
    mov cx, [notes_len]
    test cx, cx
    jz .out
    dec cx
    mov [notes_len], cx
.redraw:
    call win_repaint
.out:
    popa
    ret

; ------------------------------------------------------------
; cursor_move : AX=dx  BX=dy, hides cursor, moves, repaints if
;               dragging, then restores the cursor
; ------------------------------------------------------------
cursor_move:
    pusha
    mov [mv_dx], ax
    mov [mv_dy], bx
    call mcur_hide
    mov ax, [mv_dx]
    add [cur_x], ax
    cmp word [cur_x], 0
    jge .x1
    mov word [cur_x], 0
.x1:
    cmp word [cur_x], SCR_W - 8
    jle .x2
    mov word [cur_x], SCR_W - 8
.x2:
    mov bx, [mv_dy]
    add [cur_y], bx
    cmp word [cur_y], 0
    jge .y1
    mov word [cur_y], 0
.y1:
    cmp word [cur_y], SCR_H - 8
    jle .y2
    mov word [cur_y], SCR_H - 8
.y2:
    cmp byte [win_drag], 0xFF
    je .nd
    call win_drag_update
.nd:
    call mcur_show
    popa
    ret

; ------------------------------------------------------------
; soft cursor
; ------------------------------------------------------------
mcur_ptr:
    mov ax, [cur_y]
    mov di, ax
    shl di, 6
    mov bx, ax
    shl bx, 8
    add di, bx
    add di, [cur_x]
    ret

mcur_hide:
    pusha
    push es
    mov ax, VGA_SEG
    mov es, ax
    call mcur_ptr
    mov si, cur_bg
    mov dx, 8
.row:
    mov cx, 8
.col:
    mov al, [si]
    mov [es:di], al
    inc si
    inc di
    dec cx
    jnz .col
    add di, SCR_W - 8
    dec dx
    jnz .row
    pop es
    popa
    ret

mcur_show:
    pusha
    push es
    mov ax, VGA_SEG
    mov es, ax
    call mcur_ptr
    mov si, cur_bg
    mov dx, 8
.srow:
    mov cx, 4
.scol:
    mov ax, [es:di]
    mov [si], ax
    add si, 2
    add di, 2
    dec cx
    jnz .scol
    add di, SCR_W - 8
    dec dx
    jnz .srow

    call mcur_ptr
    mov si, cursor_bmp
    mov dx, 8
.drow:
    mov cx, 8
.dcol:
    mov al, [si]
    test al, al
    jz .skip
    cmp al, 2
    je .white
    mov byte [es:di], C_BLACK
    jmp .skip
.white:
    mov byte [es:di], C_WHITE
.skip:
    inc si
    inc di
    dec cx
    jnz .dcol
    add di, SCR_W - 8
    dec dx
    jnz .drow
    pop es
    popa
    ret

; mcur_move : AX=dx  BX=dy
mcur_move:
    pusha
    call mcur_hide
    add [cur_x], ax
    cmp word [cur_x], 0
    jge .x1
    mov word [cur_x], 0
.x1:
    cmp word [cur_x], SCR_W - 8
    jle .x2
    mov word [cur_x], SCR_W - 8
.x2:
    add [cur_y], bx
    cmp word [cur_y], 0
    jge .y1
    mov word [cur_y], 0
.y1:
    cmp word [cur_y], BAR_Y - 8
    jle .y2
    mov word [cur_y], BAR_Y - 8
.y2:
    call mcur_show
    popa
    ret

; ------------------------------------------------------------
; data
; ------------------------------------------------------------
s_start:    db "Start", 0
s_ps2_ok:   db "PS2 OK", 0
s_ps2_no:   db "NO MS", 0
s_selected: db "Selected:", 0
s_i_term:   db "Term", 0
s_i_files:  db "Files", 0
s_i_wizard: db "Wizard", 0
s_i_setup:  db "Setup", 0
s_i_notes:  db "Notes", 0
s_i_info:   db "Info", 0
s_i_comp:   db "Computer", 0
s_i_web:    db "Browser", 0
s_i_games:  db "Games", 0

s_t_notes:  db "Notes", 0
s_t_games:  db "Games", 0
s_t_comp:   db "My Computer", 0
s_t_web:    db "Browser", 0

s_g1:       db "Guess the number", 0
s_g2:       db "Rock-Paper-Scissors", 0
s_g3:       db "Snake", 0
s_g4:       db "Minesweeper", 0
game_tab:
    dw s_g1, s_g2, s_g3, s_g4

s_up:       db "..", 0
s_empty:    db "(empty)", 0

s_w1:       db "DeePoint Browser 0.1", 0
s_w2:       db "No page loaded.", 0
s_w3:       db "Networking is next", 0
s_http:     db "http://", 0

; ---- start menu ----
menu_tab:
    dw s_t_notes, s_t_games, s_t_comp, s_t_web, s_m_exit
menu_act:
    dw 1, 2, 3, 4, 0xFFFF
s_m_exit:   db "Exit to shell", 0
s_s_notes:  db "Note", 0
s_s_games:  db "Game", 0
s_s_comp:   db "Comp", 0
s_s_web:    db "Web", 0
win_short_tab:
    dw s_s_notes, s_s_games, s_s_comp, s_s_web

; kind -> window id (0 = no window)
icon_win_id:
    db 0
    db 0
    db 0
    db 0
    db 1
    db 0
    db 3
    db 4
    db 2

cursor_bmp:
    db 1,0,0,0,0,0,0,0
    db 1,1,0,0,0,0,0,0
    db 1,2,1,0,0,0,0,0
    db 1,2,2,1,0,0,0,0
    db 1,2,2,2,1,0,0,0
    db 1,2,2,2,2,1,0,0
    db 1,2,2,1,1,1,1,0
    db 1,1,1,0,0,0,0,0

fr_x dw 0
fr_y dw 0
fr_w dw 0
fr_h dw 0
fr_c db 0
dc_x dw 0
dc_y dw 0
dc_c db 0
ds_col db 0
ds_yy dw 0
bg_y dw 0
ic_x dw 0
ic_y dw 0
ic_kind dw 0
ic_lbl dw 0
hit_lbl dw 0
hit_x dw 0
hit_y dw 0
hit_len dw 0
b3_x dw 0
b3_y dw 0
b3_w dw 0
b3_h dw 0
b3_s db 0
clk_h db 0
clk_m db 0
cur_x dw 0
cur_y dw 0
; ---- window manager state ----
wo_id dw 0
wo_i  db 0
wo_x  dw 0
wo_y  dw 0
wo_w  dw 0
wo_h  dw 0
dw_off dw 0
dw_id dw 0
dw_x  dw 0
dw_y  dw 0
dw_w  dw 0
dw_h  dw 0
cl_x  dw 0
cl_y  dw 0
cl_w  dw 0
cl_h  dw 0
cp_x  dw 0
cp_y  dw 0
cp_w  dw 0
ht_x  dw 0
ht_y  dw 0
ht_w  dw 0
ht_h  dw 0
mv_dx dw 0
mv_dy dw 0
drag_dx dw 0
drag_dy dw 0
nt_px dw 0
nt_py dw 0
nt_cnt dw 0
nt_cx dw 0
nt_si dw 0
nt_ch db 0
gi_y  dw 0
dc_num dw 0
win_focus db 0
win_drag  db 0xFF
hit_kind  dw 0
click_kind dw 0xFFFF
click_tick dw 0
menu_on   db 0
mn_i      dw 0
mn_res    db 0
desk_exit db 0
tb_i      dw 0
tb_x      dw 0
notes_buf times 208 db 0
notes_len dw 0
; ---- My Computer browser state ----
comp_dir    dw 0
comp_parent dw 0
comp_sel    db 0
comp_mode   db 0
comp_row    db 0
comp_total  db 0
comp_slot   db 0
comp_lba    dw 64
comp_idx    dw 0
comp_hit    db 0
comp_hit_attr db 0
comp_hit_id dw 0
comp_hit_name times 17 db 0
comp_name   times 17 db 0
comp_path   db 'A',':','\',0
            times 35 db 0
ce_attr     db 0
ce_buf      times 18 db 0
cd_str      dw 0
cd_y        dw 0
cd_icon     db 0
cl_tmp      dw 0
cl_slot     db 0
cr_lba      dw 0
cr_cyl      db 0
cr_head     db 0
cr_sec      db 0
cr_err      db 0
dir_buf     times 512 db 0
shf_tmp db 0
ms_ok   db 0
ms_cfg  db 0
ms_cyc  db 0
ms_b0   db 0
ms_b1   db 0
ms_b2   db 0
ms_btn  db 0
ms_dbg  times 4 db 0
ms_imr  db 0
cur_bg times 64 db 0

%include "font8x16.inc"












