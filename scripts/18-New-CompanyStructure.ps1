<#
.SYNOPSIS
    Adds AD sites and subnets, admin tiers, service accounts, and contractors with expiry dates.
.DESCRIPTION
    Run on DC01 after 13-Initialize-ADStructure.ps1. Idempotent. Supports -WhatIf.
      - Renames Default-First-Site-Name to HQ, adds Dallas and Remote sites, and one subnet each
      - Admin tiers: OU=Tier0/Tier1/Tier2 under OU=Admins, a GG-TierN-Admins group for each,
        and a few separate admin accounts (adm-*). Nobody is added to Domain Admins here.
      - Service accounts (svc-*) in OU=ServiceAccounts with long random passwords
      - Contractors in OU=Contractors under OU=Users, each with an account expiration date
        (one is already expired on purpose, for break/fix practice)
    All names are fictional. Admin and contractor accounts use the password you type at the
    prompt, and must change it at first logon.
.EXAMPLE
    .\18-New-CompanyStructure.ps1 -WhatIf
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
#Requires -Modules ActiveDirectory
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1'),
    [securestring]$InitialPassword
)

Import-Module ActiveDirectory
$cfg    = Import-PowerShellDataFile -Path $ConfigPath
$domain = Get-ADDomain
$base   = "OU=$($cfg.OrgName),$($domain.DistinguishedName)"
$upn    = $domain.DNSRoot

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

