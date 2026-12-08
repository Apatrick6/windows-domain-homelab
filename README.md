# Windows Domain Homelab

![PowerShell](https://img.shields.io/badge/PowerShell-5.1%20%7C%207-5391FE?logo=powershell&logoColor=white)
![Windows Server 2022](https://img.shields.io/badge/Windows%20Server-2022-0078D4?logo=windows&logoColor=white)
![Hyper-V](https://img.shields.io/badge/Hyper--V-lab-0078D4)
![Lint](https://github.com/Apatrick6/windows-domain-homelab/actions/workflows/lint.yml/badge.svg)
![License: MIT](https://img.shields.io/badge/License-MIT-green)

A scripted, rebuildable Active Directory environment on Hyper-V, built to practice and demonstrate day-to-day systems administration and security compliance. A small fictional company ("LabCorp") with a domain controller, a file server and Windows 11 workstations, all built from PowerShell, verified with evidence and stress-tested with break/fix drills.

No real organization, system or classified data is used or referenced.

## Skills demonstrated

| Area | What's in this repo |
|---|---|
| **Active Directory** | Forest and domain build, OU design, 15 users from CSV, AGDLP group model, AD Recycle Bin, offboarding automation |
| **Group Policy** | STIG-style password and lockout policy, server and workstation baseline GPOs, verified with `gpresult` |
| **Core services** | DNS (forward and reverse zones, forwarder), DHCP scope and authorization, SMB file shares with access-based enumeration |
| **Least privilege** | Share access through AGDLP only (user → global group → domain local group → NTFS); tested with a real-user allow/deny check |
| **PowerShell automation** | 15 build and operations scripts driven by one config file; every script that makes changes supports `-WhatIf`; no stored secrets |
| **Remote administration** | RSAT on an admin workstation, PowerShell Remoting (WinRM) and PowerShell Direct |
| **Troubleshooting** | Documented break/fix incidents with root cause and prevention, plus an automated drill kit |
| **Security and compliance** | Account audit report (stale, privileged, never-expiring passwords), audit-friendly change log, secrets kept out of source control |

## Architecture

```mermaid
flowchart TB
    subgraph host["Hyper-V host · Windows 11 Pro"]
        nat["LabNAT<br/>outbound only"]
        sw["LabNet · 192.168.50.0/24"]
        nat --- sw
        sw --- dc["DC01 · 192.168.50.10<br/>Windows Server 2022<br/>AD DS · DNS · DHCP"]
        sw --- fs["FS01 · 192.168.50.20<br/>Windows Server 2022<br/>File server"]
        sw --- adm["ADMIN01 · DHCP<br/>Windows 11 Enterprise<br/>RSAT admin workstation"]
        sw -.- cl["CL01 · DHCP<br/>Windows 11 Enterprise<br/>Client (planned)"]
    end
```

**Share access model (AGDLP):**

```mermaid
flowchart LR
    u["HR users"] --> gg["GG-HR<br/>global group"] --> dl["DL-Share-HR-RW<br/>domain local group"] --> sh["\\FS01\HR<br/>NTFS Modify"]
```

The same pattern covers Finance, IT, Operations and Security. Access changes are group membership changes, never edits to folder permissions.

## Verified results

Every layer was tested after it was built. Full commands and output: [docs/verification.md](docs/verification.md).

| Check | Result |
|---|---|
| Lab health check (`22-Test-LabHealth.ps1`) | All checks pass |
| GPO links | Server baseline on Servers OU, workstation baseline on Workstations OU; all enabled, none enforced |
| GPOs applying (`gpresult`) | LAB-Server-Baseline on FS01, LAB-Workstation-Baseline on ADMIN01 |
| AGDLP nesting | Each `DL-Share-*-RW` group contains only its matching `GG-*` group |
| Real-user test | HR user can write to `\\FS01\HR` and is denied on `\\FS01\Finance` |
| Remote administration | AD, GPO, DNS and DHCP managed from ADMIN01 without signing in to DC01 |
| Reverse DNS | `192.168.50.10` resolves to DC01.lab.local |

## Incidents and troubleshooting

Real problems hit during the build and practice outages, each written up with diagnosis, root cause and prevention in [docs/changelog.md](docs/changelog.md).

| Date | Incident | Root cause |
|---|---|---|
| 2026-12-07 | HR department denied on its share | `GG-HR` removed from `DL-Share-HR-RW` (AGDLP chain broken) |
| 2026-12-07 | No reverse DNS lookups | Reverse zone for 192.168.50.0/24 never created |
| 2026-12-06 | Deleted AD user | Restored from AD Recycle Bin; deletion traced with event 4726 |
| 2026-12-05 | Windows installs crashing (MEMORY_MANAGEMENT) | Faulty RAM module, isolated by testing sticks one at a time |

## Repository layout

```
config/lab.psd1        Single source of truth: names, IPs, VM sizes, departments, password policy
data/users.csv         Fictional LabCorp users
scripts/               Numbered build and operations scripts (see scripts/README.md)
docs/                  Host setup, build guide, verification log, change log, break/fix scenarios
tools/breakfix/        Automated break/fix drills: 9 outages, ticket, fix check, timing, auto-undo
tools/jarvis/          AI chat assistant that runs allow-listed PowerShell tools against the lab
```

## Quick start

1. Prepare the host: [docs/host-setup.md](docs/host-setup.md) (BIOS, Hyper-V, ISOs).
2. Edit [config/lab.psd1](config/lab.psd1) for your paths and hardware.
3. Build in stages with [docs/build-guide.md](docs/build-guide.md), previewing each script with `-WhatIf` and checkpointing after each stage.
4. Prove it works with `22-Test-LabHealth.ps1` and the checks in [docs/verification.md](docs/verification.md).

**Requirements:** Windows 11 Pro or Enterprise with Hyper-V, 32 GB RAM recommended (16 GB works with reduced VM memory), 200 GB free disk, Windows Server 2022 and Windows 11 Enterprise evaluation ISOs, PowerShell 5.1 or 7.

## Security and scope

- **No secrets in the repo.** Passwords are prompted with `Read-Host -AsSecureString` or `Get-Credential` and never saved; `.gitignore` blocks credential and key files.
- **Isolated network.** LabNet is internal, with NAT for outbound updates only; nothing is exposed inbound.
- **Safe changes.** Every script that makes changes supports `-WhatIf`, and checkpoints are taken before each build stage.
- **Evaluation licenses** last 180 days; the lab is rebuilt from code when they expire.

## Roadmap

- [x] Domain, DNS, DHCP, OUs, users and groups
- [x] Baseline GPOs and STIG-style password policy
- [x] File server with AGDLP permissions
- [x] RSAT admin workstation and reverse DNS
- [ ] CL01 client (waiting on a RAM replacement)
- [ ] Linux server joined to the domain (realmd/SSSD), then Ansible
- [ ] Central logging: Sysmon, Windows Event Forwarding and Wazuh
- [ ] DISA STIG GPO import with measured before-and-after results
- [ ] Hybrid identity: Entra Connect to a Microsoft 365 developer tenant with MFA and Conditional Access
- [ ] Backups with a tested restore, Intune enrollment and AD Certificate Services

## About

Built by **Austen R. Patrick**: U.S. Navy Information Systems Technician (IT2) and Information System Security Officer, CompTIA Security+ CE, studying for Microsoft AZ-104.

## License

[MIT](LICENSE)
