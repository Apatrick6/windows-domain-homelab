# Build guide

Do the steps in order. Preview any script with -WhatIf first. Take a checkpoint after each numbered stage so you can roll back.

Host commands run in an elevated PowerShell on the host. VM commands run inside the VM as Administrator.

## Stage 1: Network and DC01

On the host:

```powershell
.\scripts\00-Test-HostReadiness.ps1
.\scripts\01-New-LabNetwork.ps1 -WhatIf
.\scripts\01-New-LabNetwork.ps1
.\scripts\02-New-LabVM.ps1 -Name DC01
Start-VM DC01
vmconnect.exe localhost DC01
```

Install Windows Server 2022 Standard (Desktop Experience) and set a local Administrator password. Record lab passwords only in a password manager, never in this repo.

Copy the scripts into the VM:

```powershell
.\scripts\04-Copy-LabFiles.ps1 -VMName DC01 -Credential (Get-Credential)
```

Inside DC01:

```powershell
cd C:\Lab\scripts
.\10-Initialize-Server.ps1 -ComputerName DC01
```

After the restart:

```powershell
.\11-Install-DomainController.ps1
```

Sign in as LAB\Administrator, then:

```powershell
.\12-Configure-DhcpDns.ps1
.\13-Initialize-ADStructure.ps1 -WhatIf
.\13-Initialize-ADStructure.ps1
.\14-New-BaselineGPOs.ps1
.\22-Test-LabHealth.ps1
```

Checkpoint: .\scripts\03-Invoke-LabCheckpoint.ps1 -Action Create -CheckpointName 'Stage1-DC01-done'

## Stage 2: FS01

On the host:

```powershell
.\scripts\02-New-LabVM.ps1 -Name FS01
Start-VM FS01; vmconnect.exe localhost FS01
```

Install Windows Server 2022, copy scripts with 04-Copy-LabFiles.ps1 -VMName FS01, then inside FS01:

```powershell
cd C:\Lab\scripts
.\10-Initialize-Server.ps1 -ComputerName FS01
.\15-Join-Domain.ps1
```

After the restart, sign in as a domain admin and run:

```powershell
.\16-Configure-FileServer.ps1
```

## Stage 3: ADMIN01 and CL01 (Windows 11)

On the host: .\scripts\02-New-LabVM.ps1 -Name ADMIN01, CL01. Install Windows 11 Enterprise. Windows 11 needs about 4 GB of startup memory during install; lower it afterward with Set-VMMemory.

Inside each client (DHCP from DC01 supplies the address and DNS):

```powershell
.\10-Initialize-Server.ps1 -ComputerName ADMIN01
.\15-Join-Domain.ps1
```

On ADMIN01, install the admin tools (RSAT) by exact capability name:

```powershell
Get-WindowsCapability -Online -Name 'Rsat.*' | Select-Object Name, State
Add-WindowsCapability -Online -Name Rsat.ActiveDirectory.DS-LDS.Tools~~~~0.0.1.0
Add-WindowsCapability -Online -Name Rsat.GroupPolicy.Management.Tools~~~~0.0.1.0
Add-WindowsCapability -Online -Name Rsat.Dns.Tools~~~~0.0.1.0
Add-WindowsCapability -Online -Name Rsat.DHCP.Tools~~~~0.0.1.0
```

These download from Windows Update, so ADMIN01 needs outbound internet (LabNat provides it). Confirm with `Get-ADUser -Filter * | Measure-Object` and `Get-GPO -All`.

Add a reverse lookup zone so IP addresses resolve to names:

```powershell
Add-DnsServerPrimaryZone -ComputerName DC01 -NetworkId "192.168.50.0/24" -ReplicationScope Domain
```

Then confirm a department share opens and the GPO applied (gpresult /r).

## Stage 4: Prove it works

- .\22-Test-LabHealth.ps1 shows all PASS.
- .\20-New-LabAuditReport.ps1 -Verbose produces the HTML report in reports\.
- A user in Finance can open \\FS01\Finance but not \\FS01\HR.
- .\21-Invoke-UserOffboarding.ps1 -SamAccountName <user> -WhatIf previews the change.

## Document as you go

For every stage add to docs/changelog.md: what you did, what broke, how you fixed it, and a screenshot. Then run the scenarios in docs/breakfix-scenarios.md.