function New-RandomPassword {
    # Builds the SecureString one character at a time, so no plain-text string is converted.
    $chars = 'abcdefghijkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789!@#$%^&*'.ToCharArray()
    $bytes = New-Object byte[] 32
    [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($bytes)
    $secure = New-Object System.Security.SecureString
    foreach ($c in 'Aa1!'.ToCharArray()) { $secure.AppendChar($c) }   # all four character classes
    foreach ($b in $bytes) { $secure.AppendChar($chars[$b % $chars.Length]) }
    $secure.MakeReadOnly()
    return $secure
}

# ---------------- Sites and subnets ----------------
$sites = @(
    @{ Name = 'HQ';     Subnet = '192.168.50.0/24'; Description = 'Headquarters (the lab network)' }
    @{ Name = 'Dallas'; Subnet = '192.168.60.0/24'; Description = 'Dallas branch (planned)' }
    @{ Name = 'Remote'; Subnet = '192.168.70.0/24'; Description = 'Remote workers (planned)' }
)

$default = Get-ADReplicationSite -Filter "Name -eq 'Default-First-Site-Name'" -ErrorAction SilentlyContinue
if ($default -and -not (Get-ADReplicationSite -Filter "Name -eq 'HQ'" -ErrorAction SilentlyContinue)) {
    if ($PSCmdlet.ShouldProcess('Default-First-Site-Name', 'Rename to HQ')) {
        Rename-ADObject -Identity $default.DistinguishedName -NewName 'HQ'
    }
}
foreach ($s in $sites) {
    if (-not (Get-ADReplicationSite -Filter "Name -eq '$($s.Name)'" -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess($s.Name, 'Create AD site')) {
            New-ADReplicationSite -Name $s.Name -Description $s.Description
        }
    }
    if (-not (Get-ADReplicationSubnet -Filter "Name -eq '$($s.Subnet)'" -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess($s.Subnet, "Create subnet in site $($s.Name)")) {
            New-ADReplicationSubnet -Name $s.Subnet -Site $s.Name -Description $s.Description
        }
    }
}

# ---------------- Admin tiers ----------------
if (-not $InitialPassword) {
    $InitialPassword = Read-Host 'Initial password for admin and contractor accounts (must meet policy)' -AsSecureString
}

$adminsOU = "OU=Admins,$base"
$groupsOU = "OU=Groups,$base"
$tiers = @{ Tier0 = 'Domain controllers and identity'; Tier1 = 'Servers and applications'; Tier2 = 'Workstations and users' }
foreach ($t in $tiers.Keys) {
    $tierOU = New-LabOU -Name $t -Path $adminsOU
    $gName  = "GG-$t-Admins"
    if (-not (Get-ADGroup -Filter "Name -eq '$gName'" -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess($gName, 'Create tier admin group')) {
            New-ADGroup -Name $gName -GroupScope Global -GroupCategory Security -Path $groupsOU -Description $tiers[$t]
        }
    }
}

$admins = @(
    @{ Sam = 'adm-amorgan'; Given = 'Alex';   Sur = 'Morgan'; Tier = 'Tier0' }
    @{ Sam = 'adm-pnair';   Given = 'Priya';  Sur = 'Nair';   Tier = 'Tier1' }
    @{ Sam = 'adm-jellis';  Given = 'Jordan'; Sur = 'Ellis';  Tier = 'Tier2' }
)
foreach ($a in $admins) {
    if (Get-ADUser -Filter "SamAccountName -eq '$($a.Sam)'" -ErrorAction SilentlyContinue) { continue }
    if ($PSCmdlet.ShouldProcess($a.Sam, "Create $($a.Tier) admin account")) {
        New-ADUser -Name "$($a.Given) $($a.Sur) (admin)" -GivenName $a.Given -Surname $a.Sur `
            -SamAccountName $a.Sam -UserPrincipalName "$($a.Sam)@$upn" `
            -Path "OU=$($a.Tier),$adminsOU" -Description "$($a.Tier) administrative account" `
            -AccountPassword $InitialPassword -ChangePasswordAtLogon $true -Enabled $true
        Add-ADGroupMember -Identity "GG-$($a.Tier)-Admins" -Members $a.Sam
    }
}

# ---------------- Service accounts ----------------
$svcOU = "OU=ServiceAccounts,$base"
$svc = @(
    @{ Sam = 'svc-sql';    Desc = 'SQL Server service (fictional)' }
    @{ Sam = 'svc-backup'; Desc = 'Backup agent (fictional)' }
    @{ Sam = 'svc-web';    Desc = 'Intranet web app pool (fictional)' }
    @{ Sam = 'svc-print';  Desc = 'Print server service (fictional)' }
    @{ Sam = 'svc-scan';   Desc = 'Vulnerability scanner (fictional)' }
)
foreach ($s in $svc) {
    if (Get-ADUser -Filter "SamAccountName -eq '$($s.Sam)'" -ErrorAction SilentlyContinue) { continue }
    if ($PSCmdlet.ShouldProcess($s.Sam, 'Create service account')) {
        New-ADUser -Name $s.Sam -SamAccountName $s.Sam -UserPrincipalName "$($s.Sam)@$upn" `
            -Path $svcOU -Description $s.Desc -AccountPassword (New-RandomPassword) `
            -PasswordNeverExpires $true -CannotChangePassword $true -Enabled $true
    }
}

# ---------------- Contractors with expiry dates ----------------
$usersOU = "OU=Users,$base"
$conOU   = New-LabOU -Name 'Contractors' -Path $usersOU
if (-not (Get-ADGroup -Filter "Name -eq 'GG-Contractors'" -ErrorAction SilentlyContinue)) {
    if ($PSCmdlet.ShouldProcess('GG-Contractors', 'Create group')) {
        New-ADGroup -Name 'GG-Contractors' -GroupScope Global -GroupCategory Security -Path $groupsOU
    }
}
# DaysToExpire: negative = already expired (for practice)
$contractors = @(
    @{ Given = 'Marcus'; Sur = 'Bell';     DaysToExpire = 30 }
    @{ Given = 'Elena';  Sur = 'Vasquez';  DaysToExpire = 45 }
    @{ Given = 'Omar';   Sur = 'Haddad';   DaysToExpire = 60 }
    @{ Given = 'Grace';  Sur = 'Lindqvist'; DaysToExpire = 90 }
    @{ Given = 'Tomas';  Sur = 'Novak';    DaysToExpire = 90 }
    @{ Given = 'Ines';   Sur = 'Duarte';   DaysToExpire = 14 }
    @{ Given = 'Wesley'; Sur = 'Park';     DaysToExpire = 120 }
    @{ Given = 'Nadia';  Sur = 'Rahman';   DaysToExpire = -5 }
    @{ Given = 'Colin';  Sur = 'Frost';    DaysToExpire = -20 }
    @{ Given = 'Yara';   Sur = 'Mendez';   DaysToExpire = 7 }
)
foreach ($c in $contractors) {
    $sam = ("c-" + $c.Given.Substring(0, 1) + $c.Sur).ToLower()
    if ($sam.Length -gt 20) { $sam = $sam.Substring(0, 20) }
    if (Get-ADUser -Filter "SamAccountName -eq '$sam'" -ErrorAction SilentlyContinue) { continue }
    $expires = (Get-Date).Date.AddDays($c.DaysToExpire)
    if ($PSCmdlet.ShouldProcess($sam, "Create contractor, expires $($expires.ToString('yyyy-MM-dd'))")) {
        New-ADUser -Name "$($c.Given) $($c.Sur)" -GivenName $c.Given -Surname $c.Sur `
            -SamAccountName $sam -UserPrincipalName "$sam@$upn" -Path $conOU `
            -Title 'Contractor' -Department 'Contractors' -Description 'Contractor (fictional)' `
            -AccountPassword $InitialPassword -ChangePasswordAtLogon $true -Enabled $true `
            -AccountExpirationDate $expires
        Add-ADGroupMember -Identity 'GG-Contractors' -Members $sam
    }
}

Write-Host 'Sites, admin tiers, service accounts, and contractors are in place (a dry run changes nothing).' -ForegroundColor Green
