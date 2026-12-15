"""ROB-02A natural-source typed panel: manual annotations (AI-only, written before the natural run).

Source: gen-v4-rob-01bn/sources/kep_candidate_lines.json (pinned ROB-01B-N lines; line numbers are
the 1-based indices in that file). Each line was read and typed by hand: predicate (or unsupported
label), operands (document KEP and the KEP it names), polarity, modality, and the reference state
relative to the query. Sigma is the single corpus scope 'kep-corpus' for all lines; time is not
typed (undated query, t=None). The operator is run on these annotations, not on raw text.
Output: inputs/rob02a_natural_annotations.json
"""
import json
import os

HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(HERE, "..", "inputs", "rob02a_natural_annotations.json")

NS = "kep-corpus"


def K(n):
    return {"id": f"KEP-{n}", "kind": "kep", "gran": "kep"}


def W(line, pred, doc, other, state, reason, rel, why, p="asserted", rho=None):
    return {"line": line, "pred": pred, "a1": K(doc), "a2": K(other) if other else K(doc),
            "p": p, "m": "established", "sigma": NS, "t": None, "alpha": None,
            "rho": rho or [f"nat-{line}"], "order": "ordered",
            "reference": {"state": state, "reason": reason, "rel": rel}, "why": why}


U = "unsupported:"
ROOTS = [
    {"root": "nat-N01", "pred": "depends_on", "slots": ["KEP-6122", "KEP-1287"], "menu": [
        W(28, "depends_on", 6122, 1287, "SUPPORT", "applicable", "strong", "'This KEP depends on KEP-1287'"),
        W(14, U + "interacts_with", 2570, 1287, "UNRESOLVED", "unsupported_predicate", "none", "'Verified feature interactions with In-Place Pod Resize'"),
        W(18, U + "section_link", 5419, 1287, "UNRESOLVED", "unsupported_predicate", "none", "'Extended Metrics (From KEP-1287)' heading"),
        W(19, U + "consistent_with", 5419, 1287, "UNRESOLVED", "unsupported_predicate", "none", "'Consistent with KEP-1287 (Swap)'"),
        W(22, U + "enhances", 5554, 1287, "UNRESOLVED", "unsupported_predicate", "none", "'This proposal enhances KEP-1287'"),
        W(52, U + "references", 6395, 1287, "UNRESOLVED", "unsupported_predicate", "none", "KEP-1287 link in an opening sentence"),
    ]},
    {"root": "nat-N02", "pred": "depends_on", "slots": ["KEP-6072", "KEP-5491"], "menu": [
        W(27, "depends_on", 6072, 5491, "SUPPORT", "applicable", "strong", "'depends on KEP-5491 ... which has its own graduation'"),
        W(26, U + "section_link", 6072, 5491, "UNRESOLVED", "unsupported_predicate", "none", "'Decoupling from KEP-5491 graduation' link"),
        W(39, U + "section_link", 6080, 5491, "UNRESOLVED", "unsupported_predicate", "none", "'Interaction with KEP-5491' link in another KEP"),
    ]},
    {"root": "nat-N03", "pred": "supersedes", "slots": ["KEP-5882", "KEP-3973"], "menu": [
        W(6, U + "split", 3973, 5882, "UNRESOLVED", "unsupported_predicate", "none", "'KEP-3973 was split into KEP-5882' (split is outside the vocabulary; not forced to supersedes)"),
        W(7, U + "split", 5882, 3973, "UNRESOLVED", "unsupported_predicate", "none", "same sentence in the other KEP"),
    ]},
    {"root": "nat-N04", "pred": "merged_into", "slots": ["KEP-5832", "KEP-4671"], "menu": [
        W(31, "merged_into", 5832, 4671, "SUPPORT", "applicable", "strong", "'KEP-5832 merged into KEP-4671 as a single consolidated KEP' (dated 2026-03; date not typed)"),
        W(32, U + "coordinates", 5732, 5832, "UNRESOLVED", "unsupported_predicate", "none", "'will be extended to allow' (planned coordination, not merge)"),
    ]},
    {"root": "nat-N05", "pred": "depends_on", "slots": ["KEP-5981", "KEP-5690"], "menu": [
        W(n, U + "composes_with", 5981, 5690, "UNRESOLVED", "unsupported_predicate", "none", "'Composition with DRA Preemption (KEP-5690)' link")
        for n in (33, 34, 35, 36, 37)
    ]},
    {"root": "nat-N06", "pred": "depends_on", "slots": ["KEP-6406", "KEP-5004"], "menu": [
        W(42, U + "builds_on", 6406, 5004, "UNRESOLVED", "unsupported_predicate", "none", "'builds entirely on the existing ... scaffolding introduced for KEP-5004'"),
        W(43, U + "exposes", 6406, 5004, "UNRESOLVED", "unsupported_predicate", "none", "'None identified beyond what KEP-5004 ... already expose'"),
        W(44, U + "mention_only", 6406, 5004, "UNRESOLVED", "unsupported_predicate", "none", "design bullet naming both KEPs"),
    ]},
    {"root": "nat-N07", "pred": "implements", "slots": ["KEP-3257", "KEP-2451"], "menu": [
        W(48, "implements", 3257, 2451, "SUPPORT", "applicable", "strong",
          "'The same heuristic is also implemented by ... (KEP-3257)'; heuristic referent KEP-2451 is in line 47 (two-span grounding)", rho=["nat-47", "nat-48"]),
        W(47, U + "introduces", 2451, 2451, "UNRESOLVED", "unsupported_predicate", "none", "'KEP-2451 introduced a heuristic'"),
    ]},
    {"root": "nat-N08", "pred": "derived_from", "slots": ["KEP-5474", "KEP-3857"], "menu": [
        W(20, U + "follows_pattern", 5474, 3857, "UNRESOLVED", "unsupported_predicate", "none", "'follows the alpha pattern used by KEP-3857'"),
        W(21, U + "shares_pattern", 5474, 3857, "UNRESOLVED", "unsupported_predicate", "none", "'The dominant pattern ... (KEP-3857, KEP-4639, KEP-2400)'"),
    ]},
    {"root": "nat-N09", "pred": "merged_into", "slots": ["KEP-6090", "KEP-6035"], "menu": [
        W(23, "merged_into", 6090, 6035, "SUPPORT", "applicable", "strong", "'KEP-6035 and KEP-6090 merged into this KEP per reviewer feedback'"),
        W(24, U + "history", 6090, 6035, "UNRESOLVED", "unsupported_predicate", "none", "history sentence: 'initially proposed as a standalone KEP'"),
    ]},
    {"root": "nat-N10", "pred": "depends_on", "slots": ["KEP-5073", "KEP-4153"], "menu": [
        W(1, U + "links_to", 5073, 4153, "UNRESOLVED", "unsupported_predicate", "none", "'Use CEL and OpenAPI libraries ... (KEP-4153)' link"),
        W(2, U + "moves_validation", 6164, 5073, "UNRESOLVED", "unsupported_predicate", "none", "'KEP-5073: Declarative Validation ... move validation'"),
    ]},
    {"root": "nat-N11", "pred": "depends_on", "slots": ["KEP-2232", "KEP-5440"], "menu": [
        W(5, U + "section_link", 2232, 5440, "UNRESOLVED", "unsupported_predicate", "none", "'Update related to KEP-5440' link"),
        W(30, U + "section_link", 2926, 5440, "UNRESOLVED", "unsupported_predicate", "none", "same link text in another KEP"),
    ]},
    {"root": "nat-N12", "pred": "supersedes", "slots": ["KEP-6090", "KEP-6035"], "menu": [
        W(23, "merged_into", 6090, 6035, "PREDICATE_MISMATCH", "predicate_mismatch", "none", "merged_into is not supersedes"),
        W(24, U + "history", 6090, 6035, "UNRESOLVED", "unsupported_predicate", "none", "history sentence"),
    ]},
]


