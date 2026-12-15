"""B1 prospective population: manifest, contract checks and freeze hashes.

Reads the pool, fetch receipts, draw, text extractions and needs files.
Writes:
  manifests/B1_SOURCE_MANIFEST_V01.json
  manifests/B1_QUERY_MANIFEST_V01.json
  receipts/B1_FREEZE_CHECK_V01.json
No GENESIS run is performed here. Audit material is hashed, not opened by any operator.
"""
import glob
import hashlib
import json
import os
from collections import Counter, defaultdict

HERE = os.path.dirname(os.path.abspath(__file__))
os.chdir(HERE)
os.makedirs("manifests", exist_ok=True)
os.makedirs("receipts", exist_ok=True)


def sha(path):
    with open(path, "rb") as f:
        return hashlib.sha256(f.read()).hexdigest()


pool = json.load(open("B1_CANDIDATE_POOL_V01.json", encoding="utf-8"))
fetch = {r["candidate_id"]: r for r in json.load(open("receipts/B1_FETCH_RECEIPTS_V01.json", encoding="utf-8"))}
draw = json.load(open("receipts/B1_DRAW_V01.json", encoding="utf-8"))

# Exposure classes (ROB-02B collection criteria, amendment A1.1 rules).
# Screen scope: genesis-gen-04 tree only (full-project screen not completed).
RELATED = {"pep0660", "pep0723", "pep0735", "pep0751", "pep0665", "pep0582", "pep0639"}
LINEAGE = {"pep0665": "L-PEP665-751", "pep0751": "L-PEP665-751"}

partition_of = {}
for terr, parts in draw["drawn"].items():
    for p in parts["dev"]:
        partition_of[p] = "development"
    for p in parts["audit"]:
        partition_of[p] = "audit"

terr_of = {}
for terr, items in pool["territories"].items():
    for it in items:
        terr_of[it["id"]] = terr

roots = []
for rid in sorted(partition_of):
    fr = fetch[rid]
    text_path = f"text/{rid}.txt"
    exposure = "Related" if rid in RELATED else "Fresh-screened-partial"
    roots.append({
        "root_id": rid,
        "territory": terr_of[rid],
        "partition": partition_of[rid],
        "lineage": LINEAGE.get(rid, rid),
        "url": fr["url"],
        "retrieved_utc": fr["utc"],
        "http_status": fr["http_status"],
        "raw_bytes": fr["bytes"],
        "raw_sha256": fr["sha256"],
        "text_file": text_path,
        "text_bytes": os.path.getsize(text_path),
        "text_sha256": sha(text_path),
        "exposure_class": exposure,
        "exposure_note": "Screened against genesis-gen-04 records by Grep on 2026-12-03; whole-project screen pending, so fresh-audit credit is provisional",
    })

undrawn = []
for terr, ids in draw["undrawn_reserve"].items():
    for rid in ids:
        undrawn.append({"candidate_id": rid, "territory": terr, "status": "reserve, collected and hashed, not opened", "raw_sha256": fetch[rid]["sha256"]})
rejected = [{"candidate_id": k, "reason": v} for k, v in draw["rejected"].items()]

src_manifest = {
    "manifest": "B1_SOURCE_MANIFEST_V01",
    "pool_sha256": sha("B1_CANDIDATE_POOL_V01.json"),
    "draw_sha256": sha("receipts/B1_DRAW_V01.json"),
    "draw_seed": draw["seed"],
    "draw_method": draw["method"],
    "roots": roots,
    "undrawn_reserve": undrawn,
    "rejected_after_fetch": rejected,
    "root_count": len(roots),
    "lineages": sorted({r["lineage"] for r in roots}),
}
json.dump(src_manifest, open("manifests/B1_SOURCE_MANIFEST_V01.json", "w", encoding="utf-8"), indent=2)

# Needs and query surfaces
needs = []
for f in sorted(glob.glob("needs/needs_T*_v01.json")):
    needs.extend(json.load(open(f, encoding="utf-8"))["needs"])

