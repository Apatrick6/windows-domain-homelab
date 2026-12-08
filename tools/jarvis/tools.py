"""
Jarvis lab tools.

Each tool is a small PowerShell snippet that Jarvis can ask to run.
- Read-only tools run straight away.
- Tools that CHANGE something (start/stop a VM, take a checkpoint) ask you
  to type "yes" in the terminal first.

Security notes (worth mentioning in interviews):
- The AI never writes PowerShell. It can only pick a tool from this list and
  fill in its parameters.
- Every parameter is checked against an allow-list or a strict pattern before
  it gets anywhere near PowerShell, so a prompt like
  "user = x; Remove-ADUser ..." is rejected (no command injection).
- Lab credentials are stored with Export-Clixml, which Windows encrypts so
  only your user account on this PC can read them.
"""

import base64
import json
import re
import subprocess

# ---------------------------------------------------------------------------
# Settings: change these to match your lab
# ---------------------------------------------------------------------------
LAB_VMS = ["DC01", "FS01", "ADMIN01", "CL01"]   # VMs Jarvis may touch
DC_VM = "DC01"                                   # runs the AD commands
FILE_VM = "FS01"                                 # runs the share commands
CRED_FILE = r"$env:USERPROFILE\.jarvis\labcred.xml"  # made by setup.ps1
MAX_OUTPUT_CHARS = 8000                          # keep answers small for the AI

SAFE_NAME = re.compile(r"^[A-Za-z0-9._-]{1,64}$")  # usernames, group names


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------
class ToolError(Exception):
    pass


def check_vm(name: str) -> str:
    for vm in LAB_VMS:
        if vm.lower() == str(name).lower():
            return vm
    raise ToolError(f"Unknown VM '{name}'. Allowed: {', '.join(LAB_VMS)}")


def check_name(value: str, what: str) -> str:
    if not SAFE_NAME.match(str(value)):
        raise ToolError(f"Invalid {what} '{value}': letters, digits, . _ - only")
    return str(value)


def run_ps(script: str) -> str:
    """Run a PowerShell script on THIS computer (the Hyper-V host) and return
    its output as text. Results are converted to JSON inside PowerShell so the
    AI gets clean data."""
    wrapped = (
        "$ErrorActionPreference = 'Stop'\n"
        "try {\n"
        f"{script}\n"
        "} catch { Write-Output (\"ERROR: \" + $_.Exception.Message) }"
    )
    # -EncodedCommand (base64 UTF-16) avoids every quoting problem between
    # Python, the Windows command line and PowerShell.
    encoded = base64.b64encode(wrapped.encode("utf-16-le")).decode("ascii")
    result = subprocess.run(
        ["powershell.exe", "-NoProfile", "-NonInteractive",
         "-ExecutionPolicy", "Bypass", "-EncodedCommand", encoded],
        capture_output=True, text=True, timeout=120,
    )
    out = (result.stdout or "") + (result.stderr or "")
    out = out.strip() or "(no output)"
    if len(out) > MAX_OUTPUT_CHARS:
        out = out[:MAX_OUTPUT_CHARS] + "\n...(output cut short)"
    return out


def in_vm(vm: str, inner: str) -> str:
    """Build a script that runs `inner` inside a VM with PowerShell Direct
    (works over Hyper-V itself, no network needed)."""
    return (
        f"$cred = Import-Clixml \"{CRED_FILE}\"\n"
        f"Invoke-Command -VMName '{vm}' -Credential $cred -ScriptBlock {{\n"
        f"{inner}\n"
        "}"
    )


def confirm(action: str) -> bool:
    answer = input(f"\n[Jarvis wants to: {action}]  Type 'yes' to allow: ")
    return answer.strip().lower() == "yes"


TO_JSON = " | ConvertTo-Json -Depth 3 -Compress"


# ---------------------------------------------------------------------------
# Tool functions
# ---------------------------------------------------------------------------
def get_vm_status(_args):
    return run_ps(
        "Get-VM | Select-Object Name, State, CPUUsage, "
        "@{n='MemoryMB';e={[int]($_.MemoryAssigned/1MB)}}, "
        "@{n='Uptime';e={$_.Uptime.ToString()}}" + TO_JSON
    )


