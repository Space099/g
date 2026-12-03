# Launcher that checks this PC, keeps everything on the drive you choose, then starts darner.exe with
# settings picked from the card it finds. ASCII only. Windows PowerShell 5.1 or PowerShell 7.
#
#   Play-MyPC.cmd                 check, then play
#   Play-MyPC.cmd -Check          only the checks and the command, nothing started
#   Play-MyPC.cmd -Setup          ask for the folders again
#   Play-MyPC.cmd -LowRam         keep less memory after use (DARNER_KEEP_FREED=0, 4 shader builders): less RAM, more re-work
#   Play-MyPC.cmd -Preload        build every shader before the game starts (long, once per darner.exe and driver)
#   Play-MyPC.cmd -FrameGen 2     DLSS frame generation x2 (default: on for RTX 40/50 with 10 GB or more)
#   Play-MyPC.cmd -ForceSeriesS   the lighter Series S profile whatever the card
#   Play-MyPC.cmd -Force          start even with little free disk space or another darner.exe running
#
# What it does NOT do: it downloads nothing, changes no Windows setting and writes no registry key. It
# reads the card (nvidia-smi), RAM and its speed, Windows build and commit, the hardware GPU scheduling
# flag, the power plan and free disk space. It writes one file, mypc.settings.txt, beside itself (your two
# folders). Everything darner.exe writes (settings, logs, caches, saves) goes under DataDir via
# DARNER_HOME, so nothing lands on the system drive.
#
# It also turns off darner.exe's start-up update check (DARNER_UPDATE_CHECK=0: one request to codefloe.com with curl.exe
# at every start, on by default in recent sources). Set DARNER_UPDATE_CHECK=1 in Windows to keep it.
#
# Every DARNER_* switch it sets is documented in README.md and docs/rig-launcher.md of this folder.
param(
    [switch]$Check,
    [switch]$Setup,
    [switch]$Preload,
    [switch]$LowRam,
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
$os = Get-CimInstance Win32_OperatingSystem
$ramGiB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB)
$commitFreeGiB = [math]::Round($os.FreeVirtualMemory / 1MB, 1)     # KB -> GiB: free commit (RAM + page file)
$commitLimitGiB = [math]::Round($os.TotalVirtualMemorySize / 1MB, 1)
$ramSpeed = (Get-CimInstance Win32_PhysicalMemory | Measure-Object -Property ConfiguredClockSpeed -Maximum).Maximum
$threads = [Environment]::ProcessorCount
$gpuName = ''; $vramMiB = 0
$smi = Get-Command nvidia-smi.exe -ErrorAction SilentlyContinue
if ($smi) {
    $q = & $smi.Source --query-gpu=name,memory.total --format=csv,noheader,nounits 2>$null | Select-Object -First 1
    if ($q -match '^\s*(.+?)\s*,\s*(\d+)\s*$') { $gpuName = $Matches[1]; $vramMiB = [int]$Matches[2] }
}
if (-not $gpuName) { Warn 'no NVIDIA card found through nvidia-smi: this fork is built and tested on NVIDIA only.'; $gpuName = 'unknown' }
$hags = (Get-ItemProperty 'HKLM:\SYSTEM\CurrentControlSet\Control\GraphicsDrivers' -Name HwSchMode -ErrorAction SilentlyContinue).HwSchMode -eq 2
$series = if ($gpuName -match 'RTX\s*(\d)0\d\d') { [int]$Matches[1] } else { 0 }   # 2, 3, 4, 5 = RTX 20, 30, 40, 50
$plan = (powercfg /getactivescheme 2>$null | Out-String)

function FreeGiB([string]$path) {
    $full = [IO.Path]::GetFullPath($path)
    $drive = [IO.Path]::GetPathRoot($full)
    if ($drive -and $drive.Length -ge 2 -and $drive[1] -eq ':') { return [math]::Round((Get-PSDrive -Name $drive[0]).Free / 1GB, 1) }
    return $null
}
$dataFree = FreeGiB $cfg.DataDir
$gameFree = FreeGiB (Split-Path -Parent $cfg.GameExe)

Say "GPU: $gpuName, $([math]::Round($vramMiB / 1024, 1)) GiB    CPU threads: $threads    RAM: $ramGiB GB$(if ($ramSpeed) { " at $ramSpeed MT/s" })    Windows build: $build"
Say "Hardware GPU scheduling: $(if ($hags) { 'on' } else { 'off' })    Commit free: $commitFreeGiB of $commitLimitGiB GiB"
if ($null -ne $dataFree) { Say "Free space: data drive $dataFree GiB; game drive $gameFree GiB" }

# --- Checks ----------------------------------------------------------------------------------------------
if ($build -lt 19041) { Fail 'Windows 10 2004 or newer is needed.' }
if ($ramGiB -lt 30) { Warn "$ramGiB GB of RAM: the project asks for 32 GB or more." }
if ($null -ne $dataFree) {
    if ($dataFree -lt 8 -and -not $Force) { Fail "only $dataFree GiB free for caches. Free space or move DataDir (-Setup). -Force starts anyway." }
    if ($dataFree -lt 25) { Warn "$dataFree GiB free for caches and the first-start shader build: it may fill the drive." }
}
if ($build -lt 22000) { Say 'Windows 10: darner.exe will offer Microsoft''s newer D3D12 runtime on the first start (your choice).' 'Yellow' }
if ($ramSpeed -and $ramSpeed -le 3000) { Warn "RAM runs at $ramSpeed MT/s. The layer is CPU-bound: check that XMP/DOCP is on in the BIOS (rated speed)." }
if ($plan -match 'a1841308-3541-4fab-bc81-f71556f20b4a') { Warn 'Windows power plan is "Power saver": switch to Balanced or High performance.' }
# A darner.exe left behind (the F1 SAVE AND RESTART can leave one without a window) holds its memory and a lock on the cache.
$left = @(Get-Process darner -ErrorAction SilentlyContinue)
if ($left.Count -gt 0) {
    $ids = ($left | ForEach-Object { $_.Id }) -join ', '
    if (-not $Force) { Fail "darner.exe is already running (process $ids). Close it, or end it in Task Manager if it has no window. -Force starts anyway." }
    Warn "darner.exe already running (process $ids): starting anyway."
}

