"""Register Commission 12 attempts (a056..a064) via ORRÆNIX Workbench R02."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import register_attempt


def main() -> None:
    c12_res = ROOT / "results" / "commission12"
    v4_dir = ROOT / "substrates" / "vesper" / "v4_experimental"
    rep_dir = ROOT / "reports"
    man_dir = ROOT / "manifests" / "commission12"

    specs = [
        {
            "campaign": "lg-c01",
            "run_slug": "c12-00-intake",
            "attempt": "a056",
            "status": "completed",
            "title": "LG-C01 Commission 12 C12-00 Intake, Custody & Pre-Probes (a056)",
            "summary_text": (
                "C12-00 PASSED. Pinned 5/5 Ch24-25 + GO NB revisions (digest_match=True), verified 17/17 frozen digests + v2 + v3 + 8/8 C11 receipts unchanged, "
                "all a056..a064 slots free, host RAM 9.63 GiB. Reproduced exp_ch25_vial_rabbit_and_semaphora_repro.py unchanged (hubness +0.631->-0.112; "
                "caught heat/cool +0.172 < 0.25); logged exp_ch24_palimpsest_honing.py honestly UNAVAILABLE_LOCALLY_NOT_TRANSFERRED. CPU=0.1094s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c12_00_intake_receipt.json", str(c12_res / "c12_00_intake_receipt.json")),
                ("C12-FROZEN-DIGESTS.json", str(man_dir / "C12-FROZEN-DIGESTS.json")),
                ("C12-PRE-REGISTRATION.json", str(man_dir / "C12-PRE-REGISTRATION.json")),
                ("exp_ch25_vial_rabbit_and_semaphora_stdout.txt", str(c12_res / "exp_ch25_vial_rabbit_and_semaphora_stdout.txt")),
            ],
            "related_refs": ["research-run-lg-c01-c11-07-blind-workshop-a055"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c12-01-phantasma",
            "attempt": "a057",
            "status": "completed",
            "title": "LG-C01 Commission 12 C12-01 The Crowded Choir PHANTASMA-00 & RPO (a057)",
            "summary_text": (
                "C12-01 PASSED. Zero wrong commitments across K=4..96 overload (uint4 K=48: 56/60, K=96: 21/60 honest abstain) and correlated sigma=2..0.03 clusters. "
                "Raw phase collapsed 0/100 at sigma=0.10, 0.03; Residual Prototype Orthogonalization (RPO) rescued to 100/100 with 0 wrong commits. "
                "Packed uint4 verified 512 B/vec (D=1024). CPU=4.8438s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c12_01_phantasma_receipt.json", str(c12_res / "c12_01_phantasma_receipt.json")),
                ("C12-PHANTASMA-CROWDING-ATLAS.json", str(c12_res / "C12-PHANTASMA-CROWDING-ATLAS.json")),
                ("phantasma00.py", str(v4_dir / "phantasma00.py")),
            ],
            "related_refs": ["research-run-lg-c01-c12-00-intake-a056"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c12-02-uint4-resonator",
            "attempt": "a058",
            "status": "completed",
            "title": "LG-C01 Commission 12 C12-02 Packed uint4 Resonator & Composite Gate (a058)",
            "summary_text": (
                "C12-02 PASSED. Enforces strict D/2 packed uint4 persistence (512 B/vec, 36864 B total codebook) with 16-entry int16 trig LUT Wake & atan2 Sleep. "
                "On 25 canceling-slot invalid composites, slot_only falsely converged 25/25 vs Mandatory Composite Gate 0/25 (0 wrong on valid K=1,3,12). CPU=7.9219s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c12_02_uint4_resonator_receipt.json", str(c12_res / "c12_02_uint4_resonator_receipt.json")),
                ("C12-UINT4-RESONATOR-AUDIT.json", str(c12_res / "C12-UINT4-RESONATOR-AUDIT.json")),
            ],
            "related_refs": ["research-run-lg-c01-c12-01-phantasma-a057"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c12-03-melting-dict",
            "attempt": "a059",
            "status": "completed",
            "title": "LG-C01 Commission 12 C12-03 Reversible Ontology & Factored Delayed Senses (a059)",
            "summary_text": (
                "C12-03 PASSED. Autonomous 3-category discovery (554 B); refcount blocks silent dissolution; split/dissolve marks all dependent LITHOS bridges "
                "REVERIFICATION_REQUIRED (0 silent corruptions); factored K_max<=4 delayed senses track 30 vs 59049 flat states & retract seal arctic_mammal->mechanical_gasket. "
                "CPU=0.0312s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c12_03_melting_dict_receipt.json", str(c12_res / "c12_03_melting_dict_receipt.json")),
                ("C12-MELTING-DICTIONARY-AUDIT.json", str(c12_res / "C12-MELTING-DICTIONARY-AUDIT.json")),
                ("melting_dict.py", str(v4_dir / "melting_dict.py")),
            ],
            "related_refs": ["research-run-lg-c01-c12-00-intake-a056"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c12-04-somnium",
            "attempt": "a060",
            "status": "completed",
            "title": "LG-C01 Commission 12 C12-04 SOMNIUM-00 CTW Pruning & Functor Locks (a060)",
            "summary_text": (
                "C12-04 PASSED. Finite-sample 6-ring depth-12 CTW (0 cone violations) grew to 4275 nodes (66441 B > 64 KiB, NLL 0.340959); MDL Sleep pruning shrank to 143 nodes "
                "(2272 B, reloaded NLL 0.356372). Functor Order Locks stamp PROVISIONAL_ORDER_SENSITIVE_FOLD & reject heat-before-open reversals (0 safety-reversing folds). CPU=5.3281s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c12_04_somnium_receipt.json", str(c12_res / "c12_04_somnium_receipt.json")),
                ("C12-SOMNIUM-CTW-AUDIT.json", str(c12_res / "C12-SOMNIUM-CTW-AUDIT.json")),
                ("somnium00.py", str(v4_dir / "somnium00.py")),
            ],
            "related_refs": ["research-run-lg-c01-c12-00-intake-a056"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c12-05-long-night",
            "attempt": "a061",
            "status": "completed",
            "title": "LG-C01 Commission 12 C12-05 The Long Night True OS-Process Severance (a061)",
            "summary_text": (
                "C12-05 PASSED. Life 1 PID 40152 wrote 6262 B SHA-256 archive <= 64 KiB & exited; 5 fresh PIDs [4384,37084,20908,8724,38568] ran Life 2 regimes: "
                "(1) Stable G_inherit=+220.0 (240-8-12); (2) Drifted PALIMPSEST_CONFLICT triggers clean reset (0.0 lag, 0 melts vs JW 294.0 negative transfer); "
                "(3) Indistinguishable equiv_A/B identical SHA-256 -> emits HISTORICAL_DISTINCTION_LOST => REACQUISITION_REQUIRED (0 fabricated). CPU=9.2362s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c12_05_long_night_receipt.json", str(c12_res / "c12_05_long_night_receipt.json")),
                ("C12-LONG-NIGHT-SEVERANCE-LEDGER.json", str(c12_res / "C12-LONG-NIGHT-SEVERANCE-LEDGER.json")),
                ("palimpsest00.py", str(v4_dir / "palimpsest00.py")),
            ],
            "related_refs": ["research-run-lg-c01-c12-04-somnium-a060"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c12-06-unwritten-dict",
            "attempt": "a062",
            "status": "completed",
            "title": "LG-C01 Commission 12 C12-06 The Unwritten Dictionary 5-Creature Ladder (a062)",
            "summary_text": (
                "C12-06 PASSED. 5-creature ablation on unsegmented stream: B_UNGOVERNED_HD melts 47/360 (47 wrong); A_CRISP over-fragments 178 cats (5 melts); "
                "C_CALIBRATED_HD prevents melts (0); D discovers 4 cats (2220 B, 0 melts); E_WAKE_SLEEP_PALIMPSEST discovers 4 cats + MDL motifs F1=0.80 inside 420 B. CPU=0.3438s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c12_06_unwritten_dict_receipt.json", str(c12_res / "c12_06_unwritten_dict_receipt.json")),
                ("C12-UNWRITTEN-DICTIONARY-LADDER.json", str(c12_res / "C12-UNWRITTEN-DICTIONARY-LADDER.json")),
            ],
            "related_refs": ["research-run-lg-c01-c12-05-long-night-a061"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c12-07-foreign-palimpsest",
            "attempt": "a063",
            "status": "completed",
            "title": "LG-C01 Commission 12 C12-07 Foreign Universe & PALIMPSEST-00 Audit (a063)",
            "summary_text": (
                "C12-07 PASSED. Foreign streams: tent NLL=0.65761, Z4 NLL=0.8695 vs 1.3863, multirate d2->d12 0.62264->0.51843. PALIMPSEST_CONFLICT catches 30/30 tissue "
                "disagreements (0 melts). 3-gen distinct-PID OS chain on chaotic logistic stream improves initial NLL 0.69315->0.55105->0.54088 in [736,811,812] B. CPU=2.3145s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c12_07_foreign_palimpsest_receipt.json", str(c12_res / "c12_07_foreign_palimpsest_receipt.json")),
                ("C12-FOREIGN-PALIMPSEST-AUDIT.json", str(c12_res / "C12-FOREIGN-PALIMPSEST-AUDIT.json")),
            ],
            "related_refs": ["research-run-lg-c01-c12-05-long-night-a061"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c12-08-semaphora-prebridge",
            "attempt": "a064",
            "status": "completed",
            "title": "LG-C01 Commission 12 C12-08 First Contact Pre-Bridge SEMAPHORA-00 (a064)",
            "summary_text": (
                "C12-08 PASSED. At matched 72192 B (V=141), IDF+centering cured PHANTASMA hubness (+0.2787->-0.0348), yet RANDOM_INDEXING (+0.2488) & PLAIN_PPMI (+0.1354) "
                "outperformed PHANTASMA_UINT4 (+0.1070) on lexical margin. Asymmetric SEMAPHORA (copper_flask<=vessel True, rev False) & antonyms pass. Doppelganger: Parrot melts 10/10 "
                "vs Grounded 0/20. Emitted C13 corpus audit & Two-Ledger Lexical spec. Charged C12 total=0.016807h (reserve=1.68601h). Qual=HOLD."
            ),
            "artifact_paths": [
                ("c12_08_semaphora_prebridge_receipt.json", str(c12_res / "c12_08_semaphora_prebridge_receipt.json")),
                ("C12-SEMAPHORA-PREBRIDGE-AUDIT.json", str(c12_res / "C12-SEMAPHORA-PREBRIDGE-AUDIT.json")),
                ("C12-RESOURCE-LEDGER.json", str(c12_res / "C12-RESOURCE-LEDGER.json")),
                ("semaphora00.py", str(v4_dir / "semaphora00.py")),
                ("LG-C01-COMMISSION-12-REPORT.md", str(rep_dir / "LG-C01-COMMISSION-12-REPORT.md")),
                ("C12-NEGATIVE-RESULTS.md", str(rep_dir / "C12-NEGATIVE-RESULTS.md")),
                ("C12-QUALIFICATION-BOUNDARY.md", str(rep_dir / "C12-QUALIFICATION-BOUNDARY.md")),
            ],
            "related_refs": ["research-run-lg-c01-c12-00-intake-a056"],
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
