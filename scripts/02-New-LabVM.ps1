<#
.SYNOPSIS
    Creates the lab virtual machines defined in config\lab.psd1.
.DESCRIPTION
    Creates Generation 2 VMs with dynamic memory, a dynamic VHDX, Secure Boot,
    a virtual TPM where required (Windows 11), the install ISO attached, and
    Guest Services enabled. It does not install Windows: start the VM, connect
    with Virtual Machine Connection, and press a key to boot from the ISO.
.PARAMETER Name
    One or more machine names from the config (for example DC01). Default: all.
.EXAMPLE
    .\02-New-LabVM.ps1 -Name DC01 -WhatIf
.EXAMPLE
    .\02-New-LabVM.ps1
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess)]
param(
    [string[]]$Name,
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1')
)

$cfg = Import-PowerShellDataFile -Path $ConfigPath
$machines = $cfg.Machines
if ($Name) { $machines = $machines | Where-Object { $Name -contains $_.Name } }
if (-not $machines) { throw "No matching machines found in $ConfigPath." }

foreach ($m in $machines) {
    if (Get-VM -Name $m.Name -ErrorAction SilentlyContinue) {
        Write-Warning "$($m.Name) already exists. Skipping."
        continue
    }

    $iso = Join-Path $cfg.Paths.ISOs $cfg.ISOs[$m.ISO]
    if (-not (Test-Path $iso)) { throw "ISO not found: $iso" }

    $vmPath = $cfg.Paths.VMs
    $vhd    = Join-Path $vmPath "$($m.Name)\$($m.Name).vhdx"

    if ($PSCmdlet.ShouldProcess($m.Name, "Create VM ($($m.CPU) vCPU, $($m.MemStartGB) GB start, $($m.DiskGB) GB disk)")) {
        $null = New-Item -ItemType Directory -Path (Split-Path $vhd) -Force

        New-VM -Name $m.Name -Generation 2 `
               -MemoryStartupBytes ([int64]$m.MemStartGB * 1GB) `
               -NewVHDPath $vhd -NewVHDSizeBytes ([int64]$m.DiskGB * 1GB) `
               -SwitchName $cfg.Network.SwitchName -Path $vmPath | Out-Null

        Set-VMProcessor -VMName $m.Name -Count $m.CPU
        Set-VMMemory -VMName $m.Name -DynamicMemoryEnabled $true `
                     -MinimumBytes 1GB -StartupBytes ([int64]$m.MemStartGB * 1GB) `
                     -MaximumBytes ([int64]$m.MemMaxGB * 1GB)

        Add-VMDvdDrive -VMName $m.Name -Path $iso
        $dvd = Get-VMDvdDrive -VMName $m.Name
        Set-VMFirmware -VMName $m.Name -FirstBootDevice $dvd -EnableSecureBoot On

        if ($m.Tpm) {
            Set-VMKeyProtector -VMName $m.Name -NewLocalKeyProtector
            Enable-VMTPM -VMName $m.Name
        }

        Enable-VMIntegrationService -VMName $m.Name -Name 'Guest Service Interface'
        Set-VM -VMName $m.Name -AutomaticStopAction ShutDown -AutomaticStartAction Nothing

        Write-Host "Created $($m.Name). Start it, connect, and press a key to boot the ISO." -ForegroundColor Green
    }
}
