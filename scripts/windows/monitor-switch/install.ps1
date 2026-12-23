# Build monitor-switch into %USERPROFILE%\monitor-switch, start it, and start it at login.
# Then (one admin prompt) install the power-up task that runs before login.
# Uses the C# compiler that ships with Windows. Safe to re-run after editing src\*.cs.
$ErrorActionPreference = 'Stop'
$src = $PSScriptRoot
$dir = Join-Path $env:USERPROFILE 'monitor-switch'
$exe = Join-Path $dir 'monitor-switch.exe'
$csc = "$env:WINDIR\Microsoft.NET\Framework64\v4.0.30319\csc.exe"

New-Item -ItemType Directory -Force $dir | Out-Null
Get-Process monitor-switch -ErrorAction SilentlyContinue | Where-Object { $_.Path -eq $exe } | Stop-Process -Force
Start-Sleep -Milliseconds 500
& $csc /nologo /optimize /platform:x64 /target:winexe "/out:$exe" (Join-Path $src 'src\*.cs')
if ($LASTEXITCODE -ne 0) { throw 'build failed' }
Copy-Item (Join-Path $src 'uninstall.ps1'), (Join-Path $src 'boot-task.ps1') $dir -Force

# Watcher: Startup-folder shortcut, runs at login as the current user (switches on USB clicks and shutdown).
$lnk = Join-Path ([Environment]::GetFolderPath('Startup')) 'monitor-switch.lnk'
$s = (New-Object -ComObject WScript.Shell).CreateShortcut($lnk)
$s.TargetPath = $exe
$s.WorkingDirectory = $dir
$s.Description = 'Switch the LG OLED input when the USB switch is clicked'
$s.Save()
Start-Process -FilePath $exe -WorkingDirectory $dir
Write-Host "Watcher installed in $dir, running, and set to start at login."

# Power-up task: needs admin. Skip the prompt when the installed copy is already this build.
# (Builds aren't byte-identical, so compare a fingerprint of the source instead.)
$build = (Get-ChildItem (Join-Path $src 'src\*.cs') | Sort-Object Name | ForEach-Object { (Get-FileHash $_.FullName).Hash }) -join ''
Set-Content (Join-Path $dir 'build.txt') $build
$bootBuild = Join-Path $env:ProgramFiles 'monitor-switch\build.txt'
if ((Test-Path $bootBuild) -and (Get-Content $bootBuild -Raw).Trim() -eq $build) {
    Write-Host "Power-up task already up to date."
    return
}
Write-Host "Installing the power-up task (Windows will ask for admin rights)..."
try {
    $p = Start-Process powershell -Verb RunAs -Wait -PassThru -ArgumentList @(
        '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', "`"$dir\boot-task.ps1`"", '-Exe', "`"$exe`"")
} catch { Write-Warning "Admin prompt declined: power-up task not installed. Re-run install.ps1 to retry."; return }
if ($p.ExitCode -ne 0) { Write-Warning "Power-up task not installed (exit $($p.ExitCode)). Re-run install.ps1 to retry." }
else {
    # A normal account can't list SYSTEM tasks, so check the log of the test run instead.
    Write-Host "Power-up task installed. Its test run logged:"
    Get-Content (Join-Path $env:ProgramFiles 'monitor-switch\log.txt') -Tail 2 -ErrorAction SilentlyContinue
}
