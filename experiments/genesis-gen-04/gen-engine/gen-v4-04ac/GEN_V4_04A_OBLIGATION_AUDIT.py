"""V4-04A Step 0 obligation signature audit (offline; canonical tokens from tokdump.json; stdlib only).

Population: the 144 multi-witness queries of the exposed V02 developmental bundle (72 families x 2 queries).
Each query has one witness alternative with two spans (W1, W2), and one designed semantic foil passage.
Gold obligation structure (which span covers which query half) is used ONLY to define the audit's
reference partition. Runtime-observable signatures are computed from witness and foil token sequences
without that partition. Outputs GEN_V4_04A_OBLIGATION_AUDIT_V01.json.
"""
import hashlib
import json
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
TOK = HERE / "tokdump.json"
OUT = HERE / "GEN_V4_04A_OBLIGATION_AUDIT_V01.json"
WINDOW = 8  # edge window in canonical token positions (declared before measurement)


def groups_of(tokens, qset):
    return {t[0] for t in tokens if t[0] in qset}


def unordered_edges(tokens, qset):
    out = set()
    seq = [t for t in tokens if t[0] in qset]
    for i, a in enumerate(seq):
        for b in seq[i + 1:]:
            if b[1] - a[1] <= WINDOW and a[0] != b[0] and a[2] == b[2]:
                out.add(frozenset((a[0], b[0])))
    return out


def directed_edges(tokens, qset):
    out = set()
    seq = [t for t in tokens if t[0] in qset]
    for i, a in enumerate(seq):
        for b in seq[i + 1:]:
            if b[1] - a[1] <= WINDOW and a[0] != b[0] and a[2] == b[2]:
                out.add((a[0], b[0]))
    return out


def contiguous_phrase(tokens, phrase):
    toks = [t[0] for t in tokens]
    n = len(phrase)
    return any(toks[i:i + n] == phrase for i in range(len(toks) - n + 1))


