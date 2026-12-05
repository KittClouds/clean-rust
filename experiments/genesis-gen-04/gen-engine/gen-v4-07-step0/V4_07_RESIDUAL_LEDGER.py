"""V4-07 Step 0 (read-only): residual accessibility ledger for GEN acquisition.

Joins existing observations only: the GEN-P1-DIAG-00B observation ledger (GEN-ACQ-v02 and V3 arms,
touched candidates only), the S01 and R23 relevance qrels, and the GEN-P1-DIAG-00 V02 residual ledger
(GEN frozen, R23 strong pairs). No retrieval, no scoring, no operator.

Pair identity mapping (verified by grade consistency before use):
  S01 : ext_id -> DOC-(ext_id+1)              (2816/2816 rows grade-consistent)
  R23 : ext_id -> G4V2-DOC-(ext_id+1)         (checked below)

Classes (per pair, per arm; first matching rule wins):
  DELIVERED                  delivered by the arm
  QUERY_NOT_RUN_CAPACITY_REFUSAL  query has no rows for the arm (Q43 is refused by every engine profile)
  POSTING_UNREACHABLE        pair absent from the arm's touched-candidate ledger, query run
  TOUCHED_INELIGIBLE         touched, not eligible for Tier 1 or Tier 2 (tier_ledger 255), not delivered
  ELIGIBLE_NOT_ADMITTED      eligible under frozen gates, excluded by admission capacity
  OTHER_UNDELIVERED          touched and in a tier, not delivered (menu or packing)
Strong = grade >= 2. Contextual = grade == 1.
"""
import json
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
GEN = HERE.parent
NEON_QREL = HERE.parents[2] / "neon-standalone" / "instrument" / "s01_exhaustive_qrels_frozen.json"
R23_QREL = GEN / "gate4-v02" / "judgments_v02" / "FINAL_QRELS_R23.json"
LEDGER = GEN / "gen-p1-diag-00b" / "GEN_P1_DIAG_00B_OBSERVATION_LEDGER_V01.json"
RESIDUAL = GEN / "gen-p1-diag-00" / "GEN_P1_DIAG_00_V02_RESIDUAL_LEDGER_V01.json"


def load(p):
    return json.loads(p.read_text(encoding="utf-8"))


def classify(row, query_run):
    if not query_run:
        return "QUERY_NOT_RUN_CAPACITY_REFUSAL"
    if row is None:
        return "POSTING_UNREACHABLE"
    if row["delivered"]:
        return "DELIVERED"
    if row.get("tier_ledger") == 255 and not row.get("_eligible_not_admitted"):
        return "TOUCHED_INELIGIBLE"
    if row.get("_eligible_not_admitted"):
        return "ELIGIBLE_NOT_ADMITTED"
    return "OTHER_UNDELIVERED"


def main():
    s01 = load(NEON_QREL)["judgments"]
    r23 = load(R23_QREL)["qrels"]
    led = load(LEDGER)["rows"]
    res = load(RESIDUAL)

    # Verify the mapping before use.
    s01_map = lambda e: f"DOC-{e + 1:03d}"
    r23_map = lambda e: f"G4V2-DOC-{e + 1:03d}"
    s01_j = {(j["query_id"], j["doc_id"]): j["grade"] for j in s01}
    r23_j = {(j["query_id"], j["doc_id"]): j["grade"] for j in r23}
    s01_rows = [r for r in led if r["population"] == "S01"]
    r23_rows = [r for r in led if r["population"] == "R23"]
    s01_ok = sum(1 for r in s01_rows if s01_j.get((r["query_id"], s01_map(r["ext_id"])), -1) == r["grade"])
    r23_ok = sum(1 for r in r23_rows if r23_j.get((r["query_id"], r23_map(r["ext_id"])), -1) == r["grade"])
    r23_missing = sorted({(r["query_id"], r23_map(r["ext_id"])) for r in r23_rows if (r["query_id"], r23_map(r["ext_id"])) not in r23_j})
    r23_mismatch = [r for r in r23_rows if (r["query_id"], r23_map(r["ext_id"])) in r23_j and r23_j[(r["query_id"], r23_map(r["ext_id"]))] != r["grade"]]
    assert s01_ok == len(s01_rows), ("S01 mapping", s01_ok, len(s01_rows))
    assert not r23_mismatch, ("R23 grade mismatch", len(r23_mismatch))
    # One R23 ledger pair (Q22 / G4V2-DOC-057) has no qrel row; it is graded 0 in the ledger and is not relevant.

    arms = ["GEN-ACQ-v02", "V3-0", "V3-A", "V3-AB"]
    index = defaultdict(dict)
    for r in led:
        key = "S01" if r["population"] == "S01" else "R23"
        index[(key, r["arm"])][(r["query_id"], r["ext_id"])] = r

    out = {"schema": "genesis.v4_07.residual_ledger/v1", "mapping_checks": {"S01_rows_grade_consistent": s01_ok, "S01_rows": len(s01_rows),
                                                                             "R23_rows": len(r23_rows), "R23_rows_grade_consistent": r23_ok,
                                                                             "R23_ledger_pairs_missing_from_qrels": [list(x) for x in r23_missing]},
           "populations": {}}

    for pop, qrels, mapper in [("S01", s01, s01_map), ("R23", r23, r23_map)]:
        pop_out = {"pairs": {}, "summary": {}}
        for arm in arms:
            table = index.get((pop, arm), {})
            run_queries = {qid for (qid, _e) in table}
            counter = Counter()
            for j in qrels:
                g = j["grade"]
                if g < 1:
                    continue
                ext = int(j["doc_id"].split("-")[-1]) - 1
                key = (j["query_id"], ext)
                row = table.get(key)
                cls = classify(row, j["query_id"] in run_queries)
                tier = "strong" if g >= 2 else "contextual"
                counter[(tier, cls)] += 1
                pop_out["pairs"].setdefault(f"{arm}|{j['query_id']}|{j['doc_id']}", {"grade": g, "relation_tag": j.get("relation_tag"), "class": cls})
            pop_out["summary"][arm] = {f"{t}:{c}": n for (t, c), n in sorted(counter.items())}
        out["populations"][pop] = pop_out

    # GEN frozen R23 strong pairs: exact identities from the V02 residual ledger.
    gen_detail = res["R23_pairs_detail"]["GEN"]
    gen_counts = Counter(v["stage"] for v in gen_detail.values())
    out["gen_frozen_R23_strong"] = {"pairs": len(gen_detail), "stage_counts": dict(gen_counts),
                                    "undelivered": {k: v for k, v in gen_detail.items() if v["stage"] != "delivered"}}
    # Note: the GEN frozen S01 untouched count (8 contextual-or-above pairs) is aggregate only.
    out["gen_frozen_S01_aggregate"] = res["S01"]["aggregate_per_system_of_166"]

    (HERE / "V4_07_RESIDUAL_LEDGER_V01.json").write_text(json.dumps(out, indent=1), encoding="utf-8", newline="\n")
    for pop in ("S01", "R23"):
        print("==", pop)
        for arm, s in out["populations"][pop]["summary"].items():
            print(arm, s)
    print("GEN frozen R23 strong", out["gen_frozen_R23_strong"]["stage_counts"])
    print("mapping", out["mapping_checks"])


if __name__ == "__main__":
    main()
