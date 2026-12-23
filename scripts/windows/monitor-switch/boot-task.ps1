# Needs admin. Installs (or with -Remove, removes) the power-up task: at every boot, before login, it runs
# "monitor-switch.exe boot" as SYSTEM, which takes the OLED if the USB switch is at this PC.
# The task runs a copy in Program Files, so a program that only admins can change runs as SYSTEM.
param([string]$Exe, [switch]$Remove)
$ErrorActionPreference = 'Stop'
$task = 'monitor-switch boot'
$dir = Join-Path $env:ProgramFiles 'monitor-switch'

Unregister-ScheduledTask -TaskName $task -Confirm:$false -ErrorAction SilentlyContinue
if ($Remove) {
    Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
    Write-Host "Power-up task removed."
    return
}

New-Item -ItemType Directory -Force $dir | Out-Null
Copy-Item $Exe (Join-Path $dir 'monitor-switch.exe') -Force
$b = Join-Path (Split-Path $Exe) 'build.txt'
if (Test-Path $b) { Copy-Item $b (Join-Path $dir 'build.txt') -Force }
$action = New-ScheduledTaskAction -Execute (Join-Path $dir 'monitor-switch.exe') -Argument 'boot' -WorkingDirectory $dir
$trigger = New-ScheduledTaskTrigger -AtStartup
$principal = New-ScheduledTaskPrincipal -UserId 'SYSTEM' -LogonType ServiceAccount -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Minutes 5) -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName $task -Action $action -Trigger $trigger -Principal $principal -Settings $settings `
    -Description 'At power-up, switch the LG OLED to this PC if the USB switch is here' | Out-Null
Write-Host "Power-up task installed ($dir). Running it once to check it works as SYSTEM..."
Start-ScheduledTask -TaskName $task
for ($i = 0; $i -lt 60 -and (Get-ScheduledTask -TaskName $task).State -eq 'Running'; $i++) { Start-Sleep 1 }
Get-Content (Join-Path $dir 'log.txt') -Tail 3 -ErrorAction SilentlyContinue
Start-Sleep 3
