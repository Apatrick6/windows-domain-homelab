<#
.SYNOPSIS
    First-boot setup inside a VM: computer name, static IP (if configured), DNS, time zone.
.DESCRIPTION
    Run inside the VM as Administrator after Windows is installed and files are copied
    to C:\Lab. Looks the machine up in config\lab.psd1. Machines with IP = $null keep DHCP.
    The domain controller points DNS at itself; every other machine points at DC01.
    Restarts the computer if it was renamed.
.EXAMPLE
    .\10-Initialize-Server.ps1 -ComputerName DC01 -WhatIf
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)][string]$ComputerName,
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1')
)

$cfg = Import-PowerShellDataFile -Path $ConfigPath
$me  = $cfg.Machines | Where-Object { $_.Name -eq $ComputerName }
if (-not $me) { throw "$ComputerName is not defined in $ConfigPath." }
$dc  = $cfg.Machines | Where-Object { $_.Role -eq 'DC' } | Select-Object -First 1

if ($PSCmdlet.ShouldProcess($ComputerName, "Set time zone $($cfg.TimeZone)")) {
    Set-TimeZone -Id $cfg.TimeZone
}

if ($me.IP) {
    $adapter = Get-NetAdapter | Where-Object Status -eq 'Up' | Select-Object -First 1
    if (-not $adapter) { throw 'No network adapter is up.' }

    if ($PSCmdlet.ShouldProcess($adapter.Name, "Set static IP $($me.IP)/$($cfg.Network.PrefixLength)")) {
        Set-NetIPInterface -InterfaceIndex $adapter.ifIndex -Dhcp Disabled
        Get-NetIPAddress -InterfaceIndex $adapter.ifIndex -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Remove-NetIPAddress -Confirm:$false
        Get-NetRoute -InterfaceIndex $adapter.ifIndex -DestinationPrefix '0.0.0.0/0' -ErrorAction SilentlyContinue |
            Remove-NetRoute -Confirm:$false
        New-NetIPAddress -InterfaceIndex $adapter.ifIndex -IPAddress $me.IP `
            -PrefixLength $cfg.Network.PrefixLength -DefaultGateway $cfg.Network.HostGateway | Out-Null

        $dns = if ($me.Role -eq 'DC') { $me.IP } else { $dc.IP }
        Set-DnsClientServerAddress -InterfaceIndex $adapter.ifIndex -ServerAddresses $dns
    }
}

if ($env:COMPUTERNAME -ne $ComputerName) {
    if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, "Rename to $ComputerName and restart")) {
        Rename-Computer -NewName $ComputerName -Force
        Restart-Computer -Force
    }
}
else {
    Write-Host "$ComputerName is configured." -ForegroundColor Green
}
