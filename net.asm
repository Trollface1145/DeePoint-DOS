; ============================================================
; DeePoint 网络模块  net.asm
; 加载地址：0x1000:0000（线性 0x10000），入口偏移 0
; 网卡：NE2000 / DP8390 兼容，iobase=0x300，纯轮询（不用中断）
; 调用约定：内核 DS=0，SI = 参数字符串（"ping 10.0.2.2" 之类）
;          远调用 0x1000:0000，模块用 retf 返回
; 模块自包含：自带 putc/puts/十进制/十六进制输出，不调内核例程
; ============================================================
BITS 16
ORG 0

NE_BASE   equ 0x300
NE_DATA   equ 0x310          ; 远程 DMA 数据口（16 位）
NE_RESET  equ 0x31F

; ---- 寄存器偏移（页 0）----
CR        equ 0
PSTART    equ 1
PSTOP     equ 2
BNRY      equ 3
TPSR      equ 4
TBCR0     equ 5
TBCR1     equ 6
ISR       equ 7
RSAR0     equ 8
RSAR1     equ 9
RBCR0     equ 10
RBCR1     equ 11
NERCR       equ 12
TCR       equ 13
DCR       equ 14
IMR       equ 15
; ---- 页 1 ----
PAR0      equ 1
CURR      equ 7
MAR0      equ 8

PSTART_V  equ 0x46
PSTOP_V   equ 0x80
TX_PAGE   equ 0x40

; ==================== 入口 ====================
net_entry:
    push cs
    pop es
    mov di, arg_buf
    mov cx, 60
    rep movsb                    ; 参数从内核段(段0)拷进模块段
    push es
    pop ds
    mov byte [arg_buf + 60], 0

    call ne_init
    jc .init_fail

    mov si, arg_buf
    call skip_space
    cmp byte [si], 0
    je .do_info

    mov di, s_ping
    mov cx, 4
    push si
    repe cmpsb
    pop si
    je .do_ping

    mov di, s_resolve
    mov cx, 7
    push si
    repe cmpsb
    pop si
    je .do_resolve

    mov di, s_http
    mov cx, 4
    push si
    repe cmpsb
    pop si
    je .do_http

    mov si, s_usage
    call puts
    jmp .done

.do_ping:
    add si, 4
    call skip_space
    call parse_ip
    jc .bad_ip
    call do_ping
    jmp .done
.bad_ip:
    mov si, s_badip
    call puts
    jmp .done

.do_info:
    call show_info
    jmp .done

.do_resolve:
    add si, 7
    call skip_space
    cmp byte [si], 0
    je .usage_end
    mov [arg_ptr], si
    call do_resolve
    jmp .done

.do_http:
    add si, 4
    call skip_space
    cmp byte [si], 0
    je .usage_end
    mov [arg_ptr], si
    call do_http
    jmp .done

.usage_end:
    mov si, s_usage
    call puts
    jmp .done

.init_fail:
    mov si, s_noinit
    call puts
    jmp .done

.done:
    xor ax, ax
    mov ds, ax
    mov es, ax
    retf

; ==================== 输出例程 ====================
putc:
    push ax
    push bx
    push cx
    push dx
    mov ah, 0x0E
    mov bx, 0x0007
    int 0x10
    pop dx
    pop cx
    pop bx
    pop ax
    ret

puts:
    push ax
    push si
.l:
    lodsb
    test al, al
    jz .d
    call putc
    jmp .l
.d:
    pop si
    pop ax
    ret

puthex:                          ; AL -> 两位十六进制
    push ax
    mov ah, al
    shr al, 4
    call .nib
    mov al, ah
    call .nib
    pop ax
    ret
.nib:
    and al, 0x0F
    add al, '0'
    cmp al, '9'
    jbe .out
    add al, 7
.out:
    call putc
    ret

puthex16:                        ; AX -> 四位
    push ax
    mov al, ah
    call puthex
    pop ax
    call puthex
    ret

putdec:                          ; AL -> 十进制（无前导 0）
    push ax
    push bx
    push cx
    push dx
    xor cx, cx
    mov bl, 10
.l:
    xor ah, ah
    div bl
    push ax
    inc cx
    test al, al
    jnz .l
.o:
    pop ax
    mov al, ah
    add al, '0'
    call putc
    loop .o
    pop dx
    pop cx
    pop bx
    pop ax
    ret

put_ip:                          ; 打印 ip_buf
    push ax
    push cx
    push si
    mov si, ip_buf
    mov cx, 4
.l:
    mov al, [si]
    call putdec
    inc si
    dec cx
    jz .d
    mov al, '.'
    call putc
    jmp .l
.d:
    pop si
    pop cx
    pop ax
    ret

put_mac:                         ; SI = 6 字节 MAC 指针
    push ax
    push cx
    push si
    mov cx, 6
.l:
    mov al, [si]
    call puthex
    inc si
    dec cx
    jz .d
    mov al, ':'
    call putc
    jmp .l
.d:
    pop si
    pop cx
    pop ax
    ret

skip_space:
    cmp byte [si], ' '
    jne .d
    inc si
    jmp skip_space
.d:
    ret

; 解析 "a.b.c.d" -> ip_buf，CF=1 失败
parse_ip:
    push ax
    push bx
    push cx
    push di
    mov di, ip_buf
    mov cx, 4
