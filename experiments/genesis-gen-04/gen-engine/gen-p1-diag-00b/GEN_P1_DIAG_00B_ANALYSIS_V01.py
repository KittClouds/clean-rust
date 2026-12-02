"""GEN-P1-DIAG-00B offline analysis. Stdlib only. Reads the P1B observation export and the frozen
relevance judgments. Relevance is joined here, after replay; it is not read by the replay.

Coordinates (per touched candidate, per query, per window W in {32, 64, 128}; primary W = 64):
  L1  maximum local weighted coverage: max over single-field windows of the summed winning credit of
      distinct query groups with an occurrence in the window, divided by the query's frozen coverage
      denominator D_q (implied by the engine: D_q = sum(group credit) / cov_admit, see check below).
  L2  local concentration: max window matched mass / whole-document matched mass (undefined if 0).
  L3  minimum covering span: shortest single-field interval containing every matched group; unavailable
      if no single field contains all matched groups.
  L4  anchor configuration of the highest-L1 window (groups, kinds, credits, segments); ties resolved by
      smallest field, then smallest left position.
Coordinates are diagnostic observations only. They never feed retrieval.
"""
import csv
import hashlib
import json
import math
import random
import statistics
from collections import defaultdict
from pathlib import Path

HERE = Path(__file__).resolve().parent
RAW = HERE / "raw"
G0_LEDGER = HERE.parent / "gate4-v02" / "results" / "G0_ADMISSION_LEDGER_R23.json"
S01_QREL = HERE.parents[2] / "neon-standalone" / "instrument" / "s01_exhaustive_qrels_frozen.json"
R23_QREL = HERE.parent / "gate4-v02" / "judgments_v02" / "FINAL_QRELS_R23.json"
WINDOWS = (32, 64, 128)
PRIMARY = 64
BOOT = 10000
SEED = 20261201
ARMS = ["GEN-ACQ-v02", "V3-0", "V3-A", "V3-AB"]
POPS = ["S01", "R23"]
SIX = [("Q05", "G4V2-DOC-027"), ("Q10", "G4V2-DOC-057"), ("Q30", "G4V2-DOC-027"),
       ("Q51", "G4V2-DOC-009"), ("Q55", "G4V2-DOC-037"), ("Q56", "G4V2-DOC-199")]
NO_KIND = 9


def sha(p):
    return hashlib.sha256(Path(p).read_bytes()).hexdigest()


def load_qrels(pop):
    grades = defaultdict(dict)
    if pop == "S01":
        for j in json.loads(S01_QREL.read_text(encoding="utf-8"))["judgments"]:
            grades[j["query_id"]][int(j["doc_id"].split("-")[1]) - 1] = j["grade"]
    else:
        for r in json.loads(R23_QREL.read_text(encoding="utf-8"))["qrels"]:
            grades[r["query_id"]][int(r["doc_id"].split("-")[-1]) - 1] = r["grade"]
    return grades


def load_arm(pop, arm):
    base = RAW / f"P1B_{pop}_{arm}"
    j = json.loads((base.parent / (base.name + ".json")).read_text(encoding="utf-8"))
    groups = defaultdict(list)  # (q, ext) -> [(g, kind, term, score)]
    with open(base.parent / (base.name + "_GROUPS.csv"), encoding="utf-8") as f:
        for r in csv.DictReader(f):
            if int(r["kind"]) != NO_KIND:
                groups[(r["query_id"], int(r["ext_id"]))].append((int(r["group"]), int(r["kind"]), int(r["term_id"]), float(r["score"])))
    occ = defaultdict(list)  # (q, ext, g) -> [(field, seg, pos)]
    with open(base.parent / (base.name + "_POS.csv"), encoding="utf-8") as f:
        for r in csv.DictReader(f):
            occ[(r["query_id"], int(r["ext_id"]), int(r["group"]))].append((int(r["field"]), int(r["seg"]), int(r["pos"])))
    doclen = {}
    with open(base.parent / (base.name + "_DOCS.csv"), encoding="utf-8") as f:
        for r in csv.DictReader(f):
            doclen[(r["query_id"], int(r["ext_id"]))] = int(r["token_count"])
    return j, groups, occ, doclen


