"""AE-02R R3: independent exact solver for the AE-02 populations.

Shares no code with the Rust reference. Denotations are source-coordinate
vectors (0 = Empty, k = k-th operand) and the composite space is the closure of
the identity under the four primitives. Evaluator truth is read only after a
prediction is complete, for scoring.
"""
from __future__ import annotations

import itertools
import json
import math
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parents[1]
POPS = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-02\open_populations")
PROBE = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-02R")
MAX_LEN = 8

PRIM = {"Copy": (1, 1), "Move": (0, 1), "Swap": (2, 1), "Clear": (0,)}
PRIM_BY_NAME = {"COPY": (1, 1), "MOVE": (0, 1), "SWAP": (2, 1), "CLEAR": (0,)}


def compose(first: tuple, then: tuple) -> tuple:
    """Apply `first`, then `then`: out_j = first[then_j - 1]."""
    return tuple(0 if c == 0 else first[c - 1] for c in then)


def op_vector(arity: int, kind: str, a: int, b: int | None = None) -> tuple:
    v = list(range(1, arity + 1))
    if kind == "Clear":
        v[a] = 0
    elif kind == "Copy":
        v[b] = a + 1
    elif kind == "Move":
        v[b] = a + 1
        v[a] = 0
    elif kind == "Swap":
        v[a], v[b] = b + 1, a + 1
    return tuple(v)


_cache: dict = {}


def composite_space(arity: int) -> list:
    if arity not in _cache:
        ops = [op_vector(arity, "Clear", a) for a in range(arity)]
        for a, b in itertools.permutations(range(arity), 2):
            ops += [op_vector(arity, "Copy", a, b), op_vector(arity, "Move", a, b), op_vector(arity, "Swap", a, b)]
        frontier = {tuple(range(1, arity + 1))}
        seen: set = set()
        for _ in range(MAX_LEN):
            frontier = {compose(f, o) for f in frontier for o in ops} - seen
            seen |= frontier
        _cache[arity] = sorted(seen)
    return _cache[arity]


def holds(world, cond) -> bool:
    k = cond["kind"]
    if k == "always":
        return True
    v = world[cond["handle"]]
    if k == "if_empty":
        return v == 0
    if k == "unless_empty":
        return v != 0
    if k == "if_holds":
        return v == cond["sym"]
    if k == "unless_holds":
        return v != cond["sym"]
    raise ValueError(k)


def act(world: list, action, mapping) -> None:
    if action.get("negated"):
        return
    vec = mapping[action["verb"]]
    args = action["args"]
    vals = [world[a] for a in args]
    for j, c in enumerate(vec):
        world[args[j]] = 0 if c == 0 else vals[c - 1]


def run(world, ast, mapping) -> tuple:
    w = list(world)
    for cl in ast["clauses"]:
        if holds(w, cl["condition"]):
            act(w, cl["action"], mapping)
        elif cl.get("otherwise"):
            act(w, cl["otherwise"], mapping)
    return tuple(w)


def calls(ast):
    for cl in ast["clauses"]:
        yield cl["action"]
        if cl.get("otherwise"):
            yield cl["otherwise"]


def arity_ok(ast, mapping) -> bool:
    return all(a["verb"] in mapping and len(mapping[a["verb"]]) == len(a["args"]) for a in calls(ast))


def expansions(obs) -> list:
    choices = [range(7) if v < 0 else (v,) for v in obs]
    if sum(v < 0 for v in obs) > 4:
        return []
    return [tuple(c) for c in itertools.product(*choices)]


def lawful_ok(ev, mapping) -> bool:
    ast = ev["parsed_hint_d3_ast"]
    if not arity_ok(ast, mapping):
        return False
    return any(all(o < 0 or o == s for o, s in zip(ev["final_obs"], run(w, ast, mapping))) for w in expansions(ev["initial_obs"]))


