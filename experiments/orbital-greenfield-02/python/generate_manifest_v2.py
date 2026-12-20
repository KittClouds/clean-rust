"""Generate Greenfield II chronological experiment ledger & SHA-256 reproducibility manifest."""
import hashlib
import json
from datetime import datetime, timezone
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open("rb") as f:
        while chunk := f.read(65536):
            h.update(chunk)
    return h.hexdigest()


def main() -> None:
    ledger = {
        "contract": "orbital.experiment-ledger/v2",
        "campaign": "orbital-greenfield-02",
        "predecessor": "orbital-greenfield-01@86dd6ffa",
        "entries": [
            {
                "step": 1,
                "name": "scaffold_and_build_v2_workspace",
                "command": "cargo clippy --offline --all-targets -- -D warnings && cargo test --offline -p orbital-kernels-v2 && cargo build --release --offline",
                "status": "PASS",
                "summary": "Standalone workspace compiled cleanly (0 clippy warnings), 5/5 kernel-v2 integration tests passed, release harness built.",
            },
            {
                "step": 2,
                "name": "stream_a_t15_t16_polygon_controllers",
                "command": "python python/orbital_aperture_polygon_study.py && python python/orbital_greedy_aperture.py",
                "status": "PASS_WITH_STRESS_FAILURE",
                "summary": "T15 cut positive-cone bound slack 32.54x (100% cert vs 0% scalar); T16 greedy achieved 100% cert across 5 distributions and escaped cleanly on narrow annulus (0%->100% at esc=12).",
            },
            {
                "step": 3,
                "name": "stream_a_real_tq4_census_and_v2_kernel_bench",
                "command": "orbital-harness-v2.exe export-phxe1 && bench-kernels && tq-census",
                "status": "PASS_WITH_NEGATIVE_FINDINGS",
                "summary": "TQ4 real r_d p50=0.097/p95=0.107 triggered 48.7%/39.1% FP32 refinements (8.90/7.65ms vs 7.59/7.14ms exhaustive); greedy F32 polygon hit 100% cert in 1.34/1.45ms (44 unique); rank6/8/16 timed at 6.54/6.44/9.79us (Gemma).",
            },
            {
                "step": 4,
                "name": "stream_b_polarity_autopsy_and_claim_conditioned",
                "command": "python python/stream_b_autopsy.py && embed-corpus(claim_polarity) && python python/stream_b_experiments.py",
                "status": "PASS_WITH_NEGATIVE_FINDINGS",
                "summary": "Train-only centering cut Jina b1 -0.266->-0.051 rescuing held-out B3 8.3%->91.7% (but hurt Gemma 95.8%->66.7%). On claim-polarity swaps, scalar_cosine_subspace hit 0.938/0.875 while triadic learners scored 0.312-0.500.",
            },
            {
                "step": 5,
                "name": "stream_c_gf1_anatomy_and_factorial_study",
                "command": "python python/stream_c_gf1_anatomy.py && python python/build_factorial_corpus.py && embed-corpus(factorial) && python python/stream_c_experiments.py",
                "status": "PASS_WITH_MIXED_RESULTS",
                "summary": "Diagnosed 94/96 GF-I t2 misses as zero-movement root retention despite 100% probe acc. Multi-template T=10 lifted unseen t12..t15 same6 to 0.995; ord_shift_rot+W_metric reached 0.900 eval_entity (ex_root) & 0.500 eval_natural while exposing C_E GEVD harm and full-pool source trap.",
            },
            {
                "step": 6,
                "name": "stream_d_geodesic_recruitment_and_channel_census",
                "command": "python python/stream_d_geodesic.py",
                "status": "PASS_WITH_NEGATIVE_FINDINGS",
                "summary": "ast_sibling showed +0.374 excess coherence vs +0.176 ast_parent; spherical log feedback tied or trailed projected Euclidean Rocchio across H0 & H0-SCALE while static_seeded_graph helped Jina (+6.94pp) and graph_free_rf helped Gemma (+4.17pp H0).",
            },
            {
                "step": 7,
                "name": "closing_audit_cold_tq4_two_band_and_ast_sibling",
                "command": "orbital-harness-v2.exe tq-census && python python/closing_checks_cd.py",
                "status": "PASS_WITH_MIXED_RESULTS",
                "summary": "Audited cold vs precomputed Stream A (cold F32 greedy 23.6/23.0ms vs cold TQ4 greedy 2.00/1.87ms); two-band (2.0..2.5, 0.4..0.5) lifted unexcluded Gemma full_hit1 0.025->0.713 / 0.063->0.813 / 0.000->0.475; ast_sibling+v3 cut neighbor fan-out 3.8x-4.7x at 0.6250 Jina R@10 and 0.6045 Gemma MRR.",
            },
        ],
    }
    ledger_path = ROOT / "artifacts" / "experiment_ledger_v2.json"
    ledger_path.write_text(json.dumps(ledger, indent=2), encoding="utf-8")

    files = []
    root_files = [
        "Cargo.toml",
        "Cargo.lock",
        ".gitignore",
        ".cargo/config.toml",
        "ORBITAL-II-REPORT.md",
        "ORBITAL-II-APERTURE-ATLAS.md",
        "ORBITAL-II-ORIENTATION-ATLAS.md",
        "ORBITAL-II-REPRESENTATION-ATLAS.md",
        "ORBITAL-II-GEODESIC-RECRUITMENT.md",
        "ORBITAL-II-HYPOTHESIS-ATLAS.md",
        "ORBITAL-II-NEGATIVE-RESULTS.md",
        "ORBITAL-II-COMPUTATIONAL-ORGAN-INVENTORY.md",
    ]
    for rel in root_files:
        p = ROOT / rel
        if p.is_file():
            files.append((rel, p))
    for sub in ["crates", "python", "artifacts"]:
        for p in sorted((ROOT / sub).rglob("*")):
            if p.is_file() and "__pycache__" not in str(p):
                files.append((str(p.relative_to(ROOT)).replace("\\", "/"), p))
    for fname in ["claim_polarity_corpus.json", "factorial_corpus.json"]:
        p = ROOT / "data" / fname
        if p.is_file():
            files.append((f"data/{fname}", p))

    manifest = {
        "contract": "orbital.reproducibility-manifest/v2",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "workspace_root": str(ROOT),
        "target_dir": "D:/orbital-greenfield-02-target",
        "custody_boundaries": {
            "h1_confirmatory_untouched": True,
            "greenfield_01_immutable": "experiments/orbital-greenfield-01@86dd6ffa",
            "h0_and_h0_scale_exposure": "exposed developmental benchmarks (not confirmatory)",
            "canonical_crates_untouched": [
                "phoenix-native/crates/phoenix-hopf-space",
                "phoenix-native/crates/phoenix-hybrid-space",
                "rust-native/phoenix/crates/phoenix-hyperbolic",
                "rust-native/phoenix-spikes/phoenix-turboquant",
                "experiments/phoenix-hybrid-01",
                "C:/code land/orraea-grand-foundation-v01",
            ],
        },
        "files": [
            {
                "path": rel,
                "bytes": p.stat().st_size,
                "sha256": sha256_file(p),
            }
            for rel, p in files
        ],
    }
    m_path = ROOT / "ORBITAL-II-SOURCE-AND-REPRODUCIBILITY-MANIFEST.json"
    m_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Wrote ledger & manifest ({len(manifest['files'])} entries, all artifacts<=2MiB check) -> {m_path}")
    for rec in manifest["files"]:
        if rec["bytes"] > 2 * 1024 * 1024:
            print(f"  LARGE (>2MiB): {rec['path']} = {rec['bytes']}")


if __name__ == "__main__":
    main()