def main():
    data = json.loads(TOK.read_text(encoding="utf-8"))["queries"]
    rows = []
    counts = Counter()
    for q in data:
        qtoks = [t[0] for t in q["query_tokens"]]
        qset = set(qtoks)
        spans = q["witness_alternatives"][0]
        w1 = spans[0]["span_text_tokens"]
        w2 = spans[1]["span_text_tokens"]
        foil = q["semantic_foils"][0]["passage_tokens"]
        # ---- representation 1: query-group membership ---------------------------------------
        g1, g2, gf = groups_of(w1, qset), groups_of(w2, qset), groups_of(foil, qset)
        new_g2 = g2 - g1
        # ---- representation 2: unordered edges; representation 3: directed edges ------------
        e1, e2, ef = unordered_edges(w1, qset), unordered_edges(w2, qset), unordered_edges(foil, qset)
        d1, d2, df = directed_edges(w1, qset), directed_edges(w2, qset), directed_edges(foil, qset)
        new_e2 = e2 - e1
        new_d2 = d2 - d1
        foil_cross_e = ef - (e1 | e2)
        foil_cross_d = df - (d1 | d2)
        # ---- representation 4: attributed edges (segment-attributed; packet has no typed relations)
        seg1 = {(t[0], t[2]) for t in w1 if t[0] in qset}
        seg2 = {(t[0], t[2]) for t in w2 if t[0] in qset}
        segf = {(t[0], t[2]) for t in foil if t[0] in qset}
        # ---- discrimination against the designed foil -----------------------------------------
        phrase_in_foil = contiguous_phrase(foil, qtoks)
        phrase_in_w1 = contiguous_phrase(w1, qtoks)
        phrase_in_w2 = contiguous_phrase(w2, qtoks)
        row = {
            "query_id": q["query_id"], "family_id": q["family_id"],
            "query_groups": len(qset),
            "w1_groups": len(g1), "w2_groups": len(g2), "foil_groups": len(gf),
            "w2_new_groups_over_w1": len(new_g2),
            "w2_groups_subset_of_foil": g2 <= gf,
            "w1_groups_subset_of_foil": g1 <= gf,
            "w2_new_unordered_edges_over_w1": len(new_e2),
            "w2_new_directed_edges_over_w1": len(new_d2),
            "w2_edges_subset_of_foil_unordered": e2 <= ef,
            "w2_edges_subset_of_foil_directed": d2 <= df,
            "foil_cross_witness_unordered_edges": len(foil_cross_e),
            "foil_cross_witness_directed_edges": len(foil_cross_d),
            "attributed_w2_new_over_w1": len(seg2 - seg1),
            "attributed_w2_subset_of_foil": seg2 <= segf,
            "query_phrase_in_foil": phrase_in_foil,
            "query_phrase_in_witness_passage": phrase_in_w1 or phrase_in_w2,
            "foil_stale_or_revision": bool(q["semantic_foils"][0]["stale_revision"] or q["semantic_foils"][0]["revision_group"]),
            "witness_stale_or_revision": any(sp.get("passage_stale") or sp.get("revision_group") for sp in spans),
        }
        rows.append(row)
        counts["queries"] += 1
        counts["w2_adds_new_groups"] += int(len(new_g2) > 0)
        counts["w2_groups_saturated_by_w1"] += int(len(new_g2) == 0)
        counts["w2_adds_new_directed_edges"] += int(len(new_d2) > 0)
        counts["w2_groups_subset_of_foil"] += int(row["w2_groups_subset_of_foil"])
        counts["w2_edges_subset_of_foil_unordered"] += int(row["w2_edges_subset_of_foil_unordered"])
        counts["w2_edges_subset_of_foil_directed"] += int(row["w2_edges_subset_of_foil_directed"])
        counts["foil_has_cross_witness_edges"] += int(len(foil_cross_d) > 0)
        counts["query_phrase_in_foil"] += int(phrase_in_foil)
        counts["query_phrase_in_witness_passage"] += int(row["query_phrase_in_witness_passage"])
        counts["stale_or_revision_any"] += int(row["foil_stale_or_revision"] or row["witness_stale_or_revision"])

    n = len(rows)
    summary = {k: v for k, v in counts.items()}
    summary["queries"] = n
    result = {
        "schema": "genesis.gen_v4_04a.obligation_audit/v1",
        "population": "V02 developmental bundle, 144 multi-witness queries (72 families)",
        "window_tokens": WINDOW,
        "sha256_tokdump": hashlib.sha256(TOK.read_bytes()).hexdigest(),
        "representations": {
            "R1_query_group_membership": "distinct query groups matched by the witness passage tokens",
            "R2_unordered_query_group_edges": "unordered pairs of query groups within a window in the same segment",
            "R3_directed_query_group_edges": "ordered pairs (earlier, later) within the window",
            "R4_attributed_relationships": "segment-attributed group membership; packet carries no typed relations, so attribute = segment id only",
            "R5_provenance": "passage identity and revision metadata (no independent provenance is present in the bundle)",
            "R6_sub_obligation_correspondence": "GOLD ONLY (which span covers which query half). Not a runtime signature; not used for any rule.",
        },
        "summary": summary,
        "answers": {
            "second_witness_contributes_new_groups": f"{summary.get('w2_adds_new_groups', 0)}/{n}",
            "second_witness_saturated_by_first_group_coverage": f"{summary.get('w2_groups_saturated_by_w1', 0)}/{n}",
            "foil_contains_second_witness_groups": f"{summary.get('w2_groups_subset_of_foil', 0)}/{n}",
            "foil_contains_second_witness_directed_edges": f"{summary.get('w2_edges_subset_of_foil_directed', 0)}/{n}",
            "foil_has_cross_witness_directed_edges_absent_from_witnesses": f"{summary.get('foil_has_cross_witness_edges', 0)}/{n}",
            "witness_spans_cross_edges_by_construction": "0 (witness spans are separate passages; no cross-passage edge is defined)",
            "full_query_phrase_in_foil": f"{summary.get('query_phrase_in_foil', 0)}/{n}",
            "full_query_phrase_in_witness_passages": f"{summary.get('query_phrase_in_witness_passage', 0)}/{n}",
            "stale_or_revision_metadata_present": f"{summary.get('stale_or_revision_any', 0)}/{n}",
        },
        "per_query": rows,
    }
    OUT.write_text(json.dumps(result, indent=1, ensure_ascii=False), encoding="utf-8", newline="\n")
    print(json.dumps(result["answers"], indent=1))


if __name__ == "__main__":
    main()
