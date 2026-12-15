"""Development screening of recruitment policies from measured pieces (`forge measure` receipts).

A policy's time is put together from the primitive search's time after each level and each library's
step time. Nothing here is a measurement of a running policy; the fresh evaluation is.

    python -I -B -X utf8 recruit_sim.py <receipts/cr-screen-fit-a001> <receipts/cr-screen-dev-a001> [fit|dev]
"""
import json
import math
import pathlib
import sys

HISTORIES = 5
RULES = "preq across fan4 joint3 util safe archive used used2".split()


def rows(directory):
    out = {}
    for path in sorted(pathlib.Path(directory).glob("*.jsonl")):
        out[path.stem] = [json.loads(line) for line in path.open(encoding="utf-8")]
    return out


def gm(values):
    return math.exp(sum(map(math.log, values)) / len(values))


def solve(a, b):
    n = len(b)
    m = [row[:] + [y] for row, y in zip(a, b)]
    for i in range(n):
        p = max(range(i, n), key=lambda r: abs(m[r][i]))
        m[i], m[p] = m[p], m[i]
        for r in range(i + 1, n):
            f = m[r][i] / m[i][i]
            m[r] = [x - f * y for x, y in zip(m[r], m[i])]
    w = [0.0] * n
    for i in range(n - 1, -1, -1):
        w[i] = (m[i][n] - sum(m[i][j] * w[j] for j in range(i + 1, n))) / m[i][i]
    return w


def regress(x, y):
    k = len(x[0])
    a = [[sum(r[i] * r[j] for r in x) for j in range(k)] for i in range(k)]
    return solve(a, [sum(r[i] * v for r, v in zip(x, y)) for i in range(k)])


def terms(row):
    f = row["features"]
    return [1.0, math.log(f["constructed"]), math.log(f["atoms"]), float(f["max_size"] >= 6), float(f["max_size"] >= 7)]


def fit_work(fit):
    """Least squares of log primitive-search time on what is known when the primitive levels fail."""
    data = [r for rs in fit.values() for r in rs if r["invoked"]]
    w = regress([terms(r) for r in data], [math.log(r["full"]) for r in data])
    error = sorted(abs(sum(a * b for a, b in zip(w, terms(r))) - math.log(r["full"])) for r in data)
    return w, len(data), error


def predicted(w, row):
    return math.exp(sum(a * b for a, b in zip(w, terms(row))))


def step_key(source, rule):
    """"A:x" is the first environment's own body, whatever else the source holds."""
    return f"A.{rule[2:]}" if rule.startswith("A:") else f"{source}.{rule}"


# A policy maps a task to (trigger level, bodies tried in order, whether the fallback starts again).
def policy_run(row, source, policy, w):
    """(time, answer, bodies tried) for one task."""
    if not row["invoked"]:
        return row["full"], row["answer"], []
    trigger, cascade, restart = policy(row, w)
    level = row["level"]
    if not cascade or (level is not None and level <= trigger) or row["features"]["max_size"] <= trigger:
        return row["full"], row["answer"], []
    reached = row["t4"] if trigger == 4 else row[f"t{trigger}"]
    time = reached
    tried = []
    for rule in cascade:
        step = row["steps"][step_key(source, rule)]
        time += step["us"]
        tried.append(rule)
        if step["level"] is not None:
            return time, step, tried
    return time + row["full"] - (0.0 if restart else reached), row["answer"], tried


def single_wrong(a):
    return a["classes"] == 1 and not a["holds_target"]


def evaluate(tasks, sources, policy, w):
    """Averages over histories of one policy on one set."""
    out = {"gm": [], "total": [], "correct": [], "wrong": [], "lost": [], "gained": [], "tried": [], "missed": [],
           "worse": []}
    for source in sources:
        ratio, time, base = [], 0.0, 0.0
        correct = wrong = lost = gained = tried = missed = worse = 0
        for row in tasks:
            t, answer, bodies = policy_run(row, source, policy, w)
            ratio.append(t / row["full"])
            time += t
            base += row["full"]
            correct += answer["correct"]
            wrong += single_wrong(answer)
            lost += row["answer"]["correct"] and not answer["correct"]
            gained += answer["correct"] and not row["answer"]["correct"]
            tried += bool(bodies)
            missed += bool(bodies) and row["steps"][step_key(source, bodies[-1])]["level"] is None
            worse += t > 1.05 * row["full"]
        scale = 192 / len(tasks)
        for key, value in (("gm", gm(ratio)), ("total", time / base), ("correct", correct * scale),
                           ("wrong", wrong * scale), ("lost", lost * scale), ("gained", gained * scale),
                           ("tried", tried / len(tasks)), ("missed", missed / max(tried, 1)),
                           ("worse", worse / len(tasks))):
            out[key].append(value)
    return {k: sum(v) / len(v) for k, v in out.items()}


def always(rule, trigger=4, restart=False):
    return lambda row, w: (trigger, [rule], restart)


def sized(rule, least, trigger=4):
    return lambda row, w: (trigger, [rule] if row["features"]["max_size"] >= least else [], False)


def gated(rule, theta, trigger=4):
    return lambda row, w: (trigger, [rule] if predicted(w, row) > theta else [], False)


def tiered(small, large, theta1, theta2, trigger=4):
    def choose(row, w):
        work = predicted(w, row)
        return trigger, [] if work <= theta1 else [small] if work <= theta2 else [large], False
    return choose


