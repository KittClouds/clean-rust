"""AE-02R R3: exhaustive small-world parity and semantic probes of ExactS0v2.

Builds synthetic episodes from the shape of one real episode, runs the Rust
probe on them, and compares against the independent solver.
"""
from __future__ import annotations

import copy
import itertools
import json
import os
import subprocess
from collections import Counter
from pathlib import Path

from r3_independent import MAX_LEN, composite_space, compose, op_vector, solve

HERE = Path(__file__).resolve().parents[1]
BANK = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-02R")
PROBE_EXE = HERE / "s0probe" / "target" / "release" / "ae02r-s0probe.exe"
TEMPLATE = json.loads(open(r"D:\Kinetic-Kammi\Research-Banks\AE-02\open_populations\ae02_select.jsonl", encoding="utf-8").readline())
VERBS = ["blik", "vorp"]


def ast(verb, args=(0, 1)):
    return {"clauses": [{"condition": {"kind": "always"}, "action": {"verb": verb, "args": list(args), "negated": False}, "otherwise": None}]}


def event(i, verb, init, fin, auth="LAWFUL_OBSERVED", args=(0, 1), event_id=None):
    return {"event_id": event_id or f"e{i}", "seq_idx": i, "source_authority": auth,
            "prompt_text": f"{verb} {list(args)}", "initial_obs": list(init), "final_obs": list(fin),
            "feedback_delay": 0, "parsed_hint_d1_spans": [], "parsed_hint_d2_handles": [], "parsed_hint_d3_ast": ast(verb, args)}


def episode(name, events, q_init=(1, 2), q_verb="blik", q_args=(0, 1), eps=0.0):
    ep = copy.deepcopy(TEMPLATE)
    ep.update(episode_id=name, nonce_verbs=VERBS, n_containers=len(q_init), eps_noise=eps, support_events=events,
              feedback_events=[], containers_meta=TEMPLATE["containers_meta"][: len(q_init)])
    ep["query"] = {**ep["query"], "initial_obs": list(q_init), "parsed_hint_d3_ast": ast(q_verb, q_args), "query_kind": "EXECUTION", "target_relation": None}
    return ep


def run_probe(name, eps, env=None):
    src, dst = BANK / f"probe_{name}.jsonl", BANK / f"probe_{name}.out.jsonl"
    src.write_text("".join(json.dumps(e) + "\n" for e in eps), encoding="utf-8")
    subprocess.run([str(PROBE_EXE), str(src), str(dst)], check=True, env={**os.environ, **(env or {})})
    return {r["episode_id"]: r for r in map(json.loads, open(dst, encoding="utf-8"))}


def compare(eps, rust):
    c = Counter(n=len(eps))
    worst = 0.0
    bad = []
    for ep in eps:
        mine = solve(ep)
        theirs = {tuple(w): p for w, p in rust[ep["episode_id"]]["dist"]}
        d = max((abs(mine.get(k, 0) - theirs.get(k, 0)) for k in set(mine) | set(theirs)), default=0.0)
        worst = max(worst, d)
        ok = set(mine) == set(theirs) and d <= 1e-9
        c["match"] += ok
        c["empty"] += not theirs
        c["normalised"] += (not theirs) or abs(sum(theirs.values()) - 1) <= 1e-9
        c["singleton"] += len(theirs) == 1
        if not ok and len(bad) < 5:
            bad.append(ep["episode_id"])
    return {**c, "max_abs_difference": worst, "first_mismatches": bad}


def exhaustive():
    out = {}
    cells = [-1, 0, 1, 2]
    pairs = list(itertools.product(cells, repeat=2))
    one = [episode(f"one_{i}_{j}_{a}", [event(0, "blik", x, y, a)], eps=0.1)
           for i, x in enumerate(pairs) for j, y in enumerate(pairs) for a in ("LAWFUL_OBSERVED", "NOISY_OBS")]
    out["one_observation_with_unknowns"] = compare(one, run_probe("one", one))
    full = list(itertools.product([0, 1, 2], repeat=2))
    two = [episode(f"two_{v}_{i}_{j}_{k}_{l}", [event(0, "blik", full[i], full[j]), event(1, v, full[k], full[l])])
           for v in VERBS for i in range(9) for j in range(9) for k in range(9) for l in range(9)]
    out["two_lawful_observations_all_pairs"] = compare(two, run_probe("two", two))
    return out


