"""Register Commission 04 Track B attempts (a010..a013) via ORRÆNIX Workbench R02."""

from __future__ import annotations

import json
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import register_attempt


def main() -> None:
    specs = [
        {
            "campaign": "lg-c01",
            "run_slug": "c03-00-metrology",
            "attempt": "a010",
            "title": "LG-C01 C03-00 Shared R2 Metrology & Frozen Duel Manifest (a010)",
            "summary_text": (
                "C03-00 shared scientific instrument & frozen duel manifest PASSED. "
                "Verified strict R2 firewall, zero truth leakage in PublicThermalConstraints, "
                "and deterministic TERRA-01 replay. Frozen manifest SHA-256: "
                "a0e354fcba859c318084712f0a9a55d550a32c4e9a3383cb60439e030cc260c8. "
                "CPU=0.0312s (0.000009h <= 0.100h), RSS=0.0341GiB. Authority=proposed, qualification=HOLD."
            ),
            "artifact_paths": [
                ("c03_00_metrology_receipt.json", str(ROOT / "results" / "commission04" / "c03_00_metrology_receipt.json")),
                ("c03_00_frozen_manifest.json", str(ROOT / "results" / "commission04" / "c03_00_frozen_manifest.json")),
                ("shared_interface.py", str(ROOT / "substrates" / "shared_interface.py")),
            ],
            "related_refs": ["research-run-lg-c01-c02-03-r1-a009"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c03-01-vesper01",
            "attempt": "a011",
            "title": "LG-C01 C03-01 VESPER-01 Relational Substrate Qualification (a011)",
            "summary_text": (
                "C03-01 VESPER-01 PASSED (EIDOLON/NEXUS/LITHOS separation, role-reversal invariance, "
                "reversible tx rollback, causal scar surgical retraction preserving LITHOS_fac_0_1, "
                "competing-hypothesis abstention, isolated imagine_transaction). Shifted-law accuracy: "
                "vesper01=1.000 vs fixed_graph_ref=0.595, oracle_ceiling=1.000. Retained bytes=16160. "
                "CPU=0.0156s (0.000004h <= 0.250h), RSS=0.0342GiB. Authority=proposed, qualification=HOLD."
            ),
            "artifact_paths": [
                ("c03_01_vesper_receipt.json", str(ROOT / "results" / "commission04" / "c03_01_vesper_receipt.json")),
                ("vesper01.py", str(ROOT / "substrates" / "vesper" / "vesper01.py")),
            ],
            "related_refs": ["research-run-lg-c01-c03-00-metrology-a010"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c03-02-chladni02",
            "attempt": "a012",
            "title": "LG-C01 C03-02 CHLADNI-02 Wave Substrate Qualification & Ablation (a012)",
            "summary_text": (
                "C03-02 CHLADNI-02 PASSED all 9 PDE metrology checks (undamped energy drift 0.000209, "
                "damped decay, unstable CFL=1.131 preserved as UNSTABLE_BLOWUP, refinement 32->64->128 "
                "convergence, finite light-cone, sponge boundary, linear superposition vs beta=0.8 mixing, "
                "velocity-inclusive exact restore). Preserved Run 1 failure LG-C01-C04-FAIL-002 (2.75s CPU). "
                "2-way parity ablation: frozen_coupling=1.000 (kappa_norm=0.0) vs local_adaptive_coupling=0.950 "
                "(kappa_norm=0.200368, 180 updates, 0 blowups). Cumulative CPU=23.6094s (0.006558h <= 0.250h), "
                "RSS=0.0373GiB. Authority=proposed, qualification=HOLD."
            ),
            "artifact_paths": [
                ("c03_02_chladni_receipt.json", str(ROOT / "results" / "commission04" / "c03_02_chladni_receipt.json")),
                ("c03_02_failure_ledger.json", str(ROOT / "results" / "commission04" / "c03_02_failure_ledger.json")),
                ("chladni02.py", str(ROOT / "substrates" / "chladni" / "chladni02.py")),
            ],
            "related_refs": ["research-run-lg-c01-c03-00-metrology-a010"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c03-03-duel",
            "attempt": "a013",
            "title": "LG-C01 C03-03 Matched Duel & Commission 04 Closeout Report (a013)",
            "summary_text": (
                "C03-03 Matched Duel COMPLETED across all 5 frozen arenas (120 trials/arm, horizons [1,2,4,6]) "
                "plus Commission 04 closeout report. Summary: VESPER-01 led 1_archivist (1.000 vs 0.3667 CHLADNI), "
                "2_entangled_foxes (5/5 resolved at 1.000, 15/20 honest UNRESOLVED_AMBIGUOUS, 0 false discoveries "
                "vs CHLADNI 0.5047 chance), 3_causal_scar (1.000 vs CHLADNI 0.5167), and 5_overconfident_imagination "
                "(0.9000 coverage, 0 false-safe melts vs POINT_POSTERIOR 0.6417 and CHLADNI_WAVE_ROLLOUT 0.0500 / 13 melts). "
                "CHLADNI-02_SEQUENTIAL led 4_silent_witness (0.9000 bit retention vs VESPER 0.5000/abst=1.0 and "
                "MEMORYLESS 0.4667/10 melts). Preserved FAIL-003 (14.0s) and FAIL-004 (122.03s). "
                "C03-03 CPU=322.4062s (0.089557h <= 0.300h); Track B CPU=0.096128h <= 0.900h; "
                "Comm04 CPU=0.161569h <= 1.050h; Cumulative LG-C01=2.200109h (reserve=1.799891h). "
                "Authority=proposed, qualification=HOLD."
            ),
            "artifact_paths": [
                ("c03_03_duel_summary.json", str(ROOT / "results" / "commission04" / "c03_03_duel_summary.json")),
                ("c03_03_duel_trials.jsonl", str(ROOT / "results" / "commission04" / "c03_03_duel_trials.jsonl")),
                ("c03_03_failure_ledger.json", str(ROOT / "results" / "commission04" / "c03_03_failure_ledger.json")),
                ("LG-C01-COMMISSION-04-REPORT.md", str(ROOT / "reports" / "LG-C01-COMMISSION-04-REPORT.md")),
            ],
            "related_refs": [
                "research-run-lg-c01-c03-00-metrology-a010",
                "research-run-lg-c01-c03-01-vesper01-a011",
                "research-run-lg-c01-c03-02-chladni02-a012",
            ],
        },
    ]

    for sp in specs:
        rec = register_attempt(status="completed", **sp)
        lib_data = rec.get("library_register", {}).get("data", {})
        print(
            f"{sp['attempt']} ({sp['run_slug']}): workbench_status={rec['workbench_status']} | "
            f"verified={lib_data.get('verified')} | commit={lib_data.get('commit')} | "
            f"records={[r.get('key', {}).get('local_id') for r in lib_data.get('records', [])]}"
        )


if __name__ == "__main__":
    main()
