; ============================================================
;  保护模式：[pm] 命令
;    1) GDT + A20 + CR0.PE 切到 32 位
;    2) 建 IDT（256 项，含 #DE/#UD/#DF/#GP/#PF 专用门）
;    3) 故意触发 #DE 和 #UD，验证异常路径与 iret 返回
;    4) 退回实模式，用 BIOS 把记录打印出来
;  选择子：0x08 32 位代码 / 0x10 32 位数据 / 0x18 16 位代码 / 0x20 16 位数据
; ============================================================
PM_CS32 equ 0x08
PM_DS32 equ 0x10
PM_CS16 equ 0x18
PM_DS16 equ 0x20
; 16 位代码段的基址必须等于 PM_CS16 << 4。
; 理由：mov cr0 清 PE 的那一瞬间，CS 的基址从"描述符里的 base"变成"选择子<<4"。
; 两者相等时取指地址不变，PE 前后无缝过渡；不相等就会整体漂移，跑到野地址。
PM_CS16_BASE equ PM_CS16 * 16

pm_msg      db 13, 10, 'PM: loading GDT, enabling A20, setting CR0.PE ...', 13, 10, 0
pm_ret_ok   db 'PM: returned to real mode, 32-bit stage executed.', 13, 10, 0
pm_lbl_cr0  db '  CR0 = ', 0
pm_lbl_cs   db '  CS  = ', 0
pm_lbl_eax  db '  EAX = ', 0
pm_lbl_a20  db '  A20 = ', 0
pm_s_on     db 'ON', 13, 10, 0
pm_s_off    db 'OFF (payload wraps at 1MB)', 13, 10, 0
pm_lbl_idt  db '  IDT: 256 gates, #DE/#UD/#DF/#GP/#PF routed', 13, 10, 0
pm_lbl_t1   db '  trap1 #DE  ', 0
pm_lbl_t2   db '  trap2 #UD  ', 0
pm_lbl_int  db 'INT=', 0
pm_lbl_cseip db '  CS:EIP=', 0
pm_lbl_err  db '  ERR=', 0

pm_ok       db 0
pm_a20      db 0
pm_cs32     dw 0
pm_cr0      dd 0
pm_eax      dd 0
pm_ss16     dw 0
pm_sp16     dw 0

; ---- 异常记录槽：[+0]=向量 [+4]=EIP [+8]=ERR [+12]=CS ----
idt_slot0   times 16 db 0
idt_slot1   times 16 db 0
idt_ptr     dd 0
idt_fixlen  dd 2

; ---- GDT：5 个描述符，base 全 0 ----
pm_gdt:
    dq 0                                ; 0x00 空描述符
    dw 0xFFFF, 0x0000
    db 0x00, 0x9A, 0xCF, 0x00           ; 0x08 32 位代码，4G
    dw 0xFFFF, 0x0000
    db 0x00, 0x92, 0xCF, 0x00           ; 0x10 32 位数据，4G
    dw 0xFFFF, 0x0180
    db 0x00, 0x9A, 0x00, 0x00           ; 0x18 16 位代码，64K，base=0x180（见 PM_CS16_BASE）
    dw 0xFFFF, 0x0000
    db 0x00, 0x92, 0x00, 0x00           ; 0x20 16 位数据，64K
pm_gdt_end:

pm_gdtr:
    dw pm_gdt_end - pm_gdt - 1
    dd pm_gdt

pm_idt:     times 2048 db 0             ; 256 项 x 8 字节
pm_idtr:
    dw 2047
    dd pm_idt

; 实模式的中断表就是 0:0 起 256 项的 IVT。回实模式前必须把 IDTR 复位，
; 否则 lidt 留下的保护模式 IDT 会被继续用于实模式中断，int 10h 直接跑飞。
pm_real_idtr:
    dw 0x03FF
    dd 0

