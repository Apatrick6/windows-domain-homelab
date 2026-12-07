<#
.SYNOPSIS
    Creates, lists, or restores checkpoints across all lab VMs.
.DESCRIPTION
    Take a checkpoint before every risky change or break/fix scenario, then
    restore it to return to a known-good state. Restore supports -WhatIf.
.EXAMPLE
    .\03-Invoke-LabCheckpoint.ps1 -Action Create -CheckpointName 'Before-GPO-changes'
.EXAMPLE
    .\03-Invoke-LabCheckpoint.ps1 -Action List
.EXAMPLE
    .\03-Invoke-LabCheckpoint.ps1 -Action Restore -CheckpointName 'Before-GPO-changes' -WhatIf
#>
#Requires -Version 5.1
#Requires -RunAsAdministrator
[CmdletBinding(SupportsShouldProcess, ConfirmImpact = 'High')]
param(
    [Parameter(Mandatory)]
    [ValidateSet('Create', 'List', 'Restore')]
    [string]$Action,

    [string]$CheckpointName,

    [string]$ConfigPath = (Join-Path $PSScriptRoot '..\config\lab.psd1')
)

$names = (Import-PowerShellDataFile -Path $ConfigPath).Machines.Name |
    Where-Object { Get-VM -Name $_ -ErrorAction SilentlyContinue }

switch ($Action) {
    'List' {
        $names | ForEach-Object { Get-VMSnapshot -VMName $_ -ErrorAction SilentlyContinue } |
            Select-Object VMName, Name, CreationTime | Sort-Object VMName, CreationTime | Format-Table -AutoSize
    }
    'Create' {
        if (-not $CheckpointName) { throw '-CheckpointName is required for Create.' }
        foreach ($n in $names) {
            if ($PSCmdlet.ShouldProcess($n, "Create checkpoint '$CheckpointName'")) {
                Checkpoint-VM -Name $n -SnapshotName $CheckpointName
            }
        }
    }
    'Restore' {
        if (-not $CheckpointName) { throw '-CheckpointName is required for Restore.' }
        foreach ($n in $names) {
            $snap = Get-VMSnapshot -VMName $n -Name $CheckpointName -ErrorAction SilentlyContinue
            if ($snap -and $PSCmdlet.ShouldProcess($n, "Restore checkpoint '$CheckpointName'")) {
                Restore-VMSnapshot -VMSnapshot $snap -Confirm:$false
            }
        }
    }
}
