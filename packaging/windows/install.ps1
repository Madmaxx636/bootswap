# Install bootswap on Windows.
# Run from an elevated PowerShell next to bootswap.exe:
#   powershell -ExecutionPolicy Bypass -File install.ps1 [-DisableFastStartup]
#
# Changing firmware boot settings needs administrator rights. To avoid a UAC
# prompt on every click, this registers a scheduled task that runs
# "bootswap switch" with highest privileges for the current user only, and
# points the shortcuts at that task.
param([switch]$DisableFastStartup)
$ErrorActionPreference = 'Stop'

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Error 'Run this script from PowerShell opened with "Run as administrator".'
}

$src = Join-Path $PSScriptRoot 'bootswap.exe'
$dir = Join-Path $env:ProgramFiles 'bootswap'
$exe = Join-Path $dir 'bootswap.exe'
New-Item -ItemType Directory -Force -Path $dir | Out-Null
Copy-Item $src $exe -Force

# Check that a Linux entry exists before creating shortcuts to it.
& $exe status
if ($LASTEXITCODE -ne 0) { Write-Error 'bootswap could not read the firmware boot entries.' }

$taskName = 'Restart into Linux'
$taskPath = '\bootswap\'
$action = New-ScheduledTaskAction -Execute $exe -Argument 'switch'
$user = "$env:USERDOMAIN\$env:USERNAME"
$taskPrincipal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 2)
Register-ScheduledTask -TaskName $taskName -TaskPath $taskPath -Action $action -Principal $taskPrincipal -Settings $settings -Force | Out-Null

$shell = New-Object -ComObject WScript.Shell
$targets = @(
    (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Restart into Linux.lnk'),
    (Join-Path ([Environment]::GetFolderPath('Programs')) 'Restart into Linux.lnk')
)
foreach ($lnk in $targets) {
    $s = $shell.CreateShortcut($lnk)
    $s.TargetPath = Join-Path $env:SystemRoot 'System32\schtasks.exe'
    $s.Arguments = "/run /tn `"$taskPath$taskName`""
    $s.WindowStyle = 7  # minimized, so no console window flashes
    $s.IconLocation = Join-Path $env:SystemRoot 'System32\shell32.dll,238'
    $s.Description = 'Restart this PC straight into Linux'
    $s.Save()
}

# Fast Startup leaves the Windows drive half-hibernated, which makes it
# unsafe to mount from Linux and can confuse the next boot.
$key = 'HKLM:\SYSTEM\CurrentControlSet\Control\Session Manager\Power'
$fast = (Get-ItemProperty -Path $key -Name HiberbootEnabled -ErrorAction SilentlyContinue).HiberbootEnabled
if ($fast -eq 1) {
    if ($DisableFastStartup) {
        Set-ItemProperty -Path $key -Name HiberbootEnabled -Value 0
        Write-Host 'Fast Startup turned off.'
    } else {
        Write-Warning 'Fast Startup is on. Turn it off for dual booting: rerun with -DisableFastStartup, or Control Panel > Power Options > Choose what the power buttons do.'
    }
}

Write-Host 'Installed. Use the "Restart into Linux" shortcut on your desktop or Start menu.'