; ============================================================
; 实模式入口：保存栈 → 开 A20 → 装 GDT → 置 PE → 进 32 位
; ============================================================
pm_enter:
    mov si, pm_msg
    call print_str
    mov [pm_ss16], ss
    mov [pm_sp16], sp

    cli
    in al, 0x92                 ; Fast A20 Gate
    or al, 2
    and al, 0xFE                ; bit0 是快速复位，必须保持 0
    out 0x92, al

    lgdt [pm_gdtr]

    mov eax, cr0
    or eax, 1                   ; CR0.PE
    mov cr0, eax
    jmp dword PM_CS32:pm32_start ; 必须紧接着就是远跳，刷新 CS 描述符缓存

BITS 32
pm32_start:
    mov ax, PM_DS32
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    mov esp, 0x7000             ; PM 用独立栈。绝不能用 0x7C00：
                                ; call pm_enter 的返回地址就存在 0x7BFE-0x7BFF，
                                ; PM 里任何一次 call / 异常压栈都会把它铲掉，
                                ; 回实模式时 ret 就弹飞了。

    mov byte [pm_ok], 1
    xor eax, eax
    mov ax, cs
    mov [pm_cs32], ax
    mov eax, cr0
    mov [pm_cr0], eax
    mov eax, 0xDEADBEEF
    mov [pm_eax], eax

    ; A20 实测：1MB 以上与下面的 0x500 必须是两块内存
    mov dword [0x100500], 0xCAFEBABE
    mov dword [0x000500], 0xDEADBEEF
    cmp dword [0x100500], 0xCAFEBABE
    jne .noa20
    mov byte [pm_a20], 1
    jmp .idt
.noa20:
    mov byte [pm_a20], 0

.idt:
    call pm_idt_init

    ; ---- 陷阱测试 1：#DE（除零，F7 F1 两字节）----
    mov dword [idt_ptr], idt_slot0
    mov dword [idt_fixlen], 2
    xor eax, eax
    xor ecx, ecx
    div ecx

    ; ---- 陷阱测试 2：#UD（ud2，0F 0B 两字节）----
    mov dword [idt_ptr], idt_slot1
    mov dword [idt_fixlen], 2
    ud2

.back:
    mov ax, PM_DS16             ; 段寄存器先降到 16 位描述符（base 0，limit 64K）
    mov ds, ax
    mov es, ax
    mov fs, ax
    mov gs, ax
    mov ss, ax
    ; 0x18 这一段的基址是 0x180，所以段内偏移要减掉 0x180
    jmp dword PM_CS16:(pm16_stub - PM_CS16_BASE)

; ============================================================
; IDT 构建：先全填默认桩，再覆盖 5 个异常向量
; 入参 EDI = 表项地址，EDX = 处理程序 32 位偏移
; ============================================================
pm_idt_put:
    push eax
    mov eax, edx
    mov [edi], ax
    mov word [edi + 2], PM_CS32
    mov byte [edi + 4], 0
    mov byte [edi + 5], 0x8E    ; P=1 DPL=0 32 位中断门
    shr eax, 16
    mov [edi + 6], ax
    pop eax
    ret

pm_idt_init:
    pushad
    mov edi, pm_idt
    mov edx, isr_default
    mov ecx, 128
.fill:
    call pm_idt_put
    add edi, 8
    call pm_idt_put
    add edi, 8
    dec ecx
    jnz .fill

    mov edi, pm_idt + 0 * 8
    mov edx, isr00
    call pm_idt_put
    mov edi, pm_idt + 6 * 8
    mov edx, isr06
    call pm_idt_put
    mov edi, pm_idt + 8 * 8
    mov edx, isr08
    call pm_idt_put
    mov edi, pm_idt + 13 * 8
    mov edx, isr0D
    call pm_idt_put
    mov edi, pm_idt + 14 * 8
    mov edx, isr0E
    call pm_idt_put

    lidt [pm_idtr]
    popad
    ret

; ============================================================
; 异常入口：无错误码的先补 0，统一压成 [向量][ERR][EIP][CS]
; ============================================================
isr00:                          ; #DE 除零，无错误码
    push dword 0
    push dword 0
    jmp isr_common
