"""AE-03A exact half: parity (G2), epistemic atlas, coherence, selective risk."""
from __future__ import annotations

import itertools
import sys
from collections import Counter
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT), str(ROOT / "verifier")]
from ae03 import core, stats  # noqa: E402
import ref2  # noqa: E402


def build(family, n, K):
    X = core.all_inputs(n, K)
    if family == "guard":
        T, _ = core.guard_table(X, n)
    else:
        maps = {"full": core.all_maps, "perm": core.permutation_maps}.get(family)
        maps = maps(n) if maps else core.grammar2_maps(n)[0]
        T = core.table_from_maps(maps, X)
    # one row per distinct behaviour
    _, first = np.unique(T.reshape(len(T), -1), axis=0, return_index=True)
    return X, T[np.sort(first)]


def pred_dist(T, post, query, K):
    out = {}
    q = core.input_index(query, K)
    for h in np.flatnonzero(post > 0):
        key = tuple(int(v) for v in T[h, q])
        out[key] = out.get(key, 0.0) + float(post[h])
    return out


def parity():
    rng = np.random.default_rng(core_seed(11))
    result = {}
    for family in ("full", "perm", "grammar2", "guard"):
        # exhaustive: n=2, K=2, every observation sequence of length <= 2, noise-free and noisy
        X, T = build(family, 2, 2)
        inputs, behs = ref2.behaviours(family, 2, 2)
        full_mask = np.ones(2, bool)
        obs_all = [(x, y, full_mask) for x in X for y in X]
        seqs = [()] + [(o,) for o in obs_all] + [(a, b) for a in obs_all for b in obs_all]
        worst, cases = 0.0, 0
        for i, seq in enumerate(seqs):
            query = X[i % len(X)]
            for eps in ((0.0, 0.1) if len(seq) < 2 or i % 7 == 0 else (0.0,)):
                a = pred_dist(T, core.joint_posterior(T, seq, eps, 2), query, 2)
                b = ref2.posterior_predictive(inputs, behs, seq, query, eps, 2)
                worst = max(worst, max((abs(a.get(k, 0) - b.get(k, 0)) for k in set(a) | set(b)), default=0.0))
                cases += 1
        # sampled: n=3, K=2, random lengths, partial masks, noise
        X3, T3 = build(family, 3, 2)
        inputs3, behs3 = ref2.behaviours(family, 3, 2)
        worst3 = 0.0
        for t in range(600):
            h = rng.integers(len(T3))
            eps = float(rng.choice([0.0, 0.1]))
            seq = []
            for _ in range(rng.integers(0, 5)):
                x = X3[rng.integers(len(X3))]
                y = T3[h, core.input_index(x, 2)].astype(np.int64)
                flip = rng.random(3) < eps
                y = np.where(flip, (y + rng.integers(1, 3, 3)) % 3, y)
                if rng.random() < 0.1:
                    y = rng.integers(0, 3, 3)
                seq.append((x, y, rng.random(3) < 0.8))
            query = X3[rng.integers(len(X3))]
            a = pred_dist(T3, core.joint_posterior(T3, seq, eps, 2), query, 2)
            b = ref2.posterior_predictive(inputs3, behs3, seq, query, eps, 2)
            worst3 = max(worst3, max((abs(a.get(k, 0) - b.get(k, 0)) for k in set(a) | set(b)), default=0.0))
        result[family] = {"behaviours_n2": len(T), "behaviours_n3": len(T3), "reference_behaviours_n3": len(behs3),
                          "exhaustive_cases_n2": cases, "max_abs_difference_n2": worst, "sampled_cases_n3": 600, "max_abs_difference_n3": worst3}
    # factorised vs joint, unrestricted family, n=3, K=3
    X, T = build("full", 3, 3)
    maps = core.all_maps(3)
    Tm = core.table_from_maps(maps, X)
    worst = 0.0
    for t in range(1000):
        h = rng.integers(len(maps))
        eps = float(rng.choice([0.0, 0.1]))
        p, seq = core.factor_prior(3), []
        for _ in range(rng.integers(0, 6)):
            x = rng.integers(0, 4, 3)
            y = core.apply_map(maps[h], x)
            y = np.where(rng.random(3) < eps, (y + rng.integers(1, 4, 3)) % 4, y)
            m = rng.random(3) < 0.8
            seq.append((x, y, m))
            p = core.factor_update(p, x, y, m, eps, 3)
        joint = core.joint_posterior(Tm, seq, eps, 3)
        marg = np.stack([np.bincount(maps[:, j], weights=joint, minlength=4) for j in range(3)])
        prod = np.prod(p[np.arange(3)[None, :], maps], axis=1)
        worst = max(worst, float(np.abs(marg - p).max()), float(np.abs(prod - joint).max()))
    result["factorised_equals_joint_full_n3"] = {"cases": 1000, "max_abs_difference": worst}
    return result


