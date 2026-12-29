[CmdletBinding()]
param(
    [ValidateRange(1,3600)][int]$IntervalSec = 2,
    [ValidateRange(1,86400)][int]$DurationSec = 60,
    [string]$OutputCsv
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')
if (-not $OutputCsv) { $OutputCsv = Join-Path $script:RepoRoot 'logs\metrics.csv' }
$OutputCsv = (Resolve-LocalPath $OutputCsv)
if ([IO.Path]::GetExtension($OutputCsv) -ine '.csv') { throw 'OutputCsv must use the .csv extension.' }
[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName($OutputCsv))
# Reserve a new output file and refuse to replace an existing file.
$stream = [IO.File]::Open($OutputCsv, [IO.FileMode]::CreateNew)
$writer = [IO.StreamWriter]::new($stream, (New-Object Text.UTF8Encoding($true)))
$elapsed = [Diagnostics.Stopwatch]::StartNew()
$samples = New-Object 'System.Collections.Generic.List[object]'
$first = $true
try {
    do {
        $stamp = [DateTime]::UtcNow.ToString('o')
        $system = Get-SystemMetrics
        $gpus = @(Get-GpuMetrics)
        if (-not $gpus.Count) { $gpus = @([pscustomobject]@{ Index = 'Unavailable' }) }
        foreach ($gpu in $gpus) {
            $sample = [pscustomobject][ordered]@{
                TimestampUtc = $stamp
                GpuIndex = $gpu.Index
                GpuName = $gpu.Name
                GpuTemperatureC = $gpu.TemperatureC
                GpuPowerW = $gpu.PowerW
                GpuUsedMiB = $gpu.UsedMiB
                GpuTotalMiB = $gpu.TotalMiB
                GpuUtilizationPct = $gpu.UtilizationPct
                CpuTotalPct = $system.CpuTotalPct
                AvailableMemoryMiB = $system.AvailableMemoryMiB
            }
            $samples.Add($sample)
            $lines = @($sample | ConvertTo-Csv -NoTypeInformation)
            if ($first) { $writer.WriteLine($lines[0]); $first = $false }
            $writer.WriteLine($lines[1])
        }
        $writer.Flush()
        $remaining = $DurationSec - $elapsed.Elapsed.TotalSeconds
        if ($remaining -le $IntervalSec) { break }
        Start-Sleep -Seconds $IntervalSec
    } while ($elapsed.Elapsed.TotalSeconds -lt $DurationSec)
} finally { $writer.Dispose() }

$summary = foreach ($group in ($samples | Group-Object GpuIndex)) {
    foreach ($metric in 'GpuTemperatureC','GpuPowerW','GpuUsedMiB','GpuTotalMiB','GpuUtilizationPct','CpuTotalPct','AvailableMemoryMiB') {
        $values = @($group.Group | ForEach-Object { $_.$metric } | Where-Object { $null -ne $_ })
        if (-not $values.Count) { continue }
        $stats = $values | Measure-Object -Average -Maximum -Minimum
        [pscustomobject]@{
            GpuIndex = $group.Name
            Metric = $metric
            Samples = $stats.Count
            Mean = [Math]::Round($stats.Average, 2)
            Peak = $stats.Maximum
            Minimum = $stats.Minimum
        }
    }
}
$summary | Format-Table -AutoSize | Out-Host
Write-Host "CSV: $OutputCsv"