def noisy_ll(ev, mapping, eps):
    ast = ev["parsed_hint_d3_ast"]
    if not arity_ok(ast, mapping):
        return None
    lls = []
    for w in expansions(ev["initial_obs"]):
        out = run(w, ast, mapping)
        lls.append(sum(math.log(1 - eps) if o == s else math.log(eps / 6) for o, s in zip(ev["final_obs"], out) if o >= 0))
    if not lls:
        return None
    m = max(lls)
    return m + math.log(sum(math.exp(x - m) for x in lls) / len(lls))


def solve(ep) -> dict:
    """Returns {world: probability}. Reads only observable fields."""
    seen_ids: dict = {}
    lawful, noisy = [], []
    feedback = {f["event_id"]: f["final_obs"] for f in ep.get("feedback_events") or []}
    for ev in ep["support_events"]:
        auth = ev["source_authority"]
        if auth == "CONFLICT":
            return {}
        sig = json.dumps([ev["prompt_text"], ev["initial_obs"], ev["final_obs"]])
        if ev["event_id"] in seen_ids:
            if seen_ids[ev["event_id"]] != sig:
                return {}
            continue
        seen_ids[ev["event_id"]] = sig
        if auth in ("WITHHELD", "SHAM"):
            continue
        fin = ev["final_obs"] if ev["final_obs"] is not None else feedback.get(ev["event_id"])
        if fin is None:
            continue
        (noisy if auth == "NOISY_OBS" else lawful).append({**ev, "final_obs": fin})

    q = ep["query"]
    q_ast = q["parsed_hint_d3_ast"]
    arities: dict = {}
    for ev in lawful + noisy + [{"parsed_hint_d3_ast": q_ast}]:
        for a in calls(ev["parsed_hint_d3_ast"]):
            arities[a["verb"]] = max(arities.get(a["verb"], 0), len(a["args"]))
    verbs = ep["nonce_verbs"]
    max_arity = max(arities.values(), default=0)

    candidates: dict = {}
    if max_arity <= 2 and len(verbs) <= 4:
        for perm in itertools.permutations(("COPY", "MOVE", "SWAP", "CLEAR"), len(verbs)):
            m = {v: PRIM_BY_NAME[p] for v, p in zip(verbs, perm)}
            if arity_ok(q_ast, m) and all(lawful_ok(e, m) for e in lawful):
                candidates[tuple(sorted(m.items()))] = m
    if max_arity >= 3 or not candidates:
        candidates = {}
        comp = sorted(v for v, a in arities.items() if a >= 3) or sorted(v for v, a in arities.items() if a == 2)
        for cv in comp:
            rest = [v for v in verbs if v != cv]
            prim_maps = []
            for perm in itertools.permutations(("COPY", "MOVE", "SWAP", "CLEAR"), len(rest)):
                if any(v in arities and arities[v] != len(PRIM_BY_NAME[p]) for v, p in zip(rest, perm)):
                    continue
                m = {v: PRIM_BY_NAME[p] for v, p in zip(rest, perm)}
                if all(lawful_ok(e, m) for e in lawful if all(a["verb"] != cv for a in calls(e["parsed_hint_d3_ast"]))):
                    prim_maps.append(m)
            for pm in prim_maps or ([{}] if not rest else []):
                for vec in composite_space(arities[cv]):
                    m = {**pm, cv: vec}
                    if arity_ok(q_ast, m) and all(lawful_ok(e, m) for e in lawful):
                        candidates[tuple(sorted(m.items()))] = m
    if not candidates:
        return {}

    eps = min(max(ep.get("eps_noise") or 0.10, 1e-6), 0.49)
    scored = []
    for m in candidates.values():
        ll = 0.0
        for e in noisy:
            x = noisy_ll(e, m, eps)
            if x is None:
                ll = None
                break
            ll += x
        if ll is not None:
            scored.append((m, ll))
    if not scored:
        return {}
    top = max(s for _, s in scored)
    z = sum(math.exp(s - top) for _, s in scored)
    dist: dict = {}
    inits = expansions(q["initial_obs"])
    for m, s in scored:
        p = math.exp(s - top) / z
        if p <= 1e-12 or not inits:
            continue
        for w in inits:
            out = run(w, q_ast, m)
            dist[out] = dist.get(out, 0.0) + p / len(inits)
    total = sum(dist.values())
    return {k: v / total for k, v in dist.items()} if total else {}


