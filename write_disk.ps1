$dir = Split-Path -Parent $MyInvocation.MyCommand.Definition
Set-Location $dir
$ErrorActionPreference = "Stop"

$imgPath = Join-Path $dir "test_floppy.img"
$bootPath = Join-Path $dir "boot.bin"
$kernelPath = Join-Path $dir "kernel.bin"
$guessPath = Join-Path $dir "guess.bin"
$rpsPath = Join-Path $dir "rps.bin"
$snakePath = Join-Path $dir "snake.bin"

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
if ($kernelBytes.Length -gt (17 * 512)) {
    throw "Kernel exceeds the 17-sector boot loader limit."
}
[Array]::Copy($kernelBytes, 0, $floppy, 512, $kernelBytes.Length)
Write-Host "Kernel written to LBA 1"

# 3. ���Ʋ�������Ϸ��ƫ�� 10240 (LBA 20)
$guessBytes = [System.IO.File]::ReadAllBytes($guessPath)
[Array]::Copy($guessBytes, 0, $floppy, 10240, $guessBytes.Length)
Write-Host "Guess game written to LBA 20"

# 4. ����ʯͷ��������ƫ�� 12288 (LBA 24)
$rpsBytes = [System.IO.File]::ReadAllBytes($rpsPath)
[Array]::Copy($rpsBytes, 0, $floppy, 12288, $rpsBytes.Length)
Write-Host "RPS game written to LBA 24"

# 5. ����̰���ߵ�ƫ�� 14336 (LBA 28)
$snakeBytes = [System.IO.File]::ReadAllBytes($snakePath)
[Array]::Copy($snakeBytes, 0, $floppy, 14336, $snakeBytes.Length)
Write-Host "Snake game written to LBA 28"

# 6. һ����д�����
[System.IO.File]::WriteAllBytes($imgPath, $floppy)
Write-Host "Floppy image built successfully!" -ForegroundColor Green
