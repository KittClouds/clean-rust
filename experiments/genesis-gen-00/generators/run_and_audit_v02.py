"""GEN-00 Calibration v02 — Full Orchestrator, Leakage Auditor, Statistical Battery, and v01->v02 Comparator.

Strictly append-only relative to v01 (verifies v01 hashes unchanged).
Executes ONLY exposed/diagnostic DEV & calibration packets; ZERO OPT-DEV / OPT-GEN / sealed contact.
"""

from collections import Counter, defaultdict
from datetime import datetime, timezone
import hashlib
import json
import math
from pathlib import Path
import shutil
import subprocess
import sys

sys.dont_write_bytecode = True
import numpy as np

from audit_leakage_and_stats import blake3_bytes, holm_bonferroni, mcnemar_exact_p, sha256_file, tokenize_qps

ROOT = Path(r"C:\code land\clean-rust\experiments\genesis-gen-00")
GEN_DIR = ROOT / "generators"
DATA_DIR = ROOT / "data"
RES_DIR = ROOT / "results"
PRESERVE_DIR = Path(r"D:\kammi-preservation\genesis-gen-00")
ATLAS_EXE = Path(r"D:\cargo-targets\phoenix-contextual-retrieval-00-probe\release\gen_00_atlas.exe")

V01_REPORT_SHA256 = "3e3007c6eb639c7f5eab9ecb23edb33e12943e0aea60730d04509fbe0ea123ae"
V01_MANIFEST_SHA256 = "adc8f5a543cca8966c76047c8e9f8cfb7ee5784349a37242db18376a74bca8c5"


def roc_auc_pos_neg(pos_scores: list[float], neg_scores: list[float]) -> float:
    if not pos_scores or not neg_scores:
        return 0.5
    wins = 0.0
    for ps in pos_scores:
        for ns in neg_scores:
            if ps > ns:
                wins += 1.0
            elif ps == ns:
                wins += 0.5
    return wins / (len(pos_scores) * len(neg_scores))


def summarize_scores(xs: list[float]) -> dict:
    if not xs:
        return {"n": 0, "mean": 0.0, "min": 0.0, "p50": 0.0, "p95": 0.0, "max": 0.0, "frac_zero": 0.0}
    arr = np.sort(np.array(xs, dtype=float))
    return {
        "n": len(xs),
        "mean": float(np.mean(arr)),
        "min": float(arr[0]),
        "p50": float(np.quantile(arr, 0.50)),
        "p95": float(np.quantile(arr, 0.95)),
        "max": float(arr[-1]),
        "frac_zero": float(np.mean(arr == 0.0)),
    }


def generate_all_v2_packets():
    for script in ("gen_tier1_v02_sentinels.py", "gen_tier1_v02_primary.py", "gen_tier1_v02_independent_ge.py"):
        cp = subprocess.run([sys.executable, str(GEN_DIR / script)], capture_output=True, text=True, check=True)
        print(cp.stdout.strip(), flush=True)


