"""V4-02G Step 0 (read-only): residual geometry over recorded features.

No retrieval, no engine run, no scoring change. Reads existing records only:
  gate4-v02/results/G0_ADMISSION_LEDGER_R23.json   (frozen GEN and GEN-ACQ v02 touched-candidate rows)
  gen-p1-diag-00b/GEN_P1_DIAG_00B_OBSERVATION_LEDGER_V01.json (GEN-ACQ-v02 and V3 rows, R23 and S01)
  gen-p1-diag-00/GEN_P1_DIAG_00_V02_RESIDUAL_LEDGER_V01.json  (R23 strong stages, frozen GEN)
  judgments_v02/FINAL_QRELS_R23.json, neon-standalone/instrument/s01_exhaustive_qrels_frozen.json
  selection_v02/G4V2_CORPUS_V01.json and questions_v02/QUESTION_SET_R23_FROZEN.json (tokenization only)

Labels: MEASURED (recorded value), DERIVED (arithmetic on recorded values), RECONSTRUCTED (tokenization of
query and corpus text by the engine's tokenizer rule), OFFLINE_ORDERING (pre-structural capture computed on
the recorded eligible inventory; not a runtime selection).
"""
import json
import math
import re
import struct
from collections import Counter, defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
GEN = HERE.parent
ROOT = HERE.parents[3]
G0 = GEN / "gate4-v02" / "results" / "G0_ADMISSION_LEDGER_R23.json"
OBS = GEN / "gen-p1-diag-00b" / "GEN_P1_DIAG_00B_OBSERVATION_LEDGER_V01.json"
RESID = GEN / "gen-p1-diag-00" / "GEN_P1_DIAG_00_V02_RESIDUAL_LEDGER_V01.json"
R23_Q = GEN / "gate4-v02" / "judgments_v02" / "FINAL_QRELS_R23.json"
S01_Q = ROOT / "experiments" / "neon-standalone" / "instrument" / "s01_exhaustive_qrels_frozen.json"
R23_CORPUS = GEN / "gate4-v02" / "selection_v02" / "G4V2_CORPUS_V01.json"
R23_QUESTIONS = GEN / "gate4-v02" / "questions_v02" / "QUESTION_SET_R23_FROZEN.json"


def f32(x):
    return struct.unpack("f", struct.pack("f", x))[0]


FLOOR = 0.2            # source constant (f32 representation below is what the engine compares)
FLOOR32 = f32(0.2)     # 0.20000000298023224
GAMMA = 0.25           # v3_math::GAMMA
THETA_DF = 0.25        # acq_v01::TIER2_DEFAULT.theta_df
MIN_VIS = 0.08         # TIER2_V02.min_visible_coverage
SLOT_CAP = 10          # TIER2_V02.slot_cap
N_DOCS = 200
K_A = 150


def tokenize(text):
    out, cur = [], []
    for ch in text:
        if ch.isalnum() or ch == "_":
            cur.append(ch.lower())
        else:
            if cur:
                out.append("".join(cur))
                cur = []
    if cur:
        out.append("".join(cur))
    return out


g0 = json.loads(G0.read_text(encoding="utf-8"))
obs = json.loads(OBS.read_text(encoding="utf-8"))["rows"]
resid = json.loads(RESID.read_text(encoding="utf-8"))
r23q = {(j["query_id"], j["doc_id"]): j["grade"] for j in json.loads(R23_Q.read_text(encoding="utf-8"))["qrels"]}
s01q = {(j["query_id"], j["doc_id"]): j["grade"] for j in json.loads(S01_Q.read_text(encoding="utf-8"))["judgments"]}
corpus = json.loads(R23_CORPUS.read_text(encoding="utf-8"))["docs"]
questions = {q["query_id"]: q["query_text"] for q in json.loads(R23_QUESTIONS.read_text(encoding="utf-8"))["questions"]}
vocab = set()
for d in corpus:
    vocab.update(tokenize(d["title"] + " " + d["text"]))

ext2doc = {i: d["doc_id"] for i, d in enumerate(corpus)}
doc2ext = {v: k for k, v in ext2doc.items()}


def grade_of(q, doc):
    return r23q.get((q, doc))


# ------------------------------------------------------------------ G-D: denominator and OOV
frozen = {q["query_id"]: q for q in g0["profiles"]["GEN"]["per_query"]}
acq = {q["query_id"]: q for q in g0["profiles"]["GEN-ACQ v02"]["per_query"]}

oov_report = {}
for qid, text in questions.items():
    toks = tokenize(text)
    oov = [t for t in toks if t not in vocab]
    ctr = acq[qid].get("acq_counters") or {}
    oov_report[qid] = {"raw_tokens": len(toks), "oov_tokens": oov,
                       "acq_counter_oov_groups": ctr.get("oov_groups"),
                       "acq_unmet_oov_demand": ctr.get("unmet_oov_demand"),
                       "refusal": acq[qid].get("refusal")}

