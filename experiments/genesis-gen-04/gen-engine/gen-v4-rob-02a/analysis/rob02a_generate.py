"""ROB-02A controlled instrument generator (run once per split; hash recorded).

Six strata x four roots per split (development: 24 roots; fresh audit: 24 roots).
Per root:
  - basic verify query, menu of 10-14 witnesses;
  - crowded find query (answers B, B2), menu of 32-40 witnesses;
  - R3 roots also carry a repeated-variable find query.
Reference states and relevance are FIXED BY CONSTRUCTION here and written into the
instrument before any operator run. The generator never calls the operator.
"""
import itertools
import json
import os
import random

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
INPUTS = os.path.join(ROOT, "inputs")

SPLITS = {"dev": ("d", 101), "audit": ("a", 202)}
STRATA = ["R1", "R2", "R3", "R4", "R5", "R6"]
PRIMARY = {"R1": "depends_on", "R2": "depends_on", "R3": "supersedes", "R4": "derived_from",
           "R5": "implements", "R6": "member_of"}
SUBSTITUTE = {"depends_on": "implements", "implements": "supersedes", "supersedes": "implements",
              "derived_from": "member_of", "member_of": "merged_into", "merged_into": "member_of",
              "canonical_key_equivalence": "depends_on"}
VERB = {"depends_on": "depends on", "implements": "implements", "supersedes": "supersedes",
        "derived_from": "is derived from", "member_of": "is a member of", "merged_into": "is merged into",
        "canonical_key_equivalence": "is canonically equivalent to", "unsupported:split": "splits into"}


def sentence(a1, a2, pred, p, m, sigma, t, order):
    verb = VERB.get(pred, pred)
    if order == "unordered":
        core = f"{a1} and {a2} are discussed together"
    elif p == "negated":
        if verb.startswith("is "):
            core = f"{a1} is not {verb[3:]} {a2}"
        else:
            core = f"{a1} does not {verb} {a2}"
    elif m == "hypothetical":
        core = f"{a1} might {verb.replace('is ', 'be ', 1)} {a2}"
    else:
        core = f"{a1} {verb} {a2}"
    if sigma:
        core += f" in {sigma}"
    if t:
        core += f" as of {t}"
    return core + "."


class Root:
    def __init__(self, split, stratum, idx):
        pfx, seed = SPLITS[split]
        self.rng = random.Random(seed * 1000 + STRATA.index(stratum) * 100 + idx)
        self.split, self.stratum, self.idx = split, stratum, idx
        self.root_id = f"{split}-{stratum}-{idx}"
        self.tag = f"{pfx}{stratum.lower()}{idx}"
        self.P = PRIMARY[stratum]
        self.grounded = [f"sp-{self.root_id}-{i}" for i in range(40)]
        self._span = itertools.count()
        self.cnt = 0

    def span(self):
        return [self.grounded[next(self._span) % 40]]

    def w(self, key, pred, a1, a2, ref, *, p="asserted", m="established", sigma="s1", t="r2", alpha=None,
          rho="auto", order="ordered", k1=("component", "component"), k2=None, dup_of=None, wtype=""):
        if k2 is None:
            k2 = ("component", "specification") if self.stratum == "R5" else ("component", "component")
        if rho == "auto":
            rho = self.span()
        self.cnt += 1
        return {"key": key, "wid": None, "type": wtype, "pred": pred,
                "a1": {"id": a1, "kind": k1[0], "gran": k1[1]},
                "a2": {"id": a2, "kind": k2[0], "gran": k2[1]},
                "p": p, "m": m, "sigma": sigma, "t": t, "alpha": alpha, "rho": rho, "order": order,
                "text": sentence(a1, a2, pred, p, m, sigma, t, order), "dup_key": dup_of, "dup_of": None,
                "reference": {"state": ref[0], "reason": ref[1], "rel": ref[2]}}

    def finalize(self, menu, qtag):
        """Assign wids from current order; resolve duplicate links from keys (idempotent)."""
        for i, wit in enumerate(menu):
            wit["wid"] = f"{self.root_id}-{qtag}-w{i:02d}"
        key2wid = {wit["key"]: wit["wid"] for wit in menu}
        for wit in menu:
            wit["dup_of"] = key2wid[wit["dup_key"]] if wit.get("dup_key") else None
        return menu


