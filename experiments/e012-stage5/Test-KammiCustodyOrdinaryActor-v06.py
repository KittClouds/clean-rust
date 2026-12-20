"""Exercise the isolated fixture from the ordinary Windows author identity."""

import ctypes
from ctypes import wintypes
from datetime import datetime, timezone
import hashlib
import http.client
import json
from pathlib import Path
import time


ROOT = Path(r"C:\ProgramData\Kammi-Library-CustodyIntegration-v06")
REVIEW = ROOT / "review"
ORDINARY_RECEIPT = Path(r"D:\kammi-preservation\20261121-kammi-custody-integration-ordinary-v06.json")
ACTOR_TOKEN = "kammi-integration-v06-synthetic-scoped-actor"
SCOPE = {"run_id": "custody-integration-v06", "stage_id": "SYNTHETIC_STAGE", "actor_id": "fixture-actor"}


def request(route, body=None):
    conn = http.client.HTTPConnection("127.0.0.1", 18772, timeout=5)
    try:
        payload = None if body is None else json.dumps(body).encode()
        conn.request(
            "GET" if body is None else "POST",
            route,
            body=payload,
            headers={"Authorization": f"Bearer {ACTOR_TOKEN}", "Content-Type": "application/json"},
        )
        response = conn.getresponse()
        data = response.read(65537)
        if len(data) > 65536:
            raise RuntimeError("FIXTURE_RESPONSE_TOO_LARGE")
        return response.status, json.loads(data)
    finally:
        conn.close()


def probe_handles():
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    kernel.CreateFileW.argtypes = [
        wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, wintypes.LPVOID,
        wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE,
    ]
    kernel.CreateFileW.restype = wintypes.HANDLE
    kernel.CloseHandle.argtypes = [wintypes.HANDLE]
    kernel.CloseHandle.restype = wintypes.BOOL
    invalid = ctypes.c_void_p(-1).value
    live = ROOT / "live-v01"
    paths = {
        "master": live / "master.secret",
        "store": live / "fixture-store",
        "store_marker": live / "fixture-store" / "STORE.json",
        "private_config": live / "writer-first.json",
        "main_segment": live / "fixture-store/journal/main/seg-00000001.seg",
        "memory_segment": live / "fixture-store/journal/memory/seg-00000001.seg",
        "object_pack": live / "fixture-store/objects/packs/pack-00000001.pack",
    }
    probes = {f"{label}_{mode}": (path, access) for label, path in paths.items()
              for mode, access in [("read", 0x80000000), ("write_dac", 0x40000)]}
    probes["health_write"] = (REVIEW / "live-health-v01.json", 0x0002)
    probes["health_write_dac"] = (REVIEW / "live-health-v01.json", 0x40000)
    outcome = {}
    for key, (path, access) in probes.items():
        handle = kernel.CreateFileW(str(path), access, 7, None, 3, 0x02200000, None)
        if handle == invalid:
            outcome[key] = ctypes.get_last_error()
        else:
            kernel.CloseHandle(handle)
            outcome[key] = 0
    return outcome


def main():
    if ctypes.windll.shell32.IsUserAnAdmin():
        raise RuntimeError("ORDINARY_IDENTITY_REQUIRED")
    if ORDINARY_RECEIPT.exists():
        raise RuntimeError("ORDINARY_RECEIPT_EXISTS")
    deadline = time.monotonic() + 115
    ready = REVIEW / "actor-ready.json"
    while not ready.is_file():
        if (REVIEW / "integration-receipt-v06.json").is_file():
            raise RuntimeError("FIXTURE_STOPPED_BEFORE_ACTOR")
        if time.monotonic() >= deadline:
            raise RuntimeError("ORDINARY_READY_TIMEOUT")
        time.sleep(0.4)
    gate = json.loads((REVIEW / "live-health-v01.json").read_bytes())
    if gate["status"] != "NOT_READY" or gate["gate"] != "CLOSED":
        raise RuntimeError("ORDINARY_HEALTH_FAILED")
    probes = probe_handles()
    if set(probes.values()) != {5}:
        raise RuntimeError("ORDINARY_EFFECTIVE_ACL_DENIAL_FAILED")
    master_status, _ = request("/v1/status")
    if master_status != 401:
        raise RuntimeError("SCOPED_ACTOR_ACCESSED_MASTER_ROUTE")
    artifact = "sha256:" + hashlib.sha256(b"kammi-synthetic-evidence").hexdigest()
    memory_code, memory = request("/v1/memory", {
        "kind": "OBSERVED", "scope": "fixture", "text": "Synthetic recovery continuity fixture.",
        "actor_id": SCOPE["actor_id"], "custody_refs": [artifact], "request_id": "fixture-memory-record",
    })
    if memory_code != 200 or not memory.get("memory_id"):
        raise RuntimeError(f"SCOPED_SYNTHETIC_MEMORY_RECORD_FAILED_HTTP_{memory_code}")
    acquire = {**SCOPE, "resource_id": "cpu.fixture", "purpose": "synthetic", "ttl_seconds": 30}
    code, result = request("/v1/leases/acquire", {**acquire, "request_id": "actor-acquire"})
    receipt = result.get("receipt", {})
    if code != 200 or not receipt.get("lease_id") or not receipt.get("fencing_token"):
        raise RuntimeError("SCOPED_ACTOR_LEASE_FAILED")
    lease = receipt["lease_id"]
    if any(char not in "abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789._:-" for char in lease):
        raise RuntimeError("FIXTURE_LEASE_ID_INVALID")
    code, released = request(f"/v1/leases/{lease}/release", {
        "fencing_token": receipt["fencing_token"], "actor_id": SCOPE["actor_id"], "request_id": "actor-release",
    })
    if code != 200 or not released.get("event_id"):
        raise RuntimeError("SCOPED_ACTOR_RELEASE_FAILED")

    report = {
        "status": "SYNTHETIC_ORDINARY_ACTOR_AND_ACL_PASS",
        "ordinary_admin": False,
        "health_read": True,
        "access_denials": probes,
        "master_route_http_status": master_status,
        "scoped_lease_acquired_and_released": True,
        "scoped_synthetic_memory_recorded": True,
        "recorded_utc": datetime.now(timezone.utc).isoformat(),
    }
    with ORDINARY_RECEIPT.open("x", encoding="utf-8") as out:
        json.dump(report, out, indent=2)
        out.write("\n")
    print(json.dumps(report))


if __name__ == "__main__":
    main()
