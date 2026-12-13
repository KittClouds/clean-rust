#!/usr/bin/env python3
"""Check an output file against SPEC.md.

    python -I validate.py tasks-seed1.jsonl [--seed 1]

The rule checks use their own parser and evaluator and do not call the
generator. With --seed, the generator is also imported to check determinism
and the design intentions that are not visible in the file (decoys, aliases).
"""

import collections
import importlib.util
import itertools
import json
import os
import sys

sys.dont_write_bytecode = True

ARITY = {"P": 1, "V": 1, "Q": 2, "R": 2, "U": 2}
STRATA = ["shallow", "deep", "computation", "families", "overlap", "evidence"]
KEYS = ["id", "stratum", "family", "predicates", "entities", "max_size",
        "target", "worlds", "evidence"]
BITS = {"T": (1, 0), "F": (0, 1), "B": (1, 1), "N": (0, 0)}

errors = []


def check(ok, where, message):
    if not ok:
        errors.append("%s: %s" % (where, message))


def freeze(e):
    """Order-independent form of a JSON expression."""
    (tag, body), = e.items()
    if tag == "atom":
        return ("atom",) + tuple(body)
    if tag == "not":
        return ("not", freeze(body))
    return (tag, tuple(sorted(map(freeze, body), key=repr)))


def cost(e, where, preds, entities):
    check(isinstance(e, dict) and len(e) == 1, where, "node must have one key")
    (tag, body), = e.items()
    if tag == "atom":
        pred, args = body[0], body[1:]
        check(pred in preds, where, "predicate outside vocabulary " + pred)
        check(len(args) == ARITY.get(pred), where, "bad arity")
        check(all(a in entities for a in args), where, "unknown entity")
        return 1
    if tag == "not":
        check(list(body) == ["atom"], where, "not applied to a non-atom")
        return 1 + cost(body, where, preds, entities)
    check(tag in ("and", "or"), where, "unknown operator " + tag)
    check(2 <= len(body) <= 4, where, "operand count")
    check(all(tag not in c for c in body), where, "unflattened " + tag)
    check(len({freeze(c) for c in body}) == len(body), where, "repeated operand")
    return 1 + sum(cost(c, where, preds, entities) for c in body)


def value(e, world):
    """world: atom tuple -> (support, opposition)."""
    (tag, body), = e.items()
    if tag == "atom":
        return world[tuple(body)]
    if tag == "not":
        s, o = value(body, world)
        return o, s
    vals = [value(c, world) for c in body]
    if tag == "and":
        return (int(all(v[0] for v in vals)), int(any(v[1] for v in vals)))
    return (int(any(v[0] for v in vals)), int(all(v[1] for v in vals)))


def statuses(e, evidence, n):
    table = {tuple(k.split(" ")): v for k, v in evidence.items()}
    return [value(e, {a: BITS[v[w]] for a, v in table.items()}) for w in range(n)]


def atoms(e):
    (tag, body), = e.items()
    if tag == "atom":
        return [tuple(body)]
    if tag == "not":
        return atoms(body)
    return [a for c in body for a in atoms(c)]


def has(e, wanted):
    (tag, body), = e.items()
    if tag == wanted:
        return True
    if tag == "atom":
        return False
    kids = [body] if tag == "not" else body
    return any(has(c, wanted) for c in kids)


def height(e):
    (tag, body), = e.items()
    if tag == "atom":
        return 1
    if tag == "not":
        return height(body)
    return 1 + max(height(c) for c in body)


def validate(tasks):
    check(len(tasks) == 6 * 32, "file", "expected 192 tasks, got %d" % len(tasks))
    per = collections.Counter(t["stratum"] for t in tasks)
    check(per == collections.Counter({s: 32 for s in STRATA}), "file", "strata %r" % per)
    check(len({t["id"] for t in tasks}) == len(tasks), "file", "duplicate ids")
    seen_locals = collections.Counter()
    rare = 0
    for t in tasks:
        w = t.get("id", "?")
        check(list(t) == KEYS, w, "keys %r" % list(t))
        preds, ents, n = t["predicates"], t["entities"], t["worlds"]
        check(1 <= len(preds) <= 3 and len(set(preds)) == len(preds), w, "predicates")
        check(all(p in ARITY for p in preds), w, "unknown predicate")
        rare += bool({"U", "V"} & set(preds))
        check(ents[0] == "hub" and ents.count("hub") == 1, w, "hub")
        check(2 <= len(ents) - 1 <= 5 and len(set(ents)) == len(ents), w, "entity count")
        check(not ({"a", "b", "c", "d"} & set(ents)), w, "reserved entity name")
        seen_locals.update(ents[1:])
        check(t["max_size"] in (5, 6, 7), w, "max_size")
        c = cost(t["target"], w, preds, ents)
        check(c <= t["max_size"], w, "cost %d exceeds max_size" % c)
        if t["stratum"] == "shallow":
            check(c <= 4, w, "shallow cost %d" % c)
        if t["stratum"] == "deep":
            check(c in (6, 7), w, "deep cost %d" % c)
        check(isinstance(n, int) and 8 <= n <= 48, w, "worlds")
        want = {" ".join((p,) + args) for p in preds
                for args in itertools.product(ents, repeat=ARITY[p])}
        check(set(t["evidence"]) == want, w, "evidence keys are not all ground atoms")
        check(all(len(v) == n and set(v) <= set("TFBN") for v in t["evidence"].values()),
              w, "evidence string")
        check(bool(t["family"]), w, "family missing")
        got = statuses(t["target"], t["evidence"], n)
        check(len(set(got)) > 1, w, "target status is constant")
    check(all(v == 1 for v in seen_locals.values()), "file", "local names reused")
    check(rare * 6 <= len(tasks), "file", "U/V used in %d tasks" % rare)
    return rare


