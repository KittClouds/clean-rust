"""Per-rule, per-history tables for the reference-code study.

    python -I -B -X utf8 knowledge.py <receipts-dir> [...]

Each directory holds `libraries.jsonl` and one `<set>.jsonl` per task set. Ratios are paired
geometric means over tasks of search plus certified confirmation, below 1 faster. A rule's figure
is the geometric mean over histories of the per-history ratios; `range` is the least and greatest
history. Answers are compared with `N0`, the better library-free search.
"""
import json
import math
import pathlib
import random
import sys

def geo(values):
    values = list(values)
    return math.exp(sum(map(math.log, values)) / len(values)) if values else float("nan")


def load(path):
    tasks = {}
    for line in path.read_text(encoding="utf-8").splitlines():
        r = json.loads(line)
        r["us"] = r["search_us"] + r["cert_us"]
        tasks.setdefault(r["task"], {})[r["arm"]] = r
    return list(tasks.values())


def aliases(root):
    out = {}
    for line in (root / "libraries.jsonl").read_text(encoding="utf-8").splitlines():
        r = json.loads(line)
        if "library" in r:
            out[r["library"]] = r["arm"]
    return out


def compare(tasks, arm, base="N0"):
    """One arm against one baseline on one set."""
    r = [t[arm]["us"] / t[base]["us"] for t in tasks]
    same = [t[arm]["us"] / t[base]["us"] for t in tasks if t[arm]["survivor_key"] == t[base]["survivor_key"]]
    return {
        "ratio": geo(r),
        "total": sum(t[arm]["us"] for t in tasks) / sum(t[base]["us"] for t in tasks),
        "same": geo(same), "same_n": len(same),
        "correct": sum(t[arm]["correct"] for t in tasks),
        "wrong": sum(t[arm]["classes"] == 1 and not t[arm]["holds_target"] for t in tasks),
        "gained": sum(t[arm]["correct"] and not t[base]["correct"] for t in tasks),
        "lost": sum(t[base]["correct"] and not t[arm]["correct"] for t in tasks),
        "new_wrong": sum(t[arm]["classes"] == 1 and not t[arm]["holds_target"]
                         and not (t[base]["classes"] == 1 and not t[base]["holds_target"]) for t in tasks),
        "lost_held": sum(t[base]["holds_target"] and not t[arm]["holds_target"] for t in tasks),
        "calls": sum(t[arm]["calls"] for t in tasks) / len(tasks),
    }


def interval(tasks, arms, base, draws=2000, seed=1):
    """95% interval for the geometric mean over histories and tasks, resampling tasks."""
    rng = random.Random(seed)
    logs = [sum(math.log(t[a]["us"] / t[base]["us"]) for a in arms) / len(arms) for t in tasks]
    means = sorted(sum(rng.choices(logs, k=len(logs))) / len(logs) for _ in range(draws))
    return math.exp(means[int(draws * 0.025)]), math.exp(means[int(draws * 0.975)])


def rules_of(names):
    """Rule names in the order the run recorded them."""
    return list(dict.fromkeys(n.split(".", 1)[1] for n in names))


def against(tasks, names, source, base_rule):
    """Each rule's library against the same history's library under `base_rule`."""
    out = {}
    for rule in rules_of(names):
        pairs = [(names[n], names.get(f"{n.split('.')[0]}.{base_rule}")) for n in names
                 if n.split(".", 1)[1] == rule and n.split(".")[0].rstrip("0123456789") == source]
        pairs = [(a, b) for a, b in pairs if a in tasks[0] and b in tasks[0]]
        if pairs and rule != base_rule:
            out[rule] = geo(compare(tasks, a, b)["ratio"] for a, b in pairs)
    return out


def per_rule(tasks, names, source, base, out):
    print(f"\n  {source}<history>.<rule>* against {base}")
    print(f"  {'rule':12} {'ratio':>6} {'interval (tasks)':>16} {'history range':>15} {'total':>6} {'same':>6} "
          f"{'correct':>7} {'wrong':>5} {'new wrong':>9} {'lost':>5} {'calls':>6}")
    histories = sorted({n.split(".")[0][len(source):] for n in names
                        if n.startswith(source) and n[len(source):].split(".")[0].isdigit()})
    for rule in rules_of(names):
        arms = [names.get(f"{source}{h}.{rule}") for h in histories]
        arms = [a for a in arms if a and a in tasks[0]]
        if not arms:
            continue
        per = [compare(tasks, a, base) for a in arms]
        lo, hi = interval(tasks, arms, base)
        mean = lambda k: sum(p[k] for p in per) / len(per)
        spread = [round(p["ratio"], 3) for p in per]
        row = {"ratio": geo(p["ratio"] for p in per), "histories": [round(p["ratio"], 3) for p in per]}
        out[f"{source}.{rule}.vs.{base}"] = dict(row, per=per, interval=[lo, hi])
        print(f"  {rule:12} {row['ratio']:6.3f} {f'[{lo:.3f}, {hi:.3f}]':>16} "
              f"{min(spread):7.3f}..{max(spread):.3f} {geo(p['total'] for p in per):6.3f} "
              f"{geo(p['same'] for p in per):6.3f} {mean('correct'):7.1f} {mean('wrong'):5.1f} "
              f"{mean('new_wrong'):9.1f} {mean('lost'):5.1f} {mean('calls'):6.0f}")


def main():
    for root in map(pathlib.Path, sys.argv[1:]):
        names = aliases(root)
        report = {}
        for path in sorted(root.glob("*.jsonl")):
            if path.name == "libraries.jsonl":
                continue
            tasks = load(path)
            n0 = compare(tasks, "N0")
            print(f"\n== {root.name} / {path.stem}: {len(tasks)} tasks; N0 correct {n0['correct']}, "
                  f"single wrong {n0['wrong']}; N0 against S0 {compare(tasks, 'N0', 'S0')['ratio']:.3f}")
            claims = {}
            for t in tasks:
                claims[t["N0"]["claim"]] = claims.get(t["N0"]["claim"], 0) + 1
            print(f"  N0 answers by label: {claims}")
            sets = report.setdefault(path.stem, {})
            sources = {n.split(".")[0].rstrip("0123456789") for n in names}
            for source in ("B", "AB"):
                if source in sources:
                    per_rule(tasks, names, source, "N0", sets)
                    for base_rule in ("preq", "prequential"):
                        paired = against(tasks, names, source, base_rule)
                        if paired:
                            sets[f"{source}.vs.{base_rule}"] = paired
                            print(f"    against {source}.{base_rule}: "
                                  + ", ".join(f"{k} {v:.3f}" for k, v in paired.items()))
                    for rule in rules_of(names):
                        base = names.get(f"A.{rule}")
                        if source == "AB" and base in tasks[0]:
                            arms = [names[n] for n in names
                                    if n.startswith("AB") and n.endswith("." + rule) and names[n] in tasks[0]]
                            ratio = geo(compare(tasks, a, base)["ratio"] for a in arms)
                            sets[f"AB.{rule}.vs.A"] = ratio
                            print(f"    AB.{rule} against A.{rule}: {ratio:.3f}")
            for rule in rules_of(names):
                arm = names.get(f"A.{rule}")
                if arm in tasks[0]:
                    c = compare(tasks, arm)
                    print(f"    A.{rule} alone against N0: {c['ratio']:.3f}, correct {c['correct']}, wrong {c['wrong']}")
        (root / "analysis.json").write_text(json.dumps(report, indent=1) + "\n", encoding="utf-8", newline="\n")


main()
