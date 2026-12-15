"""Frozen adjudication of the GR-04 terminal contract (GR04-TERMINAL-CONTRACT.md).

Reads the files a seed directory holds. It computes; it never runs an arm.

    python -I adjudicate.py <seed-dir> [<seed-dir> ...] [--out adjudication.json]
"""
import argparse
import json
import math
import pathlib

GATED = ("B0", "B2", "P")
ELIGIBLE = (("beneficial", None), ("irrelevant", None), ("harmful", "near-miss"), ("harmful", "cost-level-competitor"))
UNIDENTIFIED_BY_DESIGN = ("observational-mimic", "sharing-pattern")
CLASSES = {"beneficial": 32, "irrelevant": 32, "harmful": 32, "ambiguous": 32}


def load(path):
    return json.loads(pathlib.Path(path).read_text(encoding="utf-8"))


def load_rows(path):
    return [json.loads(x) for x in pathlib.Path(path).read_text(encoding="utf-8").splitlines() if x]


def identified_map(certs):
    """A certificate that needed sampled equivalence is not a certificate."""
    return {c["task"]: bool(c["identified"]) and not c["equivalence_sampled"] for c in certs}


def validity(certs):
    """Seed validity from reference certificates alone. `defect` halts the campaign; it is never a
    reason to replace a seed."""
    ident = identified_map(certs)
    defects, shortfalls, strata = [], [], {}
    for name, size in CLASSES.items():
        found = sum(c["class"] == name for c in certs)
        if found != size:
            defects.append(f"class {name} has {found} tasks, expected {size}")
    for c in certs:
        if c["consistent"] < 1:
            defects.append(f"{c['task']}: no consistent program, although the target is in the universe")
        if c["kind"] in UNIDENTIFIED_BY_DESIGN and ident[c["task"]]:
            defects.append(f"{c['task']}: certified identified, although built to be unidentifiable")
    for cls, kind in ELIGIBLE:
        group = [c for c in certs if c["class"] == cls and (kind is None or c["kind"] == kind)]
        name = kind or cls
        got, need = sum(ident[c["task"]] for c in group), math.ceil(0.9 * len(group))
        strata[name] = {"tasks": len(group), "identified": got, "required": need}
        if not group or got < need:
            shortfalls.append(name)
    return {"valid": not defects and not shortfalls, "defects": defects, "shortfalls": shortfalls, "strata": strata}


def geometric(rows, arm, pairs):
    if not pairs:
        return None
    logs = [math.log(rows[arm][t]["evaluated"] / rows["B0"][t]["evaluated"]) for t in pairs]
    return math.exp(sum(logs) / len(logs))


def total(rows, arm, tasks):
    return sum(rows[arm][t]["evaluated"] for t in tasks) / sum(rows["B0"][t]["evaluated"] for t in tasks)