def report(tasks, rare):
    print("tasks using U or V: %d of %d" % (rare, len(tasks)))
    print("stratum      cost histogram                  max_size      not and  or  hub rep  depth   worlds")
    for s in STRATA:
        group = [t for t in tasks if t["stratum"] == s]
        costs, depths, sizes = collections.Counter(), collections.Counter(), collections.Counter()
        flags = collections.Counter()
        for t in group:
            e = t["target"]
            costs[cost(e, t["id"], t["predicates"], t["entities"])] += 1
            sizes[t["max_size"]] += 1
            depths[height(e)] += 1
            for tag in ("not", "and", "or"):
                flags[tag] += has(e, tag)
            flags["hub"] += any("hub" in a[1:] for a in atoms(e))
            flags["rep"] += any(len(a) == 3 and a[1] == a[2] for a in atoms(e))
        ws = [t["worlds"] for t in group]
        print("%-12s %-31s %-13s %3d %3d %3d %4d %3d  %s  %d-%d" % (
            s, dict(sorted(costs.items())), "/".join(str(sizes[k]) for k in (5, 6, 7)),
            flags["not"], flags["and"], flags["or"], flags["hub"], flags["rep"],
            "/".join(str(depths[k]) for k in (1, 2, 3)), min(ws), max(ws)))


def neighbour_report(tasks, gen):
    """How well does the evidence separate each target from single edits of it?"""
    print("\nsingle-edit neighbours not equivalent to the target but agreeing on every world:")
    for s in STRATA:
        total = blind = affected = 0
        for t in (t for t in tasks if t["stratum"] == s):
            target = parse(t["target"])
            table = {tuple(k.split(" ")): v for k, v in t["evidence"].items()}
            cols = {}
            for a, v in table.items():
                cols[a] = (sum(BITS[x][0] << i for i, x in enumerate(v)),
                           sum(BITS[x][1] << i for i, x in enumerate(v)))
            truth = gen.evaluate(target, cols)
            missed = 0
            near = list(gen.structural_mutants(target))
            near += list(gen.atom_mutants(target, t["predicates"], t["entities"]))
            for m in near:
                if not gen.equivalent(target, m):
                    total += 1
                    missed += gen.evaluate(m, cols) == truth
            blind += missed
            affected += bool(missed)
        print("  %-12s %5d of %5d neighbours, in %d tasks" % (s, blind, total, affected))


def parse(e):
    (tag, body), = e.items()
    if tag == "atom":
        return ("lit", False, tuple(body))
    if tag == "not":
        return ("lit", True, tuple(body["atom"]))
    return (tag, tuple(parse(c) for c in body))


def intent_checks(path, seed):
    spec = importlib.util.spec_from_file_location(
        "generate", os.path.join(os.path.dirname(os.path.abspath(__file__)), "generate.py"))
    gen = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(gen)
    lines, meta = gen.generate(seed)
    with open(path, "rb") as handle:
        data = handle.read()
    check(gen.render(lines).encode("utf-8") == data, "file", "regeneration differs")

    by_id = {t["id"]: t for t in lines}
    agreement, shares = [], collections.defaultdict(list)
    for info in meta:
        t = by_id[info["id"]]
        n = t["worlds"]
        got = statuses(t["target"], t["evidence"], n)
        if "decoy" in info:
            other = statuses(info["decoy"], t["evidence"], n)
            same = sum(x == y for x, y in zip(got, other))
            check(same < n, t["id"], "decoy agrees on every world")
            check(same * 2 > n, t["id"], "decoy does not agree on most worlds")
            agreement.append(same / n)
        if "alias" in info:
            x, y = info["alias"]
            check(t["evidence"][x] == t["evidence"][y], t["id"], "alias columns differ")
        if t["stratum"] == "evidence":
            joined = "".join(t["evidence"].values())
            shares[t["family"]].append(
                (joined.count("B") / len(joined), joined.count("N") / len(joined), n))
    print("\noverlap: decoy agrees on %.0f%% to %.0f%% of worlds (mean %.0f%%)"
          % (100 * min(agreement), 100 * max(agreement),
             100 * sum(agreement) / len(agreement)))
    print("evidence conditions (tasks, share B, share N, worlds):")
    for family, rows in shares.items():
        print("  %-30s %d  B %.2f  N %.2f  worlds %d-%d" % (
            family, len(rows), sum(r[0] for r in rows) / len(rows),
            sum(r[1] for r in rows) / len(rows),
            min(r[2] for r in rows), max(r[2] for r in rows)))
    neighbour_report(lines, gen)


def main():
    path = sys.argv[1]
    with open(path, encoding="utf-8") as handle:
        tasks = [json.loads(line) for line in handle]
    rare = validate(tasks)
    report(tasks, rare)
    if "--seed" in sys.argv:
        intent_checks(path, int(sys.argv[sys.argv.index("--seed") + 1]))
    print("\n%d violations" % len(errors))
    for e in errors[:50]:
        print("  " + e)
    return 1 if errors else 0


if __name__ == "__main__":
    sys.exit(main())
