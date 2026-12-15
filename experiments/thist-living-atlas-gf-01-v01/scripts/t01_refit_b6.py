"""Refit only the B6 query-aware bases after the gradient fix (attempt ledger A-FIT-01).

Also checks the analytic gradient against a central finite difference before fitting.
Usage: python -I -B t01_refit_b6.py
"""
import json
import sys
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import t01_fit as F  # noqa: E402
from common import EXPORT, POPS, RESULTS, load_population, load_queries, np  # noqa: E402


def fd_check(a, c, u):
    ac = a @ c
    m = ac + ac.T
    ut = u.T
    g = -2 * m @ ut + 2 * (a @ ut @ (u @ c @ ut) + c @ ut @ (u @ a @ ut))
    loss = lambda w: np.trace(ac) - 2 * np.trace(w @ ac @ w.T) + np.trace((w @ a @ w.T) @ (w @ c @ w.T))  # noqa: E731
    rng = np.random.default_rng(1)
    e = rng.standard_normal(u.shape)
    h = 1e-6
    fd = (loss(u + h * e) - loss(u - h * e)) / (2 * h)
    return float(fd), float(np.sum(g.T * e))


def main():
    rec = json.loads((RESULTS / "T01-FIT-RECEIPT-V01.json").read_text())
    rec["b6_refit"] = {"reason": "gradient first-term factor 2 missing in initial fit; found before evaluation"}
    for pid in POPS:
        x, _, _, split = load_population(pid)
        meta, tq, _ = load_queries(pid)
        dev = split == "dev"
        xd = x[dev].astype(np.float64)
        mu = xd.mean(0)
        devq = np.array([m["split"] == "dev" for m in meta])
        a = tq[devq].astype(np.float64).T @ tq[devq].astype(np.float64) / devq.sum()
        cov = (xd - mu).T @ (xd - mu) / len(xd)
        u_full, _ = F.pca(xd - mu, 768)
        fd, an = fd_check(a, cov, u_full[:32])
        rec["b6_refit"][f"{pid}_fd_check_r32"] = {"finite_difference": fd, "analytic": an}
        print(pid, "gradient check fd", fd, "analytic", an)
        cfgs = rec["populations"][pid]["configs"]
        for name in [c for c in cfgs if c.startswith("B6-")]:
            r = int(name.split("-r")[1])
            ub, l0, l1, hist = F.query_aware_basis(a, cov, u_full[:r])
            assign = np.zeros(len(x), int)
            info = F.export_atlas(EXPORT / pid / "atlas" / name, x, assign, [mu], [ub])
            info.update({"dev_loss_pca": float(l0), "dev_loss_b6": float(l1), "iters": len(hist) - 1,
                         "relative_dev_loss_reduction": float(1 - l1 / l0)})
            cfgs[name] = info
            print(pid, name, f"L_pca={l0:.6e} L_b6={l1:.6e} ({100 * (1 - l1 / l0):.1f}% lower)")
    (RESULTS / "T01-FIT-RECEIPT-V01.json").write_text(json.dumps(rec, indent=1))


if __name__ == "__main__":
    main()
