; ============================================================
;  DeePoint 模块 ABI（内核与所有 .bin 模块共用）
;
;  模块镜像布局（硬约定）：
;    offset 0x0000 .. 0x003F   16 个 far 指针槽，由内核 mod_load 填充
;    offset 0x0040             模块入口（内核 call far seg:0x0040）
;
;  调用方式（模块侧）：call far [cs:槽偏移]
;  段约定：
;    进入模块时 DS = 0、ES = 0、SI = 参数字符串
;    模块自己把 DS/ES 切到自身段，数据用 [var] 正常寻址
;    模块返回前把 DS/ES 恢复成 0，用 retf 交还控制权
;    内核 API 一律内部切 DS = 0，因此模块不必为每次调用改段
; ============================================================

API_BASE      equ 0

API_PUTS      equ API_BASE + 0*4      ; ES:SI = NUL 串，打印
API_PUTC      equ API_BASE + 1*4      ; AL = 字符
API_GETKEY    equ API_BASE + 2*4      ; -> AX（AL=ASCII, AH=扫描码），阻塞
API_CLS       equ API_BASE + 3*4      ; 清屏
API_GETLVL    equ API_BASE + 4*4      ; -> AL 当前权限级别
API_SETLVL    equ API_BASE + 5*4      ; AL -> 设置级别（不校验，内核特权）
API_FSREAD    equ API_BASE + 6*4      ; AX=LBA, ES:BX=目标  -> CF=1 失败
API_FSWRITE   equ API_BASE + 7*4      ; AX=LBA, ES:BX=源    -> CF=1 失败
API_WIZTERM   equ API_BASE + 8*4      ; 进入内核 shell，直到 exit/back 后 retf
API_WIZELEV   equ API_BASE + 9*4      ; 保存身份并提到 kernel(5)
API_WIZREST   equ API_BASE + 10*4     ; 还原进入前身份
API_MODEXIT   equ API_BASE + 11*4     ; 预留
API_REBOOT    equ API_BASE + 12*4     ; 冷重启
API_PUTHEX    equ API_BASE + 13*4     ; AX = 值，打印 4 位十六进制
API_PUTBYTE   equ API_BASE + 14*4     ; AL = 值，打印 2 位十六进制
API_MAPSCAN   equ API_BASE + 15*4     ; BH = 扫描码 -> AL = ASCII
API_SLOTCNT   equ 16
