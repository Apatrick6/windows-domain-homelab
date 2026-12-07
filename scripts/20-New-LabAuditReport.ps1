<#
.SYNOPSIS
    Produces an Active Directory account audit as CSV files and one HTML summary.
.DESCRIPTION
    Read-only. Reports:
      - Inactive enabled users (no logon within -InactiveDays)
      - Users who have never logged on
      - Enabled users whose password never expires
      - Disabled users still in groups
      - Members of privileged groups (Domain Admins, Enterprise Admins, Schema Admins, Administrators)
    This mirrors the account-review work done for access reviews and audit readiness.
.PARAMETER InactiveDays
    Days without logon before an account is flagged. Default 90.
.PARAMETER OutputPath
    Folder for the reports. Default: .\reports\<date>.
.EXAMPLE
    .\20-New-LabAuditReport.ps1 -InactiveDays 60 -Verbose
#>
#Requires -Version 5.1
#Requires -Modules ActiveDirectory
[CmdletBinding()]
param(
    [int]$InactiveDays = 90,
    [string]$OutputPath = (Join-Path (Get-Location) ("reports\" + (Get-Date -Format 'yyyyMMdd-HHmm')))
)

Import-Module ActiveDirectory
$null = New-Item -ItemType Directory -Path $OutputPath -Force
$cutoff = (Get-Date).AddDays(-$InactiveDays)

$props = 'LastLogonDate', 'PasswordNeverExpires', 'Enabled', 'Department', 'Title', 'MemberOf', 'whenCreated'
$users = Get-ADUser -Filter * -Properties $props

$inactive = $users | Where-Object { $_.Enabled -and $_.LastLogonDate -and $_.LastLogonDate -lt $cutoff } |
    Select-Object SamAccountName, Name, Department, LastLogonDate
$never = $users | Where-Object { $_.Enabled -and -not $_.LastLogonDate -and $_.whenCreated -lt $cutoff } |
    Select-Object SamAccountName, Name, Department, whenCreated
$pwdNever = $users | Where-Object { $_.Enabled -and $_.PasswordNeverExpires } |
    Select-Object SamAccountName, Name, Department
$disabledInGroups = $users | Where-Object { -not $_.Enabled -and $_.MemberOf.Count -gt 0 } |
    Select-Object SamAccountName, Name, @{ n = 'GroupCount'; e = { $_.MemberOf.Count } }

$privileged = foreach ($g in 'Domain Admins', 'Enterprise Admins', 'Schema Admins', 'Administrators') {
    $grp = Get-ADGroup -Filter "Name -eq '$g'" -ErrorAction SilentlyContinue
    if ($grp) {
        Get-ADGroupMember -Identity $grp -Recursive -ErrorAction SilentlyContinue |
            Select-Object @{ n = 'Group'; e = { $g } }, SamAccountName, Name, objectClass
    }
}

$sets = [ordered]@{
    'Inactive enabled users'        = $inactive
    'Never logged on'               = $never
    'Password never expires'        = $pwdNever
    'Disabled users still in groups' = $disabledInGroups
    'Privileged group members'      = $privileged
}

foreach ($key in $sets.Keys) {
    $file = Join-Path $OutputPath (($key -replace '\W+', '-') + '.csv')
    @($sets[$key]) | Export-Csv -Path $file -NoTypeInformation
    Write-Verbose ("{0}: {1} rows -> {2}" -f $key, @($sets[$key]).Count, $file)
}

$html = New-Object System.Text.StringBuilder
[void]$html.AppendLine('<html><head><meta charset="utf-8"><title>AD Account Audit</title>')
[void]$html.AppendLine('<style>body{font-family:Segoe UI,Arial;margin:2em}table{border-collapse:collapse;margin-bottom:2em}th,td{border:1px solid #bbb;padding:4px 8px}th{background:#eee}</style></head><body>')
[void]$html.AppendLine("<h1>AD Account Audit</h1><p>Domain: $((Get-ADDomain).DNSRoot) &middot; Generated: $(Get-Date) &middot; Inactive threshold: $InactiveDays days</p>")
foreach ($key in $sets.Keys) {
    $rows = @($sets[$key])
    [void]$html.AppendLine("<h2>$key ($($rows.Count))</h2>")
    if ($rows.Count) { [void]$html.AppendLine(($rows | ConvertTo-Html -Fragment | Out-String)) }
    else { [void]$html.AppendLine('<p>None found.</p>') }
}
[void]$html.AppendLine('</body></html>')
$htmlPath = Join-Path $OutputPath 'AD-Account-Audit.html'
$html.ToString() | Set-Content -Path $htmlPath -Encoding UTF8

Write-Host "Audit complete. Report: $htmlPath" -ForegroundColor Green
