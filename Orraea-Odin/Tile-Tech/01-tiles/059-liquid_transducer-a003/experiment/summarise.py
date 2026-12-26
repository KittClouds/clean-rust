#!/usr/bin/env python3
"""Turns streams_{0,5,10,20}.csv into RESULTS-TABLES.md. usage: summarise.py FOLDER OUT.md"""
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "oracles"))
from verify_lst import COLUMNS, SCENARIOS  # noqa: E402

ARMS = ("counter", "a001", "a002", "a003 off", "a003 relearn", "a003")
NOISES = (0, 5, 10, 20)
CHANGES = ("CHANGE_1", "CHANGE_2", "CHANGE_4", "REGIME", "RARE", "MASKED")


def load(folder):
    data = {}
    for noise in NOISES:
        for line in (Path(folder) / f"streams_{noise}.csv").read_text().splitlines():
            v = [int(x) for x in line.split(",")]
            data.setdefault((SCENARIOS[v[0]], v[1], v[3]), []).append(dict(zip(COLUMNS, v[4:])))
    return data


def total(rows, *names):
    return sum(r[n] for r in rows for n in names)


def pct(a, b, digits=2):
    return f"{100 * a / b:.{digits}f}" if b else "–"


def rank(values, share):
    """The value that this share of the streams do not exceed."""
    return sorted(values)[min(len(values) - 1, int(share * len(values)))] if values else None


def delay(rows, name):
    """Median and 95th percentile. A stream where it never happened counts as later than all the others."""
    v = [r[name] if r[name] >= 0 else 10 ** 9 for r in rows]
    return " / ".join("–" if x is None else "never" if x == 10 ** 9 else str(x) for x in (rank(v, 0.5), rank(v, 0.95)))


def paired(a, b, value):
    d = [value(x) - value(y) for x, y in zip(a, b)]
    mean = sum(d) / len(d)
    half = 1.96 * (sum((x - mean) ** 2 for x in d) / (len(d) - 1) / len(d)) ** 0.5
    return mean, half, sum(x > 0 for x in d), sum(x < 0 for x in d)