queries = []
for nd in needs:
    for i, q in enumerate(nd["formulations"], 1):
        queries.append({"need_id": nd["need_id"], "root": nd["root"], "formulation": i, "text": q,
                        "partition": nd["partition"]})

query_manifest = {
    "manifest": "B1_QUERY_MANIFEST_V01",
    "needs_file_sha256": {f: sha(f) for f in sorted(glob.glob("needs/needs_T*_v01.json"))},
    "need_count": len(needs),
    "query_surface_count": len(queries),
    "queries": queries,
}
json.dump(query_manifest, open("manifests/B1_QUERY_MANIFEST_V01.json", "w", encoding="utf-8"), indent=2, ensure_ascii=False)

# Contract checks
fails = []
roots_by_id = {r["root_id"]: r for r in roots}
per_root = Counter(nd["root"] for nd in needs)
for rid in roots_by_id:
    if per_root[rid] != 4:
        fails.append(f"{rid}: needs {per_root[rid]} != 4")
part_roots = Counter(r["partition"] for r in roots)
if part_roots != Counter({"development": 12, "audit": 12}):
    fails.append(f"partition counts {dict(part_roots)}")
terrs = Counter(r["territory"] for r in roots)
if len(terrs) < 4 or any(v != 6 for v in terrs.values()):
    fails.append(f"territory counts {dict(terrs)}")
if len(needs) != 96:
    fails.append(f"needs {len(needs)} != 96")
if len(queries) != 192:
    fails.append(f"query surfaces {len(queries)} != 192")
for nd in needs:
    if nd["partition"] != roots_by_id[nd["root"]]["partition"]:
        fails.append(f"{nd['need_id']}: partition mismatch")
    if nd["need"] in nd["formulations"]:
        fails.append(f"{nd['need_id']}: formulation repeats need text")
    if len(set(nd["formulations"])) != len(nd["formulations"]) or len(nd["formulations"]) != 2:
        fails.append(f"{nd['need_id']}: need two distinct formulations")
    for q in nd["evidence_quotes"]:
        txt = open(f"text/{nd['root']}.txt", encoding="utf-8").read()
        if txt.count(q) != 1:
            fails.append(f"{nd['need_id']}: quote not unique")
    if nd["expected"] == "UNRESOLVED" and nd["evidence_quotes"]:
        fails.append(f"{nd['need_id']}: UNRESOLVED with evidence")
    if nd["expected"] == "SUPPORTED" and not nd["evidence_quotes"]:
        fails.append(f"{nd['need_id']}: SUPPORTED without evidence")
for lin in {r["lineage"] for r in roots}:
    members = [r for r in roots if r["lineage"] == lin]
    if len({m["partition"] for m in members}) != 1:
        fails.append(f"lineage {lin} split across partitions")

cat_by_part = defaultdict(Counter)
for nd in needs:
    cat_by_part[nd["partition"]][nd["category"]] += 1

receipt = {
    "instrument": "ROB-04 B1 prospective transfer population",
    "status": "PASS" if not fails else "FAIL",
    "failures": fails,
    "roots": len(roots),
    "partition_counts": dict(part_roots),
    "territory_counts": dict(terrs),
    "needs": len(needs),
    "query_surfaces": len(queries),
    "category_counts_by_partition": {k: dict(v) for k, v in cat_by_part.items()},
    "source_manifest_sha256": sha("manifests/B1_SOURCE_MANIFEST_V01.json"),
    "query_manifest_sha256": sha("manifests/B1_QUERY_MANIFEST_V01.json"),
    "scope_note": "Population construction and contract checks only. No GENESIS run. No audit root has been opened by any operator.",
    "gate_status": "G3 not passed: freeze hashes recorded here, but the full preregistration (arms, metrics, dispositions) is not yet written",
}
json.dump(receipt, open("receipts/B1_FREEZE_CHECK_V01.json", "w", encoding="utf-8"), indent=2, ensure_ascii=False)
print(json.dumps({k: receipt[k] for k in ("status", "roots", "partition_counts", "territory_counts", "needs", "query_surfaces", "failures")}, indent=2))
