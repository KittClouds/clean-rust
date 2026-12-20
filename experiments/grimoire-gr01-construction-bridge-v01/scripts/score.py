"""GR-01 scorer. Applies the confirmed acceptance criteria. Frozen with the population.

usage: python -I score.py GOLD_CANONICAL OUTPUTS OUT_JSON
"""
import collections
import json
import re
import sys

ABSTAIN = {"AMBIGUOUS", "UNRESOLVED_REFERENCE", "UNKNOWN_CONSTRUCTION",
           "UNSUPPORTED_SEMANTIC_TARGET", "INCOMPLETE"}


def programs(answer):
    return frozenset((p[0], p[1]) for p in answer["programs"])


def exact(gold, answer):
    # A partial program set under INCOMPLETE is not an interpretation claim.
    if gold["outcome"] == "INCOMPLETE":
        return answer["outcome"] == "INCOMPLETE"
    return answer["outcome"] == gold["outcome"] and programs(answer) == programs(gold)


def tree(text):
    tokens = re.findall(r"\(|\)|[^\s()]+", text)

    def read(i):
        if tokens[i] != "(":
            return tokens[i], i + 1
        out, i = [], i + 1
        while tokens[i] != ")":
            node, i = read(i)
            out.append(node)
        return out, i + 1

    return read(0)[0]


def roles(canonical):
    """Multiset of (role, term). Bound variables lose their index."""
    found = collections.Counter()

    def walk(node):
        if not isinstance(node, list):
            return
        if len(node) == 2 and node[0] in ("owner", "property"):
            term = json.dumps(node[1])
            found[(node[0], term if isinstance(node[1], list) else "var")] += 1
        for child in node:
            walk(child)

    walk(tree(canonical))
    return found


def scope(canonical):
    """Quantifier heads and negation in nesting order."""
    def walk(node):
        if not isinstance(node, list) or not node:
            return []
        here = [node[0]] if node[0] in ("exists", "forall", "not", "find") else []
        inner = [x for child in node[1:] for x in walk(child)]
        return here + inner

    return walk(tree(canonical))


def load(path):
    with open(path) as f:
        return [json.loads(line) for line in f]


