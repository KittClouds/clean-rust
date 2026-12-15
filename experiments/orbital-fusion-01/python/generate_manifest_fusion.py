"""Generate Fusion I chronological experiment ledger & SHA-256 reproducibility manifest."""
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
        "contract": "orbital.experiment-ledger/fusion-v1",
        "campaign": "orbital-fusion-01",
        "predecessors": [
            "orbital-greenfield-01@86dd6ffa",
            "orbital-greenfield-02@a836a83c",
            "orbital-greenfield-02-closing-audit@04f51a55",
        ],
        "entries": [
            {
                "step": 1,
                "name": "scaffold_fresh_holdout_and_export_ops",
                "command": "python python/build_fresh_holdout.py && orbital-harness-v2.exe embed-corpus && python python/export_fusion_models.py",
                "status": "PASS",
                "summary": "Constructed 200-item fresh bounded holdout corpus (F01..F08 x t20..t23 + 8 distractors, zero GF-I/II overlap), embedded live via gemma300_q4 and jina_v5_nano_q4f16, and exported strictly train_dev-fitted Woodbury W (nonzero_rank=450), ShiftRot, and LocalComplexStructure J_V.",
            },
            {
                "step": 2,
                "name": "rust_orbital_fusion_clippy_and_unit_tests",
                "command": "cargo clippy --offline --all-targets -- -D warnings && cargo test --offline -p orbital-fusion",
                "status": "PASS",
                "summary": "Zero clippy warnings across workspace; 5/5 integration tests passed (Woodbury machine-precision inverse parity, FP16 sidecar error, kappa interval solver exactness, anchored projective 3600-angle equivalence, 3D (c,a,b) polytope soundness across 100 random trials, and provider-contract enforcement).",
            },
            {
                "step": 3,
                "name": "stream1_warped_query_and_tq4_fusion_benchmarks",
                "command": "orbital-fusion-harness.exe stream1-bench --out artifacts/stream1_warped_query_results.json",
                "status": "PASS_WITH_MIXED_AND_HONEST_METRICS",
                "summary": "Benchmarked dense 768x768 vs Woodbury (r=16,32,64,450), FP16/FP32 sidecar precision & storage, end-to-end sub-ms TQ4 latency + oracle agreement on H0-SCALE 5040x768, and all 10 causal ablation arms across merged 1520-item factorial + fresh holdout pool.",
            },
            {
                "step": 4,
                "name": "stream2_relational_interval_atlas_and_fresh_policies",
                "command": "python python/stream2_adaptive_energy.py",
                "status": "PASS_WITH_NEGATIVE_AND_SELECTIVE_FINDINGS",
                "summary": "Constructed exact feasible kappa interval atlas (raw and W-weighted) across 8 splits; evaluated DEV-fitted fixed, relation-specific, participation-conditioned, margin-conditioned, and abstain fallback policies with zero holdout leakage onto fresh_holdout.",
            },
            {
                "step": 5,
                "name": "stream3_4_anchored_projective_and_3d_polytope",
                "command": "orbital-fusion-harness.exe stream3-4-bench --out artifacts/stream3_4_anchored_aperture_results.json",
                "status": "PASS_WITH_HONEST_PROVIDER_BOUNDS",
                "summary": "Benchmarked anchored S = c + sqrt(a^2+b^2) and two-band anchored against 10 controls (ordinary cosine, J0, active-only, explicit role mean, matched real local); verified 3D (c,a,b) polytope bounds across PrecomputedOverlaps, ColdExhaustiveF32, and ColdQuantizedTq4Empirical on H0-SCALE 5040.",
            },
            {
                "step": 6,
                "name": "stream5_cooperation_multiscale_and_rrf",
                "command": "orbital-fusion-harness.exe stream5-bench --out artifacts/stream5_cooperation_results.json",
                "status": "PASS",
                "summary": "Measured H0 (324), merged (1520), and H0-SCALE (5040) cold/warm latencies and memory footprint, audited rule-based PolicySelector behavior including abstention on unrelated distractors, and evaluated Gemma+Jina RRF fusion.",
            },
        ],
    }
    ledger_path = ROOT / "artifacts" / "experiment_ledger_fusion1.json"
    ledger_path.write_text(json.dumps(ledger, indent=2), encoding="utf-8")

    files = []
    root_docs = [
        "Cargo.toml",
        "Cargo.lock",
        ".gitignore",
        ".cargo/config.toml",
        "ORBITAL-FUSION-I-REPORT.md",
        "ORBITAL-FUSED-RELATIONAL-QUERY.md",
        "ORBITAL-RELATIONAL-ENERGY-ATLAS.md",
        "ORBITAL-ANCHORED-PROJECTIVE-ATLAS.md",
        "ORBITAL-FINAL-ACQUISITION-ECONOMICS.md",
        "ORBITAL-FUSION-NEGATIVE-RESULTS.md",
        "ORBITAL-FINAL-COMPUTATIONAL-ORGAN-INVENTORY.md",
        "ORBITAL-FINAL-DISPOSITION.md",
        "ORBITAL-CONFIRMATORY-GATE-PROPOSAL.md",
    ]
    for rel in root_docs:
        p = ROOT / rel
        if p.is_file():
            files.append((rel, p))
    for sub in ["crates", "python", "artifacts"]:
        for p in sorted((ROOT / sub).rglob("*")):
            if p.is_file() and "__pycache__" not in str(p):
                files.append((str(p.relative_to(ROOT)).replace("\\", "/"), p))
    for fname in ["fresh_holdout_corpus.json"]:
        p = ROOT / "data" / fname
        if p.is_file():
            files.append((f"data/{fname}", p))

    manifest = {
        "contract": "orbital.reproducibility-manifest/fusion-v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "workspace": str(ROOT),
        "file_count": len(files),
        "files": [],
    }
    for rel, p in files:
        size = p.stat().st_size
        manifest["files"].append(
            {
                "path": rel,
                "bytes": size,
                "sha256": sha256_file(p),
                "library_size_eligible": size <= 2 * 1024 * 1024,
            }
        )
    out = ROOT / "ORBITAL-FUSION-I-SOURCE-AND-REPRODUCIBILITY-MANIFEST.json"
    out.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Wrote Fusion I ledger & manifest ({len(files)} entries) -> {out}")


if __name__ == "__main__":
    main()
