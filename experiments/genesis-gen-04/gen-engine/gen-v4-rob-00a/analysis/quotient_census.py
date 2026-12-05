"""ROB-00A quotient census (frozen definitions in MEASUREMENT_DEFINITIONS_V01.md).

Input: observation rows from rob00a_census (census mode) and the gold judgments.
Output: per-level census metrics, collision-by-relation tables and first failing boundary counts.
Missing observations are encoded as the token "NA" and are never coerced to zero.
"""
import json
import sys
from collections import Counter, defaultdict

NA = "NA"


def key_of(row, level):
    """Observation-equivalence key for a pair at a declared level (exact, bit-level)."""
    v0 = (
        row["query_tokens"],
        row["group_count"],
        row["touched"],
        row["coverage_bits"] if row["touched"] else NA,
    )
    if level == "V0":
        return v0
    # Acquisition observations only. Retrieval decisions (in_menu, selected, delivered) are
    # downstream outputs and are NOT part of any observation key (MEASUREMENT_DEFINITIONS_V01 §2).
    acq = v0 + (
        row["scored"],
        row["tier"] if row["scored"] else NA,
        row["score_bits"] if row["scored"] else NA,
        tuple(row["strength_bits"]) if row["strength_bits"] is not None else NA,
        row["inventory_rank"] if row["inventory_rank"] is not None else NA,
    )
    if level == "V1":
        return acq
    if level == "V4":
        return acq + (row["source_type"] if row["source_type"] is not None else NA,)
    if level == "V1X":  # legacy key (superseded): acquisition + retrieval outputs; comparison only
        return acq + (row["in_menu"], row["selected"], row["delivered"])
    # Completion pass (2026-12-04): bag-invariant acquisition level and structural (order-sensitive) level.
    # V1A = bag-invariant AND identifier-invariant acquisition fields. inventory_rank is excluded:
    # per-item identifier test (C-ID, per item) showed it changes under passage reversal because of an
    # identifier tie-break (D8 section 2). score_bits is excluded because it is order-sensitive.
    if level == "V1A":
        return v0 + (
            row["scored"],
            row["tier"] if row["scored"] else NA,
            tuple(row["strength_bits"]) if row["strength_bits"] is not None else NA,
        )
    # Decomposition of V1 (completion pass): V1S = V1A + score_bits (order-sensitive, identifier-free);
    # V1R = V1A + inventory_rank (identifier tie-break, C-ID fails). Used only to attribute V1's gain.
    if level == "V1S":
        return key_of(row, "V1A") + (row["score_bits"] if row["scored"] else NA,)
    if level == "V1R":
        return key_of(row, "V1A") + (row["inventory_rank"] if row["inventory_rank"] is not None else NA,)
    # V2 = V1 + structural: winner positions (group, namespace, (field, pos, seg) occurrences).
    if level in ("V2", "V2A"):
        wp = row.get("winner_positions")
        if wp is None:
            wkey = NA
        else:
            wkey = tuple((g, ns, tuple(tuple(o) for o in occ)) for g, ns, occ in wp)
        # V2 = V1 + positions; V2A = V1A + positions (the clean bag-invariant-to-structural step)
        return (acq if level == "V2" else key_of(row, "V1A")) + (wkey,)
    raise ValueError(level)


def loo_accuracy(classes, n, global_majority_grade):
    """Leave-one-out class-majority accuracy (out-of-sample ceiling, frozen definition).

    For each item, predict the majority grade of the OTHER members of its class, ties broken
    toward the lower grade. An item with no other class members is predicted with the global
    majority grade. This removes the in-sample advantage that singleton classes give the
    in-sample ceiling.
    """
    correct = 0
    for members in classes.values():
        counts = Counter(m["grade"] for m in members)
        for m in members:
            others = counts.copy()
            others[m["grade"]] -= 1
            if others[m["grade"]] == 0:
                del others[m["grade"]]
            if not others:
                pred = global_majority_grade
            else:
                best = max(others.values())
                pred = min(g for g, c in others.items() if c == best)
            correct += int(pred == m["grade"])
    return correct / n


