"""Rung V acquisition and developmental figures.

usage: python -I analysis/develop.py <acquire.jsonl> <grow directory>
"""

import json
import statistics
import sys
from collections import defaultdict
from pathlib import Path

RULES = ["preq", "more", "nest", "two", "scratch", "each", "three"]


def rows(path):
    return [json.loads(line) for line in Path(path).read_text(encoding="utf-8").splitlines() if line.strip()]


def mean(values):
    return statistics.fmean(values) if values else float("nan")


def acquisition(path):
    data = rows(path)
    chosen = {r["selection"]: r for r in data if "selection" in r}
    print("## Acquisition: mean over the five histories")
    print("| source | rule | definitions | depth 1 | depth 2 | calls in bodies | flat bits | hierarchical bits |"
          " candidates scored | seconds | same content as preq |")
    print("|---|---|---|---|---|---|---|---|---|---|---|")
    for source in ["B", "AB"]:
        base = [set(chosen[f"{source}{i}.preq"]["ids"]) for i in range(5)]
        for rule in RULES:
            r = [chosen[f"{source}{i}.{rule}"] for i in range(5)]
            shared = mean([len(set(x["ids"]) & b) for x, b in zip(r, base)])
            print(f"| {source} | {rule} | {mean([x['definitions'] for x in r]):.1f} | {mean([x['depth'][1] for x in r]):.1f} |"
                  f" {mean([x['depth'][2] for x in r]):.1f} | {mean([x['calls_in_bodies'] for x in r]):.1f} |"
                  f" {mean([x['total_bits_flat'] for x in r]):.0f} | {mean([x['total_bits_nested'] for x in r]):.0f} |"
                  f" {mean([x['libraries_scored'] for x in r]):.0f} | {mean([x['micros'] for x in r]) / 1e6:.2f} | {shared:.1f} |")
    print()
    print("## Candidates from rewritten histories")
    print("| source | rewrite | found | shared with flat | pruned by flat | outside flat closure | with calls |"
          " several derivations | seconds |")
    print("|---|---|---|---|---|---|---|---|---|")
    for r in data:
        if "candidates" in r:
            print(f"| {r['candidates']} | {r['rewrite']} | {r['found']} | {r['shared_with_flat']} | {r['pruned_by_flat']} |"
                  f" {r['absent_from_flat_closure']} | {r['with_calls']} | {r['several_derivations']} | {r['micros'] / 1e6:.3f} |")
    print()


def curves(path):
    data = [r for r in rows(path) if "curve" in r]
    table = defaultdict(list)
    for r in data:
        table[(r["arm"], r["n"])].append(r)
    sizes = sorted({r["n"] for r in data})
    arms = list(dict.fromkeys(r["arm"] for r in data))
    for title, value in [
        ("Correct library answers", lambda r: r["utility"]["correct"]),
        ("Wrong library answers", lambda r: r["utility"]["wrong"]),
        ("Definitions", lambda r: r["definitions"]),
        ("Acquisition seconds", lambda r: (r["candidates_us"] + r["select_us"]) / 1e6),
        ("Correct on compositions", lambda r: r["utility"]["by_set"]["compositions"][0]),
    ]:
        print(f"## Learning curves: {title.lower()} (mean of five histories)")
        print("| arm | " + " | ".join(f"n={n}" for n in sizes) + " |")
        print("|---" * (len(sizes) + 1) + "|")
        for arm in arms:
            cells = []
            for n in sizes:
                got = table.get((arm, n))
                cells.append("" if not got else f"{mean([value(r) for r in got]):.1f}")
            print(f"| {arm} | " + " | ".join(cells) + " |")
        print()


def episodes(path):
    data = [r for r in rows(path) if "episode" in r]
    table = defaultdict(list)
    for r in data:
        table[(r["arm"], r["episode"])].append(r)
    arms = list(dict.fromkeys(r["arm"] for r in data))
    print("## Episodes (mean of two orders)")
    print("| arm | episode | definitions | correct | wrong | lost | gained | work (M sig ops) | dropped |")
    print("|---|---|---|---|---|---|---|---|---|")
    for arm in arms:
        for t in range(5):
            r = table[(arm, t)]
            print(f"| {arm} | {t} | {mean([x['definitions'] for x in r]):.1f} | {mean([x['utility']['correct'] for x in r]):.1f} |"
                  f" {mean([x['utility']['wrong'] for x in r]):.1f} | {mean([x.get('lost', 0) for x in r]):.1f} |"
                  f" {mean([x.get('gained', 0) for x in r]):.1f} | {mean([x['utility']['ops'] for x in r]) / 1e6:.2f} |"
                  f" {mean([x.get('dropped', 0) for x in r]):.1f} |")
    print()


def taught(path):
    data = [r for r in rows(path) if "taught" in r]
    print("## Learning from its own answers")
    print("| learner | episode | answered | wrong | proved ambiguous | identified | learned from | learned wrong |"
          " definitions | shared with supplied | correct | wrong on stream |")
    print("|---|---|---|---|---|---|---|---|---|---|---|---|")
    supplied = {r["episode"]: set(r["ids"]) for r in data if r["taught"] == "supplied"}
    for r in data:
        a = r["answers"]
        own = r["taught"] != "supplied"
        cell = lambda key: a[key] if own else "-"
        print(f"| {r['taught']} | {r['episode']} | {cell('answered')} | {cell('wrong')} | {cell('proved_ambiguous')} |"
              f" {cell('identified')} | {a['learned_from'] if own else r['distinct_programs']} | {cell('learned_wrong')} |"
              f" {r['definitions']} | {len(set(r['ids']) & supplied[r['episode']])} |"
              f" {r['utility']['correct']} | {r['utility']['wrong']} |")
    print()


if __name__ == "__main__":
    acquisition(sys.argv[1])
    grow = Path(sys.argv[2])
    head = rows(grow / "curves.jsonl")[0]
    print(f"Stream (tasks the primitive levels do not answer): {head['stream']}\n")
    curves(grow / "curves.jsonl")
    episodes(grow / "episodes.jsonl")
    taught(grow / "taught.jsonl")
