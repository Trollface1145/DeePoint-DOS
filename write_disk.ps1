$dir = Split-Path -Parent $MyInvocation.MyCommand.Definition
Set-Location $dir
$ErrorActionPreference = "Stop"

$imgPath = Join-Path $dir "test_floppy.img"
$bootPath = Join-Path $dir "boot.bin"
$kernelPath = Join-Path $dir "kernel.bin"
$guessPath = Join-Path $dir "guess.bin"
$rpsPath = Join-Path $dir "rps.bin"
$snakePath = Join-Path $dir "snake.bin"
$netPath = Join-Path $dir "net.bin"

Write-Host "Building floppy image..."

# ���� 1.44MB �Ŀհ��ֽ����飨ȫ��Ϊ 0��
if (Test-Path -LiteralPath $imgPath) {
    $floppy = [System.IO.File]::ReadAllBytes($imgPath)
    if ($floppy.Length -ne 1474560) { throw "Existing floppy image size is invalid." }
    Write-Host "Preserving existing DPFS data" -ForegroundColor Cyan
} else {
    $floppy = New-Object byte[] 1474560
}

# 1. ��������������ƫ�� 0
$bootBytes = [System.IO.File]::ReadAllBytes($bootPath)
[Array]::Copy($bootBytes, 0, $floppy, 0, $bootBytes.Length)
Write-Host "MBR written to LBA 0"

# 2. �����ں˵�ƫ�� 512 (LBA 1)
$kernelBytes = [System.IO.File]::ReadAllBytes($kernelPath)
if ($kernelBytes.Length -gt (39 * 512)) {
    throw "Kernel exceeds the 39-sector boot loader limit."
}
[Array]::Copy($kernelBytes, 0, $floppy, 512, $kernelBytes.Length)
Write-Host "Kernel written to LBA 1"

# 3. ���Ʋ�������Ϸ��ƫ�� 20480 (LBA 40)
$guessBytes = [System.IO.File]::ReadAllBytes($guessPath)
[Array]::Copy($guessBytes, 0, $floppy, 20480, $guessBytes.Length)
Write-Host "Guess game written to LBA 40"

# 4. ����ʯͷ��������ƫ�� 22528 (LBA 44)
$rpsBytes = [System.IO.File]::ReadAllBytes($rpsPath)
[Array]::Copy($rpsBytes, 0, $floppy, 22528, $rpsBytes.Length)
Write-Host "RPS game written to LBA 44"

# 5. ����̰���ߵ�ƫ�� 24576 (LBA 48)
$snakeBytes = [System.IO.File]::ReadAllBytes($snakePath)
[Array]::Copy($snakeBytes, 0, $floppy, 24576, $snakeBytes.Length)
Write-Host "Snake game written to LBA 48"

# 6. Minesweeper module at LBA 56 (offset 28672), max 8 sectors
$minesPath = Join-Path $dir "mines.bin"
$minesBytes = [System.IO.File]::ReadAllBytes($minesPath)
if ($minesBytes.Length -gt (8 * 512)) {
    throw "Minesweeper module exceeds the 8-sector limit (4096 bytes)."
}
[Array]::Copy($minesBytes, 0, $floppy, 28672, $minesBytes.Length)
Write-Host "Minesweeper module written to LBA 56"

# 7. Net module at LBA 2700 (offset 1382400), track aligned, max 18 sectors
$netBytes = [System.IO.File]::ReadAllBytes($netPath)
if ($netBytes.Length -gt (18 * 512)) {
    throw "Net module exceeds the 18-sector track limit (9216 bytes)."
}
[Array]::Copy($netBytes, 0, $floppy, 1382400, $netBytes.Length)
Write-Host "Net module written to LBA 2700"

# 8. DOS Wizard module at LBA 2718 (offset 1391616), max 18 sectors
$wizPath = Join-Path $dir "wiz.bin"
$wizBytes = [System.IO.File]::ReadAllBytes($wizPath)
if ($wizBytes.Length -gt (18 * 512)) {
    throw "Wizard module exceeds the 18-sector track limit (9216 bytes)."
}
[Array]::Copy($wizBytes, 0, $floppy, 1391616, $wizBytes.Length)
Write-Host "Wizard module written to LBA 2718"

# 8. Desktop module at LBA 2736 (offset 1400832), max 18 sectors
$deskPath = Join-Path $dir "desk.bin"
$deskBytes = [System.IO.File]::ReadAllBytes($deskPath)
if ($deskBytes.Length -gt (18 * 512)) {
    throw "Desktop module exceeds the 18-sector track limit (9216 bytes)."
}
[Array]::Copy($deskBytes, 0, $floppy, 1400832, $deskBytes.Length)
Write-Host "Desktop module written to LBA 2736"

# 9. Write everything back
[System.IO.File]::WriteAllBytes($imgPath, $floppy)
Write-Host "Floppy image built successfully!" -ForegroundColor Green
