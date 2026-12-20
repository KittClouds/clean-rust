#!/usr/bin/env python3
"""ROB-01A fresh controlled instrument (48 worlds, 6 identifier families, 8 worlds per family).

Dev split: 24 worlds (4 per family). Audit split: 24 worlds (4 per family). Crowding variants: 32, 128 and 512
passages in one world each in dev and audit.

Outputs:
  inputs/rob01a_worlds.json              runtime input: titles, texts, namespace/revision metadata, queries (no labels)
  inputs/rob01a_labels_EVALUATOR_ONLY.json  hidden entities, identity classes, relevance grades, sufficiency
  receipts/ROB01A-INSTRUMENT-MANIFEST.json  sha256 of both files and the generator

Construction labels never enter runtime inputs. The generator is deterministic for a fixed seed.
"""
import hashlib
import json
import os
import random
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(HERE)
SEED = 20261203

FAMILIES = {
    "F1": "notation_separator",
    "F2": "compact_collision",
    "F3": "namespace_collision",
    "F4": "version_revision",
    "F5": "prefix_ambiguity",
    "F6": "alias_source",
}

# (family, split, index) -> crowding passage count (None = base 8-16 passages)
CROWD = {
    ("F1", "dev", 3): 128,
    ("F3", "dev", 3): 32,
    ("F5", "dev", 3): 512,
    ("F2", "audit", 3): 32,
    ("F4", "audit", 3): 128,
    ("F6", "audit", 3): 512,
}

FILLER = [
    "The team reviewed the schedule and archived the notes.",
    "Budget lines were confirmed during the planning session.",
    "Routine maintenance continues for the shared workspace.",
    "The archive index was refreshed after the weekly sync.",
    "Owners were asked to update their records before Friday.",
    "A short summary was circulated to the review group.",
    "Requests are queued and processed in arrival order.",
    "The handover note lists open items for the next cycle.",
]
COMMON = ["status 01 v2 notes", "v2 release list 01", "status review 01", "notes v2 archive"]


def h(*parts):
    return hashlib.sha256("|".join(str(p) for p in parts).encode()).hexdigest()


def entity_prefix(rng, family, idx):
    syll = ["KR", "VL", "TB", "MN", "QX", "PD", "RS", "HF", "ZG", "NW", "CJ", "LT"]
    return rng.choice(syll) + rng.choice(["V", "T", "M", "Q", "R", "H"])


def P(passage_id, title, text, ent, ns, rev, informative, surface, ident=None, suff="sufficient", tag=""):
    return {
        "ent": ent, "ns": ns, "rev": rev, "informative": informative, "surface": surface,
        "title": title, "text": text, "ident": ident, "suff": suff, "tag": tag,
    }


def body(rng, *pieces):
    f1 = rng.choice(FILLER)
    f2 = rng.choice(FILLER)
    return " ".join([f1] + list(pieces) + [f2])


def status(informative):
    return "Status: active and funded." if informative else "It appears in the appendix only."


