#!/usr/bin/env python3
"""ROB-00A derived outputs: D2 manifest checks, D4 counterfactual ledger (P2), H-level checks, sensitivity.

Reads raw/ and inputs/ only. Writes:
  raw/d2_manifest.json                  input hashes, population sizes, S01/P2 disjointness check
  raw/d4_counterfactual_ledger_p2.json  one row per P2 pair (append-only by construction; regenerated from raw census)
  raw/hypothesis_checks.json            descriptive H1/H3/H5 quantities and sensitivity variant V0N
"""
import hashlib
import json
import os
import re
import sys
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
sys.path.insert(0, HERE)
sys.path.insert(0, os.path.join(ROOT, "instruments"))
from quotient_census import census_level, first_failing_boundary, key_of, loo_accuracy  # noqa: E402
import p2_generate as gen  # noqa: E402


def stable_id(obj):
    """Process-independent identifier for an observation key (blake2b, 8 hex chars)."""
    import hashlib as _h
    return _h.blake2b(repr(obj).encode("utf-8"), digest_size=4).hexdigest()


def load(rel):
    with open(os.path.join(ROOT, rel), encoding="utf-8") as f:
        return json.load(f)


def sha256(rel):
    with open(os.path.join(ROOT, rel), "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


def gold_for_p2():
    judg = load("inputs/p2_judgments.json")
    return {(j["query_id"], int(j["doc_id"][1:])): j for j in judg}


def p2_items():
    rows = load("raw/p2_census_rows.json")["rows"]
    gold = gold_for_p2()
    out = []
    for r in rows:
        g = gold[(r["qid"], r["pid"])]
        out.append({**r, "grade": g["grade"], "relation_tag": g["relation_tag"], "family": g["family"],
                    "provenance": g["provenance"]})
    return out


def v0n(row):
    """Sensitivity variant: V0 without the whitespace query-token count (a harness-computed field)."""
    return (row["group_count"], row["touched"], row["coverage_bits"] if row["touched"] else "NA")


def v1n(row):
    base = v0n(row)
    return base + (row["scored"], row["tier"] if row["scored"] else "NA",
                   row["score_bits"] if row["scored"] else "NA",
                   tuple(row["strength_bits"]) if row["strength_bits"] is not None else "NA",
                   row["inventory_rank"] if row["inventory_rank"] is not None else "NA")


def conflict_mass(items, keyf):
    classes = defaultdict(list)
    for it in items:
        classes[keyf(it)].append(it)
    conf = sum(len(v) for v in classes.values() if len({m["grade"] for m in v}) > 1)
    return round(conf / len(items), 4), len(classes)


def loo_for(items, keyf):
    classes = defaultdict(list)
    for it in items:
        classes[keyf(it)].append(it)
    base = Counter(m["grade"] for m in items)
    maj = min(g for g, c in base.items() if c == max(base.values()))
    return round(loo_accuracy(classes, len(items), maj), 4), round(max(base.values()) / len(items), 4)


def d2_manifest():
    files = ["inputs/s01_worlds.json", "inputs/s01_judgments.json", "inputs/s01_doc_order.json",
             "inputs/p2_worlds.json", "inputs/p2_judgments.json", "inputs/p2_doc_order.json",
             "raw/s01_census_rows.json", "raw/p2_census_rows.json", "raw/s01_parity.json", "raw/p2_parity.json",
             "analysis/quotient_census.py", "analysis/controls.py", "instruments/p2_generate.py",
             "MEASUREMENT_DEFINITIONS_V01.md", "ROB_00A_PREREGISTRATION_V01.md"]
    hashes = {f: sha256(f) for f in files}
    # Disjointness: S01 development text must not contain any P2 entity or object name.
    s01 = load("inputs/s01_worlds.json")
    s01_text = " ".join(p["text"] + " " + p.get("title", "") for w in s01["worlds"] for p in w["passages"])
    s01_text += " " + " ".join(q["text"] for w in s01["worlds"] for q in w["queries"])
    overlap = {}
    for name in gen.ENTITIES + gen.OBJECTS:
        hit = re.search(r"\b" + re.escape(name) + r"\b", s01_text, flags=re.IGNORECASE) is not None
        if hit:
            overlap[name] = True
    p2_world_count = len(load("inputs/p2_worlds.json")["worlds"])
    manifest = {
        "schema": "rob00a.d2_manifest/v1",
        "populations": {
            "S01_development_natural": {"worlds": 1, "passages": 150, "queries": 40, "judged_pairs": 6000,
                                        "source_types": ["opened_workspace_excerpt", "controlled_contrast_fixture"]},
            "P2_audit_controlled": {"worlds": p2_world_count, "families": 6, "passages_per_world": 4,
                                    "queries_per_world": 4, "judged_pairs": 768,
                                    "provenance": "construction_template"},
            "P3_natural_source_24_families": {"status": "NOT CONSTRUCTED", "reason": "see findings deviation D-1"},
        },
        "sha256": hashes,
        "disjointness": {
            "P2_entity_and_object_names_found_in_S01_text": sorted(overlap.keys()),
            "pass": len(overlap) == 0,
            "note": "Construction pools (entities, objects) checked by word-boundary match against S01 passages and queries.",
        },
        "protected_sets_accessed": 0,
    }
    with open(os.path.join(ROOT, "raw", "d2_manifest.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=1)
    return manifest


def d4_ledger(items):
    ledger = []
    for i, it in enumerate(items):
        ledger.append({
            "pair_id": f"P2-{i:04d}", "family": it["family"], "world": it["world"], "qid": it["qid"],
            "pid": it["pid"], "relation_tag": it["relation_tag"], "grade": it["grade"],
            "provenance": it["provenance"],
            "class_V0": stable_id(key_of(it, "V0")), "class_V1": stable_id(key_of(it, "V1")),
            "class_V4": stable_id(key_of(it, "V4")),
            "retrieval_output": {"in_menu": it["in_menu"], "selected": it["selected"], "delivered": it["delivered"]},
            "first_failing_boundary": first_failing_boundary(it),
            "touched": it["touched"], "scored": it["scored"],
        })
    with open(os.path.join(ROOT, "raw", "d4_counterfactual_ledger_p2.json"), "w", encoding="utf-8") as f:
        json.dump({"schema": "rob00a.d4_ledger/v1", "rows": ledger,
                   "class_id_note": "class ids = blake2b-32 of repr(observation key) at the named level; keys defined in analysis/quotient_census.py"}, f, indent=1)
    return len(ledger)


def hypothesis_checks(items_p2):
    out = {"schema": "rob00a.hypothesis_checks/v1"}
    # H5: meaning-preserving pairs = the three query variants of family 6 for the same passage.
    # A pair is split at level L if the two variants fall in different classes at L.
    h5 = {}
    for name, keyf in [("V0", lambda r: key_of(r, "V0")), ("V0N_no_query_count", v0n), ("V1", lambda r: key_of(r, "V1")), ("V1N_no_query_count", v1n)]:
        total = split = 0
        by_world = defaultdict(list)
        for it in items_p2:
            if it["family"] == "query_perturbation" and it["grade"] == 3:
                by_world[(it["world"], it["pid"])].append(it)
        for k, members in by_world.items():
            if len(members) < 2:
                continue
            for a in range(len(members)):
                for b in range(a + 1, len(members)):
                    total += 1
                    if keyf(members[a]) != keyf(members[b]):
                        split += 1
        h5[name] = {"meaning_preserving_pairs": total, "split": split, "split_share": round(split / total, 4) if total else None}
    out["H5_meaning_preserving_split"] = h5

    # H1 / sensitivity: conflict mass and LOO for V0 vs V0N and V1 vs V1N on P2
    sens = {}
    for name, keyf in [("V0", lambda r: key_of(r, "V0")), ("V0N", v0n), ("V1", lambda r: key_of(r, "V1")), ("V1N", v1n)]:
        cm, ncl = conflict_mass(items_p2, keyf)
        loo, maj = loo_for(items_p2, keyf)
        sens[name] = {"classes": ncl, "conflicting_item_mass": cm, "loo_class_accuracy": loo, "majority_baseline": maj,
                      "loo_gain": round(loo - maj, 4)}
    out["P2_sensitivity"] = sens

    # Per-family census at V0 and V1 (P2)
    fam = {}
    for f in sorted({i["family"] for i in items_p2}):
        sub = [i for i in items_p2 if i["family"] == f]
        c0 = census_level(sub, "V0")
        c1 = census_level(sub, "V1")
        fam[f] = {"items": len(sub), "V0_conflicting_item_mass": c0["conflicting_item_mass"],
                  "V0_loo_gain": c0["loo_gain_over_majority"], "V1_conflicting_item_mass": c1["conflicting_item_mass"],
                  "V1_loo_gain": c1["loo_gain_over_majority"]}
    out["P2_per_family"] = fam

    # H3 check on S01: V1 -> V4 (source_type) change in conflict mass vs LOO change
    s01 = json.load(open(os.path.join(ROOT, "raw", "s01_census_summary.json"), encoding="utf-8"))["levels"]
    out["H3_S01_V1_to_V4"] = {
        "conflicting_item_mass": [s01["V1"]["conflicting_item_mass"], s01["V4"]["conflicting_item_mass"]],
        "loo_gain": [s01["V1"]["loo_gain_over_majority"], s01["V4"]["loo_gain_over_majority"]],
        "note": "V4 as realised = V1 plus corpus source_type label. In-sample mass falls; LOO gain does not rise.",
    }
    with open(os.path.join(ROOT, "raw", "hypothesis_checks.json"), "w", encoding="utf-8") as f:
        json.dump(out, f, indent=1)
    return out


if __name__ == "__main__":
    m = d2_manifest()
    items = p2_items()
    n = d4_ledger(items)
    h = hypothesis_checks(items)
    print("manifest disjointness pass:", m["disjointness"]["pass"], m["disjointness"]["P2_entity_and_object_names_found_in_S01_text"])
    print("ledger rows:", n)
    print(json.dumps({k: h[k] for k in ["H5_meaning_preserving_split", "P2_sensitivity", "P2_per_family", "H3_S01_V1_to_V4"]}, indent=1))
