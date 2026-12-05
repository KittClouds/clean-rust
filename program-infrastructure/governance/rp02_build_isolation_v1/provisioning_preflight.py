"""Chief's read-only host prerequisite check; performs no provisioning."""
from __future__ import annotations

import ctypes
import json
import subprocess
import sys
from datetime import datetime, timezone
from pathlib import Path

REPO = Path(r'C:\code land\clean-rust')
INFRA = REPO / 'program-infrastructure'
GOV = INFRA / 'governance'
OUT = GOV / 'inbox/20261104/rp02-v2-build-isolation-preflight-v1'
PREVIOUS = GOV / 'inbox/20261104/rp02-v2-source-preparation-v1'
ACCEPTANCE = 'sha256:e979e06d29b8d0412561fafea452c6349b046253152337b27e6a96f674c21fc7'
PREFIX = 'chief-rp02-v2-build-isolation-preflight-20261104-v1'
sys.path.insert(0, str(INFRA / 'kammi-ledger'))
from ledgerd.client import KammiClient
from ledgerd.identity import canonical, raw_id

QUERY = r'''
$ErrorActionPreference = 'Stop'
$identity = [Security.Principal.WindowsIdentity]::GetCurrent()
$principal = [Security.Principal.WindowsPrincipal]::new($identity)
$facts = [ordered]@{
  principal = @{ sid = $identity.User.Value; elevated_administrator = $principal.IsInRole([Security.Principal.WindowsBuiltInRole]::Administrator) }
  os = (Get-CimInstance Win32_OperatingSystem | Select-Object Caption,Version,BuildNumber)
  processors = @(Get-CimInstance Win32_Processor | Select-Object VirtualizationFirmwareEnabled,SecondLevelAddressTranslationExtensions,NumberOfCores,NumberOfLogicalProcessors)
  computer = (Get-CimInstance Win32_ComputerSystem | Select-Object HypervisorPresent,TotalPhysicalMemory)
  features = @(Get-CimInstance Win32_OptionalFeature | Where-Object { $_.Name -match 'Hyper-V|DisposableClientVM|VirtualMachinePlatform' } | Select-Object Name,InstallState)
  commands = @(Get-Command Get-VM,WindowsSandbox.exe -ErrorAction SilentlyContinue | Select-Object Name,Source)
  drives = @(Get-PSDrive -Name C,D | Select-Object Name,Free,Used)
}
$facts | ConvertTo-Json -Depth 6 -Compress
'''


