"""ORBITAL Fusion I · Stream II: Analytical Relational Interval Atlas & Non-Oracle Adaptive Energy Policies."""
import json
import math
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parent.parent
GF2 = ROOT.parent / "orbital-greenfield-02"
DATA = ROOT / "data"
ARTIFACTS = ROOT / "artifacts"
ARTIFACTS.mkdir(parents=True, exist_ok=True)


def normalize_rows(x: np.ndarray) -> np.ndarray:
    return x / np.maximum(np.linalg.norm(x, axis=-1, keepdims=True), 1e-12)


def solve_interval(at, bt, a_all, b_all, tgt_idx, src_idx, ent_ids, roles, same_ent_paraphrase_skip):
    lo = 0.0
    hi = float("inf")
    lo_cls = "none"
    hi_cls = "none"
    tgt_ent = ent_ids[tgt_idx]
    tgt_role = roles[tgt_idx]

    def classify(j: int) -> str:
        if j == src_idx:
            return "source_retention"
        if ent_ids[j] != tgt_ent:
            return "wrong_entity"
        if roles[j] != tgt_role:
            return "wrong_role"
        return "other_template"

    for j in range(len(a_all)):
        if j == tgt_idx or same_ent_paraphrase_skip[j]:
            continue
        da = float(at - a_all[j])
        rhs = float(b_all[j] - bt)
        if abs(da) <= 1e-12:
            if rhs >= -1e-12:
                c = classify(j)
                return {
                    "feasible": False,
                    "kmin": None,
                    "kmax": None,
                    "reason": f"always_dominated_{c}",
                    "lo_blocker": c,
                    "hi_blocker": c,
                }
        elif da > 0.0:
            bnd = rhs / da
            if bnd > lo:
                lo = bnd
                lo_cls = classify(j)
        else:
            bnd = rhs / da
            if bnd < hi:
                hi = bnd
                hi_cls = classify(j)

    if lo >= hi or hi <= 0.0:
        return {
            "feasible": False,
            "kmin": float(lo),
            "kmax": float(hi) if math.isfinite(hi) else None,
            "reason": f"conflict_{lo_cls}_vs_{hi_cls}" if hi > 0.0 else f"neg_hi_{hi_cls}",
            "lo_blocker": lo_cls,
            "hi_blocker": hi_cls,
        }
    return {
        "feasible": True,
        "kmin": float(lo),
        "kmax": float(hi) if math.isfinite(hi) else None,
        "width": float(hi - lo) if math.isfinite(hi) else float("inf"),
        "reason": "feasible",
        "lo_blocker": lo_cls,
        "hi_blocker": hi_cls,
    }


def load_model_ops_and_pools(model_id: str):
    ops = json.loads((DATA / f"fusion_ops_{model_id}.json").read_text(encoding="utf-8"))
    V = np.array(ops["relational_model"]["basis_rows"], dtype=np.float64).reshape(ops["rank_v"], 768).T
    rels = ops["relational_model"]["relation_names"]
    r_mats = [np.array(m, dtype=np.float64).reshape(ops["rank_v"], ops["rank_v"]) for m in ops["relational_model"]["r_mats"]]
    b_vecs = [np.array(b, dtype=np.float64) for b in ops["relational_model"]["b_shifts"]]

    wf = ops["woodbury_tiers"]["full_exact"]
    U_w = np.array(wf["u_rows"], dtype=np.float64).reshape(wf["rank"], 768).T
    s_w = np.array(wf["eigvals"], dtype=np.float64)
    eta = ops["eta"]
    W_dense = (1.0 / eta) * np.eye(768) - U_w @ np.diag(s_w / (eta * (s_w + eta))) @ U_w.T

    fact = json.loads((GF2 / "data/factorial_corpus.json").read_text(encoding="utf-8"))["items"]
    fact_x = normalize_rows(
        np.fromfile(GF2 / "data" / f"factorial_{model_id}.items.f32.bin", dtype=np.float32).reshape(len(fact), 768).astype(np.float64)
    )
    fresh = json.loads((DATA / "fresh_holdout_corpus.json").read_text(encoding="utf-8"))["items"]
    fresh_x = normalize_rows(
        np.fromfile(DATA / f"fresh_holdout_{model_id}.items.f32.bin", dtype=np.float32).reshape(len(fresh), 768).astype(np.float64)
    )

    # Keep GF-II factorial pool separate from fresh_holdout pool OR evaluate in combined pool (mirroring Rust!)
    items = fact + fresh
    x = np.vstack([fact_x, fresh_x])
    return items, x, V, rels, r_mats, b_vecs, W_dense