# --- Memory switches (documented in README.md; defaults of darner.exe are kept unless a limit applies) -----
$sets = [ordered]@{}
# Shader builder threads: the layer takes three quarters of the threads. Fewer when Windows has little commit left
# (docs/rig-launcher.md: 4 under 32 GB free, 2 under 26 GB; the 32 GB reports ran out while pipelines were built).
if ($commitFreeGiB -lt 26) { $sets['DARNER_PIPELINE_WORKERS'] = 2 }
elseif ($commitFreeGiB -lt 32) { $sets['DARNER_PIPELINE_WORKERS'] = 4 }
if ($commitFreeGiB -lt 32) { Warn "only $commitFreeGiB GiB of commit free: shader builders limited to $($sets['DARNER_PIPELINE_WORKERS']). A bigger page file (RAM + 32 GB) is a change only you can make (sysdm.cpl, then restart)." }
# A card of 8 GB or less: aim for a little under its size so Windows and other programs keep room (README: VIDEO MEMORY LIMIT).
if ($vramMiB -gt 0 -and $vramMiB -le 8704) { $sets['DARNER_VRAM_BUDGET_MB'] = [math]::Max(2048, $vramMiB - 1024) }
# A 16 GB card: the default texture room keeps a fifth of the budget for frame generation, sized for 12 GB; 84 % gives
# the rest to textures (docs/rig-launcher.md, measured on an RTX 4080).
if ($vramMiB -ge 15000) { $sets['DARNER_TEXTURE_ROOM_PERCENT'] = 84 }
# -LowRam: with plenty of free RAM darner.exe keeps freed texture staging buffers, windows of title memory and the
# mapped pipeline library for 5 minutes; DARNER_KEEP_FREED=0 lets them go after 2 to 10 s (host.rs, keep_freed). Costs: uploads
# done again, so more CPU and possible stutter. Not measured on this PC. Fewer shader builders also lowers the peak
# while pipelines are made, and slows a fresh cache.
if ($LowRam) {
    $sets['DARNER_KEEP_FREED'] = 0
    if (-not $sets.Contains('DARNER_PIPELINE_WORKERS')) { $sets['DARNER_PIPELINE_WORKERS'] = 4 }
    Say 'Low-RAM mode: freed memory is given back after seconds, not minutes; 4 shader builders. Compare the F3 panel with and without.' 'Yellow'
}
if (-not $env:DARNER_UPDATE_CHECK) { $sets['DARNER_UPDATE_CHECK'] = 0 }   # no network request at start
if (-not $env:DARNER_SHADER_CACHE_DAYS) { $sets['DARNER_SHADER_CACHE_DAYS'] = 14 }   # drops shaders unused for 14 days

# --- Profile ---------------------------------------------------------------------------------------------
$small = $ForceSeriesS -or ($vramMiB -gt 0 -and $vramMiB -lt 12000) -or ($series -ge 2 -and $series -le 3)
$fg = $FrameGen
if ($fg -lt 0) {
    $fg = 0
    if ($series -ge 4 -and $vramMiB -ge 10000) {
        if ($hags) { $fg = 2 } else { Warn 'DLSS frame generation needs Windows hardware GPU scheduling (Settings > System > Display > Graphics > default graphics settings), then a restart. Frame generation left off.' }
    } elseif ($series -ge 4) {
        Say 'Frame generation is off by default on a card under 10 GB (it needs about 2 GB of video memory). Try it with -FrameGen 2 once the game is stable.' 'Yellow'
    }
}
if ($fg -gt 2 -and $series -lt 5) { Warn "frame generation x$fg needs an RTX 50; using 2."; $fg = 2 }
if ($fg -eq 1) { $fg = 0 }

$cli = @('play', $cfg.GameExe)
if ($small) { $cli += '--series-s' }
$cli += @('--res', '1440', '--dlss', 'quality')
if ($fg -ge 2) { $cli += @('--framegen', "$fg") }
if ($Preload) { $cli += '--preload' }
if ($Extra) { $cli += $Extra }
Say "Profile: $(if ($small) { 'Series S (lighter: under 12 GB, RTX 20 and 30)' } else { 'Series X' }), 1440p, DLSS Quality, frame generation $(if ($fg -ge 2) { "x$fg" } else { 'off' })" 'Cyan'

# --- Environment: everything of darner.exe stays under DataDir --------------------------------------------
New-Item -ItemType Directory -Force -Path $cfg.DataDir | Out-Null
$env:DARNER_HOME = $cfg.DataDir
foreach ($k in $sets.Keys) { Set-Item -Path "Env:$k" -Value ([string]$sets[$k]) }

Say "Command: `"$exe`" $($cli -join ' ')"
Say ("Environment: DARNER_HOME=$($env:DARNER_HOME) " + (($sets.Keys | ForEach-Object { "$_=$($sets[$_])" }) -join ' '))
if ($Check) { Say 'Check only: nothing started.' 'Green'; exit 0 }

if (-not $Preload) { Say 'First start of each version builds shaders (about 14 fps, then the game restarts by itself after ~20 s). This is normal; -Preload does it before the game.' }
& $exe @cli
exit $LASTEXITCODE
