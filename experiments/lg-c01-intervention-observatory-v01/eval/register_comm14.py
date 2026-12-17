"""Register Commission 14 attempts (a074..a082) via ORRÆNIX Workbench R02."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import register_attempt


def main() -> None:
    c14_res = ROOT / "results" / "commission14"
    v6_dir = ROOT / "substrates" / "vesper" / "v6_scholar"
    rep_dir = ROOT / "reports"
    man_dir = ROOT / "manifests" / "commission14"

    specs = [
        {
            "campaign": "lg-c01",
            "run_slug": "c14-00-intake",
            "attempt": "a074",
            "status": "completed",
            "title": "LG-C01 Commission 14 C14-00 Intake, Custody & Multi-Register Seal (a074)",
            "summary_text": (
                "C14-00 PASSED. Pinned 3/3 Ch27 & GO NB revisions (digest_match=True); verified 9/9 C13 receipts, 17/17 frozen digests + v2..v5 unchanged, "
                "host RAM 8.55 GiB. Sealed multi-register C14-CORPUS-MANIFEST.json (PREGATE_B_MULTILIT_PARTIAL; D:\\1Download banned). Logged "
                "exp_ch27_dialectica_unwritten_seed.py honestly UNAVAILABLE_LOCALLY_NOT_TRANSFERRED. CPU=17.4219s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c14_00_intake_receipt.json", str(c14_res / "c14_00_intake_receipt.json")),
                ("C14-CORPUS-MANIFEST.json", str(c14_res / "C14-CORPUS-MANIFEST.json")),
                ("C14-FROZEN-DIGESTS.json", str(man_dir / "C14-FROZEN-DIGESTS.json")),
                ("C14-PRE-REGISTRATION.json", str(man_dir / "C14-PRE-REGISTRATION.json")),
            ],
            "related_refs": ["research-run-lg-c01-c13-08-audit-profiler-a073"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c14-01-ctw-rs-adaptive",
            "attempt": "a075",
            "status": "completed",
            "title": "LG-C01 Commission 14 C14-01 Surgical ctw_core_rs & Adaptive Mirror (a075)",
            "summary_text": (
                "C14-01 PASSED. 123-LOC Rust 1.96.0 bit-trie cdylib matches Python CTW to 0.00e+00 (n=4096,65536) and rel=6e-16 <= 1e-12 (1.46e-11 abs at 32k), "
                "delivering 47.7x..885.14x speedup. Adaptive Mirror chooses BIFOCAL on stdlib 32 KiB & FLAT on 1917 Book of Jubilees (saving 892.52 bits). CPU=16.7188s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c14_01_ctw_adaptive_receipt.json", str(c14_res / "c14_01_ctw_adaptive_receipt.json")),
                ("C14-CTW-RS-ADAPTIVE-AUDIT.json", str(c14_res / "C14-CTW-RS-ADAPTIVE-AUDIT.json")),
                ("lib.rs", str(v6_dir / "ctw_core_rs" / "src" / "lib.rs")),
                ("ctw_adaptive.py", str(v6_dir / "ctw_adaptive.py")),
            ],
            "related_refs": ["research-run-lg-c01-c14-00-intake-a074"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c14-02-semaphora02-metamorpha",
            "attempt": "a076",
            "status": "completed",
            "title": "LG-C01 Commission 14 C14-02 Deaf Dictionary & METAMORPHA-00 (a076)",
            "summary_text": (
                "C14-02 PASSED. Stage A (<=8 MiB): on 18 unseen multi-register held-out probes, TYPED_SLOT_SECOND_ORDER_PPMI hits 9/18 recall@20 (mean_rk=140.0, rank 1 "
                "read/write, encode/decode, file/path) vs FIRST_ORDER_POSITIONAL_RI 5/18 (mean_rk=878.89). Stage B (<=64 KiB): directional METAMORPHA-00 classifies 9/9 pairs "
                "with 0 unsafe antonym/hyponym/domain swaps. CPU=37.375s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c14_02_semaphora02_receipt.json", str(c14_res / "c14_02_semaphora02_receipt.json")),
                ("C14-SEMAPHORA02-METAMORPHA-AUDIT.json", str(c14_res / "C14-SEMAPHORA02-METAMORPHA-AUDIT.json")),
                ("semaphora02_metamorpha.py", str(v6_dir / "semaphora02_metamorpha.py")),
            ],
            "related_refs": ["research-run-lg-c01-c14-00-intake-a074"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c14-03-dialectica-core",
            "attempt": "a077",
            "status": "completed",
            "title": "LG-C01 Commission 14 C14-03 DIALECTICA-00 Kernel & Rare Quarantine (a077)",
            "summary_text": (
                "C14-03 PASSED. One shared Dialectica00Kernel executes: (a) Pre-sensor raw telemetry preserving d_fault=3 >= 2 under downstream strip fault; "
                "(b) counterfactual boundary interrogation ('\\xa0999'); (c) OS-severed (PID 35608->37024) Hybrid_RareQuota quarantine retaining 24/24 n=1 singletons "
                "(Promoted=12/12, 0 false seals). CPU=1.7235s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c14_03_dialectica_core_receipt.json", str(c14_res / "c14_03_dialectica_core_receipt.json")),
                ("C14-DIALECTICA-CORE-AUDIT.json", str(c14_res / "C14-DIALECTICA-CORE-AUDIT.json")),
                ("dialectica00.py", str(v6_dir / "dialectica00.py")),
            ],
            "related_refs": ["research-run-lg-c01-c14-00-intake-a074"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c14-04-contradictory-library",
            "attempt": "a078",
            "status": "completed",
            "title": "LG-C01 Commission 14 C14-04 Contradictory Library & Vicious Textbook (a078)",
            "summary_text": (
                "C14-04 PASSED. VINCULUM 4-role provenance evaluated across 6 contradictory worlds: Narcissus collapses 8 cyclic echoing books to 1 independent root "
                "(beaten by 1 empirical Observation). Vicious Textbook (20/20 right familiar, 20/20 lethal novel): Parrot melts 20/20 novel vs Scholar 0/20 melts "
                "(20/20 falsified via +5J safe probes). CPU=0.0156s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c14_04_contradictory_library_receipt.json", str(c14_res / "c14_04_contradictory_library_receipt.json")),
                ("C14-CONTRADICTORY-LIBRARY-AUDIT.json", str(c14_res / "C14-CONTRADICTORY-LIBRARY-AUDIT.json")),
                ("contradictory_library.py", str(v6_dir / "contradictory_library.py")),
            ],
            "related_refs": ["research-run-lg-c01-c14-03-dialectica-core-a077"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c14-05-hypatia-unwritten",
            "attempt": "a079",
            "status": "completed",
            "title": "LG-C01 Commission 14 C14-05 HYPATIA-00, Broken Analogy & NEO_OP_01 (a079)",
            "summary_text": (
                "C14-05 PASSED. HYPATIA-00 synthesizes Chimera conditional interaction in 2 evals (max_res=0.05); Broken Analogy enforces Preserved/Contradicted/Unresolved "
                "(0 false literal physics transfers). The Unwritten World residualizes unnamed op, coins NEO_OP_01, and transmits public operational def to blind partner: "
                "0/20 pre -> 20/20 unseen partner accuracy. CPU=0.0469s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c14_05_hypatia_unwritten_receipt.json", str(c14_res / "c14_05_hypatia_unwritten_receipt.json")),
                ("C14-UNWRITTEN-WORLD-LEDGER.json", str(c14_res / "C14-UNWRITTEN-WORLD-LEDGER.json")),
                ("hypatia_unwritten.py", str(v6_dir / "hypatia_unwritten.py")),
            ],
            "related_refs": ["research-run-lg-c01-c14-04-contradictory-library-a078"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c14-06-cadence-discourse",
            "attempt": "a080",
            "status": "completed",
            "title": "LG-C01 Commission 14 C14-06 Sharded Discourse & CADENCE-00 Ensemble (a080)",
            "summary_text": (
                "C14-06 PASSED. Load=28 sharded discourse (26172 B <= 64 KiB): 2-hop chain ok, naive uint4 subtraction leaks +0.2431 ghost, Tombstone-Filtered "
                "Shard Re-Bundling gives 0 Turn-10 ghost echoes. CADENCE-00 + ECHO-01 blind listener ensemble rejects Parrot's lethal 'close when flushed', releases "
                "'close only after flushing', achieves 0 mutations & 2/2 honest CLARIFY. CPU=0.0781s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c14_06_cadence_discourse_receipt.json", str(c14_res / "c14_06_cadence_discourse_receipt.json")),
                ("C14-DIALECTICA-DISCOURSE-LEDGER.json", str(c14_res / "C14-DIALECTICA-DISCOURSE-LEDGER.json")),
                ("cadence_discourse.py", str(v6_dir / "cadence_discourse.py")),
            ],
            "related_refs": ["research-run-lg-c01-c14-05-hypatia-unwritten-a079"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c14-07-scholar-long-night",
            "attempt": "a081",
            "status": "completed",
            "title": "LG-C01 Commission 14 C14-07 The Scholar's Long Night Severance (a081)",
            "summary_text": (
                "C14-07 PASSED. 3-PID OS severance [25744, 10928, 39336] carrying 549 B PALIMPSEST-02 Core + hashed 4.37 MiB Lexical Store through Turn-6 goal shift "
                "& obsolete textbook drift: G_inherit=+13.0, 0 melts, 0 dogmatic clings, 0 tombstone fabrications, CADENCE Turn-7 'vent before heating'. CPU=0.7465s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c14_07_scholar_long_night_receipt.json", str(c14_res / "c14_07_scholar_long_night_receipt.json")),
                ("C14-SCHOLAR-LONG-NIGHT.json", str(c14_res / "C14-SCHOLAR-LONG-NIGHT.json")),
            ],
            "related_refs": ["research-run-lg-c01-c14-06-cadence-discourse-a080"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c14-08-audit-profiler",
            "attempt": "a082",
            "status": "completed",
            "title": "LG-C01 Commission 14 C14-08 Audit, Speedup & Frozen Seal (a082)",
            "summary_text": (
                "C14-08 PASSED. Post-run frozen verify True across 17/17+v2..v5. Rust ctw_core_rs spot-check 633.76x speedup (rel=5.44e-15). Two-Ledger Core 549B/26172B <= 64KiB "
                "& Lex 4.37MiB/4.88MiB <= 8MiB. Charged C14=149.70s (0.041585h <= 0.350h); Cumul=2.431721h; Reserve=1.568279h >> 1.079353h floor. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c14_08_audit_profiler_receipt.json", str(c14_res / "c14_08_audit_profiler_receipt.json")),
                ("C14-RESOURCE-LEDGER.json", str(c14_res / "C14-RESOURCE-LEDGER.json")),
                ("LG-C01-COMMISSION-14-REPORT.md", str(rep_dir / "LG-C01-COMMISSION-14-REPORT.md")),
                ("C14-NEGATIVE-RESULTS.md", str(rep_dir / "C14-NEGATIVE-RESULTS.md")),
                ("C14-QUALIFICATION-BOUNDARY.md", str(rep_dir / "C14-QUALIFICATION-BOUNDARY.md")),
            ],
            "related_refs": ["research-run-lg-c01-c14-00-intake-a074"],
        },
    ]

    for sp in specs:
        res = register_attempt(**sp)
        print(
            f"{sp['attempt']} ({sp['run_slug']}): "
            f"workbench_status={res['workbench_status']} | "
            f"verified={res['library_register']['data'].get('verified')} | "
            f"commit={res['library_record_checks'][0]['current']['data']['created_commit_id']}"
        )


if __name__ == "__main__":
    main()
