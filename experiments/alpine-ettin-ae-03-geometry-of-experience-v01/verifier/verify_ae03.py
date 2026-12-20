"""Recompute AE-03 headline claims from raw rows and prove the checks can fail.

Aggregation here uses only the standard library plus raw files. Implementations
under test are imported only to be compared with ref2 or deliberately broken.
Same author and same model as the implementation: not an independent review.
"""
from __future__ import annotations

import copy
import json
import sys
from collections import defaultdict
from pathlib import Path

import numpy as np

ROOT = Path(__file__).resolve().parents[1]
sys.path[:0] = [str(ROOT), str(ROOT / "verifier"), str(ROOT / "runs")]
import ref2  # noqa: E402

MAN = ROOT / "manifests"
RAW = Path(r"D:\Kinetic-Kammi\Research-Banks\AE-03\raw")


def load(name):
    return json.loads((MAN / name).read_text(encoding="utf-8"))


def raw(name):
    with open(RAW / name, encoding="utf-8") as f:
        for line in f:
            yield json.loads(line)


def mean(xs):
    xs = list(xs)
    return sum(xs) / len(xs)


def check_acquisition(summary, rows):
    groups = defaultdict(list)
    for r in rows:
        groups[(r["territory"], r["policy"], str(r["seed"]))].append(r)
    bad = []
    for t, cell in summary["territories"].items():
        for policy, seeds in cell["policies"].items():
            for seed, s in seeds.items():
                g = groups.get((t, policy, seed), [])
                if len(g) != s["n"] or abs(mean(r["obs"] for r in g) - s["mean_observations"]) > 1e-9 \
                        or abs(mean(r["solved"] for r in g) - s["solved_rate"]) > 1e-9:
                    bad.append(f"{t}/{policy}/{seed}")
    # a noise-free claim of identification must be correct
    clean = ("T0_trivial_control", "T1_repeated_values", "T2_partial_observation", "T6_costly_labels", "N8_arity_transfer", "N12_large_action_space")
    false_claims = sum(r.get("false_claim", False) for r in rows if r["territory"] in clean)
    return {"cells_mismatched": bad, "noise_free_false_identifications": int(false_claims)}


def check_learned(summary, rows):
    states, conf, hit = defaultdict(list), defaultdict(list), defaultdict(list)
    for r in rows:
        key = f"{r['variant']}/s{r['seed']}"
        if r["n"] in (3, 4):
            if "exact_state" in r:
                states[key].append(r["exact_state"] == r["model_state"])
            conf[key] += r["conf"]
            hit[key] += r["hit"]
    bad = []
    for key, s in summary.items():
        c, h = np.array(conf[key]), np.array(hit[key], float)
        b = np.minimum((c * 10).astype(int), 9)
        ece = sum(abs(h[b == i].mean() - c[b == i].mean()) * (b == i).mean() for i in range(10) if (b == i).any())
        if abs(mean(states[key]) - s["G3_state_agreement_train_arity"]["estimate"]) > 1e-9 or abs(ece - s["G3_ece_train_arity"]) > 1e-4:
            bad.append(key)
    return {"models_checked": len(summary), "mismatched": bad}


def check_developmental(summary, rows):
    groups = defaultdict(list)
    for r in rows:
        groups[(r["specimen"], r["condition"])].append(r["accuracy_by_step"])
    bad = []
    for spec, conds in summary["specimens"].items():
        for cond, m in conds.items():
            a = np.array(groups[(spec, cond)])
            if len(a) != 600 or abs(a[:, -1].mean() - m["final_accuracy"]["estimate"]) > 1e-3:
                bad.append(f"{spec}/{cond}")
            if "median_adaptation_latency" in m:
                done = a[:, 20:] == 1.0
                lat = np.where(done.any(1), done.argmax(1) + 1, 21)
                if float(np.median(lat)) != m["median_adaptation_latency"]:
                    bad.append(f"{spec}/{cond}/latency")
    return {"cells_mismatched": bad}


