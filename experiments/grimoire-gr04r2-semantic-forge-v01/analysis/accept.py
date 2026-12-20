"""Rung IV: acceptance contracts read from `forge accept` receipts.

    python -I -B -X utf8 accept.py <receipts-dir> [<identify-receipts-dir>]

Every contract is computed from the same executed discovery and confirmation, so contracts differ only in
what they run afterwards and in what they are allowed to say. Times are a task's time under a contract
over its library-free search time, as a geometric mean over tasks and histories; intervals resample task
families and histories. `verdict` is a set of distinct meanings: one is a single answer, two or more is
ambiguous.
"""
import itertools
import json
import math
import pathlib
import sys
from collections import Counter, defaultdict

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from recruit import interval  # noqa: E402

HISTORIES = 5
ARMS = ("P", "U", "R")
CONTRACTS = ("first", "rank", "freq", "witness", "least", "settle", "exact", "certify")


def load(directory):
    return {p.stem: [json.loads(line) for line in p.open(encoding="utf-8")]
            for p in sorted(pathlib.Path(directory).glob("*.jsonl")) if p.stem != "libraries"}


def classes(programs):
    return {p[0] for p in programs}


def smallest(programs):
    least = min((p[1] for p in programs), default=None)
    return [p for p in programs if p[1] == least]


def likeliest(programs):
    least = min((p[2] for p in programs), default=None)
    return [p for p in programs if p[2] == least]


def contracts(task, name, history):
    """(set of meanings, time in us, confirmation status) per contract for one arm on one task."""
    arm = task["arms"][f"{name}{history}"]
    exact = classes(task["n0"][history])
    d = arm["d_us"]
    # Identified within the bound, or two meanings (which two does not matter to the verdict).
    bounded = {task["identified"]} if task["identified"] else {"ambiguous", "within the bound"}
    if not arm["hit"]:
        more = 0 if task["n0_wide"] else task["justify_us"]
        out = {c: (exact, d, "exact") for c in CONTRACTS}
        out["certify"] = (bounded, d + task["n0_wn_us"] + more, "certified")
        return out
    found, size, w, below, at = arm["found"], arm["size"], arm["w_us"], arm["below_us"], arm["at_us"]
    certify = (bounded, d + arm["wn_us"] + (0 if arm["wide"] else task["justify_us"]), "certified")
    least_found = smallest(found)
    witness = arm["witness"]
    proved = classes(least_found) | ({witness["class"]} if witness else set())
    out = {
        "first": (classes(found), d, "discovered"),
        "rank": (classes(least_found), d, "discovered"),
        "freq": (classes(likeliest(found)), d, "prior"),
        # A competitor anywhere within the incumbent's size shows the answer is not determined.
        "witness": (classes(found) | ({witness["class"]} if witness else set()), d + w,
                    "ambiguous" if witness or len(classes(found)) > 1 else "unrefuted"),
    }
    out["certify"] = certify
    if arm["found_below"]:
        out["least"] = (exact, d + below, "exact")
        out["settle"] = (exact, d + w + below, "exact")
        out["exact"] = (exact, d + below, "exact")
        return out
    out["least"] = (classes(least_found), d + below, "least size")
    if len(proved) > 1:
        # Two meanings of least size: the library-free verdict is already known to be ambiguous.
        out["settle"] = (proved, d + w + below, "ambiguous")
    else:
        out["settle"] = (exact, d + w + below + at, "exact")
    out["exact"] = (exact, d + below + at, "exact")
    return out


def judge(meanings, target):
    """(correct, single wrong, ambiguous, holds the target)."""
    return (meanings == {target}, len(meanings) == 1 and meanings != {target}, len(meanings) > 1, target in meanings)


def gmean(logs):
    return math.exp(sum(logs) / len(logs))


