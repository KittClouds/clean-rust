"""ORBITAL II Stream A (T15): Exact Polygon Aperture vs Scalar Cosine Bound over synthetic populations."""
import json
import math
from pathlib import Path
import numpy as np

ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS = ROOT / "artifacts"
ARTIFACTS.mkdir(parents=True, exist_ok=True)


def polygon_max_norm_on_unit_disk(thetas: np.ndarray, thresholds: np.ndarray, eps: float = 1e-12) -> tuple[float, list[float], str]:
    r"""
    Computes exact conservative upper bound U_P = max_{g in P \cap D_1} ||g||_2 where
    P = { (a,b) : a cos(theta_j) + b sin(theta_j) <= t_j }.
    Handles boundedness, parallel constraints, unit-circle arcs, and empty sets conservatively.
    Returns (u_p, worst_vertex_xy, status).
    """
    m = len(thetas)
    if m == 0:
        return 1.0, [1.0, 0.0], "unconstrained"

    c = np.cos(thetas)
    s = np.sin(thetas)
    # Deduplicate same/nearly identical angles by keeping the tightest threshold
    uniq_idx = []
    used = np.zeros(m, dtype=bool)
    for i in range(m):
        if used[i]:
            continue
        best_i = i
        for j in range(i + 1, m):
            ang_diff = abs(((thetas[j] - thetas[i] + math.pi) % (2.0 * math.pi)) - math.pi)
            if ang_diff < 1e-9:
                used[j] = True
                if thresholds[j] < thresholds[best_i]:
                    best_i = j
        uniq_idx.append(best_i)
        used[i] = True

    c = c[uniq_idx]
    s = s[uniq_idx]
    t = thresholds[uniq_idx] + eps  # outward-safe conservative slack

    def feasible(px: float, py: float) -> bool:
        if px * px + py * py > 1.0 + 1e-9:
            return False
        return bool(np.all(c * px + s * py <= t + 1e-11))

    pts = []
    # 1. Pairwise half-plane boundary intersections
    k = len(c)
    for i in range(k):
        for j in range(i + 1, k):
            det = c[i] * s[j] - s[i] * c[j]
            if abs(det) <= 1e-11:
                # Parallel or antiparallel: if antiparallel and t[i] + t[j] < 0, feasible region is empty!
                if c[i] * c[j] + s[i] * s[j] < 0.0 and (t[i] + t[j]) < -1e-10:
                    return 0.0, [0.0, 0.0], "empty_antiparallel"
                continue
            px = (t[i] * s[j] - s[i] * t[j]) / det
            py = (c[i] * t[j] - t[i] * c[j]) / det
            if feasible(px, py):
                pts.append((px, py))

    # 2. Half-plane line intersections with unit disk boundary ||g|| = 1
    for i in range(k):
        ti = float(thresholds[uniq_idx[i]])
        if -1.0 - eps <= ti <= 1.0 + eps:
            clamped = max(-1.0, min(1.0, ti))
            h = math.sqrt(max(0.0, 1.0 - clamped * clamped))
            p1x = clamped * c[i] - h * s[i]
            p1y = clamped * s[i] + h * c[i]
            p2x = clamped * c[i] + h * s[i]
            p2y = clamped * s[i] - h * c[i]
            if feasible(p1x, p1y):
                pts.append((p1x, p1y))
            if feasible(p2x, p2y):
                pts.append((p2x, p2y))

    # 3. Check if unit circle arc contains unconstrained maximum (if any unit-circle probe direction is feasible)
    # Only needed when half-planes leave a unit-circle arc completely inside (u_p = 1.0)
    probe_thetas = np.linspace(0.0, 2.0 * math.pi, 32, endpoint=False)
    for pt in probe_thetas:
        px, py = math.cos(pt), math.sin(pt)
        if feasible(px, py):
            return 1.0, [px, py], "unit_disk_arc"

    if not pts:
        # Check origin feasibility to distinguish small interior triangle vs empty
        if feasible(0.0, 0.0):
            return 1e-12, [0.0, 0.0], "origin_only"
        return 0.0, [0.0, 0.0], "empty"

    best_r = 0.0
    best_pt = [0.0, 0.0]
    for px, py in pts:
        r = math.hypot(px, py)
        if r > best_r:
            best_r = r
            best_pt = [px, py]
    best_r = min(1.0, best_r + 1e-12)
    return best_r, best_pt, "polygon_bounded"


def gen_population(rng: np.random.Generator, kind: str, n: int = 5040) -> tuple[np.ndarray, np.ndarray]:
    if kind == "uniform_phase":
        r = rng.beta(4.0, 2.0, size=n) * 0.92
        phi = rng.uniform(-math.pi, math.pi, size=n)
    elif kind == "concentrated_phase":
        r = rng.beta(4.0, 2.0, size=n) * 0.92
        phi = rng.normal(loc=0.18, scale=0.28, size=n)
    elif kind == "positive_cosine_cone":
        # Concentrated near front positive axis with high radial density
        r = rng.beta(5.0, 1.8, size=n) * 0.90
        phi = rng.normal(loc=0.0, scale=0.22, size=n)
    else:
        raise ValueError(kind)
    return r * np.cos(phi), r * np.sin(phi)


