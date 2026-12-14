"""Rung III: recruitment policies measured as they ran (`forge recruit` receipts).

    python -I -B -X utf8 recruit.py <receipts-dir> [<receipts-dir>...]

Every ratio is a task's search time under an arm over its time under `N0`, averaged over acquisition
histories inside the task and then as a geometric mean. Intervals resample task families and histories,
because tasks of one family and libraries of one history are not independent.
"""
import json
import math
import pathlib
import random
import re
import sys
from collections import defaultdict

BOOTSTRAPS = 2000


def label(arm):
    """The arm without its history number."""
    return re.sub(r"\b(AB|B)\d\.", r"\1.", arm).rstrip("*")


def load(directory):
    sets = {}
    for path in sorted(pathlib.Path(directory).glob("*.jsonl")):
        if path.stem == "libraries":
            continue
        tasks = defaultdict(dict)
        for line in path.open(encoding="utf-8"):
            row = json.loads(line)
            tasks[row["task"]][row["arm"]] = row
        sets[path.stem] = tasks
    return sets


def mean(values):
    return sum(values) / len(values)


def interval(per_task):
    """`per_task`: [(family, [log ratio per history])]. Returns the 95% interval of the geometric mean."""
    families = defaultdict(list)
    for family, logs in per_task:
        families[family].append(logs)
    keys = sorted(families)
    n_histories = len(per_task[0][1])
    rng = random.Random(3)
    means = []
    # Sums per family and history, so one draw is cheap.
    sums = {k: ([sum(t[h] for t in families[k]) for h in range(n_histories)], len(families[k])) for k in keys}
    for _ in range(BOOTSTRAPS):
        drawn = [keys[rng.randrange(len(keys))] for _ in keys]
        histories = [rng.randrange(n_histories) for _ in range(n_histories)]
        total = sum(sums[k][0][h] for k in drawn for h in histories)
        count = sum(sums[k][1] for k in drawn) * n_histories
        means.append(total / count)
    means.sort()
    return math.exp(means[int(0.025 * BOOTSTRAPS)]), math.exp(means[int(0.975 * BOOTSTRAPS)])


def measure(tasks):
    """One record per policy label."""
    arms = defaultdict(list)
    for arm in next(iter(tasks.values())):
        arms[label(arm)].append(arm)
    out = {}
    for name, members in arms.items():
        members.sort()
        per_task, same = [], []
        total = base = total_cert = base_cert = 0.0
        counts = defaultdict(float)
        history = [[] for _ in members]
        for rows in tasks.values():
            free = rows["N0"]
            logs = []
            for h, arm in enumerate(members):
                row = rows[arm]
                log = math.log(row["search_us"] / free["search_us"])
                logs.append(log)
                history[h].append(log)
                total += row["search_us"]
                base += free["search_us"]
                total_cert += row["search_us"] + row["cert_us"]
                base_cert += free["search_us"] + free["cert_us"]
                if row["survivor_key"] == free["survivor_key"]:
                    same.append(log)
                wrong = row["classes"] == 1 and not row["holds_target"]
                free_wrong = free["classes"] == 1 and not free["holds_target"]
                counts["correct"] += row["correct"]
                counts["wrong"] += wrong
                counts["new_wrong"] += wrong and not free_wrong
                counts["lost"] += free["correct"] and not row["correct"]
                counts["gained"] += row["correct"] and not free["correct"]
                counts["to_ambiguous"] += free["claim"] == "preferred" and row["claim"] == "ambiguous"
                counts["from_ambiguous"] += free["claim"] == "ambiguous" and row["claim"] == "preferred"
                counts["recovered"] += row["holds_target"] and not free["holds_target"]
                counts["dropped"] += free["holds_target"] and not row["holds_target"]
                counts["identified_lost"] += free["claim"] == "identified" and row["claim"] != "identified"
                counts["incomplete"] += row["incomplete"]
                counts["tried"] += row["tried"] > 0
                counts["missed"] += row["tried"] > 0 and row["hit_body"] == 0
                counts["bodies_tried"] += row["tried"]
                counts["active"] += row["active"]
                counts["decide_us"] += row["decide_us"]
                counts["calls"] += row["calls"]
                counts["worse"] += row["search_us"] > 1.05 * free["search_us"]
            per_task.append((f"{free['stratum']}/{free['family']}", logs))
        n = len(tasks) * len(members)
        scale = 192 / n
        gm = math.exp(mean([mean(logs) for _, logs in per_task]))
        record = {"gm": gm, "ci": interval(per_task), "total": total / base, "total_with_confirmation":
                  total_cert / base_cert, "same": math.exp(mean(same)) if same else float("nan"),
                  "histories": [math.exp(mean(h)) for h in history], "saved_us": (base - total) / n}
        for key in ("correct", "wrong", "new_wrong", "lost", "gained", "to_ambiguous", "from_ambiguous", "recovered",
                    "dropped"):
            record[key] = counts[key] * scale
        for key in ("identified_lost", "incomplete"):
            record[key] = int(counts[key])
        for key in ("tried", "worse", "bodies_tried", "active", "decide_us", "calls"):
            record[key] = counts[key] / n
        record["missed"] = counts["missed"] / max(counts["tried"], 1)
        out[name] = record
    return out


def main():
    for directory in sys.argv[1:]:
        for set_name, tasks in load(directory).items():
            results = measure(tasks)
            free = results["N0"]
            print(f"\n== {directory} {set_name}: {len(tasks)} tasks; without a library {free['correct']:.1f} correct, "
                  f"{free['wrong']:.1f} single wrong per 192")
            width = max(map(len, results))
            print("arm".ljust(width) + "    gm [family and history interval]   total  +conf  same   per history")
            for name, r in sorted(results.items(), key=lambda x: x[1]["gm"]):
                histories = " ".join(f"{v:.3f}" for v in r["histories"]) if len(r["histories"]) > 1 else ""
                print(f"{name.ljust(width)}  {r['gm']:.3f} [{r['ci'][0]:.3f}, {r['ci'][1]:.3f}]"
                      f"            {r['total']:.3f}  {r['total_with_confirmation']:.3f}  {r['same']:.3f}  {histories}")
            print("arm".ljust(width) + " correct wrong newW  lost gain  >amb  amb> recov drop  idLost inc | tried miss"
                  " worse bodies active decide_us calls saved_ms")
            for name, r in sorted(results.items(), key=lambda x: x[1]["gm"]):
                print(f"{name.ljust(width)} {r['correct']:6.1f} {r['wrong']:5.1f} {r['new_wrong']:4.1f} {r['lost']:5.1f}"
                      f" {r['gained']:4.1f} {r['to_ambiguous']:5.1f} {r['from_ambiguous']:5.1f} {r['recovered']:5.1f}"
                      f" {r['dropped']:4.1f} {r['identified_lost']:7d} {r['incomplete']:3d} | {r['tried']:.2f} "
                      f"{r['missed']:.2f} {r['worse']:.2f} {r['bodies_tried']:5.2f} {r['active']:6.1f} "
                      f"{r['decide_us']:8.1f} {r['calls']:5.1f} {r['saved_us'] / 1000:7.2f}")


if __name__ == "__main__":
    main()
