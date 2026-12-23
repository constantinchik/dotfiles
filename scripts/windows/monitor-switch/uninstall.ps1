# Stop monitor-switch, remove it from login, and delete %USERPROFILE%\monitor-switch.
Get-Process monitor-switch -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 500
Remove-Item (Join-Path ([Environment]::GetFolderPath('Startup')) 'monitor-switch.lnk') -ErrorAction SilentlyContinue
$dir = Join-Path $env:USERPROFILE 'monitor-switch'
Remove-Item $dir -Recurse -Force -ErrorAction SilentlyContinue
Write-Host "monitor-switch removed."
