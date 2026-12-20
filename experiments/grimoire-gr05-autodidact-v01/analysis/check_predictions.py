"""Checks the frozen predictions F1..F10 against the Stage 2 and Stage 3 receipts. No thresholds are tunable here:
each one is copied from PREDICTIONS-FROZEN-STAGE2-3.md at commit f87a1a00.

    python -I -B analysis/check_predictions.py receipts/development/stage3-fresh-eval-a001.json <out.json>
"""
import json
import pathlib
import sys

ROOT = pathlib.Path(__file__).resolve().parents[1]


def pooled(hists, pop, arm):
    answered = sum(h["evaluation"][pop]["arms"][arm]["answered"] for h in hists)
    minimal = sum(h["evaluation"][pop]["arms"][arm]["minimal"] for h in hists)
    wrong = sum(h["evaluation"][pop]["arms"][arm]["wrong"] for h in hists)
    targets = sum(h["evaluation"][pop]["arms"][arm]["targets"] for h in hists)
    return {"targets": targets, "answered": answered, "minimal": minimal, "wrong": wrong,
            "minimal_rate": minimal / answered if answered else None}


def rate_of(block):
    return block["minimal_rate"]


def main(src, out):
    d = json.loads(pathlib.Path(src).read_text(encoding="utf-8"))
    hists = d["histories"]
    checks = []

    def add(name, figure, passed, rule):
        checks.append({"id": name, "figure": figure, "rule": rule, "result": "PASS" if passed else "FAIL"})

    pops = ["familiar", "composed_A", "composed_B", "adverse"]
    arms = ["C2", "C3", "C4", "C5"]
    table = {pop: {arm: pooled(hists, pop, arm) for arm in arms} for pop in pops}

    # F1
    wrong_total = sum(table[p][a]["wrong"] for p in pops for a in arms)
    c2c5 = [table[p][a]["minimal_rate"] for p in pops for a in ("C2", "C5")]
    add("F1", {"wrong_total": wrong_total, "min_rate_C2_C5": min(c2c5)},
        wrong_total == 0 and min(c2c5) == 1.0, "wrong == 0 everywhere; C2 and C5 minimal rate == 1.000 everywhere")

    # F2
    c4f, c3f = rate_of(table["familiar"]["C4"]), rate_of(table["familiar"]["C3"])
    add("F2", {"C4_familiar": c4f, "C3_familiar": c3f, "gap": c4f - c3f},
        c4f >= 0.90 and c3f <= 0.65 and (c4f - c3f) >= 0.25,
        "C4 >= 0.90; C3 <= 0.65; C4 - C3 >= 0.25 (familiar)")

    # F3
    ca, cb = rate_of(table["composed_A"]["C4"]), rate_of(table["composed_B"]["C4"])
    add("F3", {"C4_composed_A": ca, "C4_composed_B": cb}, ca >= 0.80 and cb >= 0.80,
        "C4 >= 0.80 on composed A and on composed B separately")

    # F4
    ad = rate_of(table["adverse"]["C4"])
    add("F4", {"C4_adverse": ad}, ad >= 0.75, "C4 >= 0.75 on adverse")

    # F5 and F6 (interventions on familiar, pooled)
    reset = pooled_intervention(hists, "intervention_reset", "C4")
    ablate = pooled_intervention(hists, "intervention_ablate_experience", "C4")
    full = c4f
    g_full = full - reset
    g_census = ablate - reset
    add("F5", {"C4_reset": reset, "C4_full": full, "drop": g_full},
        reset <= 0.35 and g_full >= 0.50, "reset C4 <= 0.35 and full - reset >= 0.50 (familiar)")
    add("F6", {"C4_ablate_experience": ablate, "g_full": g_full, "g_census": g_census,
               "ratio": (g_census / g_full) if g_full else None},
        g_full > 0 and (g_census / g_full) >= 0.80, "(census-only - reset) / (full - reset) >= 0.80 (familiar)")

    # F7
    frozen = pooled_frozen(hists, "C4")
    diff = full - frozen
    add("F7", {"C4_full": full, "C4_frozen_acquisition_at_24": frozen, "difference": diff},
        0.0 <= diff <= 0.05, "full - frozen-acquisition in [0.00, 0.05] (familiar)")

    # F8 and F9 (per history, development)
    f8, f9 = [], []
    for h in hists:
        dev = h["development"]
        c2 = dev["development_ops"]["C2"]["constructions"]
        c5 = dev["development_ops"]["C5"]["constructions"]
        c4m = dev["development_ops"]["C4"]["matches"]
        acq = dev["acquisition_ops"]["constructions"]
        f8.append(c5 / c2)
        f9.append((c4m + acq) / c2)
    add("F8", {"per_history_C5_over_C2_constructions": [round(x, 4) for x in f8]},
        all(1.0 <= x <= 4.0 for x in f8), "C5/C2 constructions in [1.0, 4.0] for every Stage 3 development history")
    add("F9", {"per_history_learner_over_C2": [round(x, 4) for x in f9]},
        all(0.80 <= x <= 1.50 for x in f9), "(C4 matches + acquisition constructions)/C2 constructions in [0.80, 1.50]")

    # F10
    windows = []
    for h in hists:
        curve = h["development"]["learning_curve"]
        mid = curve[1]["summary"]["C4"]["minimal_rate"]
        late = curve[2]["summary"]["C4"]["minimal_rate"]
        windows.append({"history": h["history"], "w25_96": mid, "w97_192": late})
    f10_ok = all(w["w25_96"] >= 0.90 and w["w97_192"] >= 0.95 for w in windows)
    add("F10", {"per_history_windows": windows}, f10_ok, "per history: C4 in 25-96 >= 0.90 and in 97-192 >= 0.95")

    # F11: a gain is useful only if F2 gap >= 0.25 and F9 ratio <= 1.50 in the same histories
    useful = (c4f - c3f) >= 0.25 and all(x <= 1.50 for x in f9)
    add("F11", {"gap": c4f - c3f, "max_F9": max(f9)}, useful, "useful only if F2 gap >= 0.25 and F9 <= 1.50")

    summary = {"receipt": str(src), "population_table": table, "checks": checks,
               "passed": sum(c["result"] == "PASS" for c in checks), "failed": sum(c["result"] == "FAIL" for c in checks)}
    pathlib.Path(out).write_text(json.dumps(summary, indent=2) + "\n", encoding="utf-8", newline="\n")
    for c in checks:
        print(c["result"], c["id"], json.dumps(c["figure"]))
    print("passed", summary["passed"], "failed", summary["failed"])


def pooled_intervention(hists, key, arm):
    answered = minimal = 0
    for h in hists:
        block = h["evaluation"]["familiar"][key][arm]["summary"]
        answered += block["answered"]
        minimal += block["minimal"]
    return minimal / answered


def pooled_frozen(hists, arm):
    answered = minimal = 0
    for h in hists:
        block = h["evaluation"]["familiar"]["frozen_acquisition_variant"][arm]
        answered += block["answered"]
        minimal += block["minimal"]
    return minimal / answered


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
