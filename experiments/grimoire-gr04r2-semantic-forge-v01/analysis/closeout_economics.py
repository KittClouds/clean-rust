"""Rung V closeout: absolute time and lifecycle economics, from developed-run receipts.

    python -I -B -X utf8 closeout_economics.py <receipts-dir> [<acquire.jsonl>]

Every figure is a mean in milliseconds over tasks and histories, not a ratio. Contract times come from
`accept.contracts`, unchanged: `first` is the discovery time, `witness` adds the competitor check, `exact`
the exact confirmation, `certify` the certificate. `n0_us` is the library-free search time of the same task.
Savings are paired (same task, same history). Break-even is the number of tasks after which the extra
acquisition time of an arm is repaid by its per-task saving over the flat arm (infinite if not saved).
"""
import json
import math
import pathlib
import sys

sys.path.insert(0, str(pathlib.Path(__file__).parent))
from accept import HISTORIES, contracts, load  # noqa: E402

ARMS = ("F", "H", "M", "R", "W", "P", "T", "Q")
CONTRACTS = ("first", "witness", "exact", "certify")


def arm_present(tasks, arm):
    return all(f"{arm}{h}" in t["arms"] for t in tasks for h in range(HISTORIES))


def us(task, arm, history, contract):
    return contracts(task, arm, history)[contract][1]


def mean_ms(values):
    return sum(values) / len(values) / 1000.0 if values else float("nan")


def economics(name, tasks):
    print(f"## {name}: {len(tasks)} tasks, {HISTORIES} histories")
    free = [t["n0_us"] for t in tasks]
    print(f"library-free search: mean {mean_ms(free):.3f} ms per task")
    arms = [a for a in ARMS if arm_present(tasks, a)]
    print("| arm | contract | mean ms | paired saving vs F ms (mean) | interval (task resample) |")
    print("|---|---|---|---|---|")
    for contract in CONTRACTS:
        base = [us(t, "F", h, contract) for t in tasks for h in range(HISTORIES)] if "F" in arms else []
        for arm in arms:
            vals = [us(t, arm, h, contract) for t in tasks for h in range(HISTORIES)]
            if arm == "F" or not base:
                saving = "-"
                interval = ""
            else:
                paired = [b - v for b, v in zip(base, vals)]
                saving = f"{mean_ms(paired):+.3f}"
                per_task = [
                    sum(base[i * HISTORIES + h] - vals[i * HISTORIES + h] for h in range(HISTORIES)) / HISTORIES
                    for i in range(len(tasks))
                ]
                boots = []
                state = 12345
                for _ in range(400):
                    pick = []
                    for _ in range(len(per_task)):
                        state = (state * 6364136223846793005 + 1442695040888963407) % (1 << 64)
                        pick.append(per_task[state % len(per_task)])
                    boots.append(sum(pick) / len(pick) / 1000.0)
                boots.sort()
                interval = f"[{boots[10]:+.3f}, {boots[389]:+.3f}]"
            print(f"| {arm} | {contract} | {mean_ms(vals):.3f} | {saving} | {interval} |")
    print()


def break_even(name, tasks, extra_ms_per_history):
    """Tasks needed to repay the extra acquisition time of H over F, from the witness saving."""
    base = [us(t, "F", h, "witness") for t in tasks for h in range(HISTORIES)]
    arm = [us(t, "H", h, "witness") for t in tasks for h in range(HISTORIES)]
    saving = mean_ms([b - a for b, a in zip(base, arm)])
    if saving <= 0:
        print(f"{name}: witness saving of H over F is {saving:+.3f} ms per task: no break-even")
    else:
        print(f"{name}: witness saving {saving:+.3f} ms per task; extra acquisition {extra_ms_per_history:.1f} ms per "
              f"history repaid after {extra_ms_per_history / saving:,.0f} tasks")


def acquisition(path):
    """Mean acquisition time per history for the flat and two-pass arms, from `forge acquire` rows."""
    rows = [json.loads(line) for line in pathlib.Path(path).read_text(encoding="utf-8").splitlines() if line.strip()]
    out = {}
    for r in rows:
        key = r.get("arm") or r.get("selection")
        if key in ("preq", "two", "AB.two", "AB.preq"):
            out.setdefault(key, []).append(r.get("micros", 0.0))
    return {k: (sum(v) / len(v) / 1000.0) for k, v in out.items() if v}


if __name__ == "__main__":
    directory = sys.argv[1]
    sets = load(directory)
    names = [n for n in sets if n != "libraries"]
    for n in names:
        economics(n, sets[n])
    if len(sys.argv) > 2:
        acq = acquisition(sys.argv[2])
        print("acquisition ms per history:", acq)
        if "two" in acq and "preq" in acq:
            for n in names:
                if n.startswith("composed") or n == "b":
                    break_even(n, sets[n], acq["two"] - acq["preq"])
