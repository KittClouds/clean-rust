"""FOB-0B H19 reconciliation from exact M1 observations (descriptive; no retrieval; no H19 arm executed).

Inputs: verify_obs.json (sink-enabled observation record), G0 ledger (for ACQ counter agreement), R23 qrels,
and the V4-02G reconstruction (GEN/ACQ exact-token OOV). Output: FOB_V4_OOV_RECONCILIATION_V01.json.
Floor crossings are reported for strong, contextual and grade-0 rows separately, and only where the exact
coordinates are present in the observation record.
"""
import json
import struct
from collections import Counter
from pathlib import Path

HERE = Path(__file__).resolve().parent
ENG = HERE.parent
ROOT = HERE.parents[3]


def f32(x):
    return struct.unpack("f", struct.pack("f", x))[0]


FLOOR32 = f32(0.2)
obs = json.loads((HERE / "verify_obs.json").read_text(encoding="utf-8"))["observations"]["R23"]
g0 = json.loads((ENG / "gate4-v02" / "results" / "G0_ADMISSION_LEDGER_R23.json").read_text(encoding="utf-8"))
qrel = {(j["query_id"], j["doc_id"]): j["grade"] for j in json.loads((ENG / "gate4-v02" / "judgments_v02" / "FINAL_QRELS_R23.json").read_text(encoding="utf-8"))["qrels"]}
v02 = json.loads((ENG / "gen-v4-02g" / "V4_02G_GEOMETRY_RAW_V01.json").read_text(encoding="utf-8"))


def band(g):
    return "strong" if g is not None and g >= 2 else ("contextual" if g == 1 else ("grade0" if g == 0 else "unjudged"))


def ext2doc(e):
    return f"G4V2-DOC-{e + 1:03d}"


# 1. exact frozen group visibility (M1-O) versus the V4-02G reconstruction
frozen_obs = {o["query_id"]: o for o in obs["T0"] if o is not None}
recon = v02["oov_reconstruction"]
agree = []
for q, o in frozen_obs.items():
    exact = o["oov_groups"]
    rec = len(recon[q]["oov_tokens"]) if q in recon else None
    agree.append({"query_id": q, "group_count_exact": o["group_count"], "oov_exact_frozen": exact,
                  "oov_reconstructed_exact_token": rec, "equal": exact == rec})
n_eq = sum(1 for a in agree if a["equal"])

# 2. agreement of the M1 ACQ counter definition with the engine counter (same definition)
g0_acq = {p["query_id"]: p for p in g0["profiles"]["GEN-ACQ v02"]["per_query"]}
acq_obs = {o["query_id"]: o for o in obs["T1"] if o is not None}
acq_counter = [{"query_id": q, "m1_oov": acq_obs[q]["oov_groups"], "engine_counter": g0_acq[q]["acq_counters"]["oov_groups"],
                "equal": acq_obs[q]["oov_groups"] == g0_acq[q]["acq_counters"]["oov_groups"]}
               for q in acq_obs if g0_acq[q].get("acq_counters")]
acq_eq = sum(1 for a in acq_counter if a["equal"])

# 3. descriptive H19 crossings with exact frozen OOV counts (floor-missed frozen rows, 0 < C < floor)
g0_frozen = {p["query_id"]: p for p in g0["profiles"]["GEN"]["per_query"]}
cross_exact = Counter()
missed_exact = Counter()
cross_recon = Counter()
for q, o in frozen_obs.items():
    gc = o["group_count"]
    oov = o["oov_groups"]
    if gc - oov <= 0:
        continue
    t_by_doc = {t["doc"]: t for t in o["touched"]}
    for ext in [t["doc"] for t in o["touched"]]:
        t = t_by_doc[ext]
        C = t["cov_weight"]
        if not (0 < C < 0.2):
            continue
        b = band(qrel.get((q, ext2doc(ext)), 0))
        missed_exact[b] += 1
        if C * gc / (gc - oov) >= FLOOR32:
            cross_exact[b] += 1
    # reconstructed-OOV crossings for the same rows, for comparison
    rec = len(recon[q]["oov_tokens"]) if q in recon else 0
    if gc - rec > 0:
        for t in o["touched"]:
            C = t["cov_weight"]
            if 0 < C < 0.2 and C * gc / (gc - rec) >= FLOOR32:
                cross_recon[band(qrel.get((q, ext2doc(t["doc"])), 0))] += 1

# 4. exact coordinates used per row: check the M1 touched rows are the complete engine touched set
complete = all(o["touched_total"] == len(o["touched"]) and not o["touched_truncated"] for o in frozen_obs.values())

out = {
    "schema": "fob_v4.oov_reconciliation/v1",
    "classification": {"exact_frozen_oov": "MEASURED (M1-O sink on the frozen profile)",
                       "acq_counter_agreement": "MEASURED (M1-O versus engine acq_counters)",
                       "descriptive_crossings": "DERIVED from MEASURED coordinates and recorded qrels; not a retrieval arm",
                       "H19_arm": "not implemented and not executed"},
    "frozen_group_visibility": {"queries": len(agree), "exact_equals_reconstruction": n_eq, "rows": agree},
    "acq_counter_agreement": {"queries": len(acq_counter), "equal": acq_eq, "rows": acq_counter},
    "touched_set_complete_for_all_queries": complete,
    "descriptive_floor_missed_rows_exact": dict(missed_exact),
    "descriptive_crossings_exact_OOV": dict(cross_exact),
    "descriptive_crossings_reconstructed_OOV": dict(cross_recon),
    "previous_V4_02G_upper_bound_reconstructed": {"strong": 2, "contextual": 10, "grade0": 1100},
    "note": "Exact frozen OOV counts replace the exact-token reconstruction. Crossings are reported by band; no selection of denominator, floor or exponent is made from them.",
}
(HERE / "FOB_V4_OOV_RECONCILIATION_V01.json").write_text(json.dumps(out, indent=1), encoding="utf-8", newline="\n")
print("frozen exact vs reconstruction equal:", n_eq, "of", len(agree))
print("ACQ counter agreement:", acq_eq, "of", len(acq_counter))
print("floor-missed rows (exact):", dict(missed_exact))
print("crossings exact OOV:", dict(cross_exact), " reconstructed:", dict(cross_recon))
print("touched complete:", complete)