.part:
    xor bx, bx
.digit:
    mov al, [si]
    sub al, '0'
    cmp al, 9
    ja .digit_done
    mov [tmp_d], al
    mov ax, bx
    mov bl, 10
    mul bl
    xor bh, bh
    mov bl, [tmp_d]
    add ax, bx
    mov bx, ax
    inc si
    jmp .digit
.digit_done:
    mov [di], bl
    inc di
    dec cx
    jz .done
    cmp byte [si], '.'
    jne .bad
    inc si
    jmp .part
.done:
    clc
    jmp .out
.bad:
    stc
.out:
    pop di
    pop cx
    pop bx
    pop ax
    ret

; ==================== 寄存器访问 ====================
cr_write:                        ; AL = CR 值
    push dx
    mov dx, NE_BASE
    out dx, al
    pop dx
    ret

reg_out:                         ; AL = 偏移, AH = 值
    push dx
    mov dx, NE_BASE
    add dl, al
    mov al, ah
    out dx, al
    pop dx
    ret

reg_in:                          ; AL = 偏移 -> AL = 值
    push dx
    mov dx, NE_BASE
    add dl, al
    in al, dx
    pop dx
    ret

; ==================== 初始化 ====================
ne_init:
    ; 硬复位
    mov dx, NE_RESET
    in al, dx
    out dx, al
    mov al, 0x21                 ; STOP, page0, 无 DMA
    call cr_write
    mov cx, 0x1000
.dly:
    dec cx
    jnz .dly
    mov al, 0x21
    call cr_write
    mov al, ISR
    mov ah, 0xFF                 ; 清所有中断标志
    call reg_out
    mov al, IMR
    xor ah, ah
    call reg_out

    ; ---- 从 PROM 读 MAC（低字节有效，共 6 个字）----
    mov al, RSAR0
    xor ah, ah
    call reg_out
    mov al, RSAR1
    xor ah, ah
    call reg_out
    mov al, RBCR0
    mov ah, 12                   ; RBCR = 字节数本身
    call reg_out
    mov al, RBCR1
    xor ah, ah
    call reg_out
    mov al, DCR
    mov ah, 0x49                 ; 先切到 16 位字模式，PROM 才不重复字节
    call reg_out
    mov al, 0x0A                 ; 远程读
    call cr_write
    mov dx, NE_DATA
    mov di, mac_buf
    mov cx, 6
.rdmac:
    in ax, dx
    stosb
    loop .rdmac
    mov al, 0x21
    call cr_write

    ; MAC 全 0 / 全 FF 时回落到 QEMU 默认
    mov al, [mac_buf]
    cmp al, 0
    jne .chk_ff
    mov al, [mac_buf + 5]
    or al, [mac_buf + 4]
    jnz .mac_ok
    jmp .mac_fix
.chk_ff:
    cmp al, 0xFF
    jne .mac_ok
    mov al, [mac_buf + 5]
    cmp al, 0xFF
    jne .mac_ok
.mac_fix:
    mov si, default_mac
    mov di, mac_buf
    mov cx, 6
    rep movsb
.mac_ok:

    ; ---- 页 1：写 PAR / MAR / CURR ----
    mov al, 0x61                 ; STOP, page1
    call cr_write
    mov si, mac_buf
    mov cx, 6
    mov bl, PAR0
.pw:
    mov al, bl
    mov ah, [si]
    call reg_out
    inc si
    inc bl
    loop .pw
    mov bl, MAR0
    mov cx, 8
    mov ah, 0xFF
.mw:
    mov al, bl
    call reg_out
    inc bl
    loop .mw
    mov al, CURR
    mov ah, PSTART_V + 1
    call reg_out

    ; ---- 页 0：环缓冲 + 接收配置 ----
    mov al, 0x21
    call cr_write
    mov al, DCR
    mov ah, 0x49                 ; 16 位 DMA, FIFO 8
    call reg_out
    mov al, RBCR0
    xor ah, ah
    call reg_out
    mov al, RBCR1
    xor ah, ah
    call reg_out
    mov al, NERCR
    mov ah, 0x04                 ; 收广播
    call reg_out
    mov al, TCR
    xor ah, ah
    call reg_out
    mov al, PSTART
    mov ah, PSTART_V
    call reg_out
    mov al, PSTOP
    mov ah, PSTOP_V
    call reg_out
    mov al, BNRY
    mov ah, PSTART_V
    call reg_out
    mov al, ISR
    mov ah, 0xFF
    call reg_out
    mov al, IMR
    xor ah, ah
    call reg_out
    call ring_init               ; 环参数在最后统一落一次（QEMU 下靠前写会丢）

    ; 自检：ISR 应能读到复位标志(bit7 RST)；ISA 空槽读到 0xFF
    mov al, ISR
    call reg_in
    mov [isr_val], al
    mov al, ISR
    mov ah, 0xFF
    call reg_out
    cmp byte [isr_val], 0xFF
    je .no_card
    clc
    ret
.no_card:
    stc
    ret

; ==================== 环缓冲参数 ====================
; PSTART/PSTOP/BNRY 必须在最后落定，否则 QEMU 侧读回为 0
ring_init:
    mov al, 0x21
    call cr_write
    mov al, PSTART
    mov ah, PSTART_V
    call reg_out
    mov al, PSTOP
    mov ah, PSTOP_V
    call reg_out
    mov al, BNRY
    mov ah, PSTART_V
    call reg_out
    mov al, 0x22
    call cr_write
    ret

