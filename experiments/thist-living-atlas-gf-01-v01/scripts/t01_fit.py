"""T01 fitting and export (frozen rules in THIST-EVALUATION-LOCK-V01 §4).

Writes, per population, under DATA/export/<PID>/:
  vectors.f32, TQ.f32, TD.f32, DQ.f32, qmeta.json, fb/<gen>.phxq1 (live payload bytes, verbatim),
  atlas/<config>/ (thist-atlas/v1) for the grid, and fit-receipt.json.
Usage: python -I -B t01_fit.py
"""
import hashlib
import json
import sqlite3
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
from common import EXPORT, POPS, RESULTS, SEED, dq_rows, load_population, load_queries, np, up  # noqa: E402

RANKS = [32, 64, 96, 128, 192]
CHARTS = {"FOX": [1, 4, 8, 16], "LIB": [1, 4], "NB": [1, 4]}
FB_STORES = {"FOX": [rf"D:\orraenix-hall-v01\book-{b}\first-breath-foxglove.sqlite" for b in "ABCDEFGH"],
             "LIB": [r"D:\orraenix-workbench-r03-live-20261211-a002\stores-a002\first-breath-library.sqlite"],
             "NB": [r"D:\orraenix-workbench-r03-live-20261211-a002\stores-a002\first-breath-notebook.sqlite"]}


def spherical_kmeans(xd, m, iters=30):
    if m == 1:
        return np.ones((1, xd.shape[1])) / np.sqrt(xd.shape[1]), np.zeros(len(xd), int)
    rng = np.random.default_rng(SEED + m)
    c = [xd[rng.integers(len(xd))]]
    for _ in range(1, m):  # k-means++ on cosine distance
        dist = 1.0 - np.max(xd @ np.array(c).T, axis=1)
        p = np.maximum(dist, 0) ** 2
        c.append(xd[rng.choice(len(xd), p=p / p.sum())])
    c = np.array(c)
    for _ in range(iters):
        a = np.argmax(xd @ c.T, axis=1)
        for j in range(m):
            s = xd[a == j].sum(0)
            if np.linalg.norm(s) > 0:
                c[j] = s / np.linalg.norm(s)
    return c, np.argmax(xd @ c.T, axis=1)


def pca(y, r):
    w, v = np.linalg.eigh(y.T @ y / max(len(y), 1))
    return v[:, ::-1][:, :r].T, w[::-1]


def query_aware_basis(a, c, u0, iters=300):
    """Grassmann descent on L(U) = tr[AC] - 2 tr[U^T AC U] + tr[(U^T A U)(U^T C U)]."""
    ac = a @ c
    m = ac + ac.T

    def loss(u):
        return np.trace(ac) - np.trace(u @ ac @ u.T) * 2 + np.trace((u @ a @ u.T) @ (u @ c @ u.T))

    u = u0.copy()
    f = loss(u)
    step = 1.0
    hist = [f]
    for _ in range(iters):
        ut = u.T
        # d/dU of -2 tr[U^T AC U] is -2 (AC + CA) U (fixed before evaluation; see attempt ledger A-FIT-01).
        g = -2 * m @ ut + 2 * (a @ ut @ (u @ c @ ut) + c @ ut @ (u @ a @ ut))
        g = g - ut @ (u @ g)
        gn = np.sum(g * g)
        if gn < 1e-30:
            break
        while step > 1e-12:
            q, _ = np.linalg.qr(ut - step * g)
            f2 = loss(q.T)
            if f2 <= f - 1e-4 * step * gn:
                u, f = q.T, f2
                step *= 2.0
                break
            step *= 0.5
        hist.append(f)
    return u, loss(u0), f, hist


