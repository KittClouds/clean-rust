"""Register Commission 09 attempts (a034..a038) via ORRÆNIX Workbench R02."""

from __future__ import annotations

import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from manifests.workbench_helper import register_attempt


def main() -> None:
    c09_res = ROOT / "results" / "commission09"
    exp_br = ROOT / "substrates" / "vesper" / "experimental_bridges"
    specs = [
        {
            "campaign": "lg-c01",
            "run_slug": "c09-00-fossil-audit",
            "attempt": "a034",
            "status": "completed",
            "title": "LG-C01 Commission 09 Track C09-00 Fossil Bed Fairness Audit (a034)",
            "summary_text": (
                "C09-00 Fossil Bed Audit PASSED. Inspected substrates/vesper/fossil_bed.py (11481B, sha256 d219d0ba...). "
                "Exact perm3 (64,64,140 in 192B) inclusion {0.5013, 0.5100, 0.4453}; mixed_small_large frozen_mixed yields 0.4654 small vs 0.4000 large: "
                "proves NON_UNIFORM_SIZE_BIASED inclusion under variable-byte secondary eviction. Fixed-slot ref and SizeStratifiedReservoir isolate size groups; "
                "oversize payloads (>quota) cleanly rejected. Tracemalloc shows 41897B serialized budget uses 140040B peak Python heap (3.342x). "
                "CPU=5.7344s (0.001593h <= 0.050h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c09_00_fossil_audit_receipt.json", str(c09_res / "c09_00_fossil_audit_receipt.json")),
                ("c09_inherited_records.json", str(ROOT / "manifests" / "commission09" / "c09_inherited_records.json")),
                ("run_c09_00_fossil_audit.py", str(ROOT / "eval" / "run_c09_00_fossil_audit.py")),
            ],
            "related_refs": ["research-run-lg-c01-c08-track-b2-fossil-bed-a031"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c09-01-obstruction",
            "attempt": "a035",
            "status": "completed",
            "title": "LG-C01 Commission 09 Track C09-01 Obstruction & Conditioning Observatory (a035)",
            "summary_text": (
                "C09-01 Obstruction Observatory PASSED across 12 worlds + Ch.XX ambiguity + 400-trial self-normalization + R2 confirmation. "
                "Non-exclusive G0-G3 preserves UNRESOLVED_LATENT_VS_STRUCTURAL on h=xu vs 2xu, simultaneous fiber+dest flags, and DESIGN_RANK_DEFICIENT (rank=3) "
                "on axis-only & diagonal excitations. 12pt VarProj outperforms noisy 3pt ratios (a=0.95: 0.3150 vs 0.0075 within 20%; weak A=0.1: 0.3075 vs 0.0300). "
                "Confirm R2 transfer (30/arm): guarded arms 0 melts vs wrong bridge 14/30 melts. CPU=10.9844s (0.003051h <= 0.150h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c09_01_obstruction_receipt.json", str(c09_res / "c09_01_obstruction_receipt.json")),
                ("obstruction_observatory.py", str(exp_br / "obstruction_observatory.py")),
            ],
            "related_refs": ["research-run-lg-c01-c09-00-fossil-audit-a034"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c09-02-vesper-rec",
            "attempt": "a036",
            "status": "completed",
            "title": "LG-C01 Commission 09 Track C09-02 Developmental Interface Monoid VESPER-REC (a036)",
            "summary_text": (
                "C09-02 VESPER-REC PASSED in both dev & fresh confirmation (seed_base=1902100). Reproduces 10000/10000 path monoid assoc, "
                "5000/5000 deterministic assoc + 32-doubling fixed point, 80000/80000 deterministic state checks, and 8000/8000 Ch.XX relational state checks. "
                "Exposes context-blind cache bug vs 0 scoped errors, Phantom Melt (gamma o alpha spurious hazard vs exact M_w,H_w), Persistent-Latent Phantom Future, "
                "and hazard-aware CEGAR partition splitting trajectory [2,3,5,7,8]. CPU=1.6719s (0.000464h <= 0.150h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c09_02_vesper_rec_receipt.json", str(c09_res / "c09_02_vesper_rec_receipt.json")),
                ("vesper_rec.py", str(exp_br / "vesper_rec.py")),
            ],
            "related_refs": ["research-run-lg-c01-c09-01-obstruction-a035"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c09-03-cultural-ratchet",
            "attempt": "a037",
            "status": "completed",
            "title": "LG-C01 Commission 09 Track C09-03 Minimum-Cut Cultural Ratchet (a037)",
            "summary_text": (
                "C09-03 Cultural Ratchet PASSED across all 6 graph families & 6 policies. Two-C4+bridge: cycle-count heuristic stays trapped at edge_cut=1 "
                "while min-cut/weak-cut/lookahead lift to cut=2. Star4 b=1 confirms gain=0 greedy plateau across 3 min cuts. Shared-instrument K4: "
                "all 5 topology policies remain at prov_cut=1 despite edge_cut=3, whereas 6_PROVENANCE_AWARE_SELECTION adds independent anchor (1,3) lifting prov_cut->2. "
                "Thermal grounding (40 worlds): blind consensus suffers 40/40 melts vs 0/40 melts with local R2 guard. CPU=0.1875s (0.000052h <= 0.150h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c09_03_cultural_ratchet_receipt.json", str(c09_res / "c09_03_cultural_ratchet_receipt.json")),
                ("cultural_ratchet.py", str(exp_br / "cultural_ratchet.py")),
            ],
            "related_refs": ["research-run-lg-c01-c09-02-vesper-rec-a036"],
        },
        {
            "campaign": "lg-c01",
            "run_slug": "c09-04-epistemic-bridges",
            "attempt": "a038",
            "status": "completed",
            "title": "LG-C01 Commission 09 Track C09-04 Composed Epistemic Bridges VESPER-TR & Report (a038)",
            "summary_text": (
                "C09-04 VESPER-TR PASSED + Report completed. Typed first-class EpistemicBridge contracts reproduce all 648/648 exhaustive 4->3->2 kernel compositions, "
                "exact L2 MSE decomposition 2.0=0.25+1.75 (cross=0.0, fiber LB=0.5), contractive/neutral/expansive Lipschitz bounds, discontinuous barrier checks, "
                "and non-fabricated side-info recovery. Confirm R2 transfer (25/arm): 0 melts, valid bridge narrows C (3 vs 0 source-free), misleading catches 11/25, "
                "counterfeit rejects 25/25. Comm09 CPU=18.9688s (0.005269h <= 0.650h); Cumul=2.275916h (reserve=1.724084h >= 1.079353h). Qualification=HOLD."
            ),
            "artifact_paths": [
                ("c09_04_epistemic_bridges_receipt.json", str(c09_res / "c09_04_epistemic_bridges_receipt.json")),
                ("epistemic_bridge.py", str(exp_br / "epistemic_bridge.py")),
                ("LG-C01-COMMISSION-09-REPORT.md", str(ROOT / "reports" / "LG-C01-COMMISSION-09-REPORT.md")),
            ],
            "related_refs": [
                "research-run-lg-c01-c09-00-fossil-audit-a034",
                "research-run-lg-c01-c09-01-obstruction-a035",
                "research-run-lg-c01-c09-02-vesper-rec-a036",
                "research-run-lg-c01-c09-03-cultural-ratchet-a037",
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