def precompute_components(items, x, V, rels, r_mats, b_vecs, W_dense, splits):
    by_etr = {(it["split"], it["entity_id"], it["template_id"], it["role"]): i for i, it in enumerate(items)}
    ent_ids = [it["entity_id"] for it in items]
    roles = [it["role"] for it in items]
    n_y = np.sqrt(np.maximum(np.sum((x @ W_dense) * x, axis=1), 1e-12))
    Yw = (x @ W_dense) / n_y[:, None]  # W y / n_y

    records_by_split = {}
    for sp in splits:
        recs = []
        for i, it in enumerate(items):
            if it["split"] != sp or it["role"] != "root_concept":
                continue
            xi = x[i]
            p = xi @ V
            part = float(np.sum(p * p))
            for ri, rel in enumerate(rels):
                key = (sp, it["entity_id"], it["template_id"], rel)
                if key not in by_etr:
                    continue
                ti = by_etr[key]
                tp = p @ r_mats[ri].T + b_vecs[ri]
                z = xi + (tp - p) @ V.T
                z = z / max(np.linalg.norm(z), 1e-12)
                z_par = (z @ V) @ V.T
                z_perp = z - z_par
                a_raw = x @ z_par
                b_raw = x @ z_perp
                a_w = Yw @ z_par
                b_w = Yw @ z_perp
                # Same-entity other-template paraphrase ties inside eval_template / fresh_holdout exist; exclude ONLY strict self-tied copies?
                # No: for interval feasibility on paraphrase-equivalent targets, record both strict unique target AND any-template entity+role!
                skip_other_tpl = [
                    (j != ti and ent_ids[j] == it["entity_id"] and roles[j] == rel)
                    for j in range(len(items))
                ]
                recs.append({
                    "src_idx": i,
                    "tgt_idx": ti,
                    "rel_idx": ri,
                    "rel": rel,
                    "entity_id": it["entity_id"],
                    "part": part,
                    "a_raw": a_raw,
                    "b_raw": b_raw,
                    "a_w": a_w,
                    "b_w": b_w,
                    "skip_other_tpl": np.array(skip_other_tpl, dtype=bool),
                })
        records_by_split[sp] = recs
    return records_by_split, ent_ids, roles


def summarize_intervals(recs, ent_ids, roles, use_w: bool):
    reps = []
    blockers_lo = {}
    blockers_hi = {}
    for r in recs:
        a = r["a_w"] if use_w else r["a_raw"]
        b = r["b_w"] if use_w else r["b_raw"]
        rep = solve_interval(
            a[r["tgt_idx"]],
            b[r["tgt_idx"]],
            a,
            b,
            r["tgt_idx"],
            r["src_idx"],
            ent_ids,
            roles,
            r["skip_other_tpl"],
        )
        rep["part"] = r["part"]
        rep["rel"] = r["rel"]
        reps.append(rep)
        blockers_lo[rep["lo_blocker"]] = blockers_lo.get(rep["lo_blocker"], 0) + 1
        blockers_hi[rep["hi_blocker"]] = blockers_hi.get(rep["hi_blocker"], 0) + 1

    feas = [x for x in reps if x["feasible"]]
    narrow = [x for x in feas if x["width"] is not None and x["width"] < 1.0]
    broad = [x for x in feas if x["width"] is None or x["width"] >= 2.0]
    unbounded = [x for x in feas if x["kmax"] is None]
    kmins = [x["kmin"] for x in feas]
    kmaxs = [x["kmax"] for x in feas if x["kmax"] is not None]
    return {
        "total_queries": len(reps),
        "feasible_count": len(feas),
        "feasible_rate": len(feas) / max(len(reps), 1),
        "empty_rate": 1.0 - len(feas) / max(len(reps), 1),
        "narrow_rate_lt1": len(narrow) / max(len(reps), 1),
        "broad_or_unbounded_rate_ge2": len(broad) / max(len(reps), 1),
        "unbounded_upper_rate": len(unbounded) / max(len(reps), 1),
        "median_kmin": float(np.median(kmins)) if kmins else None,
        "p90_kmin": float(np.quantile(kmins, 0.90)) if kmins else None,
        "median_finite_kmax": float(np.median(kmaxs)) if kmaxs else None,
        "p10_finite_kmax": float(np.quantile(kmaxs, 0.10)) if kmaxs else None,
        "lower_blocker_counts": blockers_lo,
        "upper_blocker_counts": blockers_hi,
        "corr_part_vs_kmin": float(np.corrcoef([x["part"] for x in feas], kmins)[0, 1]) if len(feas) >= 5 and np.std(kmins) > 1e-12 else 0.0,
    }, reps


