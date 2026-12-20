"""ORBITAL II Stream A (T16): Adaptive Greedy Corner-Cutting Polygon Controller & Hostile Stress Tests."""
import json
import math
from pathlib import Path
import numpy as np

from orbital_aperture_polygon_study import gen_population, polygon_max_norm_on_unit_disk

ROOT = Path(__file__).resolve().parent.parent
ARTIFACTS = ROOT / "artifacts"
ARTIFACTS.mkdir(parents=True, exist_ok=True)


def gen_hostile(rng: np.random.Generator, kind: str, n: int = 5040):
    if kind in ("uniform_phase", "concentrated_phase", "positive_cosine_cone"):
        return gen_population(rng, kind, n)
    if kind == "narrow_annulus_072_073":
        r = rng.uniform(0.72, 0.73, size=n)
        phi = rng.uniform(-math.pi, math.pi, size=n)
        return r * np.cos(phi), r * np.sin(phi)
    if kind == "bimodal_phase":
        half = n // 2
        r = rng.beta(4.5, 2.0, size=n) * 0.90
        phi1 = rng.normal(loc=0.15, scale=0.20, size=half)
        phi2 = rng.normal(loc=-2.20, scale=0.22, size=n - half)
        phi = np.concatenate([phi1, phi2])
        return r * np.cos(phi), r * np.sin(phi)
    if kind == "dense_near_ties":
        # Tight top cluster separated by 1e-4 margins inside 0.85 +/- 0.002 annulus + background
        n_top = 80
        r_top = rng.uniform(0.848, 0.850, size=n_top)
        phi_top = rng.uniform(-math.pi, math.pi, size=n_top)
        r_bg = rng.beta(3.0, 2.0, size=n - n_top) * 0.84
        phi_bg = rng.uniform(-math.pi, math.pi, size=n - n_top)
        r = np.concatenate([r_top, r_bg])
        phi = np.concatenate([phi_top, phi_bg])
        return r * np.cos(phi), r * np.sin(phi)
    if kind == "boundary_exact_ties":
        # 25 vectors tied at exact magnitude 0.85 around the circle + background -> tests strict vs tie behavior
        n_tie = 25
        r_tie = np.full(n_tie, 0.85)
        phi_tie = np.linspace(-math.pi, math.pi, n_tie, endpoint=False)
        r_bg = rng.uniform(0.10, 0.84, size=n - n_tie)
        phi_bg = rng.uniform(-math.pi, math.pi, size=n - n_tie)
        r = np.concatenate([r_tie, r_bg])
        phi = np.concatenate([phi_tie, phi_bg])
        return r * np.cos(phi), r * np.sin(phi)
    if kind == "quantized_score_noise":
        r = rng.beta(4.5, 2.0, size=n) * 0.90
        phi = rng.uniform(-math.pi, math.pi, size=n)
        a = r * np.cos(phi) + rng.normal(0.0, 0.006, size=n)
        b = r * np.sin(phi) + rng.normal(0.0, 0.006, size=n)
        # Re-clip inside unit disk
        mag = np.hypot(a, b)
        scale = np.minimum(1.0, 0.995 / np.maximum(mag, 1e-12))
        return a * scale, b * scale
    raise ValueError(kind)


