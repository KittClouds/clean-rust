"""Register Commission 07 attempts (a024..a027) via ORRÆNIX Workbench R02."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import register_attempt


def main() -> None:
    c07_res = ROOT / "results" / "commission07"
    specs = [
        {
            "campaign": "lg-c01",
            "run_slug": "c07-v5r1-consensus",
            "attempt": "a024",
            "status": "completed",
            "title": "LG-C01 Commission 07 Track A V5-R1 Consensus Repair (a024)",
            "summary_text": (
                "Track A V5-R1 Provenance-Aware Consensus Repair PASSED across 7 populations (40 worlds each). "
                "Firewalls 3/3 PASSED (imagined blocked from EpistemicLedger, 8x restated cascade kept at 0.9000 vs "
                "0.99999998 naive, 0 false lexical mutations). Reproduces 40/40 shared-delusion naive 0.0 vs "
                "provenance-only 1.0 abstention vs provenance+calibrated R2 anchor 1.0 external acc (0.0001 Brier). "
                "Also clears delayed obs (1.0), shared sensor fault (1.0), and uncalibrated anchor ambiguity. "
                "CPU=0.1562s (0.000043h <= 0.150h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c07_v5_r1_consensus_receipt.json", str(c07_res / "c07_v5_r1_consensus_receipt.json")),
                ("vinculum_r1.py", str(ROOT / "velari" / "vinculum_r1.py")),
                ("c07_inherited_records.json", str(ROOT / "manifests" / "c07_inherited_records.json")),
            ],
            "related_refs": ["research-run-lg-c01-c06-confirm-ch15-a023"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c07-spectrometer",
            "attempt": "a025",
            "status": "completed",
            "title": "LG-C01 Commission 07 Track B Chamber 03 Semantic Spectrometer (a025)",
            "summary_text": (
                "Track B Chamber 03 Semantic Spectrometer PASSED across N=256, 1024, 4096 (both 16-bit synthetic rare twins "
                "and actual VESPER parity/macro archives). Absent targets (64/scale): unvalidated greedy hits 64/64 premature-singleton "
                "false matches vs 0/64 when separated validation runs. Bit cost comparison (N=4096 VESPER): 3_INDEXED_FINGERPRINT "
                "uses 668.0 bit inspections vs 155,911.4 for 6_GOAL_DIRECTED_WITNESS. Paraphrases, homographs, restricted probes, "
                "and stale fingerprint updates all verified. Lexical match suffers 37/40 false matches at N=4096. "
                "CPU=4.7812s (0.001328h <= 0.300h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c07_spectrometer_receipt.json", str(c07_res / "c07_spectrometer_receipt.json")),
                ("spectrometer.py", str(ROOT / "substrates" / "vesper" / "spectrometer.py")),
            ],
            "related_refs": ["research-run-lg-c01-c07-v5r1-consensus-a024"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c07-open-lexicon",
            "attempt": "a026",
            "status": "completed",
            "title": "LG-C01 Commission 07 Track C Chamber 05 Open Lexicon (a026)",
            "summary_text": (
                "Track C Chamber 05 Open Lexicon PASSED Stages C1-C4. C1 (40 worlds x 20 evals): mixed admissible DP achieves "
                "0 wrong across n=4/16/64 (524 exact / 276 UNRESOLVED at n=16 vs fixed-window 0.5675); prefix-free 800/800 at n=16/64. "
                "C2 (1,143 ambiguous): outcome_gain 856/1143 at b=2 (1.5958 Qs) beating parse_balanced (822) & random (347); "
                "adversarial misleading boundaries cause 263/300 wrong without external outcome check (preserved negative limit). "
                "C3: 40/40 synonym, 40/40 composite HOLD. C4: 40/40 MODEL_INADEQUATE_EMPTY_CANDIDATES (0 silent wrong). "
                "CPU=0.8750s (0.000243h <= 0.300h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c07_open_lexicon_receipt.json", str(c07_res / "c07_open_lexicon_receipt.json")),
                ("open_lexicon.py", str(ROOT / "velari" / "open_lexicon.py")),
            ],
            "related_refs": ["research-run-lg-c01-c07-spectrometer-a025"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c07-confirm-ch16",
            "attempt": "a027",
            "status": "completed",
            "title": "LG-C01 Commission 07 Track D Confirmation, Shared Selector & Report (a027)",
            "summary_text": (
                "Track D Confirmation PASSED + Commission 07 report completed. Exact stdout parity 4/4 on d:\\1Download\\looking_glass_ch16\\lg_ch16. "
                "Shared witness selector (60 worlds): consequence cost-normalized resolves 1.000 at 1.000 cost vs 10.467 candidate-balanced. "
                "Frozen 7 Section 8 conditions (40 worlds/cell): dup 0.90 vs 0.99999998; sensor 40/40 abstain / 40/40 R2 anchor; "
                "absent 0/40 FP vs 40/40 unvalidated; rare twins 40/40 vs 0/40 fixed8; ambig seg 40/40 UNRES -> 40/40 on 1 Q; "
                "unknown op 40/40 inadequate; incorrect clarification 40/40 steered wrong (negative boundary preserved). "
                "Comm07 CPU=6.2499s (0.001736h <= 0.850h); Cumulative=2.266919h (reserve=1.733081h >= 0.884817h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c07_confirmation_receipt.json", str(c07_res / "c07_confirmation_receipt.json")),
                ("witness_selector.py", str(ROOT / "velari" / "witness_selector.py")),
                ("LG-C01-COMMISSION-07-REPORT.md", str(ROOT / "reports" / "LG-C01-COMMISSION-07-REPORT.md")),
            ],
            "related_refs": [
                "research-run-lg-c01-c07-v5r1-consensus-a024",
                "research-run-lg-c01-c07-spectrometer-a025",
                "research-run-lg-c01-c07-open-lexicon-a026",
            ],
        },
    ]

    for sp in specs:
        rec = register_attempt(**sp)
        lib_data = rec.get("library_register", {}).get("data", {})
        print(
            f"{sp['attempt']} ({sp['run_slug']}): workbench_status={rec['workbench_status']} | "
            f"verified={lib_data.get('verified')} | commit={lib_data.get('commit_id')} | "
            f"records={[r.get('key', {}).get('local_id') for r in lib_data.get('records', [])]}"
        )


if __name__ == "__main__":
    main()