; ==================== 信息页 ====================
show_info:
    mov si, s_banner
    call puts
    mov si, s_mac
    call puts
    mov si, mac_buf
    call put_mac
    mov si, s_ip
    call puts
    mov si, my_ip
    mov di, ip_buf
    push si
    mov cx, 4
.cp:
    lodsb
    stosb
    loop .cp
    pop si
    call put_ip
    mov si, s_gw
    call puts
    mov si, gw_ip
    mov di, ip_buf
    mov cx, 4
.cp2:
    lodsb
    stosb
    loop .cp2
    call put_ip
    mov si, s_crlf
    call puts

    mov si, s_ring
    call puts
    call ring_init
    ; 我们写进芯片的环参数（PSTART/PSTOP 无可靠读回通路）
    mov al, PSTART_V
    call puthex
    mov al, ' '
    call putc
    mov al, PSTOP_V
    call puthex
    mov si, s_crlf
    call puts

    mov si, s_ring2
    call puts
    ; BNRY 在页 0
    mov al, 0x22
    call cr_write
    mov al, BNRY
    call reg_in
    call puthex
    mov al, ' '
    call putc
    ; CURR 在页 1
    mov al, 0x62
    call cr_write
    mov al, CURR
    call reg_in
    push ax
    mov al, 0x22
    call cr_write
    pop ax
    call puthex
    mov si, s_crlf
    call puts

    mov si, s_usage
    call puts
    ret

; ==================== 发送一帧 ====================
; DI = 缓冲, CX = 长度（偶数，>=60）
ne_send:
    push ax
    push bx
    push cx
    push dx
    push si
    mov dx, NE_BASE
    mov bx, 0x8000
.wait:
    in al, dx
    test al, 0x04                ; TXP
    jz .go
    dec bx
    jnz .wait
    stc
    jmp .out
.go:
    mov al, ISR
    mov ah, 0x0F                 ; 清 PTX/TXE/TDC 等
    call reg_out
    mov al, 0x22
    call cr_write
    mov al, RSAR0
    xor ah, ah
    call reg_out
    mov al, RSAR1
    mov ah, TX_PAGE
    call reg_out
    mov ax, cx
    mov [rx_tmp], ax
    mov al, RBCR0
    mov ah, [rx_tmp]
    call reg_out
    mov al, RBCR1
    mov ah, [rx_tmp + 1]
    call reg_out
    mov al, 0x12                 ; 远程写
    call cr_write
    mov dx, NE_DATA
    mov si, di
    push cx
    shr cx, 1
    rep outsw
    pop cx
    mov al, 0x22
    call cr_write
    mov ax, cx
    mov al, TBCR0
    mov ah, cl
    call reg_out
    mov al, TBCR1
    mov ah, ch
    call reg_out
    mov al, TPSR
    mov ah, TX_PAGE
    call reg_out
    mov al, 0x26                 ; START | TXEN
    call cr_write
    clc
.out:
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ==================== 收一帧 ====================
; 成功：CF=0, CX=长度, 数据在 rx_buf
ne_recv:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    push es

    mov al, 0x62                 ; page1
    call cr_write
    mov al, CURR
    call reg_in
    mov bl, al
    mov al, 0x22                 ; page0
    call cr_write
    mov al, BNRY
    call reg_in
    inc al
    cmp al, PSTOP_V
    jb .nowrap
    mov al, PSTART_V
.nowrap:
    cmp al, bl                   ; BNRY+1 == CURR -> 空
    je .empty
    mov [rx_page], al

    ; 读 4 字节头
    mov al, RSAR0
    xor ah, ah
    call reg_out
    mov al, RSAR1
    mov ah, [rx_page]
    call reg_out
    mov al, RBCR0
    mov ah, 4
    call reg_out
    mov al, RBCR1
    xor ah, ah
    call reg_out
    mov al, 0x0A
    call cr_write
    mov dx, NE_DATA
    in ax, dx
    mov [rx_hdr], ax
    in ax, dx
    mov [rx_hdr + 2], ax
    mov al, 0x22
    call cr_write

    ; 推进 BNRY（好坏包都要推进，否则会卡死）
    mov al, [rx_hdr + 1]
    dec al
    cmp al, PSTART_V - 1
    jae .bn_ok
    mov al, PSTOP_V - 1
.bn_ok:
    mov ah, al
    mov al, BNRY
    call reg_out

    mov al, [rx_hdr]
    test al, 1                   ; 接收状态 bit0
    jz .empty

    mov cx, [rx_hdr + 2]
    sub cx, 4
    jbe .empty
    cmp cx, 1600
    ja .empty
    mov [rx_tmp], cx

    ; 远程读净荷（跳过 4 字节包头，RSAR = page<<8 + 4）
    mov al, RSAR0
    mov ah, 4
    call reg_out
    mov al, RSAR1
    mov ah, [rx_page]
    call reg_out
    mov ax, [rx_tmp]
    mov [rx_tmp2], ax
    mov al, RBCR0
    mov ah, [rx_tmp2]
    call reg_out
    mov al, RBCR1
    mov ah, [rx_tmp2 + 1]
    call reg_out
    mov al, 0x0A
    call cr_write

    push ds
    pop es
    mov dx, NE_DATA
    mov di, rx_buf
    mov cx, [rx_tmp]
    inc cx
    shr cx, 1
    rep insw

    mov al, 0x22
    call cr_write
    mov cx, [rx_tmp]
    mov [rx_len], cx             ; 长度走变量（CX 在 .out 会被 pop 恢复）
    clc
    jmp .out