def run_greedy_controller(
    a: np.ndarray,
    b: np.ndarray,
    k_top: int = 10,
    budget: int = 160,
    step_depth: int = 10,
    near_dup_deg: float = 3.0,
    policy: str = "corner_first",
    escape_max_requests: int | None = None,
):
    """
    Adaptive corner-cutting polygon controller.
    Tracks distinct directions, issued directional requests, total shortlist depth, reissued entries,
    and unique exact candidates refined. Strictly enforces monotonic nonincreasing bound.
    """
    n = len(a)
    exact_g = np.hypot(a, b)
    exact_top_scores = np.sort(exact_g)[-k_top:]
    tau_exact_kth = float(exact_top_scores[0])
    exact_top_idx = set(np.lexsort((np.arange(n), -exact_g))[:k_top].tolist())

    # Cache sorted directional rankings cleanly while counting ACTUAL issued requests separately
    dirs: list[float] = []
    depths: list[int] = []
    cached_orders: list[np.ndarray] = []
    cached_scores: list[np.ndarray] = []

    union = set()
    requests = 0
    total_entries_returned = 0
    best_bound = 1.0
    monotonic_violations = 0
    escaped_exhaustive = False

    def query_direction(th: float, inc: int):
        nonlocal requests, total_entries_returned
        # Check near-duplicate existing direction
        near_idx = None
        best_ang = math.radians(near_dup_deg)
        for idx, dth in enumerate(dirs):
            diff = abs(((th - dth + math.pi) % (2.0 * math.pi)) - math.pi)
            if diff < best_ang and depths[idx] + inc <= n:
                best_ang = diff
                near_idx = idx
        requests += 1
        if near_idx is not None:
            new_dep = min(n, depths[near_idx] + inc)
            depths[near_idx] = new_dep
            total_entries_returned += new_dep  # reissued deeper scan returns full top-L
            ord_idx = cached_orders[near_idx][:new_dep]
            union.update(ord_idx.tolist())
        else:
            s_dir = math.cos(th) * a + math.sin(th) * b
            order = np.lexsort((np.arange(n), -s_dir))
            dirs.append(th)
            depths.append(min(n, inc))
            cached_orders.append(order)
            cached_scores.append(s_dir)
            total_entries_returned += min(n, inc)
            union.update(order[: min(n, inc)].tolist())

    # 1. Start with 4 cardinal directions
    for th in (0.0, 0.5 * math.pi, math.pi, 1.5 * math.pi):
        if sum(depths) + step_depth <= budget:
            query_direction(th, step_depth)

    certified = False
    while True:
        u_arr = np.array(sorted(union), dtype=np.int64)
        u_scores = exact_g[u_arr]
        tau_k = float(np.sort(u_scores)[-k_top]) if len(u_scores) >= k_top else 0.0

        thresholds = np.array([float(sc[ord_a[dep - 1]]) for sc, ord_a, dep in zip(cached_scores, cached_orders, depths)])
        u_poly, worst_xy, _ = polygon_max_norm_on_unit_disk(np.array(dirs, dtype=np.float64), thresholds)
        if u_poly > best_bound + 1e-10:
            monotonic_violations += 1
        best_bound = min(best_bound, u_poly)

        # Strict certificate U_P < tau_k
        if best_bound < tau_k:
            certified = True
            break

        if sum(depths) + step_depth > budget:
            break

        if escape_max_requests is not None and requests >= escape_max_requests:
            # Escape hatch: switch to direct 2-projection exact acquisition
            escaped_exhaustive = True
            u_arr = np.arange(n, dtype=np.int64)
            union = set(range(n))
            certified = True
            break

        # Choose next action
        if policy == "face_aware":
            # Identify if any face threshold t_j > tau_k (limiting face)
            limiting_idx = None
            worst_face_excess = -1.0
            for idx, tj in enumerate(thresholds):
                if tj >= tau_k and (tj - tau_k) > worst_face_excess and depths[idx] + step_depth <= n:
                    worst_face_excess = tj - tau_k
                    limiting_idx = idx
            if limiting_idx is not None:
                # Deepen limiting face
                target_th = dirs[limiting_idx]
            else:
                target_th = math.atan2(worst_xy[1], worst_xy[0])
        elif policy == "fixed_uniform_increment":
            target_th = (2.0 * math.pi * len(dirs)) / max(1, (budget // step_depth))
        else:  # corner_first
            target_th = math.atan2(worst_xy[1], worst_xy[0])

        query_direction(target_th, step_depth)

    u_arr = np.array(sorted(union), dtype=np.int64)
    u_scores = exact_g[u_arr]
    u_ord = np.lexsort((u_arr, -u_scores))[:k_top]
    got = set(u_arr[u_ord].tolist())
    # Exact tie-aware credit: count score >= tau_exact_kth - 1e-12 OR index match
    tie_ok = sum(1 for i in got if exact_g[i] >= tau_exact_kth - 1e-12) / k_top
    recall = len(got & exact_top_idx) / k_top

    mask_om = np.ones(n, dtype=bool)
    mask_om[u_arr] = False
    true_max_om = float(np.max(exact_g[mask_om])) if np.any(mask_om) else 0.0
    assert (certified and (best_bound + 1e-9 >= true_max_om)) or not certified

    return {
        "recall_idx": recall,
        "recall_tie_aware": tie_ok,
        "certified": certified,
        "false_cert": certified and (tie_ok < 1.0),
        "unique_refined": len(union),
        "requests": requests,
        "distinct_dirs": len(dirs),
        "final_depth_sum": int(sum(depths)),
        "total_entries_returned": int(total_entries_returned),
        "escaped_exhaustive": escaped_exhaustive,
        "monotonic_violations": monotonic_violations,
        "final_bound": best_bound,
    }


def main():
    rng = np.random.default_rng(20261215)
    n_q = 256
    workloads = [
        ("uniform_phase", "corner_first", 160, None),
        ("uniform_phase", "face_aware", 160, None),
        ("concentrated_phase", "corner_first", 160, None),
        ("concentrated_phase", "face_aware", 160, None),
        ("positive_cosine_cone", "corner_first", 160, None),
        ("positive_cosine_cone", "face_aware", 160, None),
        ("narrow_annulus_072_073", "corner_first", 160, None),
        ("narrow_annulus_072_073", "corner_first", 320, None),
        ("narrow_annulus_072_073", "corner_first", 320, 12),  # Escape hatch at 12 reqs!
        ("bimodal_phase", "corner_first", 160, None),
        ("dense_near_ties", "corner_first", 160, None),
        ("boundary_exact_ties", "corner_first", 160, None),
        ("quantized_score_noise", "corner_first", 160, None),
    ]

    # Cache 256 pops per distribution so corner_first vs face_aware run on paired data
    cached_pops = {}
    for dist in {w[0] for w in workloads}:
        cached_pops[dist] = [gen_hostile(rng, dist, 5040) for _ in range(n_q)]

    summary = {
        "contract": "orbital.t16-greedy-aperture/v2",
        "seed": 20261215,
        "queries_per_dist": n_q,
        "candidates_per_query": 5040,
        "runs": [],
    }
    for dist, pol, bdg, esc in workloads:
        rows = [run_greedy_controller(a, b, 10, bdg, 10, 3.0, pol, esc) for (a, b) in cached_pops[dist]]
        entry = {
            "distribution": dist,
            "policy": pol,
            "budget": bdg,
            "escape_max_requests": esc,
            "mean_recall10_idx": float(np.mean([r["recall_idx"] for r in rows])),
            "mean_recall10_tie_aware": float(np.mean([r["recall_tie_aware"] for r in rows])),
            "cert_rate": float(np.mean([r["certified"] for r in rows])),
            "false_cert_count": int(sum(1 for r in rows if r["false_cert"])),
            "mean_unique_refined": float(np.mean([r["unique_refined"] for r in rows])),
            "mean_requests": float(np.mean([r["requests"] for r in rows])),
            "mean_distinct_dirs": float(np.mean([r["distinct_dirs"] for r in rows])),
            "mean_final_depth_sum": float(np.mean([r["final_depth_sum"] for r in rows])),
            "mean_entries_returned": float(np.mean([r["total_entries_returned"] for r in rows])),
            "escape_fraction": float(np.mean([r["escaped_exhaustive"] for r in rows])),
            "monotonic_violations": int(sum(r["monotonic_violations"] for r in rows)),
        }
        summary["runs"].append(entry)
        print(
            f"{dist:22s} | {pol:12s} b={bdg:3d} esc={str(esc):4s} | "
            f"rec={entry['mean_recall10_idx']:.4f} tie={entry['mean_recall10_tie_aware']:.4f} "
            f"cert={entry['cert_rate']:.4f} uniq={entry['mean_unique_refined']:6.1f} "
            f"req={entry['mean_requests']:5.2f} ret={entry['mean_entries_returned']:6.1f}"
        )

    out_path = ARTIFACTS / "t16_greedy_aperture_results.json"
    out_path.write_text(json.dumps(summary, indent=2), encoding="utf-8")
    print(f"T16 Greedy Aperture -> {out_path}")


if __name__ == "__main__":
    main()
