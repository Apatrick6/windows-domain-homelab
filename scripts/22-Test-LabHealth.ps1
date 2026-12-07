<#
.SYNOPSIS
    Quick health check for the lab domain: DNS, time, replication, services, and shares.
.DESCRIPTION
    Read-only. Run on DC01 or ADMIN01 (with RSAT). Prints PASS or FAIL per check.
.EXAMPLE
    .\22-Test-LabHealth.ps1
#>
#Requires -Version 5.1
[CmdletBinding()]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1')
)

$cfg = Import-PowerShellDataFile -Path $ConfigPath
$dc  = $cfg.Machines | Where-Object { $_.Role -eq 'DC' } | Select-Object -First 1
$fs  = $cfg.Machines | Where-Object { $_.Role -eq 'FileServer' } | Select-Object -First 1
$out = New-Object System.Collections.Generic.List[object]

function Test-Item {
    param([string]$Name, [scriptblock]$Test)
    try {
        $ok = [bool](& $Test)
        $out.Add([pscustomobject]@{ Check = $Name; Result = $(if ($ok) { 'PASS' } else { 'FAIL' }) })
    }
    catch {
        $out.Add([pscustomobject]@{ Check = "$Name ($($_.Exception.Message))"; Result = 'FAIL' })
    }
}

Test-Item "DNS resolves $($dc.Name).$($cfg.DomainName)" { Resolve-DnsName "$($dc.Name).$($cfg.DomainName)" -ErrorAction Stop }
Test-Item "$($dc.Name) reachable"                        { Test-Connection -ComputerName $dc.Name -Count 1 -Quiet }
Test-Item "$($fs.Name) reachable"                        { Test-Connection -ComputerName $fs.Name -Count 1 -Quiet }
Test-Item 'Domain controller found'                      { Get-ADDomainController -Discover -ErrorAction Stop }
Test-Item 'SYSVOL and NETLOGON shares on DC'             { (Get-SmbShare -CimSession $dc.Name -ErrorAction Stop | Where-Object Name -in 'SYSVOL', 'NETLOGON').Count -eq 2 }
Test-Item 'AD services running on DC'                    { (Get-Service -ComputerName $dc.Name -Name NTDS, DNS, Netlogon, KDC | Where-Object Status -ne 'Running').Count -eq 0 }
Test-Item 'No AD replication failures'                  { @(Get-ADReplicationFailure -Target $dc.Name -ErrorAction Stop).Count -eq 0 }
Test-Item 'Time source configured'                       { (w32tm /query /status 2>&1 | Out-String) -match 'Source' }

$out | Format-Table -AutoSize
if ($out.Result -contains 'FAIL') { Write-Warning 'One or more checks failed.' }
else { Write-Host 'All checks passed.' -ForegroundColor Green }
