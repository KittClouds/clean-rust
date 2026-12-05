"""ROB-03C C1: build the bounded instrument (16 roots), frozen before any fresh-audit native query.

Composition (preregistered in ROB03C_PREREGISTRATION_V01.md):
  development controlled (4)  : first four ROB-03A development controlled roots, reused unchanged
  development natural (2)     : D1 (rfc2000-const-generics) and D2 (arxiv-2409.15472v1), the only exposed
                                development natural roots (deviation: 2, not 4; no further development natural
                                roots exist in ROB-02B B1)
  fresh-audit controlled (4)  : new synthetic controlled roots drawn with the ROB-03C seed (never run before)
  fresh-audit natural (4)     : seeded draw among the Fresh utility-audit roots NOT used by ROB-03A
                                (exposure check: no engine run or tuning reference found; grading exists for all
                                16 fresh roots, recorded as a limitation)

Outputs (under gen-v4-rob-03c/instrument):
  rob03c_worlds_v01.json      harness input (worlds, passages, queries)
  rob03c_ledger_v01.json      per query: root, partition, origin, family, class, need, reference judgments
  rob03c_instrument_sha256_v01.json
  rob03c_exposure_v01.json    root selection and exposure check record
"""
import hashlib
import importlib.util
import json
import os
import random
import re

HERE = os.path.dirname(os.path.abspath(__file__))
FLIGHT = os.path.abspath(os.path.join(HERE, ".."))
GEN_ENGINE = os.path.abspath(os.path.join(FLIGHT, ".."))
B1 = os.path.join(GEN_ENGINE, "gen-v4-rob-02b", "b1")
R03A = os.path.join(GEN_ENGINE, "gen-v4-rob-03a")
# C1_MODE: "final" (frozen instrument), "draftA" (ROB-03A controlled generator, dev roots reused),
# "draftB" (C1 generator for fresh roots, dev roots reused). Drafts are reproduced for the audit-draw history.
MODE = os.environ.get("C1_MODE", "final")
OUT = os.environ.get("C1_OUT") or os.path.join(FLIGHT, "instrument")
os.makedirs(OUT, exist_ok=True)

SEED_C1 = 20261203

spec = importlib.util.spec_from_file_location("rob03a_build", os.path.join(R03A, "analysis", "rob03a_build_instrument.py"))
base = importlib.util.module_from_spec(spec)
spec.loader.exec_module(base)  # reuse the frozen ROB-03A helper functions only; its main() is not called


N_PARTIAL = 30  # C1 design change: partial-term passages so that K_R = 24 binds in controlled roots


def controlled_root_c1(idx, rng):
    """ROB-03C controlled root: the ROB-03A construction plus N_PARTIAL passages that contain exactly one
    query term (A, B or qa). Partial passages are context (grade 1) by construction, so the relevance
    judgments are unchanged in kind; the extra passages exist to make acquisition exceed K_R."""
    world, queries, tags = base.controlled_root(idx, rng)
    A = world["meta"]["A"]
    B = world["meta"]["B"]
    qa = world["meta"]["qa"]
    terms = [A, B, qa]
    extra_texts = []
    extra_tags = []
    for k in range(N_PARTIAL):
        term = terms[k % 3]
        extra_texts.append(f"Partial note {k + 1} about {term}. {base.sentence_rng(rng, rng.randint(6, 11))}")
        extra_tags.append("context")
    texts = [p["text"] for p in world["passages"]] + extra_texts
    all_tags = list(tags) + extra_tags
    order = list(range(len(texts)))
    rng.shuffle(order)
    texts = [texts[i] for i in order]
    all_tags = [all_tags[i] for i in order]
    def ids_of(pred):
        return [i for i, g in enumerate(all_tags) if pred(g)]
    queries = {
        "main": {"text": f"{A} {B} {qa}", "strong": ids_of(lambda g: g in ("strong_qa", "strong_qa_c")), "context": ids_of(lambda g: g == "context"), "need": "CTRL-N1"},
        "second": {"text": f"{A} {qa}", "strong": ids_of(lambda g: g in ("strong_qa", "strong_qa_c")), "context": ids_of(lambda g: g == "context"), "need": "CTRL-N2"},
        "main_qual_sub": {"text": f"{A} {B} {world['meta']['qb']}", "strong": ids_of(lambda g: g == "strong_qb"), "context": ids_of(lambda g: g == "context"), "need": "CTRL-N3"},
        "main_constraint": {"text": f"{A} {B} {qa} {world['meta']['C']}", "strong": ids_of(lambda g: g == "strong_qa_c"), "context": ids_of(lambda g: g == "strong_qa"), "need": "CTRL-N4"},
    }
    world = {"passages": [{"text": t} for t in texts], "meta": world["meta"]}
    return world, queries, all_tags


