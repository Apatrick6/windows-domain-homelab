<#
.SYNOPSIS
    Builds department file shares on FS01 with group-based NTFS permissions.
.DESCRIPTION
    Run on FS01 after it has joined the domain and 13-Initialize-ADStructure.ps1 has run.
    For each department: creates C:\Shares\<Dept>, removes inherited permissions, grants
    SYSTEM and Administrators Full Control, grants the DL-Share-<Dept>-RW domain local group
    Modify, and publishes an SMB share with access-based enumeration so users only see
    folders they can open. Share permissions are open to Authenticated Users and NTFS
    permissions do the real restriction, a common practice. Supports -WhatIf.
.EXAMPLE
    .\16-Configure-FileServer.ps1 -WhatIf
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess)]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1'),
    [string]$ShareRoot  = 'C:\Shares'
)

$cfg = Import-PowerShellDataFile -Path $ConfigPath

if ($PSCmdlet.ShouldProcess($env:COMPUTERNAME, 'Install File Server role')) {
    Install-WindowsFeature -Name FS-FileServer | Out-Null
}

foreach ($dept in $cfg.Departments) {
    $path  = Join-Path $ShareRoot $dept
    $group = "$($cfg.NetbiosName)\DL-Share-$dept-RW"

    if ($PSCmdlet.ShouldProcess($path, 'Create folder and apply NTFS permissions')) {
        $null = New-Item -ItemType Directory -Path $path -Force

        $acl = Get-Acl -Path $path
        $acl.SetAccessRuleProtection($true, $false)   # block inheritance, drop inherited rules
        foreach ($id in 'NT AUTHORITY\SYSTEM', 'BUILTIN\Administrators') {
            $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule(
                $id, 'FullControl', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
        }
        $acl.AddAccessRule((New-Object System.Security.AccessControl.FileSystemAccessRule(
            $group, 'Modify', 'ContainerInherit,ObjectInherit', 'None', 'Allow')))
        Set-Acl -Path $path -AclObject $acl
    }

    if (-not (Get-SmbShare -Name $dept -ErrorAction SilentlyContinue)) {
        if ($PSCmdlet.ShouldProcess($dept, 'Create SMB share (access-based enumeration)')) {
            New-SmbShare -Name $dept -Path $path -FolderEnumerationMode AccessBased `
                -FullAccess 'NT AUTHORITY\Authenticated Users' | Out-Null
        }
    }
}

Write-Host 'File shares are in place.' -ForegroundColor Green