def eval_policy(recs, ent_ids, roles, kappa_fn, use_w: bool):
    n = len(recs)
    h1_ex = h1_er = h10 = sr = we = wr = abst = 0
    margins = []
    for r in recs:
        a = r["a_w"] if use_w else r["a_raw"]
        b = r["b_w"] if use_w else r["b_raw"]
        k = kappa_fn(r, a, b)
        if k is None:
            abst += 1
            sr += 1
            continue
        s = k * a + b
        order = np.argsort(-s)
        top10 = order[:10].tolist()
        pred = int(order[0])
        tgt = r["tgt_idx"]
        src = r["src_idx"]
        is_er = ent_ids[pred] == r["entity_id"] and roles[pred] == r["rel"]
        if is_er:
            h1_er += 1
        if pred == tgt:
            h1_ex += 1
            best_other = float(s[order[1]])
            margins.append(float(s[pred] - best_other))
        else:
            margins.append(float(s[tgt] - s[pred]))
            if pred == src:
                sr += 1
            elif ent_ids[pred] != r["entity_id"]:
                we += 1
            elif roles[pred] != r["rel"]:
                wr += 1
        if tgt in top10 or any(ent_ids[idx] == r["entity_id"] and roles[idx] == r["rel"] for idx in top10):
            h10 += 1
    exec_cnt = max(n - abst, 1)
    return {
        "n": n,
        "abstain_count": abst,
        "abstain_rate": abst / max(n, 1),
        "hit1_exact_item": h1_ex / max(n, 1),
        "hit1_full": h1_er / max(n, 1),
        "hit1_on_executed": h1_er / exec_cnt if abst < n else 0.0,
        "hit10_full": h10 / max(n, 1),
        "stayed_root_rate": sr / max(n, 1),
        "wrong_entity_rate": we / max(n, 1),
        "wrong_role_rate": wr / max(n, 1),
        "mean_margin": float(np.mean(margins)) if margins else 0.0,
    }