def main():
    rng = random.Random(SEED_C1)
    seg = json.load(open(os.path.join(B1, "receipts", "B1_SEGMENTATION_ALL_V01.json"), encoding="utf-8"))["documents"]
    text_dir = os.path.join(B1, "text")
    table = json.load(open(os.path.join(B1, "receipts", "B1_PARTITION_V01.json"), encoding="utf-8"))["root_table"]
    audit_needs = {r["root"]: r for r in json.load(open(os.path.join(B1, "receipts", "B1_AUDIT_NEEDS_QUERIES_FROZEN_V01.json"), encoding="utf-8"))["roots"]}
    pilot_q = json.load(open(os.path.join(B1, "receipts", "B1_PILOT_QUERIES_FROZEN_V01.json"), encoding="utf-8"))["pilots"]

    r03a_worlds = json.load(open(os.path.join(R03A, "instrument", "rob03a_worlds_v02.json"), encoding="utf-8"))["worlds"]
    r03a_ledger = json.load(open(os.path.join(R03A, "instrument", "rob03a_ledger_v02.json"), encoding="utf-8"))["entries"]
    r03a_natural_audit = set(json.load(open(os.path.join(R03A, "instrument", "rob03a_ledger_v02.json"), encoding="utf-8"))["natural_audit_roots"])

    worlds, ledger = [], []

    # ---------- controlled roots: development (own seed) and fresh audit (ROB-03C seed) ----------
    dev_rng = random.Random(SEED_C1 + 1)
    dev_ids = [f"ctrl-development-{i:02d}" for i in range(1, 5)]
    reuse_dev = MODE in ("draftA", "draftB")
    if reuse_dev:
        for w in r03a_worlds:
            if w["world_id"] in dev_ids:
                worlds.append(w)
        for e in r03a_ledger:
            if e["world"] in dev_ids:
                ledger.append(dict(e, partition="development", c1_origin="ROB-03A development controlled, reused"))
    gen_fresh = base.controlled_root if MODE == "draftA" else controlled_root_c1
    for part, n, prng in ((("development", 4, dev_rng), ("fresh-audit", 4, rng)) if not reuse_dev else (("fresh-audit", 4, rng),)):
        for i in range(n):
            wid = f"ctrl-{part}-{i + 1:02d}"
            world, qs, tags = (gen_fresh if part == "fresh-audit" else controlled_root_c1)(i, prng)
            texts = [p["text"] for p in world["passages"]]
            df = base.df_map(texts)
            common = max((t for t in df if t not in ("the", "and", "in", "of") and t in base.BACKGROUND), key=lambda t: df[t])
            rare_candidates = sorted(t for t in df if df[t] == 1 and t not in base.BACKGROUND and t.isalpha())
            rare = rare_candidates[0] if rare_candidates else common
            nonce = [f"zq{k}vx{prng.randint(10, 99)}" for k in range(3)]
            fam_ctx = {"common": common, "rare": rare, "nonce": nonce}
            wq = []
            for qk, q in qs.items():
                base_cls = "D" if qk in ("main_qual_sub", "main_constraint") else "orig"
                wq.append((f"{wid}:{qk}:orig", "orig", base_cls, q["text"], q))
                for fid, cls, nt, note in base.transforms_for(q["text"], fam_ctx, prng):
                    wq.append((f"{wid}:{qk}:{fid}", fid, cls, nt, q))
            worlds.append({"world_id": wid, "passages": [{"text": t} for t in texts], "queries": []})
            for qid, fam, cls, text_, q in wq:
                worlds[-1]["queries"].append({"qid": qid, "text": text_})
                ledger.append({"qid": qid, "world": wid, "partition": part, "root_kind": "controlled", "family": fam,
                               "class": cls, "need": q["need"], "text": text_,
                               "strong": q["strong"], "context": q["context"]})

    # ---------- natural roots ----------
    fresh_audit = sorted(k for k, v in table.items()
                         if v["partition"] == "utility-audit" and v["freshness"] == "Fresh" and k in audit_needs)
    unused_fresh = sorted(r for r in fresh_audit if r not in r03a_natural_audit)
    fresh_pick = sorted(rng.sample(unused_fresh, 4))
    natural_specs = [("development", "rfc2000-const-generics"), ("development", "arxiv-2409.15472v1")] + \
                    [("fresh-audit", r) for r in fresh_pick]

    for part, root in natural_specs:
        if part == "fresh-audit":
            grades_path = os.path.join(B1, "grading", "audit", f"{root}_grades.json")
            needs = audit_needs[root]["needs"]
            qmap = {n["id"]: n["queries"] for n in needs}
            need_text = {n["id"]: n["need"] for n in needs}
        else:
            grades_path = os.path.join(B1, "grading", f"{'D1' if root.startswith('rfc2000') else 'D2'}_grades.json")
            pq = pilot_q["D1" if root.startswith("rfc2000") else "D2"]
            qmap, need_text = {}, {}
            for n in pq["information_needs"]:
                need_text[n["id"]] = n["need"]
            for q in pq["queries"]:
                qmap.setdefault(q["need"], []).append({"id": q["id"], "text": q["text"]})
        gl = json.load(open(grades_path, encoding="utf-8"))["grades"]
        texts = base.natural_corpus(root, seg, text_dir)
        df = base.df_map(texts)
        common_cands = sorted((t for t in df if t in base.BACKGROUND or (t.isalpha() and len(t) <= 6 and df[t] > len(texts) * 0.2)),
                              key=lambda t: -df[t])
        common = common_cands[0] if common_cands else "the"
        rare_cands = sorted(t for t in df if df[t] == 1 and t.isalpha() and len(t) >= 5)
        rare = rare_cands[0] if rare_cands else "zzrare"
        nonce = [f"zq{k}vx{rng.randint(10, 99)}" for k in range(3)]
        fam_ctx = {"common": common, "rare": rare, "nonce": nonce}
        wid = f"nat-{part}-{root}"
        worlds.append({"world_id": wid, "passages": [{"text": t} for t in texts], "queries": []})
        judg = {}
        for row in gl:
            pid = row["passage_id"]
            idx = int(re.search(r"P(\d+)$", pid).group(1))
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
                for fid, cls, nt, note in [("orig", "orig", q["text"], "")] + base.transforms_for(q["text"], fam_ctx, rng):
                    qid = f"{wid}:{q['id']}:{fid}"
                    worlds[-1]["queries"].append({"qid": qid, "text": nt})
                    ledger.append({"qid": qid, "world": wid, "partition": part, "root_kind": "natural", "family": fid,
                                   "class": cls, "need": nid, "need_text": need_text.get(nid),
                                   "origin": "curator-derived (B1 frozen query)", "text": nt,
                                   "strong": ref["strong"], "context": ref["context"]})

    # ---------- boundary world: reused unchanged from ROB-03A (width and refusal controls) ----------
    for w in r03a_worlds:
        if w["world_id"] == "boundary-width":
            worlds.append(w)
    for e in r03a_ledger:
        if e["world"] == "boundary-width":
            ledger.append(dict(e))

    os.makedirs(OUT, exist_ok=True)
    wpath = os.path.join(OUT, "rob03c_worlds_v01.json")
    json.dump({"schema": "rob03c.worlds/v01", "seed": SEED_C1, "worlds": worlds},
              open(wpath, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    lpath = os.path.join(OUT, "rob03c_ledger_v01.json")
    json.dump({"schema": "rob03c.ledger/v01", "seed": SEED_C1,
               "development_controlled": dev_ids, "development_natural": ["rfc2000-const-generics", "arxiv-2409.15472v1"],
               "fresh_audit_controlled": [f"ctrl-fresh-audit-{i:02d}" for i in range(1, 5)],
               "fresh_audit_natural": fresh_pick, "entries": ledger},
              open(lpath, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    epath = os.path.join(OUT, "rob03c_exposure_v01.json")
    json.dump({"schema": "rob03c.exposure/v01", "seed": SEED_C1,
               "fresh_utility_audit_roots": fresh_audit,
               "used_by_rob03a_natural_audit": sorted(r03a_natural_audit),
               "unused_fresh_candidates": unused_fresh,
               "selected_fresh_natural": fresh_pick,
               "engine_reference_check": "no ROB-02A/01*/00A/03A/03B track file references the ten unused roots (grep, 2026-12-03)",
               "grading_exposure": "B1 audit grades exist for all 16 fresh roots (passage-level grades on needs); limitation recorded"},
              open(epath, "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    digest = {os.path.basename(p): hashlib.sha256(open(p, "rb").read()).hexdigest() for p in (wpath, lpath, epath)}
    json.dump(digest, open(os.path.join(OUT, "rob03c_instrument_sha256_v01.json"), "w", encoding="utf-8"), indent=1)
    if MODE != "final":
        print("mode", MODE)
    print("worlds", len(worlds), "queries", sum(len(w["queries"]) for w in worlds), "ledger", len(ledger))
    print("fresh natural roots", fresh_pick)
    print(digest)


if __name__ == "__main__":
    main()
