[CmdletBinding()]
param(
    [string]$ConfigPath,
    [string]$BackupDir,
    [string]$RegistryPath,
    [string]$PlanPath,
    [string]$RegistryStateFile,
    [string]$HardwarePath,
    [ValidateSet('hx_high_tdp','hs_u_balanced','conservative_default')]
    [string]$ProfileId,
    [switch]$IncludeEvents
)
$ErrorActionPreference = 'Stop'
. (Join-Path $PSScriptRoot 'common.ps1')

function Get-Hardware {
    $computer = Get-CimInstance Win32_ComputerSystem
    $processors = @(Get-CimInstance Win32_Processor)
    $modules = @(Get-CimInstance Win32_PhysicalMemory)
    $channelIds = @($modules | ForEach-Object {
        if (($_.DeviceLocator + ' ' + $_.BankLabel) -match '(?i)\bchannel[\s_-]*([A-D]|\d+)\b') {
            $Matches[1].ToUpperInvariant()
        }
    } | Sort-Object -Unique)
    $channelCount = $null
    $channelEvidence = 'Unknown. Confirm operating channel mode in a hardware utility.'
    if ($channelIds.Count -gt 1) {
        $channelCount = $channelIds.Count
        $channelEvidence = 'Distinct channel labels reported by firmware. Confirm operating mode separately.'
    } elseif ($modules.Count -eq 1) {
        $channelEvidence = 'One reported memory device. Check for a single-channel or asymmetric setup.'
    }
    $video = @(Get-CimInstance Win32_VideoController)
    $gpu = @(Get-GpuMetrics)
    if (-not $gpu.Count) {
        $gpu = @($video | ForEach-Object {
            [pscustomobject]@{ Name = $_.Name; TotalMiB = $null; WmiReportedMiB = [Math]::Round($_.AdapterRAM / 1MB) }
        })
    }
    $services = [ordered]@{
        'Armoury Crate' = 'ArmouryCrate|Armoury Crate'
        'ROG Live' = 'ROGLive|ROG Live'
        'Aura / Lighting' = 'LightingService|Aura'
        'ASUS Optimization' = 'ASUSOptimization|ASUS Optimization'
        'ASUS Software Manager' = 'ASUSSoftwareManager|ASUS Software Manager'
        'ASUS Framework' = 'ASUSFramework|ASUS Framework'
        'ASUS Update' = 'ASUSUpdate|asus update'
        'ASUS Hotplug / App service' = 'ASUSHotplug|ASUSAppService|ASUS App Service'
    }
    $installed = @(Get-CimInstance Win32_Service)
    $serviceReport = foreach ($group in $services.Keys) {
        $found = @($installed | Where-Object { ($_.Name + ' ' + $_.DisplayName) -match $services[$group] } |
            Select-Object Name, State, StartMode)
        [pscustomobject]@{ Group = $group; Matches = $found }
    }
    [pscustomobject]@{
        Model = $computer.Model
        CPU = $processors[0].Name
        PhysicalCores = ($processors | Measure-Object NumberOfCores -Sum).Sum
        LogicalCores = ($processors | Measure-Object NumberOfLogicalProcessors -Sum).Sum
        MemoryGiB = [Math]::Round($computer.TotalPhysicalMemory / 1GB, 1)
        MemoryDevices = $modules.Count
        MemoryChannels = $channelCount
        MemoryChannelEvidence = $channelEvidence
        GPU = $gpu
        Displays = @($video | Where-Object CurrentHorizontalResolution | ForEach-Object {
            [pscustomobject]@{ Width = $_.CurrentHorizontalResolution; Height = $_.CurrentVerticalResolution; RefreshHz = $_.CurrentRefreshRate }
        })
        Disks = @(Get-CimInstance Win32_LogicalDisk -Filter 'DriveType=3' | ForEach-Object {
            [pscustomobject]@{ Drive = $_.DeviceID; FreeGiB = [Math]::Round($_.FreeSpace / 1GB, 1) }
        })
        AsusServices = @($serviceReport)
    }
}