def run_policy(a: np.ndarray, b: np.ndarray, thetas: np.ndarray, depths: np.ndarray, k_top: int = 10):
    exact_g = np.hypot(a, b)
    exact_top = set(np.argsort(-exact_g)[:k_top].tolist())
    union = set()
    thresholds = []
    for th, l_depth in zip(thetas, depths):
        s_dir = math.cos(th) * a + math.sin(th) * b
        # Deterministic descending tie-break by negative index
        order = np.lexsort((np.arange(len(a)), -s_dir))[: int(l_depth)]
        t_j = float(s_dir[order[-1]])
        thresholds.append(t_j)
        union.update(order.tolist())
    u_arr = np.array(sorted(union), dtype=np.int64)
    u_scores = exact_g[u_arr]
    u_ord = np.lexsort((u_arr, -u_scores))[:k_top]
    got = set(u_arr[u_ord].tolist())
    tau_k = float(np.sort(u_scores)[-k_top]) if len(u_scores) >= k_top else 0.0

    # Omitted candidates check (ground truth max omitted)
    mask_omitted = np.ones(len(a), dtype=bool)
    mask_omitted[u_arr] = False
    true_max_omitted = float(np.max(exact_g[mask_omitted])) if np.any(mask_omitted) else 0.0

    u_poly, _, _ = polygon_max_norm_on_unit_disk(np.array(thetas, dtype=np.float64), np.array(thresholds, dtype=np.float64))
    # Scalar conservative bound from uniform circular max_j t_j / cos(half_gap)
    sorted_th = np.sort(np.mod(thetas, 2.0 * math.pi))
    gaps = np.diff(np.concatenate([sorted_th, [sorted_th[0] + 2.0 * math.pi]]))
    max_half_gap = 0.5 * float(np.max(gaps))
    t_max = float(np.max(thresholds))
    if max_half_gap < math.pi / 2.0 and t_max > 0.0:
        u_scalar = min(1.0, t_max / math.cos(max_half_gap))
    else:
        u_scalar = 1.0

    recall = len(got & exact_top) / k_top
    cert_scalar = u_scalar < tau_k
    cert_poly = u_poly < tau_k
    # Soundness check: valid bound must cover true_max_omitted
    assert u_poly + 1e-9 >= true_max_omitted, f"Invalid poly bound {u_poly} < {true_max_omitted}"
    return {
        "recall": recall,
        "union_size": len(union),
        "tau_k": tau_k,
        "true_max_omitted": true_max_omitted,
        "u_scalar": u_scalar,
        "u_poly": u_poly,
        "cert_scalar": cert_scalar,
        "cert_poly": cert_poly,
        "false_cert_poly": cert_poly and (recall < 1.0),
        "slack_scalar": u_scalar - true_max_omitted,
        "slack_poly": u_poly - true_max_omitted,
    }


def main():
    rng = np.random.default_rng(20261215)
    configs = {
        "uniform8_L20": (
            np.linspace(0.0, 2.0 * math.pi, 8, endpoint=False),
            np.full(8, 20, dtype=int),
        ),
        "uniform16_L10": (
            np.linspace(0.0, 2.0 * math.pi, 16, endpoint=False),
            np.full(16, 10, dtype=int),
        ),
        "front8_nonuniform": (
            np.radians([-180, -90, -30, -10, 0, 10, 30, 90]),
            np.array([4, 4, 16, 32, 52, 32, 16, 4], dtype=int),
        ),
    }
    distributions = ["uniform_phase", "concentrated_phase", "positive_cosine_cone"]
    n_queries = 256
    results = {
        "contract": "orbital.t15-polygon-aperture/v2",
        "note": "Reconstructed standalone T15 reproduction using identical parameters & seed=20261215 from note_daec0bc136c54ae7.",
        "seed": 20261215,
        "queries_per_dist": n_queries,
        "candidates_per_query": 5040,
        "populations": {},
    }

    for dist in distributions:
        pop_res = {}
        # Pre-generate 256 queries per distribution for exact paired comparison
        q_pops = [gen_population(rng, dist, 5040) for _ in range(n_queries)]
        for cname, (th, dep) in configs.items():
            rows = [run_policy(a, b, th, dep, 10) for (a, b) in q_pops]
            pop_res[cname] = {
                "mean_recall10": float(np.mean([r["recall"] for r in rows])),
                "mean_union_size": float(np.mean([r["union_size"] for r in rows])),
                "scalar_cert_rate": float(np.mean([r["cert_scalar"] for r in rows])),
                "polygon_cert_rate": float(np.mean([r["cert_poly"] for r in rows])),
                "false_cert_count": int(sum(1 for r in rows if r["false_cert_poly"])),
                "mean_slack_scalar": float(np.mean([r["slack_scalar"] for r in rows])),
                "mean_slack_polygon": float(np.mean([r["slack_poly"] for r in rows])),
                "slack_reduction_ratio": float(
                    np.mean([r["slack_scalar"] for r in rows]) / max(1e-12, np.mean([r["slack_poly"] for r in rows]))
                ),
            }
        results["populations"][dist] = pop_res

    out_path = ARTIFACTS / "t15_polygon_aperture_results.json"
    out_path.write_text(json.dumps(results, indent=2), encoding="utf-8")
    print(f"T15 Polygon Aperture study -> {out_path}")
    print(json.dumps(results["populations"], indent=2))


if __name__ == "__main__":
    main()