def build_root(split, stratum, idx):
    R = Root(split, stratum, idx)
    rng, tag, P = R.rng, R.tag, R.P
    B, A, B2, B3, B4, B5, B6 = (f"{tag}b", f"{tag}a", f"{tag}b2", f"{tag}b3", f"{tag}b4", f"{tag}b5", f"{tag}b6")
    C, D, E, S1, S2 = f"{tag}c", f"{tag}d", f"{tag}e", f"{tag}s1", f"{tag}s2"
    SUB = SUBSTITUTE[P]

    # ---------------- basic verify query
    if stratum == "R1":
        qp = "canonical_key_equivalence"
        Bq, Aq = f"Proj.{tag}x", f"proj-{tag}x"
        Cq, Dq = f"proj-{tag}other", f"proj-{tag}u"
        pv = dict(alpha="pypa-name-normalization", k1=("project_name", "project"), k2=("project_name", "project"))
        basic_slots = [Bq, Aq]
        gran_basic = None
        basic = [
            R.w("support", qp, Bq, Aq, ("SUPPORT", "applicable", "strong"), wtype="exact_support", **pv),
            R.w("inverse", qp, Aq, Bq, ("SUPPORT", "applicable", "strong"), wtype="licensed_inverse", **pv),
            R.w("deny", qp, Bq, Aq, ("UNRESOLVED", "authority_contradicts", "none"), p="negated",
                wtype="denial_contradicted_by_authority", **pv),
            R.w("wrong3", qp, Bq, Cq, ("BINDING_MISMATCH", "entity_absent", "none"), wtype="wrong_third_operand", **pv),
            R.w("predsub", "implements", Bq, Aq, ("PREDICATE_MISMATCH", "predicate_mismatch", "none"),
                wtype="predicate_substitution", k1=("project_name", "project"), k2=("project_name", "project")),
            R.w("hyp", qp, Bq, Aq, ("UNRESOLVED", "hypothetical", "none"), m="hypothetical", wtype="hypothetical", **pv),
            R.w("nsub", qp, Bq, Aq, ("UNRESOLVED", "scope_mismatch", "none"), sigma="s9", wtype="namespace_substitution", **pv),
            R.w("noprov", qp, Bq, Aq, ("UNRESOLVED", "provenance_missing", "none"), rho=[], wtype="missing_provenance", **pv),
            R.w("unrel", qp, Dq, f"proj-{tag}v", ("BINDING_MISMATCH", "entity_absent", "none"), wtype="unrelated", **pv),
            R.w("partner", qp, Aq, f"proj-{tag}y", ("BINDING_MISMATCH", "entity_absent", "none"), wtype="unrelated_partner", **pv),
        ]
    else:
        qp = P
        basic_slots = [B, A]
        gran_basic = ["component", "specification"] if stratum == "R5" else None
        basic = [R.w("support", qp, B, A, ("SUPPORT", "applicable", "strong"), wtype="exact_support")]
        if stratum == "R4":
            basic = [R.w("deny", qp, B, A, ("OPPOSE", "applicable", "strong"), p="negated", wtype="explicit_denial")]
        if stratum == "R6":
            basic.append(R.w("deny", qp, B, A, ("CONFLICT", "conflict_same_binding", "strong"), p="negated", wtype="conflict_pair_member"))
            basic[0]["reference"] = {"state": "CONFLICT", "reason": "conflict_same_binding", "rel": "strong"}
        basic += [
            R.w("reversed", qp, A, B, ("BINDING_MISMATCH", "reversed", "contextual"), wtype="reversed_direction"),
            R.w("predsub", SUB, B, A, ("PREDICATE_MISMATCH", "predicate_mismatch", "none"), wtype="predicate_substitution"),
            R.w("wrong3", qp, B, C, ("BINDING_MISMATCH", "entity_absent", "none"), wtype="wrong_third_operand"),
            R.w("hyp", qp, B, A, ("UNRESOLVED", "hypothetical", "none"), m="hypothetical", wtype="hypothetical"),
            R.w("nsub", qp, B, A, ("UNRESOLVED", "scope_mismatch", "none"), sigma="s9", wtype="namespace_substitution"),
            R.w("stale", qp, B, A, ("UNRESOLVED", "time_mismatch", "none"), t="r1", wtype="stale_revision"),
            R.w("untimed", qp, B, A, ("UNRESOLVED", "time_unknown", "none"), t=None, wtype="untimed"),
            R.w("noprov", qp, B, A, ("UNRESOLVED", "provenance_missing", "none"), rho=[], wtype="missing_provenance"),
            R.w("badprov", qp, B, A, ("UNRESOLVED", "provenance_invalid", "none"), rho=["zz-ungrounded"], wtype="provenance_substitution"),
            R.w("unord", qp, B, A, ("UNRESOLVED", "order_unknown", "none"), order="unordered", wtype="correspondence_destruction"),
            R.w("unsup", "unsupported:split", B, A, ("UNRESOLVED", "unsupported_predicate", "none"), wtype="unsupported_predicate"),
            R.w("twin", qp, B, A, ("UNRESOLVED", "scope_unknown", "none"), sigma=None, wtype="hidden_premise_twin"),
        ]
        if stratum == "R5":
            basic.append(R.w("gran_sub", qp, B, A, ("UNRESOLVED", "granularity_mismatch", "none"),
                             k2=("component", "component"), wtype="granularity_substitution"))
    target = rng.randint(10, 14)
    fill = 0
    while len(basic) < target:
        fill += 1
        basic.append(R.w(f"fill{fill}", qp, f"{tag}f{fill}", f"{tag}g{fill}", ("BINDING_MISMATCH", "entity_absent", "none"), wtype="unrelated"))
    basic = R.finalize(basic, "basic")
    rng.shuffle(basic)
    basic = R.finalize(basic, "basic")  # wids assigned after the shuffle so order is recorded
    basic_q = {"qid": f"{R.root_id}-basic", "kind": "verify", "pred": qp, "slots": basic_slots,
               "sigma": "s1", "granularity": gran_basic, "t": "r2", "answers": None,
               "text": f"{basic_slots[0]} {VERB.get(qp, qp)} {basic_slots[1]}", "menu": basic}

    # ---------------- crowded find query (answers B, B2)
    cp = "depends_on" if stratum == "R1" else P
    CSUB = SUBSTITUTE[cp]
    crowd = [R.w("sup1", cp, B, A, ("SUPPORT", "applicable", "strong"), t=None, wtype="exact_support")]
    if stratum == "R4":
        crowd.append(R.w("deny2", cp, B2, A, ("OPPOSE", "applicable", "strong"), p="negated", t=None, wtype="explicit_denial"))
    else:
        crowd.append(R.w("sup2", cp, B2, A, ("SUPPORT", "applicable", "strong"), t=None, wtype="exact_support"))
    if stratum == "R6":
        crowd.append(R.w("conflict_deny", cp, B, A, ("CONFLICT", "conflict_same_binding", "strong"), p="negated", t=None, wtype="conflict_pair_member"))
        crowd[0]["reference"] = {"state": "CONFLICT", "reason": "conflict_same_binding", "rel": "strong"}
    crowd += [
        R.w("rev1", cp, A, B, ("BINDING_MISMATCH", "reversed", "contextual"), t=None, wtype="reversed_direction"),
        R.w("rev2", cp, A, B2, ("BINDING_MISMATCH", "reversed", "contextual"), t=None, wtype="reversed_direction"),
        R.w("ps1", CSUB, B, A, ("PREDICATE_MISMATCH", "predicate_mismatch", "none"), t=None, wtype="predicate_substitution"),
        R.w("ps2", CSUB, B2, A, ("PREDICATE_MISMATCH", "predicate_mismatch", "none"), t=None, wtype="predicate_substitution"),
        R.w("dup", cp, B, A, ("SUPPORT", "applicable", "strong"), t=None, wtype="duplicate_of_strong", dup_of="sup1"),
        R.w("wrong3", cp, B, C, ("BINDING_MISMATCH", "entity_absent", "none"), t=None, wtype="wrong_third_operand"),
        R.w("hyp", cp, B3, A, ("UNRESOLVED", "hypothetical", "none"), m="hypothetical", t=None, wtype="hypothetical"),
        R.w("nsub", cp, B3, A, ("UNRESOLVED", "scope_mismatch", "none"), sigma="s9", t=None, wtype="namespace_substitution"),
        R.w("unsup", "unsupported:split", B3, A, ("UNRESOLVED", "unsupported_predicate", "none"), t=None, wtype="unsupported_predicate"),
        R.w("twin", cp, B4, A, ("UNRESOLVED", "scope_unknown", "none"), sigma=None, t=None, wtype="hidden_premise_twin"),
        R.w("noprov", cp, B4, A, ("UNRESOLVED", "provenance_missing", "none"), rho=[], t=None, wtype="missing_provenance"),
        R.w("badprov", cp, B5, A, ("UNRESOLVED", "provenance_invalid", "none"), rho=["zz-ungrounded"], t=None, wtype="provenance_substitution"),
        R.w("unord", cp, B5, A, ("UNRESOLVED", "order_unknown", "none"), order="unordered", t=None, wtype="correspondence_destruction"),
        R.w("rev_a", cp, B6, A, ("UNRESOLVED", "revision_ambiguous", "none"), t="r1", wtype="different_revision_disagreement"),
        R.w("rev_b", cp, B6, A, ("UNRESOLVED", "revision_ambiguous", "none"), t="r2", p="negated", wtype="different_revision_disagreement"),
    ]
    if stratum == "R6":
        # the duplicate of sup1 shares its binding with the conflict pair, so it is in conflict too
        for wit in crowd:
            if wit["key"] == "dup":
                wit["reference"] = {"state": "CONFLICT", "reason": "conflict_same_binding", "rel": "strong"}
    target = rng.randint(32, 40)
    fill = 0
    while len(crowd) < target:
        fill += 1
        crowd.append(R.w(f"fill{fill}", cp, f"{tag}h{fill}", f"{tag}i{fill}", ("BINDING_MISMATCH", "entity_absent", "none"), t=None, wtype="unrelated"))
    crowd = R.finalize(crowd, "find")
    rng.shuffle(crowd)
    crowd = R.finalize(crowd, "find")
    find_q = {"qid": f"{R.root_id}-find", "kind": "find", "pred": cp, "slots": ["?X", A], "sigma": "s1",
              "granularity": None, "t": None, "answers": [B, B2],
              "text": f"which {VERB.get(cp, cp)} {A}", "menu": crowd}
    queries = [basic_q, find_q]

    # ---------------- R3 repeated-variable find query
    if stratum == "R3":
        rep = [
            R.w("self1", "supersedes", S1, S1, ("SUPPORT", "applicable", "strong"), t=None, wtype="repeated_variable_consistent"),
            R.w("self2", "supersedes", S2, S2, ("SUPPORT", "applicable", "strong"), t=None, wtype="repeated_variable_consistent"),
            R.w("mis1", "supersedes", S1, S2, ("BINDING_MISMATCH", "repeated_variable", "none"), t=None, wtype="repeated_variable_inconsistent"),
            R.w("mis2", "supersedes", S2, S1, ("BINDING_MISMATCH", "repeated_variable", "none"), t=None, wtype="repeated_variable_inconsistent"),
        ]
        for j in range(rng.randint(6, 9)):
            rep.append(R.w(f"fill{j}", "supersedes", f"{tag}z{j}", f"{tag}y{j}", ("BINDING_MISMATCH", "repeated_variable", "none"), t=None, wtype="repeated_variable_inconsistent"))
        rep = R.finalize(rep, "rep")
        queries.append({"qid": f"{R.root_id}-rep", "kind": "repeat", "pred": "supersedes", "slots": ["?X", "?X"],
                        "sigma": "s1", "granularity": None, "t": None, "answers": [S1, S2],
                        "text": "which X supersedes X", "menu": rep})

    # resolve every witness's grounded-span placeholder check
    for q in queries:
        for wit in q["menu"]:
            for s in wit["rho"]:
                assert s in R.grounded or s.startswith("zz-"), s
    return {"root_id": R.root_id, "split": split, "stratum": stratum, "tag": tag,
            "primary_predicate": P, "grounded_spans": R.grounded, "queries": queries}