.empty:
    stc
.out:
    pop es
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ==================== 校验和 ====================
; SI = 起点, CX = 字节数（偶数） -> BX = 和（可直接取反当校验和）
sum16:
    push ax
    push cx
    push si
    xor bx, bx
    shr cx, 1
    jcxz .done
.l:
    lodsw
    add bx, ax
    adc bx, 0
    loop .l
    adc bx, 0
.done:
    pop si
    pop cx
    pop ax
    ret

; ==================== ARP 解析 ====================
; 目标 IP 在 ip_buf，成功则 peer_mac 就绪
arp_resolve:
    push ax
    push cx
    push dx
    push si
    push di
    ; 构造 ARP 请求
    mov di, frame
    mov cx, 60
    xor al, al
    rep stosb
    mov di, frame
    mov al, 0xFF
    mov cx, 6
    rep stosb                    ; 目的 MAC = 广播
    mov si, mac_buf
    mov cx, 6
    rep movsb                    ; 源 MAC
    mov byte [di], 0x08
    inc di
    mov byte [di], 0x06
    inc di
    mov word [di], 0x0100        ; htype = 1
    add di, 2
    mov word [di], 0x0008        ; ptype = 0x0800
    add di, 2
    mov byte [di], 6
    inc di
    mov byte [di], 4
    inc di
    mov word [di], 0x0100        ; op = 1 请求
    add di, 2
    mov si, mac_buf
    mov cx, 6
    rep movsb
    mov si, my_ip
    mov cx, 4
    rep movsb
    mov cx, 6
    xor al, al
    rep stosb                    ; 目标 MAC 全 0
    mov si, ip_buf
    mov cx, 4
    rep movsb                    ; 目标 IP

    mov di, frame
    mov cx, 60
    call ne_send
    jc .fail

    ; 等回复，最多 36 tick（约 2 秒）
    call tick_now
    mov [tmo], ax
.try:
    call ne_recv
    jc .next
    call arp_match
    jnc .got
.next:
    call tick_now
    sub ax, [tmo]
    cmp ax, 36
    jb .try
.fail:
    stc
    jmp .out
.got:
    clc
.out:
    pop di
    pop si
    pop dx
    pop cx
    pop ax
    ret

; 检查 rx_buf 是否是给我们的 ARP 回复；AL 返回前先填 peer_mac
arp_match:
    push ax
    push cx
    push si
    push di
    mov si, rx_buf
    cmp word [si + 12], 0x0608   ; 0x0806
    jne .no
    cmp word [si + 20], 0x0200   ; op = 2（线上是 00 02，读成字为 0x0200）
    jne .no
    mov di, ip_buf
    mov si, rx_buf + 28
    mov cx, 4
    repe cmpsb
    jne .no
    mov si, rx_buf + 22          ; 发送方 MAC
    mov di, peer_mac
    mov cx, 6
    rep movsb
    clc
    jmp .out
.no:
    stc
.out:
    pop di
    pop si
    pop cx
    pop ax
    ret

; ==================== ICMP echo ====================
do_ping:
    call arp_resolve
    jc .noarp
    mov si, s_resolved
    call puts
    mov si, peer_mac
    call put_mac
    mov si, s_crlf
    call puts

    mov byte [seq], 1
    mov byte [got], 0
    mov cx, 3
.pl:
    push cx
    call icmp_send
    call icmp_wait
    pop cx
    inc byte [seq]
    loop .pl

    cmp byte [got], 0
    je .noreply
    mov si, s_stat1
    call puts
    mov al, [got]
    call putdec
    mov si, s_stat2
    call puts
    clc
    ret
.noreply:
    mov si, s_noreply
    call puts
    stc
    ret
.noarp:
    mov si, s_noarp
    call puts
    stc
    ret

icmp_send:
    push ax
    push cx
    push si
    push di
    mov di, frame
    mov cx, 74
    xor al, al
    rep stosb
    mov di, frame
    mov si, peer_mac
    mov cx, 6
    rep movsb
    mov si, mac_buf
    mov cx, 6
    rep movsb
    mov byte [di], 0x08
    inc di
    mov byte [di], 0x00
    inc di
    ; IP 头
    mov byte [di], 0x45
    inc di
    xor al, al
    stosb                        ; TOS
    mov word [di], 0x3C00        ; 总长 60
    add di, 2
    mov word [di], 0x0100        ; ID
    add di, 2
    mov word [di], 0
    add di, 2
    mov byte [di], 64            ; TTL
    inc di
    mov byte [di], 1             ; proto ICMP
    inc di
    mov word [di], 0             ; 校验和先置 0
    add di, 2
    mov si, my_ip
    mov cx, 4
    rep movsb
    mov si, ip_buf
    mov cx, 4
    rep movsb
    ; ICMP 头
    mov byte [di], 8             ; echo request
    inc di
    mov byte [di], 0
    inc di
    mov word [di], 0
    add di, 2
    mov word [di], 0x4B00        ; id
    add di, 2
    mov al, [seq]
    mov [di], al
    inc di
    xor al, al
    stosb                        ; seq 高字节
    ; 载荷 32 字节
    mov cx, 32
    mov al, 0x41