def main():
    data = load(sys.argv[1])
    n = len(data["STATIONARY", 0, 0])
    out = ["# lst-a003 · generated tables", "",
           f"Written by `experiment/summarise.py` from the held-out run: {n} streams for every scenario and noise level, the same streams for every arm. "
           "Delays are median / 95th percentile; *never* means it did not happen in that share of the streams. Noise is the share of wrong labels.", ""]

    def table(title, note, head, rows):
        out.extend([f"## {title}", "", note, "", "| " + " | ".join(head) + " |", "|" + "---|" * len(head)])
        out.extend("| " + " | ".join(map(str, r)) + " |" for r in rows)
        out.append("")

    def each(scenarios, arms, cells):
        return [[s, f"{z}%", ARMS[a], *cells(data[s, z, a])] for s in scenarios for z in NOISES for a in arms]

    lst = range(1, 6)
    rows = []
    for z in NOISES:
        old, new = data["CHANGE_1", z, 2], data["CHANGE_1", z, 5]
        rows.append([f"{z}%"] + [f"{f(old)} → {f(new)}" for f in (
            lambda r: total(r, "learned"), lambda r: pct(total(r, "changed_hits"), total(r, "changed_asked"), 1), lambda r: pct(total(r, "kept_hits"), total(r, "kept_asked")),
            lambda r: total(r, "global_melts"), lambda r: total(r, "global_melts_false"), lambda r: total(r, "local_melts_false"), lambda r: total(r, "wakes_wrong"))])
        print(f"CHANGE_1 noise={z}% learned {total(old, 'learned')} -> {total(new, 'learned')} of {n}, whole melts {total(old, 'global_melts')} -> {total(new, 'global_melts')}")
    table("0. The question asked: one answer of 16 changes, a002 → a003", "",
          ["noise", f"learned of {n}", "changed %", "unchanged %", "whole melts", "of them false", "false local melts", "wrong wakes"], rows)
    table("1. Acquisition", "Streams whose whole rule is right at the end, right answers at the changed addresses, and time until the whole new rule is held, "
          "in ticks and in observations of a changed address.",
          ["scenario", "noise", "arm", f"learned of {n}", "changed %", "ticks", "observations"],
          each(CHANGES, range(6), lambda r: [total(r, "learned"), pct(total(r, "changed_hits"), total(r, "changed_asked"), 1), delay(r, "learn_ticks"), delay(r, "learn_seen")]))
    table("2. Detection", "Only streams where the old rule was frozen and right at the change. Detected means a melt of the whole rule or of a changed address. "
          "A whole-rule melt caused by noise counts too. The counter has no such event.",
          ["scenario", "noise", "arm", "frozen", "detected", "ticks", "observations"],
          each(CHANGES, lst, lambda r: (lambda f: [len(f), sum(x["detect_ticks"] >= 0 for x in f), delay(f, "detect_ticks"), delay(f, "detect_seen")])([x for x in r if x["frozen_at_start"]])))
    table("3. Unchanged answers", "Right answers from tick 768 on at addresses that did not change, and streams with all of them right at the end.",
          ["scenario", "noise", "arm", "unchanged %", f"all right at the end, of {n}"],
          each(SCENARIOS[:9] + ("MASKED",), range(6), lambda r: [pct(total(r, "kept_hits"), total(r, "kept_asked")), total(r, "kept_right")]))
    table("4. Melts, wakes and freezes", "Totals over all streams. False: nothing frozen there was wrong. Near: the melted rule had one or two wrong answers. "
          "Wrong wake: a frozen answer that is not true came back from the shelter.",
          ["scenario", "noise", "arm", "whole melts", "false", "near", "local melts", "false", "wakes", "wrong", "whole freezes right", "local freezes right"],
          each(SCENARIOS, lst, lambda r: [total(r, k) for k in ("global_melts", "global_melts_false", "global_melts_near", "local_melts", "local_melts_false", "wakes", "wakes_wrong")]
               + [f"{total(r, 'freezes_right')}/{total(r, 'freezes')}", f"{total(r, 'local_freezes_right')}/{total(r, 'local_freezes')}"]))
    table("5. The first rule returns", "Ticks until it is whole again, and right answers in the 64 ticks after its return.",
          ["scenario", "noise", "arm", "ticks", "first 64 ticks %"],
          each(("ABA", "ABA_1"), range(6), lambda r: [delay(r, "back_ticks"), pct(total(r, "back_hits"), 64 * n, 1)]))
    table("6. Lifecycle", "The charter's 2,560 ticks.", ["scenario", "noise", "arm", "score %", "lowest score", f"all G5 conditions, of {n}", "ticks frozen %", "answers from the envelope", "right", "rule right on those"],
          each(("LIFECYCLE",), range(6), lambda r: [pct(total(r, "hits"), 2560 * n), min(x["hits"] for x in r), total(r, "conditions"), pct(total(r, "frozen_ticks"), 2560 * n, 1), total(r, "envelope_answers"), total(r, "envelope_right"), total(r, "envelope_rule_right")]))
    rows = []
    for s in SCENARIOS:
        for z in NOISES:
            line = [s, f"{z}%"]
            for other in (2, 4, 0):
                mean, half, up, down = paired(data[s, z, 5], data[s, z, other], lambda r: r["hits"])
                line += [f"{mean:+.1f} ± {half:.1f}", f"{up} / {down}"]
            _, _, up, down = paired(data[s, z, 5], data[s, z, 2], lambda r: r["learned"])
            rows.append(line + [f"{up} / {down}"])
    table("7. Paired differences", "a003 minus the other arm on the same stream: mean right answers per stream with a 95% interval, then streams where a003 did better / worse. "
          "The last column counts streams where only a003 / only a002 ended with the right rule.",
          ["scenario", "noise", "− a002", "+ / −", "− relearn", "+ / −", "− counter", "+ / −", "rule right at the end: a003 only / a002 only"], rows)
    table("8. Tails", "Right answers from tick 768 on, in the worst stream and at the 5th percentile, and the most shelter slots in use at the end.",
          ["scenario", "noise", "arm", "worst %", "5th percentile %", "slots"],
          each(SCENARIOS, (0, 2, 4, 5), lambda r: (lambda v: [f"{v[0]:.1f}", f"{rank(v, 0.05):.1f}", max(x["shelter_used"] for x in r)])(
              sorted(100 * x["late_hits"] / (x["changed_asked"] + x["kept_asked"]) for x in r))))
    Path(sys.argv[2]).write_text("\n".join(out), encoding="utf-8", newline="\n")
    print(f"TABLES={sum(x.startswith('## ') for x in out)} STREAMS={sum(len(v) for k, v in data.items() if k[2] == 5)} ARMS={len(ARMS)}")


if __name__ == "__main__":
    main()
