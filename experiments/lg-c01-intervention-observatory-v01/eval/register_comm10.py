"""Register Commission 10 attempts (a039..a047) via ORRÆNIX Workbench R02."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import register_attempt


def main() -> None:
    c10_res = ROOT / "results" / "commission10"
    exp_br = ROOT / "substrates" / "vesper" / "experimental_bridges"
    specs = [
        {
            "campaign": "lg-c01",
            "run_slug": "c10-00-preflight",
            "attempt": "a039",
            "status": "completed",
            "title": "LG-C01 Commission 10 C10-00 Preflight & Frozen Digests (a039)",
            "summary_text": (
                "C10-00 Preflight PASSED. Verified 7/7 Ch19-22 Notebook revisions (exact readback sha256 match), pinned 17 frozen artifact "
                "digests (verified unchanged post-Commission 10), replayed VESPER-LG-v1.0-frozen smoke cleanly, confirmed a039 free, and passed "
                "host preflight (9.52 GiB free >= 4 GiB). CPU=0.0156s. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c10_00_preflight_receipt.json", str(c10_res / "c10_00_preflight_receipt.json")),
                ("C10-PRE-REGISTRATION.json", str(ROOT / "manifests" / "commission10" / "C10-PRE-REGISTRATION.json")),
                ("C10-FROZEN-DIGESTS.json", str(ROOT / "manifests" / "commission10" / "C10-FROZEN-DIGESTS.json")),
            ],
            "related_refs": ["research-run-lg-c01-c09-04-epistemic-bridges-a038"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c10-01-witness-compass",
            "attempt": "a040",
            "status": "completed",
            "title": "LG-C01 Commission 10 C10-01 ARIADNE Witness Compass (a040)",
            "summary_text": (
                "C10-01 PASSED across W0..W6 & dev/confirm mixed XOR+nuisance pools. Reproduces Pyrlar nuisance trap: W0, W1, W3_FIXED_WEIGHT_EC2 pick "
                "nuisance_z (0.00 acc, -0.10 net val), myopic W2 stalls at 0 (0.00 acc), while W4_NUISANCE_QUOTIENTED_EC2, W5_BOUNDED_LOOKAHEAD, "
                "and W6_HYBRID_CONSEQUENCE solve 1.00 with 0 nuisance picks (+0.3645/+0.3575 net val). Safe indistinguishable control preserves uncertainty. CPU=0.1250s. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c10_01_witness_compass_receipt.json", str(c10_res / "c10_01_witness_compass_receipt.json")),
                ("C10-WITNESS-ATLAS.json", str(c10_res / "C10-WITNESS-ATLAS.json")),
                ("c10_witness_compass.py", str(exp_br / "c10_witness_compass.py")),
            ],
            "related_refs": ["research-run-lg-c01-c10-00-preflight-a039"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c10-02-refutation",
            "attempt": "a041",
            "status": "completed",
            "title": "LG-C01 Commission 10 C10-02 Open-Family Refutation & Regularity Guard (a041)",
            "summary_text": (
                "C10-02 PASSED across 8 negative controls x 5 matched strategies. Reproduces Kitt Regularity Guard: assumed_L_g=0.5000 vs "
                "observed_L_g_lower_bound=14.640646 -> REGULARITY_ASSUMPTION_VIOLATED. Routine corners & leverage score 0.000 on planted interior bump "
                "and out-of-basis sine, whereas 4_GEOMETRIC_COVERAGE & 5_HYBRID_LEVERAGE_COVERAGE detect 1.000 with 0.000 valid-bridge FPs. CPU=0.8750s. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c10_02_refutation_receipt.json", str(c10_res / "c10_02_refutation_receipt.json")),
                ("C10-BRIDGE-OBSTRUCTIONS.json", str(c10_res / "C10-BRIDGE-OBSTRUCTIONS.json")),
            ],
            "related_refs": ["research-run-lg-c01-c10-00-preflight-a039"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c10-03-intrinsic-clock",
            "attempt": "a042",
            "status": "completed",
            "title": "LG-C01 Commission 10 C10-03 Intrinsic Clock Observatory (a042)",
            "summary_text": (
                "C10-03 PASSED. Reproduces matched-horizon uniform vs geometric CRLB at T=11,60,80 (0.5501 vs 0.5842; 0.0586 vs 0.0637; 0.0499 vs 0.0543). "
                "Separates obs count, elapsed time, & intervention cost: adaptive horizon extension lifts slow clock within20 from 0.32->0.97 (T=45s), "
                "while safe two-level excitation (cost=5.0) lifts weak near-equilibrium A=0.1 from 0.27->0.93. CPU=25.9219s (0.007201h <= 0.060h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c10_03_intrinsic_clock_receipt.json", str(c10_res / "c10_03_intrinsic_clock_receipt.json")),
                ("run_c10_03_intrinsic_clock.py", str(ROOT / "eval" / "run_c10_03_intrinsic_clock.py")),
            ],
            "related_refs": ["research-run-lg-c01-c10-00-preflight-a039"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c10-04-cultural-portfolios",
            "attempt": "a043",
            "status": "completed",
            "title": "LG-C01 Commission 10 C10-04 VINCULUM Cultural Portfolios (a043)",
            "summary_text": (
                "C10-04 PASSED. Smooth-cut potential over bounded vulnerable-cut ledger escapes Star4 b=1 plateau (3.339 vs raw_gain=0), matches exact "
                "Two-C4+bridge oracle cut=2 inspecting 16 cuts vs 126, blocks shared-sensor echo inflation, and scales to n=24 vertices inspecting 24 cuts "
                "instead of 2^23-1=8,388,607 partitions. CPU=0.0781s. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c10_04_cultural_portfolios_receipt.json", str(c10_res / "c10_04_cultural_portfolios_receipt.json")),
                ("c10_cultural_portfolios.py", str(exp_br / "c10_cultural_portfolios.py")),
            ],
            "related_refs": ["research-run-lg-c01-c10-00-preflight-a039"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c10-05-developmental-archive",
            "attempt": "a044",
            "status": "completed",
            "title": "LG-C01 Commission 10 C10-05 Three-Bank 64 KiB Developmental Archive (a044)",
            "summary_text": (
                "C10-05 PASSED within exact 64 KiB cap (39322/65536B). Contractual Bank admits 147 obligations before CAPACITY_SATURATED_REFUSE_NEW_OBLIGATION, "
                "enforcing active_bridge_refcount + authorized retirement. Statistical fixed-slot strata achieve unbiased HT estimate (899.60 vs 899.75 true, "
                "bias=-0.1463), exact underfilled stratum, & log 5 oversize zero-inclusion items. Developmental buffer stamped NON_STATISTICAL_DEVELOPMENTAL. CPU=6.0625s. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c10_05_developmental_archive_receipt.json", str(c10_res / "c10_05_developmental_archive_receipt.json")),
                ("C10-MEMORY-AUDIT.json", str(c10_res / "C10-MEMORY-AUDIT.json")),
                ("c10_developmental_archive.py", str(exp_br / "c10_developmental_archive.py")),
            ],
            "related_refs": ["research-run-lg-c01-c10-00-preflight-a039"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c10-06-prisma00",
            "attempt": "a045",
            "status": "completed",
            "title": "LG-C01 Commission 10 C10-06 PRISMA-00 Distinguishability Algebra (a045)",
            "summary_text": (
                "C10-06 PRISMA-00 PASSED. Part A verifies ker(q,r)=ker q & ker r and XOR factorization. Part B verifies simplex Blackwell garbling "
                "(QA->QA_garbled residual=0.0, dropping Task1 0.9500->0.8317) and reproduces QA vs QB incomparability (residual=0.45, inverted Task1/Task2 accuracies). "
                "Part C computes V(R|Q)=+0.4232 (net +0.2732) across N=8..64 compactly without Bell-number lattices. CPU=0.3438s. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c10_06_prisma_receipt.json", str(c10_res / "c10_06_prisma_receipt.json")),
                ("c10_prisma00.py", str(exp_br / "c10_prisma00.py")),
                ("C10-PRISMA-MATHEMATICS.md", str(ROOT / "reports" / "C10-PRISMA-MATHEMATICS.md")),
            ],
            "related_refs": ["research-run-lg-c01-c10-00-preflight-a039"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c10-07-vesper-lg-v2-camp2",
            "attempt": "a046",
            "status": "completed",
            "title": "LG-C01 Commission 10 Camp II VESPER-LG-v2-experimental Integration (a046)",
            "summary_text": (
                "Camp II C10-07 PASSED. Built VESPER-LG-v2-experimental integrating W6 Compass, RegularityGuard, 3-Bank 64 KiB Archive, & PRISMA-00. "
                "Zero regression vs VESPER-LG-v1.0-frozen (0/40 confirm melts, 40/40 delusion/safety ok). Confirm 8-step integrated episode: FULL=1.00 (0 melts) "
                "while every single-organ ablation (NO_COMPASS, NO_REG_GUARD, NO_THREE_BANK, NO_PRISMA) & pairwise drops to 0.00. CPU=1.8906s. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c10_07_integration_receipt.json", str(c10_res / "c10_07_integration_receipt.json")),
                ("C10-INTEGRATION-MATRIX.json", str(c10_res / "C10-INTEGRATION-MATRIX.json")),
                ("vesper_lg_v2.py", str(ROOT / "substrates" / "vesper" / "vesper_lg_v2.py")),
            ],
            "related_refs": [
                "research-run-lg-c01-c10-01-witness-compass-a040",
                "research-run-lg-c01-c10-02-refutation-a041",
                "research-run-lg-c01-c10-05-developmental-archive-a044",
                "research-run-lg-c01-c10-06-prisma00-a045",
            ],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c10-08-cracked-terrarium-closeout",
            "attempt": "a047",
            "status": "completed",
            "title": "LG-C01 Commission 10 Camp III Cracked Terrarium & Deliverables Closeout (a047)",
            "summary_text": (
                "Camp III C10-08 PASSED + All 12 deliverables verified. Across 4 untidy districts (25/each, 175 JSONL traces covering all 8 evidential origin labels): "
                "I Unseg Lang 25/25 (0 false cert, 25/25 ambig held); II Drifting 0 melts, 25/25 recal, 25/25 bump caught; III Partial Civ 25/25, 25/25 honest erasure; "
                "IV Unfamiliar Comp 25/25 faster (21.0 vs 84.8 checks). Comm10 CPU=35.5937s (0.009887h <= 0.640h); Cumul=2.285803h (reserve=1.714197h >= 1.079353h); "
                "17/17 frozen digests unchanged. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c10_08_cracked_terrarium_receipt.json", str(c10_res / "c10_08_cracked_terrarium_receipt.json")),
                ("C10-DEVELOPMENTAL-TRACES.jsonl", str(c10_res / "C10-DEVELOPMENTAL-TRACES.jsonl")),
                ("C10-RESOURCE-LEDGER.json", str(c10_res / "C10-RESOURCE-LEDGER.json")),
                ("LG-C01-COMMISSION-10-REPORT.md", str(ROOT / "reports" / "LG-C01-COMMISSION-10-REPORT.md")),
                ("C10-NEGATIVE-RESULTS.md", str(ROOT / "reports" / "C10-NEGATIVE-RESULTS.md")),
                ("C10-QUALIFICATION-BOUNDARY.md", str(ROOT / "reports" / "C10-QUALIFICATION-BOUNDARY.md")),
            ],
            "related_refs": ["research-run-lg-c01-c10-07-vesper-lg-v2-camp2-a046"],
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
