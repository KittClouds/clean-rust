"""Reconciliation 01 close-out: maps the first AE-04R results onto the brief's literal W1, W2, C0 and CR
definitions. Earlier evidence strings are not edited; affected entries gain a `reconciliation_01` field.
Re-running is idempotent (the field is overwritten with the same content).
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
    w = load("W1-W2-LITERAL.json")
    c0 = load("C0-LITERAL.json")
    cr = load("R09-CR-LITERAL.json")
    w1, w2 = w["witnesses"]
    eng = w["engine_inspection"]
    crs = cr["summary"]
    ov = c0["coordination_overhead_provisional_s"]

    items = {
        "engine": {
            "finding": "ae04.exact does not support constructive state transitions (fixed latent world, Bayesian update only, each action at most once, reward = terminal accuracy). ae04r.tabular has the same structure.",
            "disposition_in_ae04_exact": "Implementation blocked",
            "remedy": "ae04r/constructive.py: separate minimal exact engine (repeatable actions, state transitions, state-dependent reward, shared hard budget)",
            "evidence": "manifests/W1-W2-LITERAL.json engine_inspection", "probe": eng["probe"]},
        "W1": {
            "first_run": "searched identification problems with binary channels and found one with fixed 9/10, adaptive 19/20. Same numbers, different problem class: not the W1 witness.",
            "first_run_reclassified_as": "numerical coincidence in a different problem class; kept as reported",
            "literal": f"frontiers A {w1['observed']['frontier_A']}, B {w1['observed']['frontier_B']}; fixed {w1['observed']['fixed_allocation']}; adaptive {w1['observed']['adaptive_optimum_recursion']} (recursion) = {w1['observed']['adaptive_optimum_policy_enumeration']} (enumeration of {w1['observed']['policies_enumerated']} policies) = stated policy {w1['observed']['stated_policy_value']}",
            "disposition": "Supported" if w1["status"] == "reproduced" else "Falsified"},
        "W2": {
            "first_run": "searched identification problems for greedy target-risk 0.4 at optimum 1; not found (Inconclusive). The literal W2 is a constructive problem the searched family cannot contain.",
            "first_run_reclassified_as": "search of the wrong problem class; its Inconclusive disposition is withdrawn for W2 and kept only as a statement about that family",
            "literal": f"greedy immediate reward {w2['observed']['greedy_immediate_reward']} (takes B first); optimum {w2['observed']['optimal_recursion']} (recursion) = {w2['observed']['optimal_policy_enumeration']} (enumeration); A frontier {w2['observed']['frontier_A']} not concave",
            "disposition": "Supported" if w2["status"] == "reproduced" else "Falsified"},
        "C0": {
            "first_run": "labelled C0 = multiplicative both-correct objective under one shared hard budget. The shared budget is the C1 coupling and the both-correct objective couples the components (a C2 feature).",
            "first_run_reclassified_as": "C1xC2 hybrid (shared hard budget, coupled objective). Its numbers stand under that label: factored = joint 132/132, value curves insufficient 3/132, frontier-only regret max 1/16, monolith = separated 132/132.",
            "literal": f"independent budgets and additive independent objectives on the same 66 library pairs, budget pairs {c0['budget_pairs']}: joint optimum = sum of local optima on {c0['local_optimality_sufficient_on']}/{c0['instances']}; coordination overhead (provisional) joint {ov['joint_planner']} s vs local {ov['local_solves']} s (x{ov['ratio_joint_over_local']})",
            "disposition": c0["status"],
            "unchanged": "C1 (additive, shared hard budget) matched the brief and stands as reported; R04 is on C1 and stands."},
        "CR": {
            "mapping": cr["arm_mapping_first_run"],
            "first_run_reclassified": "the arm labelled CR0 was not the uninterrupted reference; the arm labelled CR1 was literal CR2; the arms labelled CR2 and CR0 are supplementary ablations X-AVAIL and X-BUDGET (each diverged 15/15). Literal CR1 was missing.",
            "literal": {
                "CR0": "uninterrupted reference trajectory (parent process), identical between both runs 15/15",
                "CR1": f"execution state only, table reconstructed by cold DP and charged, pending lost: log identical {crs['CR1_literal']['log_identical_to_CR0']}/15, charged queries +1 on every episode ({crs['CR1_literal']['extra_charged_queries_total']} total), reconstructed table identical to the bundle {crs['CR1_literal']['reconstructed_table_equals_bundle']}/15, reconstruction {crs['CR1_literal']['reconstruction_s_provisional']['total']} s total (provisional)",
                "CR2": "first-run arm 'CR1': log identical 15/15, charged queries +1 on 15/15",
                "CR3": f"first run identical 15/15; control on re-signed identical bundles identical {crs['CR3_control']['charged_identical']}/15"},
            "new_key_note": cr["key_note"],
            "disposition": "Passed within restricted scope: CR3 identical; CR1 and CR2 diverge only in charged queries (logs identical). The declared developmental state is reconstructible by cold DP at small cost in this fixture, so it is not load-bearing for the trajectory, only for cost.",
            "open_question": "CR1 could instead be read as 'no reconstruction allowed' (act without the table). That reading was not run."},
    }

    out = {"schema": "ae04r.reconciliation/1", "id": "RECONCILIATION-AE04R-01", "authority": "proposed", "qualification": "HOLD",
           "review": "single AI agent; not human-adjudicated, not independently reviewed",
           "principle": "First-run manifests are kept unchanged. New runs cover only what was missing: literal W1, W2 (new engine), literal C0, literal CR1 with a CR3 control. No other stage was re-run.",
           "new_artifacts": ["ae04r/constructive.py", "runs/reconcile_w1_w2_literal.py", "runs/reconcile_c0_literal.py",
                             "runs/r09_cr1_literal.py", "runs/r09_cr1_literal_child.py", "runs/make_reconciliation_ae04r.py",
                             "manifests/W1-W2-LITERAL.json", "manifests/C0-LITERAL.json", "manifests/R09-CR-LITERAL.json"],
           "items": items}
    (MAN / "RECONCILIATION-AE04R-01.json").write_text(json.dumps(out, indent=1), encoding="utf-8")

    # annotate dispositions (evidence strings untouched)
    hyp = load("HYPOTHESIS-DISPOSITION-AE04R.json")
    notes = {
        "X4": f"Literal W1 {items['W1']['disposition']}: {items['W1']['literal']}. First-run evidence is a coincidence in a different problem class.",
        "X5": f"Literal W2 {items['W2']['disposition']}: {items['W2']['literal']}. First-run Inconclusive applies only to the searched identification family.",
        "X7": "First-run 'C0' counts belong to the C1xC2 hybrid (shared budget, both-correct objective).",
        "X8": f"First-run 'multiplicative' territory is a C1xC2 hybrid, not C0. Literal C0 {items['C0']['disposition']}: {items['C0']['literal']}.",
        "X10": "First-run 'C0' comparison is on the C1xC2 hybrid; literal C0 joint equals local sum 264/264.",
        "X11": f"Arm labels reconciled to the brief. {items['CR']['disposition']}",
    }
    for c in hyp["claims"]:
        k = c["claim"].split()[0]
        if k in notes:
            c["reconciliation_01"] = notes[k]
    (MAN / "HYPOTHESIS-DISPOSITION-AE04R.json").write_text(json.dumps(hyp, indent=1), encoding="utf-8")

    gate = load("GATE-DISPOSITION-AE04R.json")
    gnotes = {
        "W1-W5": f"Literal W1 {items['W1']['disposition']}, literal W2 {items['W2']['disposition']} (constructive engine; ae04.exact cannot express them). W3-W5 unchanged.",
        "R02": "'C0' in the evidence is the C1xC2 hybrid.",
        "R03": f"'C0' in the evidence is the C1xC2 hybrid. Literal C0 {items['C0']['disposition']} (264/264).",
        "R05": "'C0' in the evidence is the C1xC2 hybrid.",
        "R09": f"{items['CR']['disposition']} First-run 'CR2'/'CR0' are ablations X-AVAIL/X-BUDGET.",
    }
    for g, t in gnotes.items():
        gate["gates"][g]["reconciliation_01"] = t
    (MAN / "GATE-DISPOSITION-AE04R.json").write_text(json.dumps(gate, indent=1), encoding="utf-8")
    print(json.dumps({k: v.get("disposition", v.get("disposition_in_ae04_exact")) for k, v in items.items()}, indent=1))


if __name__ == "__main__":
    main()
