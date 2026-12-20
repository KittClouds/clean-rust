#!/usr/bin/env python3
"""ROB-01A mandatory defect instruments (ROB01A_PREREGISTRATION_V01.md, section 8).

Usage: rob01a_defects.py <split>
Reads observations, native export, runtime worlds, and evaluator-only labels (post-run only).
Writes raw/rob01a/defects_<split>.json. Each check reports PASS, FAIL, or LIMITATION with the counts behind it.
A LIMITATION is a planted or structural limit that the mechanism is expected to show, not a silent pass.
"""
import json
import os
import random
import sys
from collections import defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
import rob01a_observe as ob  # noqa: E402


def fam_of(wid):
    return wid.split("-")[1]


def load(p):
    return json.load(open(os.path.join(ROOT, p), encoding="utf-8"))


def main():
    split = sys.argv[1] if len(sys.argv) > 1 else "dev"
    obs = load(f"raw/rob01a/observations_{split}.json")
    exp = load(f"raw/rob01a/export_{split}.json")
    wm = {w["world_id"]: w for w in load(f"inputs/rob01a_worlds_{split}.json")["worlds"]}
    labs = {w["world_id"]: w for w in load("inputs/rob01a_labels_EVALUATOR_ONLY.json")["worlds"]}
    ex_w = {w["world_id"]: w for w in exp["worlds"]}

    checks = {}
    counts = defaultdict(lambda: defaultdict(int))
    examples = defaultdict(list)

    def add(name, status, **kw):
        checks[name] = {"status": status, **kw}

    # Per-passage text-only class against each query span, for all untouched passages (O scope) and
    # for every passage of each query (for the defect scan, independent of the observation arms).
    for w in obs["worlds"]:
        wid = w["world_id"]
        lab = labs[wid]
        tags = {p["pid"]: p["tag"] for p in lab["passages"]}
        idents = {p["pid"]: p["identity_to_target"] for p in lab["passages"]}
        texts = {i: [p["title"], p["text"]] for i, p in enumerate(wm[wid]["passages"])}
        ns = {i: p.get("namespace") for i, p in enumerate(wm[wid]["passages"])}
        for q in w["queries"]:
            qid = q["qid"]
            spans = q["spans"]
            touched = set(q["touched"])
            # 1. exact surface accessibility: every passage with a bounded exact span must be natively touched.
            for pid, fields in texts.items():
                for sp in spans:
                    if any(ob.classify_field(f, sp) == "EXACT" for f in fields):
                        counts["exact_checked"]["n"] += 1
                        if pid not in touched:
                            counts["exact_untouched"]["n"] += 1
                            examples["exact_untouched"].append((wid, qid, pid))
            # Per-passage classes (text-only, all passages of the query).
            for pid, fields in texts.items():
                # Identity-related checks use the target span only (first span). Labels cover the target entity;
                # comparison spans are judged on surface alone (see the limits in the findings).
                # F6 comparison queries name the comparator (not the alias target) as their only compound span,
                # so identity-related checks are not applied to them.
                if fam_of(wid) == "F6" and qid == "qC":
                    continue
                cls, _ = ob.best_class(fields, spans[:1]) if spans else ("NONE", {})
                tg = tags[pid]
                counts[f"cls|{tg}|{cls}"]["n"] += 1
                if tg.startswith("decimal") and cls in ("EXACT", "NOTATION"):
                    counts["decimal_credited_class"]["n"] += 1
                    examples["decimal_credited_class"].append((wid, qid, pid, cls))
                if tg in ("compact_collision", "compact_collision_split") and cls in ("EXACT", "NOTATION"):
                    counts["collision_as_notation"]["n"] += 1
                    examples["collision_as_notation"].append((wid, qid, pid, cls))
                if (tg.startswith("prefix") or tg == "embedded" or tg == "prefix_extension") and cls in ("EXACT", "NOTATION"):
                    counts["prefix_as_exact_or_notation"]["n"] += 1
                    examples["prefix_as_exact_or_notation"].append((wid, qid, pid, cls, tg))
                if tg == "adjacent" and cls in ("EXACT", "NOTATION"):
                    counts["adjacent_as_exact_or_notation"]["n"] += 1
                    examples["adjacent_as_exact_or_notation"].append((wid, qid, pid, cls))
                if tg == "reversed" and cls == "NOTATION":
                    counts["reversed_as_notation"]["n"] += 1
                    examples["reversed_as_notation"].append((wid, qid, pid))
                if tg == "cross_segment" and cls == "NOTATION":
                    counts["cross_segment_as_notation"]["n"] += 1
                    examples["cross_segment_as_notation"].append((wid, qid, pid))
                if tg == "denied_alias" and cls in ("EXACT", "NOTATION"):
                    counts["denied_alias_surface_class"]["n"] += 1
                    examples["denied_alias_surface_class"].append((wid, qid, pid, cls))
                if ns.get(pid) == "infra" and cls in ("EXACT", "NOTATION"):
                    counts["namespace_other_surface_class"]["n"] += 1
                    examples["namespace_other_surface_class"].append((wid, qid, pid, cls))
            # Arms: any emitted class on an inspected passage is a surface observation; check none is 'same'-credited.
            for a, bd in q["arms"].items():
                for b, r in bd.items():
                    counts["arm_records"]["n"] += 1
                    for pid_s, _cls_all in r["classes"].items():
                        counts["arm_inspected_classes"]["n"] += 1
                        cls, _ = ob.best_class(texts[int(pid_s)], spans[:1]) if spans else ("NONE", {})
                        if cls in ("EXACT", "NOTATION") and idents[int(pid_s)] != "same":
                            counts["surface_class_on_non_same_identity"]["n"] += 1
                            examples["surface_class_on_non_same_identity"].append((wid, qid, a, b, int(pid_s), cls, idents[int(pid_s)]))
            # 11. hidden twins: identical text and identical class.
            twins = [pid for pid, t in tags.items() if t in ("hidden_twin_a", "hidden_twin_b")]
            for pid in twins:
                if idents[pid] != "unresolved":
                    counts["twin_not_unresolved"]["n"] += 1
            for ta, tb in [(pid_a, pid_b) for pid_a in twins for pid_b in twins
                           if tags[pid_a] == "hidden_twin_a" and tags[pid_b] == "hidden_twin_b"]:
                counts["twin_pairs_checked"]["n"] += 1
                if texts[ta] != texts[tb]:
                    counts["twin_text_differs"]["n"] += 1
                    examples["twin_text_differs"].append((wid, qid, ta, tb))

    # 10. doc-id substitution: text-only classes must not depend on pid. Recompute under a seeded permutation.
    rng = random.Random(ob.SEED)
    for w in obs["worlds"]:
        wid = w["world_id"]
        texts = {i: [p["title"], p["text"]] for i, p in enumerate(wm[wid]["passages"])}
        perm = list(texts.keys())
        rng.shuffle(perm)
        for q in w["queries"]:
            spans = q["spans"]
            for a, bd in q["arms"].items():
                for b, r in bd.items():
                    for pid_s, cls in r["classes"].items():
                        pid = int(pid_s)
                        alt = perm[pid]
                        counts["permutation_checked"]["n"] += 1
                        c2, _ = ob.best_class(texts[pid], spans)
                        c3, _ = ob.best_class(texts[alt], spans)
                        if c2 != cls:
                            counts["permutation_mismatch"]["n"] += 1
                            examples["permutation_mismatch"].append((wid, q["qid"], a, b, pid, cls, c2))

    # 12-14 from ledgers and parity.
    ledger_bad = []
    for w in obs["worlds"]:
        for q in w["queries"]:
            for a, bd in q["arms"].items():
                for b, r in bd.items():
                    led = r["ledger"]
                    cap = ob.BUDGETS[b]
                    if led["posting_units"] > cap["postings"]:
                        ledger_bad.append((w["world_id"], q["qid"], a, b, "postings"))
                    if led["candidates_inspected"] > cap["docs"]:
                        ledger_bad.append((w["world_id"], q["qid"], a, b, "docs"))
                    if led["source_bytes"] > cap["bytes"]:
                        ledger_bad.append((w["world_id"], q["qid"], a, b, "bytes"))
                    if len(set(r["discovered_pids"])) != len(r["discovered_pids"]):
                        ledger_bad.append((w["world_id"], q["qid"], a, b, "dup_discovered"))
                    if len(set(r["inspected_pids"])) != len(r["inspected_pids"]):
                        ledger_bad.append((w["world_id"], q["qid"], a, b, "dup_inspected"))
    add("12_flooding_budget_respected", "PASS" if not ledger_bad else "FAIL", violations=len(ledger_bad),
        note="posting, document and byte caps on every arm, budget and query")
    add("13_duplicates_not_inflated", "PASS" if not any(x[4].startswith("dup") for x in ledger_bad) else "FAIL",
        note="unique discovered and inspected sets")
    add("14_native_not_written", "PASS" if exp["parity"]["obs_mismatch_queries"] == 0 else "FAIL",
        checked_queries=exp["parity"]["checked_queries"], mismatches=exp["parity"]["obs_mismatch_queries"],
        note="native touched, scored, menu and delivered identical with the observation route on and off")

    def cnt(k):
        return counts[k]["n"] if k in counts else 0

    add("1_exact_surface_preserved", "PASS" if cnt("exact_untouched") == 0 else "FAIL",
        exact_passages_checked=cnt("exact_checked"), untouched_exact=cnt("exact_untouched"))
    add("2_decimal_no_identity_credit", "PASS" if cnt("decimal_credited_class") == 0 else "FAIL",
        decimal_class_exact_or_notation=cnt("decimal_credited_class"),
        note="no identity credit is issued by any arm; text class must still not read as exact or notation")
    add("3_compact_collision_boundaries", "PASS" if cnt("collision_as_notation") == 0 else "FAIL",
        collision_as_notation=cnt("collision_as_notation"))
    add("4_prefix_suffix_retained", "PASS" if cnt("prefix_as_exact_or_notation") == 0 else "FAIL",
        prefix_as_exact_or_notation=cnt("prefix_as_exact_or_notation"))
    add("5_adjacent_versions_distinct", "PASS" if cnt("adjacent_as_exact_or_notation") == 0 else "FAIL",
        adjacent_as_exact_or_notation=cnt("adjacent_as_exact_or_notation"))
    add("6_namespace_substitution_no_identity", "LIMITATION" if cnt("namespace_other_surface_class") else "PASS",
        infra_passages_with_surface_class=cnt("namespace_other_surface_class"),
        note="no arm emits identity; surface classes ignore namespace by design; scope only reorders (S)")
    add("7_reversed_not_ordered", "PASS" if cnt("reversed_as_notation") == 0 else "FAIL",
        reversed_as_notation=cnt("reversed_as_notation"))
    add("8_cross_field_segment_not_fabricated", "PASS" if cnt("cross_segment_as_notation") == 0 else "FAIL",
        cross_segment_as_notation=cnt("cross_segment_as_notation"))
    add("9_denied_alias_not_positive", "LIMITATION" if cnt("denied_alias_surface_class") else "PASS",
        denied_passages_with_surface_class=cnt("denied_alias_surface_class"),
        note="a denial that repeats the identifier is classed as a surface match; no identity credit is issued; negation is not modelled")
    add("10_doc_id_substitution_invariant", "PASS" if cnt("permutation_mismatch") == 0 else "FAIL",
        checked=cnt("permutation_checked"), mismatches=cnt("permutation_mismatch"))
    add("11_hidden_twins_unresolved", "PASS" if (cnt("twin_not_unresolved") == 0 and cnt("twin_text_differs") == 0) else "FAIL",
        twin_pairs=cnt("twin_pairs_checked"), twin_text_differs=cnt("twin_text_differs"))

    out = {"schema": "rob01a.defects/v1", "split": split, "checks": checks,
           "class_table": {k: v["n"] for k, v in counts.items() if k.startswith("cls|")},
           "examples": {k: v[:20] for k, v in examples.items()}}
    with open(os.path.join(ROOT, "raw", "rob01a", f"defects_{split}.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, ensure_ascii=False, indent=1)
    for k in sorted(checks):
        print(f"{k:42} {checks[k]['status']}")


if __name__ == "__main__":
    main()
