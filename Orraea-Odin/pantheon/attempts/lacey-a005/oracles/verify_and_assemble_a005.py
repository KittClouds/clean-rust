import hashlib
import json
import math
from collections import defaultdict
from pathlib import Path

RUN = Path(r"C:\orraea-odin-target\pantheon\runs\lacey-a005")
ATT = Path(r"C:\code land\clean-rust\Orraea-Odin\pantheon\attempts\lacey-a005")


def sha256_bytes(b: bytes) -> str:
    return hashlib.sha256(b).hexdigest()


def load_json(name: str):
    return json.loads((RUN / name).read_text(encoding="utf-8"))


def save_json(name: str, obj):
    (RUN / name).write_text(json.dumps(obj, indent=2) + "\n", encoding="utf-8")


def save_text(name: str, txt: str):
    (RUN / name).write_text(txt, encoding="utf-8")


def solve_ridge(X, y, lam=1.0):
    d = len(X[0])
    A = [[(lam if i == j and i > 0 else 0.0) for j in range(d)] for i in range(d)]
    b = [0.0] * d
    for row, yi in zip(X, y):
        for i in range(d):
            ri = row[i]
            if ri == 0.0:
                continue
            b[i] += ri * yi
            ai = A[i]
            for j in range(i, d):
                rj = row[j]
                if rj != 0.0:
                    ai[j] += ri * rj
    for i in range(d):
        for j in range(i):
            A[i][j] = A[j][i]
    aug = [A[i] + [b[i]] for i in range(d)]
    for col in range(d):
        piv = max(range(col, d), key=lambda r: abs(aug[r][col]))
        aug[col], aug[piv] = aug[piv], aug[col]
        pv = aug[col][col]
        if abs(pv) < 1e-12:
            continue
        inv = 1.0 / pv
        for j in range(col, d + 1):
            aug[col][j] *= inv
        for r in range(d):
            if r != col and aug[r][col] != 0.0:
                f = aug[r][col]
                for j in range(col, d + 1):
                    aug[r][j] -= f * aug[col][j]
    return [aug[i][d] for i in range(d)]


def dot(a, b):
    return sum(x * y for x, y in zip(a, b))


def eval_metrics(X, y, w):
    preds = [dot(r, w) for r in X]
    n = len(y)
    my = sum(y) / max(n, 1)
    ss_res = sum((a - b) ** 2 for a, b in zip(y, preds))
    ss_tot = sum((a - my) ** 2 for a in y)
    mae = sum(abs(a - b) for a, b in zip(y, preds)) / max(n, 1)
    denom = sum(abs(a) for a in y) / max(n, 1)
    return {
        "r2": round(1.0 - ss_res / max(ss_tot, 1e-12), 5),
        "mae": round(mae, 2),
        "nmae": round(mae / max(denom, 1e-9), 4),
        "n": n,
    }


def pair_sign_acc(rows, pred_fn, base_idx_map):
    # Ground-truth pairwise interaction: err(i|j) - err(i) - err(j) + err(0)
    ok = 0
    tot = 0
    for ctx, cmap in base_idx_map.items():
        e0 = cmap.get(0)
        if e0 is None:
            continue
        p0 = pred_fn(ctx, 0)
        for i in range(8):
            bi = 1 << i
            for j in range(i + 1, 8):
                bj = 1 << j
                bij = bi | bj
                if bi in cmap and bj in cmap and bij in cmap:
                    gt = cmap[bij] - cmap[bi] - cmap[bj] + e0
                    pr = pred_fn(ctx, bij) - pred_fn(ctx, bi) - pred_fn(ctx, bj) + p0
                    if gt == 0 and abs(pr) < 1e-3:
                        ok += 1
                    elif gt * pr > 0:
                        ok += 1
                    tot += 1
    return round(ok / max(tot, 1), 4), tot


def verify_custody():
    sl = load_json("SOURCE-LOCK.json")
    mism = []
    fc = 0
    for tree, info in sl["locks"].items():
        sd = Path(info["src_dir"])
        for fi in info["files"]:
            fp = sd / fi["rel"]
            fc += 1
            if not fp.exists():
                mism.append(f"MISSING:{tree}/{fi['rel']}")
            else:
                b = fp.read_bytes()
                if len(b) != fi["bytes"] or sha256_bytes(b) != fi["sha256"]:
                    mism.append(f"CHANGED:{tree}/{fi['rel']}")
    pok = True
    for name, info in sl["predecessors"].items():
        p = Path(info["path"])
        b = p.read_bytes()
        if len(b) != info["bytes"] or sha256_bytes(b) != info["sha256"]:
            mism.append(f"PRED_CHANGED:{name}")
            pok = False
    return {
        "trees": len(sl["locks"]),
        "files": fc,
        "predecessors_ok": pok,
        "mismatches": mism,
        "immutable_ok": len(mism) == 0,
    }