def main() -> None:
    splits = [
        "train_dev",
        "eval_entity",
        "eval_campaign",
        "eval_template",
        "eval_joint",
        "eval_natural",
        "eval_final_reserved",  # explicitly marked exposed_dev_reserved
        "fresh_holdout",        # genuinely untouched bounded holdout
    ]
    all_out = {"contract": "orbital.fusion-stream2-intervals/v1", "models": {}}

    for model_id in ["gemma300_q4", "jina_v5_nano_q4f16"]:
        items, x, V, rels, r_mats, b_vecs, W_dense = load_model_ops_and_pools(model_id)
        recs_by_split, ent_ids, roles = precompute_components(items, x, V, rels, r_mats, b_vecs, W_dense, splits)

        # Participation quantiles on DEV splits (for abstention floor calibration without seeing fresh_holdout!)
        dev_parts = [r["part"] for r in recs_by_split["train_dev"]] + [r["part"] for r in recs_by_split["eval_entity"]]
        p_floor = float(np.quantile(dev_parts, 0.05) * 0.5)

        interval_atlas = {"raw": {}, "w_metric": {}}
        for sp in splits:
            s_raw, _ = summarize_intervals(recs_by_split[sp], ent_ids, roles, use_w=False)
            s_w, _ = summarize_intervals(recs_by_split[sp], ent_ids, roles, use_w=True)
            interval_atlas["raw"][sp] = s_raw
            interval_atlas["w_metric"][sp] = s_w

        # Macro-balanced DEV fit across train_dev (seen entities) + eval_entity (novel DEV entities), zero holdout leakage!
        tr_recs = recs_by_split["train_dev"]
        ee_recs = recs_by_split["eval_entity"]
        dev_fit_recs = tr_recs + ee_recs
        grid = np.linspace(1.0, 8.0, 29)
        best_k_w, best_score_w = 4.0, -1.0
        best_k_raw, best_score_raw = 4.0, -1.0
        for kg in grid:
            m_tr = eval_policy(tr_recs, ent_ids, roles, lambda r, a, b, k=float(kg): k, use_w=True)
            m_ee = eval_policy(ee_recs, ent_ids, roles, lambda r, a, b, k=float(kg): k, use_w=True)
            sc_w = 0.5 * (m_tr["hit1_full"] + m_ee["hit1_full"]) - 0.5 * (m_tr["wrong_entity_rate"] + m_ee["wrong_entity_rate"])
            if sc_w > best_score_w:
                best_score_w, best_k_w = sc_w, float(kg)
            r_tr = eval_policy(tr_recs, ent_ids, roles, lambda r, a, b, k=float(kg): k, use_w=False)
            r_ee = eval_policy(ee_recs, ent_ids, roles, lambda r, a, b, k=float(kg): k, use_w=False)
            sc_raw = 0.5 * (r_tr["hit1_full"] + r_ee["hit1_full"]) - 0.5 * (r_tr["wrong_entity_rate"] + r_ee["wrong_entity_rate"])
            if sc_raw > best_score_raw:
                best_score_raw, best_k_raw = sc_raw, float(kg)

        # Fit per-relation optimal kappa on macro-balanced DEV (with W)
        rel_k_w = {}
        for rel in rels:
            sub_tr = [r for r in tr_recs if r["rel"] == rel]
            sub_ee = [r for r in ee_recs if r["rel"] == rel]
            bk, bs = best_k_w, -1.0
            for kg in grid:
                mt = eval_policy(sub_tr, ent_ids, roles, lambda r, a, b, k=float(kg): k, use_w=True)
                me = eval_policy(sub_ee, ent_ids, roles, lambda r, a, b, k=float(kg): k, use_w=True)
                sc = 0.5 * (mt["hit1_full"] + me["hit1_full"]) - 0.5 * (mt["wrong_entity_rate"] + me["wrong_entity_rate"])
                if sc > bs:
                    bs, bk = sc, float(kg)
            rel_k_w[rel] = bk

        # Fit participation-conditioned linear rule balancing seen & novel entity DEV intervals (use actual finite kmax cap 6.5)
        _, fit_reps_tr = summarize_intervals(tr_recs, ent_ids, roles, use_w=True)
        _, fit_reps_ee = summarize_intervals(ee_recs, ent_ids, roles, use_w=True)
        feas_tr = [(x["part"], 0.5 * (x["kmin"] + min(x["kmax"] if x["kmax"] is not None else 6.5, 6.5))) for x in fit_reps_tr if x["feasible"]]
        feas_ee = [(x["part"], 0.5 * (x["kmin"] + min(x["kmax"] if x["kmax"] is not None else 6.5, 6.5))) for x in fit_reps_ee if x["feasible"]]
        feas_pts = feas_tr[::4] + feas_ee  # balanced seen/unseen participation fit
        if len(feas_pts) >= 5:
            ps = np.array([pt[0] for pt in feas_pts])
            ms = np.array([pt[1] for pt in feas_pts])
            slope, intercept = np.polyfit(ps, ms, 1)
        else:
            slope, intercept = 0.0, best_k_w

        # Margin/spread-conditioned non-oracle rule: higher top-a concentration -> safe higher kappa? Or cap kappa when a_max - a_2nd is thin!
        policies = {
            "fixed_1_0_baseline": lambda r, a, b: 1.0,
            "fixed_dev_optimal": lambda r, a, b, k=best_k_w: k,
            "producer_specific_safe": (lambda r, a, b: 4.5) if model_id == "gemma300_q4" else (lambda r, a, b: 3.5),
            "relation_specific_dev": lambda r, a, b, rk=rel_k_w: rk[r["rel"]],
            "participation_conditioned_dev": lambda r, a, b, sl=float(slope), ic=float(intercept): float(np.clip(sl * r["part"] + ic, 2.0, 6.5)),
            "margin_conditioned_dev": lambda r, a, b, kb=best_k_w: float(np.clip(kb - (0.75 if np.max(a) - np.partition(a, -2)[-2] < 0.02 else 0.0), 2.0, 6.5)),
            "adaptive_with_abstain_fallback": lambda r, a, b, sl=float(slope), ic=float(intercept), pf=p_floor: None if r["part"] < pf else float(np.clip(sl * r["part"] + ic, 2.0, 6.5)),
        }

        policy_results = {"w_metric": {}, "raw_fixed_dev": {}}
        for pname, pfn in policies.items():
            policy_results["w_metric"][pname] = {}
            for sp in splits:
                policy_results["w_metric"][pname][sp] = eval_policy(recs_by_split[sp], ent_ids, roles, pfn, use_w=True)
        for sp in splits:
            policy_results["raw_fixed_dev"][sp] = eval_policy(recs_by_split[sp], ent_ids, roles, lambda r, a, b, k=best_k_raw: k, use_w=False)

        all_out["models"][model_id] = {
            "dev_fitted_params": {
                "best_global_kappa_w": best_k_w,
                "best_global_kappa_raw": best_k_raw,
                "per_relation_kappa_w": rel_k_w,
                "part_slope": float(slope),
                "part_intercept": float(intercept),
                "abstain_part_floor": p_floor,
            },
            "interval_atlas": interval_atlas,
            "policies": policy_results,
        }
        fh_fix = policy_results["w_metric"]["fixed_dev_optimal"]["fresh_holdout"]
        fh_part = policy_results["w_metric"]["participation_conditioned_dev"]["fresh_holdout"]
        fh_abs = policy_results["w_metric"]["adaptive_with_abstain_fallback"]["fresh_holdout"]
        print(f"=== STREAM II ({model_id}) ===")
        print(f"  DEV-fitted k_W={best_k_w:.2f}, k_raw={best_k_raw:.2f}, rel_k={rel_k_w}, k(p)={slope:.2f}*p+{intercept:.2f}, abstain_floor={p_floor:.4f}")
        print(f"  Atlas fresh_holdout (W): feas={interval_atlas['w_metric']['fresh_holdout']['feasible_rate']:.3f}, med_kmin={interval_atlas['w_metric']['fresh_holdout']['median_kmin']}, blockers_hi={interval_atlas['w_metric']['fresh_holdout']['upper_blocker_counts']}")
        print(f"  fresh_holdout fixed_dev : H1={fh_fix['hit1_full']:.3f} root={fh_fix['stayed_root_rate']:.3f} wrE={fh_fix['wrong_entity_rate']:.3f}")
        print(f"  fresh_holdout part_cond : H1={fh_part['hit1_full']:.3f} root={fh_part['stayed_root_rate']:.3f} wrE={fh_part['wrong_entity_rate']:.3f}")
        print(f"  fresh_holdout abstain_cb: H1={fh_abs['hit1_full']:.3f} exec_H1={fh_abs['hit1_on_executed']:.3f} abst={fh_abs['abstain_rate']:.3f} wrE={fh_abs['wrong_entity_rate']:.3f}")

    out_path = ARTIFACTS / "stream2_adaptive_energy_results.json"
    out_path.write_text(json.dumps(all_out, indent=2), encoding="utf-8")
    print(f"Saved -> {out_path}")


if __name__ == "__main__":
    main()
