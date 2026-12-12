<#
.SYNOPSIS
    Random break/fix drill for the LabCorp lab: breaks one thing at random and gives you a user-style ticket.
.DESCRIPTION
    Run on DC01 as a domain admin. Take a checkpoint first.
      -Action Break   Picks a random fault, applies it, prints the ticket (not the cause).
      -Action Reveal  Shows what was broken and how to diagnose it. Use it after you try.
      -Action Repair  Undoes the fault and clears the drill. Always run this when you are done.
    The cause is stored encoded in C:\Lab\Drills\state.dat so you do not see it by accident.
    Safety: refuses to run unless the domain matches config\lab.psd1 (lab.local).

    Faults (12): RemoveFromGroup, DisableUser, StopDns, DeactivateDhcpScope,
    ExpireAccount, MoveToWrongOU, DeleteDnsRecord, WrongDnsRecord, DisableGpoLink,
    RogueDomainAdmin, WrongDhcpGateway, BadDnsForwarder.
    DisableGpoLink needs the department GPOs from 19-New-DepartmentPolicies.ps1.
    Use -Fault to practice one specific fault instead of a random one.
.EXAMPLE
    .\23-Invoke-RandomDrill.ps1 -Action Break
.EXAMPLE
    .\23-Invoke-RandomDrill.ps1 -Action Break -Fault BadDnsForwarder
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding()]
param(
    [Parameter(Mandatory)][ValidateSet('Break', 'Reveal', 'Repair')][string]$Action,
    [ValidateSet('RemoveFromGroup', 'DisableUser', 'StopDns', 'DeactivateDhcpScope',
        'ExpireAccount', 'MoveToWrongOU', 'DeleteDnsRecord', 'WrongDnsRecord', 'DisableGpoLink',
        'RogueDomainAdmin', 'WrongDhcpGateway', 'BadDnsForwarder')][string]$Fault,
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1')
)

$ErrorActionPreference = 'Stop'
Import-Module ActiveDirectory

$cfg    = Import-PowerShellDataFile -Path $ConfigPath
$domain = Get-ADDomain
if ($domain.DNSRoot -ne $cfg.DomainName) {
    throw "Safety stop: this domain is '$($domain.DNSRoot)', not '$($cfg.DomainName)'. Lab use only."
}

$stateDir  = 'C:\Lab\Drills'
$stateFile = Join-Path $stateDir 'state.dat'
$labOU     = "OU=$($cfg.OrgName),$($domain.DistinguishedName)"
$usersOU   = "OU=Users,$labOU"
$zone      = $cfg.DomainName
$fsName    = ($cfg.Machines | Where-Object { $_.Role -eq 'FileServer' } | Select-Object -First 1).Name

function Save-State($obj) {
    if (-not (Test-Path $stateDir)) { New-Item -ItemType Directory -Path $stateDir | Out-Null }
    $json = $obj | ConvertTo-Json -Compress
    [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($json)) | Set-Content -Path $stateFile -Encoding ASCII
}
function Get-State {
    if (-not (Test-Path $stateFile)) { return $null }
    $b64 = (Get-Content -Path $stateFile -Raw).Trim()
    [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($b64)) | ConvertFrom-Json
}
function Get-FsRecord {
    $rec = Get-DnsServerResourceRecord -ZoneName $zone -Name $fsName -RRType A -ErrorAction SilentlyContinue
    if (-not $rec) { throw "No DNS A record for $fsName in $zone. Is the file server joined?" }
    return $rec
}

