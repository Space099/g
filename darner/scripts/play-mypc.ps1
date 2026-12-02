# Launcher that checks this PC, keeps everything on the drive you choose, then starts darner.exe with
# settings picked from the card it finds. ASCII only. Windows PowerShell 5.1 or PowerShell 7.
#
#   Play-MyPC.cmd                 check, then play
#   Play-MyPC.cmd -Check          only the checks and the command, nothing started
#   Play-MyPC.cmd -Setup          ask for the folders again
#   Play-MyPC.cmd -FrameGen 0     no frame generation (default: 2 on RTX 40 and 50 when it can work)
#   Play-MyPC.cmd -ForceSeriesS   the lighter Series S profile whatever the card
#
# What it does NOT do: it downloads nothing, changes no Windows setting and writes no registry key. It
# reads the card (nvidia-smi), RAM, Windows build, the hardware GPU scheduling flag and free disk space.
# It writes one file, mypc.settings.txt, beside itself (your two folders). Everything darner.exe writes
# (settings, logs, caches, saves) goes under DataDir via DARNER_HOME, so nothing lands on the system drive.
param(
    [switch]$Check,
    [switch]$Setup,
    [switch]$ForceSeriesS,
    [int]$FrameGen = -1,
    [switch]$Force,
    [Parameter(ValueFromRemainingArguments = $true)][string[]]$Extra
)
$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$file = Join-Path $root 'mypc.settings.txt'

function Say([string]$s, [string]$c = 'Gray') { Write-Host $s -ForegroundColor $c }
function Warn([string]$s) { Write-Host "WARNING: $s" -ForegroundColor Yellow }
function Fail([string]$s) { Write-Host "STOP: $s" -ForegroundColor Red; exit 2 }

# --- The two folders -------------------------------------------------------------------------------------
$cfg = @{}
if ((Test-Path -LiteralPath $file) -and -not $Setup) {
    foreach ($line in Get-Content -LiteralPath $file) {
        if ($line -match '^\s*([A-Za-z]+)\s*=\s*(.+?)\s*$') { $cfg[$Matches[1]] = $Matches[2].Trim('"') }
    }
}
if (-not $cfg.GameExe -or -not $cfg.DataDir) {
    Say 'First start: two folders are needed (put both on the fast drive).'
    $cfg.GameExe = (Read-Host 'Full path of your game_scarlett_master.exe').Trim('"').Trim()
    $cfg.DataDir = (Read-Host 'Folder for settings, logs, caches and saves (for example D:\Darner\data)').Trim('"').Trim()
    if (-not $cfg.GameExe -or -not $cfg.DataDir) { Fail 'both paths are needed.' }
    Set-Content -LiteralPath $file -Encoding ASCII -Value @("GameExe=$($cfg.GameExe)", "DataDir=$($cfg.DataDir)")
    Say "Saved in $file (delete it or use -Setup to change)."
}
if (-not (Test-Path -LiteralPath $cfg.GameExe -PathType Leaf)) { Fail "not found: $($cfg.GameExe) (use -Setup)" }
if ($cfg.GameExe -notmatch '\.exe$') { Fail 'the game path must end in .exe' }

# --- Find darner.exe: beside this launcher, in a build, or beside the game ---------------------------------
$exe = @(
    (Join-Path $root 'darner.exe'),
    (Join-Path $root 'target\release\darner.exe'),
    (Join-Path (Split-Path -Parent $cfg.GameExe) 'darner.exe')
) | Where-Object { Test-Path -LiteralPath $_ -PathType Leaf } | Select-Object -First 1
if (-not $exe) { Fail 'darner.exe not found beside this folder, in target\release, or beside the game. Build it or download a release you trust.' }

# --- The PC ----------------------------------------------------------------------------------------------
$build = [Environment]::OSVersion.Version.Build
$ramGiB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
$gpuName = ''; $vramMiB = 0
$smi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
if ($smi) {
    $q = & $smi.Source --query-gpu=name,memory.total --format=csv,noheader,nounits 2>$null | Select-Object -First 1
    if ($q -match '^\s*(.+?)\s*,\s*(\d+)\s*$') { $gpuName = $Matches[1]; $vramMiB = [int]$Matches[2] }
}
if (-not $gpuName) { Warn 'no NVIDIA card found through nvidia-smi: this fork is built and tested on NVIDIA only.'; $gpuName = 'unknown' }
$hags = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name HwSchMode -ErrorAction SilentlyContinue).HwSchMode -eq 2
$series = if ($gpuName -match 'RTX\s*(\d)0\d\d') { [int]$Matches[1] } else { 0 }   # 2, 3, 4, 5 = RTX 20, 30, 40, 50

