# Stop monitor-switch, remove it from login, remove the power-up task (admin prompt), and delete
# %USERPROFILE%\monitor-switch and C:\Program Files\monitor-switch.
$dir = Join-Path $env:USERPROFILE 'monitor-switch'
Get-Process monitor-switch -ErrorAction SilentlyContinue | Stop-Process -Force -ErrorAction SilentlyContinue
Start-Sleep -Milliseconds 500
Remove-Item (Join-Path ([Environment]::GetFolderPath('Startup')) 'monitor-switch.lnk') -ErrorAction SilentlyContinue
if (Test-Path (Join-Path $env:ProgramFiles 'monitor-switch')) {  # a normal account can't list SYSTEM tasks
    $bt = Join-Path $env:TEMP 'monitor-switch-boot-task.ps1'
    Copy-Item (Join-Path $PSScriptRoot 'boot-task.ps1') $bt -Force
    try { Start-Process powershell -Verb RunAs -Wait -ArgumentList @('-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$bt`"", '-Remove') }
    catch { Write-Warning "Admin prompt declined: the power-up task is still installed." }
    Remove-Item $bt -ErrorAction SilentlyContinue
}
Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "monitor-switch removed."