def get_host_resources(_args):
    return run_ps(
        "$os = Get-CimInstance Win32_OperatingSystem\n"
        "$cpu = (Get-CimInstance Win32_Processor | Measure-Object LoadPercentage -Average).Average\n"
        "$disk = Get-PSDrive C\n"
        "[pscustomobject]@{\n"
        "  CpuPercent = $cpu\n"
        "  RamTotalGB = [math]::Round($os.TotalVisibleMemorySize/1MB,1)\n"
        "  RamFreeGB  = [math]::Round($os.FreePhysicalMemory/1MB,1)\n"
        "  DiskFreeGB = [math]::Round($disk.Free/1GB,1)\n"
        "  DiskUsedGB = [math]::Round($disk.Used/1GB,1)\n"
        "}" + TO_JSON
    )


def get_checkpoints(args):
    vm = check_vm(args["vm"])
    return run_ps(
        f"Get-VMSnapshot -VMName '{vm}' | Select-Object Name, "
        "@{n='Created';e={$_.CreationTime.ToString('yyyy-MM-dd HH:mm')}}" + TO_JSON
    )


def get_locked_out_users(_args):
    return run_ps(in_vm(DC_VM,
        "Search-ADAccount -LockedOut | Select-Object Name, SamAccountName, "
        "@{n='LastLogon';e={$_.LastLogonDate}}" + TO_JSON))


def get_ad_user(args):
    user = check_name(args["username"], "username")
    return run_ps(in_vm(DC_VM,
        f"Get-ADUser -Identity '{user}' -Properties Enabled, LockedOut, "
        "LastLogonDate, PasswordLastSet, MemberOf, Department | Select-Object "
        "Name, SamAccountName, Enabled, LockedOut, Department, "
        "@{n='LastLogon';e={$_.LastLogonDate}}, "
        "@{n='PasswordLastSet';e={$_.PasswordLastSet}}, "
        "@{n='Groups';e={($_.MemberOf | ForEach-Object { ($_ -split ',')[0] -replace '^CN=' }) -join ', '}}"
        + TO_JSON))


def get_group_members(args):
    group = check_name(args["group"], "group")
    return run_ps(in_vm(DC_VM,
        f"Get-ADGroupMember -Identity '{group}' | Select-Object Name, objectClass" + TO_JSON))


def get_stale_users(args):
    days = int(args.get("days", 90))
    if not 1 <= days <= 3650:
        raise ToolError("days must be between 1 and 3650")
    return run_ps(in_vm(DC_VM,
        f"Search-ADAccount -AccountInactive -TimeSpan {days}.00:00:00 -UsersOnly | "
        "Select-Object Name, SamAccountName, Enabled, LastLogonDate" + TO_JSON))


def get_shares(_args):
    return run_ps(in_vm(FILE_VM,
        "Get-SmbShare | Where-Object { -not $_.Special } | ForEach-Object {\n"
        "  $s = $_\n"
        "  [pscustomobject]@{\n"
        "    Share = $s.Name; Path = $s.Path\n"
        "    NtfsGroups = ((Get-Acl $s.Path).Access | Where-Object { $_.IdentityReference -like 'LAB\\*' } | "
        "ForEach-Object { \"$($_.IdentityReference): $($_.FileSystemRights)\" }) -join '; '\n"
        "  }\n"
        "}" + TO_JSON))


def get_recent_errors(args):
    vm = check_vm(args["vm"])
    count = int(args.get("count", 10))
    if not 1 <= count <= 50:
        raise ToolError("count must be between 1 and 50")
    return run_ps(in_vm(vm,
        f"Get-WinEvent -FilterHashtable @{{LogName='System'; Level=2}} -MaxEvents {count} "
        "-ErrorAction SilentlyContinue | Select-Object "
        "@{n='Time';e={$_.TimeCreated.ToString('yyyy-MM-dd HH:mm')}}, ProviderName, Id, "
        "@{n='Message';e={($_.Message -split \"`n\")[0]}}" + TO_JSON))


def start_vm(args):
    vm = check_vm(args["vm"])
    if not confirm(f"START {vm}"):
        return "Cancelled by user."
    return run_ps(f"Start-VM -Name '{vm}'; Get-VM '{vm}' | Select-Object Name, State" + TO_JSON)


def stop_vm(args):
    vm = check_vm(args["vm"])
    if not confirm(f"SHUT DOWN {vm}"):
        return "Cancelled by user."
    return run_ps(f"Stop-VM -Name '{vm}'; Get-VM '{vm}' | Select-Object Name, State" + TO_JSON)


def checkpoint_vm(args):
    vm = check_vm(args["vm"])
    note = check_name(args.get("note", "jarvis"), "note")
    if not confirm(f"take a CHECKPOINT of {vm}"):
        return "Cancelled by user."
    return run_ps(
        f"$n = (Get-Date -Format 'yyyy-MM-dd HHmm') + ' {note}'\n"
        f"Checkpoint-VM -Name '{vm}' -SnapshotName $n\n"
        "Write-Output \"Checkpoint created: $n\""
    )


