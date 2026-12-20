#!/usr/bin/env python3
"""Create append-only, source-bound CV0/CV3 exactness-control manifests.

This preparation tool does not launch a build. It refuses existing attempt outputs or ledgers,
records the current ATLAS source tree, and emits two frozen manifests for the bounded library tests.
"""
from __future__ import annotations

import hashlib
import importlib.util
import json
import os
from pathlib import Path
import shutil
import sys

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
RECEIPTS = ROOT / "receipts"
QUALIFICATION = ROOT / "qualification"
SOURCE = ROOT / "source-atlas-i-v01"
WORKSPACE = ROOT.parents[2]
LOCAL_DEPENDENCIES = [
    WORKSPACE / "experiments" / "neon-standalone" / "crates" / "neon_lexical_substrate",
    WORKSPACE / "phoenix-native" / "crates" / "phoenix-lexical-qps",
]
SUPERVISOR = HERE / "atlas_supervisor.py"
GATE = HERE / "atlas_bound_run_v2.py"
TESTS = QUALIFICATION / "test_atlas_bound_run_v2.py"
SOURCE_MANIFEST_TOOL = HERE / "atlas_source_manifest.py"
SOURCE_MANIFEST_PATH = RECEIPTS / "ATLAS-SOURCE-TREE-MANIFEST-V02.json"
CARGO = Path(r"C:\Users\shuga\.rustup\toolchains\1.96.0-x86_64-pc-windows-msvc\bin\cargo.exe")
RUSTC = Path(r"C:\Users\shuga\.rustup\toolchains\1.96.0-x86_64-pc-windows-msvc\bin\rustc.exe")
PYTHON = Path(sys.executable).resolve()
TARGET = Path(r"D:\atlas-i-target-00")
OUTPUT = Path(r"D:\atlas-i-output-atlas-i-v01")
LEDGER = Path(r"D:\atlas-i-ledger-atlas-i-v01.jsonl")
CARGO_HOME = Path(os.environ.get("CARGO_HOME", str(Path.home() / ".cargo"))).resolve()
GIB = 1 << 30

# Inherited from all terminal records, conservatively preserving the three V1 launches whose
# telemetry was lost after supervisor exceptions. Disk offset also includes the current C: evidence
# tree plus a small allowance for these generated manifest files.
HISTORICAL_OUTPUT_BYTES = 68_115_326
HISTORICAL_DISK_BYTES = 2_631_447_525
HISTORICAL_SUPERVISED_SECONDS = 257.50332529950816
HISTORICAL_KNOWN_WRITE_BYTES = 200_311_392
HISTORICAL_UNKNOWN_WRITE_LAUNCHES = 21
MANIFEST_ARTIFACT_ALLOWANCE = 1_000_000


