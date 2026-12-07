<#
.SYNOPSIS
    Checks that the Hyper-V host is ready to build the lab.
.DESCRIPTION
    Verifies Windows edition, CPU virtualization, RAM, free disk space, the Hyper-V
    feature, and whether the ISO files are in place. Read-only: changes nothing.
.EXAMPLE
    .\00-Test-HostReadiness.ps1
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1')
)

$cfg = Import-PowerShellDataFile -Path $ConfigPath
$results = New-Object System.Collections.Generic.List[object]

function Add-Check {
    param([string]$Name, [bool]$Pass, [string]$Detail)
    $results.Add([pscustomobject]@{
        Check  = $Name
        Result = $(if ($Pass) { 'PASS' } else { 'FAIL' })
        Detail = $Detail
    })
}

# Windows edition (Hyper-V needs Pro, Enterprise, or Education)
$edition = (Get-WindowsEdition -Online).Edition
Add-Check 'Windows edition' ($edition -match 'Professional|Enterprise|Education|Server') $edition

# CPU virtualization (SVM on AMD, VT-x on Intel). Reads False if Hyper-V is already running.
$cpu = Get-CimInstance Win32_Processor | Select-Object -First 1
$hvRunning = (Get-CimInstance Win32_ComputerSystem).HypervisorPresent
Add-Check 'CPU virtualization' ($cpu.VirtualizationFirmwareEnabled -or $hvRunning) "$($cpu.Name); hypervisor running: $hvRunning"

# RAM
$ramGB = [math]::Round((Get-CimInstance Win32_ComputerSystem).TotalPhysicalMemory / 1GB, 1)
Add-Check 'RAM (24 GB or more)' ($ramGB -ge 24) "$ramGB GB installed"

# Hyper-V feature
$hv = Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -ErrorAction SilentlyContinue
Add-Check 'Hyper-V feature' ($hv -and $hv.State -eq 'Enabled') $(if ($hv) { $hv.State } else { 'Not found' })

# Free space on the VM drive
$driveLetter = ($cfg.Paths.Root -split ':')[0]
$vol = Get-Volume -DriveLetter $driveLetter -ErrorAction SilentlyContinue
if ($vol) {
    $freeGB = [math]::Round($vol.SizeRemaining / 1GB, 1)
    Add-Check "Free space on ${driveLetter}: (200 GB or more)" ($freeGB -ge 200) "$freeGB GB free"
}
else {
    Add-Check "Drive ${driveLetter}: exists" $false 'Edit Paths in config\lab.psd1'
}

# ISOs
foreach ($key in $cfg.ISOs.Keys) {
    $iso = Join-Path $cfg.Paths.ISOs $cfg.ISOs[$key]
    Add-Check "ISO: $($cfg.ISOs[$key])" (Test-Path $iso) $iso
}

$results | Format-Table -AutoSize -Wrap
if ($results.Result -contains 'FAIL') {
    Write-Warning 'One or more checks failed. Fix them before running 01-New-LabNetwork.ps1.'
}
else {
    Write-Host 'Host is ready.' -ForegroundColor Green
}