def semantic_cases():
    base = event(0, "blik", (3, 4), (4, 3), "NOISY_OBS")  # observed swap
    other = event(1, "blik", (3, 4), (3, 3), "NOISY_OBS")  # observed copy
    law_swap = event(0, "blik", (3, 4), (4, 3))
    cases = {
        "no_support_unknown": episode("no_support_unknown", []),
        "contradiction_same_input_two_outputs": episode("contradiction_same_input_two_outputs", [law_swap, event(1, "blik", (3, 4), (3, 3))]),
        "out_of_grammar_value_change": episode("out_of_grammar_value_change", [event(0, "blik", (3, 4), (5, 6))]),
        "conflict_authority": episode("conflict_authority", [law_swap, event(1, "blik", (3, 4), (3, 3), "CONFLICT")]),
        "withheld_only": episode("withheld_only", [event(0, "blik", (3, 4), (4, 3), "WITHHELD")]),
        "noisy_tie_swap_vs_copy": episode("noisy_tie_swap_vs_copy", [base, other], eps=0.1),
        "noisy_swap_once": episode("noisy_swap_once", [base], eps=0.1),
        "noisy_swap_same_id_replayed_4": episode("noisy_swap_same_id_replayed_4", [base] * 4, eps=0.1),
        "noisy_swap_fresh_ids_replayed_4": episode("noisy_swap_fresh_ids_replayed_4", [event(i, "blik", (3, 4), (4, 3), "NOISY_OBS") for i in range(4)], eps=0.1),
        "empty_value_is_observed_not_unknown": episode("empty_value_is_observed_not_unknown", [event(0, "blik", (3, 4), (0, 3))]),
        "unknown_cell_is_not_empty": episode("unknown_cell_is_not_empty", [event(0, "blik", (3, 4), (-1, 3))]),
    }
    eps = list(cases.values())
    rust = run_probe("cases", eps)
    rust_rho = run_probe("cases_rho1", eps, {"S0_RHO": "1.0"})
    table = {}
    for ep in eps:
        r, rr = rust[ep["episode_id"]], rust_rho[ep["episode_id"]]
        table[ep["episode_id"]] = {
            "support_size": len(r["dist"]), "max_p": round(max((p for _, p in r["dist"]), default=0.0), 6),
            "max_p_with_rho_1": round(max((p for _, p in rr["dist"]), default=0.0), 6),
            "conflict_flag": r["conflict"], "abstained": r["abstained"], "budget_hit": r["budget_hit"]}
    return {"parity": compare(eps, rust), "table": table}


def budget_and_priors():
    stress = [json.loads(l) for l in open(r"D:\Kinetic-Kammi\Research-Banks\AE-02\open_populations\ae02_stress.jsonl", encoding="utf-8")]
    noisy = [e for e in stress if e["stratum"] == "stress_noisy_composite"]
    default = run_probe("noisy_default", noisy)
    budget = {}
    for cap in (24, 60, 200, 1000, 100000):
        r = run_probe(f"noisy_cap{cap}", noisy, {"S0_CAP": str(cap)})
        budget[str(cap)] = {
            "budget_hit": sum(x["budget_hit"] for x in r.values()), "abstained": sum(x["abstained"] for x in r.values()),
            "empty": sum(not x["dist"] for x in r.values()),
            "map_differs_from_default": sum(top(x) != top(default[k]) for k, x in r.items())}
    prog = run_probe("noisy_programs", noisy, {"S0_PRIOR": "programs"})
    # What UniformOverPrograms should weight: the number of op sequences (length 1..8) per denotation.
    ops = [op_vector(3, "Clear", a) for a in range(3)]
    for a, b in itertools.permutations(range(3), 2):
        ops += [op_vector(3, "Copy", a, b), op_vector(3, "Move", a, b)]
    ops += [op_vector(3, "Swap", a, b) for a, b in itertools.combinations(range(3), 2)]
    layer, true_count = {(1, 2, 3): 1}, Counter()
    for _ in range(MAX_LEN):
        nxt = Counter()
        for den, n in layer.items():
            for o in ops:
                nxt[compose(den, o)] += n
        layer = nxt
        true_count.update(nxt)
    # What the Rust BFS counts: edges out of each denotation's first representative only.
    seen, frontier, edge_count = set(), [(1, 2, 3)], Counter()
    for _ in range(MAX_LEN):
        nxt = []
        for den in frontier:
            for o in ops:
                r = compose(den, o)
                edge_count[r] += 1
                if r not in seen:
                    seen.add(r)
                    nxt.append(r)
        frontier = nxt
    total_t, total_e = sum(true_count.values()), sum(edge_count.values())
    return {
        "budget_sweep_60_noisy_composites": budget,
        "program_prior": {
            "map_differs_from_denotation_prior": sum(top(prog[k]) != top(default[k]) for k in default),
            "arity3_denotations": len(composite_space(3)),
            "true_program_count": total_t, "rust_multiplicity_total": total_e,
            "total_variation_rust_vs_true_program_prior": round(0.5 * sum(abs(true_count[d] / total_t - edge_count[d] / total_e) for d in true_count), 4)}}


def top(row):
    return tuple(max(row["dist"], key=lambda x: x[1])[0]) if row["dist"] else None


def main():
    out = {"schema": "ae02r.r3_semantics/1", "exhaustive": exhaustive(), "cases": semantic_cases(), **budget_and_priors()}
    (HERE / "receipts" / "R3-SEMANTICS-RECEIPT.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    print(json.dumps(out, indent=1))


if __name__ == "__main__":
    main()
