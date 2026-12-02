"""Authorize and dispatch one local Hyper-V feature enablement through Windows UAC."""
from __future__ import annotations

import base64
import csv
import json
import subprocess
import sys
from datetime import datetime, timedelta, timezone
from pathlib import Path

INFRA = Path(__file__).resolve().parents[2]
GOV = INFRA / "governance"
OUT = GOV / "inbox/20261112/rp02-v2-hyperv-enablement-v1"
PS = Path(r"C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe")
ACCEPTANCE = "sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7"
PARENT = "sha256:a98212f4eb319d7810e8fb4b5eadbb72680404d4515d75dad6cb07d069f08ca1"
PREFIX = "chief-rp02-v2-20261112-hyperv-enable-v1"
SCOPE = {
    "actor_id": "chief-rp02-engineering-v1",
    "run_id": "chief.rp02.v2.hyperv-enablement.v1",
    "stage_id": "RP02_V2_HYPERV_FEATURE_ENABLEMENT_V1",
}

sys.path.insert(0, str(INFRA / "kammi-ledger"))
from ledgerd.client import KammiClient
from ledgerd.identity import canonical, raw_id


def write_record(name, value):
    path = OUT / name
    with path.open("xb") as stream:
        stream.write(canonical(value))
    return path


def register(client, path):
    reply = client.register_file(path, "rp02-hyperv-enablement", "chief-kammi",
                                 f"{PREFIX}:artifact:{path.name}")
    if reply["artifact_id"] != raw_id(path.read_bytes()):
        raise RuntimeError(f"Registered identity differs for {path.name}")
    return reply["artifact_id"]


def stage_call(client, route, suffix, **fields):
    return client.call("POST", route, {**SCOPE, **fields, "request_id": f"{PREFIX}:{suffix}"})


def ps_literal(value):
    return "'" + str(value).replace("'", "''") + "'"


def elevated_payload(sid, expires):
    return (
        "$ErrorActionPreference = 'Stop'\n"
        f"$expectedSid = {ps_literal(sid)}\n"
        f"$expires = [DateTimeOffset]::Parse({ps_literal(expires)})\n"
        f"$receiptRoot = {ps_literal(OUT)}\n"
        + r"""
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
if ($identity.User.Value -ne $expectedSid -or
    -not $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator)) { exit 4 }
if ([DateTimeOffset]::UtcNow -ge $expires) { exit 5 }
if (-not (Get-CimInstance Win32_Processor | Where-Object VirtualizationFirmwareEnabled)) { exit 6 }
Import-Module "$env:SystemRoot\System32\WindowsPowerShell\v1.0\Modules\Dism\Dism.psd1"
$before = Dism\Get-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V
if ([string]$before.State -ne 'Disabled') { exit 7 }

function Write-Receipt($name, $record) {
    $path = Join-Path $receiptRoot $name
    $stream = [IO.File]::Open($path, [IO.FileMode]::CreateNew, [IO.FileAccess]::Write)
    try {
        $bytes = [Text.Encoding]::UTF8.GetBytes(($record | ConvertTo-Json -Depth 5 -Compress))
        $stream.Write($bytes, 0, $bytes.Length)
        $stream.Flush($true)
    } finally {
        $stream.Dispose()
    }
}

Write-Receipt 'INSTALL-STARTED.json' @{
    utc = [DateTimeOffset]::UtcNow.ToString('o')
    sid = $identity.User.Value
    feature_state = [string]$before.State
}
try {
    $installed = Dism\Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All -NoRestart
    $states = foreach ($name in 'Microsoft-Hyper-V','Microsoft-Hyper-V-Hypervisor','Microsoft-Hyper-V-Management-PowerShell') {
        $current = Dism\Get-WindowsOptionalFeature -Online -FeatureName $name
        @{name = $name; state = [string]$current.State}
    }
    Write-Receipt 'INSTALL-RESULT.json' @{
        status = 'INSTALL_RETURNED_SUCCESS'
        utc = [DateTimeOffset]::UtcNow.ToString('o')
        restart_needed = [bool]$installed.RestartNeeded
        features = @($states)
    }
    exit 0
} catch {
    Write-Receipt 'INSTALL-RESULT.json' @{
        status = 'INSTALL_OR_VERIFICATION_FAILED'
        utc = [DateTimeOffset]::UtcNow.ToString('o')
        error_id = $_.FullyQualifiedErrorId
        error = $_.Exception.Message
    }
    exit 8
}
"""
    )