# ------------------------------------------------------------------ named residual cases
NAMED = [("Q10", "G4V2-DOC-057", "strong"), ("Q44", "G4V2-DOC-139", "strong"), ("Q51", "G4V2-DOC-009", "strong"),
         ("Q56", "G4V2-DOC-199", "strong"), ("Q22", "G4V2-DOC-060", "strong"), ("Q45", "G4V2-DOC-196", "strong"),
         ("Q56", "G4V2-DOC-200", "strong"), ("Q30", "G4V2-DOC-028", "frozen-floor-boundary"),
         ("Q30", "G4V2-DOC-027", "strong"), ("Q05", "G4V2-DOC-027", "strong"), ("Q10", "G4V2-DOC-168", "strong"),
         ("Q45", "G4V2-DOC-102", "strong"), ("Q55", "G4V2-DOC-037", "contextual-or-strong")]

obs_index = defaultdict(dict)
for r in obs:
    if r["population"] == "R23":
        obs_index[(r["arm"], r["query_id"])][r["ext_id"]] = r


def frozen_row(qid, ext):
    for r in frozen[qid]["ledger"]:
        if r[0] == ext:
            return {"cov_admit": r[1], "cov_uniform": r[2], "cov_visible": r[3], "min_winner_df": r[4],
                    "matched_groups": r[5], "tier_ledger": r[6], "pool_key": r[7]}
    return None


def acq_row(qid, ext):
    for r in acq[qid]["ledger"]:
        if r[0] == ext:
            return {"cov_admit": r[1], "cov_uniform": r[2], "cov_visible": r[3], "min_winner_df": r[4],
                    "matched_groups": r[5], "tier_ledger": r[6], "pool_key": r[7]}
    return None


def v3_row(arm, qid, ext):
    return obs_index[(arm, qid)].get(ext)


def eligibility_chain(qid, ext):
    """Gate outcome under the frozen GEN, GEN-ACQ v02 gates (recorded values; DERIVED comparisons)."""
    f = frozen_row(qid, ext)
    a = acq_row(qid, ext)
    out = {"frozen": None, "acq": None}
    if f:
        C = f["cov_admit"]
        out["frozen"] = {"C_uniform_over_all_groups": C, "floor_ge_f32": C >= FLOOR32,
                         "tier1_by_floor": C >= FLOOR32, "margin_to_floor_f32": C - FLOOR32,
                         "min_df_ratio": (f["min_winner_df"] / N_DOCS) if f["min_winner_df"] not in (None, 4294967295) else None}
    if a:
        C = a["cov_admit"]
        dfr = (a["min_winner_df"] / N_DOCS) if a["min_winner_df"] not in (None, 4294967295) else None
        t1 = C >= FLOOR32
        t2 = (not t1) and C > 0 and dfr is not None and dfr <= THETA_DF and a["cov_visible"] >= MIN_VIS
        gate = "tier1" if t1 else ("tier2_eligible" if t2 else
               ("df_gate_fail" if (dfr is not None and dfr > THETA_DF) else
                ("quality_gate_fail" if (not t1 and C > 0 and dfr is not None and dfr <= THETA_DF and a["cov_visible"] < MIN_VIS) else "no_overlap")))
        out["acq"] = {"C_visible": C, "min_df_ratio": dfr, "gate": gate, "tier_ledger": a["tier_ledger"], "pool_key": a["pool_key"]}
    return out


named_rows = []
for qid, doc, label in NAMED:
    ext = doc2ext[doc]
    g = grade_of(qid, doc)
    rec = {"query_id": qid, "doc_id": doc, "grade_R23": g, "label": label,
           "eligibility": eligibility_chain(qid, ext)}
    rec["frozen_menu_delivered"] = {"menu": ext in frozen[qid]["menu"], "delivered": ext in frozen[qid]["delivered"]}
    rec["acq_menu_delivered"] = {"menu": ext in acq[qid]["menu"], "delivered": ext in acq[qid]["delivered"]}
    for arm in ["V3-A", "V3-AB"]:
        r = v3_row(arm, qid, ext)
        if r is None:
            rec[arm] = "not_touched"
        else:
            rec[arm] = {"in_inventory": r["in_inventory"], "tier": r["tier"], "menu": r["menu"], "delivered": r["delivered"],
                        "lex_total_credit": r["total_credit"], "C": r["cov_admit"], "pool_key": r["pool_key"]}
    named_rows.append(rec)

# ------------------------------------------------------------------ K_A binding check (R23 V3 inventory)
eligible_counts = Counter()
for (arm, qid), rows in obs_index.items():
    if arm == "V3-A":
        eligible_counts[qid] = sum(1 for r in rows.values() if r["in_inventory"] is True)
