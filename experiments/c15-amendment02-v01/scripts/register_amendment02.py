"""Register Commission 15 Amendment 02 runs (a083..a085) via ORRÆNIX Workbench R02 (website-agent.json only)."""
from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(r"c:\code land\clean-rust\experiments\lg-c01-intervention-observatory-v01")
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import register_attempt

C15 = Path(r"c:\code land\clean-rust\experiments\c15-amendment02-v01")
V04 = Path(r"c:\code land\clean-rust\experiments\omega-book-v04\run-15a-v04-a001")


def main() -> None:
    specs = [
        {
            "campaign": "lg-c01",
            "run_slug": "c15-gate0-reconcile",
            "attempt": "a083",
            "status": "completed",
            "title": "LG-C01 Commission 15 Amendment 02 Gate 0 Ledger Reconcile (a083)",
            "summary_text": (
                "GATE0_GREEN. Reconciled pre-amendment C15 upper-bound CPU across 15A-v02 (15.78125s), 15A-v03-a001 (0.34375s), "
                "15A-v03-a002 (6.15625s), 15B-ext main guard (350.0s conservative bound), and continuation (13.0s) = 385.28125s (0.107023h). "
                "Reserve before Amendment 02 = 1.461256h (0.381903h unprotected headroom > 0.105h). Custody baseline hashed 2,674 files. CPU=2.7812s. Qual=HOLD."
            ),
            "artifact_paths": [
                ("C15-RESOURCE-LEDGER-RECONCILED-V01.json", str(C15 / "results" / "C15-RESOURCE-LEDGER-RECONCILED-V01.json")),
                ("CUSTODY-BASELINE-V01.json", str(C15 / "results" / "CUSTODY-BASELINE-V01.json")),
            ],
            "related_refs": ["research-run-lg-c01-c14-08-audit-profiler-a082"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c15-15a-v04",
            "attempt": "a084",
            "status": "completed",
            "title": "LG-C01 Commission 15 Amendment 02 Track A Omega Book v04 G16 Seal (a084)",
            "summary_text": (
                "PASS_15A_V04_PRESEAL. Read-only diag on v03's 55 runs >=16 words showed 54/55 had max_df>=3. Blind pre-split G16 clustering "
                "assigned 28 components (0 quarantined; 14 dev/14 confirm; 48/52 items) on pass 1 with 0 family/G16 crossings, 0 duplicates, "
                "0 cross-split 8..16-grams, dev LexicalStore8MiB 4,078,769 B <= 8 MiB. CPU=3.0781s (+0.734s diag). 15B-omega stays HOLD. Qual=HOLD."
            ),
            "artifact_paths": [
                ("15A-V04-DIAG-V03-RUNS-V01.json", str(C15 / "results" / "15A-V04-DIAG-V03-RUNS-V01.json")),
                ("15A-V04-PRESEAL-RECEIPT-V01.json", str(V04 / "15A-V04-PRESEAL-RECEIPT-V01.json")),
                ("SPLIT-LOCK-V04.json", str(V04 / "SPLIT-LOCK-V04.json")),
                ("G16-INDEPENDENT-VERIFICATION-V01.json", str(V04 / "results" / "G16-INDEPENDENT-VERIFICATION-V01.json")),
            ],
            "related_refs": ["research-run-lg-c01-c15-gate0-reconcile-a083"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c15-15b-rs",
            "attempt": "a085",
            "status": "completed",
            "title": "LG-C01 Commission 15 Amendment 02 Track B arc_hybrid_rs & Closeout (a085)",
            "summary_text": (
                "15B-rs completed within cap: 190-LOC Rust arc_hybrid_rs passed P50 & P300 exact parity (failed collision draft preserved). "
                "10-epoch UD fit (126.766s CPU): Gold UAS/LAS 0.6649/0.6382 (EWT dev), 0.6573/0.6296 (EWT test); Raw-text lower bounds 0.4518/0.4077 (EWT dev); "
                "A1/A2/B cage 10000/10000 (3/n=0.0003); FraCaS 9/14 (7.6% cov); MED 76/79 (6.6% cov, 0/2 downward); WSC273 5/10 (3.7% cov); SuffixFST 0.4243/0.4153; "
                "SyntaxGym 3304/3304 & Marvin 3000/3000 cov only; Luz 10-seam unavailable. 2674/2674 custody preserved. A02 total 184.4062s (0.051224h <= 0.110h); "
                "Cumul 2.589968h; Reserve 1.410032h. Qual=HOLD."
            ),
            "artifact_paths": [
                ("lib.rs", str(C15 / "arc_hybrid_rs" / "src" / "lib.rs")),
                ("15B-RS-PARITY-A001.json", str(C15 / "results" / "15B-RS-PARITY-A001.json")),
                ("15B-RS-RESULTS-A001.json", str(C15 / "results" / "15B-RS-RESULTS-A001.json")),
                ("15B-RS-MORPHOLOGY-A001.json", str(C15 / "results" / "15B-RS-MORPHOLOGY-A001.json")),
                ("C15-AMENDMENT-02-FINAL-LEDGER-V01.json", str(C15 / "results" / "C15-AMENDMENT-02-FINAL-LEDGER-V01.json")),
                ("15B-RS-NEGATIVE-RESULTS.md", str(C15 / "reports" / "15B-RS-NEGATIVE-RESULTS.md")),
                ("C15-AMENDMENT-02-CLOSEOUT-REPORT.md", str(C15 / "reports" / "C15-AMENDMENT-02-CLOSEOUT-REPORT.md")),
            ],
            "related_refs": ["research-run-lg-c01-c15-gate0-reconcile-a083"],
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
