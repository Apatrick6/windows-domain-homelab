<#
.SYNOPSIS
    Installs AD DS and DNS on DC01 and creates the lab forest.
.DESCRIPTION
    Run on DC01 after 10-Initialize-Server.ps1. Prompts for the Directory Services
    Restore Mode (DSRM) password; nothing is stored in the repo. The server restarts
    automatically when promotion finishes.
.EXAMPLE
    .\11-Install-DomainController.ps1 -WhatIf
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1'),
    [securestring]$SafeModePassword
)

$cfg = Import-PowerShellDataFile -Path $ConfigPath

if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Install AD DS role and DNS')) {
    Install-WindowsFeature -Name AD-Domain-Services, DNS -IncludeManagementTools | Out-Null
}

if ($PSCmdlet.ShouldProcess($cfg.DomainName, 'Promote to domain controller (new forest)')) {
    if (-not $SafeModePassword) {
        $SafeModePassword = Read-Host 'Enter a DSRM (safe mode) password' -AsSecureString
    }
    Import-Module ADDSDeployment
    Install-ADDSForest `
        -DomainName $cfg.DomainName `
        -DomainNetbiosName $cfg.NetbiosName `
        -ForestMode WinThreshold -DomainMode WinThreshold `
        -InstallDns:$true `
        -SafeModeAdministratorPassword $SafeModePassword `
        -NoRebootOnCompletion:$false `
        -Force:$true
}
