"""ORBITAL II Stream C (C1): Reopen GF-I unseen-template (t2) misses, error taxonomy, and linear role probes."""
import json
import math
from pathlib import Path
import numpy as np

GF1_DATA = Path(r"C:\code land\clean-rust\experiments\orbital-greenfield-01\data")
ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS = ROOT / "artifacts"
ARTIFACTS.mkdir(parents=True, exist_ok=True)


def normalize_rows(x: np.ndarray) -> np.ndarray:
    return x / np.maximum(np.linalg.norm(x, axis=-1, keepdims=True), 1e-12)


def canonical_j(d: int) -> np.ndarray:
    j0 = np.zeros((d, d), dtype=np.float64)
    for k in range(0, d - 1, 2):
        j0[k, k + 1] = -1.0
        j0[k + 1, k] = 1.0
    return j0


def polar_ortho(m: np.ndarray) -> np.ndarray:
    u, _, vt = np.linalg.svd(m, full_matrices=False)
    return u @ vt


def skew_polar_with_prior(x: np.ndarray, y: np.ndarray, reg_j: np.ndarray, eps: float = 1e-4) -> np.ndarray:
    c = 0.5 * (y.T @ x - x.T @ y) + eps * reg_j
    p = polar_ortho(c)
    return 0.5 * (p - p.T)


def fit_angle(x: np.ndarray, j: np.ndarray, y: np.ndarray) -> float:
    return math.atan2(float(np.sum((x @ j.T) * y)), float(np.sum(x * y)))


def apply_subspace_local(x: np.ndarray, v: np.ndarray, rk: np.ndarray) -> np.ndarray:
    proj = x @ v
    delta = proj @ (rk.T - np.eye(rk.shape[0]))
    return x + delta @ v.T


def load_gf1(model_id: str, dim: int = 768):
    corpus = json.loads((GF1_DATA / "observatory_corpus.json").read_text(encoding="utf-8"))
    items = corpus["items"]
    x = np.fromfile(GF1_DATA / f"observatory_{model_id}.items.f32.bin", dtype=np.float32).reshape(len(items), dim).astype(np.float64)
    return items, normalize_rows(x)