def verify_and_audit_v2_packets():
    packet_specs = [
        ("ordinary_dev_v02", DATA_DIR / "gen00-t1-ordinary-dev-v02.json", True),
        ("transfer_dev_v02", DATA_DIR / "gen00-t1-transfer-dev-v02.json", True),
        ("diagnostic_ge_v02", DATA_DIR / "gen00-t1-diagnostic-ge-v02.json", True),
        ("diag_unobservable_v02", DATA_DIR / "gen00-t1-diag-unobservable-v02.json", False),
        ("sentinels_v02", DATA_DIR / "gen00-t1-sentinels-v02.json", False),
    ]
    loaded = {}
    fams_by_split = {}
    q_exact_seen = {}
    q_norm_seen = {}
    documented_inv_norm_pairs = []
    q5grams_by_split = defaultdict(set)
    p5grams_by_split = defaultdict(set)

    def ngrams5(txt: str):
        ts = tokenize_qps(txt)
        return {tuple(ts[i : i + 5]) for i in range(max(0, len(ts) - 4))}

    for label, path, is_observable_gen in packet_specs:
        pkt = json.loads(path.read_text(encoding="utf-8"))
        loaded[label] = (path, pkt)
        pass_map = {p["id"]: p for p in pkt["passages"]}
        fams = set()
        for ps in pkt["passages"]:
            p5grams_by_split[label] |= ngrams5(ps["title"] + " " + ps["text"])
        for q in pkt["queries"]:
            fams.add(q["family_id"])
            q5grams_by_split[label] |= ngrams5(q["text"])
            # C4 Exact & normalized duplicate check across ALL splits
            q_ex = q["text"].strip()
            q_norm = " ".join(tokenize_qps(q["text"]))
            assert q_ex not in q_exact_seen, f"Exact duplicate query text `{q_ex}` between {q_exact_seen[q_ex]} and {label}:{q['query_id']}"
            q_exact_seen[q_ex] = f"{label}:{q['query_id']}"
            if q_norm in q_norm_seen:
                prev_lbl, prev_qid, prev_pair = q_norm_seen[q_norm]
                if q.get("pair_group_id") and q.get("pair_group_id") == prev_pair and q.get("intended_property") == "INVARIANCE":
                    documented_inv_norm_pairs.append({"pair_group_id": prev_pair, "q1": prev_qid, "q2": q["query_id"], "norm": q_norm})
                else:
                    raise AssertionError(f"Normalized duplicate query `{q_norm}` between {prev_lbl}:{prev_qid} and {label}:{q['query_id']}")
            else:
                q_norm_seen[q_norm] = (label, q["query_id"], q.get("pair_group_id"))

            if not q.get("outcome_insufficient"):
                assert len(q["witness_alternatives"]) >= 1, f"Empty alts on sufficient query {q['query_id']}"
                # Verify C1 physical feasibility for all observable generalization suites
                if is_observable_gen:
                    any_fit = False
                    for alt in q["witness_alternatives"]:
                        pids = {w["passage_id"] for w in alt}
                        tot_b = sum(len(pass_map[pid]["text"].encode("utf-8")) for pid in pids) + sum(
                            pass_map[w["passage_id"]]["attachment_bytes"] for w in alt if w.get("requires_attachment")
                        )
                        tot_t = sum(len(tokenize_qps(pass_map[pid]["title"])) + len(tokenize_qps(pass_map[pid]["text"])) for pid in pids)
                        if len(pids) <= pkt["item_budget"] and tot_b <= pkt["byte_budget"] and tot_t <= pkt["token_budget"]:
                            any_fit = True
                    assert any_fit, f"C1 violation: observable gen query {q['query_id']} exceeds budget!"
        fams_by_split[label] = fams

    # Assert complete family disjointness across all 5 splits
    labels = [s[0] for s in packet_specs]
    for i in range(len(labels)):
        for j in range(i + 1, len(labels)):
            assert fams_by_split[labels[i]].isdisjoint(fams_by_split[labels[j]]), f"Family overlap {labels[i]} vs {labels[j]}"

    # Cross-partition 5-gram query & passage overlap audit (C4)
    q_overlaps = {}
    p_overlaps = {}
    for i in range(len(labels)):
        for j in range(i + 1, len(labels)):
            li, lj = labels[i], labels[j]
            qo = q5grams_by_split[li] & q5grams_by_split[lj]
            po = p5grams_by_split[li] & p5grams_by_split[lj]
            assert len(qo) == 0, f"Cross-partition 5-gram query overlap {li}<->{lj}: {list(qo)[:5]}"
            q_overlaps[f"{li}__{lj}"] = len(qo)
            p_overlaps[f"{li}__{lj}"] = {
                "count": len(po),
                "sample": [" ".join(x) for x in sorted(po)[:5]],
            }
            assert len(po) == 0, f"Unexpected cross-partition 5-gram passage overlap {li}<->{lj}: {list(po)[:5]}"

    # Stratified review sample across all observable + diag splits (>= 2/fam)
    sample = []
    for lbl in ("ordinary_dev_v02", "transfer_dev_v02", "diagnostic_ge_v02", "diag_unobservable_v02"):
        by_f = defaultdict(list)
        for q in loaded[lbl][1]["queries"]:
            by_f[q["family_id"]].append({"split": lbl, "query_id": q["query_id"], "axis": q["axis"], "novelty_tier": q["novelty_tier"], "text": q["text"]})
        for fid in sorted(by_f):
            sample.extend(by_f[fid][:2])
    (RES_DIR / "tier1_v02_stratified_review_sample.json").write_text(
        json.dumps({"n_sampled": len(sample), "min_per_family": 2, "items": sample}, indent=2),
        encoding="utf-8",
    )

    # C8 Tier 2 G-F Parallel Blinded Adjudication Pack (`6` families x `10` queries = `60` slots, zero fabricated labels!)
    tier2_families = [
        ("gf_fam_01_lex_surface", "G1", "Natural lexical surface variation, acronyms, and compound terminology"),
        ("gf_fam_02_relational", "G2", "Natural role/subject-object relations and negation scope"),
        ("gf_fam_03_multi_hop", "G3", "Multi-section composition across external technical prose"),
        ("gf_fam_04_homograph", "G4", "Cross-domain natural homograph disambiguation"),
        ("gf_fam_05_noisy_long", "G5", "Long multi-section realistic specification under 1,500-tok budget"),
        ("gf_fam_06_temporal_insuff", "G6", "Superseded errata vs current guidance + insufficient controls"),
    ]
    gf_rows = []
    for fid, ax, desc in tier2_families:
        for qi in range(10):
            gf_rows.append({
                "slot_id": f"{fid}_q{qi:02d}",
                "family_id": fid,
                "axis_focus": ax,
                "focus_description": desc,
                "doc_id": None,
                "source_url_or_ref": None,
                "query_text": None,
                "pooled_candidate_hashes_blinded": [],
                "annotator_a_spans": None,
                "annotator_b_spans": None,
                "adjudicator_final_spans": None,
                "grade_0_1_2": None,
                "outcome_insufficient": None,
                "ambiguous_flag": None,
            })
    tier2_pack = {
        "schema": "genesis_gen.tier2_gf_adjudication_pack/v2",
        "status": "PENDING_BLINDED_HUMAN_ADJUDICATION",
        "prospective_qual_isolation_note": "Strictly separated from future PROSPECTIVE_QUAL_FROZEN; zero fabricated labels; zero proxy labels; zero clean-rust/fob01/BEIR/H1/WITNESS material.",
        "guide_path": str(ROOT / "GEN_00_TIER2_GF_ADJUDICATION_GUIDE.md"),
        "planned_families": 6,
        "planned_queries": 60,
        "inter_annotator_metrics": {"cohens_kappa": None, "mean_span_iou": None, "status": "AWAITING_HUMAN_ANNOTATORS"},
        "slots": gf_rows,
    }
    (RES_DIR / "tier2_gf_adjudication_pack_v02.json").write_text(json.dumps(tier2_pack, indent=2), encoding="utf-8")

    leakage_report = {
        "schema": "genesis_gen.v02_leakage_audit/v1",
        "exact_duplicate_queries": 0,
        "unexpected_normalized_duplicate_queries": 0,
        "documented_invariance_norm_pair_count": len(documented_inv_norm_pairs),
        "documented_invariance_norm_pairs_sample": documented_inv_norm_pairs[:6],
        "family_overlap_pairs": 0,
        "cross_partition_query_5gram_overlaps": q_overlaps,
        "cross_partition_passage_5gram_overlaps": p_overlaps,
        "documented_boilerplate_exceptions": [],
        "observable_physical_budget_feasibility_pct": 100.0,
        "split_counts": {k: {"families": len(fams_by_split[k]), "queries": len(loaded[k][1]["queries"]), "passages": len(loaded[k][1]["passages"])} for k in labels},
    }
    (RES_DIR / "gen00_v02_leakage_audit.json").write_text(json.dumps(leakage_report, indent=2), encoding="utf-8")
    print("LEAKAGE_AUDIT_OK", json.dumps(leakage_report["split_counts"]))
    return loaded, leakage_report


