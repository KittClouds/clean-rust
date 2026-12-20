"""Register Commission 06 attempts (a020..a023) via ORRÆNIX Workbench R02."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import register_attempt


def main() -> None:
    c06_res = ROOT / "results" / "commission06"
    specs = [
        {
            "campaign": "lg-c01",
            "run_slug": "c06-seam-repairs",
            "attempt": "a020",
            "status": "partial",
            "title": "LG-C01 Commission 06 Track A V0/V2 Seam Repairs (a020)",
            "summary_text": (
                "Track A V0/V2 Seam Repairs HOLD_PARTIAL (honest binomial tail preserved). "
                "V0 (B=160, 30 worlds): 1_PASSIVE=0.4167 uncond / 0.00 rare hit, 2_RANDOM=0.1000 / 0.1667 rare, "
                "3_TARGETED_QUESTIONING=1.0000 uncond / 1.0000 rare hit. V2 replay (n=8): forced_err dropped 8->0 "
                "(80/80 abstained). V2 calibrated (n=16, 45% noise): 80/80 resolvable, forced_err 7->1 (79/80 abstained). "
                "Unknown=30/30 abstain, misspec=30/30 abstain, burst=0 FP. FAIL-001 (2.41s) billed. "
                "CPU=11.3281s (0.003147h <= 0.100h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c06_track_a_seam_repairs.json", str(c06_res / "c06_track_a_seam_repairs.json")),
                ("c06_failure_ledger.json", str(c06_res / "c06_failure_ledger.json")),
                ("velari_r1.py", str(ROOT / "velari" / "velari_r1.py")),
            ],
            "related_refs": ["research-run-lg-c01-velari-v3-analogy-a019"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "velari-v4-gen",
            "attempt": "a021",
            "status": "completed",
            "title": "LG-C01 Commission 06 Track B VELARI V4 Generative Projection (a021)",
            "summary_text": (
                "Track B V4 Generative Projection PASSED across 20 worlds (160 utterances, 7 categories + unseen roles). "
                "Blind speaker->independent blind listener: semantic_reconstruction_acc=0.9812 (vs supervised 1.0000), "
                "evidential_status_fidelity=1.0000, grammatical_validity_rate=1.0000, unseen_composition_acc=1.0000, "
                "mean_tokens=5.62, firewall_all_worlds_preserved=true (0 mutations, 0 empirical ledger leaks). "
                "CPU=1.0625s (0.000295h <= 0.200h), RSS=0.0354GiB. Qualification=HOLD."
            ),
            "artifact_paths": [
                ("velari_v4_generation_receipt.json", str(c06_res / "velari_v4_generation_receipt.json")),
                ("velari_v4_traces.jsonl", str(c06_res / "velari_v4_traces.jsonl")),
                ("velari_gen.py", str(ROOT / "velari" / "velari_gen.py")),
            ],
            "related_refs": ["research-run-lg-c01-c06-seam-repairs-a020"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "velari-v5-vinculum",
            "attempt": "a022",
            "status": "completed",
            "title": "LG-C01 Commission 06 Track C V5 VINCULUM Pragmatic Dialogue (a022)",
            "summary_text": (
                "Track C V5 VINCULUM PASSED across 1,050 split-info TERRA-01 episodes (6 strategies x 7 scenarios x 25 worlds). "
                "Results (task / align / melts / tok): 1_FULL=0.6286 / 0.7143 / 0 / 5.00; 2_DIRECT=0.7886 / 0.7143 / 10 / 1.00; "
                "3_OPTIMISTIC=0.6286 / 0.3029 / 0 / 2.00; 4_POSSIBILITY=0.7143 / 0.7143 / 0 / 3.00; "
                "5_GROUNDED_CLARIFY=0.9771 / 0.9714 / 0 / 5.14 (150 Qs); 6_ADAPTIVE=0.9600 / 0.9600 / 0 / 4.57 (75 Qs). "
                "Independent HumbleThermalBelief shield intact. CPU=1.4062s (0.000391h <= 0.350h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("velari_v5_vinculum_receipt.json", str(c06_res / "velari_v5_vinculum_receipt.json")),
                ("velari_v5_traces.jsonl", str(c06_res / "velari_v5_traces.jsonl")),
                ("vinculum.py", str(ROOT / "velari" / "vinculum.py")),
            ],
            "related_refs": ["research-run-lg-c01-velari-v4-gen-a021"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c06-confirm-ch15",
            "attempt": "a023",
            "status": "completed",
            "title": "LG-C01 Commission 06 Track D Confirmation, Ch. XV Controls & Closeout Report (a023)",
            "summary_text": (
                "Track D Independent Confirmation PASSED + Commission 06 closeout report completed. "
                "Reproduced Luz Ch. XV seed 1506 (4-bit optimistic 16/64 correct 48 wrong, binomial eta=0.45 n=128..2048 -> 0 wrong) "
                "and evaluated 7 frozen Section 8 confirmation conditions (40 worlds each): rare targeted 40/40 vs passive 0/40; "
                "eta=0.40 abstain 40/40 (0 tail); misleading lucky comm 23/40 task vs 0/40 align; unmodeled inversion 40/40 wrong "
                "despite 100% agreement; adaptive 1.00 @ 3.0/5.0/2.0 tok. Comm06 CPU=21.1874s (0.005886h <= 0.750h); "
                "Cumulative LG-C01=2.265183h (reserve=1.734817h >= 0.990703h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c06_confirmation_receipt.json", str(c06_res / "c06_confirmation_receipt.json")),
                ("LG-C01-COMMISSION-06-REPORT.md", str(ROOT / "reports" / "LG-C01-COMMISSION-06-REPORT.md")),
            ],
            "related_refs": [
                "research-run-lg-c01-c06-seam-repairs-a020",
                "research-run-lg-c01-velari-v4-gen-a021",
                "research-run-lg-c01-velari-v5-vinculum-a022",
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
