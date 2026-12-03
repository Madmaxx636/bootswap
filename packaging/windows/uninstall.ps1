# Remove bootswap from Windows. Run from an elevated PowerShell.
# The setup wizard's uninstaller runs this with -KeepFiles and deletes the
# program files itself.
param([switch]$KeepFiles)
$ErrorActionPreference = 'SilentlyContinue'
Unregister-ScheduledTask -TaskName 'Restart into Linux' -TaskPath '\bootswap\' -Confirm:$false
Remove-Item (Join-Path ([Environment]::GetFolderPath('Desktop')) 'Restart into Linux.lnk')
Remove-Item (Join-Path ([Environment]::GetFolderPath('Programs')) 'Restart into Linux.lnk')
if (-not $KeepFiles) {
    Remove-Item -Recurse (Join-Path $env:ProgramFiles 'bootswap')
}
Write-Host 'bootswap removed. Your boot order was never changed, so nothing else needs undoing.'