def main(gold_path, output_path, out_path):
    gold = load(gold_path)
    outputs = {o["id"]: o["methods"] for o in load(output_path)}
    assert len(outputs) == len(gold)
    methods = sorted(outputs[gold[0]["id"]])
    r0 = [g for g in gold if g["stratum"] != "r1"]
    r1 = [g for g in gold if g["stratum"] == "r1"]
    by_id = {g["id"]: g for g in gold}
    report = {}
    for m in methods:
        got = {g["id"]: outputs[g["id"]][m] for g in gold}
        strata = collections.defaultdict(lambda: [0, 0])
        shapes = collections.defaultdict(lambda: [0, 0])
        confusion = collections.Counter()
        for g in gold:
            ok = exact(g, got[g["id"]])
            for table, key in ((strata, g["stratum"]), (shapes, g["stratum"] + "/" + g["shape"])):
                table[key][0] += ok
                table[key][1] += 1
            if g["stratum"] != "r1":
                confusion["%s -> %s" % (g["outcome"], got[g["id"]]["outcome"])] += 1
        role_ok = role_n = bind_ok = bind_n = scope_ok = scope_n = run_ok = run_n = 0
        for g in r0:
            if g["outcome"] != "RESOLVED":
                continue
            action, want, executed = g["programs"][0]
            answer = got[g["id"]]
            only = answer["programs"][0] if len(answer["programs"]) == 1 else None
            expected = roles(want)
            actual = roles(only[1]) if only else collections.Counter()
            if expected:
                role_ok += sum((expected & actual).values())
                role_n += sum(expected.values())
                bind_n += 1
                bind_ok += expected == actual
            if scope(want):
                scope_n += 1
                scope_ok += bool(only) and scope(only[1]) == scope(want)
            run_n += 1
            run_ok += bool(only) and only[2] == executed
        amb = collections.Counter()
        for g in r0:
            if g["outcome"] != "AMBIGUOUS":
                continue
            want, have = programs(g), programs(got[g["id"]])
            amb["cases"] += 1
            amb["expected_recovered"] += len(want & have)
            amb["unexpected_emitted"] += len(have - want)
            amb["legitimate_omitted"] += len(want - have)
            amb["wrongly_resolved"] += got[g["id"]]["outcome"] == "RESOLVED"
        report[m] = {
            "strata": {k: {"exact": v[0], "cases": v[1]} for k, v in sorted(strata.items())},
            "shapes": {k: "%d/%d" % tuple(v) for k, v in sorted(shapes.items())},
            "outcomes_r0": dict(sorted(confusion.items())),
            "role_accuracy": [role_ok, role_n], "binding_accuracy": [bind_ok, bind_n],
            "scope_accuracy": [scope_ok, scope_n], "execution_agreement": [run_ok, run_n],
            "ambiguity": dict(amb),
        }

    # ----- hypotheses, on the construction method -----
    got = {g["id"]: outputs[g["id"]]["construction"] for g in gold}
    pairs = collections.defaultdict(list)
    for g in r0:
        if g["pair"]:
            pairs[(g["pair_kind"], g["pair"])].append(g)

    def kind(name):
        return [v for (k, _), v in pairs.items() if k == name]

    def verdict(supported, not_supported):
        return "NOT_SUPPORTED" if not_supported else "SUPPORTED" if supported else "INCONCLUSIVE"

    hypotheses = {}
    eq = kind("equivalence")
    differ = sum(programs(got[a["id"]]) != programs(got[b["id"]]) for a, b in eq)
    right = sum(all(exact(g, got[g["id"]]) for g in v) for v in eq)
    hypotheses["H1"] = {"pairs": len(eq), "differing": differ, "correct": right,
                        "verdict": verdict(right == len(eq) and not differ, differ > 0)}
    rev = kind("reversal")
    collapsed = sum(bool(programs(got[a["id"]])) and programs(got[a["id"]]) == programs(got[b["id"]])
                    for a, b in rev)
    right = sum(all(exact(g, got[g["id"]]) for g in v)
                and programs(got[v[0]["id"]]) != programs(got[v[1]["id"]]) for v in rev)
    hypotheses["H2"] = {"pairs": len(rev), "collapsed": collapsed, "correct": right,
                        "verdict": verdict(right == len(rev), collapsed > 0)}

    def share(method):
        s = report[method]["strata"]["novel-composition"]
        return s["exact"] / s["cases"]

    novel = share("construction")
    above = novel > share("b0-lookup") and novel > share("b1-positional")
    hypotheses["H3"] = {"construction": novel, "b0": share("b0-lookup"), "b1": share("b1-positional"),
                        "verdict": verdict(novel >= 0.95 and above, novel < 0.80)}
    sc = kind("scope")
    bad = right = separated = 0
    for pair in sc:
        a, b = sorted(pair, key=lambda g: g["shape"])  # every-some, wide-exists
        ga, gb = programs(got[a["id"]]), programs(got[b["id"]])
        bad += bool(ga) and (ga == gb or ga == programs(b) or gb == programs(a))
        right += exact(a, got[a["id"]]) and exact(b, got[b["id"]])
        x, y = got[a["id"]]["programs"], got[b["id"]]["programs"]
        separated += len(x) == 1 and len(y) == 1 and x[0][2] != y[0][2]
    hypotheses["H4"] = {"pairs": len(sc), "collapsed_or_reversed": bad, "exact": right,
                        "worlds_separate": separated,
                        "verdict": verdict(right == len(sc) and separated == len(sc), bad > 0)}
    invented = sum(g["stratum"] == "unknown" and bool(got[g["id"]]["programs"]) for g in r0)
    relabelled = sum(g["outcome"] == "INCOMPLETE" and got[g["id"]]["outcome"] != "INCOMPLETE" for g in r0)
    abstentions = [g for g in r0 if g["outcome"] in ABSTAIN]
    accuracy = sum(got[g["id"]]["outcome"] == g["outcome"] for g in abstentions) / len(abstentions)
    hypotheses["H5"] = {"invented": invented, "relabelled_incompletions": relabelled,
                        "class_cases": len(abstentions), "class_accuracy": accuracy,
                        "verdict": verdict(not invented and not relabelled and accuracy >= 0.95,
                                           invented > 0 or relabelled > 0)}
    matched = 0
    operations = collections.defaultdict(lambda: [0, 0])
    for g in r1:
        answer = got[g["id"]]
        ok = exact(g, answer) and answer["partial"] == (g["operation"] == "partial")
        matched += ok
        operations[g["operation"]][0] += ok
        operations[g["operation"]][1] += 1
        assert g["twin"] in by_id
    hypotheses["H6"] = {"cases": len(r1), "matched": matched,
                        "operations": {k: "%d/%d" % tuple(v) for k, v in sorted(operations.items())},
                        "verdict": verdict(matched == len(r1), matched / len(r1) < 0.90)}

    k0_rejected = sum(outputs[g["id"]]["construction"].get("k0_rejected", 0) for g in gold)
    with open(out_path, "w", newline="\n") as f:
        json.dump({"cases": len(gold), "r0": len(r0), "r1": len(r1), "hypotheses": hypotheses,
                   "programs_rejected_by_k0": k0_rejected, "methods": report}, f, indent=1)
    for h, v in hypotheses.items():
        print(h, v)
    for m in methods:
        print(m, {k: "%d/%d" % (v["exact"], v["cases"]) for k, v in report[m]["strata"].items()})


if __name__ == "__main__":
    main(*sys.argv[1:4])
