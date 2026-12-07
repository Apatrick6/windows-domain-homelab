# Windows Domain Homelab

A scripted, rebuildable Windows Server / Active Directory lab on Hyper-V, built to practice and show systems administration and security-compliance skills. Everything in it is fictional ("LabCorp"). No real organization, system, or classified data is used or referenced.

## What it builds

```
                  Host: Windows 11 Pro + Hyper-V (NAT to the internet)
                                   |
                       LabNet 192.168.50.0/24 (internal)
        +-------------+------------+-------------+-------------+
        |             |                          |             |
     DC01           FS01                      ADMIN01         CL01
 192.168.50.10  192.168.50.20                  (DHCP)         (DHCP)
 AD DS, DNS,    File server:                 Windows 11     Windows 11
 DHCP           dept shares, NTFS            RSAT, admin    client for
                                             workstation    GPO tests
```

| Layer | What you get |
|---|---|
| Identity | `lab.local` forest, OU tree, 15 users from CSV, department groups (global and domain local), AD Recycle Bin |
| Policy | Domain password and lockout policy, workstation and server baseline GPOs |
| Services | DHCP, DNS with forwarder, department file shares with access-based enumeration |
| Operations | Checkpoints, health check, offboarding script, AD account audit report |

## Requirements

- Windows 11 Pro (or Enterprise) with Hyper-V, 32 GB RAM recommended (16 GB is tight), 200 GB or more free on the VM drive
- BIOS: SVM Mode (AMD) or VT-x (Intel) enabled, plus fTPM or TPM for Windows 11 VMs
- ISOs from the Microsoft Evaluation Center: Windows Server 2022 and Windows 11 Enterprise
- PowerShell 5.1 or 7 (the Hyper-V module runs in Windows PowerShell 5.1; use `powershell.exe` on the host if PowerShell 7 cannot load it)

## Quick start

1. Read `docs/host-setup.md` and prepare the host.
2. Edit `config/lab.psd1` (drive paths, ISO names, IP plan).
3. On the host, in an elevated PowerShell:

```powershell
.\scripts\00-Test-HostReadiness.ps1
.\scripts\01-New-LabNetwork.ps1
.\scripts\02-New-LabVM.ps1 -Name DC01
```

4. Follow `docs/build-guide.md` step by step. Each script supports `-WhatIf`, so preview first.

## Scripts

| Script | Runs on | Purpose |
|---|---|---|
| `00-Test-HostReadiness.ps1` | Host | Checks edition, virtualization, RAM, disk, Hyper-V, ISOs |
| `01-New-LabNetwork.ps1` | Host | Internal switch and NAT |
| `02-New-LabVM.ps1` | Host | Creates VMs from the config |
| `03-Invoke-LabCheckpoint.ps1` | Host | Create, list, restore checkpoints |
| `04-Copy-LabFiles.ps1` | Host | Copies scripts into a VM (PowerShell Direct) |
| `10-Initialize-Server.ps1` | VM | Name, IP, DNS, time zone |
| `11-Install-DomainController.ps1` | DC01 | AD DS and DNS, new forest |
| `12-Configure-DhcpDns.ps1` | DC01 | DHCP scope and DNS forwarder |
| `13-Initialize-ADStructure.ps1` | DC01 | OUs, groups, users, Recycle Bin |
| `14-New-BaselineGPOs.ps1` | DC01 | Password policy and baseline GPOs |
| `15-Join-Domain.ps1` | FS01, ADMIN01, CL01 | Domain join into the right OU |
| `16-Configure-FileServer.ps1` | FS01 | Department shares and permissions |
| `20-New-LabAuditReport.ps1` | DC01 or ADMIN01 | Account audit (CSV and HTML) |
| `21-Invoke-UserOffboarding.ps1` | DC01 or ADMIN01 | Safe offboarding with `-WhatIf` |
| `22-Test-LabHealth.ps1` | DC01 or ADMIN01 | DNS, replication, services, time |

## Safety and scope

- **No secrets in the repo.** Passwords are typed at a prompt and never saved. `.gitignore` blocks disks, ISOs, keys, and generated reports.
- **Isolated lab.** The network is internal with NAT outbound only. Do not bridge it to your home network when running attack tools.
- **Evaluation licenses** last 180 days. Rebuild from this repo when they expire.
- **Not production code.** These scripts build a lab. Review them before using any idea at work, and never copy configurations, names, or addresses from a real environment into this repo.

## Status

The scripts were written without a Windows test machine and have not been run end to end yet. Run each with `-WhatIf` first, fix anything that fails in your environment, and record the fix in `docs/changelog.md`. That record is part of the portfolio.

## Next phases

1. Microsoft Entra Connect or Cloud Sync to a Microsoft 365 developer tenant, with MFA and Conditional Access
2. DISA STIG GPO import and measured before and after results, plus a Nessus Essentials scan
3. Wazuh or Splunk Free for central logging
4. Backups and a tested restore, then the break/fix scenarios in `docs/breakfix-scenarios.md`
5. Intune enrollment, Linux and Ansible, and AD Certificate Services

## License

MIT. See `LICENSE`.