.pl:
    stosb
    inc al
    loop .pl

    ; IP 校验和（14+? -> IP 头从 frame+14 起 20 字节）
    mov si, frame + 14
    mov cx, 20
    call sum16
    not bx
    mov [frame + 24], bx
    ; ICMP 校验和（frame+34 起 40 字节）
    mov si, frame + 34
    mov cx, 40
    call sum16
    not bx
    mov [frame + 36], bx

    mov di, frame
    mov cx, 74
    call ne_send
    pop di
    pop si
    pop cx
    pop ax
    ret

icmp_wait:
    push ax
    push cx
    call tick_now
    mov [tmo], ax
.w:
    call ne_recv
    jc .n
    call icmp_match
    jnc .ok
.n:
    call tick_now
    sub ax, [tmo]
    cmp ax, 36
    jb .w
    jmp .out
.ok:
    mov si, s_reply
    call puts
    call put_ip
    mov si, s_bytes
    call puts
    mov al, byte [rx_len]
    call putdec
    mov si, s_seq
    call puts
    mov al, [seq]
    call putdec
    mov si, s_ttl
    call puts
    mov al, [rx_buf + 22]        ; 回复的 TTL 字段
    call putdec
    mov si, s_crlf
    call puts
    inc byte [got]
.out:
    pop cx
    pop ax
    ret

icmp_match:
    push ax
    push cx
    push si
    push di
    cmp word [rx_len], 42
    jb .no
    mov si, rx_buf
    cmp word [si + 12], 0x0008   ; 0x0800
    jne .no
    cmp byte [si + 23], 1        ; proto
    jne .no
    cmp byte [si + 34], 0        ; echo reply
    jne .no
    mov di, ip_buf
    mov si, rx_buf + 26          ; 源 IP
    mov cx, 4
    repe cmpsb
    jne .no
    clc
    jmp .out
.no:
    stc
.out:
    pop di
    pop si
    pop cx
    pop ax
    ret

; [0x046C] 低 16 位作为时基
tick_now:
    push ds
    xor ax, ax
    mov ds, ax
    mov ax, [0x046C]
    pop ds
    ret

; ==================== UDP / DNS / TCP 支持 ====================
; 说明：本段全部使用 16 位运算；TCP 序号按 32 位存储但只在低 4 字节里累加，
;       一次会话远小于 64 KB，不涉及序号回绕。

; ---- 大端写入 ----
wr_be16:                          ; AX = 值 -> [DI]，DI += 2
    xchg al, ah
    stosw
    ret

wr_be32:                          ; [wr_ptr] 处的 dword -> [DI]（大端），DI += 4
    push ax
    push bx
    mov bx, [wr_ptr]
    mov ax, [bx + 2]
    xchg al, ah
    stosw
    mov ax, [bx]
    xchg al, ah
    stosw
    pop bx
    pop ax
    ret

; ---- 累加校验和：BX += sum(DS:SI, CX 字节)，CX 必须为偶数 ----
sum_acc:
    push ax
    push cx
    push si
.l:
    cmp cx, 2
    jb .d
    mov ax, [si]
    add bx, ax
    adc bx, 0
    add si, 2
    sub cx, 2
    jmp .l
.d:
    pop si
    pop cx
    pop ax
    ret

; ---- 装以太网 + IP 头并发送 ----
; 入：pl_len（IP 载荷字节数）、ip_proto、peer_mac、ip_buf
ip_wrap:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov di, frame
    mov si, peer_mac
    mov cx, 6
    rep movsb
    mov si, mac_buf
    mov cx, 6
    rep movsb
    mov byte [di], 0x08
    mov byte [di + 1], 0x00

    mov byte [frame + 14], 0x45
    mov byte [frame + 15], 0x00
    mov ax, [pl_len]
    add ax, 20
    mov [ip_tot], ax
    xchg al, ah
    mov [frame + 16], ax
    mov word [frame + 18], 0x0100 ; ID = 1
    mov word [frame + 20], 0
    mov byte [frame + 22], 64
    mov al, [ip_proto]
    mov [frame + 23], al
    mov word [frame + 24], 0
    mov si, my_ip
    mov di, frame + 26
    mov cx, 4
    rep movsb
    mov si, ip_buf
    mov cx, 4
    rep movsb

    mov si, frame + 14
    mov cx, 20
    call sum16
    not bx
    mov [frame + 24], bx

    mov cx, [ip_tot]
    add cx, 14
    cmp cx, 60
    jae .lens
    mov cx, 60
.lens:
    test cx, 1
    jz .send
    inc cx
.send:
    mov di, frame
    call ne_send
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---- 域名编码：SI 字符串 -> DI 标签序列，末尾补 0 ----
dn_encode:
    mov [dn_out], di
.lab:
    mov [dn_lenpos], di
    inc di
    xor cx, cx
.ch:
    mov al, [si]
    test al, al
    jz .last
    cmp al, '.'
    je .dot
    stosb
    inc si
    inc cx
    jmp .ch