# ---------------------------------------------------------------------------
# Tool list sent to the AI (name, what it does, parameters)
# ---------------------------------------------------------------------------
VM_PARAM = {"type": "string", "enum": LAB_VMS, "description": "Lab VM name"}

TOOLS = [
    {"name": "get_vm_status",
     "description": "List every Hyper-V VM on the host with state, CPU %, memory (MB) and uptime.",
     "input_schema": {"type": "object", "properties": {}},
     "fn": get_vm_status},
    {"name": "get_host_resources",
     "description": "Host PC CPU %, RAM total/free (GB) and C: drive free/used (GB).",
     "input_schema": {"type": "object", "properties": {}},
     "fn": get_host_resources},
    {"name": "get_checkpoints",
     "description": "List the checkpoints (snapshots) of one VM.",
     "input_schema": {"type": "object", "properties": {"vm": VM_PARAM}, "required": ["vm"]},
     "fn": get_checkpoints},
    {"name": "get_locked_out_users",
     "description": "List Active Directory users who are currently locked out.",
     "input_schema": {"type": "object", "properties": {}},
     "fn": get_locked_out_users},
    {"name": "get_ad_user",
     "description": "Details of one AD user: enabled, locked out, last logon, password last set, groups.",
     "input_schema": {"type": "object",
                      "properties": {"username": {"type": "string", "description": "SamAccountName, e.g. jsmith"}},
                      "required": ["username"]},
     "fn": get_ad_user},
    {"name": "get_group_members",
     "description": "Members of an AD group, e.g. GG-HR or DL-Share-HR-RW.",
     "input_schema": {"type": "object",
                      "properties": {"group": {"type": "string"}},
                      "required": ["group"]},
     "fn": get_group_members},
    {"name": "get_stale_users",
     "description": "AD users who have not logged on in the given number of days.",
     "input_schema": {"type": "object",
                      "properties": {"days": {"type": "integer", "default": 90}}},
     "fn": get_stale_users},
    {"name": "get_shares",
     "description": "File shares on FS01 with their paths and which LAB groups have NTFS rights.",
     "input_schema": {"type": "object", "properties": {}},
     "fn": get_shares},
    {"name": "get_recent_errors",
     "description": "Most recent errors from a VM's System event log.",
     "input_schema": {"type": "object",
                      "properties": {"vm": VM_PARAM, "count": {"type": "integer", "default": 10}},
                      "required": ["vm"]},
     "fn": get_recent_errors},
    {"name": "start_vm",
     "description": "Start a VM. The user must confirm in the terminal.",
     "input_schema": {"type": "object", "properties": {"vm": VM_PARAM}, "required": ["vm"]},
     "fn": start_vm},
    {"name": "stop_vm",
     "description": "Shut down a VM. The user must confirm in the terminal.",
     "input_schema": {"type": "object", "properties": {"vm": VM_PARAM}, "required": ["vm"]},
     "fn": stop_vm},
    {"name": "checkpoint_vm",
     "description": "Take a dated checkpoint of a VM. The user must confirm in the terminal.",
     "input_schema": {"type": "object",
                      "properties": {"vm": VM_PARAM,
                                     "note": {"type": "string", "description": "short label, letters/digits/-/_ only"}},
                      "required": ["vm"]},
     "fn": checkpoint_vm},
]

TOOL_FUNCS = {t["name"]: t["fn"] for t in TOOLS}
TOOL_SPECS = [{k: v for k, v in t.items() if k != "fn"} for t in TOOLS]


def run_tool(name: str, args: dict) -> str:
    fn = TOOL_FUNCS.get(name)
    if fn is None:
        return f"ERROR: unknown tool {name}"
    try:
        return fn(args or {})
    except ToolError as e:
        return f"ERROR: {e}"
    except subprocess.TimeoutExpired:
        return "ERROR: PowerShell took longer than 120 seconds"
    except Exception as e:  # keep Jarvis alive no matter what
        return f"ERROR: {type(e).__name__}: {e}"


if __name__ == "__main__":
    # Quick test without the AI:  python tools.py get_vm_status
    import sys
    name = sys.argv[1] if len(sys.argv) > 1 else "get_vm_status"
    params = json.loads(sys.argv[2]) if len(sys.argv) > 2 else {}
    print(run_tool(name, params))
