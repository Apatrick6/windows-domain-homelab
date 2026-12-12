@{
    # ---- Lab identity (fictional organization; no real data belongs here) ----
    OrgName     = 'LabCorp'
    DomainName  = 'lab.local'
    NetbiosName = 'LAB'
    TimeZone    = 'Eastern Standard Time'

    # ---- Host paths (edit if your VM drive is not D:) ----
    Paths = @{
        Root = 'C:\Lab'
        VMs  = 'C:\Lab\VMs'
        ISOs = 'C:\Lab\ISOs'
    }

    # ---- ISO file names, placed in Paths.ISOs ----
    ISOs = @{
        Server = 'WindowsServer2022.iso'
        Client = 'Windows11.iso'
    }

    # ---- Internal lab network (NAT through the host for updates) ----
    Network = @{
        SwitchName   = 'LabNet'
        NatName      = 'LabNAT'
        Prefix       = '192.168.50.0'
        PrefixLength = 24
        HostGateway  = '192.168.50.1'
        DhcpStart    = '192.168.50.100'
        DhcpEnd      = '192.168.50.200'
        DnsForwarder = '1.1.1.1'
    }

    # ---- Tier 1 machines. IP = $null means the machine uses DHCP from DC01 ----
    # Role: DC, FileServer, Admin, Client. ISO: Server or Client. Tpm needed for Windows 11.
    Machines = @(
        @{ Name = 'DC01';    Role = 'DC';         IP = '192.168.50.10'; MemStartGB = 2; MemMaxGB = 4; CPU = 2; DiskGB = 60; ISO = 'Server'; Tpm = $false }
        @{ Name = 'FS01';    Role = 'FileServer'; IP = '192.168.50.20'; MemStartGB = 2; MemMaxGB = 4; CPU = 2; DiskGB = 80; ISO = 'Server'; Tpm = $false }
        @{ Name = 'ADMIN01'; Role = 'Admin';      IP = $null;           MemStartGB = 4; MemMaxGB = 4; CPU = 2; DiskGB = 60; ISO = 'Client'; Tpm = $true  }
        @{ Name = 'CL01';    Role = 'Client';     IP = $null;           MemStartGB = 3; MemMaxGB = 4; CPU = 2; DiskGB = 60; ISO = 'Client'; Tpm = $true  }
    )

    # ---- Directory design ----
    Departments = @('IT', 'HR', 'Finance', 'Operations', 'Security', 'Sales', 'Legal', 'Engineering', 'Marketing', 'Support')

    # ---- Domain password and lockout policy (modeled on common STIG-style values) ----
    PasswordPolicy = @{
        MinLength        = 14
        History          = 24
        MaxAgeDays       = 60
        LockoutThreshold = 3
        LockoutMinutes   = 15
    }
}