function Get-EventSummary {
    foreach ($query in @(
        @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Resource-Exhaustion-Detector'; Id = 2004 }
        @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-Kernel-Power'; Id = 41 }
        @{ LogName = 'System'; ProviderName = 'Microsoft-Windows-WER-SystemErrorReporting'; Id = 1001 }
        @{ LogName = 'Application'; ProviderName = 'Windows Error Reporting'; Id = 1001 }
    )) {
        $query.StartTime = (Get-Date).AddDays(-14)
        try {
            $events = @(Get-WinEvent -FilterHashtable $query -MaxEvents 501 -ErrorAction Stop)
            $count = $events.Count
            if ($count -ge 501) { $count = '500+' }
            [pscustomobject]@{ Log = $query.LogName; Provider = $query.ProviderName; Id = $query.Id; Count = $count; Latest = $events[0].TimeCreated }
        } catch {
            $count = 'Unavailable'
            if ($_.FullyQualifiedErrorId -like 'NoMatchingEventsFound*') { $count = 0 }
            [pscustomobject]@{ Log = $query.LogName; Provider = $query.ProviderName; Id = $query.Id; Count = $count; Latest = $null }
        }
    }
}

try {
    if ($RegistryStateFile -and (-not $ConfigPath -or -not $BackupDir -or -not $PlanPath -or -not $RegistryPath)) {
        throw 'Simulation requires explicit ConfigPath, BackupDir, PlanPath and RegistryPath.'
    }
    $paths = Resolve-PatchPaths $ConfigPath $BackupDir $RegistryPath $PlanPath
    if ($RegistryStateFile) { $RegistryStateFile = Resolve-LocalPath $RegistryStateFile }
    Assert-PatchPaths $paths $RegistryStateFile
    $null = Read-Json $paths.Config
    $hardware = $null
    $exe = $null
    if ($HardwarePath) {
        if ((Resolve-LocalPath $HardwarePath) -eq $paths.Plan) { throw 'HardwarePath and PlanPath must differ.' }
        $hardware = Read-Json $HardwarePath
        if ($IncludeEvents) { throw 'Event queries require live hardware discovery.' }
    } else {
        $hardware = Get-Hardware
        $exe = Get-GHelperExecutable $paths.Config
    }
    if (-not $ProfileId) { $ProfileId = Get-ProfileId $hardware.CPU }
    $profile = Get-Profile $ProfileId
    $gameMode = Read-GameMode $paths.Registry $RegistryStateFile
    $events = @()
    if ($IncludeEvents) { $events = @(Get-EventSummary) }

    $advice = @()
    if ($hardware.MemoryGiB -le 16 -and ($hardware.MemoryChannels -eq 1 -or $hardware.MemoryDevices -eq 1)) {
        $advice += 'Around 16 GiB and a single reported channel/device: confirm channel mode and monitor commit usage.'
    } elseif ($hardware.MemoryGiB -le 16) {
        $advice += 'Around 16 GiB: check available RAM and commit usage before launching a large game.'
    }
    if (($hardware.Displays | Where-Object { $_.Height -ge 1440 }) -and
        ($hardware.GPU | Where-Object { $_.TotalMiB -gt 0 -and $_.TotalMiB -le 8192 })) {
        $advice += 'At 1440p or above with 8 GiB VRAM or less, monitor VRAM and reduce texture quality if needed.'
    }
    $plan = [ordered]@{
        schemaVersion = 1
        profileId = $ProfileId
        description_en = $profile.description_en
        description_zh = $profile.description_zh
        configPath = $paths.Config
        ghelperExecutable = $exe
        hardware = $hardware
        currentGameMode = $gameMode
        events14Days = $events
        advice = $advice
        settings = $profile.settings
        removeKeys = $script:FanKeys
        enableWindowsGameMode = $profile.enableWindowsGameMode
        runtimeKeysExemptFromStrictCompare = $script:RuntimeKeys
    }
    Write-Json $paths.Plan $plan
    Write-Host "Plan: $($paths.Plan) | Profile: $ProfileId"
    $hardware | Format-List | Out-Host
    $hardware.GPU | Format-Table -AutoSize | Out-Host
    $hardware.Displays | Format-Table -AutoSize | Out-Host
    $hardware.Disks | Format-Table -AutoSize | Out-Host
    foreach ($serviceGroup in $hardware.AsusServices) {
        $names = @($serviceGroup.Matches | ForEach-Object { "$($_.Name) [$($_.State), $($_.StartMode)]" })
        Write-Host "$($serviceGroup.Group): $($names -join ', ')"
    }
    $gameMode | Format-List | Out-Host
    $events | Format-Table -AutoSize | Out-Host
    Write-Host "Config: $($paths.Config) | GHelper executable: $exe"
    $profile.settings | Format-List | Out-Host
    foreach ($tip in $advice) { Write-Host $tip }
} catch {
    [Console]::Error.WriteLine($_.Exception.Message)
    exit 1
}