def build():
    roots = []
    for r in ROOTS:
        menu = []
        for i, w in enumerate(r["menu"]):
            wid = f"{r['root']}-L{w['line']:02d}"
            x = dict(w)
            x["wid"] = wid
            x["text"] = w["why"]
            x["dup_of"] = None
            menu.append(x)
        q = {"qid": f"{r['root']}-verify", "kind": "verify", "pred": r["pred"], "slots": r["slots"],
             "sigma": NS, "granularity": None, "t": None, "answers": None, "menu": menu}
        roots.append({"root_id": r["root"], "source": "ROB-01B-N kep_candidate_lines.json", "queries": [q]})
    grounded = [f"nat-{i}" for i in range(1, 53)]
    out = {"schema": "rob02a.natural_annotations/v01", "annotator": "AI-only (single author)",
           "annotated_before": "natural operator run", "grounded_spans": grounded, "roots": roots}
    os.makedirs(os.path.dirname(OUT), exist_ok=True)
    with open(OUT, "w", encoding="utf-8", newline="\n") as f:
        json.dump(out, f, indent=1, ensure_ascii=False)
        f.write("\n")
    n = sum(len(q["menu"]) for r in roots for q in r["queries"])
    print("roots", len(roots), "witness annotations", n, "->", os.path.abspath(OUT))


if __name__ == "__main__":
    build()
