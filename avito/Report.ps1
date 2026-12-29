param([switch]$Once)
$ErrorActionPreference = 'Stop'
$folder = Join-Path ([Environment]::GetFolderPath('LocalApplicationData')) 'AvitoLocalReport'
[void][IO.Directory]::CreateDirectory($folder)
$source = Join-Path $folder 'all.csv'
$report = Join-Path $folder 'report.txt'
Write-Host "Input: $source"
Write-Host "Report: $report (Ctrl+C to stop)"
$previous = ''
do {
    try {
        $file = if (Test-Path -LiteralPath $source -PathType Leaf) { $source } else { Join-Path $PSScriptRoot 'sample.csv' }
        $stamp = "$file $((Get-Item -LiteralPath $file).LastWriteTimeUtc.Ticks)"
        if ($stamp -ne $previous) {
            $items = @{}
            $count = 0
            foreach ($row in (Import-Csv -LiteralPath $file -Encoding UTF8 -Delimiter ';')) {
                $count++
                if (!$row.id -or !$row.title -or $row.price -notmatch '^[0-9]{1,12}([.,]0+)?$') {
                    throw "Invalid id, title or RUB price in record $count"
                }
                $items[$row.id] = [pscustomobject]@{
                    id=$row.id
                    title=$row.title
                    price=[long](($row.price -split '[.,]')[0])
                    url=$row.url
                }
            }
            if (!$count) { throw 'Empty file' }
            $lines = @("Source: $file", "File time: $((Get-Item -LiteralPath $file).LastWriteTime)", "Unique: $($items.Count) / $count", '')
            $lines += $items.Values | Sort-Object price,id | ForEach-Object { "$($_.price) RUB | $($_.title) | $($_.id) | $($_.url)" }
            $lines | Set-Content -LiteralPath $report -Encoding UTF8
            Write-Host "Updated: $($items.Count) offers"
            $previous = $stamp
        }
    } catch {
        if ($Once) { throw }
        Write-Warning "Report not updated: $_"
    }
    if (!$Once) { Start-Sleep -Seconds 5 }
} while (!$Once)