def core_seed(k):
    return 3000 + k


def atlas():
    """Which situations arise, and how often a query is answerable without identification."""
    rows, summary = [], {}
    rng = np.random.default_rng(core_seed(12))
    for family in ("full", "perm", "grammar2", "guard"):
        X, T = build(family, 3, 2)
        for length in range(7):
            c = Counter()
            for t in range(1000):
                h = int(rng.integers(len(T)))
                seq = []
                for _ in range(length):
                    x = X[rng.integers(len(X))]
                    seq.append((x, T[h, core.input_index(x, 2)].astype(np.int64), np.ones(3, bool)))
                query = X[rng.integers(len(X))]
                post = core.joint_posterior(T, seq, 0.0, 2)
                state = core.epistemic_state(post, T, seq, query, 2)
                c[state] += 1
                c["truth_in_support"] += bool(post[h] > 0)
                if state in ("identified", "ambiguous_agreed"):
                    c["answered"] += 1
                    out = T[np.flatnonzero(post > 0)[0], core.input_index(query, 2)]
                    c["answered_correct"] += bool((out == T[h, core.input_index(query, 2)]).all())
                rows.append({"family": family, "n_obs": length, "task": t, "hidden": h, "state": state})
            summary[f"{family}/obs={length}"] = dict(c)
    core.save_raw("a_atlas_rows.jsonl", rows)
    return summary


def inadequacy():
    """Evidence from outside the declared family."""
    rng = np.random.default_rng(core_seed(13))
    out = {}
    X, T_full = build("full", 3, 3)
    families = {k: build(k, 3, 3)[1] for k in ("perm", "grammar2", "guard")}
    families["full"] = T_full
    sym = np.array([0, 2, 3, 1])
    generators = {
        "value_modifying": lambda x, t: sym[x],
        "content_guard": lambda x, t: x[[1, 0, 2]] if x[0] == 0 else x[[2, 1, 0]],
        "stateful_alternating": lambda x, t: x[[1, 0, 2]] if t % 2 == 0 else x[[0, 2, 1]],
    }
    for gname, gen in generators.items():
        for fam, T in families.items():
            for length in (1, 2, 4, 8):
                c = Counter()
                for task in range(300):
                    seq = []
                    for t in range(length):
                        x = X[rng.integers(len(X))]
                        seq.append((x, np.asarray(gen(x, t)), np.ones(3, bool)))
                    post = core.joint_posterior(T, seq, 0.0, 3)
                    c[core.epistemic_state(post, T, seq, X[rng.integers(len(X))], 3)] += 1
                rejected = c["out_of_grammar"] + c["contradictory"]
                out[f"{gname}/{fam}/obs={length}"] = {"rejected_rate": rejected / 300, "states": dict(c)}
    return out


def coherence():
    """Per-coordinate argmax versus the joint mode on constrained families."""
    rng = np.random.default_rng(core_seed(14))
    out, packet = {}, []
    for fam, n in (("perm", 3), ("perm", 4), ("grammar2", 3), ("grammar2", 4)):
        maps = core.permutation_maps(n) if fam == "perm" else core.grammar2_maps(n)[0]
        member = {tuple(m) for m in maps}
        X = core.all_inputs(n, 2)
        T = core.table_from_maps(maps, X)
        for length in (1, 2, 3):
            inco, point_ok, joint_ok, pred_ok = [], [], [], []
            for task in range(1000):
                h = int(rng.integers(len(maps)))
                seq = []
                for _ in range(length):
                    x = rng.integers(1, 3, n)
                    seq.append((x, core.apply_map(maps[h], x), np.ones(n, bool)))
                post = core.joint_posterior(T, seq, 0.0, 2)
                marg = np.stack([np.bincount(maps[:, j], weights=post, minlength=n + 1) for j in range(n)])
                point = (marg + 1e-9 * rng.random(marg.shape) * (marg > 0)).argmax(1)
                mode = maps[rng.choice(np.flatnonzero(post >= post.max() - 1e-12))]
                q = rng.permutation(np.arange(1, n + 1)) % 3
                truth = core.apply_map(maps[h], q)
                dist = pred_dist(T, post, q, 2)
                pred_ok.append(max(dist, key=dist.get) == tuple(int(v) for v in truth))
                bad = tuple(point) not in member
                inco.append(bad)
                point_ok.append(bool((core.apply_map(point, q) == truth).all()))
                joint_ok.append(bool((core.apply_map(mode, q) == truth).all()))
                if bad and len([p for p in packet if p["family"] == fam]) < 3:
                    packet.append({"family": fam, "n": n, "observations": [[x.tolist(), y.tolist()] for x, y, _ in seq],
                                   "per_coordinate_argmax": point.tolist(), "consistent_members": maps[post > 0].tolist()})
            out[f"{fam}/n={n}/obs={length}"] = {"incoherent_rate": float(np.mean(inco)), "U0_point_query_accuracy": stats.ci(point_ok),
                                              "U1_joint_map_hypothesis_query_accuracy": stats.ci(joint_ok),
                                              "U1_joint_predictive_query_accuracy": stats.ci(pred_ok)}
    return out, packet


