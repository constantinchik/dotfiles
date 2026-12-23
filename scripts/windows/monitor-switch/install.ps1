# Build monitor-switch into %USERPROFILE%\monitor-switch, start it, and start it at login.
# Uses the C# compiler that ships with Windows; no admin rights. Safe to re-run after editing src\*.cs.
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$dir = Join-Path $env:USERPROFILE 'monitor-switch'
$exe = Join-Path $dir 'monitor-switch.exe'
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"

New-Item -ItemType Directory -Force $dir | Out-Null
Get-Process monitor-switch -ErrorAction SilentlyContinue | Stop-Process -Force
Start-Sleep -Milliseconds 500
& $csc /nologo /optimize /platform:x64 /target:winexe "/out:$exe" (Join-Path $src 'src\*.cs')
if ($LASTEXITCODE -ne 0) { throw 'build failed' }
Copy-Item (Join-Path $src 'uninstall.ps1') $dir -Force

# Startup-folder shortcut: runs at login as the current user, no admin needed.
$lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'monitor-switch.lnk'
$s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
$s.TargetPath = $exe
$s.WorkingDirectory = $dir
$s.Description = 'Switch the LG OLED input when the USB switch is clicked'
$s.Save()

Start-Process -FilePath $exe -WorkingDirectory $dir
Write-Host "monitor-switch installed in $dir, running, and set to start at login."