def write_allowlist_v2(loaded):
    entries = []
    for label, (p, pkt) in loaded.items():
        b3 = blake3_bytes(p.read_bytes())
        entries.append({
            "packet_id": pkt["packet_id"],
            "split_label": label,
            "path": str(p),
            "bytes": p.stat().st_size,
            "sha256": sha256_file(p),
            "blake3": b3,
            "exposure_status": pkt["exposure_status"],
        })
    allow_p = DATA_DIR / "packet_allowlist_v02.json"
    allow_p.write_text(json.dumps({"schema": "genesis_gen.allowlist/v2", "packets": entries}, indent=2), encoding="utf-8")
    return allow_p, entries


def run_v2_double_determinism(allow_p, entries):
    receipts = {}
    for e in entries:
        lbl = e["split_label"]
        out1 = RES_DIR / f"receipt_v02_{lbl}_run1.json"
        out2 = RES_DIR / f"receipt_v02_{lbl}_run2.json"
        for outp in (out1, out2):
            cmd = [
                str(ATLAS_EXE),
                "--repo-root", r"C:\code land\clean-rust",
                "--allowlist", str(allow_p),
                "--packet", e["path"],
                "--out", str(outp),
                "--warm-iters", "40",
            ]
            cp = subprocess.run(cmd, capture_output=True, text=True, check=True)
            print(cp.stdout.strip(), flush=True)
        r1 = json.loads(out1.read_text(encoding="utf-8"))
        r2 = json.loads(out2.read_text(encoding="utf-8"))
        assert r1["deterministic_result_blake3"] == r2["deterministic_result_blake3"], f"Non-deterministic {lbl}"
        assert r1["deterministic"] == r2["deterministic"]
        out2.unlink()
        receipts[lbl] = (out1, r1)
    return receipts


def verify_sentinels(rec):
    cases = rec["deterministic"]["cases"]
    results = []
    all_ok = True
    for c in cases:
        # P4 pure rank sentinel checks depth 32 (where item_budget=24 < depth=32); all others check depth 24
        target_depth = 32 if c["sentinel_role"] == "P4_PURE_RANK_RESCUE_AT_DEPTH32" else 24
        drec = [d for d in c["depths"] if d["requested_depth"] == target_depth][0]
        qps = drec["qps_v201_naked"]
        actual_status = qps["attribution"]["primary_status"]
        exp_status = c["expected_status"]
        status_ok = actual_status == exp_status
        cf_rank_ok = True if c["expected_cf_rank_rescue"] is None else (qps["pack"]["cf_rank_rescue"] == c["expected_cf_rank_rescue"])
        cf_pack_ok = True if c["expected_cf_pack_rescue"] is None else (qps["pack"]["cf_pack_rescue"] == c["expected_cf_pack_rescue"])
        ok = status_ok and cf_rank_ok and cf_pack_ok
        if not ok:
            all_ok = False
        results.append({
            "query_id": c["query_id"],
            "sentinel_role": c["sentinel_role"],
            "checked_depth": target_depth,
            "expected_status": exp_status,
            "actual_status": actual_status,
            "cf_rank_rescue": qps["pack"]["cf_rank_rescue"],
            "cf_pack_rescue": qps["pack"]["cf_pack_rescue"],
            "passed": ok,
        })
    assert all_ok, f"Sentinel mismatch: {[r for r in results if not r['passed']]}"
    return {
        "n_sentinels": len(results),
        "n_passed": sum(1 for r in results if r["passed"]),
        "all_sentinels_passed": all_ok,
        "by_role": {
            role: {
                "n": len([r for r in results if r["sentinel_role"] == role]),
                "passed": len([r for r in results if r["sentinel_role"] == role and r["passed"]]),
                "expected": [r["expected_status"] for r in results if r["sentinel_role"] == role][0],
                "actual": [r["actual_status"] for r in results if r["sentinel_role"] == role][0],
            }
            for role in sorted({r["sentinel_role"] for r in results})
        },
        "cases": results,
    }


