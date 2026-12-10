"""Generate TRANSIT-GREENFIELD-I-SOURCE-AND-REPRODUCIBILITY-MANIFEST.json with SHA-256 hashes & chronological ledger."""
import hashlib
import json
import subprocess
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def sha256_file(p: Path) -> str:
    h = hashlib.sha256()
    with p.open("rb") as f:
        while True:
            b = f.read(1 << 20)
            if not b:
                break
            h.update(b)
    return h.hexdigest()


def main():
    head_sha = subprocess.check_output(["git", "rev-parse", "HEAD"], cwd=ROOT, text=True).strip()
    tracked_entries = []
    for p in sorted(ROOT.rglob("*")):
        if not p.is_file():
            continue
        rel = p.relative_to(ROOT).as_posix()
        if (
            rel.startswith("target/")
            or "__pycache__" in rel
            or rel.endswith(".bin")
            or rel.endswith(".phxq1")
            or rel.endswith(".meta.json")
            or rel == "TRANSIT-GREENFIELD-I-SOURCE-AND-REPRODUCIBILITY-MANIFEST.json"
        ):
            continue
        tracked_entries.append({
            "path": rel,
            "bytes": p.stat().st_size,
            "sha256": sha256_file(p),
        })

    manifest = {
        "schema": "transit.greenfield-1.manifest/v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "disposition": "TRANSIT_GREENFIELD_I_COMPLETE_SCOPED",
        "base_commit_before_transit": head_sha,
        "predecessor_commits": {
            "orbital_greenfield_01": "86dd6ffa",
            "orbital_greenfield_02": "a836a83c",
            "orbital_closing_audit": "04f51a55",
            "orbital_fusion_01": "ea105b3b",
        },
        "h1_confirmatory_untouched": True,
        "unavailable_predecessor_sandbox_files": [
            "/mnt/data/transit_math_pass02.py",
            "/mnt/data/transit_math_pass02_results.json",
            "/mnt/data/transit_math_pass03.py",
            "/mnt/data/transit_math_pass03_results.json",
        ],
        "reproducibility_commands": [
            "cargo clippy --offline --all-targets -- -D warnings",
            "cargo test --offline -p transit-kernels",
            "cargo build --offline --release -p transit-harness",
            "D:/transit-greenfield-01-target/release/transit-harness.exe export-phxe1 --hybrid-dir ../phoenix-hybrid-01 --dataset h0_scale --model-id bge_small_q --out-dir data",
            "D:/transit-greenfield-01-target/release/transit-harness.exe bench-t07",
            "python python/t00_inventory.py && python python/fetch_kammi_research_graph.py && python python/t00_update_inventory.py",
            "python python/synthetic_p2_p3_battery.py",
            "python python/stage_a_census.py",
            "python python/stage_b_composition.py",
            "python python/stage_c_info_and_regions.py",
            "python python/write_transit_reports.py",
        ],
        "chronological_ledger": [
            "T00: Inventory & custody check (0 .pgg2 files; H1 untouched; 4 unavailable sandbox scripts logged)",
            "T00b: Exported h0_scale bge_small_q 384D + fetched & embedded 304 DEV Kammi V3 nodes / 162 typed edges",
            "Stage A: T01-T04 dispersion, 64 spectral channels w/ matched within-group nulls, differential log-map & station notch",
            "Stage B: Multi-hop observatory (2/3/4-hop), 384->768->768 heterogeneous 2-hop, observability/complementarity, fresh_holdout",
            "Stage C: Empirical Omega_hat vs I-s^2, shared-trunk GLS (0.9991 corr, 1.000 vs 0.583 cov), budgeted selector, T07 Rust bench",
            "Phase VIII: Pass II/III synthetic parity battery (0.82s) + native Rust transit-kernels (5/5 tests passed, Clippy clean)",
            "Closeout: Authored 17 Transit reports + manifest + local commit + Kammi V3 / Notebook / Library registration",
        ],
        "files": tracked_entries,
    }
    out = ROOT / "TRANSIT-GREENFIELD-I-SOURCE-AND-REPRODUCIBILITY-MANIFEST.json"
    out.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Wrote {out} ({out.stat().st_size} bytes, {len(tracked_entries)} files hashed)")


if __name__ == "__main__":
    main()
