param(
    [switch]$Once,
    [string]$Folder = (Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'AvitoLocalReport')
)
$ErrorActionPreference = 'Stop'
Add-Type -AssemblyName Microsoft.VisualBasic
$utf8 = New-Object Text.UTF8Encoding($false, $true)
$import = Join-Path $Folder 'import'
[void][IO.Directory]::CreateDirectory($import)
$source = Join-Path $import 'all.csv'
$legacy = Join-Path $Folder 'all.csv'
$config = Join-Path $Folder 'settings.json'
$database = Join-Path $Folder 'history.json'
$report = Join-Path $Folder 'report.txt'
$log = Join-Path $Folder 'events.log'

function Save-Text($path, $value) {
    $tmp = "$path.tmp"
    [IO.File]::WriteAllText($tmp, $value, $utf8)
    if ([IO.File]::Exists($path)) { [IO.File]::Replace($tmp, $path, "$path.bak") }
    else { [IO.File]::Move($tmp, $path) }
}

function Set-ReportStatus($message) {
    $line = "$(Get-Date -Format s) $message"
    Save-Text (Join-Path $Folder 'status.txt') $line
    [IO.File]::AppendAllText($log, $line + [Environment]::NewLine, $utf8)
    Write-Host $line
}

function Get-InputStamp($path) {
    $stream = [IO.File]::OpenRead($path)
    $hash = [Security.Cryptography.SHA256]::Create()
    try { [Convert]::ToBase64String($hash.ComputeHash($stream)) }
    finally { $stream.Dispose(); $hash.Dispose() }
}

function Read-Offers([string]$content) {
    $reader = [IO.StringReader]::new($content.TrimStart([char]0xfeff))
    $csv = [Microsoft.VisualBasic.FileIO.TextFieldParser]::new($reader)
    try {
        $csv.SetDelimiters(';')
        $header = $csv.ReadFields()
        if (!$header -or ($header | Select-Object -Unique).Count -ne $header.Count) { throw 'header' }
        foreach ($key in 'id','price','title') {
            if ($header -cnotcontains $key) { throw 'column' }
        }
        $items = @{}
        while (!$csv.EndOfData) {
            $fields = $csv.ReadFields()
            if ($fields.Count -ne $header.Count) { throw 'width' }
            $row = @{}
            for ($i=0; $i -lt $header.Count; $i++) { $row[$header[$i]] = $fields[$i] }
            if ($row.id -notmatch '^[a-zA-Z0-9_-]+$' -or [string]::IsNullOrWhiteSpace($row.title) -or
                $row.price -notmatch '^[0-9]{1,12}([.,]0+)?$' -or
                ($row.title + $row.url) -match '[\x00-\x1f]') { throw 'data' }
            $items[$row.id] = [pscustomobject]@{
                id=$row.id; title=$row.title; url=$row.url
                price=[long](($row.price -split '[.,]')[0])
            }
        }
        if (!$items.Count) { throw 'empty' }
        return $items
    } finally { $csv.Dispose() }
}

$lock = [IO.File]::Open((Join-Path $Folder 'profile.lock'),'OpenOrCreate','ReadWrite','None')
try {
    if (![IO.File]::Exists($config)) { Save-Text $config '{"maxRub":0,"airM4Only":false}' }
    Write-Host "Input: $source"
    Write-Host "Report: $report (Ctrl+C to stop)"
    $previous = ''
    do {
        $phase = 'READ'
        try {
            $file = if ([IO.File]::Exists($source)) { $source }
                    elseif ([IO.File]::Exists($legacy)) { $legacy }
                    elseif (!([IO.File]::Exists($database))) { Join-Path $PSScriptRoot 'sample.csv' }
                    else { $null }
            if (!$file) {
                if ($previous -ne 'waiting') { Set-ReportStatus 'WAITING for CSV. Last report retained.' }
                $previous = 'waiting'
            } else {
                $demo = $file -eq (Join-Path $PSScriptRoot 'sample.csv')
                $stamp = "$file $(Get-InputStamp $file) $(Get-InputStamp $config)"
                if ($stamp -ne $previous) {
                    $phase = 'SETTINGS'
                    $prefs = [IO.File]::ReadAllText($config,$utf8) | ConvertFrom-Json
                    if ($prefs.airM4Only -isnot [bool] -or $prefs.maxRub -notmatch '^[0-9]{1,12}$') { throw 'settings' }
                    $phase = 'CSV'
                    $items = Read-Offers ([IO.File]::ReadAllText($file,$utf8))
                    $phase = 'HISTORY'
                    $events = @()
                    $last = @{}
                    if ([IO.File]::Exists($database)) {
                        $db = [IO.File]::ReadAllText($database,$utf8) | ConvertFrom-Json
                        if ($null -eq $db.events) { throw 'history' }
                        $events = @($db.events)
                        foreach ($e in $events) { $last[$e.id] = $e.price }
                    }
                    $changes = @(foreach ($item in $items.Values) {
                        if (!$demo -and $last[$item.id] -ne $item.price) {
                            [pscustomobject]@{time=(Get-Date -Format s);id=$item.id;price=$item.price}
                        }
                    })
                    $selected = @($items.Values | Where-Object {
                        ([long]$prefs.maxRub -eq 0 -or $_.price -le [long]$prefs.maxRub) -and
                        (!$prefs.airM4Only -or $_.title -match '(?i)\bAir\s+M4\s+16\s*/\s*256\b')
                    } | Sort-Object price,id)
                    $mode = if ($demo) { 'DEMO' } else { 'CSV' }
                    $lines = @("$mode | Matched: $($selected.Count) / $($items.Count)", "File time: $([IO.File]::GetLastWriteTime($file))", "Max RUB (0 = all): $($prefs.maxRub) | Air M4 16/256 only: $($prefs.airM4Only)")
                    $lines += $selected | ForEach-Object { "$($_.price) RUB | $($_.title) | $($_.id) | $($_.url)" }
                    $phase = 'WRITE'
                    if ($changes.Count) { Save-Text $database (ConvertTo-Json -InputObject @{events=($events + $changes)} -Depth 4) }
                    Save-Text $report ($lines -join [Environment]::NewLine)
                    Set-ReportStatus "OK $mode matched=$($selected.Count) total=$($items.Count) updates=$($changes.Count)"
                    $previous = $stamp
                }
            }
        } catch {
            if ($previous -ne "error:$phase") { Set-ReportStatus "ERROR $phase. Check input and retry." }
            if ($Once) { throw "Report failed: $phase" }
            $previous = "error:$phase"
        }
        if (!$Once) { Start-Sleep -Seconds 5 }
    } while (!$Once)
} finally { $lock.Dispose() }