def build_split(split):
    return [build_root(split, s, i) for s in STRATA for i in range(4)]


def check(roots):
    issues = []
    for r in roots:
        for q in r["queries"]:
            n = len(q["menu"])
            if q["kind"] == "verify" and not 10 <= n <= 14:
                issues.append((q["qid"], "basic size", n))
            if q["kind"] == "find" and not 32 <= n <= 40:
                issues.append((q["qid"], "crowded size", n))
            if len({w["wid"] for w in q["menu"]}) != n:
                issues.append((q["qid"], "duplicate wid"))
    return issues


def main():
    out = {"schema": "rob02a.instrument/v01", "generator": "analysis/rob02a_generate.py", "splits": {}}
    for split in ["dev", "audit"]:
        roots = build_split(split)
        out["splits"][split] = {"roots": roots, "issues": check(roots)}
    path = os.path.join(INPUTS, "rob02a_instrument.json")
    os.makedirs(INPUTS, exist_ok=True)
    with open(path, "w", encoding="utf-8", newline="\n") as f:
        json.dump(out, f, indent=1, ensure_ascii=False)
        f.write("\n")
    for split in ["dev", "audit"]:
        roots = out["splits"][split]["roots"]
        n_w = sum(len(q["menu"]) for r in roots for q in r["queries"])
        print(split, "roots", len(roots), "witnesses", n_w, "issues", out["splits"][split]["issues"][:5])
    print("wrote", path)


if __name__ == "__main__":
    main()