def census_level(items, level):
    classes = defaultdict(list)
    for it in items:
        classes[key_of(it, level)].append(it)
    n = len(items)
    singleton_items = sum(len(v) for v in classes.values() if len(v) == 1)
    nontrivial_items = n - singleton_items
    conflicting = {}
    ceiling_hits = 0
    for k, members in classes.items():
        labels = Counter(m["grade"] for m in members)
        ceiling_hits += max(labels.values())
        if len(labels) > 1:
            conflicting[k] = members
    conflict_items = sum(len(v) for v in conflicting.values())
    base_counts = Counter(m["grade"] for m in items)
    majority_baseline = max(base_counts.values()) / n
    global_majority_grade = min(g for g, c in base_counts.items() if c == max(base_counts.values()))
    loo = loo_accuracy(classes, n, global_majority_grade)
    ceiling = ceiling_hits / n
    relevant = [m for m in items if m["grade"] > 0]
    rel_in_conflict = sum(1 for m in relevant if key_of(m, level) in conflicting)
    rel_singleton = sum(1 for m in relevant if len(classes[key_of(m, level)]) == 1)
    return {
        "level": level,
        "items": n,
        "classes": len(classes),
        "singleton_mass": round(singleton_items / n, 4),
        "nontrivial_collision_mass": round(nontrivial_items / n, 4),
        "conflicting_classes": len(conflicting),
        "conflicting_item_mass": round(conflict_items / n, 4),
        "conflicting_items": conflict_items,
        "classification_ceiling_grade": round(ceiling, 4),
        "majority_baseline_grade": round(majority_baseline, 4),
        "ceiling_gain_over_majority": round(ceiling - majority_baseline, 4),
        "loo_class_accuracy": round(loo, 4),
        "loo_gain_over_majority": round(loo - majority_baseline, 4),
        "relevant_items": len(relevant),
        "relevant_in_conflicting_class": rel_in_conflict,
        "relevant_singleton": rel_singleton,
        "conflicting_members": conflicting,
    }


def strip(c):
    return {k: v for k, v in c.items() if k != "conflicting_members"}


def relevant_collision_profile(items, conflicting):
    """Which relevant pairs (grade > 0) collide with conflicting labels, by relation tag and source type."""
    in_conflict = set()
    for members in conflicting.values():
        for m in members:
            in_conflict.add((m["qid"], m["pid"]))
    by_tag = Counter()
    by_tag_total = Counter()
    by_source = Counter()
    for it in items:
        if it["grade"] > 0:
            by_tag_total[it["relation_tag"]] += 1
            if (it["qid"], it["pid"]) in in_conflict:
                by_tag[it["relation_tag"]] += 1
                by_source[it["source_type"]] += 1
    return {
        tag: {"relevant_pairs": by_tag_total[tag], "in_conflicting_class": by_tag[tag]}
        for tag in sorted(by_tag_total)
    }, dict(by_source)


def first_failing_boundary(it):
    if it["grade"] == 0:
        return None
    if not it["touched"]:
        return "not_accessible_lexically"
    if not it["scored"]:
        return "touched_not_scored"
    if not it["in_menu"]:
        return "scored_not_in_menu"
    if not it["selected"]:
        return "in_menu_not_selected"
    if not it["delivered"]:
        return "selected_lost_at_packing"
    return "delivered"


def main(rows_path, judgments_path, doc_map_path, out_path):
    rows = json.load(open(rows_path, encoding="utf-8"))["rows"]
    judg = json.load(open(judgments_path, encoding="utf-8"))
    doc_index = {d: i for i, d in enumerate(json.load(open(doc_map_path, encoding="utf-8")))}
    gold = {}
    for j in judg:
        gold[(j["query_id"], doc_index[j["doc_id"]])] = j
    items = []
    for r in rows:
        g = gold.get((r["qid"], r["pid"]))
        if g is None:
            raise SystemExit(f"unjudged pair {r['qid']} {r['pid']}")
        items.append({**r, "grade": g["grade"], "relation_tag": g["relation_tag"], "provenance": g["provenance"]})

    result = {"schema": "rob00a.census/v1", "items": len(items), "levels": {}}
    for level in ["V0", "V1", "V4", "V1X"]:
        c = census_level(items, level)
        profile, by_source = relevant_collision_profile(items, c["conflicting_members"])
        result["levels"][level] = {
            **strip(c),
            "relevant_collision_profile_by_relation_tag": profile,
            "relevant_collision_source_types": by_source,
            "independent_relation_tags_in_conflicts": sorted({t for t, v in profile.items() if v["in_conflicting_class"] > 0}),
        }
    result["grade_distribution"] = dict(Counter(i["grade"] for i in items))
    result["first_failing_boundary_relevant"] = dict(Counter(first_failing_boundary(i) for i in items if i["grade"] > 0))
    avail = {}
    for f in ["coverage_bits", "score_bits", "tier", "strength_bits", "inventory_rank"]:
        avail[f] = round(sum(1 for i in items if i.get(f) is not None) / len(items), 4)
    result["observation_availability"] = avail
    json.dump(result, open(out_path, "w", encoding="utf-8"), indent=1)
    print(json.dumps({k: v for k, v in result.items() if k != "levels"}, indent=1))
    for level, v in result["levels"].items():
        print(level, {k: v[k] for k in ["classes", "singleton_mass", "conflicting_classes", "conflicting_item_mass", "classification_ceiling_grade"]})


if __name__ == "__main__":
    main(*sys.argv[1:5])
