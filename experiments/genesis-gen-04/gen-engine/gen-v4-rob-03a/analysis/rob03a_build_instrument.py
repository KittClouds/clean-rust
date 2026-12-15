"""ROB-03A A1: build the perturbation instrument (controlled and natural roots), the transformation
ledger and the reference judgments. Judgments are fixed here, before any native query is executed.

Controlled roots: synthetic corpora whose relevance is fixed by construction (not by native scores).
Natural roots: ROB-02B B1 roots. Audit roots are chosen by a seeded draw among the Fresh audit roots;
development roots are the two B1 pilots that carry needs. Queries and grades are the B1 frozen ones.

Outputs (under gen-v4-rob-03a/instrument):
  rob03a_worlds_v02.json   harness input: worlds, passages (text), queries (qid, text)
  rob03a_ledger_v02.json   per query: root, partition, origin, family, class, intended need, reference judgments
"""
import hashlib
import json
import math
import os
import random
import re

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, ".."))
B1 = os.path.abspath(os.path.join(ROOT, "..", "gen-v4-rob-02b", "b1"))
OUT = os.path.join(ROOT, "instrument")
SEED = 20261205
os.makedirs(OUT, exist_ok=True)

BACKGROUND = (
    "system module service network record cache signal window buffer thread frame packet route layer "
    "table index queue batch timer stream object value field region profile sample report measure "
    "change update check review result detail summary notes archive folder driver channel source "
    "target status config option default limit boundary"
).split()
KEY_POOL = ["orinth", "veskar", "tulmic", "quorel", "brandt", "isolex", "marrow", "pelkin", "dravon", "sulfar",
            "kestrel", "lumen", "vantage", "ferrox", "norvane", "cistel"]


def sentence_rng(rng, n):
    return " ".join(rng.choice(BACKGROUND) for _ in range(n)).capitalize() + "."


def controlled_root(idx, rng):
    """One controlled root. Returns (passages, queries) where queries carry relevance by construction."""
    A, B, qa, qb, C = rng.sample(KEY_POOL, 5)
    passages = []   # (text, tags)
    R = []          # strong for Q_main (A, B, qa)
    for k in range(3):
        R.append(f"The {A} and {B} setup requires {qa} in case {k + 1}. {sentence_rng(rng, 8)}")
    RB = [f"The {A} and {B} setup requires {qb} in case {k + 1}. {sentence_rng(rng, 8)}" for k in range(2)]
    RC = [f"The {A} and {B} setup requires {qa} and {C} in every case. {sentence_rng(rng, 6)}"]
    D = [f"Notes about {A} without the second term. {sentence_rng(rng, 7)}" for _ in range(3)]
    D += [f"The {B} discussion mentions {qa} only. {sentence_rng(rng, 7)}" for _ in range(2)]
    bg = [sentence_rng(rng, rng.randint(7, 14)) for _ in range(40)]
    for t in R:
        passages.append(("strong_qa", t))
    for t in RB:
        passages.append(("strong_qb", t))
    for t in RC:
        passages.append(("strong_qa_c", t))
    for t in D:
        passages.append(("context", t))
    for t in bg:
        passages.append(("background", t))
    rng.shuffle(passages)
    texts = [t for _, t in passages]
    tags = [g for g, _ in passages]
    def ids(tag):
        return [i for i, g in enumerate(tags) if g == tag or (tag == "strong_qa" and g == "strong_qa_c")]
    world = {"passages": [{"text": t} for t in texts]}
    queries = {
        "main": {"text": f"{A} {B} {qa}", "strong": ids("strong_qa"), "context": [i for i, g in enumerate(tags) if g == "context"], "need": "CTRL-N1"},
        "second": {"text": f"{A} {qa}", "strong": ids("strong_qa"), "context": [i for i, g in enumerate(tags) if g == "context"], "need": "CTRL-N2"},
    }
    # D-class variants: qualifier substitution and an added required constraint (judgments by construction)
    queries["main_qual_sub"] = {"text": f"{A} {B} {qb}", "strong": [i for i, g in enumerate(tags) if g == "strong_qb"],
                                "context": queries["main"]["context"], "need": "CTRL-N3"}
    queries["main_constraint"] = {"text": f"{A} {B} {qa} {C}", "strong": [i for i, g in enumerate(tags) if g == "strong_qa_c"],
                                  "context": [i for i, g in enumerate(tags) if g == "strong_qa"], "need": "CTRL-N4"}
    world["meta"] = {"A": A, "B": B, "qa": qa, "qb": qb, "C": C}
    return world, queries, tags