switch ($Action) {

    'Break' {
        if (Test-Path $stateFile) { throw 'A drill is already active. Run -Action Repair first.' }
        Write-Host 'Have you taken a checkpoint of the lab VMs? Type YES to continue: ' -NoNewline
        if ((Read-Host) -ne 'YES') { Write-Host 'Cancelled.'; return }

        $all = 'RemoveFromGroup', 'DisableUser', 'StopDns', 'DeactivateDhcpScope',
               'ExpireAccount', 'MoveToWrongOU', 'DeleteDnsRecord', 'WrongDnsRecord', 'DisableGpoLink',
               'RogueDomainAdmin', 'WrongDhcpGateway', 'BadDnsForwarder'
        $fault = if ($Fault) { $Fault } else { Get-Random -InputObject $all }

        # Pick a normal enabled lab user (never built-in, admin, service or contractor accounts)
        $users = Get-ADUser -Filter 'Enabled -eq $true' -SearchBase $usersOU -Properties Department, AccountExpirationDate |
            Where-Object { $_.Department -and $_.Department -ne 'Contractors' -and
                           $_.SamAccountName -notin @('Administrator', 'krbtgt', 'Guest') }

        switch ($fault) {
            'RemoveFromGroup' {
                $cands = foreach ($u in $users) {
                    $g = "GG-$($u.Department)"
                    if (Get-ADGroup -Filter "Name -eq '$g'" -ErrorAction SilentlyContinue) {
                        $member = Get-ADGroupMember -Identity $g | Where-Object SamAccountName -eq $u.SamAccountName
                        if ($member) { [pscustomobject]@{ User = $u; Group = $g } }
                    }
                }
                $pick = Get-Random -InputObject @($cands)
                Remove-ADGroupMember -Identity $pick.Group -Members $pick.User -Confirm:$false
                Save-State @{ Fault = $fault; Sam = $pick.User.SamAccountName; Group = $pick.Group }
                $ticket = "$($pick.User.GivenName) $($pick.User.Surname) in $($pick.User.Department) says they can't open the $($pick.User.Department) shared folder this morning. It said 'Access is denied'. It worked yesterday."
            }
            'DisableUser' {
                $pick = Get-Random -InputObject @($users)
                Disable-ADAccount -Identity $pick.SamAccountName
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName }
                $ticket = "$($pick.GivenName) $($pick.Surname) says their password stopped working and they can't sign in to their computer. They haven't changed anything."
            }
            'StopDns' {
                Stop-Service -Name DNS -Force
                Save-State @{ Fault = $fault }
                $ticket = 'Several users say shared drives won''t open and logging in is very slow. Started a few minutes ago.'
            }
            'DeactivateDhcpScope' {
                Set-DhcpServerv4Scope -ScopeId $cfg.Network.Prefix -State InActive
                Save-State @{ Fault = $fault; Scope = $cfg.Network.Prefix }
                $ticket = 'A newly started computer says it has no network connection. Machines that were already on are working.'
            }
            'ExpireAccount' {
                $pick = Get-Random -InputObject @($users | Where-Object { -not $_.AccountExpirationDate })
                Set-ADAccountExpiration -Identity $pick.SamAccountName -DateTime (Get-Date).AddDays(-1)
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName }
                $ticket = "$($pick.GivenName) $($pick.Surname) says Windows told them their account has expired and won't let them sign in. They are a full-time employee and nobody told them anything."
            }
            'MoveToWrongOU' {
                $pick = Get-Random -InputObject @($users)
                $orig = ($pick.DistinguishedName -split ',', 2)[1]
                $wrong = "OU=Contractors,$usersOU"
                if (-not (Get-ADOrganizationalUnit -Filter "DistinguishedName -eq '$wrong'" -ErrorAction SilentlyContinue)) {
                    throw 'OU=Contractors is missing. Run 18-New-CompanyStructure.ps1 first.'
                }
                Move-ADObject -Identity $pick.DistinguishedName -TargetPath $wrong
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName; Original = $orig }
                $ticket = "$($pick.GivenName) $($pick.Surname) in $($pick.Department) says their screen locks much sooner than their coworkers' screens, and some tools that coworkers can open are blocked for them. It started after the weekend."
            }
            'DeleteDnsRecord' {
                $rec = Get-FsRecord
                $ip  = $rec.RecordData.IPv4Address.IPAddressToString
                Remove-DnsServerResourceRecord -ZoneName $zone -InputObject $rec -Force
                Save-State @{ Fault = $fault; Name = $fsName; IP = $ip }
                $ticket = "Users say the shared drives won't open and the error says the network path was not found. The file server is turned on and some people connected earlier today."
            }
            'WrongDnsRecord' {
                $rec = Get-FsRecord
                $old = $rec.RecordData.IPv4Address.IPAddressToString
                $new = $rec.Clone()
                $new.RecordData.IPv4Address = [System.Net.IPAddress]::Parse('192.168.50.99')
                Set-DnsServerResourceRecord -ZoneName $zone -OldInputObject $rec -NewInputObject $new
                Save-State @{ Fault = $fault; Name = $fsName; IP = $old }
                $ticket = "Everyone says the shared drives time out and never open since this morning. The file server shows as running in Hyper-V."
            }
            'DisableGpoLink' {
                $depts = foreach ($d in $cfg.Departments) {
                    if (Get-GPO -Name "LAB-User-$d" -ErrorAction SilentlyContinue) { $d }
                }
                if (-not $depts) { throw 'No LAB-User-* GPOs found. Run 19-New-DepartmentPolicies.ps1 first.' }
                $d  = Get-Random -InputObject @($depts)
                $ou = "OU=$d,$usersOU"
                Set-GPLink -Name "LAB-User-$d" -Target $ou -LinkEnabled No
                Save-State @{ Fault = $fault; Dept = $d; OU = $ou }
                $ticket = "People in $d say their computers no longer lock on their own after a few minutes of sitting idle. Security noticed it in a review. Nobody has changed anything on the computers."
            }
            'RogueDomainAdmin' {
                $pick = Get-Random -InputObject @($users | Where-Object { $_.Department -ne 'IT' })
                Add-ADGroupMember -Identity 'Domain Admins' -Members $pick.SamAccountName
                Save-State @{ Fault = $fault; Sam = $pick.SamAccountName }
                $ticket = "The security team's weekly review flagged an unfamiliar account with administrator rights. Nobody on the IT team remembers granting it. Find out who it is, how it happened, and fix it."
            }
            'WrongDhcpGateway' {
                $scope = $cfg.Network.Prefix
                $old   = (Get-DhcpServerv4OptionValue -ScopeId $scope -OptionId 3).Value -join ','
                Set-DhcpServerv4OptionValue -ScopeId $scope -Router '192.168.50.254'
                Save-State @{ Fault = $fault; Scope = $scope; Router = $old }
                $ticket = "A newly started computer gets an IP address and can open the file server, but it has no internet. Computers that were already on are fine."
            }
            'BadDnsForwarder' {
                $old = (Get-DnsServerForwarder).IPAddress.IPAddressToString -join ','
                Set-DnsServerForwarder -IPAddress '10.255.255.1'
                Save-State @{ Fault = $fault; Forwarders = $old }
                $ticket = "Websites won't load on anybody's computer, but the shared drives and internal tools still work fine. Started this morning."
            }
        }
        Write-Host ''
        Write-Host '=== TICKET ===' -ForegroundColor Yellow
        Write-Host $ticket
        Write-Host ''
        Write-Host 'Diagnose it out loud, as if on an interview. Run -Action Reveal when done, then -Action Repair.'
    }

    'Reveal' {
        $s = Get-State
        if (-not $s) { Write-Host 'No active drill.'; return }
        Write-Host "Cause: $($s.Fault)" -ForegroundColor Cyan
        switch ($s.Fault) {
            'RemoveFromGroup'     { Write-Host "User $($s.Sam) was removed from $($s.Group). Check: Get-ADPrincipalGroupMembership $($s.Sam). Change event: 4729 on a DC." }
            'DisableUser'         { Write-Host "Account $($s.Sam) was disabled. Check: Get-ADUser $($s.Sam) -Properties Enabled. Change event: 4725." }
            'StopDns'             { Write-Host 'The DNS service on the DC was stopped. Check: ipconfig /all, nslookup, Get-Service DNS, dcdiag /test:dns.' }
            'DeactivateDhcpScope' { Write-Host "The DHCP scope $($s.Scope) was deactivated. Check: Get-DhcpServerv4Scope, ipconfig /renew." }
            'ExpireAccount'       { Write-Host "Account $($s.Sam) was given an expiration date in the past. Check: Get-ADUser $($s.Sam) -Properties AccountExpirationDate. Fix: Clear-ADAccountExpiration." }
            'MoveToWrongOU'       { Write-Host "User $($s.Sam) was moved to OU=Contractors from $($s.Original), so the strict contractor GPO applied. Check: Get-ADUser $($s.Sam) (DistinguishedName), gpresult /r. Fix: Move-ADObject back." }
            'DeleteDnsRecord'     { Write-Host "The DNS A record for $($s.Name) ($($s.IP)) was deleted. Check: nslookup $($s.Name), Resolve-DnsName, Get-DnsServerResourceRecord. Note: the server may re-register itself with ipconfig /registerdns." }
            'WrongDnsRecord'      { Write-Host "The DNS A record for $($s.Name) was changed to 192.168.50.99 (correct: $($s.IP)). Check: nslookup $($s.Name) against ping and ipconfig on the server." }
            'DisableGpoLink'      { Write-Host "The link of LAB-User-$($s.Dept) to $($s.OU) was disabled. Check: gpresult /r on a $($s.Dept) user, Get-GPInheritance -Target '$($s.OU)'." }
            'RogueDomainAdmin'    { Write-Host "Account $($s.Sam) was added to Domain Admins. Check: Get-ADGroupMember 'Domain Admins'. Change event: 4728 on a DC (who added it and when). Fix: remove it, then investigate." }
            'WrongDhcpGateway'    { Write-Host "The DHCP router option (003) was changed to 192.168.50.254 (correct: $($s.Router)). Check: ipconfig /all on the client, Get-DhcpServerv4OptionValue -OptionId 3." }
            'BadDnsForwarder'     { Write-Host "The DNS forwarder was changed to 10.255.255.1 (correct: $($s.Forwarders)). Check: nslookup for an internal name vs an internet name, Get-DnsServerForwarder." }
        }
    }

    'Repair' {
        $s = Get-State
        if (-not $s) { Write-Host 'No active drill.'; return }
        switch ($s.Fault) {
            'RemoveFromGroup'     { Add-ADGroupMember -Identity $s.Group -Members $s.Sam -ErrorAction SilentlyContinue }
            'DisableUser'         { Enable-ADAccount -Identity $s.Sam }
            'StopDns'             { Start-Service -Name DNS }
            'DeactivateDhcpScope' { Set-DhcpServerv4Scope -ScopeId $s.Scope -State Active }
            'ExpireAccount'       { Clear-ADAccountExpiration -Identity $s.Sam }
            'MoveToWrongOU'       {
                $u = Get-ADUser -Identity $s.Sam
                Move-ADObject -Identity $u.DistinguishedName -TargetPath $s.Original
            }
            'DeleteDnsRecord'     {
                if (-not (Get-DnsServerResourceRecord -ZoneName $zone -Name $s.Name -RRType A -ErrorAction SilentlyContinue)) {
                    Add-DnsServerResourceRecordA -ZoneName $zone -Name $s.Name -IPv4Address $s.IP
                }
            }
            'WrongDnsRecord'      {
                $rec = Get-FsRecord
                $new = $rec.Clone()
                $new.RecordData.IPv4Address = [System.Net.IPAddress]::Parse($s.IP)
                Set-DnsServerResourceRecord -ZoneName $zone -OldInputObject $rec -NewInputObject $new
            }
            'DisableGpoLink'      { Set-GPLink -Name "LAB-User-$($s.Dept)" -Target $s.OU -LinkEnabled Yes }
            'RogueDomainAdmin'    { Remove-ADGroupMember -Identity 'Domain Admins' -Members $s.Sam -Confirm:$false }
            'WrongDhcpGateway'    { Set-DhcpServerv4OptionValue -ScopeId $s.Scope -Router ($s.Router -split ',') }
            'BadDnsForwarder'     { Set-DnsServerForwarder -IPAddress ($s.Forwarders -split ',') }
        }
        Remove-Item -Path $stateFile -Force
        Write-Host "Repaired ($($s.Fault)). Drill cleared. Run .\22-Test-LabHealth.ps1 to confirm." -ForegroundColor Green
    }
}