def prepare(admin, actor):
    prior = GOV / "inbox/20261112/rp02-v2-firmware-recheck-v1/CUSTODY.json"
    if json.loads(prior.read_bytes())["seal"]["root"] != PARENT:
        raise RuntimeError("Unexpected firmware recheck seal")
    status = admin.status()
    if status["flight_gate"] != "OPEN" or status["acceptance_identity"] != ACCEPTANCE:
        raise RuntimeError("Current Library acceptance differs")
    host = subprocess.check_output([
        str(PS), "-NoProfile", "-NonInteractive", "-Command",
        "(Get-CimInstance Win32_OptionalFeature -Filter \"Name='Microsoft-Hyper-V'\").InstallState"
    ], timeout=20).strip()
    if host != b"2":
        raise RuntimeError("Hyper-V is not in the expected disabled state")
    whoami = subprocess.check_output([r"C:\Windows\System32\whoami.exe", "/user", "/fo", "csv", "/nh"],
                                     text=True, timeout=10)
    sid = next(csv.reader(whoami.strip().splitlines()))[1]
    expires = (datetime.now(timezone.utc) + timedelta(minutes=30)).isoformat()
    payload = elevated_payload(sid, expires).encode("utf-8")
    OUT.mkdir(parents=True, exist_ok=False)
    script = OUT / "ELEVATED-PAYLOAD.ps1"
    with script.open("xb") as stream:
        stream.write(payload)
    owner = write_record("SCOPE.json", {
        "schema": "RP02_HYPERV_ENABLEMENT_SCOPE_V1", **SCOPE,
        "authority": "Program owner approved build-only isolation provisioning and directed Chief to proceed with the administrator prompt",
        "firmware_recheck_seal": PARENT, "acceptance": ACCEPTANCE,
        "operation": "Enable Microsoft-Hyper-V and required Windows feature parents once",
        "automatic_restart": False, "vm_creation": False, "broker_provisioning": False,
        "dependency_staging": False, "compilation": False, "audit_execution": False,
    })
    spec = write_record("EXECUTION.json", {
        "schema": "RP02_WINDOWS_UAC_EXECUTION_V1", **SCOPE,
        "powershell": str(PS), "powershell_identity": raw_id(PS.read_bytes()),
        "payload_identity": raw_id(payload), "controller_identity": raw_id(Path(__file__).read_bytes()),
        "expected_windows_sid": sid, "launch": "Windows UAC via Start-Process -Verb RunAs",
        "feature_command": "Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Hyper-V -All -NoRestart",
        "expires_utc": expires, "create_only_receipt_root": str(OUT),
    })
    admin.create_run(SCOPE["run_id"], "program-infrastructure", "chief-kammi", f"{PREFIX}:run")
    policy = {
        "schema": "KAMMI_POLICY_V1", "stage_id": SCOPE["stage_id"], "version": "v1",
        "requires": {"scientific_spec": "SEALED", "execution_spec": "SEALED",
                     "predecessor_seal": "VERIFIED", "actor": "AUTHORIZED"},
        "forbids": {"truth_label_contact": True, "eval_panel_opened": True},
    }
    policy_hash = admin.call("POST", "/v1/policies", {
        "policy": policy, "request_id": f"{PREFIX}:policy",
    })["policy_hash"]
    members = [register(admin, path) for path in (owner, spec, script, Path(__file__))]
    seal = admin.create_seal(members, [PARENT], "chief-kammi", f"{PREFIX}:spec-seal")
    grants = {}
    for action in ("bind_spec", "authorize_stage"):
        grants[action] = admin.call("POST", "/v1/grants", {
            **SCOPE, "action": action, "grant_id": f"{PREFIX}-{action}",
            "policy_hash": policy_hash, "expires_utc": expires,
            "request_id": f"{PREFIX}:grant:{action}",
        })
    for kind, artifact in zip(("SCIENTIFIC", "EXECUTION"), members[:2], strict=True):
        stage_call(actor, "/v1/specs/bind", f"bind:{kind}", spec_kind=kind,
                   artifact_id=artifact, seal_root=seal["root"])
    stage_call(actor, f"/v1/seals/{seal['root']}/verify-for-run", "verify")
    auth = stage_call(actor, "/v1/authorize", "authorize", expires_utc=expires)
    write_record("AUTHORIZATION.json", {"grants": grants, "authorization": auth, "spec_seal": seal})
    if auth["receipt"]["decision"] != "AUTHORIZED" or auth["library_acceptance"] != ACCEPTANCE:
        raise RuntimeError("Hyper-V enablement authorization refused")
    return seal, auth, payload, expires