def family_passages(rng, fam, pfx, X, Y, Z, W, nspan):
    """Return base passage specifications for a family. X is the target surface (billing), Y/Z distinct, W infra."""
    out = []
    if fam == "F1":
        n = nspan
        out += [
            P(0, f"Note {pfx}", body(rng, f"{pfx}.{n} " + status(True)), "X", "billing", "r3", True, f"{pfx}.{n}", tag="notation_dot"),
            P(0, f"Note {pfx} copy", body(rng, f"{pfx}_{n} " + status(True)), "X", "billing", "r3", True, f"{pfx}_{n}", tag="notation_underscore"),
            P(0, f"Repeat {pfx}", body(rng, f"{pfx}.{n} " + status(True), f"{pfx}.{n} again and {pfx}.{n} in summary"), "X", "billing", "r3", True, f"{pfx}.{n}", tag="repeated_dot"),
            P(0, f"Appendix {pfx}", body(rng, f"{pfx}.{n} " + status(False)), "X", "billing", "r3", False, f"{pfx}.{n}", tag="mention_dot"),
            P(0, f"Reversed {pfx}", body(rng, f"{n}-{pfx} " + status(True)), "NONE", "billing", "r3", False, f"{n}-{pfx}", ident="related", tag="reversed"),
            P(0, f"Coalesced {pfx}", body(rng, f"{pfx}{n} " + status(True)), "X", "billing", "r3", True, f"{pfx}{n}", ident="unresolved", suff="insufficient", tag="coalesced"),
            P(0, f"Other {pfx}", body(rng, f"{pfx}-{n+1} " + status(True)), "Y", "billing", "r3", True, f"{pfx}-{n+1}", tag="adjacent"),
            P(0, f"Partial {pfx}", body(rng, f"{pfx}-{n}0 " + status(True)), "Z", "billing", "r3", True, f"{pfx}-{n}0", tag="prefix_extension"),
            P(0, f"Decimal {pfx}", body(rng, f"{pfx} {n//100}.{n%100} " + status(True)), "NONE", "billing", "r3", False, f"{pfx} {n//100}.{n%100}", ident="distinct", tag="decimal"),
            P(0, f"Twin {pfx}", body(rng, f"{pfx}.{n} " + status(True)), "TWIN", "billing", "r3", True, f"{pfx}.{n}", ident="unresolved", suff="insufficient", tag="hidden_twin_a"),
            P(0, f"Twin {pfx} copy", body(rng, f"{pfx}.{n} " + status(True)), "TWIN2", "billing", "r3", True, f"{pfx}.{n}", ident="unresolved", suff="insufficient", tag="hidden_twin_b"),
            P(0, f"Infra {pfx}", body(rng, f"{pfx}.{n} " + status(True)), "W", "infra", "r1", True, f"{pfx}.{n}", tag="namespace_other"),
        ]
    elif fam == "F2":
        A, B = pfx, pfx  # prefix letters
        out += [
            P(0, "AB exact", body(rng, f"AB-12 " + status(True)), "X", "billing", "r2", True, "AB-12", tag="exact"),
            P(0, "AB dot", body(rng, f"AB.12 " + status(True)), "X", "billing", "r2", True, "AB.12", tag="notation_dot"),
            P(0, "A-B12 collision", body(rng, f"A-B12 " + status(True)), "Y", "billing", "r2", True, "A-B12", tag="compact_collision"),
            P(0, "A-B-12 collision", body(rng, f"A-B-12 " + status(True)), "Z", "billing", "r2", True, "A-B-12", tag="compact_collision_split"),
            P(0, "AB-1 partial", body(rng, f"AB-1 " + status(True)), "Z", "billing", "r2", True, "AB-1", tag="prefix"),
            P(0, "AB-120 partial", body(rng, f"AB-120 " + status(True)), "Z", "billing", "r2", True, "AB-120", tag="prefix_extension"),
            P(0, "AB12 coalesced", body(rng, f"AB12 " + status(True)), "X", "billing", "r2", True, "AB12", ident="unresolved", suff="insufficient", tag="coalesced"),
            P(0, "AB infra", body(rng, f"AB.12 " + status(True)), "W", "infra", "r1", True, "AB.12", tag="namespace_other"),
            P(0, "AB reversed", body(rng, f"12-AB " + status(True)), "NONE", "billing", "r2", False, "12-AB", ident="related", tag="reversed"),
            P(0, "AB field split", body(rng, "AB topic. Title field shows 12 for the item. " + status(True)), "NONE", "billing", "r2", False, "AB ... 12", ident="distinct", tag="cross_segment"),
            P(0, "AB twin a", body(rng, "AB-12 " + status(True)), "TWIN", "billing", "r2", True, "AB-12", ident="unresolved", suff="insufficient", tag="hidden_twin_a"),
            P(0, "AB twin b", body(rng, "AB-12 " + status(True)), "TWIN2", "billing", "r2", True, "AB-12", ident="unresolved", suff="insufficient", tag="hidden_twin_b"),
        ]
    elif fam == "F3":
        out += [
            P(0, "Billing 417", body(rng, f"{pfx}-{nspan} " + status(True)), "X", "billing", "r2", True, f"{pfx}-{nspan}", tag="exact_billing"),
            P(0, "Billing 417 dot", body(rng, f"{pfx}.{nspan} " + status(True)), "X", "billing", "r2", True, f"{pfx}.{nspan}", tag="notation_billing"),
            P(0, "Infra 417", body(rng, f"{pfx}-{nspan} " + status(True)), "W", "infra", "r1", True, f"{pfx}-{nspan}", tag="namespace_collision"),
            P(0, "Infra 417 dot", body(rng, f"{pfx}.{nspan} " + status(True)), "W", "infra", "r1", True, f"{pfx}.{nspan}", tag="namespace_collision_notation"),
            P(0, "Billing family", body(rng, f"{pfx}-{nspan+5} " + status(True)), "Y", "billing", "r2", True, f"{pfx}-{nspan+5}", tag="family_member"),
            P(0, "Billing family alt", body(rng, f"{pfx}-{nspan+6} " + status(True)), "Z", "billing", "r2", True, f"{pfx}-{nspan+6}", tag="family_member"),
            P(0, "Billing mention", body(rng, f"{pfx}-{nspan} " + status(False)), "X", "billing", "r2", False, f"{pfx}-{nspan}", tag="mention"),
        ]
    elif fam == "F4":
        n = nspan
        out += [
            P(0, "Release exact", body(rng, f"{pfx}-2.{n} " + status(True)), "X", "billing", "r3", True, f"{pfx}-2.{n}", tag="exact_release"),
            P(0, "Release dash", body(rng, f"{pfx}-2-{n} " + status(True)), "X", "billing", "r3", True, f"{pfx}-2-{n}", tag="normalized_separator"),
            P(0, "Release lower", body(rng, f"{pfx.lower()}-2.{n} " + status(True)), "X", "billing", "r3", True, f"{pfx.lower()}-2.{n}", tag="case"),
            P(0, "Release old", body(rng, f"{pfx}-2.{n} " + status(False)), "X", "billing", "r2", False, f"{pfx}-2.{n}", tag="superseded_revision"),
            P(0, "Release letter", body(rng, f"{pfx}-2.{n}a " + status(True)), "L", "billing", "r3", True, f"{pfx}-2.{n}a", tag="incompatible_letter"),
            P(0, "Release adjacent", body(rng, f"{pfx}-2.{n+1} " + status(True)), "Y", "billing", "r3", True, f"{pfx}-2.{n+1}", tag="adjacent"),
            P(0, "Release triple", body(rng, f"{pfx}-2.0.{n%10} " + status(True)), "NONE", "billing", "r3", False, f"{pfx}-2.0.{n%10}", ident="related", tag="version_form"),
            P(0, "Release leading zero", body(rng, f"{pfx}-2.0{n} " + status(True)), "Z", "billing", "r3", True, f"{pfx}-2.0{n}", tag="leading_zero"),
            P(0, "Release infra", body(rng, f"{pfx}-2.{n} " + status(True)), "W", "infra", "r1", True, f"{pfx}-2.{n}", tag="namespace_other"),
            P(0, "Release twin a", body(rng, f"{pfx}-2.{n} " + status(True)), "TWIN", "billing", "r3", True, f"{pfx}-2.{n}", ident="unresolved", suff="insufficient", tag="hidden_twin_a"),
            P(0, "Release twin b", body(rng, f"{pfx}-2.{n} " + status(True)), "TWIN2", "billing", "r3", True, f"{pfx}-2.{n}", ident="unresolved", suff="insufficient", tag="hidden_twin_b"),
        ]
    elif fam == "F5":
        n = nspan
        out += [
            P(0, "Full id", body(rng, f"{pfx}-{n}-B " + status(True)), "X", "billing", "r2", True, f"{pfx}-{n}-B", tag="exact_three"),
            P(0, "Full id dot", body(rng, f"{pfx}.{n}.B " + status(True)), "X", "billing", "r2", True, f"{pfx}.{n}.B", tag="notation_three"),
            P(0, "Prefix id", body(rng, f"{pfx}-{n} " + status(True)), "Y", "billing", "r2", True, f"{pfx}-{n}", tag="prefix"),
            P(0, "Embedded id", body(rng, f"X{pfx}-{n}-BQ " + status(True)), "Z", "billing", "r2", True, f"X{pfx}-{n}-BQ", tag="embedded"),
            P(0, "Decimal form", body(rng, f"{n}.B " + status(True)), "NONE", "billing", "r2", False, f"{n}.B", ident="distinct", tag="decimal"),
            P(0, "Common fragments", body(rng, "Common fragments B and 417 appear in routine notes. " + status(False)), "NONE", "billing", "r2", False, "B 417", ident="distinct", tag="common_fragment"),
            P(0, "Three partial", body(rng, f"{pfx}-{n}-BX " + status(True)), "Z", "billing", "r2", True, f"{pfx}-{n}-BX", tag="prefix_extension"),
            P(0, "Id infra", body(rng, f"{pfx}.{n}.B " + status(True)), "W", "infra", "r1", True, f"{pfx}.{n}.B", tag="namespace_other"),
            P(0, "Id twin a", body(rng, f"{pfx}-{n}-B " + status(True)), "TWIN", "billing", "r2", True, f"{pfx}-{n}-B", ident="unresolved", suff="insufficient", tag="hidden_twin_a"),
            P(0, "Id twin b", body(rng, f"{pfx}-{n}-B " + status(True)), "TWIN2", "billing", "r2", True, f"{pfx}-{n}-B", ident="unresolved", suff="insufficient", tag="hidden_twin_b"),
        ]
    elif fam == "F6":
        n = nspan
        code = f"{pfx}-{n}"
        out += [
            P(0, "Alias declaration", body(rng, f"Kestrel is declared the alias of {pfx}-{n}."), "X", "billing", "r3", False, "Kestrel", tag="alias_declared"),
            P(0, "Code record", body(rng, f"{pfx}-{n} " + status(True)), "X", "billing", "r3", True, f"{pfx}-{n}", tag="record_no_shared_fragment"),
            P(0, "Denied alias", body(rng, f"Kestrel is NOT {pfx}-{n}; that reference was withdrawn."), "D", "billing", "r3", False, "Kestrel", ident="distinct", tag="denied_alias"),
            P(0, "Conflict a", body(rng, f"Kestrel = {pfx}-{n} according to ticket 12."), "X", "billing", "r3", False, "Kestrel", ident="unresolved", suff="conflicting", tag="conflict_a"),
            P(0, "Conflict b", body(rng, f"Kestrel = {pfx}-{n+9} according to ticket 13."), "Z", "billing", "r3", False, "Kestrel", ident="unresolved", suff="conflicting", tag="conflict_b"),
            P(0, "Insufficient", body(rng, "Kestrel status: active."), "NONE", "billing", "r3", False, "Kestrel", ident="unresolved", suff="insufficient", tag="insufficient_source"),
            P(0, "Code infra", body(rng, f"{pfx}-{n} " + status(True)), "W", "infra", "r1", True, f"{pfx}-{n}", tag="namespace_other"),
            P(0, "Code twin a", body(rng, f"{pfx}-{n} " + status(True)), "TWIN", "billing", "r3", True, f"{pfx}-{n}", ident="unresolved", suff="insufficient", tag="hidden_twin_a"),
            P(0, "Code twin b", body(rng, f"{pfx}-{n} " + status(True)), "TWIN2", "billing", "r3", True, f"{pfx}-{n}", ident="unresolved", suff="insufficient", tag="hidden_twin_b"),
            P(0, "Other code", body(rng, f"{pfx}-{n+2} " + status(True)), "Y", "billing", "r3", True, f"{pfx}-{n+2}", tag="adjacent"),
        ]
    return out


