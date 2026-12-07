<#
.SYNOPSIS
    Joins a lab machine to the domain and places it in the correct OU.
.DESCRIPTION
    Run inside FS01, ADMIN01, or CL01. FS01 goes to the Servers OU; ADMIN01 and CL01
    go to Workstations. Prompts for a domain account that can join computers
    (for example LAB\Administrator). The machine restarts when the join finishes.
.EXAMPLE
    .\15-Join-Domain.ps1 -WhatIf
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1'),
    [pscredential]$Credential
)

$cfg = Import-PowerShellDataFile -Path $ConfigPath
$me  = $cfg.Machines | Where-Object { $_.Name -eq $env:COMPUTERNAME }
if (-not $me) { throw "$env:COMPUTERNAME is not in the config. Run 10-Initialize-Server.ps1 first." }

if ((Get-CimInstance Win32_ComputerSystem).PartOfDomain) {
    Write-Host "$env:COMPUTERNAME is already domain-joined." -ForegroundColor Yellow
    return
}

$domainDn = ($cfg.DomainName -split '\.' | ForEach-Object { "DC=$_" }) -join ','
$ouName   = if ($me.Role -eq 'FileServer') { 'Servers' } else { 'Workstations' }
$ouPath   = "OU=$ouName,OU=$($cfg.OrgName),$domainDn"

if (-not $Credential) { $Credential = Get-Credential -Message "Domain account to join $($cfg.DomainName)" }

if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, "Join $($cfg.DomainName) in $ouPath and restart")) {
    Add-Computer -DomainName $cfg.DomainName -OUPath $ouPath -Credential $Credential -Restart
}