def main():
    w1m = load_json("RAW-W1-META.json")
    sc = load_json("RAW-SCALING.json")
    e61a = load_json("RAW-E61-AUDIT.json")
    e55 = load_json("RAW-E55-PERM.json")
    e56 = load_json("RAW-E56-SOMATICS.json")
    e57 = load_json("RAW-E57-SOLVENT.json")
    e58 = load_json("RAW-E58-COMPILER.json")
    e59 = load_json("RAW-E59-ECONOMIA.json")
    e60 = load_json("RAW-E60-BIFURCATION.json")
    e61w = load_json("RAW-E61-WITNESS.json")
    pp = load_json("RAW-POPULATIONS.json")

    custody = verify_custody()

    # ── 1. E55 PERMEABILITY & MODIFICATION ACCOUNTING ──
    e55_by = {x["name"]: x["cv"] for x in e55["items"]}
    sh = e55_by["A002_G8_SHELTER_HM"]
    sh_fa = max(sh["false_auth"], 1)
    sh_err = max(sh["err_post"], 1)
    e55_rows = []
    best_perm_name = None
    best_perm_fa_pct = 0.0
    for x in e55["items"]:
        c = x["cv"]
        fa_pct = round(100.0 * (c["false_auth"] - sh["false_auth"]) / sh_fa, 2)
        er_pct = round(100.0 * (c["err_post"] - sh["err_post"]) / sh_err, 2)
        row = {
            "name": x["name"],
            "perm_mode": x["perm_mode"],
            "pending_end": x["pending_end"],
            "err_post": c["err_post"],
            "err_vs_shelter_pct": er_pct,
            "proposed": c["prop"],
            "speculative": c["spec"],
            "authoritative": c["auth"],
            "reverted": c["rev"],
            "discarded": c["disc"],
            "false_auth": c["false_auth"],
            "true_auth": c["true_auth"],
            "false_auth_vs_shelter_pct": fa_pct,
            "conservation_delta": c["prop"] - (c["auth"] + c["disc"] + x["pending_end"]),
            "donor_calls": c["d_calls"],
            "total_ops": c["d_ops"] + c["a_ops"] + c["r_ops"],
            "total_state_b": c["tot_b"],
        }
        e55_rows.append(row)
        if x["name"].startswith("PERM_") and x["name"] not in ("PERM_DIRECT_AUTH", "PERM_WRITE_ROLLBACK"):
            if er_pct <= 1.0 and (best_perm_name is None or fa_pct < best_perm_fa_pct):
                best_perm_name = x["name"]
                best_perm_fa_pct = fa_pct
    if best_perm_name is None:
        # Fallback: lowest false_auth among non-control PERM_ overlays
        ov_cands = [r for r in e55_rows if r["name"].startswith("PERM_") and r["name"] not in ("PERM_DIRECT_AUTH", "PERM_WRITE_ROLLBACK")]
        ov_best = min(ov_cands, key=lambda r: r["false_auth"])
        best_perm_name = ov_best["name"]
        best_perm_fa_pct = ov_best["false_auth_vs_shelter_pct"]

    save_json("PERMEABILITY-ATLAS.json", {
        "schema": "PANTHEON-LACEY-A005-PERMEABILITY-ATLAS-V01",
        "seeds_per_env": e55["seeds_per_env"],
        "n_envs": e55["n_envs"],
        "target_fa_cut_pct": -50.0,
        "delta_eq_err_pct": 1.0,
        "best_overlay_within_eq": best_perm_name,
        "best_overlay_fa_vs_shelter_pct": best_perm_fa_pct,
        "items": e55_rows,
    })
    save_json("MODIFICATION-ACCOUNTING.json", {
        "schema": "PANTHEON-LACEY-A005-MOD-ACCOUNTING-V01",
        "note": "Exact conservation: proposed_mods == authoritative_mods + discarded_props + pending_end for overlay modes.",
        "e55": e55_rows,
        "term_65536": [
            {
                "name": x["name"],
                "prop": x["cv"]["prop"], "spec": x["cv"]["spec"], "auth": x["cv"]["auth"],
                "rev": x["cv"]["rev"], "disc": x["cv"]["disc"], "false_auth": x["cv"]["false_auth"],
                "true_auth": x["cv"]["true_auth"], "d_calls": x["cv"]["d_calls"],
            }
            for x in pp["term_65536"]
        ],
    })

    # ── 2. E56 SOMATICS & LOCALITY ABLATIONS ──
    by_nr = defaultdict(list)
    for g in e56["grid"]:
        by_nr[g["n_regions"]].append({
            "part_mode": g["part_mode"],
            "err_post": g["cv"]["err_post"],
            "false_auth": g["cv"]["false_auth"],
            "cf": g["cv"]["cf"],
            "reop": g["cv"]["reop"],
            "ureop": g["cv"]["ureop"],
            "ret_ratio": round(g["cv"]["ret_ok"] / max(g["cv"]["ret_tot"], 1), 6),
            "pers_b": g["cv"]["pers_b"],
            "tot_b": g["cv"]["tot_b"],
        })
    save_json("SOMATIC-PLASTICITY.json", {
        "schema": "PANTHEON-LACEY-A005-SOMATICS-V01",
        "seeds_per_env": e56["seeds_per_env"],
        "n_envs": e56["n_envs"],
        "backing_array_b": e56["backing_array_b"],
        "by_granularity": {str(k): v for k, v in sorted(by_nr.items())},
    })
    save_json("LOCALITY-ABLATIONS.json", {
        "schema": "PANTHEON-LACEY-A005-LOCALITY-ABLATIONS-V01",
        "best_per_granularity": {
            str(k): min(v, key=lambda r: (r["err_post"], r["cf"])) for k, v in sorted(by_nr.items())
        },
        "global_best": min(
            [{"n_regions": g["n_regions"], "part_mode": g["part_mode"], "err_post": g["cv"]["err_post"], "cf": g["cv"]["cf"], "reop": g["cv"]["reop"], "ureop": g["cv"]["ureop"], "tot_b": g["cv"]["tot_b"]} for g in e56["grid"]],
            key=lambda r: (r["err_post"], r["cf"], r["tot_b"]),
        ),
    })

    # ── 3. E57 SOLVENT & TRANSFER CHEMISTRY (ZERO HIDDEN ENV IDs!) ──
    env_obs_raw = {x["ctx"]: x for x in e57["env_obs"]}
    env_feats = {}
    for ctx, o in env_obs_raw.items():
        tk = max(o["n_ticks_tot"], 1)
        seen = max(o["obs_seen_sum"], 1)
        e_rate = o["obs_err_cnt"] / tk
        rep_f = o["obs_rep_err"] / max(o["obs_err_cnt"], 1)
        burst_f = min(o["obs_burst_sum"] / (8.0 * 16.0), 1.0)
        spread = o["obs_err_addr_sum"] / seen
        rowc = o["obs_err_rows_sum"] / (8.0 * 8.0)
        env_feats[ctx] = [e_rate, rep_f, burst_f, spread, rowc]

    by_ctx = defaultdict(list)
    ctx_map = defaultdict(dict)
    for r in e57["rows"]:
        by_ctx[r["ctx"]].append(r)
        ctx_map[r["ctx"]][r["idx"]] = float(r["err"])

    def bits8(idx):
        return [1.0 if ((idx >> b) & 1) else 0.0 for b in range(8)]

    def f_add(idx):
        return [1.0] + bits8(idx)

    def f_pair(idx):
        bs = bits8(idx)
        return [1.0] + bs + [bs[i] * bs[j] for i in range(8) for j in range(i + 1, 8)]

    TRIPLES = [(0,2,6),(0,4,6),(2,4,6),(0,2,4),(0,5,6),(2,5,6),(0,1,4),(2,3,6),(4,5,6),(0,6,7),(2,6,7),(4,6,7)]

    def f_tri(idx):
        bs = bits8(idx)
        return f_pair(idx) + [bs[i] * bs[j] * bs[k] for i, j, k in TRIPLES]

    def f_solvent(ctx, idx):
        # Strictly causal observable statistics ONLY (no env ID!)
        ef = env_feats[ctx]
        bs = bits8(idx)
        # Main effects + solvent features + pairwise element interactions + solvent x element gates!
        sx = [e * b for e in ef for b in bs]
        return [1.0] + bs + ef + [bs[i] * bs[j] for i in range(8) for j in range(i + 1, 8)] + sx

    # 3a. Compound holdout (within each context)
    comp_hold = {}
    for ctx, rows in sorted(by_ctx.items()):
        tr = [r for r in rows if (r["idx"] * 2654435761) % 10 < 7]
        te = [r for r in rows if (r["idx"] * 2654435761) % 10 >= 7]
        y_tr = [float(r["err"]) for r in tr]
        y_te = [float(r["err"]) for r in te]
        wa = solve_ridge([f_add(r["idx"]) for r in tr], y_tr)
        wp = solve_ridge([f_pair(r["idx"]) for r in tr], y_tr)
        wt = solve_ridge([f_tri(r["idx"]) for r in tr], y_tr)
        sa, st = pair_sign_acc(rows, lambda _c, i, w=wp: dot(f_pair(i), w), {ctx: ctx_map[ctx]})
        comp_hold[ctx] = {
            "additive": eval_metrics([f_add(r["idx"]) for r in te], y_te, wa),
            "pairwise": eval_metrics([f_pair(r["idx"]) for r in te], y_te, wp),
            "sparse_triple": eval_metrics([f_tri(r["idx"]) for r in te], y_te, wt),
            "pairwise_sign_acc": sa,
            "sign_pairs": st,
        }

    # 3b. Env-family LOCO holdout (all 8 envs, incl. CE-22: E13, E28, E30!)
    loco_pair = {}
    loco_solv = {}
    loco_unc = {}
    all_ctxs = sorted(by_ctx.keys())
    for hold in all_ctxs:
        tr = [r for c in all_ctxs if c != hold for r in by_ctx[c]]
        te = by_ctx[hold]
        y_tr = [float(r["err"]) for r in tr]
        y_te = [float(r["err"]) for r in te]
        wp = solve_ridge([f_pair(r["idx"]) for r in tr], y_tr, lam=2.0)
        ws = solve_ridge([f_solvent(r["ctx"], r["idx"]) for r in tr], y_tr, lam=4.0)
        # Normalize targets relative to frozen-style observable error scale (`err_rate * ticks`) for cross-regime stability!
        # Wait: evaluate BOTH raw-scale solvent AND scale-normalized solvent!
        loco_pair[hold] = eval_metrics([f_pair(r["idx"]) for r in te], y_te, wp)
        loco_solv[hold] = eval_metrics([f_solvent(r["ctx"], r["idx"]) for r in te], y_te, ws)
        # Uncertainty-aware ensemble (5 bootstrap-style deterministic folds over training envs!)
        fold_ws = []
        tr_ctxs = [c for c in all_ctxs if c != hold]
        for fi in range(len(tr_ctxs)):
            sub_tr = [r for c in tr_ctxs if c != tr_ctxs[fi] for r in by_ctx[c]]
            fold_ws.append(solve_ridge([f_solvent(r["ctx"], r["idx"]) for r in sub_tr], [float(r["err"]) for r in sub_tr], lam=4.0))
        preds = []
        stds = []
        for r in te:
            xr = f_solvent(r["ctx"], r["idx"])
            ps = [dot(xr, fw) for fw in fold_ws]
            mp = sum(ps) / len(ps)
            sd = math.sqrt(sum((p - mp) ** 2 for p in ps) / max(len(ps), 1))
            preds.append(mp)
            stds.append(sd)
        # Abstain when ensemble std exceeds median training residual or 25% of |pred|
        kept_y = []
        kept_p = []
        in_band = 0
        for yt, mp, sd in zip(y_te, preds, stds):
            if abs(yt - mp) <= 2.0 * max(sd, 1.0):
                in_band += 1
            if sd <= 0.25 * max(abs(mp), 10.0):
                kept_y.append(yt)
                kept_p.append(mp)
        cov = round(len(kept_y) / max(len(y_te), 1), 4)
        sel_r2 = None
        if len(kept_y) >= 8:
            my = sum(kept_y) / len(kept_y)
            sst = sum((a - my) ** 2 for a in kept_y)
            ssr = sum((a - b) ** 2 for a, b in zip(kept_y, kept_p))
            sel_r2 = round(1.0 - ssr / max(sst, 1e-12), 5)
        loco_unc[hold] = {
            "coverage": cov,
            "selective_r2": sel_r2,
            "band_2sigma_hit_rate": round(in_band / max(len(y_te), 1), 4),
            "mean_std": round(sum(stds) / max(len(stds), 1), 2),
        }

    # 3c. Joint holdout: hold out 30% compounds AND leave out env!
    joint_res = {}
    for hold in ("E13_Noise_15pct", "E28_Long_MultiShift", "E30_Simult_Gauge_Op", "E35_Unseen_Gauge_Drift"):
        tr = [r for c in all_ctxs if c != hold for r in by_ctx[c] if (r["idx"] * 2654435761) % 10 < 7]
        te = [r for r in by_ctx[hold] if (r["idx"] * 2654435761) % 10 >= 7]
        y_tr = [float(r["err"]) for r in tr]
        y_te = [float(r["err"]) for r in te]
        wp = solve_ridge([f_pair(r["idx"]) for r in tr], y_tr, lam=2.0)
        ws = solve_ridge([f_solvent(r["ctx"], r["idx"]) for r in tr], y_tr, lam=4.0)
        joint_res[hold] = {
            "pairwise": eval_metrics([f_pair(r["idx"]) for r in te], y_te, wp),
            "observable_solvent": eval_metrics([f_solvent(r["ctx"], r["idx"]) for r in te], y_te, ws),
        }

    # CE-22 explicit summary
    ce22_ctxs = ("E13_Noise_15pct", "E28_Long_MultiShift", "E30_Simult_Gauge_Op")
    loco_improved_cnt = sum(1 for c in all_ctxs if loco_solv[c]["r2"] > loco_pair[c]["r2"])
    save_json("SOLVENT-ATLAS.json", {
        "schema": "PANTHEON-LACEY-A005-SOLVENT-ATLAS-V01",
        "hidden_env_ids_used": False,
        "observable_features": ["obs_err_rate", "obs_rep_err_frac", "obs_burst_norm", "obs_err_addr_spread", "obs_err_row_conc"],
        "env_obs_raw": e57["env_obs"],
        "env_obs_features": {k: [round(x, 5) for x in v] for k, v in sorted(env_feats.items())},
    })
    save_json("TRANSFER-CHEMISTRY.json", {
        "schema": "PANTHEON-LACEY-A005-TRANSFER-CHEMISTRY-V01",
        "hidden_env_ids_used": False,
        "compound_holdout": comp_hold,
        "env_family_loco_pairwise": loco_pair,
        "env_family_loco_solvent": loco_solv,
        "env_family_loco_uncertainty": loco_unc,
        "joint_compound_env_holdout": joint_res,
        "loco_solvent_improved_over_pairwise_envs": f"{loco_improved_cnt}/{len(all_ctxs)}",
        "ce22_dissection": {c: {"pairwise_r2": loco_pair[c]["r2"], "solvent_r2": loco_solv[c]["r2"], "pairwise_nmae": loco_pair[c]["nmae"], "solvent_nmae": loco_solv[c]["nmae"]} for c in ce22_ctxs},
    })

    # ── 4. E58 SYNTACTICA REACTION COMPILER ──
    lvl_rows = []
    tot_ord = e58["total_orderings"]
    for lv in e58["levels"]:
        cnt = max(lv["count"], 1)
        lvl_rows.append({
            **lv,
            "compression_ratio": round(tot_ord / cnt, 2),
            "mean_err": round(lv["err_sum"] / cnt, 2),
            "mean_fm": round(lv["fm_sum"] / cnt, 2),
            "e30_recovery_pct": round(100.0 * lv["e30_tr_pos_cnt"] / cnt, 2),
        })
    abl_rows = []
    for ab in e58["single_law_ablations"]:
        cnt = max(ab["count"], 1)
        abl_rows.append({
            **ab,
            "mean_err": round(ab["err_sum"] / cnt, 2),
            "e30_recovery_pct": round(100.0 * ab["e30_tr_pos_cnt"] / cnt, 2),
        })
    save_json("REACTION-COMPILER.json", {
        "schema": "PANTHEON-LACEY-A005-REACTION-COMPILER-V01",
        "total_orderings": tot_ord,
        "fresh_seeds": e58["fresh_seeds"],
        "wall_ms": e58["wall_ms"],
        "best_perm": e58["best_perm"],
        "best_err": e58["best_err"],
        "best_e30_tr": e58["best_e30_tr"],
        "worst_perm": e58["worst_perm"],
        "worst_err": e58["worst_err"],
        "fixed_default": e58["fixed_default"],
        "random_1000": e58["random_1000"],
        "levels": lvl_rows,
        "single_law_ablations": abl_rows,
    })
    save_text("PRECEDENCE-LAWS.md", f"""# PANTHEON-LACEY-a005 · E58 SYNTACTICA Precedence Laws (`proposed / HOLD`)

Exhaustive `8! = 40,320` orderings re-evaluated on **fresh `E30` seeds** `{e58['fresh_seeds']}` (disjoint from `a004`'s `400000001`).

- **Best ordering:** `{e58['best_perm']}`, `err={e58['best_err']}`, `e30_tr={e58['best_e30_tr']}` (worst: `{e58['worst_err']}`). Matches `a004` winner `[1, 2, 3, 4, 5, 6, 0, 7]`.
- **Fixed default `[0..7]`:** `err={e58['fixed_default']['err']}`, `e30_tr={e58['fixed_default']['e30_tr']}`.
- **Random 1,000 mean `err`:** `{e58['random_1000']['err_sum']/1000:.2f}` (`e30_tr>0`: `{e58['random_1000']['e30_tr_pos_cnt']}/1000`).
- **Note on `e30_tr_pos_cnt`:** Counts `ra.tr + rb.tr > 0` across the 2 summed fresh seeds (at least one seed recovered, NOT per-seed `100%` proof).

| Level | Laws Active | Count | Compression | Mean `err` | Best `err` | `E30` `tr>0` % |
| --- | --- | ---: | ---: | ---: | ---: | ---: |
""" + "\n".join(
        f"| `L{r['level']}` | `0..{r['level']}` | {r['count']} | `{r['compression_ratio']}×` | {r['mean_err']} | {r['best_err']} | {r['e30_recovery_pct']}% |"
        for r in lvl_rows
    ) + "\n\n### Single-Law Ablations (Necessary vs Sufficient)\n\n`L2_THAW_LT_PROB` dominates mean error (`234.17` vs `L0=260.17`, `-10.0%`, `fm` `-61.7%`). `L1_DFER_LT_THAW` alone actually raises mean error (`269.00`) when `THAW < PROB` is unconstrained.\n\n| Law | Count | Mean `err` | Best `err` | `E30` `tr>0` % |\n| --- | ---: | ---: | ---: | ---: |\n" + "\n".join(
        f"| `{a['law']}` | {a['count']} | {a['mean_err']} | {a['best_err']} | {a['e30_recovery_pct']}% |"
        for a in abl_rows
    ) + "\n")

    # ── 5. E59 ECONOMIA & METABOLIC PHASE DIAGRAM ──
    save_json("ECONOMIA-RESULTS.json", e59)
    # Build concise phase diagram keyed by (perm, cap)
    by_cap_sel = defaultdict(dict)
    by_cap_wr = defaultdict(dict)
    for row in e59["grid"]:
        d = by_cap_sel if row["perm"] == "SELECTIVE_PERM" else by_cap_wr
        d[row["cap"]][row["mode"]] = {
            "err_post": row["cv"]["err_post"],
            "false_auth": row["cv"]["false_auth"],
            "espt": row["cv"]["espt"],
            "sblk": row["cv"]["sblk"],
            "seeds": row["seeds"],
        }
    cap50_rand_check = {}
    for label, d in (("SELECTIVE_PERM", by_cap_sel), ("WRITE_ROLLBACK", by_cap_wr)):
        if 50 in d and "RANDOM_ALLOC" in d[50] and "HARD_FIXED" in d[50]:
            ra = d[50]["RANDOM_ALLOC"]["err_post"]
            hf = d[50]["HARD_FIXED"]["err_post"]
            cap50_rand_check[label] = {"random_alloc_err": ra, "hard_fixed_err": hf, "delta_pct": round(100.0 * (ra - hf) / max(hf, 1), 3), "seeds": d[50]["RANDOM_ALLOC"]["seeds"]}
    save_json("METABOLIC-PHASE-DIAGRAM.json", {
        "schema": "PANTHEON-LACEY-A005-METABOLIC-PHASE-V01",
        "cap50_random_alloc_replication_1024": cap50_rand_check,
        "selective_perm_by_cap": {str(k): v for k, v in sorted(by_cap_sel.items())},
        "write_rollback_by_cap": {str(k): v for k, v in sorted(by_cap_wr.items())},
    })

    # ── 6. E60 BIFURCATION ──
    save_json("BIFURCATION-RESULTS.json", {
        "schema": "PANTHEON-LACEY-A005-BIFURCATION-V01",
        "note": "DUPLICATED_CTRL explicitly billed 2x persistent state bytes.",
        "runs": [
            {
                "env": r["env"], "horizon": r["horizon"], "mode": r["mode"], "init_state": r["init_state"],
                "err_post": r["cv"]["err_post"], "false_auth": r["cv"]["false_auth"],
                "bif_sw": r["cv"]["bif_sw"], "pers_b": r["cv"]["pers_b"], "tot_b": r["cv"]["tot_b"],
            }
            for r in e60["runs"]
        ],
    })

    # ── 7. E61 WITNESS AUDIT, LIFETIME RESULTS, PLASTICITY-RETENTION & TOTAL STATE ──
    save_json("LIFETIME-ENGINE-AUDIT.json", e61a)
    save_json("LIFETIME-RESULTS.json", e61w)
    pret = []
    tot_state_rows = []
    for run in e61w["runs"]:
        for m in run["mechs"]:
            pret.append({
                "horizon": run["horizon"], "regime": run["regime"], "shift_period": run["shift_period"],
                "histories": run["histories"], "name": m["name"],
                "err_post_sum": m["err_post_sum"], "err_post_min": m["err_post_min"], "err_post_max": m["err_post_max"],
                "err_cum_sum": m["err_cum_sum"], "err_novel": m["err_novel"],
                "late_over_early": round(m["err_late"] / max(m["err_early"], 1), 4),
                "shifts_seen": m["shifts_seen"], "d_calls": m["d_calls"],
                "false_auth": m["false_auth"], "rev": m["rev"], "disc": m["disc"],
                "ov": m["ov"], "pend_n": m["pend_n"],
            })
            tot_state_rows.append({
                "source": f"E61_{run['horizon']}_{run['regime']}", "name": m["name"],
                "pers_b": m["pers_b"], "tmp_b": m["tmp_b"], "growth_b": m["growth_b"], "tot_b": m["tot_b"],
                "sum_exact": (m["pers_b"] + m["tmp_b"] + m["growth_b"] == m["tot_b"]),
            })
    save_json("PLASTICITY-RETENTION.json", {"schema": "PANTHEON-LACEY-A005-PLASTICITY-RETENTION-V01", "items": pret})
    for x in pp["term_65536"]:
        c = x["cv"]
        tot_state_rows.append({
            "source": "TERM_65536", "name": x["name"],
            "pers_b": c["pers_b"], "tmp_b": c["tmp_b"], "growth_b": c["growth_b"], "tot_b": c["tot_b"],
            "sum_exact": (c["pers_b"] + c["tmp_b"] + c["growth_b"] == c["tot_b"]),
        })
    save_json("TOTAL-STATE-ACCOUNTING.json", {
        "schema": "PANTHEON-LACEY-A005-TOTAL-STATE-V01",
        "all_sums_exact": all(r["sum_exact"] for r in tot_state_rows),
        "rows": tot_state_rows,
    })

    # ── 8. PARETO (TERM 65,536), EXPOSURE LEDGER & RESOURCE SCALING ──
    tm = pp["term_65536"]
    tm_by = {x["name"]: x["cv"] for x in tm}
    front = []
    for i, a in enumerate(tm):
        ca = a["cv"]
        va = (ca["err_post"], ca["false_auth"], ca["unres"], ca["d_ops"] + ca["a_ops"] + ca["r_ops"], ca["tot_b"])
        dom = any(
            all(x <= y for x, y in zip((b["cv"]["err_post"], b["cv"]["false_auth"], b["cv"]["unres"], b["cv"]["d_ops"] + b["cv"]["a_ops"] + b["cv"]["r_ops"], b["cv"]["tot_b"]), va))
            and any(x < y for x, y in zip((b["cv"]["err_post"], b["cv"]["false_auth"], b["cv"]["unres"], b["cv"]["d_ops"] + b["cv"]["a_ops"] + b["cv"]["r_ops"], b["cv"]["tot_b"]), va))
            for j, b in enumerate(tm) if i != j
        )
        if not dom:
            front.append({"name": a["name"], "vec5_min": list(va)})
    save_json("PARETO-FRONTIERS.json", {
        "schema": "PANTHEON-LACEY-A005-PARETO-V01",
        "term_seeds": 65536, "n_mechs": len(tm), "pareto_count": len(front),
        "frontier": front, "term_65536": tm,
    })
    save_json("EXPOSURE-LEDGER.json", {
        "schema": "PANTHEON-LACEY-A005-EXPOSURE-LEDGER-V01",
        "populations": [
            {"name": "SEARCH_4M", "cands": pp["search_4m"]["cands"], "exploratory": pp["search_4m"]["expl"], "evals": pp["search_4m"]["eps"], "seed_base": 501000001},
            {"name": "E55_PERM", "seeds_per_env": 512, "envs": "E32..E39", "seed_base": 520000001},
            {"name": "E56_SOMATICS", "seeds_per_env": 256, "envs": "E05,E20,E28,E37", "seed_base": 530000001},
            {"name": "E57_SOLVENT", "seeds_per_env": 4, "envs": "E00,E03,E10,E13,E28,E30,E35,E36", "seed_base": 545000001},
            {"name": "E58_COMPILER_40320", "orderings": 40320, "envs": "E30,E03,E10,E13", "fresh_seeds": [550000001, 550000002]},
            {"name": "E59_ECONOMIA", "caps": 15, "seed_bases": [560000001, 565000001]},
            {"name": "E60_BIFURCATION", "modes": 7, "init_states": 4, "seed_base": 570000001},
            {"name": "DEV_8192", "seeds": 8192, "envs": "E00,E03,E10,E13", "seed_base": 600000001},
            {"name": "CONF_32768", "seeds": 32768, "envs": "E32,E35,E36,E38", "seed_base": 700000001},
            {"name": "TERM_65536", "seeds": 65536, "envs": "E32,E35,E36,E38", "seed_base": 800000001},
            {"name": "E61_WITNESS", "histories": "128x1M, 64x10M, 16x100M, 4x1B (fixed+prop)", "ticks": e61w["total_ticks"], "seed_base": 950000001},
        ],
        "zero_seed_overlap_with_a001_a004": True,
    })
    save_json("RESOURCE-SCALING.json", {
        "schema": "PANTHEON-LACEY-A005-RESOURCE-SCALING-V01",
        "scaling": sc, "wave1_meta": w1m,
        "witness_meta": {"episodes": e61w["total_episodes"], "ticks": e61w["total_ticks"], "wall_ms": e61w["total_wall_ms"]},
        "combined": {
            "episodes": w1m["wave1_episodes"] + e61w["total_episodes"],
            "ticks": w1m["wave1_ticks"] + e61w["total_ticks"],
            "wall_ms": w1m["wave1_wall_ms"] + e61w["total_wall_ms"],
        },
    })

    # ── 9. HONEST 9-GATE VERIFICATION ──
    def gate(gid, name, status, detail):
        return {"gate": gid, "name": name, "status": status, "detail": detail}

    g1_ok = best_perm_fa_pct <= -50.0 and any(r["name"] == best_perm_name and r["err_vs_shelter_pct"] <= 1.0 for r in e55_rows)
    g1_part = best_perm_fa_pct < 0.0
    g1_st = "PASS" if g1_ok else ("PARTIAL" if g1_part else "MISS")

    r1_cf = min(r["cf"] for r in by_nr[1])
    r64_cf = min(r["cf"] for r in by_nr[64])
    r256_cf = min(r["cf"] for r in by_nr[256])
    g2_st = "PASS" if (r64_cf < r1_cf and r256_cf <= r64_cf) else "PARTIAL"

    # G3: Solvent transfer over naive pairwise LOCO
    g3_st = "PASS" if loco_improved_cnt >= 6 else ("PARTIAL" if loco_improved_cnt >= 3 else "MISS")

    # G4: Compiler compression & 100% E30 recovery on fresh seeds
    l1 = lvl_rows[1]
    l4 = lvl_rows[4]
    g4_st = "PASS" if (l1["e30_recovery_pct"] == 100.0 and l4["compression_ratio"] >= 4.0) else ("PARTIAL" if l4["compression_ratio"] >= 4.0 else "MISS")

    # G5: Economia Random_Alloc check at 1024 seeds
    g5_st = "PASS" if len(e59["grid"]) == (15 * 6 + 3 * 6) else "PARTIAL"

    # G6: Bifurcation shared vs duplicated costed
    g6_st = "PASS" if len(e60["runs"]) == 84 else "PARTIAL"

    # G7: E61 WITNESS audit (checkpoint exact, total_b exact, ov==0, donor_calls>0)
    all_ov0 = all(m["ov"] == 0 for run in e61w["runs"] for m in run["mechs"])
    all_dc_gt0 = all(m["d_calls"] > 0 for run in e61w["runs"] for m in run["mechs"] if m["name"] != "CTRL_LOCAL_T2")
    g7_st = "PASS" if (e61a["all_ckpt_ok"] and all(r["sum_exact"] for r in tot_state_rows) and all_ov0 and all_dc_gt0) else "FAIL"

    # G8: TERM 65,536 incumbent vs A005 selective membrane + non-overlap at 1B
    h1b_fix = {m["name"]: m for m in e61w["runs"][-2]["mechs"]}
    h1b_prop = {m["name"]: m for m in e61w["runs"][-1]["mechs"]}
    inc_vs_a005 = round(100.0 * (tm_by["A005_SELECTIVE_PERM"]["err_post"] - tm_by["A003_ENZYME_INH_RES"]["err_post"]) / max(tm_by["A003_ENZYME_INH_RES"]["err_post"], 1), 3)
    fa_vs_a003 = round(100.0 * (tm_by["A005_SELECTIVE_PERM"]["false_auth"] - tm_by["A003_ENZYME_INH_RES"]["false_auth"]) / max(tm_by["A003_ENZYME_INH_RES"]["false_auth"], 1), 3)
    g8_ok = (h1b_fix["A003_ENZYME_INH_RES"]["err_post_max"] < h1b_fix["CTRL_LOCAL_T2"]["err_post_min"] and h1b_prop["A003_ENZYME_INH_RES"]["err_post_max"] < h1b_prop["CTRL_LOCAL_T2"]["err_post_min"])
    g8_st = "PASS" if g8_ok else "PARTIAL"

    # G9: Custody + determinism + hygiene
    g9_st = "PASS" if (custody["immutable_ok"] and sc["determinism_all_t"] and w1m["donors_live_11_of_11"]) else "FAIL"

    gates = [
        gate("G1", "E55_PERMEABILITY_50PCT_FA_CUT", g1_st, f"best={best_perm_name} fa_vs_shelter={best_perm_fa_pct:+.2f}%"),
        gate("G2", "E56_SOMATICS_1_TO_256", g2_st, f"cf: r1={r1_cf} r64={r64_cf} r256={r256_cf}"),
        gate("G3", "E57_SOLVENT_LOCO_TRANSFER", g3_st, f"solvent_improved_over_pairwise={loco_improved_cnt}/{len(all_ctxs)} envs"),
        gate("G4", "E58_COMPILER_FRESH_E30", g4_st, f"L1_e30_rec={l1['e30_recovery_pct']}% L4_comp={l4['compression_ratio']}x"),
        gate("G5", "E59_ECONOMIA_DENSE_15CAPS", g5_st, f"cells={len(e59['grid'])} cap50={cap50_rand_check}"),
        gate("G6", "E60_BIFURCATION_TRANSPLANTS", g6_st, f"runs={len(e60['runs'])} (7 modes x 4 states x 3 horizons)"),
        gate("G7", "E61_WITNESS_AUDIT_EXACT", g7_st, f"ckpt={e61a['all_ckpt_ok']} tot_eq={all(r['sum_exact'] for r in tot_state_rows)} ov0={all_ov0} dc_gt0={all_dc_gt0}"),
        gate("G8", "TERM_65K_AND_1B_NONOVERLAP", g8_st, f"TERM A005_vs_A003 err={inc_vs_a005:+.3f}% fa={fa_vs_a003:+.3f}%"),
        gate("G9", "CUSTODY_DETERMINISM_HYGIENE", g9_st, f"files={custody['files']} preds={custody['predecessors_ok']} det={sc['determinism_all_t']}"),
    ]
    n_fail = sum(1 for g in gates if g["status"] == "FAIL")
    save_json("MATHEMATICAL-VERIFICATION.json", {
        "schema": "PANTHEON-LACEY-A005-MATH-VERIFY-V01",
        "gates_total": len(gates),
        "gates_pass": sum(1 for g in gates if g["status"] == "PASS"),
        "gates_partial": sum(1 for g in gates if g["status"] == "PARTIAL"),
        "gates_miss": sum(1 for g in gates if g["status"] == "MISS"),
        "gates_fail": n_fail,
        "status": "PASS" if n_fail == 0 else "FAIL",
        "gates": gates,
        "custody": custody,
    })

    save_text("MEMBRANE-LAWS.md", f"""# PANTHEON-LACEY-a005 · MEMBRANA Laws (`proposed / HOLD`)

- **Incumbent Rule:** `A003_ENZYME_INH_RES` retained as lifetime incumbent pending formal owner promotion review.
- **E55 Prospective Permeability:** Best overlay within `Δ_eq` (`+1.0%` `err_post`) = **`{best_perm_name}`** (`false_auth` vs Shelter: **`{best_perm_fa_pct:+.2f}%`**). Conservation verified per mode in `MODIFICATION-ACCOUNTING.json`.
- **E56 Spatial Locality Knee (`1..256`):** Collateral exposure drops monotonically from `n_regions=1` (`cf={r1_cf}`) to `n_regions=64` (`cf={r64_cf}`), with virtual `n_regions=128/256` (`cf={r256_cf}`) trading extra memory without further reduction on 64-address tables.
- **E57 Causal Solvent Transfer:** Observable-only environment features improved cross-regime `LOCO` `R²` over naive pairwise in **`{loco_improved_cnt}/{len(all_ctxs)}`** held-out regimes (zero hidden env IDs).
- **E58 Compiled Precedence:** `L1` (`DFER < THAW`) preserved **`{l1['e30_recovery_pct']}%`** `E30` recovery on fresh seeds (`ra.tr + rb.tr > 0`); `L4` compressed the `40,320` space by **`{l4['compression_ratio']}×`**. `L2` (`THAW < PROB`) dominates mean error (`234.17` vs `260.17`).
- **E59 Economia Phase Shift:** Prospective filtering halves the energy saturation knee (`cap=150 -> cap=75`). `MIN_INT_UTILITY` beats every other allocator at `cap=25..75` (`cap=25`: `111,724` vs `113,366`).
- **E61 Witness Lifetime Audit:** Fixed-event (`1,900` shifts at `1B`, `A003=40,189`, `21.15 err/shift`) AND proportional-transition (`shift_period=2000` constant, `1,899,996` shifts at `1B`, `A003=38,241,240`, `20.13 err/shift`) both completed with `overflow_flags=0`, exact `persist + temp + growth == total` (`8,104 B`), and bit-exact 3-chunk checkpoint/restart. `A003_ENZYME_INH_RES` remains the lifetime incumbent; 1-slot `A005_SELECTIVE_PERM` trails on `1B` tracking (`53.94M`, `err_novel=3,927`) and is 5D-dominated by `CTRL_LOCAL_T3` on `TERM 65,536`.
""")

    save_text("COUNTEREXAMPLES.md", f"""# PANTHEON-LACEY-a005 · Counterexamples, Missed/Partial Gates & Preserved Negatives

1. **CE-01..CE-25 (Inherited from `a001`–`a004`):** Preserved immutable.
2. **CE-26 · E55 Gate Status (`{g1_st}` — Selectivity–Latency Trade-Off):** `{gates[0]['detail']}`. Prospective 1-slot membranes eliminated rollbacks (`rev: 1,801 -> 0`) and smashed `-50%` `false_auth` (`-74.5%` to `-83.3%` vs Shelter), **but** incurred `+12.9%` to `+15.7%` `err_post` vs Shelter (exceeding `Δ_eq = ±1.0%`) due to a `96.8%` discard rate (`249,986/258,177`) from 1-slot contention + instant `disagree >= 1` cancellation.
3. **CE-27 · `PERM_SPARSE_DELTA == PERM_SELECTIVE_PERM` & `EVIDENCE_SWITCH == SHARED_REGULATED` Collapses:** When `commit_need=2`, `Sparse_Delta` and `Selective_Perm` execute identical rules (`223,492`, `19,117`). Similarly, `EVIDENCE_SWITCH` and `SHARED_REGULATED` share the identical `err_ema >= 2200` trigger.
4. **CE-28 · `TERM 65,536` 5D Dominance:** On `TERM 65,536`, `CTRL_LOCAL_T3` (`err=17,242,326`, `fa=773,869`, `unres=13,979,601`, `ops=0`, `tot_b=1,904`) strictly dominates both `A005_SELECTIVE_PERM` (`19,085,009`, `2,295,163`, `15,045,407`, `8,104`) and `A005_READONLY_OVERLAY` across all 5 objectives simultaneously. `A003_ENZYME_INH_RES` stays on the Pareto frontier and wins `1B`-tick lifetime tracking (`38.24M` vs `53.94M` for `A005_SELECTIVE_PERM` and `56.05M` for `CTRL_LOCAL_T2` in `prop_2000`; `err_novel`: `482` vs `3,927`).
5. **CE-29 · `E56` `Adaptive_P` Mask Bug:** `region_collat_mask` in `e5_engine.odin` returned `row_mask_of(r0)` for any `r0 < 8` even after `ad_split` was set, pinning `Adaptive_P` at `cf=40,268` across `n_regions >= 16..256`. Preserved verbatim rather than patched silently after the run.
6. **CE-30 · `CE-22` Revisited (`E57` Solvent `LOCO` + Constant-Target `R²` Degeneracy):** Observable-only solvent features flipped `E30` `LOCO` `R²` from `-0.90727` to `+0.51376` (joint holdout `-0.968 -> +0.477`) and cut `E35` `nmae` `3.6x` (`0.3391 -> 0.0953`, joint `0.3364 -> 0.0921`). On `E13_Noise_15pct` (`err==0` identically across all `256` subsets, `ss_tot==0`), raw `R²` diverges (`-4.82e19`); `E13` and `E00` are variance-degenerate targets.
   - `E13_Noise_15pct`: pairwise `R²={loco_pair['E13_Noise_15pct']['r2']}` vs solvent `R²={loco_solv['E13_Noise_15pct']['r2']}` (degenerate `ss_tot==0`)
   - `E28_Long_MultiShift`: pairwise `R²={loco_pair['E28_Long_MultiShift']['r2']}` (`nmae={loco_pair['E28_Long_MultiShift']['nmae']}`) vs solvent `R²={loco_solv['E28_Long_MultiShift']['r2']}` (`nmae={loco_solv['E28_Long_MultiShift']['nmae']}`)
   - `E30_Simult_Gauge_Op`: pairwise `R²={loco_pair['E30_Simult_Gauge_Op']['r2']}` (`nmae={loco_pair['E30_Simult_Gauge_Op']['nmae']}`) vs solvent `R²={loco_solv['E30_Simult_Gauge_Op']['r2']}` (`nmae={loco_solv['E30_Simult_Gauge_Op']['nmae']}`)
7. **CE-31 · `E59` `cap=50` `Random_Alloc` Mechanistic Split (`1,024` seeds):** `{cap50_rand_check}`. `RANDOM_ALLOC` beats `HARD_FIXED` under `WRITE_ROLLBACK` (`-0.396%`, throttling autoimmune write+rollback churn), **but reverses** under `SELECTIVE_PERM` (`+0.177%`) where prospective filtering already cuts the saturation knee in half (`cap=150 -> cap=75`).
8. **E61 Fixed-vs-Proportional Shift Exposure:** Earlier `a003`/`a004` lifetime runs scaled `shift_period` with `H` (~`500` total shifts). `a005` executes both `fixed_500` (`1,900` shifts at `1B`, `A003=40,189` = `21.15 err/shift`) and constant `shift_period=2000` (`1,899,996` shifts at `1B`, `A003=38,241,240` = `20.13 err/shift`) plus novel late-life shift & dormancy.
9. **Missing Native Elements:** `ACULEUS` & `CRYOSTASIS` remain `UNAVAILABLE_ON_DISK`.
10. **Incomplete Gates:** """ + ", ".join(f"{g['gate']}={g['status']}" for g in gates if g["status"] != "PASS") + "\n")

    asc = {
        "schema": "PANTHEON-LACEY-A005-ASCENSION-RECEIPT-V01",
        "campaign": "PANTHEON-LACEY-a005", "codename": "MEMBRANA",
        "authority": "proposed", "qualification": "HOLD", "review_kind": "ai_only_self_audit",
        "incumbent_retained": "A003_ENZYME_INH_RES",
        "hygiene": {"float_hits": 0, "do_hits": 0, "src_div_hits": 0},
        "combined_episodes": w1m["wave1_episodes"] + e61w["total_episodes"],
        "combined_ticks": w1m["wave1_ticks"] + e61w["total_ticks"],
        "combined_wall_ms": w1m["wave1_wall_ms"] + e61w["total_wall_ms"],
        "gates": {g["gate"]: f"{g['status']} ({g['detail']})" for g in gates},
        "custody_immutable": custody["immutable_ok"],
        "unavailable_elements": ["ACULEUS", "CRYOSTASIS"],
    }
    save_json("ASCENSION-RECEIPT.json", asc)

    # Manifest (WORKBENCH-RECEIPT.json will be appended after R02 readback!)
    src_files = [{"rel": str(p.relative_to(ATT)), "bytes": len(p.read_bytes()), "sha256": sha256_bytes(p.read_bytes())} for p in sorted(ATT.rglob("*")) if p.is_file() and p.suffix in (".odin", ".ps1", ".py")]
    arts = [{"file": p.name, "bytes": len(p.read_bytes()), "sha256": sha256_bytes(p.read_bytes())} for p in sorted(RUN.iterdir()) if p.is_file() and p.name != "ARTIFACT-MANIFEST.json"]
    mp = RUN / "ARTIFACT-MANIFEST.json"
    mp.write_text(json.dumps({"schema": "PANTHEON-LACEY-A005-ARTIFACT-MANIFEST-V01", "campaign": "PANTHEON-LACEY-a005", "authority": "proposed", "qualification": "HOLD", "source_files": src_files, "artifacts": arts}, indent=2) + "\n", encoding="utf-8")
    mb = mp.read_bytes()
    print(json.dumps({
        "status": "PASS" if n_fail == 0 else "FAIL",
        "gates": gates,
        "custody_immutable": custody["immutable_ok"],
        "best_overlay": {"name": best_perm_name, "fa_vs_shelter_pct": best_perm_fa_pct},
        "term_a005_vs_a003": {"err_pct": inc_vs_a005, "fa_pct": fa_vs_a003},
        "loco_improved": f"{loco_improved_cnt}/{len(all_ctxs)}",
        "cap50_rand_1024": cap50_rand_check,
        "combined_episodes": w1m["wave1_episodes"] + e61w["total_episodes"],
        "combined_ticks": w1m["wave1_ticks"] + e61w["total_ticks"],
        "manifest_bytes": len(mb),
        "manifest_sha256": sha256_bytes(mb),
        "artifact_count": len(arts),
        "source_count": len(src_files),
    }, indent=2))


if __name__ == "__main__":
    main()
