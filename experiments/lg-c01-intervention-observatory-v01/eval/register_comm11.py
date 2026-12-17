"""Register Commission 11 attempts (a048..a055) via ORRÆNIX Workbench R02."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import register_attempt


def main() -> None:
    c11_res = ROOT / "results" / "commission11"
    v3_dir = ROOT / "substrates" / "vesper" / "v3_experimental"
    specs = [
        {
            "campaign": "lg-c01",
            "run_slug": "c11-00-intake",
            "attempt": "a048",
            "status": "completed",
            "title": "LG-C01 Commission 11 C11-00 Custody, Blade Repro & Pre-Registration (a048)",
            "summary_text": (
                "C11-00 PASSED. Pinned 3/3 Ch23 Notebook revisions, verified 17/17 frozen digests + v2 sha256 unchanged, audited C10 a046 seed separation "
                "(2107100 dev vs 2107950 confirm), executed exp_ch23_workshop_blade.py unchanged (reproducing rank=1 collapse & diagnosing root cause: "
                "rank_3..6 violate cone on 4000-step open-loop SVD, rank_2 < nll_margin=0.003). Host RAM 9.66 GiB >= 4 GiB. CPU=0.2812s. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c11_00_intake_receipt.json", str(c11_res / "c11_00_intake_receipt.json")),
                ("C11-PRE-REGISTRATION.json", str(ROOT / "manifests" / "commission11" / "C11-PRE-REGISTRATION.json")),
                ("C11-FROZEN-DIGESTS.json", str(ROOT / "manifests" / "commission11" / "C11-FROZEN-DIGESTS.json")),
            ],
            "related_refs": ["research-run-lg-c01-c10-08-cracked-terrarium-closeout-a047"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c11-01-spectral",
            "attempt": "a049",
            "status": "completed",
            "title": "LG-C01 Commission 11 C11-01 Autonomous Spectral Rank & Directional OOM (a049)",
            "summary_text": (
                "C11-01 PASSED. Exact 6-ring forward column OOM achieves TV=2.89e-15 < 1e-12 (vs 0.512 reversed row convention). Switch process discovers rank=2 "
                "autonomously without rank=k (0.631665 < Markov1 0.640653). IID stays rank=1; small-sample cone stress emits SPECTRAL_CONE_VIOLATION. Raw finite-sample "
                "cyclic 6-ring preserves honest COLLAPSED_TO_RANK1_AFTER_CONE_REJECTION across Weyl cand_ranks=[1..6]. CPU=6.4375s. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c11_01_spectral_receipt.json", str(c11_res / "c11_01_spectral_receipt.json")),
                ("C11-SPECTRAL-RANK-ATLAS.json", str(c11_res / "C11-SPECTRAL-RANK-ATLAS.json")),
                ("C11-CONE-VIOLATIONS.jsonl", str(c11_res / "C11-CONE-VIOLATIONS.jsonl")),
                ("spectral_oom.py", str(v3_dir / "spectral_oom.py")),
            ],
            "related_refs": ["research-run-lg-c01-c11-00-intake-a048"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c11-02-horizon-surface",
            "attempt": "a050",
            "status": "completed",
            "title": "LG-C01 Commission 11 C11-02 Horizon Rank Surface & Lag-5 Disguise (a050)",
            "summary_text": (
                "C11-02 PASSED. Reproduces exact lag-5 copy L=2 Hankel disguise (max_delta=0.000000 vs IID fair coin) and exact rank progression [1,1,2,8,32,32] "
                "for L=1..6 under strict RANK_BOUNDED_TO_SURFACE(p,q) contract. CPU=0.1875s. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c11_02_horizon_surface_receipt.json", str(c11_res / "c11_02_horizon_surface_receipt.json")),
                ("C11-HORIZON-RANK-SURFACE.json", str(c11_res / "C11-HORIZON-RANK-SURFACE.json")),
            ],
            "related_refs": ["research-run-lg-c01-c11-00-intake-a048"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c11-03-io-transfer",
            "attempt": "a051",
            "status": "completed",
            "title": "LG-C01 Commission 11 C11-03 Controlled IO Shadow & Policy Transfer (a051)",
            "summary_text": (
                "C11-03 PASSED. Separates pre-shift fitting (<8000) from frozen post-shift feedback evaluation [8000,12000). Aligned recovers (2,5,A) 24/24 (frozen "
                "transfer NLL 0.3248->0.3242), blind & 1-step-late fail 0/24 (0.6931), env shift breaks frozen (1.2068) vs separate online adapt (0.3246), "
                "const action logs PREDICTIVE_ONLY_NO_ACTION_SUPPORT (0/24 causal), triple-3-lag fails 0/24. CPU=6.5938s. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c11_03_io_transfer_receipt.json", str(c11_res / "c11_03_io_transfer_receipt.json")),
                ("C11-IO-POLICY-TRANSFER.json", str(c11_res / "C11-IO-POLICY-TRANSFER.json")),
            ],
            "related_refs": ["research-run-lg-c01-c11-00-intake-a048"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c11-04-parallax2",
            "attempt": "a052",
            "status": "completed",
            "title": "LG-C01 Commission 11 C11-04 Doubling-Shell PARALLAX-2 (a052)",
            "summary_text": (
                "C11-04 PASSED. Zero offline C(H,w) enumeration; covers 56/56 (1.0) at H=8, 499/560 (0.8911) at H=16 (61 uncovered), 1540/4960 (0.3105) at H=32. "
                "Confirm distant [2,3,15]: PARALLAX2 achieves 14/16 (post_feedback_nll=0.38956) vs FIXED8 0/16; 0/16 FPs on IID & beyond_29 (emits "
                "NO_STRUCTURE_FOUND_WITHIN_SCOPE); lifetime drift reopens 14/16. CPU=15.1719s (0.004214h <= 0.095h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c11_04_parallax2_receipt.json", str(c11_res / "c11_04_parallax2_receipt.json")),
                ("C11-PARALLAX-COVERAGE.json", str(c11_res / "C11-PARALLAX-COVERAGE.json")),
                ("c11_parallax2.py", str(v3_dir / "c11_parallax2.py")),
            ],
            "related_refs": ["research-run-lg-c01-c11-00-intake-a048"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c11-05-joint-memory",
            "attempt": "a053",
            "status": "completed",
            "title": "LG-C01 Commission 11 C11-05 Joint-Witness 64 KiB Memory & Oversize Census (a053)",
            "summary_text": (
                "C11-05 PASSED within 64 KiB cap (24922/65536B, tracemalloc HeapPeak=1006062B reported separately). 64B aligned 32-step bundles (256 slots, pi=0.130081) "
                "recover 256/256 distant witnesses (96.09% acc) vs 1/256 for individual R=256 points. 45 oversize giants audited with zero silent exclusion "
                "(sketch HT=579.0/579.0 exact, 9 hazards, TRUNCATED_DETAIL_UNRECOVERABLE). CPU=2.0000s. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c11_05_joint_memory_receipt.json", str(c11_res / "c11_05_joint_memory_receipt.json")),
                ("C11-JOINT-WITNESS-MEMORY-AUDIT.json", str(c11_res / "C11-JOINT-WITNESS-MEMORY-AUDIT.json")),
                ("c11_joint_memory.py", str(v3_dir / "c11_joint_memory.py")),
            ],
            "related_refs": ["research-run-lg-c01-c11-00-intake-a048"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c11-06-psrf",
            "attempt": "a054",
            "status": "completed",
            "title": "LG-C01 Commission 11 C11-06 Factored Local PSR-f & Residual Coupling (a054)",
            "summary_text": (
                "C11-06 PASSED. Keeps 6 independent entities at 12 local params vs 64 monolithic (1.70526 vs 2.51743 joint NLL), detects single (1,4) and dual "
                "(0,2)/(3,5) couplings blindly, blocks false merges on common-input U (false_merges_prevented=True), reverses decoupled pairs (MERGE->SPLIT), "
                "and honestly preserves triple-order interaction blindness. CPU=0.6875s. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c11_06_psrf_receipt.json", str(c11_res / "c11_06_psrf_receipt.json")),
                ("C11-PSRF-COUPLING-ATLAS.json", str(c11_res / "C11-PSRF-COUPLING-ATLAS.json")),
                ("c11_psr_f.py", str(v3_dir / "c11_psr_f.py")),
            ],
            "related_refs": ["research-run-lg-c01-c11-00-intake-a048"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c11-07-blind-workshop",
            "attempt": "a055",
            "status": "completed",
            "title": "LG-C01 Commission 11 C11-07 WORKSHOP-00 Blind Crucible & Closeout (a055)",
            "summary_text": (
                "C11-07 WORKSHOP-00 PASSED across all 9 comparators on disjoint blind suite (seed=2341000). VESPER-LG-v3-experimental achieves net_U=+0.2161 "
                "(masked_nll=0.4796, ent_nll=1.7266, beyond_fp=0/5, iid_fp=0/5, melts=0, <=24.9KiB) beating FIXED (-0.0035), RANDOM (+0.1137), NO_ADMIT (-0.0186), "
                "NO_EXPAND (+0.0057), and ABL_NO_FACTORED (+0.1954), while reporting honestly that online ABL_NO_JOINT_MEMORY avoids bundle mem penalty in-session (+0.2190). "
                "Comm11 CPU=40.9688s (0.011380h <= 0.550h); Cumul=2.297183h (reserve=1.702817h >= 1.164197h); 17/17 frozen + v2 unchanged. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c11_07_workshop_receipt.json", str(c11_res / "c11_07_workshop_receipt.json")),
                ("C11-BLIND-EVALUATION-MATRIX.json", str(c11_res / "C11-BLIND-EVALUATION-MATRIX.json")),
                ("C11-WORKSHOP-DEVELOPMENTAL-TRACES.jsonl", str(c11_res / "C11-WORKSHOP-DEVELOPMENTAL-TRACES.jsonl")),
                ("C11-RESOURCE-LEDGER.json", str(c11_res / "C11-RESOURCE-LEDGER.json")),
                ("LG-C01-COMMISSION-11-REPORT.md", str(ROOT / "reports" / "LG-C01-COMMISSION-11-REPORT.md")),
                ("C11-NEGATIVE-RESULTS.md", str(ROOT / "reports" / "C11-NEGATIVE-RESULTS.md")),
                ("C11-MATHEMATICAL-FOUNDATIONS.md", str(ROOT / "reports" / "C11-MATHEMATICAL-FOUNDATIONS.md")),
                ("C11-QUALIFICATION-BOUNDARY.md", str(ROOT / "reports" / "C11-QUALIFICATION-BOUNDARY.md")),
            ],
            "related_refs": [
                "research-run-lg-c01-c11-01-spectral-a049",
                "research-run-lg-c01-c11-04-parallax2-a052",
                "research-run-lg-c01-c11-05-joint-memory-a053",
                "research-run-lg-c01-c11-06-psrf-a054",
            ],
        },
    ]

    for sp in specs:
        rec = register_attempt(**sp)
        lib_data = rec.get("library_register", {}).get("data", {})
        print(
            f"{sp['attempt']} ({sp['run_slug']}): workbench_status={rec['workbench_status']} | "
            f"verified={lib_data.get('verified')} | commit={lib_data.get('commit_id')}"
        )


if __name__ == "__main__":
    main()