k_a_binding = {"max_eligible_per_query_R23": max(eligible_counts.values()), "queries_with_eligible_gt_KA": sum(1 for v in eligible_counts.values() if v > K_A),
               "eligible_total_R23": sum(eligible_counts.values())}

# ------------------------------------------------------------------ OFFLINE_ORDERING: pre-structural capture on eligible inventory
def inventory(qid):
    rows = []
    for ext, r in obs_index[("V3-A", qid)].items():
        if r["in_inventory"] is True:
            C = r["cov_admit"]
            tier = 0 if C >= FLOOR32 else 1
            rows.append({"ext": ext, "doc": ext2doc[ext], "lex": r["total_credit"], "C": C, "tier": tier,
                         "grade": grade_of(qid, ext2doc[ext])})
    return rows


ORDERINGS = {
    "V3-0 tiered (tier, lex*C^2)": lambda x: (x["tier"], -(x["lex"] * x["C"] ** 2)),
    "V3-A continuous (lex*(g+(1-g)C^2))": lambda x: (-(x["lex"] * (GAMMA + (1 - GAMMA) * x["C"] ** 2)),),
    "lex only": lambda x: (-x["lex"],),
    "coverage only (C, ties by lex)": lambda x: (-x["C"], -x["lex"]),
    "lex*C (linear)": lambda x: (-(x["lex"] * x["C"]),),
    "lex*C^2 (no tier, no smoothing)": lambda x: (-(x["lex"] * x["C"] ** 2),),
}
capture = {}
for name, key in ORDERINGS.items():
    capture[name] = {}
    for K in (10, 24):
        strong = contextual = g0 = 0
        named_captured = []
        for qid in questions:
            inv = inventory(qid)
            top = sorted(inv, key=key)[:K]
            for x in top:
                if x["grade"] is None:
                    continue
                if x["grade"] >= 2:
                    strong += 1
                elif x["grade"] == 1:
                    contextual += 1
                else:
                    g0 += 1
            for n in NAMED:
                if n[0] == qid:
                    ext = doc2ext[n[1]]
                    if any(x["ext"] == ext for x in top):
                        named_captured.append(f"{qid}/{n[1]}")
        capture[name][f"K{K}"] = {"strong_captured": strong, "contextual_captured": contextual, "grade0_captured": g0,
                                  "named_residuals_captured": named_captured}

# Relevant candidates in the eligible inventory (upper bound on pre-structural capture)
inv_rel = Counter()
for qid in questions:
    for x in inventory(qid):
        if x["grade"] is not None:
            inv_rel[("strong" if x["grade"] >= 2 else ("contextual" if x["grade"] == 1 else "grade0"))] += 1

# ------------------------------------------------------------------ SAME-QUERY COMPETITORS for the four V3-A depth losses
competitors = {}
for qid, doc in [("Q10", "G4V2-DOC-057"), ("Q44", "G4V2-DOC-139"), ("Q51", "G4V2-DOC-009"), ("Q56", "G4V2-DOC-199")]:
    inv = inventory(qid)
    key = ORDERINGS["V3-A continuous (lex*(g+(1-g)C^2))"]
    ranked = sorted(inv, key=key)
    ext = doc2ext[doc]
    pos = next((i + 1 for i, x in enumerate(ranked) if x["ext"] == ext), None)
    top10 = ranked[:10]
    competitors[f"{qid}/{doc}"] = {
        "eligible_inventory_size": len(inv), "V3_A_rank_in_eligible_inventory": pos,
        "target": next(({"lex": x["lex"], "C": x["C"], "tier": x["tier"], "grade": x["grade"],
                         "continuous_score": x["lex"] * (GAMMA + (1 - GAMMA) * x["C"] ** 2)} for x in inv if x["ext"] == ext), None),
        "top10_competitors": [{"doc": x["doc"], "grade": x["grade"], "lex": x["lex"], "C": x["C"], "tier": x["tier"],
                               "continuous_score": x["lex"] * (GAMMA + (1 - GAMMA) * x["C"] ** 2)} for x in top10],
        "top10_grade_counts": dict(Counter(("strong" if x["grade"] and x["grade"] >= 2 else ("contextual" if x["grade"] == 1 else "grade0")) for x in top10)),
    }

