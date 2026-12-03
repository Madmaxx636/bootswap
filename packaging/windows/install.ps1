# Set up bootswap on Windows: a "Restart into Linux" shortcut that works
# without a UAC prompt. The setup wizard (bootswap-setup.iss) runs this for
# you; to run it by hand, open PowerShell with "Run as administrator" in the
# folder with bootswap.exe:
#
#   powershell -ExecutionPolicy Bypass -File install.ps1 [-Entry 0001] [-DesktopShortcut] [-DisableFastStartup]
#
# Changing firmware boot settings needs administrator rights, so this
# registers a scheduled task that runs "bootswap switch" with highest
# privileges for the current user only, and points the shortcuts at it.
param(
    # Boot entry to switch to, as shown by "bootswap status". Guessed if omitted.
    [ValidatePattern('^[0-9A-Fa-f]{4}$')][string]$Entry,
    # Where bootswap.exe lives or should be copied to.
    [string]$InstallDir = (Join-Path $env:ProgramFiles 'bootswap'),
    [switch]$DesktopShortcut,
    [switch]$DisableFastStartup
)
$ErrorActionPreference = 'Stop'

$principal = New-Object Security.Principal.WindowsPrincipal([Security.Principal.WindowsIdentity]::GetCurrent())
if (-not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    Write-Error 'Run this script from PowerShell opened with "Run as administrator".'
}

$exe = Join-Path $InstallDir 'bootswap.exe'
$src = Join-Path $PSScriptRoot 'bootswap.exe'
if ((Resolve-Path $PSScriptRoot).Path.TrimEnd('\') -ne [IO.Path]::GetFullPath($InstallDir).TrimEnd('\')) {
    New-Item -ItemType Directory -Force -Path $InstallDir | Out-Null
    Copy-Item $src $exe -Force
    foreach ($f in 'uninstall.ps1') {
        $p = Join-Path $PSScriptRoot $f
        if (Test-Path $p) { Copy-Item $p $InstallDir -Force }
    }
}

$switchArgs = 'switch'
if ($Entry) {
    $switchArgs = "switch --entry $($Entry.ToUpper())"
} else {
    # Check that a Linux entry exists before creating shortcuts to it.
    & $exe switch --dry-run
    if ($LASTEXITCODE -ne 0) { Write-Error 'bootswap could not find a Linux boot entry. Run "bootswap status" to see the entries.' }
}

$taskName = 'Restart into Linux'
$taskPath = '\bootswap\'
$action = New-ScheduledTaskAction -Execute $exe -Argument $switchArgs
$user = "$env:USERDOMAIN\$env:USERNAME"
$taskPrincipal = New-ScheduledTaskPrincipal -UserId $user -LogonType Interactive -RunLevel Highest
$settings = New-ScheduledTaskSettingsSet -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries -ExecutionTimeLimit (New-TimeSpan -Minutes 2)
Register-ScheduledTask -TaskName $taskName -TaskPath $taskPath -Action $action -Principal $taskPrincipal -Settings $settings -Force | Out-Null

$shell = New-Object -ComObject WScript.Shell
$links = @(Join-Path ([Environment]::GetFolderPath('Programs')) 'Restart into Linux.lnk')
if ($DesktopShortcut) {
    $links += Join-Path ([Environment]::GetFolderPath('Desktop')) 'Restart into Linux.lnk'
}
foreach ($lnk in $links) {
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

Write-Host 'Installed. Use the "Restart into Linux" shortcut in the Start menu.'