def digest_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as stream:
        for chunk in iter(lambda: stream.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def tree_files(root: Path) -> list[Path]:
    result = []
    for directory, dirnames, filenames in os.walk(root, followlinks=False):
        here = Path(directory)
        kept = []
        for name in dirnames:
            path = here / name
            if path.is_symlink():
                raise RuntimeError(f"refusing symlink/junction in bound tree: {path}")
            if name not in {"target", ".git"}:
                kept.append(name)
        dirnames[:] = kept
        for name in filenames:
            path = here / name
            if path.is_symlink():
                raise RuntimeError(f"refusing symlink in bound tree: {path}")
            if path.is_file():
                result.append(path.resolve())
    return sorted(result, key=lambda path: str(path).casefold())


def binding(path: Path) -> dict:
    path = path.resolve(strict=True)
    if not path.is_file():
        raise RuntimeError(f"binding target is not a regular file: {path}")
    return {"path": str(path), "sha256": digest_file(path)}


def current_campaign_bytes() -> int:
    return sum(path.stat().st_size for path in tree_files(ROOT))


def atomic_json(path: Path, value: dict) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    payload = json.dumps(value, ensure_ascii=False, sort_keys=True, indent=2) + "\n"
    path.write_text(payload, encoding="utf-8", newline="\n")


def load_tree_builder():
    spec = importlib.util.spec_from_file_location("atlas_source_manifest_v03", SOURCE_MANIFEST_TOOL)
    if spec is None or spec.loader is None:
        raise RuntimeError("cannot load the V03 source identity implementation")
    module = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(module)
    return module.build_manifest


def make_manifest(run_id: str, feature_set: str, campaign_bytes: int, fingerprint: dict,
                  cache_snapshot: dict, source_tree: dict) -> dict:
    paths = []
    paths.extend(tree_files(SOURCE))
    for dependency in LOCAL_DEPENDENCIES:
        paths.extend(tree_files(dependency))
    paths.extend([
        CARGO, RUSTC, PYTHON, Path(__file__).resolve(), TESTS,
        SOURCE_MANIFEST_TOOL, SOURCE_MANIFEST_PATH,
    ])
    for executable in ("cl.exe", "link.exe", "rc.exe", "mt.exe"):
        located = shutil.which(executable)
        if executable in {"cl.exe", "link.exe"} and not located:
            raise RuntimeError(f"Visual C++ tool is unavailable in the configured environment: {executable}")
        if located:
            paths.append(Path(located))
    vs_install = Path(os.environ.get("VSINSTALLDIR", ""))
    vsdevcmd = vs_install / "Common7" / "Tools" / "VsDevCmd.bat"
    if not vs_install.is_dir() or not vsdevcmd.is_file():
        raise RuntimeError("run preparation from the selected Visual Studio x64 developer environment")
    paths.append(vsdevcmd)
    config_candidates = []
    for parent in (SOURCE, *SOURCE.parents):
        config_candidates.extend((parent / ".cargo" / "config.toml", parent / ".cargo" / "config"))
    config_candidates.extend((CARGO_HOME / "config.toml", CARGO_HOME / "config"))
    paths.extend(path.resolve() for path in config_candidates if path.is_file())
    unique = {os.path.normcase(str(path.resolve())): path.resolve() for path in paths}
    bindings = [binding(unique[key]) for key in sorted(unique)]
    remaining_output = GIB - HISTORICAL_OUTPUT_BYTES
    remaining_disk = 8 * GIB - HISTORICAL_DISK_BYTES - campaign_bytes - MANIFEST_ARTIFACT_ALLOWANCE
    remaining_time = 5400.0 - HISTORICAL_SUPERVISED_SECONDS
    if min(remaining_output, remaining_disk, remaining_time) <= 0:
        raise RuntimeError("inherited resource offsets leave no authorized ATLAS envelope")
    return {
        "schema": "genesis.atlas.cv-control-manifest/v1",
        "run_id": run_id,
        "execution_class": "bounded native feature-set correctness control; not a scaling rung",
        "ledger": str(LEDGER),
        "output_root": str(OUTPUT),
        "accounting_roots": [str(TARGET), str(ROOT)],
        "limits": {
            "output_ceiling": remaining_output,
            "disk_growth_limit": remaining_disk,
            "commit_limit": 4 * GIB,
            "cumulative_seconds": remaining_time,
            "write_transfer_limit_bytes": 0,
        },
        "resource_offsets": {
            "output_bytes": HISTORICAL_OUTPUT_BYTES,
            "disk_bytes": HISTORICAL_DISK_BYTES + campaign_bytes + MANIFEST_ARTIFACT_ALLOWANCE,
            "supervised_seconds": HISTORICAL_SUPERVISED_SECONDS,
            "known_write_bytes": HISTORICAL_KNOWN_WRITE_BYTES,
            "unknown_write_invocations": HISTORICAL_UNKNOWN_WRITE_LAUNCHES,
        },
        "inherited_unknowns": [
            "Six main-ledger V1 launches have no write-transfer counter.",
            "Three initial V1 supervisor-error launches have unknown elapsed, write and commit telemetry; each is conservatively charged one second from second-resolution timestamps.",
            "Twelve V2 qualification launches have unknown write-transfer counters; three intentional T16 torn-ledger fixtures are retained and excluded from successful completion counts.",
            "C: campaign-tree disk offset is conservatively added to prior supervised high-water totals and may overlap retained qualification outputs.",
        ],
        "python_executable": str(PYTHON),
        "supervisor_sha256": digest_file(SUPERVISOR),
        "gate_sha256": digest_file(GATE),
        "bindings": bindings,
        "source_tree": {
            "identifier": source_tree["identifier"],
            "path": str(SOURCE),
            "file_count": source_tree["file_count"],
            "total_bytes": source_tree["total_bytes"],
            "tree_digest_sha256": source_tree["tree_digest_sha256"],
        },
        "environment_fingerprint": fingerprint,
        "external_cache_root": str(CARGO_HOME),
        "external_cache_snapshot": cache_snapshot,
        "compiler_environment": {
            "visual_studio_install": os.environ.get("VSINSTALLDIR"),
            "vc_tools_version": os.environ.get("VCToolsVersion"),
            "windows_sdk_version": os.environ.get("WindowsSDKVersion"),
            "cl": shutil.which("cl.exe"),
            "link": shutil.which("link.exe"),
        },
        "environment": {
            "CARGO_NET_OFFLINE": "true",
            "CARGO_TARGET_DIR": str(TARGET),
            "RUSTC": str(RUSTC),
            "TEMP": str(TARGET / "tmp"),
            "TMP": str(TARGET / "tmp"),
        },
        "cwd": str(SOURCE),
        "command": [
            str(CARGO), "test", "--manifest-path", str(SOURCE / "Cargo.toml"),
            "--offline", "--locked", "--jobs", "1", "--no-default-features",
            "--features", feature_set, "--lib",
        ],
    }


def main() -> int:
    build_manifest = load_tree_builder()
    source_tree = build_manifest(SOURCE)
    if source_tree["file_count"] == 0:
        raise RuntimeError("empty source tree")
    atomic_json(SOURCE_MANIFEST_PATH, source_tree)
    OUTPUT.mkdir(parents=True, exist_ok=True)
    (TARGET / "tmp").mkdir(parents=True, exist_ok=True)
    if any(OUTPUT.iterdir()):
        raise RuntimeError(f"output root must be empty for a new ledger: {OUTPUT}")
    if LEDGER.exists() or Path(str(LEDGER) + ".lock").exists():
        raise RuntimeError(f"append-only ledger or lock already exists: {LEDGER}")
    campaign_bytes = current_campaign_bytes()
    gate_spec = importlib.util.spec_from_file_location("atlas_bound_gate", GATE)
    if gate_spec is None or gate_spec.loader is None:
        raise RuntimeError("cannot load the bound-run gate for environment identity")
    gate_module = importlib.util.module_from_spec(gate_spec)
    gate_spec.loader.exec_module(gate_module)
    environment = gate_module.environment_fingerprint()
    cache_snapshot = gate_module.tree_inventory(CARGO_HOME)
    manifests = [
        ("ATLAS-CV0-BOUND-CONTROLS-MANIFEST-V01.json", "atlas-cv0-native-controls-v01",
         "idx_p2,ig01m_instrument"),
        ("ATLAS-CV3-BOUND-CONTROLS-MANIFEST-V01.json", "atlas-cv3-native-controls-v01",
         "ct1_ef,idx_p2_alchemist,ig01m_instrument"),
    ]
    for filename, run_id, features in manifests:
        path = RECEIPTS / filename
        if path.exists():
            raise RuntimeError(f"append-only manifest already exists: {path}")
        manifest = make_manifest(run_id, features, campaign_bytes, environment, cache_snapshot, source_tree)
        atomic_json(path, manifest)
        print(json.dumps({"manifest": str(path), "sha256": digest_file(path), "run_id": run_id,
                          "feature_set": features, "source_tree_sha256": source_tree["tree_digest_sha256"],
                          "bound_file_count": len(manifest["bindings"]),
                          "inherited_offsets": manifest["resource_offsets"]}, sort_keys=True))
    print(json.dumps({"source_tree_manifest": str(SOURCE_MANIFEST_PATH),
                      "sha256": digest_file(SOURCE_MANIFEST_PATH),
                      "file_count": source_tree["file_count"],
                      "bytes": source_tree["total_bytes"],
                      "tree_digest_sha256": source_tree["tree_digest_sha256"]}, sort_keys=True))
    return 0


if __name__ == "__main__":
    try:
        raise SystemExit(main())
    except (OSError, RuntimeError, ValueError) as error:
        print(f"REFUSED: {error}", file=sys.stderr)
        raise SystemExit(4)