def window_max(occ_list_by_group, groups_scores, W):
    """Max over single-field windows [x, x+W-1] of summed credit of distinct groups present.
    Returns (best_mass, best_field, best_left, members) with deterministic tie-breaks."""
    best = (-1.0, None, None, ())
    fields = sorted({f for lst in occ_list_by_group.values() for (f, _, _) in lst})
    for f in fields:
        events = sorted((p, g) for g, lst in occ_list_by_group.items() for (ff, _, p) in lst if ff == f)
        for x, _ in sorted({(p, g) for p, g in events}):
            members = sorted({g for p, g in events if x <= p <= x + W - 1})
            mass = sum(groups_scores[g] for g in members)
            if mass > best[0] + 1e-12:
                best = (mass, f, x, tuple(members))
    return best


def coordinates(gs, occ, q, ext):
    """gs: list of (g, kind, term, score); occ keyed (q, ext, g). Returns dict of coordinates."""
    scores = {g: s for g, _, _, s in gs}
    total = sum(scores.values())
    by_group = {g: occ.get((q, ext, g), []) for g in scores}
    out = {"total_credit": total, "matched_groups": len(scores)}
    for W in WINDOWS:
        mass, f, x, members = window_max({g: l for g, l in by_group.items() if l}, scores, W)
        out[f"local_credit_{W}"] = mass if mass >= 0 else 0.0
        out[f"local_members_{W}"] = list(members)
        out[f"local_field_{W}"] = f
        out[f"local_left_{W}"] = x
        out[f"L2_{W}"] = (mass / total) if total > 0 else None
    # L3: minimum covering span within one field containing every matched group
    best_span = None
    if scores:
        for f in sorted({ff for g in scores for (ff, _, _) in by_group[g]}):
            per = {g: sorted(p for (ff, _, p) in by_group[g] if ff == f) for g in scores}
            if any(len(v) == 0 for v in per.values()):
                continue
            ev = sorted((p, g) for g, lst in per.items() for p in lst)
            need, have, lo, bestf = len(scores), defaultdict(int), 0, None
            covered = 0
            for hi in range(len(ev)):
                p_hi, g_hi = ev[hi]
                have[g_hi] += 1
                if have[g_hi] == 1:
                    covered += 1
                while covered == need:
                    span = p_hi - ev[lo][0] + 1
                    if bestf is None or span < bestf:
                        bestf = span
                    p_lo, g_lo = ev[lo]
                    have[g_lo] -= 1
                    if have[g_lo] == 0:
                        covered -= 1
                    lo += 1
            if bestf is not None and (best_span is None or bestf < best_span):
                best_span = bestf
    out["L3"] = best_span
    # L4: anchor configuration of the best 64-token window
    W = PRIMARY
    anchor = []
    for g in out[f"local_members_{W}"]:
        kind = [k for gg, k, _, _ in gs if gg == g][0]
        anchor.append({"group": g, "kind": kind, "credit": scores[g],
                       "segments": sorted({s for (_, s, p) in by_group[g] if out[f"local_field_{W}"] is not None and p >= out[f"local_left_{W}"] and p <= out[f"local_left_{W}"] + W - 1})})
    out["L4_anchor"] = anchor
    return out


def backfill_eligible(r, cfg, n_docs):
    """G0 Tier-2 eligibility (floor-missed, positive coverage, df gate, visible-coverage quality gate)."""
    if r["tier_ledger"] in (0, None) or r["cov_admit"] is None:
        return False
    if not (0 < r["cov_admit"] < cfg["coverage_floor"]):
        return False
    if r["min_winner_df"] is None or r["min_winner_df"] == 4294967295:
        return False
    if r["min_winner_df"] / n_docs > cfg["tier2_theta_df"]:
        return False
    if cfg.get("tier2_min_visible_coverage") is not None and r["cov_visible"] < cfg["tier2_min_visible_coverage"]:
        return False
    return True