isr06:                          ; #UD 非法指令，无错误码
    push dword 0
    push dword 6
    jmp isr_common
isr08:                          ; #DF 双错误，CPU 压了错误码
    push dword 8
    jmp isr_common
isr0D:                          ; #GP 通用保护，CPU 压了错误码
    push dword 13
    jmp isr_common
isr0E:                          ; #PF 缺页，CPU 压了错误码（CR2 = 出错地址）
    push dword 14
    jmp isr_common

isr_default:                    ; 未登记的向量：停机，避免三重故障无声重启
    cli
    hlt
    jmp $

isr_common:
    pushad
    mov ax, PM_DS32
    mov ds, ax
    mov edi, [idt_ptr]
    mov eax, [esp + 32]         ; 向量
    mov [edi], eax
    mov eax, [esp + 40]         ; EIP
    mov [edi + 4], eax
    mov eax, [esp + 36]         ; ERR
    mov [edi + 8], eax
    mov eax, [esp + 44]         ; CS
    mov [edi + 12], eax
    mov eax, [idt_fixlen]
    add [esp + 40], eax         ; 跳过故障指令，演示 iret 正常返回
    popad
    add esp, 8                  ; 弹掉向量与错误码
    iret

BITS 16
pm16_stub:
    mov eax, cr0
    and eax, 0xFFFFFFFE         ; 清 CR0.PE
    mov cr0, eax                ; 此刻 CS 基址 0x180 → 仍是 0x180，取指原地不动
    jmp 0x0000:pm16_back        ; 换成实模式真正的 0 基址，此后偏移 = 线性地址

pm16_back:
    xor ax, ax
    mov ds, ax
    mov es, ax
    mov ss, ax
    lidt [pm_real_idtr]         ; 复位 IDTR，实模式中断重新走 IVT（必须在 DS 归零之后）
    mov sp, [pm_sp16]           ; 回到 call pm_enter 时的栈
    sti
    call pm_report
    ret

; ============================================================
; 回到实模式后用 BIOS 打印 32 位阶段留下的证据
; ============================================================
pm_report:
    mov si, pm_ret_ok
    call print_str

    mov si, pm_lbl_cr0
    call print_str
    mov ax, [pm_cr0 + 2]
    call fs_leek_print_hex
    mov ax, [pm_cr0]
    call fs_leek_print_hex

    mov si, pm_lbl_cs
    call print_str
    mov ax, [pm_cs32]
    call fs_leek_print_hex
    mov si, newline_msg
    call print_str

    mov si, pm_lbl_eax
    call print_str
    mov ax, [pm_eax + 2]
    call fs_leek_print_hex
    mov ax, [pm_eax]
    call fs_leek_print_hex

    mov si, pm_lbl_a20
    call print_str
    cmp byte [pm_a20], 0
    je .a20_off
    mov si, pm_s_on
    jmp .a20_done
.a20_off:
    mov si, pm_s_off
.a20_done:
    call print_str

    mov si, pm_lbl_idt
    call print_str

    mov si, pm_lbl_t1
    call print_str
    mov bx, idt_slot0
    call pm_slot_line
    mov si, pm_lbl_t2
    call print_str
    mov bx, idt_slot1
    call pm_slot_line
    ret

; 入参 BX = 记录槽
pm_slot_line:
    push bx
    mov si, pm_lbl_int
    call print_str
    mov ax, [bx]
    call fs_leek_print_hex

    mov si, pm_lbl_cseip
    call print_str
    mov ax, [bx + 12]
    call fs_leek_print_hex
    mov al, ':'
    call print_char
    mov ax, [bx + 6]
    call fs_leek_print_hex
    mov ax, [bx + 4]
    call fs_leek_print_hex

    mov si, pm_lbl_err
    call print_str
    mov ax, [bx + 10]
    call fs_leek_print_hex
    mov ax, [bx + 8]
    call fs_leek_print_hex
    mov si, newline_msg
    call print_str
    pop bx
    ret