.dot:
    inc si
    push di
    mov di, [dn_lenpos]
    mov al, cl
    mov [di], al
    pop di
    cmp byte [si], 0
    je .fin
    jmp .lab
.last:
    push di
    mov di, [dn_lenpos]
    mov al, cl
    mov [di], al
    pop di
.fin:
    xor al, al
    stosb
    ret

; ---- 跳过 DNS 名字（支持压缩指针）：SI 前进 ----
skip_name:
    mov al, [si]
    test al, al
    jz .zero
    and al, 0xC0
    cmp al, 0xC0
    je .ptr
    mov al, [si]
    xor ah, ah
    inc si
    add si, ax
    jmp skip_name
.ptr:
    add si, 2
    ret
.zero:
    inc si
    ret

; ---- DNS 查询：arg_ptr 指向域名，成功后 ip_buf = 结果 ----
dns_lookup:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov si, dns_ip
    mov di, ip_buf
    mov cx, 4
    rep movsb
    call arp_peer
    jc .fail

    ; 头部 12 字节清零
    mov di, frame + 42
    mov cx, 12
    xor al, al
    rep stosb
    mov ax, [qid]
    inc ax
    mov [qid], ax
    xchg al, ah
    mov [frame + 42], ax
    mov byte [frame + 44], 0x01   ; flags: RD
    mov byte [frame + 47], 0x01   ; QDCOUNT = 1

    mov si, [arg_ptr]
    mov di, frame + 54
    call dn_encode
    mov word [di], 0x0100         ; QTYPE = A
    add di, 2
    mov word [di], 0x0100         ; QCLASS = IN
    add di, 2
    mov ax, di
    sub ax, frame + 42
    mov [dn_total], ax

    ; UDP 头
    mov di, frame + 34
    mov ax, [lport]
    call wr_be16
    mov ax, 53
    call wr_be16
    mov ax, [dn_total]
    add ax, 8
    call wr_be16
    xor ax, ax
    call wr_be16
    mov ax, [dn_total]
    add ax, 8
    mov [pl_len], ax
    mov byte [ip_proto], 17
    call ip_wrap

    call tick_now
    mov [tmo], ax
.wait:
    call ne_recv
    jc .next
    call dns_parse
    jnc .ok
.next:
    call tick_now
    sub ax, [tmo]
    cmp ax, 55                    ; 约 3 秒
    jb .wait
.fail:
    stc
    jmp .out
.ok:
    clc
.out:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---- 解析 DNS 响应：成功则 ip_buf = A 记录 ----
dns_parse:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    cmp word [rx_buf + 12], 0x0008 ; eth type 0x0800
    jne .no
    cmp byte [rx_buf + 23], 17
    jne .no
    mov ax, [rx_buf + 34]          ; 源端口 53
    cmp ax, 0x3500
    jne .no
    mov ax, [qid]
    xchg al, ah
    cmp [rx_buf + 42], ax
    jne .no
    cmp word [rx_buf + 48], 0x0000 ; ANCOUNT
    je .no

    mov si, rx_buf + 54
    call skip_name
    add si, 4
    mov cx, [rx_buf + 48]
    xchg cl, ch
.ans:
    call skip_name
    cmp word [si], 0x0100          ; type A
    jne .skip
    cmp word [si + 8], 0x0400      ; rdlength 4
    jne .skip
    add si, 10
    mov di, ip_buf
    push cx
    mov cx, 4
    rep movsb
    pop cx
    clc
    jmp .out
.skip:
    mov ax, [si + 8]
    xchg al, ah
    add si, 10
    add si, ax
    loop .ans
.no:
    stc
.out:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---- 打印 DNS 结果 ----
do_resolve:
    call dns_lookup
    jc .fail
    mov si, s_res
    call puts
    mov si, [arg_ptr]
    call puts
    mov si, s_arrow
    call puts
    call put_ip
    mov si, s_crlf
    call puts
    ret
.fail:
    mov si, s_dnsfail
    call puts
    ret

; ---- TCP 发一段：AL = flags，CX = 载荷长度（载荷已在 frame+54） ----
tcp_xmit:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov [tcp_plen], cx
    mov [t_flags], al
    mov di, frame + 34
    mov ax, [lport]
    call wr_be16
    mov ax, [srv_port]
    call wr_be16
    mov word [wr_ptr], my_seq
    call wr_be32
    mov word [wr_ptr], srv_seq
    call wr_be32
    mov ax, [tcp_plen]
    add ax, 20
    mov [tcp_len], ax
    mov al, 0x50                  ; 数据偏移 5 个字
    stosb
    mov al, [t_flags]
    stosb
    mov ax, 0x2000                ; 窗口 8192
    xchg al, ah
    stosw
    mov word [di], 0
    add di, 2
    mov word [di], 0
    add di, 2

    xor bx, bx
    mov si, my_ip
    mov cx, 4
    call sum_acc
    mov si, ip_buf
    mov cx, 4
    call sum_acc
    mov ax, 0x0600                ; 伪头 `00 06` 按小端字累加
    add bx, ax
    adc bx, 0
    mov ax, [tcp_len]             ; 长度字段同样按线上字节（大端）累加
    xchg al, ah
    add bx, ax
    adc bx, 0
    mov si, frame + 34
    mov cx, [tcp_len]
    test cx, 1
    jz .ev
    inc cx
