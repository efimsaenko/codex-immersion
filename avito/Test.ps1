$ErrorActionPreference = 'Stop'
$root = Join-Path $env:TEMP ([guid]::NewGuid().ToString())
$a = Join-Path $root 'A'
$b = Join-Path $root 'B'
$scriptPath = Join-Path $PSScriptRoot 'Report.ps1'
$startup = Join-Path $PSScriptRoot 'Startup.ps1'
function Assert-Test($ok,$label) { if (!$ok) { throw $label } }
foreach ($profileDir in $a,$b) { & $scriptPath -Once -Folder $profileDir }
$csv = Join-Path $a 'import/all.csv'
$history = Join-Path $a 'history.json'
$report = Join-Path $a 'report.txt'
'{"maxRub":90000,"airM4Only":true}' | Set-Content (Join-Path $a 'settings.json') -Encoding ascii
$data = @"
id;title;price
11;Air M4 16/256;90000
12;Air M4 8/256;80000
13;Air M4 16/256;95000
11;Air M4 16/256;89000
"@
$data | Set-Content $csv -Encoding ascii
& $scriptPath -Once -Folder $a
$txt = Get-Content $report -Raw
Assert-Test ($txt.Contains('89000 RUB') -and $txt.Contains('Matched: 1 / 3') -and !$txt.Contains('80000 RUB') -and !$txt.Contains('95000 RUB')) 'filter'
& $scriptPath -Once -Folder $a
Assert-Test (((Get-Content $history -Raw | ConvertFrom-Json).events).Count -eq 3) 'duplicate'
$data.Replace('89000','85000') | Set-Content $csv -Encoding ascii
& $scriptPath -Once -Folder $a
$events = (Get-Content $history -Raw | ConvertFrom-Json).events
Assert-Test ($events.Count -eq 4 -and $events[-1].price -eq 85000) 'update'
$old = Get-Content $report -Raw
$oldHistory = Get-Content $history -Raw
'bad;csv' | Set-Content $csv -Encoding ascii
$failed = $false
try { & $scriptPath -Once -Folder $a } catch { $failed = $true }
Assert-Test ($failed -and (Get-Content $report -Raw) -eq $old -and (Get-Content $history -Raw) -eq $oldHistory) 'corruption'
$data | Set-Content (Join-Path $b 'import/all.csv') -Encoding ascii
& $scriptPath -Once -Folder $b
Assert-Test ((Get-Content (Join-Path $b 'report.txt') -Raw).Contains('Matched: 3 / 3') -and (Get-Content $history -Raw) -eq $oldHistory) 'profiles'
Assert-Test (!(Select-String -Path (Join-Path $a 'events.log') -Pattern 'Air|85000|Users')) 'log'
try {
    & $startup Enable $root
    $shortcut = (New-Object -ComObject WScript.Shell).CreateShortcut((Join-Path $root 'AvitoLocalReport.lnk'))
    Assert-Test ($shortcut.TargetPath -eq (Join-Path $PSScriptRoot 'Start.cmd')) 'link'
} finally { & $startup Disable $root }
Assert-Test (!(Test-Path (Join-Path $root 'AvitoLocalReport.lnk'))) 'disable'
'PASS'
