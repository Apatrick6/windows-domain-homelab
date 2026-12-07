# Build guide

Do the steps in order. Preview any script with `-WhatIf` first. Take a checkpoint after each numbered stage so you can roll back.

Host commands run in an elevated PowerShell on the host. VM commands run inside the VM as Administrator.

## Stage 1: Network and DC01

**On the host**

```powershell
.\scripts\00-Test-HostReadiness.ps1
.\scripts\01-New-LabNetwork.ps1 -WhatIf
.\scripts\01-New-LabNetwork.ps1
.\scripts\02-New-LabVM.ps1 -Name DC01
Start-VM DC01
vmconnect.exe localhost DC01
```

In the console, press a key to boot from the ISO. Install **Windows Server 2022 Standard (Desktop Experience)** and set a local Administrator password. Use a lab password and record it only in a password manager, never in this repo.

Copy the scripts into the VM:

```powershell
.\scripts\04-Copy-LabFiles.ps1 -VMName DC01 -Credential (Get-Credential)   # use .\Administrator
```

**Inside DC01**

```powershell
cd C:\Lab\scripts
.\10-Initialize-Server.ps1 -ComputerName DC01       # sets the static IP, renames, restarts
```

After the restart:

```powershell
cd C:\Lab\scripts
.\11-Install-DomainController.ps1                   # prompts for a DSRM password; restarts
```

Sign in as `LAB\Administrator`, then:

```powershell
cd C:\Lab\scripts
.\12-Configure-DhcpDns.ps1
.\13-Initialize-ADStructure.ps1 -WhatIf
.\13-Initialize-ADStructure.ps1
.\14-New-BaselineGPOs.ps1
.\22-Test-LabHealth.ps1
```

**Checkpoint:** `.\scripts\03-Invoke-LabCheckpoint.ps1 -Action Create -CheckpointName 'Stage1-DC01-done'`

## Stage 2: FS01

Host:

```powershell
.\scripts\02-New-LabVM.ps1 -Name FS01
Start-VM FS01; vmconnect.exe localhost FS01
```

Install Windows Server 2022 as above, copy scripts with `04-Copy-LabFiles.ps1 -VMName FS01`, then inside FS01:

```powershell
cd C:\Lab\scripts
.\10-Initialize-Server.ps1 -ComputerName FS01       # sets the static IP, renames, restarts
.\15-Join-Domain.ps1                                # after the restart; use LAB\Administrator
```

After the restart, sign in as a domain admin:

```powershell
.\16-Configure-FileServer.ps1
```

## Stage 3: ADMIN01 and CL01 (Windows 11)

Host: `.\scripts\02-New-LabVM.ps1 -Name ADMIN01, CL01`, start each, and install Windows 11 Enterprise. During first-run setup, choose the offline or "domain join instead" path to avoid a Microsoft account. The exact steps vary by Windows 11 build.

Inside each client (DHCP from DC01 supplies the address and DNS):

```powershell
.\10-Initialize-Server.ps1 -ComputerName ADMIN01     # or CL01
.\15-Join-Domain.ps1
```

On ADMIN01 install the admin tools:

```powershell
Add-WindowsCapability -Online -Name 'Rsat.ServerManager.Tools~~~~0.0.1.0'
Get-WindowsCapability -Online -Name 'Rsat.*' | Where-Object State -ne Installed | Add-WindowsCapability -Online
```

Sign in as `LAB\amorgan` (the password from stage 1; you must change it at first logon) and confirm the department share opens and the GPO applied:

```powershell
gpresult /r
```

## Stage 4: Prove it works

- `.\22-Test-LabHealth.ps1` shows all PASS.
- `.\20-New-LabAuditReport.ps1 -Verbose` produces the HTML report in `reports\`.
- A user in Finance can open `\\FS01\Finance` but not `\\FS01\HR`.
- `.\21-Invoke-UserOffboarding.ps1 -SamAccountName jokafor -WhatIf` previews the change.

## Document as you go

For every stage add to `docs/changelog.md`: what you did, what broke, how you fixed it, and a screenshot. Then run the scenarios in `docs/breakfix-scenarios.md`.

## Known assumptions to verify

- The Hyper-V cmdlets expect Windows PowerShell 5.1 on some builds; if a command is not found in PowerShell 7, run it from `powershell.exe`.
- GPO registry values are standard policy keys, but confirm in `gpresult` or the Group Policy Management Console that each setting applied.
- Windows 11 first-run setup changes often; use whichever offline path your build offers.