def truth_world(ep):
    ev = ep["evaluator_only"]
    mapping = {}
    for verb, kind in ev["hidden_mapping"].items():
        if kind == "COMPOSITE":
            d = ev["hidden_composite_def"]
            vec = tuple(range(1, d["arity"] + 1))
            for op in d["ops"]:
                (name, a), = op.items()
                a = a if isinstance(a, list) else [a]
                vec = compose(vec, op_vector(d["arity"], name, *a))
            mapping[verb] = vec
        else:
            mapping[verb] = PRIM_BY_NAME[kind]
    q = ep["query"]
    if any(v < 0 for v in q["initial_obs"]) or not arity_ok(q["parsed_hint_d3_ast"], mapping):
        return None
    return run(q["initial_obs"], q["parsed_hint_d3_ast"], mapping)


def main() -> None:
    summary, mismatches = {}, []
    for split in ("train", "dev", "select", "stress"):
        probe = {r["episode_id"]: r for r in map(json.loads, open(PROBE / f"s0probe_{split}.jsonl", encoding="utf-8"))}
        c = Counter()
        max_abs = 0.0
        for line in open(POPS / f"ae02_{split}.jsonl", encoding="utf-8"):
            ep = json.loads(line)
            mine = solve(ep)
            rust = {tuple(w): p for w, p in probe[ep["episode_id"]]["dist"]}
            c["n"] += 1
            noisy = ep["stratum"] == "stress_noisy_composite"
            c["noisy_composite_n"] += noisy
            support_ok = set(mine) == set(rust)
            diff = max((abs(mine.get(k, 0) - rust.get(k, 0)) for k in set(mine) | set(rust)), default=0.0)
            max_abs = max(max_abs, diff)
            c["support_match_rust"] += support_ok
            c["posterior_match_1e-9"] += diff <= 1e-9
            c["noisy_composite_posterior_match"] += noisy and diff <= 1e-9
            c["support_match_evaluator_label"] += sorted(map(list, mine)) == ep["evaluator_only"]["expected_world_states"]
            if (not support_ok or diff > 1e-9) and len(mismatches) < 20:
                mismatches.append({"split": split, "episode_id": ep["episode_id"], "mine": len(mine), "rust": len(rust), "max_abs": diff})
            tw = truth_world(ep)
            if tw is not None and not any(e["source_authority"] == "CONFLICT" for e in ep["support_events"]):
                c["truth_checkable"] += 1
                c["truth_in_support"] += tw in mine
                if mine:
                    best = max(mine.values())
                    modes = [k for k, v in mine.items() if v >= best - 1e-12]
                    c["truth_is_unique_map"] += modes == [tw]
                    c["support_is_singleton"] += len(mine) == 1
                    c["singleton_equals_truth"] += len(mine) == 1 and tw in mine
                if noisy:
                    c["noisy_composite_truth_checkable"] += 1
                    c["noisy_composite_truth_is_unique_map"] += bool(mine) and modes == [tw]
                    c["noisy_composite_support_size_sum"] += len(mine)
                    c["noisy_composite_map_mass_sum_x1000"] += int(round(1000 * mine.get(tw, 0.0)))
        summary[split] = {**c, "max_abs_posterior_difference": max_abs}
        print(split, json.dumps(summary[split]))
    out = {"schema": "ae02r.r3_independent_posterior/1", "splits": summary, "first_mismatches": mismatches,
           "evaluator_label_provenance": "population_gen.rs solve_episode_fields assigns expected_world_states from ExactS0v2Machine itself"}
    (HERE / "receipts" / "R3-INDEPENDENT-POSTERIOR-RECEIPT.json").write_text(json.dumps(out, indent=1), encoding="utf-8")


if __name__ == "__main__":
    main()
