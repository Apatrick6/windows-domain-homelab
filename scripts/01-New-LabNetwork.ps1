<#
.SYNOPSIS
    Creates the internal Hyper-V switch and a NAT so lab VMs can reach the internet.
.DESCRIPTION
    Idempotent: safe to run again. Supports -WhatIf.
.EXAMPLE
    .\01-New-LabNetwork.ps1 -WhatIf
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1')
)

$net = (Import-PowerShellDataFile -Path $ConfigPath).Network
$ifAlias = "vEthernet ($($net.SwitchName))"

if (-not (Get-VMSwitch -Name $net.SwitchName -ErrorAction SilentlyContinue)) {
    if ($PSCmdlet.ShouldProcess($net.SwitchName, 'Create internal virtual switch')) {
        New-VMSwitch -Name $net.SwitchName -SwitchType Internal | Out-Null
    }
}
else { Write-Verbose "Switch $($net.SwitchName) already exists." }

if (-not (Get-NetIPAddress -InterfaceAlias $ifAlias -IPAddress $net.HostGateway -ErrorAction SilentlyContinue)) {
    if ($PSCmdlet.ShouldProcess($ifAlias, "Assign $($net.HostGateway)/$($net.PrefixLength)")) {
        New-NetIPAddress -InterfaceAlias $ifAlias -IPAddress $net.HostGateway -PrefixLength $net.PrefixLength | Out-Null
    }
}
else { Write-Verbose "Host gateway address already set." }

if (-not (Get-NetNat -Name $net.NatName -ErrorAction SilentlyContinue)) {
    if ($PSCmdlet.ShouldProcess($net.NatName, "Create NAT for $($net.Prefix)/$($net.PrefixLength)")) {
        New-NetNat -Name $net.NatName -InternalIPInterfaceAddressPrefix "$($net.Prefix)/$($net.PrefixLength)" | Out-Null
    }
}
else { Write-Verbose "NAT $($net.NatName) already exists." }

Write-Host "Lab network ready: switch '$($net.SwitchName)', gateway $($net.HostGateway)." -ForegroundColor Green
