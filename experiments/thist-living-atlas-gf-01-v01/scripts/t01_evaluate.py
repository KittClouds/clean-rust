"""T01 evaluation driver: grid (dev+selection), frozen selection, held-out once, shift controls.

Independent reference: numpy f64 exact rankings and an independent numpy recomputation of every
certified arm's score bound over all (query, row) pairs. Native timings come from the Rust runner.
Usage: python -I -B t01_evaluate.py grid|select|heldout|shift
"""
import json
import subprocess
import sys
import time
from pathlib import Path

sys.path.insert(0, str(Path(__file__).parent))
import t01_fit as F  # noqa: E402
from common import EXPORT, POPS, RESULTS, exact_topk, load_population, np  # noqa: E402

RUNNER = r"C:\thist-gf01-target\release\thist-atlas.exe"
K = 10
TIE = 1e-12


def run(pid, family, qidx, arms, tag, reps=3):
    root = EXPORT / pid
    cfg = {"population": pid, "d": 768, "n": int((root / "vectors.f32").stat().st_size // 3072),
           "vectors": str(root / "vectors.f32"), "queries": str(root / f"{family}.f32"),
           "query_index": [int(i) for i in qidx], "k": K, "reps": reps,
           "scratch": str(EXPORT / "scratch" / pid), "arms": arms}
    cpath = EXPORT / "runs" / f"{pid}-{tag}.config.json"
    cpath.parent.mkdir(parents=True, exist_ok=True)
    cpath.write_text(json.dumps(cfg))
    out = EXPORT / "runs" / f"{pid}-{tag}.out.json"
    t0 = time.time()
    subprocess.run([RUNNER, "run", str(cpath), str(out)], check=True, env={"RAYON_NUM_THREADS": "2", "SYSTEMROOT": "C:\\Windows"})
    print(f"  ran {pid} {tag}: {len(arms)} arms x {len(qidx)} queries in {time.time() - t0:.0f}s", flush=True)
    return json.loads(out.read_text())


def arms_for(pid, configs, families=None):
    root = EXPORT / pid
    fb = sorted((root / "fb").glob("g*.phxq1"), key=lambda p: int(p.stem[1:]))
    offs = json.loads((root / "fb" / "offsets.json").read_text())
    a = [{"name": "B0-f64", "kind": "exact64"}, {"name": "B0-f32", "kind": "exact32"},
         {"name": "B1-approx", "kind": "fb", "payloads": [str(p) for p in fb], "offsets": offs}]
    for dep in (32, 128):
        a.append({"name": f"B1-refined{dep}", "kind": "fb", "payloads": [str(p) for p in fb], "offsets": offs, "depth": dep})
    for c in configs:
        fam, tag = c.split("-", 1)
        if families and fam not in families:
            continue
        at = str(root / "atlas" / c)
        m = int(tag[1:3])
        if fam in ("B2", "B4"):
            a += [{"name": f"{c}:approx", "kind": "atlas", "atlas": at, "mode": "approx"},
                  {"name": f"{c}:shortlist32", "kind": "atlas", "atlas": at, "mode": "shortlist", "depth": 32},
                  {"name": f"{'B7' if m > 1 else 'B2'}-{tag}:cert", "kind": "atlas", "atlas": at, "mode": "cert"}]
            if m > 1:
                a.append({"name": f"B7-{tag}:cert_noenv", "kind": "atlas", "atlas": at, "mode": "cert_noenv"})
            tq = "B3" if m == 1 else "B5"
            a += [{"name": f"{tq}-{tag}:approx", "kind": "tqatlas", "atlas": at},
                  {"name": f"{tq}-{tag}:refined32", "kind": "tqatlas", "atlas": at, "depth": 32}]
        elif fam in ("B2q8", "B4q8"):
            name = "B2q8" if m == 1 else "B7q8"
            a += [{"name": f"{fam}-{tag}:approx", "kind": "atlas", "atlas": at, "mode": "approx", "quant": True},
                  {"name": f"{name}-{tag}:cert", "kind": "atlas", "atlas": at, "mode": "cert", "quant": True}]
        elif fam in ("B6", "B8"):
            a += [{"name": f"{c}:approx", "kind": "atlas", "atlas": at, "mode": "approx"},
                  {"name": f"{c}:cert", "kind": "atlas", "atlas": at, "mode": "cert"}]
    return a


def load_atlas_np(path):
    m = json.loads((path / "atlas.json").read_text())
    sh = np.fromfile(path / "shared.f32", "<f4").reshape(-1, 768) if m["shared_rank"] else np.zeros((0, 768), np.float32)
    charts = []
    for i, c in enumerate(m["charts"]):
        p = lambda s: path / f"c{i:03d}.{s}"  # noqa: E731
        loc = np.fromfile(p("basis.f32"), "<f4").reshape(-1, 768) if c["local_rank"] else np.zeros((0, 768), np.float32)
        u = np.concatenate([sh, loc]).astype(np.float64)
        k = len(u)
        ch = dict(c, rows=np.array(c["rows"]), mu=np.fromfile(p("mu.f32"), "<f4").astype(np.float64), u=u,
                  z=np.fromfile(p("z.f32"), "<f4").reshape(-1, k).astype(np.float64),
                  rn=np.fromfile(p("rn.f64"), "<f8"), urn=np.fromfile(p("urn.f64"), "<f8"))
        if m["quantized"]:
            zq = np.fromfile(p("zq.i8"), np.int8).reshape(-1, k).astype(np.float64)
            ch["zhat"] = zq * np.fromfile(p("zs.f32"), "<f4").astype(np.float64)[:, None]
            ch["qerr"] = np.fromfile(p("qerr.f64"), "<f8")
        charts.append(ch)
    return m, charts


def certificate_audit(x64, q64, path):
    """Independent recomputation of s_hat and the bound for every (query, row) pair."""
    m, charts = load_atlas_np(path)
    pairs = viol = 0
    worst = -np.inf
    slack = []
    for ch in charts:
        if len(ch["rows"]) == 0:
            continue
        p = q64 @ ch["u"].T
        pn = np.linalg.norm(p, axis=1)
        qn2 = np.sum(q64 * q64, axis=1)
        qp = np.sqrt(np.maximum(qn2 - (1 - ch["eta"]) * pn ** 2, 0))
        c = q64 @ ch["mu"]
        z = ch.get("zhat", ch["z"])
        shat = c[:, None] + p @ z.T
        e = qp[:, None] * ch["rn"][None] + pn[:, None] * ch["urn"][None] + 1e-9
        if "qerr" in ch:
            e = e + pn[:, None] * ch["qerr"][None]
        s = q64 @ x64[ch["rows"]].T
        err = np.abs(s - shat)
        pairs += err.size
        viol += int(np.sum(err > e))
        worst = max(worst, float(np.max(err - e)))
        slack.append((e / np.maximum(err, 1e-12)).ravel()[:: max(1, err.size // 20000)])
    sl = np.concatenate(slack)
    return {"pairs": int(pairs), "violations": viol, "max_err_minus_bound": worst,
            "bound_over_true_error_p50": float(np.median(sl)), "bound_over_true_error_p10": float(np.quantile(sl, 0.1))}


def metrics(pid, res, x64, qv, qmeta, family):
    qidx = [q["q"] for q in res["arms"][0]["queries"]]
    q64 = qv[qidx].astype(np.float64)
    ref, refs, s_all = exact_topk(x64, q64, K + 1)
    kth = refs[:, K - 1]
    out = {}
    for arm in res["arms"]:
        rec, top1, ordered, omitted, hit, rr, ns, refined, opened, exactsc = [], [], [], 0, [], [], [], [], [], []
        for j, q in enumerate(arm["queries"]):
            rows = np.array(q["rows"], int)
            s = s_all[j, rows]
            rec.append(float(np.sum(s >= kth[j] - TIE)) / K)
            top1.append(bool(len(rows) and abs(s[0] - refs[j, 0]) <= TIE))
            ordered.append(bool(len(rows) == K and np.all(np.abs(s - refs[j, :K]) <= TIE)))
            ns.append(q["ns"])
            if family in ("TQ", "TD"):
                tg = set(qmeta[family][q["q"]]["target_rows"])
                ranks = [i for i, r in enumerate(rows) if r in tg]
                hit.append(bool(ranks))
                rr.append(1.0 / (ranks[0] + 1) if ranks else 0.0)
            st = q.get("stats")
            if st:
                refined.append(st["rows_refined"] / x64.shape[0])
                opened.append(st["charts_opened"] / max(1, st["charts_opened"] + st["charts_skipped"]))
            exactsc.append(bool(len(rows) == K and np.allclose(np.array(q["scores"]), s, atol=1e-9)))
        ms = np.array(ns) / 1e6
        cert = arm["name"].endswith(":cert") or arm["name"].endswith(":cert_noenv") or arm["name"] == "B0-f64"
        out[arm["name"]] = {
            "queries": len(ns), "recall_at_10": float(np.mean(rec)), "top1_agreement": float(np.mean(top1)),
            "ordered_top10_exact": float(np.mean(ordered)), "min_recall": float(np.min(rec)),
            "certified_omissions": int(sum(1 for r in rec if r < 1.0)) if cert else None,
            "latency_ms_p50": float(np.median(ms)), "latency_ms_p95": float(np.quantile(ms, 0.95)),
            "latency_ms_p99": float(np.quantile(ms, 0.99)), "build_ms": arm["build_ms"],
            "known_item_hit10": float(np.mean(hit)) if hit else None, "known_item_mrr10": float(np.mean(rr)) if rr else None,
            "refined_fraction_mean": float(np.mean(refined)) if refined else None,
            "refined_fraction_p95": float(np.quantile(refined, 0.95)) if refined else None,
            "charts_opened_fraction_mean": float(np.mean(opened)) if opened else None,
        }
    return out


def qsplit(qmeta, fam, splits):
    return [i for i, q in enumerate(qmeta[fam]) if q["split"] in splits]


def grid():
    rec = json.loads((RESULTS / "T01-FIT-RECEIPT-V01.json").read_text())
    allm = {}
    for pid in POPS:
        root = EXPORT / pid
        x = np.fromfile(root / "vectors.f32", "<f4").reshape(-1, 768)
        x64 = x.astype(np.float64)
        qmeta = json.loads((root / "qmeta.json").read_text())
        qv = np.fromfile(root / "TQ.f32", "<f4").reshape(-1, 768)
        cfgs = list(rec["populations"][pid]["configs"])
        allm[pid] = {}
        for split in ("dev", "selection"):
            idx = qsplit(qmeta, "TQ", [split])
            # Lock deviation D-01: dev latencies are single-repetition (informational only); selection keeps best-of-3.
            res = run(pid, "TQ", idx, arms_for(pid, cfgs), f"grid-TQ-{split}", reps=1 if split == "dev" else 3)
            allm[pid][split] = metrics(pid, res, x64, qv, qmeta, "TQ")
        audits = {}
        sel = qsplit(qmeta, "TQ", ["selection"])
        for c in cfgs:
            if c.split("-")[0] in ("B2", "B4", "B2q8", "B4q8", "B6", "B8"):
                audits[c] = certificate_audit(x64, qv[sel].astype(np.float64), root / "atlas" / c)
        allm[pid]["certificate_audit_selection"] = audits
        print(pid, "audit violations", sum(a["violations"] for a in audits.values()), "pairs", sum(a["pairs"] for a in audits.values()))
    (RESULTS / "T01-GRID-METRICS-V01.json").write_text(json.dumps(allm, indent=1))


FAMILIES = {"B2:cert": "certified", "B7:cert": "certified", "B2q8:cert": "certified", "B7q8:cert": "certified",
            "B6:cert": "certified", "B8:cert": "certified",
            "B2:approx": "approx", "B4:approx": "approx", "B2q8:approx": "approx", "B4q8:approx": "approx",
            "B3:approx": "approx", "B5:approx": "approx", "B6:approx": "approx", "B8:approx": "approx"}


def payload_per_row(pid, arm, rec):
    fam, rest = arm.split("-", 1)
    tag, mode = rest.split(":")
    k = int(tag.split("-r")[1])
    if fam in ("B3", "B5"):
        return k * 4 // 8 + 4  # 4-bit codes + per-row scale
    if fam in ("B2q8", "B4q8", "B7q8"):
        return k + 4
    return k * 4


def select():
    rec = json.loads((RESULTS / "T01-FIT-RECEIPT-V01.json").read_text())
    g = json.loads((RESULTS / "T01-GRID-METRICS-V01.json").read_text())
    chosen = {}
    for pid in POPS:
        sel = g[pid]["selection"]
        audit = g[pid]["certificate_audit_selection"]
        chosen[pid] = {}
        for fam, kind in FAMILIES.items():
            f, mode = fam.split(":")
            cands = [a for a in sel if a.split("-")[0] == f and a.endswith(":" + mode)]
            best = None
            for a in cands:
                mt = sel[a]
                if kind == "certified":
                    src = {"B2": "B2", "B7": "B4", "B2q8": "B2q8", "B7q8": "B4q8", "B6": "B6", "B8": "B8"}[f] + "-" + a.split("-", 1)[1].split(":")[0]
                    if mt["certified_omissions"] or audit[src]["violations"]:
                        continue
                    key = mt["latency_ms_p50"]
                    if best is None or key < best[0]:
                        best = (key, a)
                else:
                    if payload_per_row(pid, a, rec) > 384:
                        continue
                    key = -mt["recall_at_10"]
                    if best is None or key < best[0] or (key == best[0] and mt["latency_ms_p50"] < sel[best[1]]["latency_ms_p50"]):
                        best = (key, a)
            chosen[pid][fam] = best[1] if best else None
    (RESULTS / "T01-SELECTION-V01.json").write_text(json.dumps(chosen, indent=1))
    print(json.dumps(chosen, indent=1))


def heldout():
    chosen = json.loads((RESULTS / "T01-SELECTION-V01.json").read_text())
    out = {}
    for pid in POPS:
        root = EXPORT / pid
        x = np.fromfile(root / "vectors.f32", "<f4").reshape(-1, 768)
        x64 = x.astype(np.float64)
        qmeta = json.loads((root / "qmeta.json").read_text())
        names = sorted({v for v in chosen[pid].values() if v})
        arms = [a for a in arms_for(pid, json.loads((RESULTS / "T01-FIT-RECEIPT-V01.json").read_text())["populations"][pid]["configs"])
                if a["name"] in names or a["name"].startswith("B0") or a["name"].startswith("B1")]
        out[pid] = {}
        for fam in ("TQ", "TD", "DQ"):
            qv = np.fromfile(root / f"{fam}.f32", "<f4").reshape(-1, 768)
            idx = qsplit(qmeta, fam, ["heldout"])
            res = run(pid, fam, idx, arms, f"heldout-{fam}")
            out[pid][fam] = metrics(pid, res, x64, qv, qmeta, fam)
            if fam == "TQ":
                audits = {}
                for a in names:
                    if a.endswith(":cert"):
                        f, tag = a.split(":")[0].split("-", 1)
                        src = {"B2": "B2", "B7": "B4", "B2q8": "B2q8", "B7q8": "B4q8", "B6": "B6", "B8": "B8"}[f] + "-" + tag
                        audits[a] = certificate_audit(x64, qv[idx].astype(np.float64), root / "atlas" / src)
                out[pid]["certificate_audit_heldout_TQ"] = audits
    (RESULTS / "T01-HELDOUT-METRICS-V01.json").write_text(json.dumps(out, indent=1))


def shift():
    """Cross-habitat control: a global PCA basis (and mean) fitted on one population, applied to another."""
    out = {}
    fits = {}
    for pid in POPS:
        x, _, _, split = load_population(pid)
        xd = x[split == "dev"].astype(np.float64)
        mu = xd.mean(0)
        fits[pid] = (mu, F.pca(xd - mu, 96)[0])
    for tgt in POPS:
        root = EXPORT / tgt
        x = np.fromfile(root / "vectors.f32", "<f4").reshape(-1, 768)
        x64 = x.astype(np.float64)
        qmeta = json.loads((root / "qmeta.json").read_text())
        qv = np.fromfile(root / "TQ.f32", "<f4").reshape(-1, 768)
        idx = qsplit(qmeta, "TQ", ["heldout"])
        arms = []
        for src in POPS:
            mu, b = fits[src]
            path = root / "atlas" / f"SHIFT-from-{src}-m01-r096"
            F.export_atlas(path, x, np.zeros(len(x), int), [mu], [b])
            arms += [{"name": f"from-{src}:approx", "kind": "atlas", "atlas": str(path), "mode": "approx"},
                     {"name": f"from-{src}:cert", "kind": "atlas", "atlas": str(path), "mode": "cert"}]
        res = run(tgt, "TQ", idx, arms, "shift-TQ-heldout")
        out[tgt] = metrics(tgt, res, x64, qv, qmeta, "TQ")
    (RESULTS / "T01-SHIFT-METRICS-V01.json").write_text(json.dumps(out, indent=1))


if __name__ == "__main__":
    {"grid": grid, "select": select, "heldout": heldout, "shift": shift}[sys.argv[1]]()