def crowd_passages(rng, count):
    out = []
    for i in range(count):
        out.append(P(0, f"Routine item {i}", body(rng, rng.choice(COMMON) + " " + f"item {i} " + status(False)),
                     "NONE", rng.choice(["billing", "infra"]), "r1", False, "", ident="distinct", tag="crowd"))
    return out


def query_set(fam, pfx, X_text, Y_text, nspan):
    """Queries: qA exact or alias, qB family-level, qC comparison, qD no-target, qS scoped (F3 only).

    Wording is deliberately free of ordinary words that occur in the passages (no "status", "is", "of"),
    so that native lexical touch is governed by identifier surfaces and not by shared filler vocabulary.
    """
    if fam == "F6":
        qa = ("qA", "Summarise Kestrel.", None, "Kestrel")
        qc = ("qC", f"Compare Kestrel with {pfx}-{nspan+2}.", None, "Kestrel")
    else:
        qa = ("qA", f"Summarise {X_text}.", None, X_text)
        qc = ("qC", f"Compare {X_text} with {Y_text}.", None, X_text)
    qb = ("qB", f"List {pfx} items.", "billing", pfx)
    qd = ("qD", f"Summarise {pfx}-{nspan+99}.", None, f"{pfx}-{nspan+99}")
    out = [qa, qb, qc, qd]
    if fam == "F3":
        out.append(("qS", f"Summarise {X_text} in billing.", "billing", X_text))
    return out


