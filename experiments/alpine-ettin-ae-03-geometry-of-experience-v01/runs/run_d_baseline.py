"""Post-hoc comparator for the successor controller, plus raw rows for the stress evaluation.

M4b_two_strike: a hand rule. Hold one surprising observation aside; if the next
is surprising too, forget and apply both. Added after the successor results were
seen. Its one threshold is chosen on dev streams (seed 2000 block) only.
Also reports twin agreement against the informed reference, as precommitted.
"""
from __future__ import annotations

import numpy as np

import run_d_developmental as d
import run_d_stress as st
from ae03 import core, develop as dv


def two_strike(s, tau):
    B = len(s["f"])
    b = np.full((B, dv.H), 1.0 / dv.H)
    held = np.zeros((B, dv.H))
    strike = np.zeros(B, bool)
    out = np.zeros((B, dv.T, dv.N, dv.N + 1))
    for t in range(dv.T):
        b[s["authorized"][:, t]] = 1.0 / dv.H
        lik = dv.likelihood(s["xi"][:, t], s["y"][:, t])
        use = ~s["replay"][:, t]
        surprising = use & ((b * lik).sum(1) < tau)
        first, second, calm = surprising & ~strike, surprising & strike, use & ~surprising
        held[first] = lik[first]
        new = b * lik
        b = np.where(calm[:, None], new / new.sum(1, keepdims=True), b)
        forgotten = held * lik
        total = forgotten.sum(1, keepdims=True)
        b = np.where(second[:, None], forgotten / np.where(total > 0, total, 1), b)
        strike = np.where(first, True, np.where(second | calm, False, strike))
        out[:, t] = dv.marginals(b)
    return out


def main():
    dev = {}
    for tau in (0.002, 0.01, 0.03, 0.1):
        keep, lat = [], []
        for condition in ("single_corrupt", "change"):
            s = dv.streams(condition, 600, 2000 + dv.CONDITIONS.index(condition), t_corrupt="random", t_change="random")
            m = st.metrics(condition, dv.score(two_strike(s, tau), s), s)
            keep.append(m.get("retention_after_corruption", {}).get("estimate"))
            lat.append(m.get("median_adaptation_latency"))
        dev[tau] = (keep[0], lat[1])
    tau = max(dev, key=lambda k: (dev[k][1] <= 4, dev[k][0]))
    specs = st.specs_for([2])
    specs["M4b_two_strike"] = lambda s: two_strike(s, tau)
    result, rows = {}, []
    for name, (tc, tx) in st.SCHEDULES.items():
        for condition in st.CONDITIONS:
            seed = 4500 + 10 * list(st.SCHEDULES).index(name) + dv.CONDITIONS.index(condition)
            s = dv.streams(condition, d.B_EVAL, seed, t_corrupt=tc, t_change=tx)
            for spec, fn in specs.items():
                acc = dv.score(fn(s), s)
                result.setdefault(spec, {}).setdefault(name, {})[condition] = st.metrics(condition, acc, s)
                rows += [{"specimen": spec, "schedule": name, "condition": condition, "stream": i, "tc": int(s["tc"][i]),
                          "tx": int(s["tx"][i]), "accuracy_by_step": a.tolist()} for i, a in enumerate(acc.round(3))]
    twin_specs = {k: v for k, v in specs.items() if k.startswith(("M4b", "M5", "M6", "M4_", "M2"))}
    twin_specs["INFORMED_REFERENCE"] = specs["INFORMED_REFERENCE"]
    twin_specs["M0_point_overwrite"] = dv.run_point
    twins = {ref: d.twins(twin_specs, reference=ref) for ref in ("INFORMED_REFERENCE", "M4_changepoint_capture_dedup")}
    core.save_json("d_baseline_summary.json", {"two_strike_dev": {str(k): v for k, v in dev.items()}, "two_strike_tau": tau,
                                               "post_hoc_comparator": True, "results": result, "twins_by_reference": twins})
    core.save_raw("d_stress_rows.jsonl", rows)
    print("dev", dev, "tau", tau)
    for name in st.SCHEDULES:
        print("---", name)
        print(st.line("M4b_two_strike", result["M4b_two_strike"][name]))
        print(st.line("M5_learned_controller_v2/s31", result["M5_learned_controller_v2/s31"][name]))
    for ref, t in twins.items():
        print("ref", ref, {k: round(v["min_agreement"], 3) for k, v in t.items()})


if __name__ == "__main__":
    main()