def check_stress(summary, rows):
    """Successor and comparator retention/latency recomputed from per-stream rows."""
    groups = defaultdict(list)
    for r in rows:
        groups[(r["specimen"], r["schedule"], r["condition"])].append(r)
    bad = []
    for spec, schedules in summary["results"].items():
        for schedule, conds in schedules.items():
            for cond, m in conds.items():
                g = groups[(spec, schedule, cond)]
                if "retention_after_corruption" in m:
                    off = {"single_corrupt": 0, "correlated_corrupt": 6, "burst": 2}[cond]
                    kept = [r["accuracy_by_step"][r["tc"] + off] for r in g if r["accuracy_by_step"][r["tc"] - 1] == 1.0]
                    if abs(mean(kept) - m["retention_after_corruption"]["estimate"]) > 2e-3:
                        bad.append(f"{spec}/{schedule}/{cond}")
                if "median_adaptation_latency" in m:
                    lat = []
                    for r in g:
                        tail = r["accuracy_by_step"][r["tx"]:]
                        lat.append(tail.index(1.0) + 1 if 1.0 in tail else len(r["accuracy_by_step"]) - r["tx"] + 1)
                    if float(np.median(lat)) != m["median_adaptation_latency"]:
                        bad.append(f"{spec}/{schedule}/{cond}/latency")
    return {"cells_mismatched": bad}


def check_continuity(receipt):
    cr3 = [c["CR3"] for c in receipt["cells"].values()]
    return {"cr3_trajectory_mismatches": sum(c["trajectory_mismatches"] for c in cr3),
            "cr3_belief_not_bit_equal": sum(c["steps"] - c["belief_bit_equal_steps"] for c in cr3),
            "tamper_accepted": [k for k, v in receipt["tamper"].items() if v == "ACCEPTED"]}


def filter_against_path_enumeration(cases=40):
    """The change-point filter vs brute force over every hidden function path."""
    from ae03 import develop as dv
    hazard, worst = 0.025, 0.0
    for case in range(cases):
        s = dv.streams("change", 1, 4242 + case)
        liks = [dv.likelihood(s["xi"][0, t:t + 1], s["y"][0, t:t + 1])[0] for t in range(3)]
        # all (h0, h1, h2) paths of the switching chain, started uniform with one transition before h0
        h = dv.H
        trans = (1 - hazard) * np.eye(h) + hazard / h
        start = np.full(h, 1.0 / h)
        w = np.zeros(h)
        for h0 in range(h):
            w0 = start[h0] * liks[0][h0]
            w += ((w0 * trans[h0] * liks[1])[:, None] * trans * liks[2][None, :]).sum(0)
        w /= w.sum()
        b = start.copy()
        for l in liks:
            b = (1 - hazard) * b + hazard / h
            b = b * l
            b /= b.sum()
        worst = max(worst, float(np.abs(w - b).max()))
    return worst


def parity(update, trials=300, seed=99):
    """Factorised update vs brute-force reference on fresh cases."""
    rng = np.random.default_rng(seed)
    inputs, behs = ref2.behaviours("full", 3, 2)
    worst = 0.0
    for _ in range(trials):
        eps = float(rng.choice([0.0, 0.15]))
        a = rng.integers(0, 4, 3)
        p = np.full((3, 4), 0.25)
        seq = []
        for _ in range(rng.integers(1, 4)):
            x = rng.integers(0, 3, 3)
            y = np.array([0 if s == 0 else x[s - 1] for s in a])
            y = np.where(rng.random(3) < eps, (y + rng.integers(1, 3, 3)) % 3, y)
            m = np.ones(3, bool)
            seq.append((x, y, m))
            p = update(p, x, y, m, eps, 2)
        q = rng.integers(0, 3, 3)
        ref = ref2.posterior_predictive(inputs, behs, seq, q, eps, 2)
        src = np.concatenate([[0], q])
        pred = p @ np.eye(3)[src]
        for j in range(3):
            for v in range(3):
                worst = max(worst, abs(sum(w for k, w in ref.items() if k[j] == v) - pred[j, v]))
    return worst


