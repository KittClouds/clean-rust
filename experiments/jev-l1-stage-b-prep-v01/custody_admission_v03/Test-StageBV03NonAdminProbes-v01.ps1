#Requires -Version 5.1
<#
.SYNOPSIS
    Non-elevated shuga negative probe suite for JEV-L1 Stage B v03 HKLM binding & custody ACLs.
#>
Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) {
    throw 'Run Test-StageBV03NonAdminProbes-v01.ps1 from a non-elevated shuga shell.'
}

$py = 'D:\kammi-stageb-runtime\Python313\python.exe'
$outReceipt = 'D:\kammi-preservation\jev-l1-stage-b-v03\shuga-negative-probe-v01.json'

$probeScript = @'
import ctypes, hashlib, json, winreg
from pathlib import Path

REG_KEY = r"SOFTWARE\Kammi\JEV-L1-StageB"
with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, REG_KEY, 0, winreg.KEY_READ | winreg.KEY_WOW64_64KEY) as ro:
    binding_raw = winreg.QueryValueEx(ro, "Binding")[0]
binding = json.loads(binding_raw)
policy_path = Path(binding["policy_path"])
policy_bytes = policy_path.read_bytes()
assert hashlib.sha256(policy_bytes).hexdigest() == binding["policy_sha256"], "policy hash drift"
policy = json.loads(policy_bytes)
root = Path(policy["flight_root"])

probes = {}
try:
    with winreg.OpenKey(winreg.HKEY_LOCAL_MACHINE, REG_KEY, 0, winreg.KEY_SET_VALUE | winreg.KEY_WOW64_64KEY) as rw:
        winreg.SetValueEx(rw, "Binding", 0, winreg.REG_SZ, "{}")
    raise RuntimeError("SECURITY_FAILURE: shuga modified HKLM Binding")
except PermissionError as exc:
    probes["hklm_modify_binding"] = f"ACCESS_DENIED (WinError {exc.winerror})"

try:
    with winreg.CreateKeyEx(winreg.HKEY_LOCAL_MACHINE, REG_KEY + r"\ShugaNegativeProbe", 0, winreg.KEY_WRITE | winreg.KEY_WOW64_64KEY):
        pass
    raise RuntimeError("SECURITY_FAILURE: shuga created HKLM subkey")
except PermissionError as exc:
    probes["hklm_create_subkey"] = f"ACCESS_DENIED (WinError {exc.winerror})"

for label, p, mode in (
    ("custody_dir_read", root / "custody", "rb"),
    ("custody_canary_read", root / "custody/compute-denial-canary.bin", "rb"),
    ("policy_file_write", policy_path, "ab"),
    ("blind_receipt_write", root / "inputs/blind-comparison-receipt-v01.json", "ab"),
):
    try:
        if p.is_dir() and mode == "rb":
            list(p.iterdir())
        else:
            with p.open(mode):
                pass
        raise RuntimeError(f"SECURITY_FAILURE: shuga unexpectedly accessed {p} ({mode})")
    except PermissionError as exc:
        probes[label] = f"ACCESS_DENIED (WinError {exc.winerror})"

result = {
    "schema": "jev-l1-stage-b-shuga-negative-probe-v01",
    "status": "SHUGA_NEGATIVE_PROBES_PASS",
    "is_admin": bool(ctypes.windll.shell32.IsUserAnAdmin()),
    "hklm_binding": binding,
    "probes": probes,
}
print(json.dumps(result, indent=2))
'@

$jsonOut = $probeScript | & $py -I -B -
if ($LASTEXITCODE -ne 0) {
    throw "Non-admin negative probe failed with exit $LASTEXITCODE"
}
$parsed = $jsonOut | ConvertFrom-Json
$parsed | Add-Member -NotePropertyName 'whoami' -NotePropertyValue $identity.Name -Force
$parsed | Add-Member -NotePropertyName 'observed_utc' -NotePropertyValue ([DateTime]::UtcNow.ToString('o')) -Force
[IO.File]::WriteAllText($outReceipt, ($parsed | ConvertTo-Json -Depth 8), [Text.UTF8Encoding]::new($false))
Write-Output "SHUGA_PROBES_PASS receipt=$outReceipt"
Get-Content -Raw -LiteralPath $outReceipt