def analyze_gf1_failures(model_id: str) -> dict:
    items, x_items = load_gf1(model_id, 768)
    by_etr = {(it["entity_id"], it["template_id"], it["role"]): i for i, it in enumerate(items)}
    roles = ["root_concept", "impl", "sup", "ref", "hyp", "corr", "spec", "late", "early"]
    rels = roles[1:]

    # Splits summary (explicitly resolving GF-I t2 vs t3 naming note)
    split_tpl = sorted({(it["split"], it["template_id"]) for it in items})

    # 1. Role accessibility probe (train_dev -> eval_template t2 & eval_entity)
    # Train ridge 9-way role classifier & role centroids strictly on train_dev (t0/t1)
    tr_idx = [i for i, it in enumerate(items) if it["split"] == "train_dev"]
    X_probe_tr = x_items[tr_idx]
    Y_probe_oh = np.zeros((len(tr_idx), len(roles)))
    role_to_id = {r: j for j, r in enumerate(roles)}
    for k, i in enumerate(tr_idx):
        Y_probe_oh[k, role_to_id[items[i]["role"]]] = 1.0
    W_probe = np.linalg.solve(X_probe_tr.T @ X_probe_tr + 1.0 * np.eye(768), X_probe_tr.T @ Y_probe_oh)
    centroids = normalize_rows(np.array([np.mean(X_probe_tr[[k for k, i in enumerate(tr_idx) if items[i]["role"] == r]], axis=0) for r in roles]))

    def probe_acc(split_name: str):
        idxs = [i for i, it in enumerate(items) if it["split"] == split_name]
        y_true = np.array([role_to_id[items[i]["role"]] for i in idxs])
        logits_r = x_items[idxs] @ W_probe
        logits_c = x_items[idxs] @ centroids.T
        return {
            "n": len(idxs),
            "linear_ridge_role_acc": float(np.mean(np.argmax(logits_r, axis=1) == y_true)),
            "centroid_role_acc": float(np.mean(np.argmax(logits_c, axis=1) == y_true)),
        }

    # 2. Per-query error anatomy on GF-I eval_template (t2) AND mixed pool (t0+t1+t2)!
    et_pool_idx = [i for i, it in enumerate(items) if it["split"] == "eval_template"]
    mix_pool_idx = [i for i, it in enumerate(items) if it["split"] in ("train_dev", "eval_template")]
    et_vecs = x_items[et_pool_idx]
    mix_vecs = x_items[mix_pool_idx]
    et_map = {oi: pos for pos, oi in enumerate(et_pool_idx)}
    mix_map = {oi: pos for pos, oi in enumerate(mix_pool_idx)}

    error_taxonomy = {}
    for op_name in ["local_hopf_auto", "hopf_global", "global_procrustes"]:
        buckets = {
            "exact_hit": 0,
            "stayed_source_root": 0,
            "right_entity_wrong_role": 0,
            "wrong_entity_right_role": 0,
            "wrong_entity_wrong_role": 0,
            "mixed_pool_attracted_to_seen_t0_t1": 0,
        }
        parts, disps, tgt_cos, margins, tgt_ranks_9, tgt_ranks_108 = [], [], [], [], [], []
        for rel in rels:
            X_tr = np.array([x_items[i] for i, it in enumerate(items) if it["split"] == "train_dev" and it["role"] == "root_concept"])
            Y_tr = np.array([x_items[by_etr[(it["entity_id"], it["template_id"], rel)]] for it in items if it["split"] == "train_dev" and it["role"] == "root_concept"])
            X_ev = np.array([x_items[i] for i, it in enumerate(items) if it["split"] == "eval_template" and it["role"] == "root_concept"])
            ev_roots = [i for i, it in enumerate(items) if it["split"] == "eval_template" and it["role"] == "root_concept"]
            if op_name == "local_hopf_auto":
                _, sv, vt = np.linalg.svd(Y_tr - X_tr, full_matrices=False)
                cum = np.cumsum(sv**2) / np.maximum(np.sum(sv**2), 1e-12)
                rk = int(np.searchsorted(cum, 0.85) + 1)
                k = max(4, min(16, rk + (rk % 2)))
                V_k = vt[:k].T
                Jk = skew_polar_with_prior(X_tr @ V_k, Y_tr @ V_k, canonical_j(k), eps=1e-4)
                th = fit_angle(X_tr @ V_k, Jk, Y_tr @ V_k)
                Rk = math.cos(th) * np.eye(k) + math.sin(th) * Jk
                pred = normalize_rows(apply_subspace_local(X_ev, V_k, Rk))
                p_vec = np.sum((X_ev @ V_k) ** 2, axis=1)
            elif op_name == "hopf_global":
                Jg = skew_polar_with_prior(X_tr, Y_tr, canonical_j(768), eps=1e-6)
                th = fit_angle(X_tr, Jg, Y_tr)
                Rg = math.cos(th) * np.eye(768) + math.sin(th) * Jg
                pred = normalize_rows(X_ev @ Rg.T)
                p_vec = np.ones(len(X_ev))
            else:
                Rp = polar_ortho(Y_tr.T @ X_tr)
                pred = normalize_rows(X_ev @ Rp.T)
                p_vec = np.ones(len(X_ev))

            for k_i, ri in enumerate(ev_roots):
                it0 = items[ri]
                tgt_oi = by_etr[(it0["entity_id"], it0["template_id"], rel)]
                tgt_pos = et_map[tgt_oi]
                sc_all = et_vecs @ pred[k_i]
                best_pos = int(np.argmax(sc_all))
                best_it = items[et_pool_idx[best_pos]]
                tgt_score = float(sc_all[tgt_pos])
                best_non_tgt = float(np.max(np.delete(sc_all, tgt_pos)))
                rank_108 = int(np.sum(sc_all > tgt_score)) + 1
                same_pos = [et_map[oi] for oi in et_pool_idx if items[oi]["group_id"] == it0["group_id"]]
                sc_9 = sc_all[same_pos]
                rank_9 = int(np.sum(sc_9 > tgt_score)) + 1

                parts.append(float(p_vec[k_i]))
                disps.append(float(np.linalg.norm(pred[k_i] - X_ev[k_i])))
                tgt_cos.append(tgt_score)
                margins.append(tgt_score - best_non_tgt)
                tgt_ranks_9.append(rank_9)
                tgt_ranks_108.append(rank_108)

                if best_it["item_id"] == items[tgt_oi]["item_id"]:
                    buckets["exact_hit"] += 1
                elif best_it["entity_id"] == it0["entity_id"] and best_it["role"] == "root_concept":
                    buckets["stayed_source_root"] += 1
                elif best_it["entity_id"] == it0["entity_id"]:
                    buckets["right_entity_wrong_role"] += 1
                elif best_it["role"] == rel:
                    buckets["wrong_entity_right_role"] += 1
                else:
                    buckets["wrong_entity_wrong_role"] += 1

                # Mixed pool attraction check (all 3 templates t0+t1+t2)
                sc_mix = mix_vecs @ pred[k_i]
                best_mix = items[mix_pool_idx[int(np.argmax(sc_mix))]]
                if best_mix["template_id"] in ("t0", "t1"):
                    buckets["mixed_pool_attracted_to_seen_t0_t1"] += 1

        error_taxonomy[op_name] = {
            "total_queries": 96,
            "buckets": buckets,
            "mean_participation": float(np.mean(parts)),
            "mean_displacement_l2": float(np.mean(disps)),
            "mean_target_cos": float(np.mean(tgt_cos)),
            "mean_margin_108": float(np.mean(margins)),
            "mean_rank_9way": float(np.mean(tgt_ranks_9)),
            "mean_rank_108way": float(np.mean(tgt_ranks_108)),
        }

    return {
        "model_id": model_id,
        "resolved_split_templates": [list(pair) for pair in split_tpl],
        "gf1_t2_vs_t3_resolution": "GF-I corpus uses t0/t1 for train_dev/eval_entity/eval_campaign and t2 for eval_template; followup JSON key mixed_template_unseen_t3_odd_entities actually evaluated odd entities under t2.",
        "role_accessibility_probes": {
            "train_dev": probe_acc("train_dev"),
            "eval_entity": probe_acc("eval_entity"),
            "eval_template_t2": probe_acc("eval_template"),
            "eval_campaign": probe_acc("eval_campaign"),
        },
        "eval_template_t2_taxonomy": error_taxonomy,
    }


def main():
    out = {
        "contract": "orbital.stream-c-gf1-failure-anatomy/v1",
        "models": {mid: analyze_gf1_failures(mid) for mid in ["gemma300_q4", "jina_v5_nano_q4f16"]},
    }
    p = ARTIFACTS / "stream_c_gf1_failure_anatomy.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    for mid, md in out["models"].items():
        print(f"\n=== GF-I t2 FAILURE ANATOMY: {mid} ===")
        print("Role probes:", md["role_accessibility_probes"])
        for op, od in md["eval_template_t2_taxonomy"].items():
            print(f"  {op:18s}: disp={od['mean_displacement_l2']:.3f} cos={od['mean_target_cos']:.3f} r9={od['mean_rank_9way']:.2f} r108={od['mean_rank_108way']:.1f} buckets={od['buckets']}")


if __name__ == "__main__":
    main()
