<#
.SYNOPSIS
    Installs and authorizes DHCP on DC01, creates the lab scope, and sets a DNS forwarder.
.DESCRIPTION
    Run on DC01 after the domain controller promotion. Clients (ADMIN01, CL01) get
    addresses from this scope. Supports -WhatIf.
.EXAMPLE
    .\12-Configure-DhcpDns.ps1 -WhatIf
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1')
)

$cfg = Import-PowerShellDataFile -Path $ConfigPath
$net = $cfg.Network
$dc  = $cfg.Machines | Where-Object { $_.Role -eq 'DC' } | Select-Object -First 1
$fqdn = "$($dc.Name).$($cfg.DomainName)"

# DNS forwarder so lab machines can resolve internet names
if ($PSCmdlet.ShouldProcess($net.DnsForwarder, 'Set DNS forwarder')) {
    Set-DnsServerForwarder -IPAddress $net.DnsForwarder
}

# DHCP role
if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Install DHCP Server role')) {
    Install-WindowsFeature -Name DHCP -IncludeManagementTools | Out-Null
    Add-DhcpServerSecurityGroup -ErrorAction SilentlyContinue
    Restart-Service DHCPServer
}

# Authorize in Active Directory
if ($PSCmdlet.ShouldProcess($fqdn, 'Authorize DHCP server in AD')) {
    if (-not (Get-DhcpServerInDC | Where-Object DnsName -eq $fqdn)) {
        Add-DhcpServerInDC -DnsName $fqdn -IPAddress $dc.IP
    }
}

# Scope
if (-not (Get-DhcpServerv4Scope -ErrorAction SilentlyContinue | Where-Object ScopeId -eq $net.Prefix)) {
    if ($PSCmdlet.ShouldProcess($net.Prefix, 'Create DHCP scope')) {
        Add-DhcpServerv4Scope -Name 'LabCorp Clients' -StartRange $net.DhcpStart -EndRange $net.DhcpEnd `
            -SubnetMask '255.255.255.0' -State Active
        Set-DhcpServerv4OptionValue -ScopeId $net.Prefix -Router $net.HostGateway `
            -DnsServer $dc.IP -DnsDomain $cfg.DomainName
    }
}

Write-Host 'DHCP and DNS configured.' -ForegroundColor Green