CONTROLLED_PER_PARTITION = 6


def natural_corpus(doc, seg, text_dir):
    raw = open(os.path.join(text_dir, f"{doc}.txt"), "rb").read()
    out = []
    for p in seg[doc]["passages"]:
        out.append(raw[p["byte"][0]:p["byte"][1]].decode("utf-8"))
    return out


def df_map(texts):
    df = {}
    for t in texts:
        for tok in set(re.findall(r"[a-z0-9_]+", t.lower())):
            df[tok] = df.get(tok, 0) + 1
    return df


def transforms_for(text, family_ctx, rng):
    """Returns list of (family_id, class, new_text, note) for one query text.
    family_ctx: dict with 'common' and 'rare' in-vocabulary irrelevant tokens and 'nonce' tokens."""
    toks = text.split()
    out = []
    out.append(("T01a", "E0", "   " + text.replace(" ", "  ") + "\t", "whitespace"))
    out.append(("T02a", "E0", text.upper(), "uppercase (all caps)"))
    out.append(("T02b", "E0", " ".join(t[:1].upper() + t[1:].lower() for t in toks), "title case (initial capitals only)"))
    out.append(("T03a", "E0", ", ".join(toks), "separator commas (no new token)"))
    if len(toks) >= 2:
        out.append(("T03b", "U", "-".join(toks[:2]) + (" " + " ".join(toks[2:]) if len(toks) > 2 else ""), "hyphen join (compound)"))
    if len(toks) >= 3:
        half = len(toks) // 2
        out.append(("T04a", "E1", " ".join(toks[half:] + toks[:half]), "clause reorder"))
    out.append(("T06a", "E1", text + " " + " ".join(toks), "repetition"))
    nonce1 = family_ctx["nonce"][0]
    out.append(("T07a", "E1", text + " " + nonce1, "one OOV addition"))
    nonce3 = " ".join(family_ctx["nonce"][:3])
    out.append(("T07b", "E1", text + " " + nonce3, "three OOV additions"))
    out.append(("T08a", "E1", text + " " + family_ctx["common"], "common in-vocabulary irrelevant addition"))
    out.append(("T08b", "E1", text + " " + family_ctx["rare"], "rare in-vocabulary irrelevant addition"))
    # T09: swap two adjacent letters inside the longest token (meaning preserved; lexical accessibility)
    longest = max(range(len(toks)), key=lambda i: len(toks[i]))
    w = toks[longest]
    if len(w) >= 4:
        j = len(w) // 2
        w2 = w[:j - 1] + w[j] + w[j - 1] + w[j + 1:]
        t2 = toks[:]
        t2[longest] = w2
        out.append(("T09a", "E1", " ".join(t2), "adjacent-letter typo"))
    return out