def export_atlas(out, x, assign, mus, bases, shared=None, quant=False):
    """bases[i]: local f64 basis rows of chart i. shared: f64 trunk rows or None."""
    out.mkdir(parents=True, exist_ok=True)
    d = x.shape[1]
    s32 = shared.astype(np.float32) if shared is not None else np.zeros((0, d), np.float32)
    if len(s32):
        s32.tofile(out / "shared.f32")
    charts, coord_bytes = [], 0
    for i, (mu, b) in enumerate(zip(mus, bases)):
        rows = np.nonzero(assign == i)[0]
        mu32 = mu.astype(np.float32)
        b32 = b.astype(np.float32)
        u = np.concatenate([s32, b32]).astype(np.float64)
        k = len(u)
        y = x[rows].astype(np.float64) - mu32.astype(np.float64)
        z32 = (y @ u.T).astype(np.float32)
        r = y - z32.astype(np.float64) @ u
        rn, urn = up(np.linalg.norm(r, axis=1)), up(np.linalg.norm(r @ u.T, axis=1))
        g = u @ u.T - np.eye(k)
        eta = float(up(np.max(np.abs(np.linalg.eigvalsh(g)))) * (1 + 1e-9) + 1e-12) if k else 0.0
        rec = {"rows": rows.tolist(), "local_rank": len(b32), "eta": eta,
               "rho": float(up(np.linalg.norm(y, axis=1).max())) if len(rows) else 0.0,
               "zmax": float(up(np.linalg.norm(z32.astype(np.float64), axis=1).max())) if len(rows) else 0.0,
               "rmax": float(rn.max()) if len(rows) else 0.0, "amax": float(urn.max()) if len(rows) else 0.0}
        p = lambda s: out / f"c{i:03d}.{s}"  # noqa: E731
        mu32.tofile(p("mu.f32"))
        if len(b32):
            b32.tofile(p("basis.f32"))
        z32.tofile(p("z.f32"))
        rn.tofile(p("rn.f64"))
        urn.tofile(p("urn.f64"))
        if quant:
            mx = np.abs(z32).max(1)
            sc = np.where(mx > 0, mx / 127.0, 1.0).astype(np.float32)
            zq = np.clip(np.round(z32 / sc[:, None]), -127, 127).astype(np.int8)
            qe = up(np.linalg.norm(z32.astype(np.float64) - zq.astype(np.float64) * sc.astype(np.float64)[:, None], axis=1))
            zq.tofile(p("zq.i8"))
            sc.tofile(p("zs.f32"))
            qe.tofile(p("qerr.f64"))
            rec["qmax"] = float(qe.max()) if len(rows) else 0.0
            coord_bytes += zq.nbytes + sc.nbytes
        else:
            coord_bytes += z32.nbytes
        charts.append(rec)
    meta = {"schema": "thist-atlas/v1", "dimension": d, "rows": int(len(x)), "shared_rank": int(len(s32)),
            "quantized": quant, "charts": charts}
    (out / "atlas.json").write_text(json.dumps(meta))
    k_total = len(s32) + sum(len(b) for b in bases)
    return {"coord_bytes": int(coord_bytes), "basis_center_bytes": int((k_total + len(mus)) * d * 4),
            "cert_bytes_f64": int(len(x) * 16 + (len(x) * 8 if quant else 0)),
            "eta_max": max(c["eta"] for c in charts), "rmax": max(c["rmax"] for c in charts),
            "amax": max(c["amax"] for c in charts)}


