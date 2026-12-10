"""ORBITAL II Stream B (B1 & B2): Zero-Retraining Paired-Margin Autopsy & Train-Only Centering Study."""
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


def to_complex_with_j(x: np.ndarray, basis_v: np.ndarray, j_k: np.ndarray) -> np.ndarray:
    vals, vecs = np.linalg.eigh(1j * j_k)
    pos_idx = np.where(vals > 1e-6)[0]
    proj = x @ basis_v
    u_pos = vecs[:, pos_idx] * math.sqrt(2.0)
    z = proj @ np.conj(u_pos)
    return normalize_rows(z)


def load_gf1(model_id: str, dim: int = 768):
    corpus = json.loads((GF1_DATA / "observatory_corpus.json").read_text(encoding="utf-8"))
    items = corpus["items"]
    x = np.fromfile(GF1_DATA / f"observatory_{model_id}.items.f32.bin", dtype=np.float32).reshape(len(items), dim).astype(np.float64)
    return items, normalize_rows(x)


def decompose_triangle(zq: np.ndarray, za: np.ndarray, zs: np.ndarray, zr: np.ndarray):
    g1 = complex(np.vdot(zq, za))
    g2s = complex(np.vdot(za, zs))
    g3s = complex(np.vdot(zs, zq))
    g2r = complex(np.vdot(za, zr))
    g3r = complex(np.vdot(zr, zq))

    a1, b1 = g1.real, g1.imag
    c2b3_s = g2s.real * g3s.imag + g2s.imag * g3s.real
    c2b3_r = g2r.real * g3r.imag + g2r.imag * g3r.real
    c2c3_s = g2s.real * g3s.real - g2s.imag * g3s.imag
    c2c3_r = g2r.real * g3r.real - g2r.imag * g3r.imag

    im_s = (g1 * g2s * g3s).imag
    im_r = (g1 * g2r * g3r).imag
    term_a = a1 * (c2b3_s - c2b3_r)
    term_b = b1 * (c2c3_s - c2c3_r)
    delta_b = im_s - im_r
    assert abs((term_a + term_b) - delta_b) < 1e-10
    rho = abs(g1)
    bound = 0.5 * rho * math.sqrt(max(0.0, 1.0 - rho * rho))
    return {
        "a1": a1,
        "b1": b1,
        "rho": rho,
        "bound": bound,
        "im_sup": im_s,
        "im_ref": im_r,
        "delta_b": delta_b,
        "term_a_quadrature": term_a,
        "term_b_b1_switch": term_b,
        "abs_g2s": abs(g2s),
        "abs_g3s": abs(g3s),
        "abs_g2r": abs(g2r),
        "abs_g3r": abs(g3r),
    }


def summarize_group(rows: list[dict], sgn_cal: float):
    if not rows:
        return {}
    return {
        "n": len(rows),
        "frac_b1_pos": float(np.mean([r["b1"] > 0 for r in rows])),
        "mean_b1": float(np.mean([r["b1"] for r in rows])),
        "std_b1": float(np.std([r["b1"] for r in rows])),
        "mean_a1": float(np.mean([r["a1"] for r in rows])),
        "mean_rho": float(np.mean([r["rho"] for r in rows])),
        "mean_bound": float(np.mean([r["bound"] for r in rows])),
        "mean_im_sup": float(np.mean([r["im_sup"] for r in rows])),
        "mean_im_ref": float(np.mean([r["im_ref"] for r in rows])),
        "mean_delta_b_raw": float(np.mean([r["delta_b"] for r in rows])),
        "mean_term_a_quadrature": float(np.mean([r["term_a_quadrature"] for r in rows])),
        "mean_term_b_b1_switch": float(np.mean([r["term_b_b1_switch"] for r in rows])),
        "mean_abs_term_a": float(np.mean([abs(r["term_a_quadrature"]) for r in rows])),
        "mean_abs_term_b": float(np.mean([abs(r["term_b_b1_switch"]) for r in rows])),
        "raw_positive_margin_acc": float(np.mean([r["delta_b"] > 0 for r in rows])),
        "calibrated_acc": float(np.mean([sgn_cal * r["delta_b"] > 0 for r in rows])),
    }