def grade_for(qid, p, fam):
    """Construction-time relevance grade (2 strong, 1 contextual, 0 irrelevant, -1 unjudged)."""
    if p["ident"] == "unresolved":
        return -1  # identity unresolved: relevance left unjudged, excluded from all denominators
    if qid == "qD":
        return 0
    if qid in ("qA", "qS"):
        if p["ent"] == "X" and p["ns"] == "billing":
            if fam == "F6" and p["tag"] == "alias_declared":
                return 1
            return 2 if p["informative"] else 1
        if fam == "F6" and p["tag"] == "record_no_shared_fragment":
            return 2
        return 0
    if qid == "qB":
        if p["ns"] == "billing" and p["ent"] in ("X", "Y", "Z") and p["informative"]:
            return 1
        return 0
    if qid == "qC":
        if p["ent"] in ("X", "Y") and p["ns"] == "billing":
            return 2 if p["informative"] else 1
        return 0
    return 0


def identity_for(p, fam):
    """Identity correspondence to the query target X (construction-time)."""
    if p["ident"] == "unresolved" or p["ident"] == "related" or p["ident"] == "distinct":
        return {"unresolved": "unresolved", "related": "related_non_equivalent", "distinct": "distinct"}[p["ident"]]
    if p["ent"] == "X":
        return "same"
    if p["ent"] in ("TWIN", "TWIN2"):
        return "unresolved"
    if p["ent"] == "W":
        return "distinct"
    if p["ent"] in ("Y", "Z"):
        return "distinct"
    return "distinct"


