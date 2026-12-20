"""AE-03D stress and successor.

v1 learned specimens were trained and first scored with the corruption always at
step 10 and the change always at step 20. Stage 1 scores the frozen v1 models on
other schedules. Stage 2 is the one permitted successor: identical models and
training budget, event times random per stream, scored on a fresh seed.
"""
from __future__ import annotations

import time

import numpy as np
import torch

import run_d_developmental as d
from ae03 import core, develop as dv, stats

SCHEDULES = {"original_10_20": (10, 20), "early_6_12": (6, 12), "late_26_32": (26, 32), "random": ("random", "random")}
CONDITIONS = ("stable", "single_corrupt", "correlated_corrupt", "burst", "change")


def load(kind, seed, version):
    model = dv.Controller() if kind == "controller" else dv.EdgeGRU()
    suffix = "" if version == 1 else "_v2"
    model.load_state_dict(torch.load(core.CKPT / f"{kind}_s{seed}{suffix}.pt", weights_only=True))
    model.eval()
    return model


def train_v2(kind, seed, steps):
    torch.manual_seed(seed)
    rng = np.random.default_rng(1000 * seed + 4)
    model = dv.Controller() if kind == "controller" else dv.EdgeGRU()
    opt = torch.optim.AdamW(model.parameters(), lr=1e-2)
    sched = torch.optim.lr_scheduler.CosineAnnealingLR(opt, steps)
    marg_t = torch.from_numpy(dv.MARG).float()
    t0 = time.perf_counter()
    for _ in range(steps):
        parts = [dv.streams(c, 112 // len(dv.CONDITIONS), int(rng.integers(1_000_000, 2_000_000)), t_corrupt="random", t_change="random")
                 for c in dv.CONDITIONS]
        s = {k: np.concatenate([p[k] for p in parts]) for k in parts[0]}
        target = dv.target_marginals(s["truth"])
        logm = torch.einsum("bth,jha->btja", model(s), marg_t).clamp(min=1e-6).log() if kind == "controller" else model(s)[0]
        loss = -(target * logm).sum(-1).mean()
        opt.zero_grad()
        loss.backward()
        torch.nn.utils.clip_grad_norm_(model.parameters(), 1.0)
        opt.step()
        sched.step()
    model.eval()
    torch.save(model.state_dict(), core.CKPT / f"{kind}_s{seed}_v2.pt")
    return model, time.perf_counter() - t0


def metrics(condition, acc, s):
    rows = np.arange(len(acc))
    out = {"final_accuracy": float(acc[:, -1].mean()), "mean_accuracy": float(acc.mean())}
    if condition in ("single_corrupt", "correlated_corrupt", "burst"):
        last = s["tc"] + {"single_corrupt": 0, "correlated_corrupt": 6, "burst": 2}[condition]
        had = acc[rows, s["tc"] - 1] == 1.0
        out["retention_after_corruption"] = stats.ci(acc[rows, last][had])
    if condition == "change":
        lat = []
        for i in rows:
            done = np.flatnonzero(acc[i, s["tx"][i]:] == 1.0)
            lat.append(done[0] + 1 if len(done) else dv.T - s["tx"][i] + 1)
        out["median_adaptation_latency"] = float(np.median(lat))
    return out


def evaluate(specs, schedules, base_seed):
    out = {}
    for name, (tc, tx) in schedules.items():
        for condition in CONDITIONS:
            s = dv.streams(condition, d.B_EVAL, base_seed + 10 * list(SCHEDULES).index(name) + dv.CONDITIONS.index(condition),
                           t_corrupt=tc, t_change=tx)
            for spec, fn in specs.items():
                out.setdefault(spec, {}).setdefault(name, {})[condition] = metrics(condition, dv.score(fn(s), s), s)
    return out


def line(spec, r):
    return (f"{spec:30s} keep1 {r['single_corrupt']['retention_after_corruption']['estimate']:.3f} "
            f"corr {r['correlated_corrupt']['retention_after_corruption']['estimate']:.3f} "
            f"burst {r['burst']['retention_after_corruption']['estimate']:.3f} lat {r['change']['median_adaptation_latency']} "
            f"stable {r['stable']['final_accuracy']:.3f}")


def specs_for(versions):
    out = {"M2_bayes_static_capture_dedup": lambda s: dv.run_filter(s, 0.0, "capture"),
           "M4_changepoint_capture_dedup": lambda s: dv.run_filter(s, d.HAZARD, "capture"),
           "INFORMED_REFERENCE": lambda s: dv.run_filter(s, 0.0, "capture", informed=True)}
    for version in versions:
        for kind, label in (("controller", "M5_learned_controller"), ("gru", "M6_edge_gru")):
            for seed in d.SEEDS:
                model = load(kind, seed, version)
                out[f"{label}_v{version}/s{seed}"] = (lambda k, m: (lambda s: d.learned_marginals(k, m, s)))(kind, model)
    return out


def main():
    stage1 = evaluate(specs_for([1]), SCHEDULES, 4000)
    for schedule in SCHEDULES:
        print("--- v1 frozen,", schedule)
        for spec, r in stage1.items():
            if "s31" in spec or "/" not in spec:
                print(line(spec, r[schedule]))
    fit = {}
    for kind, steps in (("controller", 500), ("gru", 900)):
        for seed in d.SEEDS:
            _, seconds = train_v2(kind, seed, steps)
            fit[f"{kind}/s{seed}"] = round(seconds, 1)
            print("v2 fit", kind, seed, fit[f"{kind}/s{seed}"], flush=True)
    stage2 = evaluate(specs_for([2]), SCHEDULES, 4500)
    for schedule in SCHEDULES:
        print("--- v2 successor,", schedule)
        for spec, r in stage2.items():
            print(line(spec, r[schedule]))
    twin_specs = {"M4_changepoint_capture_dedup": lambda s: dv.run_filter(s, d.HAZARD, "capture")}
    twin_specs.update({k: v for k, v in specs_for([2]).items() if k.startswith(("M5", "M6"))})
    twins = d.twins(twin_specs)
    for k, v in twins.items():
        print("twin", k, v["min_agreement"], v["agreement_with_reference"], v["keeps_old_function_after_contradiction"])
    core.save_json("d_stress_summary.json", {"v1_frozen_on_other_schedules": stage1, "v2_fit_seconds": fit,
                                             "v2_successor": stage2, "v2_twins": twins})


if __name__ == "__main__":
    main()
