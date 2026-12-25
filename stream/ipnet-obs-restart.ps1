# IP-NET: restarts OBS when it says it is live but sends no frames any more
# (for example after the video card was reset: "Device Removed" in the OBS log).
# Started hidden by ipnet-hltv-rotate.lua. Runs at most once every 15 minutes.
#   -DryRun            only shows what it would do; closes, clicks and starts nothing
#   -TestDialogPid N   test only: confirms the "Active Outputs" dialog of process N, nothing else
param([switch]$DryRun, [int]$TestDialogPid = 0)

$dir = Split-Path -Parent $MyInvocation.MyCommand.Path
$log = Join-Path $dir 'ipnet-obs-restart.log'
$stamp = Join-Path $dir 'ipnet-obs-restart.last'
$bin = 'C:\Program Files (x86)\Steam\steamapps\common\OBS Studio\bin\64bit'
$obsArgs = '--startstreaming --disable-shutdown-check --disable-updater --steam'
$cooldownMin = 15

function Write-Note([string]$text) {
  $line = (Get-Date -Format 'yyyy-MM-dd HH:mm:ss') + ' ' + $text
  if ($DryRun -or $TestDialogPid) { $line } else { Add-Content -Path $log -Value $line -Encoding UTF8 }
}

Add-Type -AssemblyName UIAutomationClient, UIAutomationTypes
$AE = [Windows.Automation.AutomationElement]
$TS = [Windows.Automation.TreeScope]
$CT = [Windows.Automation.ControlType]

# Presses OK in the "Active Outputs" question of that process. Returns $true if it did.
function Confirm-ActiveOutputs([int]$ownerPid) {
  $byPid = New-Object Windows.Automation.PropertyCondition($AE::ProcessIdProperty, $ownerPid)
  $isWin = New-Object Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Window)
  $isBtn = New-Object Windows.Automation.PropertyCondition($AE::ControlTypeProperty, $CT::Button)
  $wins = @()
  foreach ($w in $AE::RootElement.FindAll($TS::Children, $byPid)) {
    $wins += $w
    foreach ($c in $w.FindAll($TS::Children, $isWin)) { $wins += $c }
  }
  foreach ($w in $wins) {
    try {
      if ($w.Current.Name -ne 'Active Outputs') { continue }
      foreach ($b in $w.FindAll($TS::Descendants, $isBtn)) {
        if ($b.Current.Name -match '^&?(OK|Yes)$') {
          $b.GetCurrentPattern([Windows.Automation.InvokePattern]::Pattern).Invoke()
          return $true
        }
      }
    } catch { }   # the window closed while we were looking at it
  }
  return $false
}

if ($TestDialogPid) { "confirmed: " + (Confirm-ActiveOutputs $TestDialogPid); exit 0 }

if (Test-Path $stamp) {
  $age = ((Get-Date) - (Get-Item $stamp).LastWriteTime).TotalMinutes
  if ($age -lt $cooldownMin) { Write-Note ('skipped: last restart was {0:N1} min ago' -f $age); exit 0 }
}
if (-not (Test-Path "$bin\obs64.exe")) { Write-Note 'stopped: obs64.exe not found'; exit 1 }

$obs = Get-Process obs64 -ErrorAction SilentlyContinue | Select-Object -First 1
if (-not $obs) { Write-Note 'stopped: OBS is not running'; exit 1 }
if ($DryRun) {
  Write-Note "would close OBS $($obs.Id), window '$($obs.MainWindowTitle)' ($($obs.MainWindowHandle)), then run obs64.exe $obsArgs"
  exit 0
}

Set-Content -Path $stamp -Value (Get-Date -Format s)
$obsPid = $obs.Id
Write-Note "live is stuck, closing OBS $obsPid"
[void]$obs.CloseMainWindow()
$clicked = $false
$w = [Diagnostics.Stopwatch]::StartNew()
while ($w.Elapsed.TotalSeconds -lt 30 -and -not $obs.HasExited) {
  if (-not $clicked) { $clicked = Confirm-ActiveOutputs $obsPid }
  Start-Sleep -Milliseconds 400
}
if (-not $obs.HasExited) {
  Write-Note "OBS did not close in 30 s (dialog confirmed: $clicked), forcing it"
  Stop-Process -Id $obsPid -Force -ErrorAction SilentlyContinue
  Start-Sleep -Seconds 3
}
if (Get-Process obs64 -ErrorAction SilentlyContinue) { Write-Note 'stopped: an OBS is still running'; exit 1 }
Start-Sleep -Seconds 1
Start-Process "$bin\obs64.exe" -ArgumentList $obsArgs -WorkingDirectory $bin
Write-Note "OBS started again (dialog confirmed: $clicked)"