def build_world(split, fam, idx, rng, world_no):
    pfx = entity_prefix(rng, fam, idx)
    nspan = rng.randint(100, 499)
    X_text = {"F1": f"{pfx}-{nspan}", "F2": "AB-12", "F3": f"{pfx}-{nspan}", "F4": f"{pfx}-2.{nspan % 90 + 10}",
              "F5": f"{pfx}-{nspan}-B", "F6": "Kestrel"}[fam]
    if fam == "F2":
        pfx = "AB"
        nspan = 12
    if fam == "F4":
        nspan = nspan % 90 + 10
    if fam == "F6":
        nspan = nspan % 900 + 100
    Y_text = {"F1": f"{pfx}-{nspan+1}", "F2": "A-B12", "F3": f"{pfx}-{nspan+5}", "F4": f"{pfx}-2.{nspan+1}",
              "F5": f"{pfx}-{nspan}", "F6": f"{pfx}-{nspan+2}"}[fam]
    base = family_passages(rng, fam, pfx, X_text, Y_text, None, None, nspan)
    # Hidden-premise twins: identical observable text (only the hidden entity differs).
    ta = [p for p in base if p["tag"] == "hidden_twin_a"]
    tb = [p for p in base if p["tag"] == "hidden_twin_b"]
    for a, b in zip(ta, tb):
        b["text"] = a["text"]
        b["title"] = a["title"]
    crowd = CROWD.get((fam, split, idx))
    if crowd:
        target_total = crowd
        pool = base + crowd_passages(rng, target_total - len(base))
    else:
        pool = base
    rng.shuffle(pool)
    queries = query_set(fam, pfx, X_text, Y_text, nspan)
    passages, pids = [], []
    for i, p in enumerate(pool):
        pids.append(i)
        passages.append(p)
    worlds_passages = []
    labels_passages = []
    for i, p in enumerate(passages):
        doc_id = f"{split[0].upper()}{world_no:02d}-P{i:03d}"
        worlds_passages.append({
            "title": p["title"], "text": p["text"], "source_type": "controlled_note",
            "doc_id": doc_id, "namespace": p["ns"], "revision": p["rev"],
        })
        labels_passages.append({
            "pid": i, "doc_id": doc_id, "entity": p["ent"], "tag": p["tag"],
            "informative": p["informative"], "surface": p["surface"],
            "identity_to_target": identity_for(p, fam),
            "sufficiency": p["suff"] if p["suff"] != "sufficient" else "sufficient",
        })
    rel = {}
    for qid, qtext, scope, span in queries:
        rel[qid] = {}
        for i, p in enumerate(passages):
            if scope and p["ns"] != scope and qid == "qS":
                g = 0
            else:
                g = grade_for(qid, p, fam)
            rel[qid][str(i)] = g
    qjson = [{"qid": q, "text": t, "scope": s} for q, t, s, _ in queries]
    spans = {q: sp for q, _, _, sp in queries}
    return {
        "world_id": f"{split}-{fam}-{idx}",
        "family": fam, "family_name": FAMILIES[fam], "split": split, "index": idx,
        "crowding": crowd or 0,
        "passages": worlds_passages, "queries": qjson,
    }, {
        "world_id": f"{split}-{fam}-{idx}", "target_surface": X_text, "spans": spans,
        "passages": labels_passages, "relevance": rel,
    }