def table(set_name, tasks):
    n = len(tasks)
    scale = 192 / (n * HISTORIES)
    print(f"\n== {set_name}: {n} tasks. Counts per 192; library-free search = 1")
    base = Counter()
    for t in tasks:
        c, w, a, h = judge(classes(t["n0"][0]), t["target"])
        base.update(correct=c, wrong=w, ambiguous=a, holds=h)
    print("  library-free: " + "  ".join(f"{k} {v * 192 / n:.1f}" for k, v in base.items()))
    oracle = [math.log((t["oracle_us"] or t["n0_us"]) / t["n0_us"]) for t in tasks]
    lower = sum(1 for t in tasks if t["level"] and t["lower"] == t["level"]) / n
    deepen = [math.log(t["deepen_us"] / t["n0_us"]) for t in tasks]
    print(f"  library-free search deepened size by size: {gmean(deepen):.3f} "
          f"(total {sum(t['deepen_us'] for t in tasks) / sum(t['n0_us'] for t in tasks):.3f})")
    free_witness = [math.log((t["n0_us"] + t["n0_wn_us"]) / t["n0_us"]) for t in tasks]
    free_certify = [math.log((t["n0_us"] + t["n0_wn_us"] + (0 if t["n0_wide"] else t["justify_us"])) / t["n0_us"])
                    for t in tasks]
    print(f"  library-free plus witness: {gmean(free_witness):.3f}; library-free plus certification: "
          f"{gmean(free_certify):.3f}")
    single = [t for t in tasks if len(classes(t["n0"][0])) == 1]
    unid = [t for t in single if not t["identified"]]
    print(f"  single library-free answers {len(single)}: not identified within the bound {len(unid)}, "
          f"of which the witness alone shows {sum(1 for t in unid if t['n0_wide'])}")
    print(f"  search told the least size in advance: {gmean(oracle):.3f}; "
          f"least size already certified by literal covers: {lower:.3f} of tasks")
    print(f"  {'arm contract':12} {'gm':>6} {'interval':>16} {'total':>6} {'same':>6} | {'correct':>7} {'wrong':>6} "
          f"{'newW':>5} {'lost':>5} {'gain':>5} {'>amb':>5} {'amb>':>5} {'holds':>6} | {'exact':>5}")
    for arm in ARMS:
        rows = {c: {"per_task": [], "same": [], "us": 0.0, "n": Counter(), "status": Counter()} for c in CONTRACTS}
        free = 0.0
        for t in tasks:
            logs = defaultdict(list)
            for h in range(HISTORIES):
                exact = classes(t["n0"][h])
                n0 = judge(exact, t["target"])
                free += t["n0_us"]
                for c, (meanings, us, status) in contracts(t, arm, h).items():
                    r = rows[c]
                    now = judge(meanings, t["target"])
                    log = math.log(us / t["n0_us"])
                    logs[c].append(log)
                    r["us"] += us
                    if meanings == exact:
                        r["same"].append(log)
                    r["status"][status] += 1
                    r["n"].update(correct=now[0], wrong=now[1], holds=now[3], newW=now[1] and not n0[1],
                                  lost=n0[0] and not now[0], gain=now[0] and not n0[0],
                                  toamb=now[2] and not n0[2], fromamb=n0[2] and not now[2])
            for c in CONTRACTS:
                rows[c]["per_task"].append((t["family"], logs[c]))
        for c in CONTRACTS:
            r = rows[c]
            every = [x for _, logs in r["per_task"] for x in logs]
            low, high = interval(r["per_task"])
            k = r["n"]
            print(f"  {arm + ' ' + c:12} {gmean(every):6.3f} [{low:6.3f},{high:6.3f}] {r['us'] / free:6.3f} "
                  f"{gmean(r['same']):6.3f} | {k['correct'] * scale:7.1f} {k['wrong'] * scale:6.1f} "
                  f"{k['newW'] * scale:5.1f} {k['lost'] * scale:5.1f} {k['gain'] * scale:5.1f} {k['toamb'] * scale:5.1f} "
                  f"{k['fromamb'] * scale:5.1f} {k['holds'] * scale:6.1f} | {r['status']['exact'] / (n * HISTORIES):5.2f}")


def order_controls(set_name, tasks):
    """`R1`'s three bodies in every order, from each body's recorded step."""
    print(f"\n-- {set_name}: rung III's three bodies in all six orders (size bound 7, step run)")
    out = Counter()
    for t in tasks:
        if not t["bodies"] or t["max_size"] < 7:
            continue
        for h in range(HISTORIES):
            found = [t["bodies"][b]["found"] for b in ("A.preq", f"AB{h}.util", f"AB{h}.archive")]
            if not any(found):
                continue
            firsts, ranked = [], []
            for order in itertools.permutations(found):
                first = next(f for f in order if f)
                firsts.append(frozenset(classes(first)))
                ranked.append(frozenset(classes(smallest(first))))
            union = [p for f in found for p in f]
            exact = frozenset(classes(t["n0"][h]))
            out["runs"] += 1
            out["first differs by order"] += len(set(firsts)) > 1
            out["rank of first differs by order"] += len(set(ranked)) > 1
            out["correctness of first differs by order"] += len({judge(set(f), t["target"])[0] for f in firsts}) > 1
            out["answering bodies disagree"] += len({frozenset(classes(f)) for f in found if f}) > 1
            out["some order's first is the primitive answer"] += exact in firsts
            out["rank over all bodies is the primitive answer"] += frozenset(classes(smallest(union))) == exact
            out["all bodies together show ambiguity"] += len(classes(smallest(union))) > 1
            out["primitive answer is ambiguous"] += len(exact) > 1
    runs = out.pop("runs", 0)
    print(f"  runs {runs}: " + "; ".join(f"{k} {v / runs:.3f}" for k, v in out.items()) if runs else "  none")


