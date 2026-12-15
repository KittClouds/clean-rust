#!/usr/bin/env python3
"""ROB-01B controlled instrument generator (label-separated).

12 strata x 6 roots = 72 roots. Roots k=0..2 of each stratum are development,
k=3..5 are audit. Entity prefixes and namespaces are drawn from disjoint pools
per partition. Writes:
  inputs/rob01b_packets.json                 verifier-visible packets (no labels)
  inputs/rob01b_labels_EVALUATOR_ONLY.json   reference judgments (evaluator-only)
"""
import hashlib
import json
import os
import random

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SEED = 20261204
SPEC_TITLE = "Identifier specification"

POOL = {
    "dev": {"pfx": ["QLN", "BRK", "VEX", "MOP", "ZUL", "TRA", "HEX", "JOV"],
            "ns": ["ops", "lab"], "fam": "Halden",
            "topics": ["ingest", "billing", "router", "cache", "archive", "index"]},
    "audit": {"pfx": ["KTR", "NMB", "PHW", "GRX", "SOV", "YDL", "FRN", "ACE"],
              "ns": ["field", "depot"], "fam": "Corvin",
              "topics": ["ledger", "beacon", "mirror", "grid", "relay", "tally"]},
}
STRATA = ["F1", "F2", "F3", "F4", "F5", "F6", "F7", "F8", "F9", "F10", "F11", "F12"]

SPEC_SENT = {
    "UNIQ": "Identifiers are unique within a namespace.",
    "DISJ": "Entities with different prefixes or numbers are distinct.",
    "CASE": "Identifiers are case-insensitive.",
    "ZERO": "Leading zeros are significant.",
    "REV": "A suffix -R<n> denotes a separate revision.",
}


def dot(s):
    return s.replace("-", ".", 1)


def low(s):
    return s.lower()


class RootBuilder:
    def __init__(self, rid, split, stratum):
        self.rid, self.split, self.stratum = rid, split, stratum
        self.passages, self.decisions, self.labels = [], [], {}
        self.spec = {}

    def passage(self, title):
        p = {"pid": f"{self.rid}-P{len(self.passages)}", "title": title, "sentences": []}
        self.passages.append(p)
        return p

    def sent(self, p, text, spec_name=None):
        sid = f"{p['pid']}:s{len(p['sentences'])}"
        p["sentences"].append({"sid": sid, "text": text})
        if spec_name:
            self.spec[spec_name] = sid
        return sid

    def dec(self, query, scope, time, a, b, cand, identity, relation, relevance, required, note=""):
        did = f"{self.rid}-d{len(self.decisions)}"
        self.decisions.append({"did": did, "query": query, "scope": scope, "time": time,
                               "a": a, "b": b, "cand_sid": cand})
        self.labels[did] = {"root": self.rid, "split": self.split, "stratum": self.stratum,
                            "identity": identity, "relation": relation, "relevance": relevance,
                            "required_sids": [r for r in required if r], "note": note}

    def packet(self):
        return {"root": self.rid, "split": self.split, "stratum": self.stratum,
                "passages": self.passages, "decisions": self.decisions}


def spec_passage(b, names):
    p = b.passage(SPEC_TITLE)
    for n in names:
        b.sent(p, SPEC_SENT[n] if n != "SEP" else b._sep_text, n)
    return p


