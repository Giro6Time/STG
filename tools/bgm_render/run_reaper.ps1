param(
    [Parameter(Mandatory = $true)][ValidateSet('render')][string]$Mode,
    [Parameter(Mandatory = $true)][string]$Target,
    [Parameter(Mandatory = $true)][string]$OutFile,
    [int]$TimeoutSec = 240
)

$ErrorActionPreference = 'Stop'
$reaper = if ($env:BGM_REAPER_EXE) { $env:BGM_REAPER_EXE } else { 'D:\Dev\REAPER\reaper.exe' }
if (-not (Test-Path -LiteralPath $reaper)) {
    Write-Error "REAPER not found: $reaper"
    exit 1
}
if (-not $env:BGM_REAPER_EXE -and (Get-Process -Name reaper -ErrorAction SilentlyContinue)) {
    Write-Error 'REAPER is already running. Close REAPER before running bgm_render.'
    exit 1
}
if (Test-Path -LiteralPath $OutFile) { Remove-Item -LiteralPath $OutFile -Force }

$proc = Start-Process -FilePath $reaper -ArgumentList '-nosplash', '-renderproject', $Target -PassThru
$maxPolls = [Math]::Max(1, [int]($TimeoutSec * 2))
$lastSize = -1
$stable = 0
for ($poll = 0; $poll -lt $maxPolls; $poll++) {
    $size = if (Test-Path -LiteralPath $OutFile) { (Get-Item -LiteralPath $OutFile).Length } else { -1 }
    if ($size -gt 0 -and $size -eq $lastSize) {
        $stable++
        if ($stable -ge 4) {
            if ($proc -and -not $proc.HasExited) { try { Stop-Process -Id $proc.Id -Force } catch {} }
            exit 0
        }
    } else {
        $stable = 0
    }
    $lastSize = $size
    Start-Sleep -Milliseconds 500
}
if ($proc -and -not $proc.HasExited) { try { Stop-Process -Id $proc.Id -Force } catch {} }
Write-Error "REAPER render timed out after ${TimeoutSec}s waiting for $OutFile"
exit 1