def main():
    from ae03 import core
    acq_s, acq_r = load("ACQUISITION-POLICY-COMPARISON.json"), list(raw("b_acquisition_rows.jsonl"))
    lrn_s, lrn_r = load("a_learned_summary.json"), list(raw("a_learned_rows.jsonl"))
    dev_s, dev_r = load("d_developmental_summary.json"), list(raw("d_developmental_rows.jsonl"))
    cont = load("COLD-RESTORATION-RECEIPTS.json")
    checks = {
        "acquisition_recompute": check_acquisition(acq_s, acq_r),
        "learned_recompute": check_learned(lrn_s, lrn_r),
        "developmental_recompute": check_developmental(dev_s, dev_r),
        "continuity": check_continuity(cont),
        "developmental_stress_recompute": check_stress(load("d_baseline_summary.json"), list(raw("d_stress_rows.jsonl"))),
        "factorised_vs_ref2_fresh_seed": parity(core.factor_update),
        "changepoint_filter_vs_path_enumeration": filter_against_path_enumeration(),
    }

    # --- injected defects: each must be detected ---
    defects = {}

    def broken_noise(p, x, y, m, eps, K):
        return core.factor_update(p, x, y, m, eps, K + 1)

    def broken_empty(p, x, y, m, eps, K):
        return core.factor_update(p, x, np.where(y == 0, 1, y), m, eps, K)

    defects["noise_denominator_off_by_one"] = parity(broken_noise) > 1e-9
    defects["empty_read_as_symbol"] = parity(broken_empty) > 1e-9
    r = copy.deepcopy(acq_r)
    r[17]["obs"] += 1
    defects["one_acquisition_row_edited"] = bool(check_acquisition(acq_s, r)["cells_mismatched"])
    defects["acquisition_rows_dropped"] = bool(check_acquisition(acq_s, acq_r[:-5])["cells_mismatched"])
    s = copy.deepcopy(lrn_s)
    next(iter(s.values()))["G3_state_agreement_train_arity"]["estimate"] -= 0.01
    defects["learned_summary_edited"] = bool(check_learned(s, lrn_r)["mismatched"])
    d = copy.deepcopy(dev_s)
    d["specimens"]["M4_changepoint"]["change"]["median_adaptation_latency"] += 1
    defects["latency_summary_edited"] = bool(check_developmental(d, dev_r)["cells_mismatched"])
    c = copy.deepcopy(cont)
    next(iter(c["cells"].values()))["CR3"]["trajectory_mismatches"] = 1
    defects["continuity_mismatch_hidden"] = check_continuity(c)["cr3_trajectory_mismatches"] > 0

    import run_f_continuity as rf
    key = bytes(32)
    learner = rf.Learner()
    learner.tick((1, [0, 0, 0], 0), 3)
    blob = rf.seal(learner, "CR3", key)
    flipped = blob[:-2] + bytes([blob[-2] ^ 1]) + blob[-1:]

    def accepts(fn, data):
        try:
            fn(data, key)
            return True
        except Exception:
            return False

    def no_mac_restore(data, k):
        return json.loads(data[36:])

    defects["restore_without_authentication"] = accepts(no_mac_restore, blob[:4] + bytes(32) + blob[36:]) and not accepts(rf.restore, blob[:4] + bytes(32) + blob[36:])
    defects["flipped_bundle_rejected"] = not accepts(rf.restore, flipped)

    base = load("d_baseline_summary.json")
    edited = copy.deepcopy(base)
    edited["results"]["M4b_two_strike"]["late_26_32"]["single_corrupt"]["retention_after_corruption"]["estimate"] += 0.01
    defects["stress_retention_edited"] = bool(check_stress(edited, list(raw("d_stress_rows.jsonl")))["cells_mismatched"])

    ok = (not checks["developmental_stress_recompute"]["cells_mismatched"] and not checks["acquisition_recompute"]["cells_mismatched"] and checks["acquisition_recompute"]["noise_free_false_identifications"] == 0
          and not checks["learned_recompute"]["mismatched"] and not checks["developmental_recompute"]["cells_mismatched"]
          and checks["continuity"]["cr3_trajectory_mismatches"] == 0 and not checks["continuity"]["tamper_accepted"]
          and checks["factorised_vs_ref2_fresh_seed"] <= 1e-9 and checks["changepoint_filter_vs_path_enumeration"] <= 1e-9
          and all(defects.values()))
    receipt = {"schema": "ae03.independent_verification/1", "verdict": "PASS" if ok else "FAIL", "checks": checks,
               "injected_defects_detected": {k: bool(v) for k, v in defects.items()},
               "independence": {"numerical_reference": "ref2.py and path enumeration (separate code)", "implementation": "same author",
                                "process": "separate verifier process", "scientific_reviewer": "none", "confirmation_custodian": "none"}}
    (MAN / "INDEPENDENT-VERIFICATION-RECEIPT.json").write_text(json.dumps(receipt, indent=1, default=float), encoding="utf-8")
    print(json.dumps(receipt, indent=1, default=float))


if __name__ == "__main__":
    main()