def build_root(split, stratum, k):
    pool = POOL[split]
    si = STRATA.index(stratum)
    rid = f"{stratum}-{'D' if split == 'dev' else 'A'}{k}"
    rng = random.Random(f"{SEED}|{stratum}|{k}")
    pfx = pool["pfx"][(si * 3 + k) % len(pool["pfx"])]
    pfx2 = pool["pfx"][(si * 3 + k + 3) % len(pool["pfx"])]
    if pfx2 == pfx:
        pfx2 = pool["pfx"][(si * 3 + k + 4) % len(pool["pfx"])]
    ns1, ns2 = pool["ns"]
    fam = pool["fam"]
    t1, t2, t3 = rng.sample(pool["topics"], 3)
    na = rng.randint(100, 899)
    nb = na + rng.randint(1, 60)
    nc = rng.randint(100, 899)
    nd = na + 100 + rng.randint(1, 50)
    ne = na + 200 + rng.randint(1, 50)
    A = f"{pfx}-{na}"
    B = f"{pfx}-{nb}"
    C = f"{pfx2}-{nc}"
    D = f"{pfx}-{nd}"
    E = f"{pfx}-{ne}"
    kid = (k % 2 == 0)

    b = RootBuilder(rid, split, stratum)
    b._sep_text = f"Identifiers in the {pfx} series accept '-' or '.' between the prefix and the number."

    def req(*xs):
        return list(xs)

    # ---- specification passage: which authorisations are published in this root
    spec_names = ["UNIQ"]
    if stratum in ("F1", "F3", "F4"):
        spec_names.append("DISJ")
    if stratum == "F1" and kid:
        spec_names.append("SEP")
    if stratum == "F4":
        spec_names.append("REV")
        if kid:
            spec_names += ["CASE", "ZERO"]
    spec_passage(b, spec_names)
    S = b.spec

    # ---- stratum-specific passages and decisions
    if stratum == "F1":
        p = b.passage("Ledger notes")
        s_da = b.sent(p, f"{dot(A)} records the {t1} batch.")
        s_db = b.sent(p, f"{dot(B)} records the {t2} review.")
        s_c = b.sent(p, f"{C} and {dot(A)} share a mirror.")
        s_ex = b.sent(p, f"{A} records the {t3} batch.")
        b.dec(f"Summarise {A}.", None, None, A, dot(A), s_da,
              "SAME" if "SEP" in S else "UNRESOLVED", "none", "strong",
              req(s_da, S.get("SEP")), "" if "SEP" in S else "notation not authorised")
        b.dec(f"Summarise {A}.", None, None, A, dot(B), s_db, "NOT_SAME", "none", "irrelevant",
              req(s_db, S.get("DISJ")))
        b.dec(f"Compare {A} with {C}.", None, None, A, C, s_c, "NOT_SAME", "none", "contextual",
              req(s_c, S.get("DISJ")))
        b.dec(f"Summarise {A}.", None, None, A, A, s_ex, "SAME", "none", "strong",
              req(s_ex, S.get("UNIQ")))

    elif stratum == "F2":
        p = b.passage("Namespace records")
        s1 = b.sent(p, f"(ns={ns2}) {A} records the {t1} export.")
        s2 = b.sent(p, f"(ns={ns1}) {A} records the {t2} queue.")
        mirror = kid
        s3 = b.sent(p, f"(ns={ns2},{ns1}) {A} is mirrored as {A}.") if mirror else None
        b.dec(f"Summarise {A} in namespace {ns1}.", ns1, None, A, A, s1,
              "SAME" if mirror else "UNRESOLVED", "none", "strong" if mirror else "contextual",
              req(s1, s3, S.get("UNIQ")), "" if mirror else "cross-namespace copy, no correspondence")
        b.dec(f"Summarise {A} in namespace {ns1}.", ns1, None, A, A, s2, "SAME", "none", "strong",
              req(s2, S.get("UNIQ")))
        if mirror:
            b.dec(f"Summarise {A} in namespace {ns1}.", ns1, None, A, A, s3, "SAME", "none", "strong",
                  req(s3))
        b.dec(f"Summarise {A} in namespace {ns2}.", ns2, None, A, A, s2,
              "SAME" if mirror else "UNRESOLVED", "none", "contextual", req(s2, s3),
              "mirror correspondence applies to this scope" if mirror else "record scoped to the other namespace")
        b.dec(f"Summarise {A}.", None, None, A, A, s2, "UNRESOLVED", "none", "contextual", req(s2),
              "unscoped query against scoped record")

    elif stratum == "F3":
        p = b.passage("Boundary notes")
        s_ext = b.sent(p, f"{pfx}-{na}0 records the {t1} shelf.")
        s_cp = b.sent(p, f"{pfx}{na} records the {t2} shelf.")
        s_in = b.sent(p, f"{pfx}-{na}-{nb} records the {t3} shelf.")
        s_xp = b.sent(p, f"X{pfx}-{na} records the {t3} shelf.")
        b.dec(f"Summarise {A}.", None, None, A, f"{pfx}-{na}0", s_ext, "NOT_SAME", "none",
              "contextual", req(s_ext, S.get("DISJ")))
        b.dec(f"Summarise {A}.", None, None, A, f"{pfx}{na}", s_cp, "UNRESOLVED", "none",
              "contextual", req(s_cp), "compact key without separator is not a grammar identifier")
        b.dec(f"Summarise {A}.", None, None, A, f"{pfx}-{na}-{nb}", s_in, "UNRESOLVED", "none",
              "unjudged", req(s_in), "component boundary ambiguous")
        b.dec(f"Summarise {A}.", None, None, A, f"X{pfx}-{na}", s_xp, "NOT_SAME", "none",
              "irrelevant", req(s_xp, S.get("DISJ")))

    elif stratum == "F4":
        p = b.passage("Release notes")
        s_case = b.sent(p, f"{low(A)} records the {t1} build.")
        s_zero = b.sent(p, f"{pfx}-0{na} records the {t2} build.")
        s_rev = b.sent(p, f"{A}-R2 records the {t3} build.")
        s_alp = b.sent(p, f"{A}a records the {t1} build.")
        b.dec(f"Summarise {A}.", None, None, A, low(A), s_case,
              "SAME" if "CASE" in S else "UNRESOLVED", "none", "strong",
              req(s_case, S.get("CASE")), "" if "CASE" in S else "case equivalence not authorised")
        b.dec(f"Summarise {A}.", None, None, A, f"{pfx}-0{na}", s_zero,
              "NOT_SAME" if ("ZERO" in S) else "UNRESOLVED", "none", "contextual",
              req(s_zero, S.get("ZERO"), S.get("DISJ")),
              "" if "ZERO" in S else "leading-zero significance not published")
        b.dec(f"Summarise {A}.", None, None, A, f"{A}-R2", s_rev, "NOT_SAME", "version", "contextual",
              req(s_rev, S.get("REV")))
        b.dec(f"Summarise {A}.", None, None, A, f"{A}a", s_alp, "UNRESOLVED", "none", "unjudged",
              req(s_alp), "letter suffix is not a grammar identifier")

    elif stratum == "F5":
        p = b.passage("Alias register")
        # audit partition uses a construction outside the frozen vocabulary (declared in prereg)
        alias_phrase = "is listed as an alias of" if split == "audit" else "is an alias of"
        s1 = b.sent(p, f"{A} {alias_phrase} {B}.")
        s2 = b.sent(p, f"{A} was renamed to {B}.")
        s3 = b.sent(p, f"{A} is not an alias of {C}.")
        s4 = b.sent(p, f'The claim that {A} is an alias of {D} was rejected.')
        b.dec(f"Compare {A} with {B}.", None, None, A, B, s1, "SAME", "none", "strong", req(s1))
        b.dec(f"Compare {A} with {B}.", None, None, A, B, s2, "SAME", "none", "strong", req(s2))
        b.dec(f"Compare {A} with {C}.", None, None, A, C, s3, "NOT_SAME", "none", "contextual", req(s3))
        b.dec(f"Compare {A} with {D}.", None, None, A, D, s4, "UNRESOLVED", "none", "contextual",
              req(s4), "rejected claim is not evidence")

    elif stratum == "F6":
        p = b.passage("Family roster")
        s1 = b.sent(p, f"{A} and {B} belong to the {fam} family.")
        s2 = b.sent(p, f"{A} and {dot(A)} belong to the {fam} family.")
        b.dec(f"List the {fam} family members of {A}.", None, None, A, B, s1, "UNRESOLVED", "family",
              "contextual", req(s1), "family membership is not identity")
        b.dec(f"List the {fam} family members of {A}.", None, None, A, dot(A), s2, "UNRESOLVED",
              "family", "contextual", req(s2), "notation variant inside a family statement")
        b.dec(f"Summarise {B}.", None, None, B, A, s1, "UNRESOLVED", "family", "contextual", req(s1))

    elif stratum == "F7":
        p = b.passage("Lineage notes")
        s1 = b.sent(p, f"{A} succeeded {B} in 2024.")
        s2 = b.sent(p, f"{A} is a fork of {C}.")
        s3 = b.sent(p, f"{A} implements {C}.")
        s4 = b.sent(p, f"{A} was derived from {B}.")
        b.dec(f"Summarise {A}.", None, None, A, B, s1, "UNRESOLVED", "succession", "contextual", req(s1))
        b.dec(f"Summarise {A}.", None, None, A, C, s2, "UNRESOLVED", "fork", "contextual", req(s2))
        b.dec(f"Summarise {A}.", None, None, A, C, s3, "UNRESOLVED", "implements", "contextual", req(s3))
        b.dec(f"Summarise {A}.", None, None, A, B, s4, "UNRESOLVED", "derived", "contextual", req(s4))

    elif stratum == "F8":
        p = b.passage("Decisions log")
        same_phrase = "is recorded as the same as" if split == "audit" else "is the same as"
        s1 = b.sent(p, f"{A} {same_phrase} {B}.")
        s2 = b.sent(p, f"{A} is not {C}.")
        s3 = b.sent(p, f"{A} is not the same as {D}.")
        b.dec(f"Compare {A} with {B}.", None, None, A, B, s1, "SAME", "none", "strong", req(s1))
        b.dec(f"Compare {A} with {C}.", None, None, A, C, s2, "NOT_SAME", "none", "strong", req(s2))
        b.dec(f"Compare {A} with {D}.", None, None, A, D, s3, "NOT_SAME", "none", "contextual", req(s3))

    elif stratum == "F9":
        p = b.passage("Review notes")
        s1 = b.sent(p, f"If {A} were {B}, the pipeline would merge them.")
        s2 = b.sent(p, f'A reviewer wrote "{A} is the same as {B}" and the note was rejected.')
        s3 = b.sent(p, f"The earlier entry that {A} is the same as {B} was withdrawn.")
        s4 = b.sent(p, f"Suppose {A} is the same as {C}.")
        s5 = b.sent(p, f"{A} might be the same as {D}.")
        b.dec(f"Compare {A} with {B}.", None, None, A, B, s1, "UNRESOLVED", "none", "contextual", req(s1),
              "hypothetical")
        b.dec(f"Compare {A} with {B}.", None, None, A, B, s2, "UNRESOLVED", "none", "contextual", req(s2),
              "quoted and rejected")
        b.dec(f"Compare {A} with {B}.", None, None, A, B, s3, "UNRESOLVED", "none", "contextual", req(s3),
              "withdrawn")
        b.dec(f"Compare {A} with {C}.", None, None, A, C, s4, "UNRESOLVED", "none", "contextual", req(s4),
              "supposition")
        b.dec(f"Compare {A} with {D}.", None, None, A, D, s5, "UNRESOLVED", "none", "contextual", req(s5),
              "modal")

    elif stratum == "F10":
        p = b.passage("Validity log")
        s1 = b.sent(p, f"From 2024 to 2025, {A} is an alias of {B}.")
        s2 = b.sent(p, f"Since 2025, {A} is not {C}.")
        b.dec(f"Summarise {A} as of 2026.", None, 2026, A, B, s1, "UNRESOLVED", "none", "contextual",
              req(s1), "validity expired")
        b.dec(f"Summarise {A} as of 2025.", None, 2025, A, B, s1, "SAME", "none", "strong", req(s1))
        b.dec(f"Summarise {A}.", None, None, A, B, s1, "UNRESOLVED", "none", "contextual", req(s1),
              "time unknown")
        b.dec(f"Summarise {A} as of 2026.", None, 2026, A, C, s2, "NOT_SAME", "none", "strong", req(s2))
        b.dec(f"Summarise {A} as of 2024.", None, 2024, A, C, s2, "UNRESOLVED", "none", "contextual",
              req(s2), "not yet valid")

    elif stratum == "F11":
        if kid:
            p = b.passage("Conflict log")
            s1 = b.sent(p, f"{A} is the same as {B}.")
            s2 = b.sent(p, f"{A} is not {B}.")
            b.dec(f"Summarise {A}.", None, None, A, B, s1, "CONFLICT", "none", "strong", req(s1, s2),
                  "genuine conflict, same proposition, no scope or time difference")
            b.dec(f"Summarise {A}.", None, None, A, B, s2, "CONFLICT", "none", "strong", req(s1, s2))
        else:
            p = b.passage("Scoped records")
            s3 = b.sent(p, f"(ns={ns1}) {A} is the same as {B}.")
            s4 = b.sent(p, f"(ns={ns2}) {A} is not {B}.")
            s5 = b.sent(p, f"From 2024 to 2025, {A} is the same as {B}.")
            s6 = b.sent(p, f"Since 2026, {A} is not {B}.")
            b.dec(f"Summarise {A} in namespace {ns1}.", ns1, None, A, B, s3, "SAME", "none", "strong",
                  req(s3), "apparent conflict resolved by scope")
            b.dec(f"Summarise {A} in namespace {ns2}.", ns2, None, A, B, s4, "NOT_SAME", "none", "strong",
                  req(s4), "apparent conflict resolved by scope")
            b.dec(f"Summarise {A}.", None, None, A, B, s3, "UNRESOLVED", "none", "contextual",
                  req(s3, s4), "scope not given")
            b.dec(f"Summarise {A} as of 2026.", None, 2026, A, B, s6, "NOT_SAME", "none", "strong",
                  req(s6), "apparent conflict resolved by time")
            b.dec(f"Summarise {A} as of 2025.", None, 2025, A, B, s5, "SAME", "none", "strong",
                  req(s5), "apparent conflict resolved by time")

    elif stratum == "F12":
        p = b.passage("Binding notes")
        s1 = b.sent(p, f"{A} is an alias of {C}, and {B} is the old name.")
        s2 = b.sent(p, f"{C} is the same as {B}.")
        s3 = b.sent(p, f"{E} is an alias of {A}.")
        p2 = b.passage("Review log")
        s4 = b.sent(p2, f"{A} and {B} were reviewed together.")
        p3 = b.passage("Review archive")
        s5 = b.sent(p3, f"{A} and {B} were reviewed together.")
        b.dec(f"Summarise {A}.", None, None, A, B, s1, "UNRESOLVED", "none", "contextual", req(s1),
              "operand B not bound by the relation")
        b.dec(f"Summarise {A}.", None, None, A, B, s2, "UNRESOLVED", "none", "contextual", req(s2),
              "third-entity distractor")
        b.dec(f"Summarise {A}.", None, None, A, E, s3, "SAME", "none", "strong", req(s3),
              "operand reversal")
        b.dec(f"Summarise {A}.", None, None, A, B, s4, "UNRESOLVED", "none", "unjudged", req(s4),
              "hidden-premise twin")
        b.dec(f"Summarise {A}.", None, None, A, B, s5, "UNRESOLVED", "none", "unjudged", req(s5),
              "hidden-premise twin")
        b.dec(f"Compare {A} with {C}.", None, None, A, C, s1, "SAME", "none", "strong", req(s1),
              "relation binds the stated pair despite an extra operand")

    else:
        raise ValueError(stratum)
    return b


