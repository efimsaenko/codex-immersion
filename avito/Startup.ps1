param(
    [Parameter(Mandatory)][ValidateSet('Enable','Disable','Status')][string]$Action,
    [string]$StartupFolder = [Environment]::GetFolderPath('Startup')
)
$ErrorActionPreference = 'Stop'
$link = Join-Path $StartupFolder 'AvitoLocalReport.lnk'
$target = (Resolve-Path -LiteralPath (Join-Path $PSScriptRoot 'Start.cmd')).Path
$shell = New-Object -ComObject WScript.Shell
$shortcut = $shell.CreateShortcut($link)
if ((Test-Path -LiteralPath $link) -and $shortcut.TargetPath -ne $target) {
    throw 'Shortcut belongs to a different copy. Check shell:startup.'
}
if ($Action -eq 'Enable') {
    $shortcut.TargetPath = $target
    $shortcut.WorkingDirectory = $PSScriptRoot
    $shortcut.WindowStyle = 7
    $shortcut.Save()
}
if ($Action -eq 'Disable' -and (Test-Path -LiteralPath $link)) {
    [IO.File]::Delete($link)
}
if (Test-Path -LiteralPath $link) { 'Enabled' } else { 'Disabled' }