def adjudicate_seed(directory):
    directory = pathlib.Path(directory)
    certs = load(directory / "w4-certificates.json")
    acquisition = load(directory / "w1-acquisition.json")
    ident = identified_map(certs)
    meta = {c["task"]: c for c in certs}
    rows = {}
    for r in load_rows(directory / "w4-rows.jsonl"):
        rows.setdefault(r["arm"], {})[r["task"]] = r
    for arm in GATED:
        assert set(rows[arm]) == set(meta), f"arm {arm} does not cover the certified tasks"
    every = list(meta)
    beneficial = [t for t in every if meta[t]["class"] == "beneficial"]

    def resolved(arm, t):
        return rows[arm][t]["correct"]

    def pairs(arms, tasks):
        return [t for t in tasks if ident[t] and all(resolved(a, t) for a in arms)]

    def truncated(arm, tasks):
        return [t for t in tasks if rows[arm][t]["outcome"] in ("INCOMPLETE", "EXHAUSTED")]

    bits = {m["method"]: m["total_bits"] for m in acquisition["methods"] if "total_bits" in m}
    claims = {}

    def claim(name, passed, values, population=None, stratum=()):
        lost = truncated("B2", stratum)
        state = "NOT_ESTABLISHED" if lost else ("PASS" if passed else "FAIL")
        claims[name] = {"verdict": state, "values": values, "population": population, "truncated_B2": lost}

    t1 = bits["B2"] / bits["B0"]
    claim("T1", t1 <= 0.80, {"B2_bits": bits["B2"], "B0_bits": bits["B0"], "ratio": t1})

    p = pairs(("B0", "B2"), beneficial)
    g, s = geometric(rows, "B2", p), total(rows, "B2", beneficial)
    claim("T2", bool(p) and g <= 0.25 and s <= 0.50, {"geometric": g, "total": s},
          {"pairs": len(p), "tasks_in_total": len(beneficial)}, beneficial)

    lost = [t for t in every if ident[t] and resolved("B0", t) and not resolved("B2", t)]
    claim("T3", not lost, {"lost_resolutions": lost}, {"identified": sum(ident.values())}, every)

    p3 = pairs(("B0", "B2", "P"), every)
    values = {"B2_geometric": geometric(rows, "B2", p3), "P_geometric": geometric(rows, "P", p3),
              "B2_total": total(rows, "B2", every), "P_total": total(rows, "P", every)}
    claim("T4", bool(p3) and values["B2_geometric"] < values["P_geometric"] and values["B2_total"] < values["P_total"],
          values, {"pairs": len(p3), "tasks_in_total": len(every), "truncated_P": len(truncated("P", every))}, every)

    p = pairs(("B0", "B2"), every)
    g, s = geometric(rows, "B2", p), total(rows, "B2", every)
    claim("T5", bool(p) and g <= 0.75 and s <= 1.00, {"geometric": g, "total": s},
          {"pairs": len(p), "tasks_in_total": len(every)}, every)

    # Correctness requirement C1: no arm contradicts a certificate.
    contradictions = [
        {"arm": a, "task": t, "outcome": rows[a][t]["outcome"]}
        for a in rows for t in every
        if ident[t] and (rows[a][t]["outcome"] == "MINIMAL_AMBIGUOUS"
                         or rows[a][t]["outcome"] == "EXHAUSTED"
                         or (rows[a][t]["outcome"] == "MINIMAL_CONSISTENT" and not rows[a][t]["holds_target"]))
    ]
    # Correctness requirement C2: every library rebuilds the history.
    path = directory / "reconstruction.json"
    reconstruction = load(path) if path.exists() else None
    c2 = "NOT_RECORDED" if reconstruction is None else (
        "PASS" if reconstruction and all(x["passed"] == x["checks"] for x in reconstruction) else "FAIL")

    # Harm on unidentified tasks: a unique minimum-cost selection that is not the target.
    harm = {}
    for a in rows:
        wrong = [t for t in every if not ident[t] and rows[a][t]["outcome"] == "MINIMAL_CONSISTENT"
                 and not rows[a][t]["holds_target"]]
        right = sum(not ident[t] and resolved(a, t) for t in every)
        by_kind = {}
        for t in wrong:
            by_kind[meta[t]["kind"]] = by_kind.get(meta[t]["kind"], 0) + 1
        harm[a] = {"unidentified": sum(not ident[t] for t in every), "incorrect_unique": len(wrong),
                   "incorrect_unique_where_B0_was_ambiguous": sum(rows["B0"][t]["outcome"] == "MINIMAL_AMBIGUOUS" for t in wrong),
                   "correct_unique": right, "by_kind": by_kind}

    arms = {}
    for a, by_task in rows.items():
        values = by_task.values()
        arms[a] = {k: sum(r[k] for r in values) for k in
                   ("evaluated", "generated", "expansions", "k0_steps", "wall_seconds", "recruit_seconds")}
        arms[a].update({
            "incomplete": sum(r["outcome"] == "INCOMPLETE" for r in values),
            "exhausted": sum(r["outcome"] == "EXHAUSTED" for r in values),
            "sampled_equivalence": sum(bool(r["classes_sampled"]) for r in values),
            "total_ratio": total(rows, a, every),
            "geometric_ratio_own_pairs": geometric(rows, a, pairs(("B0", a), every)),
            "own_pairs": len(pairs(("B0", a), every)),
        })

    # Lifecycle. Each arm is charged the procedure that produced its library. The exhaustive run
    # that certifies the bounded optimum is its own line and is never charged to B2 or B3.
    seconds = {m["method"]: m["seconds"] + acquisition["discovery_seconds"]
               for m in acquisition["methods"] if "seconds" in m}
    optimum_path = directory / "b3-optimum.json"
    optimum = load(optimum_path) if optimum_path.exists() else None
    charged = [(a, a, seconds[a]) for a in ("B1", "B2", "B3", "B4") if a in seconds and a in rows]
    if optimum is not None:
        charged.append(("B3-exhaustive-certification", "B3", optimum["seconds"] + acquisition["discovery_seconds"]))
    lifecycle = []
    for label, arm, cost in charged:
        entry = {"line": label, "execution_arm": arm, "acquisition_seconds": cost}
        for name, tasks in (("beneficial", beneficial), ("mixed", every)):
            saved = sum(rows["B0"][t]["wall_seconds"] - rows[arm][t]["wall_seconds"] - rows[arm][t]["recruit_seconds"]
                        for t in tasks) / len(tasks)
            fewer = sum(rows["B0"][t]["evaluated"] - rows[arm][t]["evaluated"] for t in tasks) / len(tasks)
            entry[name] = {"mean_seconds_saved_per_task": saved, "mean_candidates_saved_per_task": fewer,
                           "break_even_tasks": math.ceil(cost / saved) if saved > 0 else "never"}
        lifecycle.append(entry)

    certificate_optimum = None
    if optimum is not None:
        certificate_optimum = {"complete": not optimum["search_incomplete"], "score": optimum["score"],
                               "B2_bits": bits["B2"], "B3_bits": bits.get("B3"),
                               "B2_is_optimal": None if optimum["search_incomplete"] else bits["B2"] == optimum["score"]}

    return {"directory": directory.name, "validity": validity(certs), "claims": claims,
            "correctness": {"C1": "PASS" if not contradictions else "FAIL", "C1_contradictions": contradictions, "C2": c2},
            "harm_on_unidentified": harm, "arms": arms, "lifecycle": lifecycle,
            "optimum": certificate_optimum}