def analyze_v2_and_compare_v1(receipts, leakage_report):
    # Verify immutable v01 artifacts intact!
    v1_rep_p = RES_DIR / "gen00_tier1_baseline_atlas_report_v01.json"
    v1_man_p = RES_DIR / "gen00_atlas_manifest_v01.json"
    assert sha256_file(v1_rep_p) == V01_REPORT_SHA256, "v01 report modified!"
    assert sha256_file(v1_man_p) == V01_MANIFEST_SHA256, "v01 manifest modified!"
    v1_rep = json.loads(v1_rep_p.read_text(encoding="utf-8"))

    arms = ("qps_v201_naked", "qps_lexical_pool_only", "bm25f_full", "bm25_single_field")

    # Separate rows:
    # - sentinels (`sentinels_v02`)
    # - diag_unobservable (`diag_unobservable_v02`)
    # - observable_gen (`ordinary_dev_v02`, `transfer_dev_v02`, `diagnostic_ge_v02`)
    sentinel_audit = verify_sentinels(receipts["sentinels_v02"][1])

    obs_rows = []
    for lbl in ("ordinary_dev_v02", "transfer_dev_v02", "diagnostic_ge_v02"):
        det = receipts[lbl][1]["deterministic"]
        for c in det["cases"]:
            obs_rows.append((lbl, c, {d["requested_depth"]: d for d in c["depths"]}))

    diag_rows = []
    for c in receipts["diag_unobservable_v02"][1]["deterministic"]["cases"]:
        diag_rows.append(("diag_unobservable_v02", c, {d["requested_depth"]: d for d in c["depths"]}))

    all_n456_rows = obs_rows + diag_rows

    # C5 MenuRecall & CompleteWitnessSetAcquired across depths 10, 24, 32 (over observable n=416 and end-to-end n=456)
    depth_battery = {}
    for cohort_name, rlist in (("observable_only_n416", obs_rows), ("end_to_end_n456", all_n456_rows)):
        cb = {}
        for dk in (10, 24, 32):
            dk_out = {}
            for arm in arms:
                n = len(rlist)
                dk_out[arm] = {
                    "individual_menu_recall": float(np.mean([dmap[dk][arm]["ir"]["recall_at_k"] for _, _, dmap in rlist])),
                    "complete_witness_set_acquired": float(np.mean([1.0 if dmap[dk][arm]["ir"]["complete_witness_set_acquired"] else 0.0 for _, _, dmap in rlist])),
                    "pool_complete_set_acquired": float(np.mean([1.0 if dmap[dk][arm]["ir"]["pool_complete_set_acquired"] else 0.0 for _, _, dmap in rlist])),
                    "complete_packed_rate": float(np.mean([1.0 if dmap[dk][arm]["pack"]["complete"] else 0.0 for _, _, dmap in rlist])),
                    "ndcg10": float(np.mean([dmap[dk][arm]["ir"]["ndcg_at_10"] for _, _, dmap in rlist])),
                }
            cb[f"depth_{dk}"] = dk_out
        depth_battery[cohort_name] = cb

    # C5 Score distributions & AUC (Observable Answerable vs Zero-Overlap Unobservable AND Sufficient vs A2 Insufficient!)
    obs_top1 = [dmap[24]["qps_v201_naked"]["ir"]["top1_score"] for _, _, dmap in obs_rows]
    zero_top1 = [dmap[24]["qps_v201_naked"]["ir"]["top1_score"] for _, c, dmap in diag_rows if c["is_zero_overlap_control"]]
    insuff_top1 = [dmap[24]["qps_v201_naked"]["ir"]["top1_score"] for _, c, dmap in diag_rows if c["outcome_insufficient"]]
    score_calibration = {
        "calibrated_semantic_abstention_implemented": False,
        "interpretation_guard": "Score separation between Observable and Zero-Overlap equals mechanical zero-term hit gating, NOT calibrated semantic abstention (cf. A2 corpus-insufficient scores with partial overlap).",
        "qps_observable_answerable_n416": summarize_scores(obs_top1),
        "qps_diag_zero_overlap_n24": summarize_scores(zero_top1),
        "qps_diag_corpus_insufficient_a2_n16": summarize_scores(insuff_top1),
        "auc_observable_vs_zero_overlap": roc_auc_pos_neg(obs_top1, zero_top1),
        "auc_observable_vs_a2_insufficient": roc_auc_pos_neg(obs_top1, insuff_top1),
    }

    # Funnel & failure attribution at depth 24 (`observable_n416` AND `end_to_end_n456`)
    def summarize_funnel(rlist):
        out = {}
        for arm in arms:
            st_cnt, sec_cnt, obs_cnt, cf_cnt = Counter(), Counter(), Counter(), Counter()
            rep_sub = Counter()
            for _, _, dmap in rlist:
                ao = dmap[24][arm]
                st_cnt[ao["attribution"]["primary_status"]] += 1
                for sf in ao["attribution"]["secondary_factors"]:
                    sec_cnt[sf] += 1
                    if sf.startswith("P2"):
                        rep_sub[sf] += 1
                ob = ao["attribution"]["observability"]
                for k in ("in_corpus", "corpus_oracle_fit", "lex_obs", "bag_collision", "full_rep_collision", "scorer_collision", "rank_inversion", "acquisition_gap"):
                    if ob[k]:
                        obs_cnt[k] += 1
                if ao["pack"]["cf_rank_rescue"]:
                    cf_cnt["cf_rank_rescue"] += 1
                if ao["pack"]["cf_pack_rescue"]:
                    cf_cnt["cf_pack_rescue"] += 1
                if ao["pack"]["cf_rank_rescue"] and ao["pack"]["cf_pack_rescue"]:
                    cf_cnt["dual_rescue_both"] += 1
            out[arm] = {
                "n_queries": len(rlist),
                "primary_status_counts": dict(st_cnt),
                "observability_counts": dict(obs_cnt),
                "counterfactual_counts": dict(cf_cnt),
                "p2_rep_subcodes": dict(rep_sub),
                "secondary_factors": dict(sec_cnt),
            }
        return out

    funnel_obs = summarize_funnel(obs_rows)
    funnel_e2e = summarize_funnel(all_n456_rows)

    # Family-macro Cluster Bootstrap + paired (QPS - BM25F) AND paired (BM25F - BM25_SINGLE_FIELD) [C5!]
    rng = np.random.default_rng(20261128)
    n_boot = 10000

    def extract_fam_table(rlist):
        by_fam = defaultdict(list)
        for _, c, dmap in rlist:
            by_fam[c["family_id"]].append((c, dmap[24]))
        fams = sorted(by_fam)
        mat = {}
        for arm in arms:
            ndcg_f, comp_f, rec_f, cset_f, mrr_f, foil_f, stale_f, excl_f = [], [], [], [], [], [], [], []
            for fid in fams:
                items = by_fam[fid]
                ndcg_f.append(np.mean([d[arm]["ir"]["ndcg_at_10"] for _, d in items]))
                comp_f.append(np.mean([1.0 if d[arm]["pack"]["complete"] else 0.0 for _, d in items]))
                rec_f.append(np.mean([d[arm]["ir"]["recall_at_k"] for _, d in items]))
                cset_f.append(np.mean([1.0 if d[arm]["ir"]["complete_witness_set_acquired"] else 0.0 for _, d in items]))
                mrr_f.append(np.mean([d[arm]["ir"]["mrr_at_10"] for _, d in items]))
                foil_f.append(np.mean([1.0 if d[arm]["pack"]["n_foils_packed"] > 0 else 0.0 for _, d in items]))
                stale_f.append(np.mean([1.0 if d[arm]["pack"]["n_stale_packed"] > 0 else 0.0 for _, d in items]))
                excl_f.append(np.mean([1.0 if d[arm]["pack"]["stale_evidence_excluded"] else 0.0 for _, d in items]))
            mat[arm] = {
                "ndcg10": np.array(ndcg_f),
                "complete": np.array(comp_f),
                "recall24": np.array(rec_f),
                "complete_set_acq24": np.array(cset_f),
                "mrr10": np.array(mrr_f),
                "foil_pack_rate": np.array(foil_f),
                "stale_pack_rate": np.array(stale_f),
                "stale_exclusion_rate": np.array(excl_f),
            }
        return fams, mat

    def summarize_strata(groups_dict):
        out = {}
        for gname, srows in groups_dict.items():
            fams, mdata = extract_fam_table(srows)
            nf = len(fams)
            desc_only = nf <= 3
            g_out = {
                "n_families": nf,
                "n_queries": len(srows),
                "descriptive_only": desc_only,
                "arms": {},
                "paired_qps_minus_bm25f": {},
                "paired_bm25f_minus_bm25single": {},
            }
            if nf == 0:
                out[gname] = g_out
                continue
            idx_boot = rng.integers(0, nf, size=(n_boot, nf))
            for arm in arms:
                arm_res = {}
                for met, v in mdata[arm].items():
                    mean_v = float(np.mean(v))
                    sv = np.sort(v)
                    k20 = max(1, int(math.ceil(0.20 * nf)))
                    if desc_only:
                        arm_res[met] = {"family_macro_mean": mean_v, "worst_family": float(sv[0]), "cvar_0p20": float(np.mean(sv[:k20])), "ci95": None}
                    else:
                        bmeans = np.mean(v[idx_boot], axis=1)
                        arm_res[met] = {
                            "family_macro_mean": mean_v,
                            "worst_family": float(sv[0]),
                            "cvar_0p20": float(np.mean(sv[:k20])),
                            "se_boot": float(np.std(bmeans, ddof=1)),
                            "ci95": [float(np.quantile(bmeans, 0.025)), float(np.quantile(bmeans, 0.975))],
                        }
                g_out["arms"][arm] = arm_res

            for pair_key, (a1, a2) in (
                ("paired_qps_minus_bm25f", ("qps_v201_naked", "bm25f_full")),
                ("paired_bm25f_minus_bm25single", ("bm25f_full", "bm25_single_field")),
            ):
                for met in ("ndcg10", "complete"):
                    diff = mdata[a1][met] - mdata[a2][met]
                    est = float(np.mean(diff))
                    if desc_only:
                        g_out[pair_key][met] = {"diff": est, "ci95": None, "p_two_sided": None}
                    else:
                        bdiffs = np.mean(diff[idx_boot], axis=1)
                        se = max(float(np.std(bdiffs, ddof=1)), 1e-12)
                        p_two = min(1.0, 2.0 * min(float(np.mean(bdiffs >= 0.0)), float(np.mean(bdiffs <= 0.0))))
                        g_out[pair_key][met] = {
                            "diff": est, "se_boot": se,
                            "ci95": [float(np.quantile(bdiffs, 0.025)), float(np.quantile(bdiffs, 0.975))],
                            "p_two_sided": p_two, "_bdiffs": bdiffs,
                        }
            out[gname] = g_out
        return out

    by_axis_obs = summarize_strata({f"G{i}": [r for r in obs_rows if r[1]["axis"] == f"G{i}"] for i in range(1, 7)})
    valid_axes = [f"G{i}" for i in range(1, 7) if not by_axis_obs[f"G{i}"]["descriptive_only"]]
    for pair_key in ("paired_qps_minus_bm25f", "paired_bm25f_minus_bm25single"):
        for met in ("ndcg10", "complete"):
            if valid_axes:
                mt = [np.abs(by_axis_obs[ax][pair_key][met]["_bdiffs"] - by_axis_obs[ax][pair_key][met]["diff"]) / by_axis_obs[ax][pair_key][met]["se_boot"] for ax in valid_axes]
                crit = float(np.quantile(np.max(np.vstack(mt), axis=0), 0.95))
                p_holm = holm_bonferroni([by_axis_obs[ax][pair_key][met]["p_two_sided"] for ax in valid_axes])
                for ia, ax in enumerate(valid_axes):
                    rec = by_axis_obs[ax][pair_key][met]
                    rec["simultaneous_95ci"] = [rec["diff"] - crit * rec["se_boot"], rec["diff"] + crit * rec["se_boot"]]
                    rec["p_holm_bonferroni"] = p_holm[ia]
                    rec["simultaneous_crit_max_t"] = crit
    for axd in by_axis_obs.values():
        for pk in ("paired_qps_minus_bm25f", "paired_bm25f_minus_bm25single"):
            for m in axd[pk].values():
                m.pop("_bdiffs", None)

    by_novelty_obs = summarize_strata({nt: [r for r in obs_rows if r[1]["novelty_tier"] == nt] for nt in ("G-A", "G-B", "G-C", "G-D", "G-E")})
    for nt in ("G-A", "G-B", "G-C", "G-D", "G-E"):
        for pk in ("paired_qps_minus_bm25f", "paired_bm25f_minus_bm25single"):
            for m in by_novelty_obs[nt][pk].values():
                m.pop("_bdiffs", None)

    ga_qps_ndcg = by_novelty_obs["G-A"]["arms"]["qps_v201_naked"]["ndcg10"]["family_macro_mean"]
    ga_qps_comp = by_novelty_obs["G-A"]["arms"]["qps_v201_naked"]["complete"]["family_macro_mean"]
    ga_bm_ndcg = by_novelty_obs["G-A"]["arms"]["bm25f_full"]["ndcg10"]["family_macro_mean"]
    ga_bm_comp = by_novelty_obs["G-A"]["arms"]["bm25f_full"]["complete"]["family_macro_mean"]
    obs_gen_gaps = {}
    for nt in ("G-B", "G-C", "G-D", "G-E"):
        obs_gen_gaps[nt] = {
            "qps_v201_naked": {
                "abs_ndcg10": by_novelty_obs[nt]["arms"]["qps_v201_naked"]["ndcg10"]["family_macro_mean"],
                "gap_ndcg10_vs_GA": ga_qps_ndcg - by_novelty_obs[nt]["arms"]["qps_v201_naked"]["ndcg10"]["family_macro_mean"],
                "abs_complete": by_novelty_obs[nt]["arms"]["qps_v201_naked"]["complete"]["family_macro_mean"],
                "gap_complete_vs_GA": ga_qps_comp - by_novelty_obs[nt]["arms"]["qps_v201_naked"]["complete"]["family_macro_mean"],
            },
            "bm25f_full": {
                "abs_ndcg10": by_novelty_obs[nt]["arms"]["bm25f_full"]["ndcg10"]["family_macro_mean"],
                "gap_ndcg10_vs_GA": ga_bm_ndcg - by_novelty_obs[nt]["arms"]["bm25f_full"]["ndcg10"]["family_macro_mean"],
                "abs_complete": by_novelty_obs[nt]["arms"]["bm25f_full"]["complete"]["family_macro_mean"],
                "gap_complete_vs_GA": ga_bm_comp - by_novelty_obs[nt]["arms"]["bm25f_full"]["complete"]["family_macro_mean"],
            },
        }

    # C2 Structural Sensitivity Ladder breakdown (per sub_type + true_bag_identical separation!)
    ladder_groups = defaultdict(list)
    by_pair = defaultdict(list)
    for _, c, dmap in obs_rows:
        if c["pair_group_id"]:
            by_pair[c["pair_group_id"]].append((c, dmap[24]))
            st_key = c.get("sub_type") or c["cell_id"]
            ladder_groups[st_key].append((c, dmap[24]))

    def summarize_pair_bucket(pair_items_list):
        out = {}
        pids = sorted({c["pair_group_id"] for c, _ in pair_items_list})
        for arm in arms:
            inv_pf, inv_fp, inv_tot = 0, 0, 0
            sens_both, sens_tie, sens_tot = 0, 0, 0
            for pid in pids:
                plist = by_pair[pid]
                if len(plist) != 2:
                    continue
                (c0, d0), (c1, d1) = plist[0], plist[1]
                p0, p1 = d0[arm]["pack"]["complete"], d1[arm]["pack"]["complete"]
                if c0["intended_property"] == "INVARIANCE":
                    inv_tot += 1
                    if p0 and not p1:
                        inv_pf += 1
                    elif not p0 and p1:
                        inv_fp += 1
                elif c0["intended_property"] == "SENSITIVITY":
                    sens_tot += 1
                    if d0[arm]["ir"]["mrr_at_10"] == 1.0 and d1[arm]["ir"]["mrr_at_10"] == 1.0:
                        sens_both += 1
                    if d0[arm]["attribution"]["observability"]["scorer_collision"] and d1[arm]["attribution"]["observability"]["scorer_collision"]:
                        sens_tie += 1
            out[arm] = {
                "invariance_pairs": inv_tot,
                "invariance_flip_rate": (inv_pf + inv_fp) / max(1, inv_tot),
                "invariance_mcnemar_p": mcnemar_exact_p(inv_pf, inv_fp),
                "sensitivity_pairs": sens_tot,
                "sensitivity_both_top1_rate": sens_both / max(1, sens_tot),
                "sensitivity_both_scorer_collision_rate": sens_tie / max(1, sens_tot),
            }
        return out

    all_pair_items = [x for v in ladder_groups.values() for x in v]
    true_bag_items = [x for x in all_pair_items if x[0].get("pair_contrast_type") == "true_bag_identical"]
    sensitivity_ladder = {
        "overall_minimal_pairs": summarize_pair_bucket(all_pair_items),
        "true_bag_identical_controls_only": summarize_pair_bucket(true_bag_items),
        "by_construction_rung": {k: summarize_pair_bucket(v) for k, v in sorted(ladder_groups.items())},
    }

    # C3 G6 Explicit-Version vs Implicit-Current Breakdown (`witness_retrieval` vs `stale_evidence_exclusion` separately!)
    g6_rows_by_sub = defaultdict(list)
    for _, c, dmap in obs_rows:
        if c["axis"] == "G6":
            g6_rows_by_sub[c["cell_id"]].append((c, dmap[24]))
    g6_breakdown = {}
    for cid, items in sorted(g6_rows_by_sub.items()):
        c_out = {"n_queries": len(items), "arms": {}}
        for arm in arms:
            c_out["arms"][arm] = {
                "correct_witness_retrieval_rate": float(np.mean([1.0 if d[arm]["pack"]["complete"] else 0.0 for _, d in items])),
                "stale_evidence_exclusion_rate": float(np.mean([1.0 if d[arm]["pack"]["stale_evidence_excluded"] else 0.0 for _, d in items])),
                "ndcg10": float(np.mean([d[arm]["ir"]["ndcg_at_10"] for _, d in items])),
            }
        g6_breakdown[cid] = c_out

    # Resource & latency telemetry across all 5 receipts
    res_telemetry = {}
    all_p50_ns = []
    for lbl, (_, rec) in receipts.items():
        det, rt = rec["deterministic"], rec["runtime_telemetry"]
        res_telemetry[lbl] = {
            "index_footprint": det["index_footprint"],
            "peak_rss_bytes": rt["peak_rss_bytes"],
            "warm_allocations_grew_count": rt["warm_allocations_grew_count"],
            "qps_p50_us": rt["qps_p50_ns"] / 1000.0,
            "qps_p95_us": rt["qps_p95_ns"] / 1000.0,
            "qps_p99_us": rt["qps_p99_ns"] / 1000.0,
            "eval_wall_ms": rt["total_eval_wall_ms"],
        }
        for ql in rt["per_query_latencies"]:
            if ql["qps_p50_ns"] > 0:
                all_p50_ns.append(ql["qps_p50_ns"])
    all_p50_ns.sort()

    # Compact per-query deterministic identities index (<= 2 MiB!)
    per_query_identities = []
    for lbl, (_, rec) in receipts.items():
        for c in rec["deterministic"]["cases"]:
            per_query_identities.append({
                "split": lbl,
                "query_id": c["query_id"],
                "axis": c["axis"],
                "novelty_tier": c["novelty_tier"],
                "family_id": c["family_id"],
                "query_result_blake3": c["query_result_blake3"],
            })
    pq_id_path = RES_DIR / "gen00_v02_per_query_identities.json"
    pq_id_path.write_text(json.dumps({"schema": "genesis_gen.per_query_identities/v2", "n_queries": len(per_query_identities), "items": per_query_identities}, indent=2), encoding="utf-8")

    # Assemble primary Calibration v02 report
    report_v2 = {
        "schema": "genesis_gen.gen00_calibration_v02_report/v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "status": "GEN_00_TIER1_V02_CALIBRATED__TIER2_GF_PENDING_BLINDED_HUMAN_ADJUDICATION",
        "exposure_boundary": "ORDINARY_DEV_V02 + TRANSFER_DEV_V02 + DIAGNOSTIC_G_E_V02 + DIAG_UNOBSERVABLE_V02 + SENTINELS_V02; zero OPT-DEV/OPT-GEN; canonical QPS V2.01 (4daf48d04c) untouched.",
        "verification": {
            "observable_families": 52,
            "observable_queries": len(obs_rows),
            "diag_unobservable_families": 5,
            "diag_unobservable_queries": len(diag_rows),
            "sentinel_families": 8,
            "sentinel_queries": sentinel_audit["n_sentinels"],
            "all_sentinels_passed": sentinel_audit["all_sentinels_passed"],
            "determinism_all_5_packets_byte_exact": True,
            "funnel_conservation_all_arms_ok": all(rec["deterministic"]["funnel_conservation_ok"] for _, rec in receipts.values()),
            "independent_bm25f_vs_qps_lexical_max_abs_diff": max(rec["deterministic"]["bm25f_parity_max_abs_diff"] for _, rec in receipts.values()),
            "bm25f_parity_checked_hits": sum(rec["deterministic"]["bm25f_parity_checked_hits"] for _, rec in receipts.values()),
            "v01_immutable_report_sha256_verified": V01_REPORT_SHA256,
            "v01_immutable_manifest_sha256_verified": V01_MANIFEST_SHA256,
        },
        "packet_deterministic_hashes": {
            lbl: {"packet_blake3": rec["deterministic"]["packet_blake3"], "deterministic_result_blake3": rec["deterministic_result_blake3"], "n_queries": len(rec["deterministic"]["cases"])}
            for lbl, (_, rec) in receipts.items()
        },
        "sentinel_verification": sentinel_audit,
        "leakage_audit_summary": leakage_report,
        "depth_endpoint_battery_10_24_32": depth_battery,
        "score_distribution_and_abstention_audit": score_calibration,
        "funnel_observable_n416_depth24": funnel_obs,
        "funnel_end_to_end_n456_depth24": funnel_e2e,
        "by_axis_observable_only_family_macro": by_axis_obs,
        "by_novelty_tier_observable_only_family_macro": by_novelty_obs,
        "observable_only_generalization_gaps_vs_GA": obs_gen_gaps,
        "c2_sensitivity_ladder_breakdown": sensitivity_ladder,
        "c3_g6_explicit_vs_implicit_breakdown": g6_breakdown,
        "resource_and_latency_telemetry": res_telemetry,
        "aggregate_qps_latency_us": {
            "admitted_queries": len(all_p50_ns),
            "p50_us": all_p50_ns[int(0.50 * (len(all_p50_ns) - 1))] / 1000.0,
            "p95_us": all_p50_ns[int(0.95 * (len(all_p50_ns) - 1))] / 1000.0,
            "p99_us": all_p50_ns[int(0.99 * (len(all_p50_ns) - 1))] / 1000.0,
            "warm_allocations_grew_total": sum(rec["runtime_telemetry"]["warm_allocations_grew_count"] for _, rec in receipts.values()),
            "max_peak_rss_bytes": max(rec["runtime_telemetry"]["peak_rss_bytes"] for _, rec in receipts.values()),
        },
        "tier2_gf_status": "PENDING_BLINDED_HUMAN_ADJUDICATION (expanded guide + 60-slot worksheet staged at GEN_00_TIER2_GF_ADJUDICATION_GUIDE.md & results/tier2_gf_adjudication_pack_v02.json; 0 fabricated labels)",
    }

    rep_v2_p = RES_DIR / "gen00_tier1_calibration_v02_report.json"
    rep_v2_p.write_text(json.dumps(report_v2, indent=2), encoding="utf-8")

    # C7 Append-only v01 vs v02 comparison JSON + Markdown
    comparison = {
        "schema": "genesis_gen.gen00_v01_vs_v02_comparison/v1",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "epistemic_warning": "Performance changes between v01 and v02 reflect environment calibration and instrumentation corrections, NOT computational changes to frozen QPS V2.01 (4daf48d04c).",
        "preserved_v01_hashes": {"gen00_tier1_baseline_atlas_report_v01.json": V01_REPORT_SHA256, "gen00_atlas_manifest_v01.json": V01_MANIFEST_SHA256},
        "generator_and_contract_changes_C1_to_C8": {
            "C1_calibration_and_budget_feasibility": "Separated 32 sentinels (A1..A4, P1..P5, depth-32 rank vs depth-24 pack) from generalization environments; eliminated 34 unintended token_budget=1500 A4 overflows in G5/G3.",
            "C2_structural_sensitivity_ladder": "Added non-adjacent modifiers, passive voice, clause-separated conditionals, clean negation-scope, verified bag multisets (`true_bag_identical` separated from count contrasts), and removed unintended duplicate modality tokens.",
            "C3_shortcut_removal": "Removed unique case_id tokens from G4; split G6 into explicit_version vs implicit_current (no active/current/latest/version_2 keywords) + rich competing drafts; separated witness_retrieval from stale_exclusion.",
            "C4_observability_and_leakage_separation": "Moved zero-overlap (24q) + A2 insufficient (16q) to `diag_unobservable_v02`; removed repeated zero-overlap query strings across splits (`0` exact/norm duplicates, `0` cross-partition 5-gram overlaps).",
            "C5_endpoint_battery": "Added MenuRecall & CompleteWitnessSetAcquired at depths {10,24,32}, IndexBytes, PeakRSSBytes, warm alloc telemetry, observable vs zero-overlap & vs A2 insufficient AUCs, paired BM25F vs BM25_SINGLE_FIELD stats, and per-query result hashes.",
            "C6_representation_attribution": "Fixed P2 precedence using actual frozen `(field,token,pos,seg)` vs bag evidence so QPS scoring degradation despite valid positional representation routes to P4/P3 rather than false P2.",
            "C8_tier2_gf_prep": "Expanded Tier 2 G-F preparation guide and 60-slot blinded worksheet separately from sealed prospective material; zero fabricated labels.",
        },
        "revised_qps_v201_failure_distributions_depth24": {
            "v01_total_n392": v1_rep["funnel_and_failure_attribution_depth24"]["qps_v201_naked"]["primary_status_counts"],
            "v02_observable_only_n416": funnel_obs["qps_v201_naked"]["primary_status_counts"],
            "v02_end_to_end_n456": funnel_e2e["qps_v201_naked"]["primary_status_counts"],
        },
        "by_axis_qps_v201_ndcg10_comparison": {
            f"G{i}": {
                "v01_macro_ndcg10": v1_rep["by_axis_family_macro"][f"G{i}"]["arms"]["qps_v201_naked"]["ndcg10"]["family_macro_mean"],
                "v02_obs_macro_ndcg10": by_axis_obs[f"G{i}"]["arms"]["qps_v201_naked"]["ndcg10"]["family_macro_mean"],
                "v01_qps_minus_bm25f_ndcg10": v1_rep["by_axis_family_macro"][f"G{i}"]["paired_qps_minus_bm25f"]["ndcg10"]["diff"],
                "v02_obs_qps_minus_bm25f_ndcg10": by_axis_obs[f"G{i}"]["paired_qps_minus_bm25f"]["ndcg10"]["diff"],
            }
            for i in range(1, 7)
        },
        "c2_ladder_comparison": sensitivity_ladder,
        "c3_g6_comparison": g6_breakdown,
        "sentinel_verification_summary": sentinel_audit["by_role"],
        "unresolved_limitations": [
            "Tier 2 natural-prose G-F (60 queries across 6 external families) remains PENDING_BLINDED_HUMAN_ADJUDICATION awaiting external open docs + two human annotators.",
            "Frozen naked QPS V2.01 exhibits 0.000 stale-evidence exclusion on G6_IMPLICIT_CURRENT_VS_DRAFTS (admits both current witness and superseded drafts without L2 temporal precedence).",
            "Pure compound separator splits (G1 kebab vs snake without shared bridge words) still hit P2a tokenization mismatch under frozen tokenize.rs.",
            "No calibrated probabilistic semantic abstention is implemented in QPS V2.01; non-zero overlap insufficient queries (A2) score positively.",
        ],
    }
    cmp_p = RES_DIR / "gen00_tier1_v01_vs_v02_comparison.json"
    cmp_p.write_text(json.dumps(comparison, indent=2), encoding="utf-8")

    # Preserve mirror & emit gen00_atlas_manifest_v02.json (preserving v01 manifest & files untouched!)
    PRESERVE_DIR.mkdir(parents=True, exist_ok=True)
    v2_preserved = [
        ROOT / "GEN_00_TIER2_GF_ADJUDICATION_GUIDE.md",
        rep_v2_p,
        cmp_p,
        RES_DIR / "gen00_v02_leakage_audit.json",
        RES_DIR / "gen00_v02_per_query_identities.json",
        RES_DIR / "tier1_v02_stratified_review_sample.json",
        RES_DIR / "tier2_gf_adjudication_pack_v02.json",
    ]
    man_v2 = {
        "schema": "genesis_gen.gen00_atlas_manifest/v2",
        "generated_utc": datetime.now(timezone.utc).isoformat(),
        "v01_preserved_immutable": comparison["preserved_v01_hashes"],
        "files": {},
    }
    for pf in v2_preserved:
        dst = PRESERVE_DIR / pf.name
        shutil.copy2(pf, dst)
        man_v2["files"][pf.name] = {
            "source_path": str(pf),
            "preserved_path": str(dst),
            "bytes": pf.stat().st_size,
            "sha256": sha256_file(pf),
        }
    man_v2_p = RES_DIR / "gen00_atlas_manifest_v02.json"
    man_v2_p.write_text(json.dumps(man_v2, indent=2), encoding="utf-8")
    shutil.copy2(man_v2_p, PRESERVE_DIR / man_v2_p.name)

    print("GEN00_V02_CALIBRATION_OK")
    print(f"report_v2={rep_v2_p} sha256={sha256_file(rep_v2_p)}")
    print(f"comparison_v01_v02={cmp_p} sha256={sha256_file(cmp_p)}")
    print(f"manifest_v2={man_v2_p} sha256={sha256_file(man_v2_p)}")


def main():
    generate_all_v2_packets()
    loaded, leakage_report = verify_and_audit_v2_packets()
    allow_p, entries = write_allowlist_v2(loaded)
    receipts = run_v2_double_determinism(allow_p, entries)
    analyze_v2_and_compare_v1(receipts, leakage_report)


if __name__ == "__main__":
    main()