.ev:
    call sum_acc
    not bx
    mov [frame + 50], bx

    mov ax, [tcp_len]
    mov [pl_len], ax
    mov byte [ip_proto], 6
    call ip_wrap
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret

; ---- 取 16 位大端 -> AX：SI ----
get_be16:
    mov ax, [si]
    xchg al, ah
    ret

; ---- 打印一段 TCP 载荷 ----
print_payload:
    push ax
    push cx
    push si
.l:
    cmp cx, 0
    je .d
    cmp word [cnt_left], 0
    je .d
    mov al, [si]
    inc si
    dec cx
    dec word [cnt_left]
    cmp al, 13
    je .l
    cmp al, 10
    jne .n
    push ax
    mov al, 13
    call putc
    pop ax
    call putc
    jmp .l
.n:
    cmp al, 32
    jb .l
    call putc
    jmp .l
.d:
    pop si
    pop cx
    pop ax
    ret

; ---- HTTP：arg_ptr = 域名或点分 IP ----
do_http:
    push ax
    push bx
    push cx
    push dx
    push si
    push di
    mov al, [arg_ptr]
    cmp al, '0'
    jb .byname
    cmp al, '9'
    ja .byname
    mov si, [arg_ptr]
    call parse_ip
    jc .badip
    jmp .have_ip
.byname:
    call dns_lookup
    jc .dnsfail
.have_ip:
    mov si, s_conn
    call puts
    call put_ip
    mov si, s_crlf
    call puts
    call arp_peer
    jc .noarp

    ; ---- SYN ----
    mov word [my_seq], 0x2000
    mov word [my_seq + 2], 0
    mov word [srv_seq], 0
    mov word [srv_seq + 2], 0
    xor cx, cx
    mov al, 0x02
    call tcp_xmit
    inc word [my_seq]
    call tick_now
    mov [tmo], ax
.syn_wait:
    call ne_recv
    jc .syn_next
    cmp word [rx_buf + 12], 0x0008
    jne .syn_next
    cmp byte [rx_buf + 23], 6
    jne .syn_next
    mov si, rx_buf + 34
    call get_be16
    cmp ax, [srv_port]             ; 源端口 80
    jne .syn_next
    mov si, rx_buf + 47
    mov al, [si]
    and al, 0x12
    cmp al, 0x12
    jne .syn_next
    ; ACK 号必须等于我方 seq（低 16 位在 +44）
    mov ax, [rx_buf + 44]
    xchg al, ah
    cmp ax, [my_seq]
    jne .syn_next
    ; 记录对端 ISN（+40 = 低 16 位，+38 = 高 16 位）
    mov ax, [rx_buf + 40]
    xchg al, ah
    mov [srv_seq], ax
    mov ax, [rx_buf + 38]
    xchg al, ah
    mov [srv_seq + 2], ax
    inc word [srv_seq]
    jnz .syn_ok
    inc word [srv_seq + 2]
.syn_ok:
    ; ---- 发 ACK ----
    xor cx, cx
    mov al, 0x10
    call tcp_xmit
    jmp .req
.syn_next:
    call tick_now
    sub ax, [tmo]
    cmp ax, 110
    jb .syn_wait
    mov si, s_synfail
    call puts
    jmp .ret

    ; ---- HTTP 请求 ----
.req:
    mov di, frame + 54
    mov si, s_get
    call str_cat
    mov si, [arg_ptr]
    call str_cat
    mov si, s_hdr_end
    call str_cat
    mov ax, di
    sub ax, frame + 54
    mov cx, ax
    mov al, 0x18                  ; PSH | ACK
    call tcp_xmit
    mov ax, [my_seq]              ; 发完再推进 seq
    add ax, cx
    adc word [my_seq + 2], 0
    mov [my_seq], ax
    mov word [cnt_left], 1500
    call tick_now
    mov [tmo], ax

    ; ---- 收数据 ----
.recv:
    call ne_recv
    jc .rnext
    cmp word [rx_buf + 12], 0x0008
    jne .rnext
    cmp byte [rx_buf + 23], 6
    jne .rnext
    mov si, rx_buf + 34
    call get_be16
    cmp ax, [srv_port]
    jne .rnext
    ; IP 总长
    mov si, rx_buf + 16
    call get_be16
    mov [ip_tot], ax
    sub ax, 40
    jbe .nopay
    mov [dlen], ax
    ; 更新 srv_seq = seq + dlen
    mov ax, [rx_buf + 40]
    xchg al, ah
    mov [srv_seq], ax
    mov ax, [rx_buf + 38]
    xchg al, ah
    mov [srv_seq + 2], ax
    mov ax, [dlen]
    add [srv_seq], ax
    adc word [srv_seq + 2], 0
    ; 打印
    mov si, rx_buf + 54
    mov cx, [dlen]
    call print_payload
    mov al, [rx_buf + 47]
    test al, 1
    jz .no_fin
    mov byte [fin_flag], 1
.no_fin:
    ; 回 ACK
    xor cx, cx
    mov al, 0x10
    call tcp_xmit
    jmp .rnext
