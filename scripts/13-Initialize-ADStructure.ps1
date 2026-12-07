<#
.SYNOPSIS
    Builds the OU structure, groups, and users, and enables the AD Recycle Bin.
.DESCRIPTION
    Run on DC01 after the domain exists. Idempotent: existing objects are skipped.
    Group design follows account / global / domain-local practice:
      users -> GG-<Dept> (global group) -> DL-Share-<Dept>-RW (domain local group on a share)
    Users are created from data\users.csv with a password you type at the prompt, and
    must change it at first logon. Supports -WhatIf.
.EXAMPLE
    .\13-Initialize-ADStructure.ps1 -WhatIf
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
#Requires -Modules ActiveDirectory
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1'),
    [string]$UserCsv    = (Join-Path $PSScriptRoot '..\data\users.csv'),
    [securestring]$InitialPassword
)

Import-Module ActiveDirectory
$cfg    = Import-PowerShellDataFile -Path $ConfigPath
$domain = Get-ADDomain
$root   = $domain.DistinguishedName
$upnSuffix = $domain.DNSRoot

function New-LabOU {
    param([string]$Name, [string]$Path)
    $dn = "OU=$Name,$Path"
    if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$dn'" -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess($dn, 'Create OU')) {
            New-ADOrganizationalUnit -Name $Name -Path $Path -ProtectedFromAccidentalDeletion $true
        }
    }
    return $dn
}

function New-LabGroup {
    param([string]$Name, [string]$Path, [ValidateSet('Global', 'DomainLocal')][string]$Scope)
    if (-not (Get-ADGroup -Filter "Name -eq '$Name'" -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess($Name, "Create $Scope security group")) {
            New-ADGroup -Name $Name -GroupScope $Scope -GroupCategory Security -Path $Path
        }
    }
}

# --- AD Recycle Bin (cannot be turned off once enabled) ---
if (-not (Get-ADOptionalFeature -Filter "Name -eq 'Recycle Bin Feature'").EnabledScopes) {
    if ($PSCmdlet.ShouldProcess($domain.Forest, 'Enable AD Recycle Bin')) {
        Enable-ADOptionalFeature -Identity 'Recycle Bin Feature' -Scope ForestOrConfigurationSet `
            -Target $domain.Forest -Confirm:$false
    }
}

# --- OU tree ---
$base       = New-LabOU -Name $cfg.OrgName -Path $root
$usersOU    = New-LabOU -Name 'Users'            -Path $base
$groupsOU   = New-LabOU -Name 'Groups'           -Path $base
$null       = New-LabOU -Name 'Workstations'     -Path $base
$null       = New-LabOU -Name 'Servers'          -Path $base
$null       = New-LabOU -Name 'Admins'           -Path $base
$null       = New-LabOU -Name 'ServiceAccounts'  -Path $base
$null       = New-LabOU -Name 'Disabled'         -Path $base

foreach ($dept in $cfg.Departments) {
    $null = New-LabOU -Name $dept -Path $usersOU
    New-LabGroup -Name "GG-$dept" -Path $groupsOU -Scope Global
    New-LabGroup -Name "DL-Share-$dept-RW" -Path $groupsOU -Scope DomainLocal
    if ((Get-ADGroup -Filter "Name -eq 'GG-$dept'" -ErrorAction SilentlyContinue) -and
        (Get-ADGroup -Filter "Name -eq 'DL-Share-$dept-RW'" -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess("GG-$dept", "Add to DL-Share-$dept-RW")) {
            Add-ADGroupMember -Identity "DL-Share-$dept-RW" -Members "GG-$dept" -ErrorAction SilentlyContinue
        }
    }
}
New-LabGroup -Name 'GG-Helpdesk' -Path $groupsOU -Scope Global

# --- Users from CSV ---
if (-not $InitialPassword) {
    $InitialPassword = Read-Host 'Initial password for lab users (must meet policy)' -AsSecureString
}

foreach ($u in Import-Csv -Path $UserCsv) {
    if (Get-ADUser -Filter "SamAccountName -eq '$($u.SamAccountName)'" -ErrorAction SilentlyContinue) {
        Write-Verbose "$($u.SamAccountName) exists. Skipping."
        continue
    }
    $path = "OU=$($u.Department),$usersOU"
    if ($PSCmdlet.ShouldProcess($u.SamAccountName, "Create user in $($u.Department)")) {
        New-ADUser -Name "$($u.GivenName) $($u.Surname)" `
            -GivenName $u.GivenName -Surname $u.Surname `
            -SamAccountName $u.SamAccountName `
            -UserPrincipalName "$($u.SamAccountName)@$upnSuffix" `
            -Department $u.Department -Title $u.Title -Path $path `
            -AccountPassword $InitialPassword -ChangePasswordAtLogon $true -Enabled $true
        Add-ADGroupMember -Identity "GG-$($u.Department)" -Members $u.SamAccountName
    }
}

Write-Host 'AD structure, groups, and users are in place.' -ForegroundColor Green
