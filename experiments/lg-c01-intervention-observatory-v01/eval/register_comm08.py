"""Register Commission 08 attempts (a028..a033) via ORRÆNIX Workbench R02."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import register_attempt


def main() -> None:
    c08_res = ROOT / "results" / "commission08"
    specs = [
        {
            "campaign": "lg-c01",
            "run_slug": "c08-track-a1-coherent-liar",
            "attempt": "a028",
            "status": "completed",
            "title": "LG-C01 Commission 08 Track A1 Seams & Coherent Liar Repair (a028)",
            "summary_text": (
                "Track A1 PASSED. Integration gate 4/4 passed (TERRA-01 events, R2 firewall, EpistemicLedger ImaginationAsEvidenceError, "
                "HumbleThermalBelief safety block). Across 40 worlds/cell: 1_BOUNDARY_BASED and 2_INTERNAL_CONTRADICTION fail Coherent Liar "
                "(40/40 wrong, 40/40 falsely forced eq parses, 40/40 missed interior hazards); 3_PROVENANCE_AWARE abstains 40/40 with 0 wrong promotions; "
                "5_COST_AWARE_TARGETED_WITNESS gets 40/40 exact (cost 1.50 vs 2.00 anchored, 1.95 vs 4.00 on equal-endpoint interior hazard) and 40/40 "
                "CONSEQUENCE_KNOWN_PARSE_AMBIGUOUS on equiv parses. CPU=0.0625s (0.000017h <= 0.100h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c08_track_a1_receipt.json", str(c08_res / "c08_track_a1_receipt.json")),
                ("coherent_liar.py", str(ROOT / "velari" / "coherent_liar.py")),
                ("c08_inherited_records.json", str(ROOT / "manifests" / "c08_inherited_records.json")),
            ],
            "related_refs": ["research-run-lg-c01-c07-confirm-ch16-a027"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c08-track-a2-vesper-lg",
            "attempt": "a029",
            "status": "completed",
            "title": "LG-C01 Commission 08 Track A2 Integrated VESPER-LG Frozen Baseline (a029)",
            "summary_text": (
                "Track A2 PASSED. Assembled 6 surviving organs into VESPER-LG-v1.0-frozen (fingerprint=5f5b39f2f971d13a82eae416) and froze prior to Track B. "
                "7 multi-organ chronological scenarios x 40 worlds: VESPER_LG_FULL=0.9964 acc, 0 melts, 39176B persist, 5.022ms/ep; "
                "ablations degrade distinctly: ABL_NO_SPECTROMETER=0.8536, ABL_NO_HUMBLE_SAFETY suffers 1 thermal melt, ABL_NO_PROVENANCE=0.7107, "
                "ABL_MEMORYLESS_TEMPORAL=0.8571. CPU=7.0781s (0.001966h <= 0.350h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c08_track_a2_vesper_lg_receipt.json", str(c08_res / "c08_track_a2_vesper_lg_receipt.json")),
                ("vesper_lg.py", str(ROOT / "substrates" / "vesper" / "vesper_lg.py")),
            ],
            "related_refs": ["research-run-lg-c01-c08-track-a1-coherent-liar-a028"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c08-track-b1-symmetry-compass",
            "attempt": "a030",
            "status": "completed",
            "title": "LG-C01 Commission 08 Track B1 Symmetry Compass & Invariants (a030)",
            "summary_text": (
                "Track B1 Symmetry Compass PASSED. Implements V_t=(P_t, I_t, O_t) with 4 certificates separating PROVEN_IMPOSSIBLE_WITHIN_FAMILY, "
                "STATISTICAL_FAMILY_INADEQUACY, MISSING_OBSERVATIONAL_DISTINCTION (projected identity & hidden history), and INSUFFICIENT_SEARCH_BUDGET. "
                "INV_GF2_SUBGROUP_SPAN proves x^4 outside generators {1,2} without DFS. Noise-aware binomial threshold (4000 trials/cell, eta=0.05, alpha=0.01): "
                "n=128 holds valid_xor7 false exclusion at 0.0060 vs naive exact false exclusion rates (up to 0.835 at eta=0.20). "
                "Broken bijectivity proposes reset/clamp candidates resolved via R2 probes. CPU=0.3906s (0.000109h <= 0.150h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c08_track_b1_compass_receipt.json", str(c08_res / "c08_track_b1_compass_receipt.json")),
                ("symmetry_compass.py", str(ROOT / "substrates" / "vesper" / "symmetry_compass.py")),
            ],
            "related_refs": ["research-run-lg-c01-c08-track-a2-vesper-lg-a029"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c08-track-b2-fossil-bed",
            "attempt": "a031",
            "status": "completed",
            "title": "LG-C01 Commission 08 Track B2 64 KiB Fossil Bed & Refinement (a031)",
            "summary_text": (
                "Track B2 Bounded 64 KiB Fossil Bed PASSED. Counts headers+stratum tables+48B/slot metadata+UTF8 variable payloads strictly <= 65536B. "
                "Fixed real byte-growth streaming bias when 4-digit late records hit 100B vs 99B early slots. Under 80% noisy surprise saturation (N=3000): "
                "3_SURPRISE_ONLY_RESERVOIR (65424B, 608 ret) misses hidden parity split (split=False), while 5_MIXED_PROTECTED_STRATA_64KB (42559B, 382 ret) "
                "detects split=True and honestly classifies 2435 discarded records as HISTORICAL_DISTINCTION_LOST (0 fabricated). CPU=0.5156s (0.000143h <= 0.150h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c08_track_b2_fossil_bed_receipt.json", str(c08_res / "c08_track_b2_fossil_bed_receipt.json")),
                ("fossil_bed.py", str(ROOT / "substrates" / "vesper" / "fossil_bed.py")),
            ],
            "related_refs": ["research-run-lg-c01-c08-track-a2-vesper-lg-a029"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c08-track-b3-developmental-gain",
            "attempt": "a032",
            "status": "completed",
            "title": "LG-C01 Commission 08 Track B3 Acquired Concepts & Developmental Gain (a032)",
            "summary_text": (
                "Track B3 Developmental Gain PASSED. Reproduces exact 125-target BFS (frozen=93.0, append=118.944, prior=157.384; <=100: 70/52/22). "
                "Enforces 3-gate separation: Gate 2 catches Luz underdetermined A=id vs B=cond_toggle (4/4 train, 0/4 heldout -> PROVISIONAL_SPECULATIVE). "
                "Protected accounting (budget<=100): 2b_UNRESTRICTED_MACRO_PRIORITIZED loses 13/25 protected tasks (collapsing to 22/125 on p=0.05 shift), "
                "whereas 4_CONTEXTUAL_RECRUITMENT & 5_INDEXED_SPECTROMETER_CONCEPT solve 30/30 reusable (18.5/19.5 checks vs 78.0) with 0 protected losses (25/25). "
                "CPU=0.0156s (0.000004h <= 0.150h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c08_track_b3_developmental_gain_receipt.json", str(c08_res / "c08_track_b3_developmental_gain_receipt.json")),
                ("developmental_concepts.py", str(ROOT / "substrates" / "vesper" / "developmental_concepts.py")),
            ],
            "related_refs": ["research-run-lg-c01-c08-track-a2-vesper-lg-a029"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c08-confirm-ch18",
            "attempt": "a033",
            "status": "completed",
            "title": "LG-C01 Commission 08 Track D Confirmation, Ch. XVIII Parity & Report (a033)",
            "summary_text": (
                "Track D Fresh Confirmation PASSED + Report completed. 4/4 exact stdout parity on d:\\1Download\\looking_glass_ch18\\lg_ch18. "
                "All 10 Section 9 confirmation cells (seed_base=1899000, 40/cell) verified cleanly: coherent liar 40/40 vs 40/40 naive wrong; "
                "eq parses 40/40 preserved; noise-aware 1/40 vs naive 40/40; GF(2) subgroup 40/40; mixed 64KiB saturation 40/40 vs 40/40 surprise miss; "
                "0 fabricated historical labels; contextual gated 0 protected losses vs 28/40 unrestricted losses; 40/40 underdetermined provisional; "
                "40/40 frozen vs dev parity. Comm08 CPU=13.4218s (0.003728h <= 1.000h); Cumul=2.270647h (reserve=1.729353h >= 0.733081h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c08_confirmation_receipt.json", str(c08_res / "c08_confirmation_receipt.json")),
                ("LG-C01-COMMISSION-08-REPORT.md", str(ROOT / "reports" / "LG-C01-COMMISSION-08-REPORT.md")),
            ],
            "related_refs": [
                "research-run-lg-c01-c08-track-a1-coherent-liar-a028",
                "research-run-lg-c01-c08-track-a2-vesper-lg-a029",
                "research-run-lg-c01-c08-track-b1-symmetry-compass-a030",
                "research-run-lg-c01-c08-track-b2-fossil-bed-a031",
                "research-run-lg-c01-c08-track-b3-developmental-gain-a032",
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
