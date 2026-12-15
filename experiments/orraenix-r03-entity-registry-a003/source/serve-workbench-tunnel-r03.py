import hashlib
import json
import os
from pathlib import Path
import subprocess
import sys

ROOT = Path(r"D:\orraenix-workbench-r02")
ROLLOUT = Path(r"D:\orraenix-workbench-r03-live-20261211-a003")
PHOENIX = Path(r"C:\phoenix-bin\phoenix-library-shell-integrated-20261203-r06\FREEZE-01-SMALL-HYBRID-ARMD")


def verify_pins():
    pins = {
        ROLLOUT / "workbench.py": "ade08502e68010851018f7d9a961662789146ff372b04aa42cf036ba7bdd178b",
        ROLLOUT / "legacy_schemas.py": "5b772e7b5043f659b2ead5995166fd5c5fd0c02adacd5e5b0e457b09854231d5",
        ROLLOUT / "live_instruments.py": "87c4aed77faf75f05a7b9dd9031c39a37eb2c26946c19138ff51bb28b2fdcf9b",
        ROLLOUT / "orraenix-workspace.exe": "9995066a4abd7ffdd80c099929f73897e5cd69344bf63fb483e1ab0021657845",
        ROLLOUT / "serve-live.json": "4b99e2037f8f27e89233821f73b82025ebed2b9a7d771db09df79fbe6cd56b05",
        ROLLOUT / "entity-registry-admission.json": "ef72056f9a11ab46f6a5bfb5000a1f93c58e4f1848153c1a33625f66365121e1",
        ROLLOUT / "instrument-admissions.json": "890493935359125854dfd942d3ef1e5d7fe4c7c16c184e76d2ac18cab60d14e8",
        ROOT / "website-agent.json": "5bf13c828ff40111372fe86f85d830a5cfefbe0c371f4bd23e9305c55eaae3fe",
        ROOT / "orraenix-workspace.exe": "b8871d47d439a3fd4b6760689a86ce525e518defc51d2d967f8dd26a3555861f",
        PHOENIX / "armd.json": "3ac12e7e86f806ec3f0b82bc0a4d9bcb2526a575cf9feaa6af3b8ee098a28c7a",
        ROLLOUT / "Start-LiveEncoder.ps1": "ee7b3070771fe021a78c253bb3db25046c1f533b9d79d844b655e66d9dc2e147",
        Path(r"C:\phoenix-data\phoenix-library-shell-integrated-20261203-r05\entity-registry-v1.json"): "d8f8fde2f019a98d34646cd9954015091db2fdf4df4bf08e60d130735ef0c9b7",
    }
    for path, expected in pins.items():
        with path.open("rb") as file:
            actual = hashlib.file_digest(file, "sha256").hexdigest()
        if actual != expected:
            raise SystemExit(f"Pinned Workbench artifact changed: {path.name}")


def main():
    for name in ("CONTROL_PLANE_API_KEY", "OPENAI_API_KEY", "OPENAI_ADMIN_KEY"):
        os.environ.pop(name, None)
    verify_pins()
    try:
        subprocess.run(
            ["powershell.exe", "-NoProfile", "-NonInteractive", "-File",
             str(ROLLOUT / "Start-LiveEncoder.ps1")],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
            timeout=12, check=True, creationflags=subprocess.CREATE_NO_WINDOW,
        )
    except (OSError, subprocess.SubprocessError):
        print("First Breath encoder startup unavailable", file=sys.stderr)

    sys.path.insert(0, str(ROLLOUT))
    from live_instruments import FrozenNer, LiveWorkbench
    from workbench import serve

    admissions = json.loads((ROLLOUT / "instrument-admissions.json").read_bytes())
    live_config = json.loads((ROLLOUT / "serve-live.json").read_bytes())
    registry_config = json.loads((ROLLOUT / "entity-registry-admission.json").read_bytes())
    try:
        ner = FrozenNer(
            PHOENIX,
            "8a336417009d02f701e3e2ad7cbfc1b610b5366f3d5ea773a08c326f0f3c324b",
            registry_config,
        )
    except (OSError, ValueError, KeyError):
        ner = None
        admissions["ner_extract"] = {}

    adapter = LiveWorkbench(
        ROLLOUT / "orraenix-workspace.exe", ROLLOUT / "serve-live.json",
        legacy_worker=ROOT / "orraenix-workspace.exe", legacy_config=ROOT / "website-agent.json",
        ner=ner, admissions=admissions,
    )
    try:
        if len(adapter.tools) != 43:
            raise SystemExit("Unexpected R03 tool catalog")
        if Path(__file__).resolve() == ROOT / "serve-workbench-tunnel.py":
            marker = ROLLOUT / f"startup-{os.getpid()}.tmp"
            marker.write_text(json.dumps({
                "pid": os.getpid(),
                "tunnel_parent_pid": os.getppid(),
                "tool_count": len(adapter.tools),
                "ner_assets_verified": ner is not None,
                "entity_registry": None if ner is None else {
                    "revision": ner.registry_revision,
                    "sha256": ner.registry_sha256,
                    "entities": ner.registry_entity_count,
                    "surfaces": ner.registry_surface_count,
                    "domains": sorted(ner.registry_domains),
                },
            }) + "\n")
            marker.replace(ROLLOUT / "worker-startup.json")
        serve(adapter)
    finally:
        adapter.close()


if __name__ == "__main__":
    main()
