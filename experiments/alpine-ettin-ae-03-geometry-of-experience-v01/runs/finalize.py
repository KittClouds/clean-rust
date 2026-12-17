"""Population manifest, expenditure ledger, dispositions and source/generation freeze."""
from __future__ import annotations

import hashlib
import json
import sys
import time
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
MAN = ROOT / "manifests"
BANK = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-03")
AE02R = ROOT.parent / "alpine-ettin-ae-02r-reconciliation-v01"


def sha(p: Path) -> str:
    h = hashlib.sha256()
    with open(p, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def load(name):
    return json.loads((MAN / name).read_text(encoding="utf-8"))


def save(name, obj):
    (MAN / name).write_text(json.dumps(obj, indent=1), encoding="utf-8")


def tree(base: Path, skip=("__pycache__", "target", "superseded_ignore")):
    return {str(p.relative_to(base)).replace("\\", "/"): {"sha256": sha(p), "bytes": p.stat().st_size}
            for p in sorted(base.rglob("*")) if p.is_file() and not any(s in p.parts for s in skip) and p.suffix != ".key"}


def populations():
    save("POPULATION-AND-EXCLUSION-MANIFEST.json", {
        "schema": "ae03.populations/1",
        "nature": "synthetic, generated on demand from seeded NumPy generators; no external or protected data",
        "excluded": ["AE02-CONFIRM (never generated, read or released)", "any AE-03 confirmation population (none materialised)"],
        "train": {"edge_scorer": "generator seeds 31001/32001/33001, n in {3,4}", "proposal": "31002/32002/33002",
                  "developmental_v1_v2": "stream seeds drawn from [1e6, 2e6)", "recruitment_gate": "task ids 100000..100599"},
        "dev_selection": {"scorer_threshold": "seed block 2000", "two_strike_threshold": "seed block 2000", "noisy_inadequacy_threshold": "seeds 2004..2032"},
        "select": {"scorer_train_arity": "seed block 3000", "developmental_v1": "3000..3006", "acquisition": "3e6 + 1e5*territory + task",
                   "continuity": "3500..3999", "atlas_coherence_selective_risk": "3011..3015"},
        "stress": {"scorer_held_out_arity": "seed block 4000", "developmental_schedules_v1": "4000 block", "developmental_successor": "4500 block"},
        "overlap_statement": "Different seeds only. All splits share generators, vocabulary (integers) and function families; they are not independent domains.",
        "held_out_dimensions": ["arity", "event schedule (successor)", "function family for inadequacy tests"],
        "counterfactual_grouping": "bootstrap resamples tasks; all policy arms of a task stay together",
        "lineage_note": "Seed block 4000 was first used to score v1 developmental models on other schedules; the successor was scored on the 4500 block.",
    })


def expenditure():
    learned = load("a_learned_summary.json")
    fits = {
        "edge_scorer_9_models_s": round(sum(v["fit_seconds"] for v in learned.values()), 1),
        "proposal_3_models_s": round(sum(v["fit_seconds"] for v in load("ACQUISITION-POLICY-COMPARISON.json")["proposal_fit"].values()), 1),
        "developmental_v1_6_models_s": round(sum(v["fit_seconds"] for v in load("d_developmental_summary.json")["fit"].values()), 1),
        "developmental_v2_6_models_s": round(sum(load("d_stress_summary.json")["v2_fit_seconds"].values()), 1),
        "recruitment_gates_2_s": round(sum(v["learned_gate_fit_seconds"] for v in load("e_economics_summary.json")["recruitment"].values()), 1),
    }
    first = min(p.stat().st_ctime for p in AE02R.rglob("*") if p.is_file())
    size = lambda base: sum(p.stat().st_size for p in base.rglob("*") if p.is_file())  # noqa: E731
    save("COMPLETE-PHYSICAL-EXPENDITURE-LEDGER.json", {
        "schema": "ae03.expenditure/1", "status": "PROVISIONAL_BUSY_HOST",
        "wall_hours_ae02r_and_ae03_to_this_receipt": round((time.time() - first) / 3600, 2), "wall_ceiling_hours": 8,
        "device": "CPU (4 torch threads) for all AE-03 fitting and evaluation",
        "gpu_use": "AE-02R R4 latency measurements only, a few minutes; peak allocation under 15 MiB",
        "fit_seconds": fits, "fit_seconds_total": round(sum(fits.values()), 1),
        "disk_bytes": {"ae03_bank": size(BANK), "ae02r_bank": size(BANK.parent / "AE-02R"), "ae03_repo": size(ROOT),
                       "ae02r_repo_including_cargo_target": size(AE02R)}, "disk_ceiling_bytes": 20 * 2**30,
        "host_memory": "not instrumented for AE-03 runs; AE-02R R4 workers peaked at 0.5-1.1 GiB",
        "planning_and_observation_costs": "per policy in ACQUISITION-POLICY-COMPARISON.json (observations, plan_ms_per_decision, deferred episodes)",
        "restoration_costs": "AE-02R R4 receipt (serialise, restore, cold process start)",
        "not_measured": ["energy", "failed physical experiments (none are physical)", "revalidation after generation change"],
        "failed_or_superseded_runs": ["edge scorer empty-history crash", "T4 exhausted-pool crash", "developmental v1 (schedule shortcut)",
                                      "T4 original (selector defect)", "two AE-02R cost runs", "first AE-02R continuity comparison"],
    })


def dispositions():
    R = "Supported within restricted scope"
    save("GATE-DISPOSITION.json", {"schema": "ae03.gates/1", "qualification": "HOLD", "gates": {
        "G0": {"disposition": "Supported", "evidence": "AE-02R entry open; AE-02 tree unchanged (R0 rerun)"},
        "G1": {"disposition": "Supported", "evidence": "AE02R-DISPOSITION.json"},
        "G2": {"disposition": "Supported", "evidence": "max difference 1.8e-15; hidden function never eliminated by noise-free evidence"},
        "G3": {"disposition": R, "evidence": "state agreement 1.000, ECE <= 0.008, n in {3,4}, structured observations"},
        "G4": {"disposition": R, "evidence": "counterfactual pairs both correct 1.000"},
        "G5": {"disposition": "Falsified", "parts": {
            "exact_saves_20pct_vs_random_in_constrained_territories": R + " (T4 only through the repaired successor T4r)",
            "learned_within_10pct_of_exact": "Falsified at held-out arity (+43..50%); holds on T1-T3",
            "learned_plus_exact_within_5pct": "Falsified: one of three seeds +40% at n=8"}},
        "G6": {"disposition": R, "evidence": "accuracy ratio >= 0.985 at every held-out arity; equivariance gap 0.0 (architectural)"},
        "G7": {"disposition": "Falsified", "evidence": "no learned specimen reaches 0.95 agreement with a reference on twins (max 0.29); execution-only control fails as required"},
        "G8": {"disposition": R, "evidence": "successor controller: retention 0.97-1.00, latency 4, four schedules, three seeds; v1 withdrawn; a hand two-strike rule matches"},
        "G9": {"disposition": R, "evidence": "0 mismatches at delays 0,1,2,4,8; 16/16 refusals"},
        "G10": {"disposition": R, "evidence": "break-even by regime including never; calibration and some costs unmeasured"},
        "G11": {"disposition": "Supported", "evidence": "INDEPENDENT-VERIFICATION-RECEIPT.json PASS with injected defects; Library read-back in REGISTRATION-READBACK.json"},
    }})
    claims = [
        ("H1 joint hypotheses avoid incoherent functions", "Supported"),
        ("H2 queries can be executed without identification", "Supported"),
        ("H3 active exact selection saves experience against random lawful inputs", R),
        ("H4 active selection beats a good fixed design when observations are exact and complete", "Falsified"),
        ("H5 task-risk selection saves experience when only a query matters", R),
        ("H6 learned acquisition earns its cost", "Falsified"),
        ("H7 equivariant evidence scoring transfers across arity", R),
        ("H8 equivariant acquisition transfers across arity", "Falsified"),
        ("H9 source reliability can be inferred from experience", R),
        ("H10 learned developmental controllers acquire trust beyond a hand rule", "Falsified"),
        ("H11 replay and corroboration are separable from content alone", "Falsified"),
        ("H12 complete authenticated bundle preserves future learning", R),
        ("H13 recipient-sensitive selection is a teaching mechanism distinct from system identification", "Inconclusive"),
        ("H14 guarded nonlinear host is needed", "Not admitted"),
        ("H15 raw linguistic interface", "Not admitted"),
        ("H16 economics on an isolated host", "Resource blocked"),
        ("H17 protected confirmation", "Authority blocked"),
    ]
    save("HYPOTHESIS-DISPOSITION.json", {"schema": "ae03.hypotheses/1", "authority": "proposed", "review": "single AI agent",
                                         "claims": [{"claim": c, "disposition": d} for c, d in claims]})


def freeze():
    save("SOURCE-AND-GENERATION-FREEZE.json", {
        "schema": "ae03.freeze/1", "generation": "ae03-v1", "python": sys.version.split()[0],
        "repo_files": {k: v for k, v in tree(ROOT).items() if not k.endswith(("SOURCE-AND-GENERATION-FREEZE.json", "REGISTRATION-READBACK.json",
                                                                              "REGISTRATION-MANIFEST.json"))},
        "ae02r_files": {k: v for k, v in tree(AE02R).items() if not k.startswith("s0probe/target/") and "REGISTRATION" not in k},
        "ae03_bank": tree(BANK), "ae02r_bank": tree(BANK.parent / "AE-02R"),
    })


if __name__ == "__main__":
    populations()
    expenditure()
    dispositions()
    freeze()
    ledger = load("COMPLETE-PHYSICAL-EXPENDITURE-LEDGER.json")
    print(ledger["wall_hours_ae02r_and_ae03_to_this_receipt"], ledger["fit_seconds_total"], ledger["disk_bytes"])