def analyze_model(model_id: str) -> dict:
    items, x_raw = load_gf1(model_id, 768)
    by_etr = {(it["entity_id"], it["template_id"], it["role"]): i for i, it in enumerate(items)}

    def run_policy(mode_name: str, transform_fn):
        x = transform_fn(x_raw)
        xs_sup, ys_sup, xs_ref, ys_ref = [], [], [], []
        for idx, it in enumerate(items):
            if it["split"] == "train_dev" and it["role"] == "root_concept":
                k = (it["entity_id"], it["template_id"])
                xs_sup.append(x[idx])
                ys_sup.append(x[by_etr[(*k, "sup")]])
                xs_ref.append(x[idx])
                ys_ref.append(x[by_etr[(*k, "ref")]])
        xs_sup, ys_sup, xs_ref, ys_ref = map(np.array, (xs_sup, ys_sup, xs_ref, ys_ref))
        _, _, vt_sr = np.linalg.svd(np.vstack([ys_sup - xs_sup, ys_ref - xs_ref]), full_matrices=False)
        V_sr = vt_sr[:16].T
        J_sr = skew_polar_with_prior(xs_sup @ V_sr, ys_sup @ V_sr, canonical_j(16), eps=1e-4)

        rows_by_split = {"train_dev": [], "train_t0": [], "train_t1": [], "eval_entity": [], "eval_campaign": [], "eval_all": []}
        for idx, it in enumerate(items):
            if it["role"] != "root_concept":
                continue
            sp = it["split"]
            if sp not in ("train_dev", "eval_entity", "eval_campaign"):
                continue
            k = (it["entity_id"], it["template_id"])
            if not all((*k, r) in by_etr for r in ("hyp", "sup", "ref")):
                continue
            zq = to_complex_with_j(x[idx][None, :], V_sr, J_sr)[0]
            za = to_complex_with_j(x[by_etr[(*k, "hyp")]][None, :], V_sr, J_sr)[0]
            zs = to_complex_with_j(x[by_etr[(*k, "sup")]][None, :], V_sr, J_sr)[0]
            zr = to_complex_with_j(x[by_etr[(*k, "ref")]][None, :], V_sr, J_sr)[0]
            rec = decompose_triangle(zq, za, zs, zr)
            rec["entity_id"] = it["entity_id"]
            rec["template_id"] = it["template_id"]
            rec["split"] = sp
            rows_by_split[sp].append(rec)
            if sp == "train_dev":
                rows_by_split[f"train_{it['template_id']}"].append(rec)
            else:
                rows_by_split["eval_all"].append(rec)

        sgn_cal = 1.0 if float(np.mean([r["delta_b"] for r in rows_by_split["train_dev"]])) >= 0.0 else -1.0
        # Ambient cone stats (train vs eval)
        tr_idx = [i for i, it in enumerate(items) if it["split"] == "train_dev"]
        ev_idx = [i for i, it in enumerate(items) if it["split"] in ("eval_entity", "eval_campaign")]
        mu_tr = np.mean(x_raw[tr_idx], axis=0)
        mu_ev = np.mean(x_raw[ev_idx], axis=0)
        return {
            "mode": mode_name,
            "train_cal_sign": sgn_cal,
            "raw_train_eval_mean_cos": float(np.dot(normalize_rows(mu_tr[None, :])[0], normalize_rows(mu_ev[None, :])[0])),
            "mean_shift_norm_raw": float(np.linalg.norm(mu_ev - mu_tr)),
            "train_dev": summarize_group(rows_by_split["train_dev"], sgn_cal),
            "train_t0": summarize_group(rows_by_split["train_t0"], sgn_cal),
            "train_t1": summarize_group(rows_by_split["train_t1"], sgn_cal),
            "eval_entity": summarize_group(rows_by_split["eval_entity"], sgn_cal),
            "eval_campaign": summarize_group(rows_by_split["eval_campaign"], sgn_cal),
            "eval_all": summarize_group(rows_by_split["eval_all"], sgn_cal),
        }

    tr_mask = np.array([it["split"] == "train_dev" for it in items])
    mu_tr = np.mean(x_raw[tr_mask], axis=0)
    # Role-specific training means mapped back
    root_tr_mean = np.mean(x_raw[[i for i, it in enumerate(items) if it["split"] == "train_dev" and it["role"] == "root_concept"]], axis=0)
    xc_tr = x_raw[tr_mask] - mu_tr
    cov_tr = (xc_tr.T @ xc_tr) / len(xc_tr)
    vals, vecs = np.linalg.eigh(cov_tr)

    def tf_raw(x): return x
    def tf_train_center(x): return normalize_rows(x - mu_tr)
    def tf_root_center(x): return normalize_rows(x - root_tr_mean)
    def make_whiten(reg):
        inv_sqrt = vecs @ np.diag(1.0 / np.sqrt(np.maximum(vals, 0.0) + reg)) @ vecs.T
        return lambda x: normalize_rows((x - mu_tr) @ inv_sqrt)

    return {
        "model_id": model_id,
        "policies": {
            "raw_unit": run_policy("raw_unit", tf_raw),
            "train_mean_centered": run_policy("train_mean_centered", tf_train_center),
            "train_root_centered": run_policy("train_root_centered", tf_root_center),
            "train_whitened_reg05": run_policy("train_whitened_reg05", make_whiten(0.05)),
            "train_whitened_reg25": run_policy("train_whitened_reg25", make_whiten(0.25)),
        },
    }


def main():
    out = {
        "contract": "orbital.stream-b-polarity-autopsy/v1",
        "models": {mid: analyze_model(mid) for mid in ["gemma300_q4", "jina_v5_nano_q4f16"]},
    }
    p = ARTIFACTS / "stream_b_polarity_autopsy.json"
    p.write_text(json.dumps(out, indent=2), encoding="utf-8")
    for mid, md in out["models"].items():
        print(f"\n=== STREAM B AUTOPSY: {mid} ===")
        for pname, pd in md["policies"].items():
            tr, ev = pd["train_dev"], pd["eval_all"]
            print(
                f"  {pname:21s} | cal={pd['train_cal_sign']:+.0f} | "
                f"tr: b1={tr['mean_b1']:+.3f} termA={tr['mean_term_a_quadrature']:+.4f} termB={tr['mean_term_b_b1_switch']:+.4f} acc={tr['raw_positive_margin_acc']:.3f} | "
                f"ev: b1={ev['mean_b1']:+.3f} termA={ev['mean_term_a_quadrature']:+.4f} termB={ev['mean_term_b_b1_switch']:+.4f} cal_acc={ev['calibrated_acc']:.3f} (t0={pd['train_t0']['raw_positive_margin_acc']:.2f}, t1={pd['train_t1']['raw_positive_margin_acc']:.2f})"
            )


if __name__ == "__main__":
    main()