def disposition(seeds):
    """Combines seeds. A claim passes only if it passes on every one of three valid seeds; nothing is
    pooled."""
    valid = [s for s in seeds if s["validity"]["valid"]]
    if any(s["validity"]["defects"] for s in seeds):
        return {"label": "HALTED_HARNESS_DEFECT", "claims": {}}
    if any(s["correctness"]["C1"] == "FAIL" or s["correctness"]["C2"] != "PASS" for s in valid):
        return {"label": "CORRECTNESS_FAILED", "claims": {}}
    if len(valid) != 3:
        return {"label": "INCONCLUSIVE", "claims": {}, "valid_seeds": len(valid)}
    claims = {name: "PASS" if all(s["claims"][name]["verdict"] == "PASS" for s in valid) else "NOT_PASSED"
              for name in ("T1", "T2", "T3", "T4", "T5")}
    if all(v == "PASS" for v in claims.values()):
        label = "QUALIFIED"
    elif all(claims[c] == "PASS" for c in ("T1", "T2", "T3", "T4")):
        label = "QUALIFIED_SCOPED_WITHOUT_MIXED_NET_UTILITY"
    else:
        label = "CHARACTERIZED"
    return {"label": label, "claims": claims}


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("seed_dirs", nargs="+")
    ap.add_argument("--out")
    a = ap.parse_args()
    seeds = [adjudicate_seed(d) for d in a.seed_dirs]
    result = {"seeds": seeds, "disposition": disposition(seeds)}
    text = json.dumps(result, indent=2) + "\n"
    if a.out:
        pathlib.Path(a.out).write_text(text, encoding="utf-8", newline="\n")
    else:
        print(text)


if __name__ == "__main__":
    main()
