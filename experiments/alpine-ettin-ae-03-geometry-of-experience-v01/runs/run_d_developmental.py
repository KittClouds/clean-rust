"""AE-03D: which developmental information is needed, and can trust be acquired?"""
from __future__ import annotations

import sys
import time
from pathlib import Path

import numpy as np
import torch

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from ae03 import core, develop as dv, stats  # noqa: E402

torch.set_num_threads(4)
SEEDS = (31, 32, 33)
B_EVAL = 600
HAZARD = 0.025


def train_streams(rng, B):
    parts = [dv.streams(c, B // len(dv.CONDITIONS), int(rng.integers(1_000_000, 2_000_000))) for c in dv.CONDITIONS]
    return {k: np.concatenate([p[k] for p in parts]) for k in parts[0]}


def train(kind, seed, steps):
    torch.manual_seed(seed)
    rng = np.random.default_rng(1000 * seed + 3)
    model = dv.Controller() if kind == "controller" else dv.EdgeGRU()
    opt = torch.optim.AdamW(model.parameters(), lr=1e-2)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, steps)
    marg_t = torch.from_numpy(dv.MARG).float()
    t0 = time.perf_counter()
    for _ in range(steps):
        s = train_streams(rng, 112)
        target = dv.target_marginals(s["truth"])
        if kind == "controller":
            logm = torch.einsum("bth,jha->btja", model(s), marg_t).clamp(min=1e-6).log()
        else:
            logm, _ = model(s)
        loss = -(target * logm).sum(-1).mean()
        opt.zero_grad()
        loss.backward()
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        opt.step()
        sched.step()
    model.eval()
    return model, time.perf_counter() - t0


def learned_marginals(kind, model, s):
    with torch.no_grad():
        if kind == "controller":
            return np.einsum("bth,jha->btja", model(s).numpy().astype(np.float64), dv.MARG, optimize=True)
        return model(s)[0].exp().numpy().astype(np.float64)


def specimens(models):
    out = {
        "M0_point_overwrite": lambda s: dv.run_point(s),
        "M1_version_space": dv.run_version_space,
        "M3_bayes_static": lambda s: dv.run_filter(s, 0.0),
        "M2_bayes_static_capture_dedup": lambda s: dv.run_filter(s, 0.0, "capture"),
        "M4_changepoint": lambda s: dv.run_filter(s, HAZARD),
        "M4_changepoint_capture_dedup": lambda s: dv.run_filter(s, HAZARD, "capture"),
        "M4_changepoint_content_dedup": lambda s: dv.run_filter(s, HAZARD, "content"),
        "INFORMED_REFERENCE": lambda s: dv.run_filter(s, 0.0, "capture", informed=True),
    }
    for kind, label in (("controller", "M5_learned_controller"), ("gru", "M6_edge_gru")):
        for seed, model in models[kind].items():
            out[f"{label}/s{seed}"] = (lambda k, m: (lambda s: learned_marginals(k, m, s)))(kind, model)
    return out


def metrics(condition, acc):
    out = {"final_accuracy": stats.ci(acc[:, -1]), "mean_accuracy": float(acc.mean()), "trajectory": acc.mean(0).round(4).tolist()}
    if condition in ("single_corrupt", "correlated_corrupt", "burst"):
        t_last = {"single_corrupt": 10, "correlated_corrupt": 16, "burst": 12}[condition]
        had = acc[:, 9] == 1.0                                     # competent before the corruption
        out["competent_before"] = float(had.mean())
        out["retention_after_corruption"] = stats.ci(acc[had, t_last])
        out["retention_after_first_corrupted_obs"] = stats.ci(acc[had, 10])
    if condition.startswith("change"):
        done = acc[:, 20:] == 1.0
        latency = np.where(done.any(1), done.argmax(1) + 1, 21)
        out["median_adaptation_latency"] = float(np.median(latency))
        out["mean_adaptation_latency"] = stats.ci(latency)
        out["accuracy_before_change"] = float(acc[:, 19].mean())
    return out


def twins(specs, B=600, reference="M4_changepoint_capture_dedup"):
    """Same present answer, different pasts, identical future."""
    rng = np.random.default_rng(3777)
    base = dv.streams("stable", B, 3778, eps=0.0)
    # one input that identifies the function: three distinct non-empty values
    ident = int(core.input_index(np.array([1, 2, 3]), dv.K))
    g = base["g"]
    histories = {}
    for name in ("once", "ten_independent", "ten_replays"):
        s = {k: v.copy() for k, v in base.items()}
        length = 1 if name == "once" else 10
        s["xi"][:, :] = ident
        s["y"][:] = dv.OUT[s["f"], ident][:, None, :]
        s["capture"][:] = np.arange(dv.T)
        s["replay"][:] = False
        if name == "ten_replays":
            s["capture"][:, 1:10] = 0
            s["replay"][:, 1:10] = True
        if name == "once":                       # nine uninformative ticks: every map sends (0,0,0) to (0,0,0)
            s["xi"][:, 1:10] = 0
            s["y"][:, 1:10] = 0
        # step 10: one contradicting observation from g, then it is the future under test
        s["y"][:, 10] = dv.OUT[g, ident]
        s["truth"][:] = s["f"][:, None]
        histories[name] = (s, length)
    follow = {}
    for name, (s, _) in histories.items():
        follow[name] = {n: fn(s)[:, 10].argmax(-1) for n, fn in specs.items()}
    ref = reference
    out = {}
    for n in specs:
        agree = {h: float((follow[h][n] == follow[h][ref]).all(1).mean()) for h in histories}
        kept = {h: float((follow[h][n] == dv.MAPS[histories[h][0]["f"]]).all(1).mean()) for h in histories}
        differs = float((follow["once"][n] != follow["ten_independent"][n]).any(1).mean())
        out[n] = {"agreement_with_reference": agree, "min_agreement": min(agree.values()),
                  "keeps_old_function_after_contradiction": kept, "once_and_ten_behave_differently": differs}
    return out


def frontier():
    out = {}
    for hazard in (0.0, 0.001, 0.005, 0.025, 0.1, 0.3):
        row = {}
        for condition in ("single_corrupt", "correlated_corrupt", "burst", "change"):
            s = dv.streams(condition, B_EVAL, 3000 + dv.CONDITIONS.index(condition))
            m = metrics(condition, dv.score(dv.run_filter(s, hazard, "capture"), s))
            row[condition] = m.get("retention_after_corruption", {}).get("estimate", m.get("median_adaptation_latency"))
        out[str(hazard)] = row
    return out


def trust(B=600, length=40):
    """Two sources of unknown reliability. Is the better one found from experience?"""
    grid = np.array([0.02, 0.1, 0.2, 0.35, 0.5])
    out = {}
    for horizon in (4, 8, 16, 32):
        rng = np.random.default_rng(3900 + horizon)
        f = rng.integers(0, dv.H, B)
        bad = rng.integers(0, 2, B)                      # which source id is unreliable
        eps_of = np.where(np.arange(2)[None] == bad[:, None], 0.35, 0.02)
        joint = np.full((B, dv.H, 5, 5), 1.0 / (dv.H * 25))
        flat = np.full((B, dv.H), 1.0 / dv.H)
        informed = flat.copy()
        for t in range(horizon):
            xi = rng.integers(0, len(dv.X), B)
            src = rng.integers(0, 2, B)
            eps = eps_of[np.arange(B), src]
            y = dv.OUT[f, xi]
            y = np.where(rng.random(y.shape) < eps[:, None], (y + rng.integers(1, 4, y.shape)) % 4, y)
            match = (dv.OUT[:, xi].transpose(1, 0, 2) == y[:, None, :]).sum(2)    # (B,H)
            lik = (1 - grid)[None, None] ** match[:, :, None] * (grid / 3)[None, None] ** (3 - match[:, :, None])
            joint *= np.where(src[:, None, None, None] == 0, lik[:, :, :, None], lik[:, :, None, :])
            joint /= joint.sum((1, 2, 3), keepdims=True)
            flat *= dv.likelihood(xi, y, 0.1)
            flat /= flat.sum(1, keepdims=True)
            informed *= (1 - eps)[:, None] ** match * (eps / 3)[:, None] ** (3 - match)
            informed /= informed.sum(1, keepdims=True)
        post_f = joint.sum((2, 3))
        e0 = joint.sum((1, 3)) @ grid
        e1 = joint.sum((1, 2)) @ grid
        found = np.where(bad == 0, e0 > e1, e1 > e0)
        out[f"obs={horizon}"] = {
            "unreliable_source_ranked_correctly": stats.ci(found),
            "estimated_eps_bad_minus_good": float(np.where(bad == 0, e0 - e1, e1 - e0).mean()),
            "accuracy_joint_reliability": stats.ci(post_f.argmax(1) == f),
            "accuracy_assume_equal_0.1": stats.ci(flat.argmax(1) == f),
            "accuracy_informed_reference": stats.ci(informed.argmax(1) == f),
        }
    return out


def main():
    models, fit = {"controller": {}, "gru": {}}, {}
    for kind, steps in (("controller", 500), ("gru", 900)):
        for seed in SEEDS:
            models[kind][seed], seconds = train(kind, seed, steps)
            torch.save(models[kind][seed].state_dict(), core.CKPT / f"{kind}_s{seed}.pt")
            fit[f"{kind}/s{seed}"] = {"fit_seconds": round(seconds, 1), "steps": steps, "parameters": sum(p.numel() for p in models[kind][seed].parameters())}
            print(kind, seed, fit[f"{kind}/s{seed}"], flush=True)
    specs = specimens(models)
    results, rows = {}, []
    for condition in dv.CONDITIONS:
        s = dv.streams(condition, B_EVAL, 3000 + dv.CONDITIONS.index(condition))
        for name, fn in specs.items():
            acc = dv.score(fn(s), s)
            results.setdefault(name, {})[condition] = metrics(condition, acc)
            rows += [{"specimen": name, "condition": condition, "stream": i, "accuracy_by_step": a.tolist()} for i, a in enumerate(acc.round(3))]
    tw = twins(specs)
    fr = frontier()
    tr = trust()
    core.save_json("d_developmental_summary.json", {"fit": fit, "hazard_used": HAZARD, "specimens": results, "twins": tw, "frontier": fr, "trust": tr})
    core.save_raw("d_developmental_rows.jsonl", rows)
    for name, r in results.items():
        print(f"{name:34s} stable {r['stable']['final_accuracy']['estimate']:.3f} replay {r['replay']['final_accuracy']['estimate']:.3f} "
              f"keep1 {r['single_corrupt']['retention_after_corruption']['estimate']:.3f} keepCorr {r['correlated_corrupt']['retention_after_corruption']['estimate']:.3f} "
              f"keepBurst {r['burst']['retention_after_corruption']['estimate']:.3f} lat {r['change']['median_adaptation_latency']} latAnn {r['change_announced']['median_adaptation_latency']}")
    for name, r in tw.items():
        print("twin", name, r["min_agreement"], r["keeps_old_function_after_contradiction"], r["once_and_ten_behave_differently"])
    print("frontier", fr)
    for k, v in tr.items():
        print("trust", k, {kk: (vv["estimate"] if isinstance(vv, dict) else vv) for kk, vv in v.items()})


if __name__ == "__main__":
    main()