def launch(admin, actor, seal, auth, payload, expires):
    check = stage_call(actor, "/v1/policy/check", "prelaunch")
    write_record("POLICY-CHECK.json", check)
    status = admin.status()
    if (check["receipt"]["decision"] != "AUTHORIZED"
        or status["flight_gate"] != "OPEN" or status["acceptance_identity"] != ACCEPTANCE
        or datetime.now(timezone.utc) >= datetime.fromisoformat(expires)):
        raise RuntimeError("Live policy or acceptance refused launch")
    encoded = base64.b64encode(payload.decode("utf-8").encode("utf-16-le")).decode("ascii")
    launcher = (
        "$ErrorActionPreference = 'Stop'\n"
        f"$p = Start-Process -FilePath {ps_literal(PS)} -Verb RunAs -WindowStyle Hidden "
        f"-WorkingDirectory {ps_literal(PS.parents[2])} "
        f"-ArgumentList '-NoProfile -NonInteractive -EncodedCommand {encoded}' "
        "-Wait -PassThru\nexit $p.ExitCode"
    )
    print(f"Opening Windows administrator prompt. Authorization {auth['event_id']}", flush=True)
    with (OUT / "LAUNCHER-LOG.txt").open("xb") as log:
        finished = subprocess.run([str(PS), "-NoProfile", "-NonInteractive", "-Command", launcher],
                                  stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT)
    evidence = [OUT / name for name in (
        "AUTHORIZATION.json", "POLICY-CHECK.json", "LAUNCHER-LOG.txt",
        "INSTALL-STARTED.json", "INSTALL-RESULT.json",
    ) if (OUT / name).is_file()]
    result_path = OUT / "INSTALL-RESULT.json"
    install = json.loads(result_path.read_bytes()) if result_path.is_file() else None
    confirmed = finished.returncode == 0 and install and install["status"] == "INSTALL_RETURNED_SUCCESS"
    closeout = write_record("CLOSEOUT.json", {
        "status": "INSTALL_RETURNED_SUCCESS" if confirmed else "STOPPED",
        "launcher_exit_code": finished.returncode, "install_result": install,
        "authorization": auth["event_id"], "automatic_restart": False,
    })
    members = sorted({register(admin, path) for path in [*evidence, closeout]})
    custody = admin.create_seal(members, [seal["root"]], "chief-kammi", f"{PREFIX}:closeout-seal")
    write_record("CUSTODY.json", {"seal": custody, "closeout": raw_id(closeout.read_bytes())})
    print(json.dumps({"closeout": str(closeout), "seal": custody["root"], "install_result": install,
                      "launcher_exit_code": finished.returncode}))
    return 0 if confirmed else 1


if __name__ == "__main__":
    base = "http://127.0.0.1:8765"
    token_file = INFRA / "kammi-ledger/.kammi-dev/operational/admin.secret"
    actor_file = Path.home() / ".codex/rp02-chief-control-20261020-v1/engineering.actor.secret"
    admin = KammiClient(base, token_file.read_text().strip())
    actor = KammiClient(base, actor_file.read_text().strip())
    raise SystemExit(launch(admin, actor, *prepare(admin, actor)))