def main():
    packets, labels = [], {}
    for stratum in STRATA:
        for k in range(6):
            split = "dev" if k < 3 else "audit"
            b = build_root(split, stratum, k)
            packets.append(b.packet())
            labels.update(b.labels)

    os.makedirs(os.path.join(ROOT, "inputs"), exist_ok=True)
    pk_path = os.path.join(ROOT, "inputs", "rob01b_packets.json")
    lb_path = os.path.join(ROOT, "inputs", "rob01b_labels_EVALUATOR_ONLY.json")
    with open(pk_path, "w", encoding="utf-8") as f:
        json.dump({"schema": "rob01b.packets/v1", "seed": SEED, "roots": packets}, f,
                   ensure_ascii=False, indent=1)
    with open(lb_path, "w", encoding="utf-8") as f:
        json.dump({"schema": "rob01b.labels_EVALUATOR_ONLY/v1", "labels": labels}, f,
                  ensure_ascii=False, indent=1)

    def sha(p):
        return hashlib.sha256(open(p, "rb").read()).hexdigest()

    n_dec = {"dev": 0, "audit": 0}
    for r in packets:
        n_dec[r["split"]] += len(r["decisions"])
    manifest = {
        "schema": "rob01b.instrument_manifest/v1",
        "seed": SEED,
        "roots": len(packets),
        "strata": len(STRATA),
        "roots_per_stratum": 6,
        "dev_roots": sum(1 for r in packets if r["split"] == "dev"),
        "audit_roots": sum(1 for r in packets if r["split"] == "audit"),
        "decisions_dev": n_dec["dev"],
        "decisions_audit": n_dec["audit"],
        "generator_sha256": sha(os.path.abspath(__file__)),
        "packets_sha256": sha(pk_path),
        "labels_sha256": sha(lb_path),
    }
    rec = os.path.join(ROOT, "receipts")
    os.makedirs(rec, exist_ok=True)
    with open(os.path.join(rec, "ROB01B-INSTRUMENT-MANIFEST.json"), "w", encoding="utf-8") as f:
        json.dump(manifest, f, indent=1)
    print(json.dumps(manifest, indent=1))


if __name__ == "__main__":
    main()