def main():
    receipt = {"started": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()), "populations": {}}
    for pid in POPS:
        t0 = time.time()
        root = EXPORT / pid
        (root / "fb").mkdir(parents=True, exist_ok=True)
        x, ids, book, split = load_population(pid)
        meta, tq, td = load_queries(pid)
        dq = dq_rows(pid, split)
        x.tofile(root / "vectors.f32")
        tq.astype(np.float32).tofile(root / "TQ.f32")
        td.astype(np.float32).tofile(root / "TD.f32")
        x[dq].tofile(root / "DQ.f32")
        qm = {"TQ": [{"qid": m["qid"], "split": m["split"], "target_rows": m["target_rows"]} for m in meta],
              "DQ": [{"qid": f"{pid}-d{int(r)}", "split": "heldout", "row": int(r)} for r in dq]}
        qm["TD"] = qm["TQ"]
        (root / "qmeta.json").write_text(json.dumps(qm))
        offs, off = [], 0
        for i, st in enumerate(FB_STORES[pid]):
            c = sqlite3.connect(f"file:{Path(st).as_posix()}?mode=ro", uri=True)
            (b,) = c.execute("select p.bytes from revision r join payload p on p.payload_id=r.payload_id "
                             "where r.format_id like '%phxtq001%'").fetchone()
            (root / "fb" / f"g{i}.phxq1").write_bytes(b)
            n_i = int(np.sum(book == POPS[pid][1][i]))
            offs.append(off)
            off += n_i
        (root / "fb" / "offsets.json").write_text(json.dumps(offs))

        dev = split == "dev"
        xd = x[dev].astype(np.float64)
        mu_g = xd.mean(0)
        devq = np.array([m["split"] == "dev" for m in meta])
        a = tq[devq].astype(np.float64).T @ tq[devq].astype(np.float64) / max(devq.sum(), 1)
        cov = (xd - mu_g).T @ (xd - mu_g) / len(xd)
        pr = {"dev_rows": int(dev.sum()), "configs": {}, "unavailable": []}
        u_full, _ = pca(xd - mu_g, 768)
        for m in CHARTS[pid]:
            cent, _ = spherical_kmeans(xd / np.linalg.norm(xd, axis=1, keepdims=True), m)
            assign = np.argmax(x.astype(np.float64) @ cent.T, axis=1)
            dev_assign = assign[dev]
            mus = [xd[dev_assign == i].mean(0) if np.any(dev_assign == i) else mu_g for i in range(m)]
            dev_counts = [int(np.sum(dev_assign == i)) for i in range(m)]
            for r in RANKS:
                tag = f"m{m:02d}-r{r:03d}"
                if min(dev_counts) < 2 * r:
                    pr["unavailable"].append({"config": tag, "reason": "sample support", "min_dev_rows": min(dev_counts)})
                    continue
                bases = [pca(xd[dev_assign == i] - mus[i], r)[0] for i in range(m)]
                fam = "B2" if m == 1 else "B4"
                pr["configs"][f"{fam}-{tag}"] = export_atlas(root / "atlas" / f"{fam}-{tag}", x, assign, mus, bases)
                pr["configs"][f"{fam}q8-{tag}"] = export_atlas(root / "atlas" / f"{fam}q8-{tag}", x, assign, mus, bases, quant=True)
                if m > 1 and min(dev_counts) >= r:  # B8 local rank r/2 needs >= r dev rows
                    u0 = u_full[: r // 2]
                    loc = []
                    for i in range(m):
                        yi = xd[dev_assign == i] - mus[i]
                        yi = yi - (yi @ u0.T) @ u0
                        v = pca(yi, r // 2)[0]
                        v = v - (v @ u0.T) @ u0
                        q, _ = np.linalg.qr(v.T)
                        loc.append(q.T)
                    pr["configs"][f"B8-{tag}"] = export_atlas(root / "atlas" / f"B8-{tag}", x, assign, mus, loc, shared=u0)
                if m == 1:
                    ub, l0, l1, hist = query_aware_basis(a, cov, u_full[:r])
                    pr["configs"][f"B6-{tag}"] = export_atlas(root / "atlas" / f"B6-{tag}", x, assign, [mu_g], [ub])
                    pr["configs"][f"B6-{tag}"].update({"dev_loss_pca": float(l0), "dev_loss_b6": float(l1), "iters": len(hist) - 1})
            pr.setdefault("chart_dev_counts", {})[str(m)] = dev_counts
        pr["fit_seconds"] = time.time() - t0
        receipt["populations"][pid] = pr
        print(pid, "configs", len(pr["configs"]), "unavailable", len(pr["unavailable"]), f"{pr['fit_seconds']:.1f}s", flush=True)
    RESULTS.mkdir(exist_ok=True)
    (RESULTS / "T01-FIT-RECEIPT-V01.json").write_text(json.dumps(receipt, indent=1))


if __name__ == "__main__":
    main()