def main():
    rng = random.Random(SEED)
    seg = json.load(open(os.path.join(B1, "receipts", "B1_SEGMENTATION_ALL_V01.json"), encoding="utf-8"))["documents"]
    text_dir = os.path.join(B1, "text")
    table = json.load(open(os.path.join(B1, "receipts", "B1_PARTITION_V01.json"), encoding="utf-8"))["root_table"]
    audit_needs = {r["root"]: r for r in json.load(open(os.path.join(B1, "receipts", "B1_AUDIT_NEEDS_QUERIES_FROZEN_V01.json"), encoding="utf-8"))["roots"]}
    pilot_q = json.load(open(os.path.join(B1, "receipts", "B1_PILOT_QUERIES_FROZEN_V01.json"), encoding="utf-8"))["pilots"]

    worlds, ledger = [], []

    # ---------- controlled roots: 6 development, 6 audit ----------
    for part, n in (("development", 6), ("audit", 6)):
        for i in range(n):
            wid = f"ctrl-{part}-{i + 1:02d}"
            world, qs, tags = controlled_root(i, rng)
            passages = world["passages"]
            texts = [p["text"] for p in passages]
            df = df_map(texts)
            common = max((t for t in df if t not in ("the", "and", "in", "of") and t in BACKGROUND), key=lambda t: df[t])
            rare_candidates = sorted(t for t in df if df[t] == 1 and t not in BACKGROUND and t.isalpha())
            rare = rare_candidates[0] if rare_candidates else common
            nonce = [f"zq{k}vx{rng.randint(10, 99)}" for k in range(3)]
            fam_ctx = {"common": common, "rare": rare, "nonce": nonce}
            # Originals: main and second are the base needs (class orig). The qualifier-substitution and
            # constraint variants are D-class changed needs with their own construction-based judgments.
            # Every query receives the same transformation families.
            wq = []
            for qk, q in qs.items():
                base_cls = "D" if qk in ("main_qual_sub", "main_constraint") else "orig"
                wq.append((f"{wid}:{qk}:orig", "orig", base_cls, q["text"], q))
                for fid, cls, nt, note in transforms_for(q["text"], fam_ctx, rng):
                    wq.append((f"{wid}:{qk}:{fid}", fid, cls, nt, q))
            worlds.append({"world_id": wid, "passages": [{"text": t} for t in texts], "queries": []})
            for qid, fam, cls, text_, q in wq:
                worlds[-1]["queries"].append({"qid": qid, "text": text_})
                ledger.append({"qid": qid, "world": wid, "partition": part, "root_kind": "controlled", "family": fam,
                               "class": cls, "need": q["need"], "text": text_,
                               "strong": q["strong"], "context": q["context"]})

    # ---------- natural roots: 6 audit (seeded draw among Fresh audit roots) + 2 development pilots ----------
    fresh_audit = sorted(k for k, v in table.items() if v["partition"] == "utility-audit" and v["freshness"] == "Fresh" and k in audit_needs)
    chosen_audit = sorted(rng.sample(fresh_audit, 6))
    natural_specs = [("audit", r) for r in chosen_audit] + [("development", "rfc2000-const-generics"), ("development", "arxiv-2409.15472v1")]
    for part, root in natural_specs:
        if part == "audit":
            grades_path = os.path.join(B1, "grading", "audit", f"{root}_grades.json")
            needs = audit_needs[root]["needs"]
            qmap = {n["id"]: n["queries"] for n in needs}
            need_text = {n["id"]: n["need"] for n in needs}
        else:
            grades_path = os.path.join(B1, "grading", f"{'D1' if root.startswith('rfc2000') else 'D2'}_grades.json")
            pq = pilot_q["D1" if root.startswith("rfc2000") else "D2"]
            qmap = {}
            need_text = {}
            for n in pq["information_needs"]:
                need_text[n["id"]] = n["need"]
            for q in pq["queries"]:
                qmap.setdefault(q["need"], []).append({"id": q["id"], "text": q["text"]})
        grades_doc = json.load(open(grades_path, encoding="utf-8"))
        gl = grades_doc["grades"]
        doc_name = root
        texts = natural_corpus(doc_name, seg, text_dir)
        pid_index = {}
        for i, t in enumerate(texts):
            pid_index[i] = t
        passages = [{"text": t} for t in texts]
        df = df_map(texts)
        common_cands = sorted((t for t in df if t in BACKGROUND or (t.isalpha() and len(t) <= 6 and df[t] > len(texts) * 0.2)), key=lambda t: -df[t])
        common = common_cands[0] if common_cands else "the"
        rare_cands = sorted(t for t in df if df[t] == 1 and t.isalpha() and len(t) >= 5)
        rare = rare_cands[0] if rare_cands else "zzrare"
        nonce = [f"zq{k}vx{rng.randint(10, 99)}" for k in range(3)]
        fam_ctx = {"common": common, "rare": rare, "nonce": nonce}
        wid = f"nat-{part}-{root}"
        worlds.append({"world_id": wid, "passages": passages, "queries": []})
        # grades per need: strong = grade >= 2, context = grade 1
        judg = {}
        for row in gl:
            pid = row["passage_id"]
            idx = int(re.search(r"P(\d+)$", pid).group(1))
            # audit files: need keys at top level; pilot files: nested under "grades"
            scores = row["grades"] if isinstance(row.get("grades"), dict) else {k: v for k, v in row.items() if k != "passage_id"}
            for k, v in scores.items():
                judg.setdefault(k, {"strong": [], "context": []})
                if str(v) in ("2", "3"):
                    judg[k]["strong"].append(idx)
                elif str(v) == "1":
                    judg[k]["context"].append(idx)
        for nid, qlist in qmap.items():
            for q in qlist:
                ref = judg.get(nid, {"strong": [], "context": []})
                for fid, cls, nt, note in [("orig", "orig", text_orig := q["text"], "")] + transforms_for(q["text"], fam_ctx, rng):
                    qid = f"{wid}:{q['id']}:{fid}"
                    worlds[-1]["queries"].append({"qid": qid, "text": nt})
                    ledger.append({"qid": qid, "world": wid, "partition": part, "root_kind": "natural", "family": fid,
                                   "class": cls if fid != "orig" else "orig", "need": nid, "need_text": need_text.get(nid),
                                   "origin": "curator-derived (B1 frozen query)", "text": nt,
                                   "strong": ref["strong"], "context": ref["context"]})

    # ---------- boundary world: query-width and refusal controls (directive section 11, C12) ----------
    bvocab = [f"bnd{k:02d}term" for k in range(40)]
    bpass = [{"text": " ".join(rng.choice(bvocab) for _ in range(12)) + "."} for _ in range(8)]
    bq = []
    for raw in (0, 1, 31, 32, 33):
        if raw == 0:
            bq.append((f"bnd:raw{raw:02d}:orig", "", raw))
            continue
        toks = [bvocab[k % 40] for k in range(raw)]
        bq.append((f"bnd:raw{raw:02d}:orig", " ".join(toks), raw))
    bq.append(("bnd:raw32dup:orig", " ".join([bvocab[0]] * 32), 32))
    bq.append(("bnd:raw33oov:orig", " ".join([f"qq{k:02d}zz" for k in range(33)]), 33))
    bq.append(("bnd:valid_after_refusal:orig", " ".join(bvocab[:3]), 3))
    worlds.append({"world_id": "boundary-width", "passages": bpass, "queries": [{"qid": q, "text": t} for q, t, _ in bq]})
    for q, t, raw in bq:
        ledger.append({"qid": q, "world": "boundary-width", "partition": "control", "root_kind": "boundary", "family": "width",
                       "class": "control", "need": None, "text": t, "raw_tokens": raw, "strong": [], "context": []})

    # ---------- freeze ----------
    wpath = os.path.join(OUT, "rob03a_worlds_v02.json")
    json.dump({"schema": "rob03a.worlds/v01", "seed": SEED, "worlds": worlds}, open(wpath, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    lpath = os.path.join(OUT, "rob03a_ledger_v02.json")
    json.dump({"schema": "rob03a.ledger/v01", "seed": SEED,
               "grade_rule": "natural: strong = grade 2 or 3; context = grade 1; grade 0 irrelevant; controlled: by construction",
               "natural_audit_roots": chosen_audit, "natural_dev_roots": ["rfc2000-const-generics", "arxiv-2409.15472v1"],
               "entries": ledger}, open(lpath, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    digest = {p: hashlib.sha256(open(p, "rb").read()).hexdigest() for p in (wpath, lpath)}
    json.dump(digest, open(os.path.join(OUT, "rob03a_instrument_sha256_v02.json"), "w", encoding="utf-8"), indent=1)
    print("worlds", len(worlds), "queries", sum(len(w["queries"]) for w in worlds), "ledger", len(ledger))
    print("natural audit roots", chosen_audit)
    print(digest)


if __name__ == "__main__":
    main()
