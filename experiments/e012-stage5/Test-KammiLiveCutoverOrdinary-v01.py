"""Check production custody through the ordinary Windows author token."""

import ctypes
from ctypes import wintypes
from datetime import datetime, timezone
import json
from pathlib import Path


ROOT = Path(r"C:\ProgramData\Kammi-Library-Custody-v03")
LIVE = ROOT / "live-v01"
REVIEW = ROOT / "review"
DESTINATION = Path(r"D:\kammi-preservation\20261121-kammi-live-cutover-ordinary-v01.json")


def access_result(path, mask):
    handle = CREATE_FILE(str(path), mask, 7, None, 3, 0x02200000, None)
    if handle == ctypes.c_void_p(-1).value:
        return ctypes.get_last_error()
    CLOSE_HANDLE(handle)
    return 0


def main():
    if ctypes.windll.shell32.IsUserAnAdmin():
        raise RuntimeError("ORDINARY_WINDOWS_TOKEN_REQUIRED")
    cutover = json.loads((REVIEW / "live-cutover-receipt-v03.json").read_bytes())
    health = json.loads((REVIEW / "live-health-v01.json").read_bytes())
    if (cutover["status"] != "LIVE_CUTOVER_SYSTEM_CHECKS_PASS" or health["status"] != "HEALTHY"
            or health["writer_pid"] != cutover["protected_writer_pid"]):
        raise RuntimeError("PROTECTED_WRITER_OR_MONITOR_UNVERIFIED")
    protected = {
        "store_root": LIVE / "store",
        "store_marker": LIVE / "store/STORE.json",
        "main_segment": LIVE / "store/journal/main/seg-00000001.seg",
        "memory_segment": LIVE / "store/journal/memory/seg-00000001.seg",
        "object_pack": LIVE / "store/objects/packs/pack-00000001.pack",
        "master": LIVE / "master.secret",
        "signer": LIVE / "signing.secret",
        "retired_master": LIVE / "retired/admin.secret",
        "retired_signer": LIVE / "retired/signing.secret",
        "private_writer_config": LIVE / "writer.json",
        "private_verifier_log": LIVE / "final-verify.stdout.log",
    }
    denials = {
        f"{role}_{name}": access_result(path, rights)
        for role, path in protected.items()
        for name, rights in (("read", 0x80000000), ("write_dac", 0x40000))
    }
    denials["health_write_data"] = access_result(REVIEW / "live-health-v01.json", 2)
    denials["health_write_dac"] = access_result(REVIEW / "live-health-v01.json", 0x40000)
    passed = all(code == 5 for code in denials.values())
    report = {
        "schema": "kammi.live-cutover-ordinary-denial.v1",
        "status": "LIVE_CUTOVER_ORDINARY_DENIAL_PASS" if passed else "LIVE_CUTOVER_ORDINARY_DENIAL_FAILED",
        "writer_pid": health["writer_pid"],
        "health_readable": True,
        "handle_results": denials,
        "sample_utc": datetime.now(timezone.utc).isoformat(),
        "stage5_authorized": False,
    }
    with DESTINATION.open("x", encoding="utf-8") as destination:
        json.dump(report, destination, indent=2)
        destination.write("\n")
    print(json.dumps(report))
    return int(not passed)


if __name__ == "__main__":
    kernel = ctypes.WinDLL("kernel32", use_last_error=True)
    CREATE_FILE = kernel.CreateFileW
    CREATE_FILE.argtypes = [
        wintypes.LPCWSTR, wintypes.DWORD, wintypes.DWORD, wintypes.LPVOID,
        wintypes.DWORD, wintypes.DWORD, wintypes.HANDLE,
    ]
    CREATE_FILE.restype = wintypes.HANDLE
    CLOSE_HANDLE = kernel.CloseHandle
    CLOSE_HANDLE.argtypes = [wintypes.HANDLE]
    CLOSE_HANDLE.restype = wintypes.BOOL
    raise SystemExit(main())
