# Build DOS Wizard - RE rescue floppy image (ASCII only, safe on PS 5.1)
# usage: powershell -ExecutionPolicy Bypass -File .\mkrescue.ps1
$ErrorActionPreference = 'Stop'
$dir  = $PSScriptRoot
$nasm = 'C:\Program Files\NASM\nasm.exe'

$bootSrc = Join-Path $dir 'wizboot.asm'
$mainSrc = Join-Path $dir 'wizmain.asm'
$bootBin = Join-Path $dir 'wizboot.bin'
$mainBin = Join-Path $dir 'wizmain.bin'
$outImg  = Join-Path $dir 'wiz_rescue.img'

& $nasm -f bin -O2 $bootSrc -o $bootBin
if ($LASTEXITCODE -ne 0) { throw 'wizboot.asm assemble failed' }
& $nasm -f bin -O2 $mainSrc -o $mainBin
if ($LASTEXITCODE -ne 0) { throw 'wizmain.asm assemble failed' }

$b = [IO.File]::ReadAllBytes($bootBin)
$m = [IO.File]::ReadAllBytes($mainBin)

if ($b.Length -ne 512)  { throw ('boot sector = ' + $b.Length + ' B, must be 512') }
if ($m.Length -gt 3072) { throw ('payload = ' + $m.Length + ' B, limit 3072 (6 sectors)') }

$img = New-Object byte[] 1474560
[Array]::Copy($b, 0, $img, 0, 512)
[Array]::Copy($m, 0, $img, 512, $m.Length)

if ([int]$img[510] -ne 85)  { throw 'image missing 0x55 at offset 510' }
if ([int]$img[511] -ne 170) { throw 'image missing 0xAA at offset 511' }

[IO.File]::WriteAllBytes($outImg, $img)

'boot sector : ' + $b.Length + ' B'
'payload     : ' + $m.Length + ' B  (' + [math]::Ceiling($m.Length / 512) + ' sectors, limit 6)'
'image       : ' + $img.Length + ' B  signature 55 AA OK'
