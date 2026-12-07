# Host setup (clean machine)

Target: AMD Ryzen 5 4600G, 32 GB RAM, MSI B550M PRO-VDH WiFi, 500 GB SSD. Adjust for your hardware.

## 1. BIOS

1. Update the BIOS from MSI's support page (USB stick method).
2. Enable **SVM Mode** (AMD virtualization). Usually under Overclocking, then CPU Features. Menus differ by version.
3. Enable **fTPM** (AMD CPU fTPM). Windows 11 VMs need a virtual TPM, and the host needs TPM 2.0 for Windows 11 itself.
4. Enable **XMP/DOCP** so the RAM runs at its rated speed.
5. Leave Secure Boot on.

## 2. Install Windows 11 Pro

1. Create install media with Microsoft's Media Creation Tool.
2. Install **Windows 11 Pro**. Home does not include Hyper-V.
3. Run Windows Update until nothing is pending.
4. Install the AMD chipset and graphics drivers from amd.com.

## 3. Enable Hyper-V

In an elevated PowerShell:

```powershell
Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V-All -All
Restart-Computer
```

## 4. Folders and tools

```powershell
New-Item -ItemType Directory -Path D:\Lab\ISOs, D:\Lab\VMs, D:\Lab\Backups -Force
```

Use `C:` instead of `D:` if you have one drive, and change `Paths` in `config\lab.psd1`.

Install: PowerShell 7, Git, and VS Code with the PowerShell extension (via winget or their websites).

## 5. ISOs

Download from the Microsoft Evaluation Center and save into `D:\Lab\ISOs` using the names in `config\lab.psd1`:

- Windows Server 2022 (ISO) as `WindowsServer2022.iso`
- Windows 11 Enterprise (ISO) as `Windows11.iso`

## 6. Disk budget (500 GB)

| Item | Approx. |
|---|---|
| Host OS and tools | 80 GB |
| 4 tier-1 VMs (dynamic disks) | 100 to 150 GB at full use |
| ISOs | 15 GB |
| Free space to keep | 100 GB or more |

Keep ISOs and backups on an external drive when you can. Take checkpoints before risky changes, and delete old ones, because they consume disk.

## 7. Run the readiness check

```powershell
cd D:\Lab\Scripts\windows-domain-homelab   # or wherever you cloned the repo
.\scripts\00-Test-HostReadiness.ps1
```

Fix every FAIL before continuing.

## Windows 11 Home fallback

If you cannot get Pro, use VirtualBox or VMware Workstation instead. The AD and guest scripts (`10` through `22`) still work inside the VMs, but `01` through `04` are Hyper-V specific and you would create the network and VMs through that product's tools.