# ------------------------------------------------------------------ G-D counterfactual (denominator only, uniform)
# Frozen coverage = sum_matched(q) / raw_tokens (uniform over all groups). Remove OOV groups from the denominator only.
denom_cf = {}
for qid, doc, label in NAMED:
    ext = doc2ext[doc]
    f = frozen_row(qid, ext)
    if f is None:
        continue
    gc = oov_report[qid]["raw_tokens"]
    oov = len(oov_report[qid]["oov_tokens"])
    C = f["cov_admit"]
    sum_q = C * gc
    cf = sum_q / (gc - oov) if gc - oov > 0 else None
    denom_cf[f"{qid}/{doc}"] = {"raw_groups": gc, "oov_groups_reconstructed": oov, "oov_tokens": oov_report[qid]["oov_tokens"],
                                "C_frozen": C, "C_denominator_only_counterfactual": cf,
                                "crosses_floor_f32_counterfactual": (cf is not None and cf >= FLOOR32),
                                "crosses_floor_f32_frozen": C >= FLOOR32}

# Q30/028 boundary: exact value of the coverage as a rational, given recorded Sum_q and group count
q30 = oov_report["Q30"]
f30 = frozen_row("Q30", doc2ext["G4V2-DOC-028"])
boundary = {"raw_groups_Q30": q30["raw_tokens"], "recorded_C_frozen_f32": f30["cov_admit"],
            "floor_f32_value": FLOOR32, "floor_as_real": 0.2,
            "C_times_groups_recorded": f30["cov_admit"] * q30["raw_tokens"],
            "exact_real_value_if_sum_q_integer_over_groups": None}
sum_q_30 = round(f30["cov_admit"] * q30["raw_tokens"])
boundary["sum_q_rounded"] = sum_q_30
boundary["exact_rational_sum_over_groups"] = f"{sum_q_30}/{q30['raw_tokens']}"
boundary["exact_rational_value"] = sum_q_30 / q30["raw_tokens"]
boundary["exact_rational_ge_real_0_2"] = sum_q_30 / q30["raw_tokens"] >= 0.2
boundary["exact_rational_ge_f32_floor"] = sum_q_30 / q30["raw_tokens"] >= FLOOR32

# f32 boundary across all frozen floor-misses in R23 (how many Tier-1 decisions differ between f32 and exact-real comparison)
boundary_flips = []
for qid, rows in ((q, frozen[q]["ledger"]) for q in frozen):
    for r in (rows or []):
        C = r[1]
        if 0.19999 < C < 0.20001 or C == 0.2:
            boundary_flips.append({"query_id": qid, "ext": r[0], "doc": ext2doc[r[0]], "C_f32": C,
                                   "ge_f32_floor": C >= FLOOR32, "ge_real_0_2": C >= 0.2})

# Offline relevance oracle: ceiling of pre-structural capture on the recorded inventory (diagnostic only)
oracle = {}
for K in (10, 24):
    st = ct = 0
    for qid in questions:
        inv = inventory(qid)
        rel = sorted([x for x in inv if x["grade"] is not None and x["grade"] >= 1], key=lambda x: -x["grade"])
        top = rel[:K]
        st += sum(1 for x in top if x["grade"] >= 2)
        ct += sum(1 for x in top if x["grade"] == 1)
    oracle[f"K{K}"] = {"strong_capturable_ceiling": st, "contextual_capturable_ceiling": ct}
print("ORACLE", oracle)

out = {
    "schema": "genesis.v4_02g.residual_geometry_ledger/v1",
    "labels": {"MEASURED": "recorded value", "DERIVED": "arithmetic on recorded values", "RECONSTRUCTED": "tokenization by engine rule",
               "OFFLINE_ORDERING": "pre-structural capture on recorded eligible inventory; not runtime selection"},
    "constants": {"coverage_floor_source": 0.2, "coverage_floor_f32": FLOOR32, "gamma": GAMMA, "theta_df": THETA_DF,
                  "min_visible_coverage_tier2_v02": MIN_VIS, "slot_cap_v02": SLOT_CAP, "n_docs": N_DOCS, "candidate_limit_K_A": K_A},
    "k_a_binding_check": k_a_binding,
    "eligible_inventory_relevance_R23": dict(inv_rel),
    "named_residual_cases": named_rows,
    "oov_reconstruction": oov_report,
    "denominator_counterfactual": denom_cf,
    "q30_028_boundary": boundary,
    "f32_floor_boundary_candidates_R23": boundary_flips,
    "offline_ordering_capture": capture,
    "offline_relevance_oracle_ceiling": oracle,
    "v3a_depth_loss_competitors": competitors,
}
(HERE / "V4_02G_GEOMETRY_RAW_V01.json").write_text(json.dumps(out, indent=1, default=str), encoding="utf-8", newline="\n")
print("K_A", k_a_binding)
print("eligible inventory relevance R23", dict(inv_rel))
print("Q30 boundary", json.dumps(boundary, indent=1))
for k, v in capture.items():
    print(k, json.dumps(v))

print("competitors", json.dumps({k: {kk: vv for kk, vv in v.items() if kk != 'top10_competitors'} for k, v in competitors.items()}, indent=1))