function FreeGiB([string]$path) {
    $full = [IO.Path]::GetFullPath($path)
    $drive = [IO.Path]::GetPathRoot($full)
    if ($drive -and $drive.Length -ge 2 -and $drive[1] -eq ':') { return [math]::Round((Get-PSDrive -Name $drive[0]).Free / 1GB, 1) }
    return $null
}
$dataFree = FreeGiB $cfg.DataDir
$gameFree = FreeGiB (Split-Path -Parent $cfg.GameExe)

Say "GPU: $gpuName, $([math]::Round($vramMiB / 1024, 1)) GiB    RAM: $ramGiB GB    Windows build: $build    Hardware GPU scheduling: $(if ($hags) { 'on' } else { 'off' })"
if ($null -ne $dataFree) { Say "Free space: data drive $dataFree GiB; game drive $gameFree GiB" }

# --- Checks ----------------------------------------------------------------------------------------------
if ($build -lt 19041) { Fail 'Windows 10 2004 or newer is needed.' }
if ($ramGiB -lt 30) { Warn "$ramGiB GB of RAM: the project asks for 32 GB or more." }
if ($null -ne $dataFree) {
    if ($dataFree -lt 8 -and -not $Force) { Fail "only $dataFree GiB free for caches. Free space or move DataDir (-Setup). -Force starts anyway." }
    if ($dataFree -lt 25) { Warn "$dataFree GiB free for caches and the first-start shader build: it may fill the drive." }
}
if ($build -lt 22000) { Say 'Windows 10: darner.exe will offer Microsoft''s newer D3D12 runtime on the first start (your choice).' 'Yellow' }

# --- Profile ---------------------------------------------------------------------------------------------
$small = $ForceSeriesS -or ($vramMiB -gt 0 -and $vramMiB -lt 12000) -or ($series -ge 2 -and $series -le 3)
$fg = $FrameGen
if ($fg -lt 0) {
    $fg = 0
    if ($series -ge 4) {
        if ($hags) { $fg = 2 } else { Warn 'DLSS frame generation needs Windows hardware GPU scheduling (Settings > System > Display > Graphics > default graphics settings), then a restart. Frame generation left off.' }
    }
}
if ($fg -gt 2 -and $series -lt 5) { Warn "frame generation x$fg needs an RTX 50; using 2."; $fg = 2 }
if ($fg -eq 1) { $fg = 0 }

$cli = @('play', $cfg.GameExe)
if ($small) { $cli += '--series-s' }
$cli += @('--res', '1440', '--dlss', 'quality')
if ($fg -ge 2) { $cli += @('--framegen', "$fg") }
if ($Extra) { $cli += $Extra }
Say "Profile: $(if ($small) { 'Series S (lighter: 8 GB cards, RTX 20 and 30)' } else { 'Series X' }), 1440p, DLSS Quality, frame generation $(if ($fg -ge 2) { "x$fg" } else { 'off' })" 'Cyan'

# --- Environment: everything of darner.exe stays under DataDir --------------------------------------------
New-Item -ItemType Directory -Force -Path $cfg.DataDir | Out-Null
$env:DARNER_HOME = $cfg.DataDir
if (-not $env:DARNER_SHADER_CACHE_DAYS) { $env:DARNER_SHADER_CACHE_DAYS = '14' }   # drops shaders unused for 14 days

Say "Command: `"$exe`" $($cli -join ' ')"
Say "DARNER_HOME=$($env:DARNER_HOME)  DARNER_SHADER_CACHE_DAYS=$($env:DARNER_SHADER_CACHE_DAYS)"
if ($Check) { Say 'Check only: nothing started.' 'Green'; exit 0 }

Say 'First start of each version builds shaders (about 14 fps, then the game restarts by itself after ~20 s). This is normal.'
& $exe @cli
exit $LASTEXITCODE
