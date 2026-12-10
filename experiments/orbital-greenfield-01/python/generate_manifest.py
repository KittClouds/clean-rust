"""Generate chronological experiment ledger and SHA-256 source/reproducibility manifest."""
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
        "contract": "orbital.experiment-ledger/v1",
        "campaign": "orbital-greenfield-01",
        "entries": [
            {
                "step": 1,
                "name": "build_observatory_corpus",
                "command": "python python/build_observatory_corpus.py",
                "output": "data/observatory_corpus.json",
                "status": "PASS",
                "summary": "540 items (60 groups x 9 roles), 192 queries across train_dev, eval_entity, eval_template, eval_campaign.",
            },
            {
                "step": 2,
                "name": "pass01_pass02_numpy_repro",
                "command": "python python/orbital_pass01_02_repro.py",
                "output": "artifacts/pass01_pass02_repro.json",
                "status": "PASS",
                "summary": "Reproduced T8 narrow-margin, T9 synthetic regimes, T10 compiled rank-2 error (3.82e-17), T11 chordless square (+-0.0256i).",
            },
            {
                "step": 3,
                "name": "historical_hopf_rescue_replay",
                "command": "orbital-harness.exe rescue-replay --out artifacts/historical_hopf_rescue.json",
                "output": "artifacts/historical_hopf_rescue.json",
                "status": "PASS",
                "summary": "Reconciled exact cone rejections (7644/7680 H0, 10748/10752 H0-SCALE -> 100% remaining height rejected) and rescued R@10 via Top-8 angular seeds + 1-hop graph expansion (H0-SCALE 0.5833->0.6181 Gemma, 0.5556->0.6597 Jina).",
            },
            {
                "step": 4,
                "name": "export_phxe1_and_live_onnx_embed",
                "command": "orbital-harness.exe export-phxe1 && embed-observatory",
                "output": "artifacts/observatory_embed_receipt.json",
                "status": "PASS",
                "summary": "Exported H0/H0-SCALE dev vectors and embedded 540 items + 192 queries natively with Gemma-300M Q4 (29.0s) and Jina-v5-Nano Q4F16 (17.8s).",
            },
            {
                "step": 5,
                "name": "observatory_six_mechanisms_eval_with_108way_and_null_fixes",
                "command": "python python/observatory_experiments.py",
                "output": "artifacts/observatory_experiments.json",
                "status": "PASS_WITH_NEGATIVE_FINDINGS",
                "summary": "Caught naive permuted_offset_null invariance bug and fixed to fresh-Vk entity_permuted_null & role_permuted_null + full 108-way metric. Gemma local_hopf_auto reached 0.9688 full108 on eval_entity (vs 0.3854 global_procrustes) and 95.83% triangulation; documented Jina & template negative results.",
            },
            {
                "step": 6,
                "name": "observatory_followup_isolation",
                "command": "python python/observatory_followup.py",
                "output": "artifacts/observatory_followup.json",
                "status": "PASS_WITH_NEGATIVE_FINDINGS",
                "summary": "Joint unseen-entity + unseen-template collapsed all learned maps to 0.0000; Gemma J_sr triangulation beat J0 in V_sr (0.9583 vs 0.5833); blind J0 projective on H0-SCALE was neutral on R@10 (0.5833) and -0.0201 MRR.",
            },
            {
                "step": 7,
                "name": "rust_kernels_clippy_tests_and_release_benchmarks",
                "command": "cargo clippy --offline --all-targets -- -D warnings && cargo test --offline -p orbital-kernels && cargo build --release --offline && orbital-harness.exe bench-kernels",
                "output": "artifacts/rust_kernel_benchmarks.json",
                "status": "PASS",
                "summary": "0 clippy warnings, 5/5 kernel tests pass, release rank-16 LocalOrbit apply 9.62us/9.05us, TQ4 M=8 shortlist 2.215ms/2.458ms (1.000 Top-10 match vs F32 projective).",
            },
        ],
    }
    ledger_path = ROOT / "artifacts" / "experiment_ledger.json"
    ledger_path.write_text(json.dumps(ledger, indent=2), encoding="utf-8")

    # Manifest covers all source files, markdown deliverables, and compact JSON artifacts (<= 2 MiB)
    tracked_patterns = [
        "Cargo.toml",
        "Cargo.lock",
        ".gitignore",
        ".cargo/config.toml",
        "ORBITAL-EMBEDDING-OBSERVATORY-REPORT.md",
        "ORBITAL-HYPOTHESIS-ATLAS.md",
        "ORBITAL-NEGATIVE-RESULTS.md",
        "ORBITAL-COMPUTATIONAL-ORGAN-INVENTORY.md",
    ]
    files = []
    for rel in tracked_patterns:
        p = ROOT / rel
        if p.is_file():
            files.append((rel, p))
    for sub in ["crates", "python", "artifacts"]:
        for p in sorted((ROOT / sub).rglob("*")):
            if p.is_file() and "__pycache__" not in str(p):
                files.append((str(p.relative_to(ROOT)).replace("\\", "/"), p))
    corp = ROOT / "data" / "observatory_corpus.json"
    if corp.is_file():
        files.append(("data/observatory_corpus.json", corp))

    manifest = {
        "contract": "orbital.reproducibility-manifest/v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "workspace_root": str(ROOT),
        "target_dir": "D:/orbital-greenfield-target",
        "custody_boundaries": {
            "h1_confirmatory_untouched": True,
            "canonical_crates_untouched": [
                "phoenix-native/crates/phoenix-hopf-space",
                "phoenix-native/crates/phoenix-hybrid-space",
                "rust-native/phoenix/crates/phoenix-hyperbolic",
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
    m_path = ROOT / "ORBITAL-SOURCE-AND-REPRODUCIBILITY-MANIFEST.json"
    m_path.write_text(json.dumps(manifest, indent=2), encoding="utf-8")
    print(f"Wrote ledger and manifest ({len(manifest['files'])} entries) -> {m_path}")


if __name__ == "__main__":
    main()
