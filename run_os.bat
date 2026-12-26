@echo off
cd /d "%~dp0"

echo ====================================
echo    DeePoint DOS Build System (Modular)
echo ====================================
echo.

echo [1/11] Building MBR (boot.asm)...
nasm -f bin boot.asm -o boot.bin
if %errorlevel% neq 0 goto error

echo [2/11] Building Kernel (kernel.asm + fs.asm + sec.asm + mod.asm + pm.asm)...
nasm -f bin -O2 -w-ignore-label-redef-late kernel.asm -o kernel.bin
if %errorlevel% neq 0 goto error

echo [3/11] Building Guess Game (guess.asm)...
nasm -f bin -O2 guess.asm -o guess.bin
if %errorlevel% neq 0 goto error

echo [4/11] Building RPS Game (rps.asm)...
nasm -f bin -O2 rps.asm -o rps.bin
if %errorlevel% neq 0 goto error

echo [5/11] Building Snake Game (snake.asm)...
nasm -f bin -O2 -w-ignore-label-redef-late snake.asm -o snake.bin
if %errorlevel% neq 0 goto error

echo [6/11] Building Net module (net.asm)...
nasm -f bin -O2 net.asm -o net.bin
if %errorlevel% neq 0 goto error

echo [7/11] Building DOS Wizard module (wizard.asm)...
nasm -f bin -O2 wizard.asm -o wiz.bin
if %errorlevel% neq 0 goto error

echo [8/11] Building Desktop module (desk.asm)...
nasm -f bin -O2 desk.asm -o desk.bin
if %errorlevel% neq 0 goto error

echo [9/11] Verifying filesystem source (fs.asm)...
if not exist "%~dp0fs.asm" goto error
findstr /c:"fs_loop:" "%~dp0fs.asm" >nul
if %errorlevel% neq 0 goto error

echo [10/11] Building floppy image...
powershell -ExecutionPolicy Bypass -File "%~dp0write_disk.ps1"
if %errorlevel% neq 0 goto error

echo [11/11] Building DOS Wizard rescue disk...
powershell -ExecutionPolicy Bypass -File "%~dp0rescue\mkrescue.ps1"
if %errorlevel% neq 0 goto error

echo.
echo Starting QEMU with SeaBIOS + Audio + NE2000 + Rescue HDD...
"C:\Program Files\qemu\qemu-system-i386.exe" -L "C:\Program Files\qemu\share" -audiodev dsound,id=audio0 -machine pcspk-audiodev=audio0 -drive file=test_floppy.img,format=raw,if=floppy,index=0 -drive file=rescue\wiz_rescue.img,format=raw,if=ide,index=0 -device ne2k_isa,netdev=n0,iobase=0x300,irq=9 -netdev user,id=n0 -boot order=ac

echo.
echo QEMU exited.
pause
exit /b

:error
echo.
echo [ERROR] Build or write failed! Check errors above.
pause