def main():
    g0 = json.loads(G0_LEDGER.read_text(encoding="utf-8"))
    cfg = g0["profiles"]["GEN-ACQ v02"]["engine_config"]
    denom_report = {}
    obs_all = []
    results = {"primary_window": PRIMARY, "windows": list(WINDOWS), "populations": {}}
    shadow = {"population": {}}
    inputs = {"g0_ledger_sha256": sha(G0_LEDGER), "s01_qrels_sha256": sha(S01_QREL), "r23_qrels_sha256": sha(R23_QREL)}

    for pop in POPS:
        grades = load_qrels(pop)
        n_docs = 150 if pop == "S01" else 200
        for arm in ARMS:
            j, groups, occ, doclen = load_arm(pop, arm)
            is_v3 = arm.startswith("V3")
            rows_out = []
            implied = []
            for q in j["queries"]:
                if "refusal" in q:
                    continue
                qid = q["query_id"]
                tiers = {x[0]: x[2] for x in q["candidate_tiers"]}
                cov = {x[0]: x[1] for x in q["touched"]}
                led = {r[0]: r for r in q["ledger"]} if q.get("ledger") else {}
                inv = set(q["v3_inventory"]) if q.get("v3_inventory") is not None else None
                sel = set(q["v3_selected"]) if q.get("v3_selected") is not None else None
                menu, deliv = set(q["menu"]), set(q["delivered"])
                for ext in cov:
                    gs = groups.get((qid, ext), [])
                    c = coordinates(gs, occ, qid, ext)
                    cv = cov[ext]
                    if cv and c["total_credit"] > 0:
                        implied.append((qid, ext, c["total_credit"] / cv))
                    c_row = {"population": pop, "arm": arm, "query_id": qid, "ext_id": ext,
                             "grade": grades[qid].get(ext, 0), "cov_admit": cv,
                             "doc_token_count": doclen.get((qid, ext)),
                             "tier": tiers.get(ext), "in_inventory": (ext in inv) if inv is not None else None,
                             "selected": (ext in sel) if sel is not None else None,
                             "menu": ext in menu, "delivered": ext in deliv,
                             "pool_key": led[ext][7] if ext in led else None,
                             "tier_ledger": led[ext][6] if ext in led else None,
                             "min_winner_df": led[ext][4] if ext in led else None,
                             "matched_groups_ledger": led[ext][5] if ext in led else None,
                             "cov_visible": led[ext][3] if ext in led else None,
                             "cov_uniform": led[ext][2] if ext in led else None}
                    c_row.update({k: v for k, v in c.items() if k != "L4_anchor"})
                    c_row["L4_anchor"] = c["L4_anchor"]
                    rows_out.append(c_row)
            # Denominator check: implied D_q = total credit / cov_admit should be constant within a query.
            spread = defaultdict(list)
            for qid, ext, d in implied:
                spread[qid].append(d)
            rel = [(max(v) - min(v)) / statistics.median(v) for v in spread.values() if len(v) > 1 and statistics.median(v) > 0]
            denom_report[f"{pop}|{arm}"] = {"queries_with_implied_D": len(spread),
                                           "median_relative_spread_within_query": statistics.median(rel) if rel else None,
                                           "max_relative_spread_within_query": max(rel) if rel else None}
            obs_all.extend(rows_out)
            results["populations"].setdefault(pop, {})[arm] = {"candidates": len(rows_out)}
            print(pop, arm, denom_report[f"{pop}|{arm}"])

    # ---- Measurements --------------------------------------------------------------------------
    def rel(row, thr):
        return row["grade"] >= thr

    def concord(a, b):
        return 1.0 if a > b else (0.0 if a < b else 0.5)

    tests = {}
    for pop in POPS:
        for arm in ARMS:
            rows = [r for r in obs_all if r["population"] == pop and r["arm"] == arm]
            byq = defaultdict(list)
            for r in rows:
                byq[r["query_id"]].append(r)
            for thr in (1, 2):
                key = f"{pop}|{arm}|grade>={thr}"
                # Test A: eligible-but-excluded relevant witnesses vs admitted competitors (same query).
                if arm == "GEN-ACQ-v02":
                    excluded = lambda r: r["_eligible_not_admitted"]
                    competitors = lambda r: r["tier"] == 1
                else:
                    excluded = lambda r: r["in_inventory"] is True and r["tier"] is None
                    competitors = lambda r: r["tier"] is not None and r["tier"] != 255
                fav = unf = tie = 0
                qrates = []
                for qid, lst in byq.items():
                    for r in lst:
                        r["_eligible_not_admitted"] = (arm == "GEN-ACQ-v02") and backfill_eligible(r, cfg, n_docs) and r["tier"] is None
                    if arm != "GEN-ACQ-v02":
                        for r in lst:
                            r["_eligible_not_admitted"] = r["in_inventory"] is True and r["tier"] is None
                    comp = [r for r in lst if competitors(r)]
                    wit = [r for r in lst if rel(r, thr) and excluded(r)]
                    qf = qu = qt = 0
                    for w in wit:
                        for c in comp:
                            a, b = w[f"local_credit_{PRIMARY}"], c[f"local_credit_{PRIMARY}"]
                            if a > b + 1e-12:
                                qf += 1
                            elif a < b - 1e-12:
                                qu += 1
                            else:
                                qt += 1
                    fav += qf; unf += qu; tie += qt
                    if qf + qu + qt:
                        qrates.append(qf / (qf + qu + qt))
                tot = fav + unf + tie
                tests.setdefault("A", {})[key] = {
                    "pairs": tot, "favorable_reversals": fav, "unfavorable": unf, "exact_ties": tie,
                    "pooled_favorable_rate": (fav / tot) if tot else None,
                    "queries_with_pairs": len(qrates),
                    "query_level_mean_favorable_rate": (sum(qrates) / len(qrates)) if qrates else None,
                    "coordinate": f"local_credit_{PRIMARY} (L1 numerator)",
                    "note": "Competitors are the admitted candidates of the same query; witnesses are eligible-but-excluded relevant candidates. Undefined where no witness exists."}
                # Test C: preservation controls, delivered strong witnesses versus admitted non-relevant candidates
                thr_rows = []
                wins = losses = ties = 0
                for qid, lst in byq.items():
                    adm = [r for r in lst if r["tier"] is not None and r["tier"] != 255]
                    ok = [r for r in adm if rel(r, thr) and r["delivered"]]
                    nonrel = [r for r in adm if r["grade"] == 0]
                    for w in ok:
                        for c in nonrel:
                            a, b = w[f"local_credit_{PRIMARY}"], c[f"local_credit_{PRIMARY}"]
                            if b > a + 1e-12:
                                losses += 1  # non-relevant outranks a successful witness locally: threat
                            elif b < a - 1e-12:
                                wins += 1
                            else:
                                ties += 1
                tot = wins + losses + ties
                tests.setdefault("C", {})[key] = {"pairs": tot, "witness_higher_local": wins, "nonrelevant_higher_local_threat": losses,
                                                  "ties": ties, "threat_rate": (losses / tot) if tot else None}
                # Test B: concordance of coordinates, relevant versus non-relevant touched candidates, by stratum
                feats = {"L1_64": f"local_credit_{PRIMARY}", "L2_64": "L2_64", "cov_admit": "cov_admit",
                         "matched_groups": "matched_groups", "neg_doc_length": None}
                conc = {}
                for name, col in feats.items():
                    num = den = 0.0
                    for qid, lst in byq.items():
                        pos = [r for r in lst if rel(r, thr)]
                        neg = [r for r in lst if r["grade"] == 0]
                        for p in pos:
                            for n in neg:
                                vp = p[col] if col else -p["doc_token_count"]
                                vn = n[col] if col else -n["doc_token_count"]
                                if vp is None or vn is None:
                                    continue
                                den += 1
                                num += concord(vp, vn)
                    conc[name] = {"pairs": int(den), "concordance": (num / den) if den else None}
                tests.setdefault("B", {})[key] = conc
                # Test B2: L1 concordance within coverage terciles and matched-group strata (pooled over queries)
                cov_vals = sorted(r["cov_admit"] for r in rows)
                t1, t2 = cov_vals[len(cov_vals)//3], cov_vals[2*len(cov_vals)//3]
                strat = defaultdict(lambda: [0.0, 0.0])
                for qid, lst in byq.items():
                    pos = [r for r in lst if rel(r, thr)]
                    neg = [r for r in lst if r["grade"] == 0]
                    for p_ in pos:
                        for n_ in neg:
                            band = "low" if p_["cov_admit"] < t1 else ("mid" if p_["cov_admit"] < t2 else "high")
                            strat[("cov_tercile", band)][1] += 1
                            strat[("cov_tercile", band)][0] += concord(p_[f"local_credit_{PRIMARY}"], n_[f"local_credit_{PRIMARY}"])
                            mgb = str(min(p_["matched_groups"], 3))
                            strat[("matched_groups", mgb)][1] += 1
                            strat[("matched_groups", mgb)][0] += concord(p_[f"local_credit_{PRIMARY}"], n_[f"local_credit_{PRIMARY}"])
                # Test B3: matched-coverage pairs (|cov_p - cov_n| <= 0.01): L1 concordance where coverage is held level
                m_num = m_den = 0.0
                m2_num = m2_den = 0.0
                for qid, lst in byq.items():
                    pos = [r for r in lst if rel(r, thr)]
                    neg = [r for r in lst if r["grade"] == 0]
                    for p_ in pos:
                        for n_ in neg:
                            if abs(p_["cov_admit"] - n_["cov_admit"]) <= 0.01:
                                m_den += 1
                                m_num += concord(p_[f"local_credit_{PRIMARY}"], n_[f"local_credit_{PRIMARY}"])
                                if p_["L2_64"] is not None and n_["L2_64"] is not None:
                                    m2_den += 1
                                    m2_num += concord(p_["L2_64"], n_["L2_64"])
                sens = {}
                for W_ in WINDOWS:
                    n_ = d_ = 0.0
                    for qid, lst in byq.items():
                        pos = [r for r in lst if rel(r, thr)]
                        neg = [r for r in lst if r["grade"] == 0]
                        for p_ in pos:
                            for q_ in neg:
                                if abs(p_["cov_admit"] - q_["cov_admit"]) <= 0.01:
                                    d_ += 1
                                    n_ += concord(p_[f"local_credit_{W_}"], q_[f"local_credit_{W_}"])
                    sens[f"L1_{W_}_concordance"] = (n_ / d_) if d_ else None
                    sens[f"L1_{W_}_pairs"] = int(d_)
                tests.setdefault("B3", {})[key] = {"coverage_matched_pairs": int(m_den),
                                                   "L1_64_concordance": (m_num / m_den) if m_den else None,
                                                   "L2_64_concordance": (m2_num / m2_den) if m2_den else None,
                                                   "window_sensitivity": sens,
                                                   "rule": "pairs with absolute coverage difference <= 0.01 within a query"}
                tests.setdefault("B2", {})[key] = {f"{a}:{b}": {"pairs": int(v[1]), "concordance": (v[0]/v[1]) if v[1] else None} for (a, b), v in sorted(strat.items())}
                # Test D (GEN-ACQ v02 only): shadow tier-2 ordering by L1 with identical gates and capacity
                if arm == "GEN-ACQ-v02":
                    sixmem = {}
                    sh = {"strong_recovered": 0, "strong_displaced": 0, "nonrelevant_admissions_actual": 0,
                          "nonrelevant_admissions_shadow": 0, "regressions": 0, "unchanged": 0, "queries": 0,
                          "capacity_invariant_violations": 0}
                    for qid, lst in byq.items():
                        k1 = sum(1 for r in lst if r["cov_admit"] >= cfg["coverage_floor"])
                        bound = min(cfg["tier2_slot_cap"], max(24, cfg["tier2_k_target_min"]))
                        slots = max(0, bound - k1)
                        E = [r for r in lst if backfill_eligible(r, cfg, n_docs)]
                        actual = [r for r in lst if r["tier"] == 1]
                        if len(actual) != min(slots, len(E)):
                            sh["capacity_invariant_violations"] += 1
                            sh.setdefault("violation_detail", []).append(
                                {"query_id": qid, "k1": k1, "bound": bound, "slots": slots,
                                 "eligible_E": len(E), "actual_tier2": len(actual)})
                        shadow_sel = sorted(E, key=lambda r: (-r[f"local_credit_{PRIMARY}"], -(r["pool_key"] or 0.0), r["ext_id"]))[:slots]
                        A = {r["ext_id"] for r in actual}
                        S = {r["ext_id"] for r in shadow_sel}
                        for qn_, dn_ in SIX:
                            if qn_ == qid:
                                e_ = int(dn_.split("-")[-1]) - 1
                                sixmem[f"{qn_}|{dn_}"] = {"in_actual_admission": e_ in A, "in_shadow_admission": e_ in S}
                        rel_strong = {r["ext_id"] for r in lst if rel(r, thr)}
                        rec = len((S - A) & rel_strong)
                        dis = len((A - S) & rel_strong)
                        sh["strong_recovered"] += rec
                        sh["strong_displaced"] += dis
                        by_ext = {r["ext_id"]: r for r in lst}
                        sh["nonrelevant_admissions_actual"] += sum(1 for x in A if not rel(by_ext[x], thr))
                        sh["nonrelevant_admissions_shadow"] += sum(1 for x in S if not rel(by_ext[x], thr))
                        sh["queries"] += 1
                        if rec - dis < 0:
                            sh["regressions"] += 1
                        if rec == 0 and dis == 0 and S == A:
                            sh["unchanged"] += 1
                    sh["net_change_strong"] = sh["strong_recovered"] - sh["strong_displaced"]
                    named = {}
                    for qn, dn in SIX:
                        ext = int(dn.split("-")[-1]) - 1
                        lst = byq.get(qn, [])
                        recs = {r["ext_id"]: r for r in lst}
                        if ext in recs:
                            named[f"{qn}|{dn}"] = {"grade": recs[ext]["grade"], "tier_actual": recs[ext]["tier"],
                                                   "eligible": backfill_eligible(recs[ext], cfg, n_docs),
                                                   "admitted_actual": recs[ext]["tier"] == 1}
                    for kk, vv in sixmem.items():
                        named.setdefault(kk, {}).update(vv)
                    sh["six_named_failures_status"] = named
                    shadow["population"][f"{pop}|grade>={thr}"] = sh

    results["tests"] = tests
    results["denominator_check"] = denom_report
    results["inputs_sha256"] = inputs
    results["observations_total"] = len(obs_all)
    out_dir = HERE
    (out_dir / "GEN_P1_DIAG_00B_OBSERVATION_LEDGER_V01.json").write_text(
        json.dumps({"schema": "genesis.p1b.observation_ledger/v1", "rows": obs_all}, ensure_ascii=False), encoding="utf-8")
    (out_dir / "GEN_P1_DIAG_00B_LOCALITY_RESULTS_V01.json").write_text(json.dumps(results, indent=1, ensure_ascii=False), encoding="utf-8")
    (out_dir / "GEN_P1_DIAG_00B_SHADOW_SELECTION_V01.json").write_text(json.dumps(shadow, indent=1, ensure_ascii=False), encoding="utf-8")
    print(json.dumps({"observations": len(obs_all), "shadow": shadow["population"]}, indent=1))


if __name__ == "__main__":
    main()
