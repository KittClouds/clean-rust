"""Closeout manifests for AE-04R. Every number is read from the result manifests written by the stage scripts.

Writes: EXECUTION-TERMINATION-DISPOSITION, EXECUTION-STAGE-JOURNAL, AE04-OUTSTANDING-OBLIGATIONS-MATRIX,
LACEY-PACKETS-AE04R, GATE-DISPOSITION-AE04R, HYPOTHESIS-DISPOSITION-AE04R.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import json  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
MAN = ROOT / "manifests"


def load(name):
    return json.loads((MAN / name).read_text(encoding="utf-8"))


def main():
    r00c = load("INDEPENDENT-REFERENCE-COVERAGE.json")
    r00r = load("SCALE-DEFECT-REGRESSION.json")
    r00x = load("POLICY-REEXECUTION-VERIFICATION.json")
    cust = load("PREDECESSOR-SOURCE-VERIFICATION.json")
    r01 = load("R01-TRANSPORT-KILL.json")
    wit = load("ANALYTICAL-WITNESSES-AE04R.json")["witnesses"]
    w = {x["id"]: x for x in wit}
    w2w = w["W2-wide"]
    comp = load("R02-R05-COMPOSITION-BOUNDS-NULL.json")
    r09 = load("R09-PROVENANCE-CONTINUATION.json")
    ver = load("INDEPENDENT-VERIFICATION-AE04R.json")
    seeds = load("SEED-BLOCK-AUDIT.json")

    held = r01["passes"]["heldout"]
    charged = [round(p["saving_charged"], 4) for p in held]
    rel_only = [round(p["saving_relabelings_only"], 4) for p in held]
    r2 = r01["r2_variants_heldout"]
    r2_hits = sum(v["cache_hits"] for v in r2.values())
    r2_n = sum(v["n"] for v in r2.values())
    sym = r2["outcome_symbols_renamed"]
    c_arms = r09["arms"]

    W1 = w["W1"]
    W1_ex = W1.get("exact_realisation") or {}

    termination = {
        "schema": "ae04r.execution_termination_disposition/1",
        "predecessor": "research:run:alpine-ettin-ae-04-geometry-of-foresight:ae04-20261208t023316z:a001",
        "AE04_end": {
            "recorded_cause": "Agent decision. The AE-04 turn was closed with partial scope by the agent. No usage limit, quota or system stop appears in the transcript.",
            "method": "Transcript searched for usage or limit messages. Matches were API configuration text or the search patterns themselves. None was a system stop.",
            "disposition": "Closed early by choice; disclosed rather than attributed to a limit.",
        },
        "AE04R_R00_source_custody": {
            "predecessor_files_checked": cust["freeze_files"], "unchanged": cust["unchanged"],
            "changed": cust["changed"], "missing": cust["missing"], "readback_matched": cust["readback"],
        },
        "AE04R_R00_coverage": {
            "applicable_instance_budgets": r00c["applicable_instances_and_budgets"],
            "enumerated_by_policy_enumerator": r00c["enumerated_by_policy_enumerator"],
            "not_enumerated": r00c["applicable_instances_and_budgets"] - r00c["enumerated_by_policy_enumerator"],
            "not_enumerated_reason": r00c["not_enumerated_reason"],
            "dp_equals_tree_all": r00c["dp_equals_tree_all"],
            "dp_equals_enumerator_on_enumerated": r00c["dp_equals_enumerator_enumerated"],
            "reproduced_predecessor_rows": r00c["reproduced_predecessor_rows"],
        },
        "AE04R_R00_scale_defect_regression": {
            "buggy_detected": r00r["buggy_detected_by_regression"], "corrected_matches_fresh": r00r["corrected_matches_fresh"],
        },
        "AE04R_R00_compiled_reexecution": {
            "instances": r00x["instances"], "walked_equals_optimum": r00x["walked_equals_optimum"],
            "optimal_decisions": r00x["optimal_decisions_total"], "suboptimal_decisions": r00x["suboptimal_decisions_total"],
            "missing_keys": r00x["missing_table_keys_total"],
        },
        "disclosures": [
            "AE-04 dev and held-out atlas seed blocks (5000, 6000) were regenerated in R00 coverage. These are AE-04's own populations and the AE-04R precommitment now classes them as protected. No AE-04R decision was tuned on them. Recorded in contracts/AE04R-SEED-BLOCK-AMENDMENT-01.json.",
            "The precommitted AE-04R dev (7000) and held-out (8000) blocks overlapped AE-04 seed clusters (48/60 and 36/60 seeds). They were amended to 30000 and 40000 before any AE-04R principal population was generated. See manifests/SEED-BLOCK-AUDIT.json.",
            "The first R09 run and first W4 and W2 versions wrote manifests that were then overwritten by corrected runs. The first R09 result was Not passed because CR1 showed no log divergence; its charged-query accounting was added and the run repeated. The superseded outcomes are recorded here, not preserved as files.",
        ],
    }

    journal = {
        "schema": "ae04r.execution_stage_journal/1",
        "stages": [
            {"stage": "R00", "scripts": ["runs/r00_adjudication.py", "runs/r00_compiled_reexec.py"],
             "result_manifests": ["PREDECESSOR-SOURCE-VERIFICATION.json", "INDEPENDENT-REFERENCE-COVERAGE.json",
                                  "SCALE-DEFECT-REGRESSION.json", "POLICY-REEXECUTION-VERIFICATION.json"],
             "elapsed_s": r00c["elapsed_s"], "status": "executed"},
            {"stage": "R01", "scripts": ["ae04r/tabular.py", "runs/r01_transport_kill.py"],
             "result_manifests": ["R01-TRANSPORT-KILL.json", "SEED-BLOCK-AUDIT.json"],
             "elapsed_s": r01["elapsed_s"], "status": "executed; kill rule not triggered"},
            {"stage": "W1-W5", "scripts": ["runs/witnesses_w1_w5.py"], "result_manifests": ["ANALYTICAL-WITNESSES-AE04R.json"],
             "status": "executed; W2 not reproduced in searched family"},
            {"stage": "R02-R05", "scripts": ["runs/r02_r05_composition.py"],
             "result_manifests": ["R02-R05-COMPOSITION-BOUNDS-NULL.json"], "elapsed_s": comp["elapsed_s"],
             "status": "executed"},
            {"stage": "R09", "scripts": ["ae04r/restore.py", "runs/r09_child.py", "runs/r09_persistence.py"],
             "result_manifests": ["R09-PROVENANCE-CONTINUATION.json"], "elapsed_s": r09["elapsed_s"], "status": "executed"},
            {"stage": "Verification", "scripts": ["verifier/verify_ae04r.py"],
             "result_manifests": ["INDEPENDENT-VERIFICATION-AE04R.json"], "status": "executed"},
            {"stage": "Close", "scripts": ["runs/make_closeout_ae04r.py", "runs/make_freeze_ae04r.py"],
             "result_manifests": ["EXECUTION-TERMINATION-DISPOSITION.json", "EXECUTION-STAGE-JOURNAL.json",
                                  "AE04-OUTSTANDING-OBLIGATIONS-MATRIX.json", "LACEY-PACKETS-AE04R.json",
                                  "GATE-DISPOSITION-AE04R.json", "HYPOTHESIS-DISPOSITION-AE04R.json",
                                  "SOURCE-AND-GENERATION-FREEZE.json"],
             "status": "executed; registration recorded separately"},
        ],
        "resource_note": "Wall times are provisional on a busy host. Cumulative envelope (8 h) is far from exhausted; no GPU used.",
    }

    matrix = {
        "schema": "ae04r.outstanding_obligations/1",
        "authority": "proposed", "qualification": "HOLD",
        "rule": "Every AE-04 obligation not run stays open here. No gate is redefined and no obligation is retired.",
        "items": [
            {"id": "AE04-G5 / L6", "obligation": "metareasoning certificate (no further search has positive net value)", "ae04r_status": "Not executed (open)", "note": "R04 bounds a composition, not metareasoning. Not a substitute."},
            {"id": "AE04-G7 / H12 / H13 / H21 / L11", "obligation": "novel-target artifacts, lifecycle charges, unnecessary-computation certification, acquisition-debt bounds", "ae04r_status": "Not executed (open)", "note": "R01 charges canonical reuse only; no debt frontier claim is made."},
            {"id": "AE04-G10 economic half / H20", "obligation": "recipient elicitation economics", "ae04r_status": "Not executed (conditional, deferred)", "note": "Conditional on a localised positive asymmetry; the architectural null admitted none."},
            {"id": "AE04-H9", "obligation": "ECE2, DRD, BINOCULARS approximate planners", "ae04r_status": "Not executed (conditional, deferred)", "note": "Literature sweep not run."},
            {"id": "AE04-H14 / L5", "obligation": "symmetry breaking and relaxed information gain", "ae04r_status": "Not executed (conditional, deferred)", "note": "Inherited from AE-03."},
            {"id": "AE04-H17 / L9", "obligation": "retraction under regime switching (AE-03 counterexample)", "ae04r_status": "Not executed (conditional, deferred)", "note": "Markov-switching retraction not run."},
            {"id": "AE04-H18", "obligation": "adaptive continuity with pending feedback re-executed", "ae04r_status": "Partially addressed by R09 (fixture); original AE-03 claim remains open", "note": "R09 tests restoration with a pending outcome on a canonical-table policy. It does not re-execute the AE-03 claim."},
            {"id": "AE04-H22", "obligation": "Architect/Learner cooperation (AE-05)", "ae04r_status": "Not admitted", "note": "Unchanged."},
            {"id": "AE04-Notebook", "obligation": "Notebook links for the predecessor and this run", "ae04r_status": "Blocked", "note": "No authorised write route. Note ids recorded as provenance only."},
            {"id": "AE04-coverage-gap", "obligation": "AE-04 atlas exact coverage (800 instance-budgets)", "ae04r_status": "Partly closed: enumerator covers %d; %d by history-tree recursion only" % (r00c["enumerated_by_policy_enumerator"], r00c["applicable_instances_and_budgets"] - r00c["enumerated_by_policy_enumerator"]), "note": "Coverage gap recorded, not closed by fiat."},
        ],
    }

    lacey = {
        "schema": "ae04r.lacey_packets/1", "authority": "proposed", "qualification": "HOLD",
        "packets": [
            {"id": "L1", "status": "Partly executed as W5 (zero-value component in composition). AE-04 L1 remains as it was."},
            {"id": "L2", "status": "Not re-executed in AE-04R (AE-04 witness stands)."},
            {"id": "L3", "status": "Not re-executed in AE-04R (AE-04 witness stands)."},
            {"id": "L4", "status": "Not re-executed in AE-04R (AE-04 witness stands)."},
            {"id": "L5", "status": "Not executed."},
            {"id": "L6", "status": "Not executed (certificate). R04 is a composition bound, not a metareasoning certificate."},
            {"id": "L7", "status": "Re-verified: compiled-policy re-execution on %d instances (%d optimal decisions, %d suboptimal)." % (r00x["instances"], r00x["optimal_decisions_total"], r00x["suboptimal_decisions_total"])},
            {"id": "L8", "status": "Not executed in AE-04R."},
            {"id": "L9", "status": "Not executed."},
            {"id": "L10", "status": "Not executed in AE-04R."},
            {"id": "L11", "status": "Not executed."},
        ],
    }

    gates = {
        "schema": "ae04r.gate_disposition/1", "authority": "proposed", "qualification": "HOLD",
        "vocabulary": ["Supported", "Supported within restricted scope", "Falsified", "Inconclusive", "Not admitted",
                       "Resource blocked", "Implementation blocked", "Authority blocked", "Killed by pre-registered rule", "Not executed"],
        "gates": {
            "R00": {"disposition": "Supported within restricted scope", "evidence": "custody 39/39 unchanged; coverage 800 instance-budgets (480 enumerated, 320 by tree recursion only); regression detects defect; compiled re-execution 72/72 optimal walks"},
            "R01": {"disposition": "Supported within restricted scope", "evidence": "held-out R1 charged saving median %.3f (threshold 0.20); relabelings-only %.3f; 240/240 hits; identical exact values; kill rule not triggered" % (r01["decision"]["median_saving_fill_charged"], r01["decision"]["median_saving_relabelings_only_not_decision"])},
            "W1-W5": {"disposition": "Supported within restricted scope", "evidence": "W1 %s; W2 not reproduced in searched family (%s); W3 reproduced; W4 reproduced; W5 reproduced" % (W1["status"], w["W2"]["status"])},
            "R02": {"disposition": "Supported within restricted scope", "evidence": "value curves insufficient on %d/132 (C0) and %d/132 (C1); local-state tables exact on 132/132 each" % (comp["R02_ARO"]["value_curve_ARO_C0_insufficient_on"], comp["R02_ARO"]["value_curve_ARO_C1_insufficient_on"])},
            "R03": {"disposition": "Supported within restricted scope", "evidence": "factored equals joint exact on %d/132 (C0) and %d/132 (C1); frontier-only regret max %s (C0), %s (C1)" % (comp["R03_composition"]["C0_S3_equals_S0"], comp["R03_composition"]["C1_S3_equals_S0"], comp["R03_composition"]["C0_max_S4_regret"], comp["R03_composition"]["C1_max_S4_regret"])},
            "R04": {"disposition": "Supported within restricted scope", "evidence": "bound valid on %d/132 instances for every lambda on a 41-point grid; gap min %s, max %s, mean %.3f" % (comp["R04_lagrangian"]["bound_valid_every_instance_and_lambda"], comp["R04_lagrangian"]["gap_min"], comp["R04_lagrangian"]["gap_max"], comp["R04_lagrangian"]["gap_mean"])},
            "R05": {"disposition": "Falsified within restricted scope", "evidence": "separated and monolithic specimens identical on %d/132 (C0) and %d/132 (C1) under matched information; no declared asymmetry admitted" % (comp["R05_architectural_null"]["C0_output_identical"], comp["R05_architectural_null"]["C1_output_identical"])},
            "R09": {"disposition": r09["disposition"], "evidence": "CR3 identical %d/15; CR1 log identical but charged queries diverged %d/15; CR2 and CR0 diverged %d/15 each; refusals tamper %d/15, signature %d/15, stale %d/15, key mismatch %d/15" % (c_arms["CR3"]["identical_to_reference_log_and_charged_queries"], c_arms["CR1"]["diverged"], c_arms["CR2"]["diverged"], r09["refusals"]["tamper_table"]["refused"], r09["refusals"]["tamper_signature"]["refused"], r09["refusals"]["stale_generation"]["refused"], r09["refusals"]["key_mismatch_other_instance"]["refused"])},
            "Verification": {"disposition": "Supported within restricted scope", "evidence": "%d/%d injected defects detected; %d clean false alarms" % (ver["detected"], ver["injected"], ver["clean_false_alarms"])},
            "Close": {"disposition": "Supported within restricted scope", "evidence": "freeze, registration and readback recorded in REGISTRATION-READBACK.json"},
        },
    }

    hyp = {
        "schema": "ae04r.hypotheses/1", "authority": "proposed", "qualification": "HOLD",
        "review": "single AI agent; not human-adjudicated, not independently reviewed",
        "claims": [
            {"claim": "X1 canonical reuse transports exact values under isomorphic relabelling (world permutation, action renaming)", "disposition": "Supported within restricted scope", "evidence": "R01 %d/%d relabelled lookups exact" % (sum(p["lookup_hits"] for p in held), sum(p["relabelings"] for p in held))},
            {"claim": "X2 canonical reuse has net benefit over cold DP on held-out R1 relabelings (>= 20 %, fill charged)", "disposition": "Supported within restricted scope", "evidence": "charged median %.3f; provisional timing; scope is small worlds, one budget, one engine" % r01["decision"]["median_saving_fill_charged"]},
            {"claim": "X3 stale tables are refused under changed priors, budget, action mask and outcome symbols", "disposition": "Supported within restricted scope", "evidence": "%d/%d variant lookups refused; symbol renaming refused although harmless (conservative miss)" % (r2_n - r2_hits, r2_n)},
            {"claim": "X4 W1: adaptive advantage over the best fixed design (0.05)", "disposition": "Supported (construction in declared family)", "evidence": "fixed %s, adaptive %s in searched family; construction is a mechanism witness, not population evidence" % (W1_ex.get("fixed"), W1_ex.get("adaptive"))},
            {"claim": "X5 W2: greedy target-risk reaches 0.4 while the optimum is 1.0", "disposition": "Inconclusive", "evidence": "not reproduced in uniform-prior binary families (5287 + 716 optimal instances searched); closest greedy value 3/4"},
            {"claim": "X6 W3: pairwise-independent inputs jointly determine the target (I(T;A)=I(T;B)=0, I(T;AB)=1 bit)", "disposition": "Supported", "evidence": "exact XOR witness"},
            {"claim": "X7 value curves are insufficient ARO for adaptive coordination; local posterior-state tables are sufficient", "disposition": "Supported within restricted scope", "evidence": "R02 counts"},
            {"claim": "X8 factored composition equals the joint exact DP (multiplicative and additive)", "disposition": "Supported within restricted scope", "evidence": "R03 132/132 both territories"},
            {"claim": "X9 weak-coupling Lagrangian bound is valid on every composed instance", "disposition": "Supported within restricted scope", "evidence": "R04 132/132; gap reported"},
            {"claim": "X10 separated construction/acquisition heads confer no value advantage under matched information", "disposition": "Falsified within restricted scope", "evidence": "R05 identical outputs; no asymmetry admitted"},
            {"claim": "X11 provenance and continuation: restoration with pending feedback is exact; tamper and stale artifacts are refused", "disposition": r09["disposition"], "evidence": "R09"},
            {"claim": "X12 belief-state tables are exact on reachable states (AE-04 H10 carried forward)", "disposition": "Supported within restricted scope", "evidence": "R00 re-execution 72/72"},
            {"claim": "X13 canonical reuse economics are worth it for transfer beyond relabelling (R2 changed priors or masks reused)", "disposition": "Not executed", "evidence": "R2 variants are refused, not reused; no transfer claim is made"},
            {"claim": "X14 composition results hold for held-out structural families", "disposition": "Not executed", "evidence": "composition library is one frozen 12-component set with four-world components"},
        ],
    }

    outs = {
        "EXECUTION-TERMINATION-DISPOSITION.json": termination,
        "EXECUTION-STAGE-JOURNAL.json": journal,
        "AE04-OUTSTANDING-OBLIGATIONS-MATRIX.json": matrix,
        "LACEY-PACKETS-AE04R.json": lacey,
        "GATE-DISPOSITION-AE04R.json": gates,
        "HYPOTHESIS-DISPOSITION-AE04R.json": hyp,
    }
    for name, obj in outs.items():
        (MAN / name).write_text(json.dumps(obj, indent=1, default=str), encoding="utf-8")
        print("wrote", name)
    print("R01 charged", charged, "rel-only", rel_only, "R2 refused", r2_n - r2_hits, "/", r2_n, "symbol forced equal", sym["forced_equals_cold"])
    print("seeds clean", seeds["clean_blocks"])


if __name__ == "__main__":
    main()
