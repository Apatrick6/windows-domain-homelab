# Host setup (clean machine)

Target: AMD Ryzen 5 4600G, MSI B550M PRO-VDH WiFi, 500 GB SSD. 32 GB RAM recommended; the lab runs on 16 GB with reduced VM memory. Adjust for your hardware.

## 1. BIOS

1. Update the BIOS from the motherboard vendor's support page.
2. Enable SVM Mode (AMD virtualization).
3. Enable fTPM (AMD CPU fTPM). Windows 11 VMs need a virtual TPM, and the host needs TPM 2.0 for Windows 11.
4. Enable XMP/DOCP so the RAM runs at its rated speed. If the system crashes, test RAM sticks one at a time.
5. Leave Secure Boot on.

## 2. Install Windows 11 Pro

1. Create install media with Microsoft's Media Creation Tool.
2. Install Windows 11 Pro. Home does not include Hyper-V.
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
New-Item -ItemType Directory -Path C:\Lab\ISOs, C:\Lab\VMs, C:\Lab\Backups -Force
```

Change Paths in config\lab.psd1 to match. Install PowerShell 7, Git, and VS Code with the PowerShell extension.

## 5. ISOs

Download from the Microsoft Evaluation Center and save into the ISOs folder using the names in config\lab.psd1:

- Windows Server 2022 (ISO) as WindowsServer2022.iso
- Windows 11 Enterprise (ISO) as Windows11.iso

Make sure Windows shows file extensions, or the files can end up named .iso.iso.

## 6. Disk budget (500 GB)

| Item | Approx. |
|---|---|
| Host OS and tools | 80 GB |
| 4 tier-1 VMs (dynamic disks) | 100 to 150 GB at full use |
| ISOs | 15 GB |
| Free space to keep | 100 GB or more |

## 7. Run the readiness check

```powershell
cd C:\Lab\Scripts\windows-domain-homelab
.\scripts\00-Test-HostReadiness.ps1
```

Fix every FAIL before continuing. The RAM check expects 24 GB or more, so it fails on a 16 GB host; that one is expected.
