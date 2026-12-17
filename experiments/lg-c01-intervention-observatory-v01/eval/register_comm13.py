"""Register Commission 13 attempts (a065..a073) via ORRÆNIX Workbench R02."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import register_attempt


def main() -> None:
    c13_res = ROOT / "results" / "commission13"
    v5_dir = ROOT / "substrates" / "vesper" / "v5_contact"
    rep_dir = ROOT / "reports"
    man_dir = ROOT / "manifests" / "commission13"

    specs = [
        {
            "campaign": "lg-c01",
            "run_slug": "c13-00-intake",
            "attempt": "a065",
            "status": "completed",
            "title": "LG-C01 Commission 13 C13-00 Intake, Custody & Pre-Gate B Seal (a065)",
            "summary_text": (
                "C13-00 PASSED. Pinned 6/6 Ch26 + GO NB revisions (digest_match=True), verified 9/9 C12 receipts, 17/17 frozen digests, "
                "v2/v3/v4, and 25/25 PreGate-A checksums. Sealed C13-CORPUS-MANIFEST.json (534 PSF-2.0 stdlib files / 8033 docstrings + 1917 "
                "Book of Jubilees; emitted honest PREGATE_B_LITERATURE_UNSTAGED excluding copyrighted D:\\1Download). CPU=18.2188s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c13_00_intake_receipt.json", str(c13_res / "c13_00_intake_receipt.json")),
                ("C13-CORPUS-MANIFEST.json", str(c13_res / "C13-CORPUS-MANIFEST.json")),
                ("C13-FROZEN-DIGESTS.json", str(man_dir / "C13-FROZEN-DIGESTS.json")),
                ("C13-PRE-REGISTRATION.json", str(man_dir / "C13-PRE-REGISTRATION.json")),
            ],
            "related_refs": ["research-run-lg-c01-c12-08-semaphora-prebridge-a064"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c13-01-anamnesis",
            "attempt": "a066",
            "status": "completed",
            "title": "LG-C01 Commission 13 C13-01 ANAMNESIS-00 Blind Inventor & Interrogation (a066)",
            "summary_text": (
                "C13-01 PASSED. Unit-cost span DP ('aa'->'ba'=1 edit), UNIVERSAL grammar ANY_NON_ASCII fixes ORDERED collision on '\\t\\t\\t' vs '\\t\\t\\x85\\t', "
                "BASIC fails V=0. Counterfactual interrogation selects '\\xa0999', falsifying Zs and eliminating 1984 needless blocks on 3600 hinge matrix (0/0). CPU=7.6875s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c13_01_anamnesis_receipt.json", str(c13_res / "c13_01_anamnesis_receipt.json")),
                ("C13-ANAMNESIS-AUDIT.json", str(c13_res / "C13-ANAMNESIS-AUDIT.json")),
                ("anamnesis00.py", str(v5_dir / "anamnesis00.py")),
            ],
            "related_refs": ["research-run-lg-c01-c13-00-intake-a065"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c13-02-price-of-tomorrow",
            "attempt": "a067",
            "status": "completed",
            "title": "LG-C01 Commission 13 C13-02 Price of Tomorrow Under True Severance (a067)",
            "summary_text": (
                "C13-02 PASSED. Distinct OS PIDs 21260->12708 under equal 2816 B ceiling across structural/parity/rare/shuffled/no-signal/impossible worlds. "
                "Dreamer retains 0/24 n=1 rare singletons; Hybrid_RareQuota retains 24/24 & 100% struct coverage (2812.8 B). ImpFalse=0, no_sig_fp=0. CPU=19.4226s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c13_02_price_of_tomorrow_receipt.json", str(c13_res / "c13_02_price_of_tomorrow_receipt.json")),
                ("C13-PRICE-OF-TOMORROW-AUDIT.json", str(c13_res / "C13-PRICE-OF-TOMORROW-AUDIT.json")),
            ],
            "related_refs": ["research-run-lg-c01-c13-01-anamnesis-a066"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c13-03-shared-fault-compass",
            "attempt": "a068",
            "status": "completed",
            "title": "LG-C01 Commission 13 C13-03 Shared-Fault Witness Alphabet & Compass (a068)",
            "summary_text": (
                "C13-03 PASSED. Isolated 3-block channel corrects 18/18 (d_fault=3 > 2). Common upstream strip() fault collapses d_fault=1 <= 2e+s -> emits "
                "FAULT_DISTANCE_INSUFFICIENT => WITHHOLD_GUARANTEE; independent raw_len sensor restores s=1 erasure guarantee (d_fault=2). Kills 3/3 boundary Strangers. CPU=0.0s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c13_03_shared_fault_compass_receipt.json", str(c13_res / "c13_03_shared_fault_compass_receipt.json")),
                ("C13-SHARED-FAULT-COMPASS-AUDIT.json", str(c13_res / "C13-SHARED-FAULT-COMPASS-AUDIT.json")),
                ("shared_fault_compass.py", str(v5_dir / "shared_fault_compass.py")),
            ],
            "related_refs": ["research-run-lg-c01-c13-00-intake-a065"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c13-04-pyrlars-throne",
            "attempt": "a069",
            "status": "completed",
            "title": "LG-C01 Commission 13 C13-04 Pyrlar's Throne Sharded PHANTASMA-01 (a069)",
            "summary_text": (
                "C13-04 PASSED. 1024 role reversals: flat RI 1024/1024 collisions vs packed uint4 0/1024. Load=32 (25% noise): single-shard drops to 54/128 vs "
                "Sharded PHANTASMA-01 (K_max<=12 + exact ledger) 127/128 inside 18000 B <= 64 KiB (absFP=0/384; PosRI needs 135168 B float32). CPU=11.1094s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c13_04_pyrlars_throne_receipt.json", str(c13_res / "c13_04_pyrlars_throne_receipt.json")),
                ("C13-PYRLARS-THRONE-AUDIT.json", str(c13_res / "C13-PYRLARS-THRONE-AUDIT.json")),
                ("phantasma01.py", str(v5_dir / "phantasma01.py")),
            ],
            "related_refs": ["research-run-lg-c01-c13-00-intake-a065"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c13-05-semaphora-real-corpus",
            "attempt": "a070",
            "status": "completed",
            "title": "LG-C01 Commission 13 C13-05 Real-Corpus SEMAPHORA-01 & MELTING_DICT (a070)",
            "summary_text": (
                "C13-05 PASSED. V=6500 reopenable Lexical Store fits in 4585634 B (4.37 MiB <= 8 MiB) on stdlib+1917 train splits. Honest recall@1/5/20 = 2/10,3/10,3/10; "
                "graceful OOV miss + socketwise stem recovery, asymmetric tcp<=stream entailment, grounded encode/decode antonyms, delayed polysemy retraction. CPU=36.6094s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c13_05_semaphora_real_corpus_receipt.json", str(c13_res / "c13_05_semaphora_real_corpus_receipt.json")),
                ("C13-SEMAPHORA-REAL-CORPUS-AUDIT.json", str(c13_res / "C13-SEMAPHORA-REAL-CORPUS-AUDIT.json")),
                ("voice_echo00.py", str(v5_dir / "voice_echo00.py")),
            ],
            "related_refs": ["research-run-lg-c01-c13-00-intake-a065"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c13-06-bifocal-echo",
            "attempt": "a071",
            "status": "completed",
            "title": "LG-C01 Commission 13 C13-06 Bifocal Voice + ECHO-00 Internal Listener (a071)",
            "summary_text": (
                "C13-06 PASSED. ECHO-00 blocks 'A'+'\\u030A'->'Å' join mutation, solves 'US'/'us' recipient invariance & unified utterance/question selection: 0 unsupported "
                "assertions & 64/64 (100%) answerable coverage. Honest 32 KiB held-out bit-rate billing shows side-info overhead turns net gain negative (-0.391% stdlib, -0.913% 1917). CPU=29.3438s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c13_06_bifocal_echo_receipt.json", str(c13_res / "c13_06_bifocal_echo_receipt.json")),
                ("C13-BIFOCAL-ECHO-LEDGER.json", str(c13_res / "C13-BIFOCAL-ECHO-LEDGER.json")),
            ],
            "related_refs": ["research-run-lg-c01-c13-05-semaphora-real-corpus-a070"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c13-07-goal-shift-long-night",
            "attempt": "a072",
            "status": "completed",
            "title": "LG-C01 Commission 13 C13-07 Goal-Shift Long Night Severance (a072)",
            "summary_text": (
                "C13-07 PASSED. 3-PID OS severance [41776,25356,31548] across Archive->Repair->Speaker with F1->F2->F3 goal shifts inside 403 B Core <= 64 KiB. "
                "Positive priced transfer G_inherit=+20.0, 0 tombstone resurrections via constructive collision certificates, 6/6 exact on F1/F2/F3. CPU=1.0157s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c13_07_goal_shift_receipt.json", str(c13_res / "c13_07_goal_shift_receipt.json")),
                ("C13-GOAL-SHIFT-LONG-NIGHT.json", str(c13_res / "C13-GOAL-SHIFT-LONG-NIGHT.json")),
            ],
            "related_refs": ["research-run-lg-c01-c13-06-bifocal-echo-a071"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c13-08-audit-profiler",
            "attempt": "a073",
            "status": "completed",
            "title": "LG-C01 Commission 13 C13-08 Audit, Hotspot Profiler & Frozen Seal (a073)",
            "summary_text": (
                "C13-08 PASSED. Frozen digests post-run verify True across 17/17+v2+v3+v4. Two-Ledger Core=403B <= 64KiB & Lex=4.37MiB <= 8MiB. "
                "Hotspots: binary_ctw 54.84%, sharded_phantasma01 19.35%, anamnesis_dp 12.90%, lex_scan 12.90% (Rust 1.96 deferred). "
                "Total C13=0.076146h <= 0.350h; Cumul=2.390136h; Reserve=1.609864h. Qual=HOLD."
            ),
            "artifact_paths": [
                ("c13_08_audit_profiler_receipt.json", str(c13_res / "c13_08_audit_profiler_receipt.json")),
                ("C13-RESOURCE-LEDGER.json", str(c13_res / "C13-RESOURCE-LEDGER.json")),
                ("LG-C01-COMMISSION-13-REPORT.md", str(rep_dir / "LG-C01-COMMISSION-13-REPORT.md")),
                ("C13-NEGATIVE-RESULTS.md", str(rep_dir / "C13-NEGATIVE-RESULTS.md")),
                ("C13-QUALIFICATION-BOUNDARY.md", str(rep_dir / "C13-QUALIFICATION-BOUNDARY.md")),
            ],
            "related_refs": ["research-run-lg-c01-c13-00-intake-a065"],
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