def main():
    if OUT.exists():
        raise RuntimeError('create-only evidence slot exists')
    controls = GOV / 'rp02-principal-boundary-build-controls-20261103.md'
    if raw_id(controls.read_bytes()) != 'sha256:ab01e78391111cd768343c55577064023926a5c991377613e38330768b96d8ae':
        raise RuntimeError('accepted controls changed')
    prior = json.loads((PREVIOUS / 'CLOSEOUT-CUSTODY.json').read_bytes())
    parent = prior['seal']['root']
    if parent != 'sha256:6e9d277609f1c762a57307739a678fa0cd41aca861144f271a2696b31728d8ad':
        raise RuntimeError('source closeout identity changed')
    admin = KammiClient('http://127.0.0.1:8765',
        (INFRA / 'kammi-ledger/.kammi-dev/operational/admin.secret').read_text().strip())
    status = admin.status()
    if status['flight_gate'] != 'OPEN' or status['acceptance_identity'] != ACCEPTANCE:
        raise RuntimeError('live acceptance mismatch')
    powershell = Path(r'C:\Windows\System32\WindowsPowerShell\v1.0\powershell.exe')
    query = subprocess.run([str(powershell), '-NoProfile', '-NonInteractive', '-Command', QUERY],
        check=True, capture_output=True, timeout=60, creationflags=subprocess.CREATE_NO_WINDOW)
    facts = json.loads(query.stdout)
    kernel = ctypes.WinDLL('kernel32', use_last_error=True)
    present = kernel.IsProcessorFeaturePresent
    present.argtypes = [ctypes.c_uint32]
    present.restype = ctypes.c_bool
    native = {'PF_SECOND_LEVEL_ADDRESS_TRANSLATION': present(20),
              'PF_VIRT_FIRMWARE_ENABLED': present(21)}
    features = {row['Name']: row['InstallState'] for row in facts['features']}
    stops = []
    if not native['PF_VIRT_FIRMWARE_ENABLED']:
        stops.append('WINDOWS_REPORTS_FIRMWARE_VIRTUALIZATION_UNAVAILABLE')
    if features.get('Microsoft-Hyper-V-All') != 1:
        stops.append('HYPERV_FEATURE_NOT_ENABLED')
    if not facts['computer']['HypervisorPresent']:
        stops.append('NO_RUNNING_HYPERVISOR')
    if not facts['principal']['elevated_administrator']:
        stops.append('CURRENT_CALLER_NOT_ELEVATED_FOR_HOST_PROVISIONING')
    stops += ['BUILD_GUEST_IMAGE_NOT_BOUND', 'BUILD_PRINCIPAL_NOT_PROVISIONED',
              'LIMIT_ENFORCEMENT_NOT_DEPLOYED', 'INDEPENDENT_READINESS_AUDIT_NOT_PERFORMED']
    receipt = {
        'schema': 'RP02_BUILD_ISOLATION_PROVISIONING_PREFLIGHT_V1',
        'observed_utc': datetime.now(timezone.utc).isoformat(),
        'status': 'STOP_BEFORE_HOST_CHANGES', 'operation': 'BUILD_ONLY_ISOLATION_PROVISIONING',
        'owner_scope_approved': True, 'provisioning_grant': 'WITHHELD_PREREQUISITES_UNSATISFIED',
        'proposed_mechanism': 'Windows Hyper-V build-only VM with no virtual NIC or host filesystem shares',
        'observation_scope': 'Read-only OS capability and current-token metadata; not an isolation audit',
        'host': facts, 'native_processor_features': native, 'stop_codes': stops,
        'source_preparation_seal': parent, 'library_acceptance': ACCEPTANCE,
        'required_limits': {'virtual_cpus': 2, 'memory_bytes': 8 * 1024**3,
            'active_build_processes': 32, 'output_bytes': 32 * 1024**3, 'wall_seconds': 2700},
        'resource_enforcement': 'NOT_DEPLOYED_OR_TESTED',
        'changes_performed': [], 'accounts_created': False, 'windows_features_changed': False,
        'reboot_requested': False, 'dependencies_downloaded': False, 'cargo_executed': False,
        'broker_provisioned': False, 'historical_access': False, 'rp02': 'PAUSED', 'e4_01': 'CLOSED',
        'first_required_external_action': 'Check and enable CPU virtualization in UEFI/BIOS, then reboot and repeat read-only readiness under a new evidence identity',
        'interpretation_limit': 'Windows reports virtualization unavailable; this receipt does not inspect or change firmware settings',
        'official_prerequisite': 'https://learn.microsoft.com/en-us/virtualization/hyper-v-on-windows/reference/hyper-v-requirements',
        'source_identity': raw_id(Path(__file__).read_bytes()),
        'runtime': [{'path': str(p), 'sha256': raw_id(p.read_bytes())}
            for p in (Path(sys.executable), powershell)],
    }
    OUT.mkdir(parents=True, exist_ok=False)
    destination = OUT / 'PROVISIONING-PREFLIGHT.json'
    with destination.open('xb') as stream:
        stream.write(canonical(receipt))
    members = []
    for index, path in enumerate((Path(__file__), destination)):
        artifact = admin.register_file(path, 'rp02-build-isolation-preflight',
            'chief-kammi', PREFIX + ':artifact:' + str(index))
        if artifact['artifact_id'] != raw_id(path.read_bytes()):
            raise RuntimeError('registered preflight identity differs')
        members.append(artifact['artifact_id'])
    seal = admin.create_seal(members, [parent], 'chief-kammi', PREFIX + ':seal')
    lineage = admin.lineage(seal['root'])
    with (OUT / 'CUSTODY.json').open('xb') as stream:
        stream.write(canonical({'seal': seal, 'lineage': lineage,
            'preflight_identity': raw_id(destination.read_bytes()),
            'provisioning_grant_issued': False, 'host_changes_performed': False}))
    print(json.dumps({'status': receipt['status'], 'stop_codes': stops,
        'preflight_path': str(destination), 'preflight_identity': raw_id(destination.read_bytes()),
        'seal': seal}))


if __name__ == '__main__':
    main()