def cascade(first, second, theta1, theta2, trigger=4):
    def choose(row, w):
        work = predicted(w, row)
        return trigger, [] if work <= theta1 else [first] if work <= theta2 else [first, second], False
    return choose


def by_size(six, seven, trigger=4):
    """Nothing below the size bound six; the listed bodies at six and at seven, in order."""
    def choose(row, w):
        size = row["features"]["max_size"]
        return trigger, seven if size >= 7 else six if size == 6 else [], False
    return choose


def oracle(tasks, sources, rules, triggers=(4, 5)):
    """The best that choosing per task could have done with these measured pieces, in hindsight."""
    values = []
    for source in sources:
        ratio = []
        for row in tasks:
            best = row["full"]
            if row["invoked"]:
                for rule in rules:
                    for trigger in triggers:
                        best = min(best, policy_run(row, source, always(rule, trigger), None)[0])
            ratio.append(best / row["full"])
        values.append(gm(ratio))
    return sum(values) / len(values)


SETS = [("b", "B"), ("composed", "B"), ("composed2", "B"), ("familiar", "AB"), ("compositions", "AB"),
        ("familiar", "A"), ("compositions", "A")]


def names(prefix):
    return ["A"] if prefix == "A" else [f"{prefix}{i}" for i in range(HISTORIES)]


def table(data, w, policies, sets=SETS):
    print("policy".ljust(26) + "".join(f"{p + ':' + s:>19}" for s, p in sets))
    for label, policy in policies:
        line = label.ljust(26)
        for s, p in sets:
            r = evaluate(data[s], names(p), policy, w)
            line += f"  {r['gm']:.3f} {r['total']:.2f} {r['correct']:5.1f}"
        print(line)


def main():
    fit, dev = rows(sys.argv[1]), rows(sys.argv[2])
    w, n, error = fit_work(fit)
    print(f"work fit on {n} invoked scoring tasks: weights {[round(x, 3) for x in w]}")
    print(f"  absolute log error: median {error[len(error) // 2]:.2f}, 90th {error[int(0.9 * len(error))]:.2f}")
    fitted = {"b": [r for k, rs in fit.items() if k.startswith("b") for r in rs],
              "familiar": fit["familiar"], "compositions": fit["compositions"]}
    where = sys.argv[3] if len(sys.argv) > 3 else "dev"
    data = dev if where == "dev" else fitted
    sets = SETS if where == "dev" else [x for x in SETS if x[0] in data]

    print("\n-- one body, every invoked task (cells: gm ratio, total ratio, correct per 192)")
    table(data, w, [(f"{r} restart", always(r, 4, True)) for r in RULES]
          + [(f"{r} resume", always(r)) for r in RULES], sets)
    print("\n-- trigger level and size gates")
    table(data, w, [(f"{r} after{t}", always(r, t)) for r in ("preq", "util", "joint3", "archive") for t in (5, 6)]
          + [(f"{r} size>={k}", sized(r, k)) for r in ("preq", "util", "joint3", "archive") for k in (6, 7)], sets)
    print("\n-- predicted-work gate")
    table(data, w, [(f"{r} W>{th} after{t}", gated(r, th, t)) for r in ("preq", "util", "archive")
                    for th in (600, 1500, 4000, 10000) for t in (4, 5)], sets)
    print("\n-- tiers and cascades on predicted work")
    table(data, w, [(f"{s}|{g} {a}/{b} after{t}", tiered(s, g, a, b, t))
                    for s, g in (("preq", "archive"), ("util", "archive"), ("used", "archive"))
                    for a, b in ((600, 4000), (600, 20000), (1500, 20000)) for t in (4, 5)]
          + [(f"{s}>{g} {a}/{b} after{t}", cascade(s, g, a, b, t))
             for s, g in (("preq", "archive"), ("util", "archive"), ("used2", "archive"))
             for a, b in ((600, 4000), (600, 20000)) for t in (4, 5)], sets)
    print("\n-- size tiers and ordered bodies")
    two = [("preq", "archive"), ("util", "archive"), ("joint3", "archive"), ("preq", "util"), ("util", "preq")]
    table(data, w, [(f"{a} 6:- 7:{a}>{b}", by_size([], [a, b])) for a, b in two]
          + [(f"{a} 6:{a} 7:{a}>{b}", by_size([a], [a, b])) for a, b in two]
          + [(f"{a} 6,7:{a}>{b}", by_size([a, b], [a, b])) for a, b in two], sets)
    held = [x for x in sets if x[1] == "AB"]
    if held:
        print("\n-- the first environment's body tried first")
        table(data, w, [("A>util", by_size(["A:preq", "util"], ["A:preq", "util"])),
                        ("A>util>archive", by_size(["A:preq", "util"], ["A:preq", "util", "archive"])),
                        ("6:A 7:A>util>archive", by_size(["A:preq"], ["A:preq", "util", "archive"])),
                        ("6:- 7:A>util>archive", by_size([], ["A:preq", "util", "archive"])),
                        ("A>preq>archive", by_size(["A:preq", "preq"], ["A:preq", "preq", "archive"])),
                        ("6:A 7:A>archive", by_size(["A:preq"], ["A:preq", "archive"]))], held)
    print("\n-- hindsight")
    for s, p in sets:
        print(f"  {p}:{s:13} best single rule per task {oracle(data[s], names(p), RULES):.3f}"
              f"  one rule on/off {min(oracle(data[s], names(p), [r]) for r in RULES):.3f}")


if __name__ == "__main__":
    main()