def selective_risk():
    """Noisy evidence: act only when the predictive mode is >= 0.95."""
    rng = np.random.default_rng(core_seed(15))
    maps = core.all_maps(3)
    X = core.all_inputs(3, 3)
    T = core.table_from_maps(maps, X)
    out, rows = {}, []
    for eps_true, eps_model in ((0.1, 0.1), (0.1, 0.02), (0.1, 0.3), (0.25, 0.1)):
        for length in (2, 4, 8, 16):
            acted, wrong, conf, ok = [], [], [], []
            for task in range(600):
                h = int(rng.integers(len(maps)))
                seq = []
                for _ in range(length):
                    x = rng.integers(0, 4, 3)
                    y = core.apply_map(maps[h], x)
                    y = np.where(rng.random(3) < eps_true, (y + rng.integers(1, 4, 3)) % 4, y)
                    seq.append((x, y, np.ones(3, bool)))
                q = rng.integers(0, 4, 3)
                dist = pred_dist(T, core.joint_posterior(T, seq, eps_model, 3), q, 3)
                best = max(dist, key=dist.get)
                correct = best == tuple(int(v) for v in core.apply_map(maps[h], q))
                conf.append(dist[best])
                ok.append(correct)
                acted.append(dist[best] >= 0.95)
                if acted[-1]:
                    wrong.append(not correct)
                rows.append({"eps_true": eps_true, "eps_model": eps_model, "n_obs": length, "task": task, "confidence": dist[best], "correct": bool(correct)})
            conf_a, ok_a = np.array(conf), np.array(ok, float)
            bins = np.minimum((conf_a * 10).astype(int), 9)
            ece = sum(abs(ok_a[bins == b].mean() - conf_a[bins == b].mean()) * (bins == b).mean() for b in range(10) if (bins == b).any())
            out[f"true={eps_true}/assumed={eps_model}/obs={length}"] = {
                "coverage": float(np.mean(acted)), "selective_risk": float(np.mean(wrong)) if wrong else None,
                "point_accuracy": float(ok_a.mean()), "ece": float(ece)}
    core.save_raw("a_selective_risk_rows.jsonl", rows)
    return out


def main():
    p = parity()
    core.save_json("JOINT-HYPOTHESIS-VERIFICATION.json", {"schema": "ae03.joint_hypothesis_verification/1", "parity": p})
    print("parity", {k: (v.get("max_abs_difference_n2"), v.get("max_abs_difference_n3", v.get("max_abs_difference"))) for k, v in p.items()})
    a = atlas()
    inad = inadequacy()
    coh, packet = coherence()
    sel = selective_risk()
    core.save_json("a_exact_summary.json", {"atlas": a, "inadequacy": inad, "coherence": coh, "selective_risk": sel})
    core.save_json("lacey_coherence_packet.json", packet)
    for k, v in a.items():
        if k.endswith(("obs=1", "obs=3", "obs=6")):
            print(k, v)
    for k, v in coh.items():
        print(k, round(v["incoherent_rate"], 3), round(v["U0_point_query_accuracy"]["estimate"], 3), round(v["U1_joint_map_hypothesis_query_accuracy"]["estimate"], 3), round(v["U1_joint_predictive_query_accuracy"]["estimate"], 3))
    for k, v in sel.items():
        print(k, v)
    for k, v in inad.items():
        if k.endswith("obs=4"):
            print(k, v["rejected_rate"])


if __name__ == "__main__":
    main()