.nopay:                           ; 无净荷：只有带 FIN 才结束会话
    mov al, [rx_buf + 47]
    test al, 1
    jz .rnext
    mov ax, [rx_buf + 40]         ; FIN 段只有 seq 要推进
    xchg al, ah
    mov [srv_seq], ax
    mov ax, [rx_buf + 38]
    xchg al, ah
    mov [srv_seq + 2], ax
    inc word [srv_seq]
    jnz .fin_ack
    inc word [srv_seq + 2]
.fin_ack:
    xor cx, cx
    mov al, 0x10
    call tcp_xmit
    jmp .done_tcp
.rnext:
    cmp byte [fin_flag], 0
    jne .done_tcp
    call tick_now
    sub ax, [tmo]
    cmp ax, 200
    jb .recv
    mov si, s_tmo
    call puts
    jmp .ret
.done_tcp:
    mov si, s_done
    call puts
.ret:
    pop di
    pop si
    pop dx
    pop cx
    pop bx
    pop ax
    ret
.badip:
    mov si, s_badip
    call puts
    jmp .ret
.dnsfail:
    mov si, s_dnsfail
    call puts
    jmp .ret
.noarp:
    mov si, s_noarp
    call puts
    jmp .ret

; ---- 决定下一跳 MAC：同网段 ARP 目标，否则 ARP 网关 ----
; 入：ip_buf = 目标 IP；出：peer_mac 就绪，CF=1 失败
arp_peer:
    push ax
    push cx
    push si
    push di
    mov ax, [ip_buf]
    cmp ax, [my_ip]
    jne .notlocal
    mov al, [ip_buf + 2]
    cmp al, [my_ip + 2]
    jne .notlocal
    call arp_resolve
    jmp .out
.notlocal:
    mov si, ip_buf
    mov di, save_ip
    mov cx, 4
    rep movsb
    mov si, gw_ip
    mov di, ip_buf
    mov cx, 4
    rep movsb
    call arp_resolve
    pushf
    mov si, save_ip
    mov di, ip_buf
    mov cx, 4
    rep movsb
    popf
.out:
    pop di
    pop si
    pop cx
    pop ax
    ret

; ---- 追加字符串：SI -> DI（含结尾 0 之前） ----
str_cat:
    mov al, [si]
    test al, al
    jz .d
    stosb
    inc si
    jmp str_cat
.d:
    ret

; ==================== 数据 ====================
s_banner   db 13, 10, 'NE2000 @0x300 (DP8390, polled)', 13, 10, 0
s_mac      db '  MAC : ', 0
s_ip       db '  IP  : ', 0
s_gw       db '  GW  : ', 0
s_ring     db '  RING: PS/PT = ', 0
s_ring2    db '  RING: BNRY/CURR = ', 0
s_usage    db 'Usage: net | net ping <ip> | net resolve <name> | net http <host>', 13, 10, 0
s_noinit   db 'NE2000 not found at 0x300', 13, 10, 0
s_badip    db 'Bad IP address', 13, 10, 0
s_crlf     db 13, 10, 0
s_resolved db 'ARP: ', 0
s_noarp    db 'ARP: no reply from target', 13, 10, 0
s_noreply  db 'ICMP: no reply', 13, 10, 0
s_reply    db 'Reply from ', 0
s_bytes    db ': bytes=', 0
s_seq      db ' seq=', 0
s_ttl      db ' ttl=', 0
s_stat1    db 'Sent 3, received ', 0
s_stat2    db ' packets', 13, 10, 0
s_ping     db 'ping'
s_resolve  db 'resolve'
s_http     db 'http'
s_res      db 'Resolved: ', 0
s_arrow    db ' -> ', 0
s_dnsfail  db 'DNS: no answer', 13, 10, 0
s_conn     db 'TCP connect ', 0
s_synfail  db 'TCP: SYN timeout', 13, 10, 0
s_tmo      db 'TCP: read timeout', 13, 10, 0
s_done     db '-- closed --', 13, 10, 0
s_get      db 'GET / HTTP/1.0', 13, 10, 'Host: ', 0
s_hdr_end  db 13, 10, 13, 10, 0

default_mac db 0x52, 0x54, 0x00, 0x12, 0x34, 0x56
my_ip      db 10, 0, 2, 15
gw_ip      db 10, 0, 2, 2
dns_ip     db 10, 0, 2, 3
lport      dw 1024
srv_port   dw 80
qid        dw 0x1200
dn_total   dw 0
dn_out     dw 0
dn_lenpos  dw 0
pl_len     dw 0
ip_tot     dw 0
ip_proto   db 0
tcp_len    dw 0
tcp_plen   dw 0
t_flags    db 0
dlen       dw 0
fin_flag   db 0
cnt_left   dw 1200
wr_ptr     dw 0
my_seq     dd 0
srv_seq    dd 0
arg_ptr    dw 0
save_ip    times 4 db 0
ip_buf     times 4 db 0
mac_buf    times 6 db 0
peer_mac   times 6 db 0
isr_val    db 0
seq        db 0
got        db 0
rx_page    db 0
rx_tmp     dw 0
rx_tmp2    dw 0
tmo        dw 0
rx_len     dw 0
rx_hl      dw 0
tmp_d      db 0
rx_hdr     times 4 db 0
arg_buf    times 64 db 0
frame      times 96 db 0
rx_buf     times 1600 db 0