def body_costs(set_name, tasks):
    invoked = [t for t in tasks if t["bodies"] and t["max_size"] >= 7]
    if not invoked:
        return
    steps = [sum(t["bodies"][b]["us"] for b in ("A.preq", f"AB{h}.util", f"AB{h}.archive")) / t["n0_us"]
             for t in invoked for h in range(HISTORIES)]
    print(f"  running all three bodies on size-7 tasks costs {gmean([math.log(x) for x in steps]):.3f} "
          f"of the library-free search before any confirmation")


def frequency_over_exact(set_name, tasks):
    """The frequency prior applied to the library-free minimum set: order independent, not evidence."""
    k = Counter()
    for t in tasks:
        for h in range(HISTORIES):
            exact = t["n0"][h]
            before, after = judge(classes(exact), t["target"]), judge(classes(likeliest(exact)), t["target"])
            k.update(correct=after[0], wrong=after[1], newW=after[1] and not before[1], gain=after[0] and not before[0],
                     lost=before[0] and not after[0], decided=before[2] and not after[2])
    scale = 192 / (len(tasks) * HISTORIES)
    print(f"  prior over the library-free answer: " + "  ".join(f"{x} {v * scale:.1f}" for x, v in k.items()))


def witnesses(set_name, tasks):
    """How often the search-free competitor check succeeds, against what the full search finds."""
    k = Counter()
    for t in tasks:
        for h in range(HISTORIES):
            for name in ARMS:
                arm = t["arms"][f"{name}{h}"]
                if not arm["hit"]:
                    continue
                ambiguous = len(classes(t["n0"][h])) > 1
                k["hits"] += 1
                k["ambiguous"] += ambiguous
                if arm["witness"]:
                    k[f"witness:{arm['witness']['source']}"] += 1
                    k["on ambiguous"] += ambiguous
                    k["on single"] += not ambiguous
    print(f"  witness: " + "  ".join(f"{x} {v}" for x, v in sorted(k.items())))


def identification(set_name, tasks, reference):
    ref = {r["task"]: r for r in reference}
    k = Counter()
    for t in tasks:
        r = ref[t["task"]]
        meanings = {c[0] for c in r["classes"]}
        exact = classes(t["n0"][0])
        identified = meanings == {t["target"]}
        k["tasks"] += 1
        k["incomplete"] += r["incomplete"]
        k["identified within the bound"] += identified
        k["single library-free answer"] += len(exact) == 1
        k["single and identified"] += len(exact) == 1 and identified
        k["single, correct, not identified"] += exact == {t["target"]} and not identified
        k["single, wrong"] += len(exact) == 1 and exact != {t["target"]}
        k["target among consistent"] += t["target"] in meanings
    n = k.pop("tasks")
    classes_n = sorted(len(r["classes"]) for r in ref.values())
    print(f"  identification over {n} tasks (per 192): " + "  ".join(f"{x} {v * 192 / n:.1f}" for x, v in k.items()))
    print(f"  distinct meanings consistent within the bound: median {classes_n[len(classes_n) // 2]}, "
          f"90th percentile {classes_n[int(len(classes_n) * 0.9)]}, largest {classes_n[-1]}")


def main():
    sets = load(sys.argv[1])
    reference = load(sys.argv[2]) if len(sys.argv) > 2 else {}
    for name, tasks in sets.items():
        table(name, tasks)
        order_controls(name, tasks)
        body_costs(name, tasks)
        frequency_over_exact(name, tasks)
        witnesses(name, tasks)
        key = name if name in reference else name.split("-")[0]
        if key in reference:
            identification(name, tasks, reference[key])


if __name__ == "__main__":
    main()