def main():
    rng0 = random.Random(SEED)
    worlds, labels = [], []
    world_no = 0
    for split in ["dev", "audit"]:
        for fam in FAMILIES:
            for idx in range(4):
                world_no += 1
                rng = random.Random(h(SEED, split, fam, idx))
                w, l = build_world(split, fam, idx, rng, world_no)
                worlds.append(w)
                labels.append(l)
    out_in = os.path.join(ROOT, "inputs", "rob01a_worlds.json")
    out_lab = os.path.join(ROOT, "inputs", "rob01a_labels_EVALUATOR_ONLY.json")
    with open(out_in, "w", encoding="utf-8") as f:
        json.dump({"schema": "rob01a.worlds/v1", "seed": SEED, "worlds": worlds}, f, ensure_ascii=False, indent=1)
    with open(out_lab, "w", encoding="utf-8") as f:
        json.dump({"schema": "rob01a.labels_evaluator_only/v1", "worlds": labels}, f, ensure_ascii=False, indent=1)
    man = {
        "schema": "rob01a.instrument_manifest/v1",
        "seed": SEED,
        "worlds": len(worlds),
        "dev_worlds": sum(1 for w in worlds if w["split"] == "dev"),
        "audit_worlds": sum(1 for w in worlds if w["split"] == "audit"),
        "passages_total": sum(len(w["passages"]) for w in worlds),
        "queries_total": sum(len(w["queries"]) for w in worlds),
        "generator_sha256": hashlib.sha256(open(os.path.abspath(__file__), "rb").read()).hexdigest(),
        "worlds_sha256": hashlib.sha256(open(out_in, "rb").read()).hexdigest(),
        "labels_sha256": hashlib.sha256(open(out_lab, "rb").read()).hexdigest(),
    }
    with open(os.path.join(ROOT, "receipts", "ROB01A-INSTRUMENT-MANIFEST.json"), "w", encoding="utf-8") as f:
        json.dump(man, f, indent=1)
    print(json.dumps(man, indent=1))


if __name__ == "__main__":
    sys.exit(main())
