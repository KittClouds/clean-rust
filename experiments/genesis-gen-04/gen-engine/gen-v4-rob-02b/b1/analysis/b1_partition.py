"""B1 partition assignment and segmentation of all documents (v01).

Roots: lineage clusters after manual review (receipts/B1_LINEAGE_REVIEW_V02.json, built here).
Freshness: Exposed roots (pinned or censused in prior project records) and Related roots (cited or linked
by a pinned project record) are development material only. Fresh roots are split into development,
utility audit and acquisition reserve. Audit and reserve come only from Fresh roots.
Allocation: audit 16, reserve 8, the rest development. Territory-stratified, round-robin, seeded.
"""
import json, os, random, sys, datetime, hashlib
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import b1_extract_and_lineage as m

SEED = 20261203
TERR = {
  "issue-tracker-proposal": ["rfc2000-const-generics","rfc2094-nll","rfc1214-projections","rfc1210-impl-specialization","rfc1598-gats","rfc2033-coroutines","rfc1857-drop-order","rfc2394-async-await","rfc1023-rebalancing-coherence","rfc1192-inclusive-ranges","rfc2005-match-ergonomics","rfc2071-impl-trait-existential"],
  "scientific-method": ["arxiv-2405.14782v1","arxiv-2409.15472v1","arxiv-2310.06825","arxiv-2107.00821v2","arxiv-2303.08774","arxiv-2005.14165","arxiv-2203.02155","arxiv-2107.03374","arxiv-2409.12186","arxiv-2302.13971","arxiv-2307.09288","arxiv-2204.05862","arxiv-2212.08073"],
  "packaging-spec": ["pep0440","pep0508","python-dependency-specifiers","pep0517","pep0518","pep0621"],
  "python-stdlib-spec": ["pep0594","pep0632"],
  "ietf-spec": ["rfc3986","rfc4122","rfc9562"],
  "versioning-spec": ["semver-2.0.0","calver","pypa-versioning-discussion"],
  "python-release-notes": ["whatsnew312-deprecated","python-whatsnew311"],
  "dependency-docs": ["cargo-semver-compat","cargo-specifying-dependencies","cargo-resolver","npm-package-json","npm-about-semantic-versioning"],
}
# lineage merges and shared cluster (from the manual review)
ROOTS = [
  ["pep0508","python-dependency-specifiers"],
  ["rfc4122","rfc9562"],
]
SHARED_CLUSTER = ["arxiv-2203.02155","arxiv-2204.05862","arxiv-2212.08073"]
EXPOSED_ROOT_MEMBERS = {"rfc4122","rfc9562","semver-2.0.0"}
RELATED_ROOT_MEMBERS = {"pep0508","python-dependency-specifiers","pypa-versioning-discussion"}

def root_of(doc):
    for r in ROOTS:
        if doc in r: return "+".join(r)
    if doc in SHARED_CLUSTER: return "+".join(SHARED_CLUSTER)
    return doc

def main():
    m.main()  # regenerate text and lineage screen for all 46 documents
    all_docs = sorted(json.load(open("receipts/b1_extract_lineage.json", encoding="utf-8"))["documents"])
    territory = {}
    for t, docs in TERR.items():
        for d in docs: territory[d] = t
    missing = [d for d in all_docs if d not in territory]
    assert not missing, missing
    roots = {}
    for d in all_docs:
        roots.setdefault(root_of(d), []).append(d)
    rootinfo = {}
    for r, ms in roots.items():
        t = territory[ms[0]]
        if any(x in EXPOSED_ROOT_MEMBERS for x in ms): fresh = "Exposed"
        elif any(x in RELATED_ROOT_MEMBERS for x in ms): fresh = "Related"
        else: fresh = "Fresh"
        rootinfo[r] = {"members": ms, "territory": t, "freshness": fresh}
    PILOT_ROOTS = {"rfc2000-const-generics", "arxiv-2409.15472v1"}  # pilot roots are development material
    fresh_roots = sorted(r for r, v in rootinfo.items() if v["freshness"] == "Fresh" and r not in PILOT_ROOTS)
    rng = random.Random(SEED)
    by_t = {}
    for r in fresh_roots: by_t.setdefault(rootinfo[r]["territory"], []).append(r)
    for t in by_t: rng.shuffle(by_t[t])
    audit, reserve = [], []
    order = sorted(by_t)
    i = 0
    while len(audit) < 16 or len(reserve) < 8:
        progressed = False
        for t in order:
            if by_t[t]:
                r = by_t[t].pop()
                progressed = True
                if len(audit) < 16: audit.append(r)
                elif len(reserve) < 8: reserve.append(r)
                if len(audit) >= 16 and len(reserve) >= 8: break
        if not progressed: break
    for r, v in rootinfo.items():
        if r in PILOT_ROOTS: v["partition"] = "development"
        elif r in audit: v["partition"] = "utility-audit"
        elif r in reserve: v["partition"] = "acquisition-reserve"
        else: v["partition"] = "development"
    # segmentation for every document (paragraph passages, offsets and hashes)
    seg = {}
    for d in all_docs:
        p = f"text/{d}.txt"
        raw = open(p, "rb").read()
        text = raw.decode("utf-8")
        segs, cpos, bpos = [], 0, 0
        for line in text.split("\n"):
            if len(line.split()) >= 8:
                b = line.encode("utf-8")
                segs.append({"i": len(segs), "char": [cpos, cpos+len(line)], "byte": [bpos, bpos+len(b)],
                             "sha256": hashlib.sha256(b).hexdigest()})
            cpos += len(line)+1; bpos += len(line.encode("utf-8"))+1
        seg[d] = {"text_sha256": hashlib.sha256(raw).hexdigest(), "passage_count": len(segs), "passages": segs}
    out = {"schema": "rob02b.b1_partition/v01", "seed": SEED,
           "recorded_utc": datetime.datetime.now(datetime.timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
           "documents": len(all_docs), "roots": len(roots),
           "root_table": rootinfo,
           "counts": {p: sum(1 for v in rootinfo.values() if v["partition"] == p) for p in ("development","utility-audit","acquisition-reserve")},
           "freshness_counts": {f: sum(1 for v in rootinfo.values() if v["freshness"] == f) for f in ("Fresh","Related","Exposed")},
           "territory_counts": {t: len(docs) for t, docs in TERR.items()},
           "rule": "Audit and reserve are drawn only from Fresh roots, round-robin across territories, seeded shuffle within territory."}
    json.dump(out, open("receipts/B1_PARTITION_V01.json", "w", encoding="utf-8"), indent=1, ensure_ascii=False)
    json.dump({"schema": "rob02b.b1_segmentation_all/v01", "documents": seg}, open("receipts/B1_SEGMENTATION_ALL_V01.json", "w", encoding="utf-8"), indent=1)
    print("documents", len(all_docs), "roots", len(roots), "counts", out["counts"], "freshness", out["freshness_counts"])
    print("total passages", sum(v["passage_count"] for v in seg.values()))

if __name__ == "__main__":
    main()
