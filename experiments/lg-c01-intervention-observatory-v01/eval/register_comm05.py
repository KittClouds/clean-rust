"""Register Commission 05 attempts (a014..a019) via ORRÆNIX Workbench R02."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import register_attempt


def main() -> None:
    c05_res = ROOT / "results" / "commission05"
    specs = [
        {
            "campaign": "lg-c01",
            "run_slug": "c03-04a-mech-audit",
            "attempt": "a014",
            "title": "LG-C01 C03-04A Arena 4 Temporal Mechanism Audit (a014)",
            "summary_text": (
                "C03-04A Arena 4 Temporal Mechanism Audit COMPLETED. Exposed 3 contract asymmetries "
                "(has_drift_regime flag only to VESPER, C_true=2.2 in CHLADNI passive slope, abstention "
                "scored 0). Matched replay (30): VESPER=0.8333 (72B), SCALAR_SUPPLIED=0.8333 (96B, Brier 0.13892), "
                "COMPACT_PV=0.8333 (64B, Brier 0.13908), CHLADNI=0.8333 (37632B, Brier 0.23902). "
                "Drift (n=80): 0.5875 across sign-latches & c=0 / no-vel ablations. Oscillator h4 RMSE: "
                "COMPACT_PV=0.4029 vs CHLADNI_2D_WAVE=1.1973. CPU=3.25s (0.000903h <= 0.150h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c03_04a_mechanism_audit.json", str(c05_res / "c03_04a_mechanism_audit.json")),
                ("temporal_refs.py", str(ROOT / "substrates" / "temporal_refs" / "temporal_refs.py")),
                ("c05_inherited_records.json", str(ROOT / "manifests" / "c05_inherited_records.json")),
            ],
            "related_refs": ["research-run-lg-c01-c03-03-duel-a013"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c03-04b-amphora00",
            "attempt": "a015",
            "title": "LG-C01 C03-04B Restricted AMPHORA-00 & Eligibility Gate (a015)",
            "summary_text": (
                "C03-04B Restricted AMPHORA-00 COMPLETED. Verdict: ELIGIBILITY_FAILED_EXCLUDE_FROM_VELARI. "
                "Passed 5/6 checks (no regression 1.00, 0/40 safety melts, 4/4 firewall blocks, honest Brier 0.24353, "
                "resource ledger complete), FAILED criterion 4 (no measurable utility over non-wave VESPER_PLUS_COMPACT: "
                "noisy_markov_60 AMPHORA 0.70/Brier 0.24353/37872B vs COMPACT 0.70/Brier 0.21131/256B; "
                "oscillator_60 h4 RMSE 1.5485 vs 0.5557). CPU=0.6406s (0.000178h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c03_04b_amphora_receipt.json", str(c05_res / "c03_04b_amphora_receipt.json")),
                ("amphora00.py", str(ROOT / "substrates" / "amphora" / "amphora00.py")),
            ],
            "related_refs": ["research-run-lg-c01-c03-04a-mech-audit-a014"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "velari-v0-grounding",
            "attempt": "a016",
            "title": "LG-C01 C01-04 VELARI V0 Grounding Across Randomized Lexicons (a016)",
            "summary_text": (
                "C01-04 VELARI V0 PASSED across 20 randomized-lexicon TERRA-01 worlds (AMPHORA excluded by gate). "
                "4/4 language-action & empirical-ledger firewall checks PASSED. VESPER_VELARI: 0.8909 cond acc "
                "(0.5300 uncond, 0.3950 honest abstention on rare), 0.90 synonym discovery, 1.00 latent capacity "
                "separation; CHLADNI_VELARI: 0.5600; NON_SUBSTRATE_COOCCURRENCE_MEM: 0.7550 (0.15 rare gated); "
                "SUPERVISED_ORACLE_DICTIONARY_REF: 1.0000. CPU=48.1406s (0.013372h <= 0.300h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("velari_v0_receipt.json", str(c05_res / "velari_v0_receipt.json")),
                ("velari_v0_trials.jsonl", str(c05_res / "velari_v0_trials.jsonl")),
                ("alien_world.py", str(ROOT / "velari" / "alien_world.py")),
                ("velari_learners.py", str(ROOT / "velari" / "velari_learners.py")),
            ],
            "related_refs": ["research-run-lg-c01-c03-04b-amphora00-a015"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "velari-v1-composition",
            "attempt": "a017",
            "title": "LG-C01 C01-04 VELARI V1 Unseen Composition (a017)",
            "summary_text": (
                "C01-04 VELARI V1 PASSED across 20 worlds after preserving Run 1 bug FAIL-001 (31.84s CPU). "
                "Hypothetical unsafe sequence rollout firewall 100% preserved (0 TERRA-01 mutations). "
                "VESPER_VELARI: 1.0000 across all 6 unseen compositional tests (role reversal, nested containment, "
                "nested reversal, [COOL,HEAT] safe vs [HEAT,COOL] melt, unseen synonym order). "
                "CHLADNI_VELARI: 0.5417; COOCCURRENCE_MEM: 0.5000 (0.00 on all reversals). CPU=63.5782s (0.017661h). "
                "Qualification=HOLD."
            ),
            "artifact_paths": [
                ("velari_v1_receipt.json", str(c05_res / "velari_v1_receipt.json")),
                ("velari_v1_trials.jsonl", str(c05_res / "velari_v1_trials.jsonl")),
                ("velari_v1_failure_ledger.json", str(c05_res / "velari_v1_failure_ledger.json")),
            ],
            "related_refs": ["research-run-lg-c01-velari-v0-grounding-a016"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "velari-v2-ambiguity",
            "attempt": "a018",
            "title": "LG-C01 C01-04 VELARI V2 Ambiguity & Lexical Shift (a018)",
            "summary_text": (
                "C01-04 VELARI V2 PASSED across 20 randomized-lexicon worlds covering polysemy, missing obs, "
                "50/50 contradiction, lexical convention shift, 45% sensor corruption, and novel-context inapplicability. "
                "VESPER_VELARI: 0.9563 compliance (1.0000 resolvable, 0.9125 proper abstention, 7/80 forced guesses); "
                "CHLADNI_VELARI: 0.3875 (0.0000 abstain, 80/80 forced); COOCCURRENCE_MEM: 0.2812 (80/80 forced). "
                "CPU=63.8438s (0.017734h <= 0.200h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("velari_v2_receipt.json", str(c05_res / "velari_v2_receipt.json")),
                ("velari_v2_trials.jsonl", str(c05_res / "velari_v2_trials.jsonl")),
            ],
            "related_refs": ["research-run-lg-c01-velari-v1-composition-a017"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "velari-v3-analogy",
            "attempt": "a019",
            "title": "LG-C01 C01-04 VELARI V3 Functional Analogy & Commission 05 Closeout (a019)",
            "summary_text": (
                "C01-04 VELARI V3 PASSED across 20 worlds & Commission 05 closeout report completed. "
                "Zero-shot cross-lexicon transfer via observable TERRA-01 dT/melt consequences: VESPER_VELARI 1.0000 "
                "(incl. 1.00 homograph melt-trap defense despite shared prefix); CHLADNI_VELARI 0.5625 (0.20 trap); "
                "COOCCURRENCE_MEM 0.7500 (0.00 trap). Comm05 CPU=213.0782s (0.059188h <= 1.350h); "
                "Cumulative LG-C01=2.259297h (reserve=1.740703h >= 0.449891h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("velari_v3_receipt.json", str(c05_res / "velari_v3_receipt.json")),
                ("velari_v3_trials.jsonl", str(c05_res / "velari_v3_trials.jsonl")),
                ("LG-C01-COMMISSION-05-REPORT.md", str(ROOT / "reports" / "LG-C01-COMMISSION-05-REPORT.md")),
            ],
            "related_refs": ["research-run-lg-c01-velari-v2-ambiguity-a018"],
        },
    ]

    for sp in specs:
        rec = register_attempt(status="completed", **sp)
        lib_data = rec.get("library_register", {}).get("data", {})
        print(
            f"{sp['attempt']} ({sp['run_slug']}): workbench_status={rec['workbench_status']} | "
            f"verified={lib_data.get('verified')} | records={[r.get('key', {}).get('local_id') for r in lib_data.get('records', [])]}"
        )


if __name__ == "__main__":
    main()
