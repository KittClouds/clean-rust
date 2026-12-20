"""ES-00A: frozen instrument admission and baseline recovery.

1. Source identity: hash each admitted predecessor source file and compare with that campaign's frozen manifest.
2. Checkpoint identity: AE-03 proposal checkpoints against the AE-03 bank freeze.
3. Small-reference parity (G1):
   P1 AE-03 factored posterior = exact joint posterior marginals (unrestricted SourceMap, n = 3, 4, noise 0 and 0.1)
   P2 AE-03 acquisition policies reproduce recorded AE-03 summaries (T0 A1/A4/A6-s31/A7-s31; N12 R32 and CA)
   P3 AE-04 exact DP = independent policy enumeration (AE-04 verifier) on small instances
   P4 AE-04 receding-horizon R1/R2 <= DP (regret >= 0)
   P5 AE-04R canonical table root = AE-04 DP; C0-literal rows reproduce; C1 factored = joint; Lagrangian U >= V
   P6 AE-04R constructive engine literal W1 and W2
Writes FROZEN-INSTRUMENT-ADMISSION.json and PREDECESSOR-PARITY-RECEIPTS.json.
"""
from __future__ import annotations

import sys

sys.dont_write_bytecode = True

import hashlib  # noqa: E402
import json  # noqa: E402
import time  # noqa: E402
from fractions import Fraction as F  # noqa: E402
from pathlib import Path  # noqa: E402

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
from es00 import paths  # noqa: E402
from es00.ledger import journal  # noqa: E402

import numpy as np  # noqa: E402


def sha(p: Path):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def check_sources():
    out = {}
    specs = [
        ("AE-03", paths.AE03, ["ae03/core.py", "ae03/acquire.py", "ae03/models.py", "ae03/stats.py", "runs/run_b_acquisition.py"],
         "repo_files"),
        ("AE-04", paths.AE04, ["ae04/exact.py", "ae04/cost.py", "runs/run_approximate_planning.py", "runs/run_foresight_atlas.py",
                               "verifier/enumerator.py"], "repo_files"),
        ("AE-04R", paths.AE04R, ["ae04r/tabular.py", "ae04r/restore.py", "ae04r/constructive.py", "runs/r00_adjudication.py",
                                 "runs/r01_transport_kill.py", "runs/r02_r05_composition.py", "runs/reconcile_c0_literal.py",
                                 "runs/reconcile_w1_w2_literal.py"], "repo_files"),
    ]
    for camp, root, files, key in specs:
        fz = json.loads((root / "manifests" / "SOURCE-AND-GENERATION-FREEZE.json").read_text(encoding="utf-8"))
        rows = {}
        for rel in files:
            h = sha(root / rel)
            frozen = fz.get(key, {}).get(rel, {}).get("sha256")
            rows[rel] = {"sha256": h, "frozen_sha256": frozen,
                         "status": "match" if frozen == h else ("not_in_freeze" if frozen is None else "MISMATCH")}
        out[camp] = {"root": str(root), "freeze_stamp": fz.get("frozen_at_utc") or fz.get("stamp") or fz.get("generation"),
                     "files": rows}
    fz3 = json.loads((paths.AE03 / "manifests" / "SOURCE-AND-GENERATION-FREEZE.json").read_text(encoding="utf-8"))
    ck = {}
    for s in (31, 32, 33):
        p = paths.AE03_CKPT / f"proposal_s{s}.pt"
        frozen = fz3["ae03_bank"].get(f"checkpoints/proposal_s{s}.pt", {}).get("sha256")
        ck[f"proposal_s{s}"] = {"sha256": sha(p), "frozen_sha256": frozen, "status": "match" if sha(p) == frozen else "MISMATCH"}
    out["AE-03-checkpoints"] = ck
    return out


def p1_factored_vs_joint():
    from ae03 import core
    rng = np.random.default_rng(600000)
    worst, cases = 0.0, 0
    for n in (3, 4):
        K = 3
        maps = core.all_maps(n)
        for eps in (0.0, 0.1):
            for task in range(15):
                a = rng.integers(0, n + 1, n)
                p = core.factor_prior(n)
                obs = []
                for _ in range(3):
                    x = rng.integers(1, K + 1, n)
                    y = core.apply_map(a, x)
                    if eps:
                        y = np.where(rng.random(n) < eps, (y + rng.integers(1, K + 1, n)) % (K + 1), y)
                    rev = np.ones(n, bool)
                    obs.append((x, y, rev))
                    p = core.factor_update(p, x, y, rev, eps, K)
                lp = np.zeros(len(maps))
                for x, y, rev in obs:
                    lp += core.log_lik_values(core.apply_map(maps, x[None]), y, rev, eps, K)
                w = np.exp(lp - lp.max())
                w /= w.sum()
                marg = np.stack([np.bincount(maps[:, j], weights=w, minlength=n + 1) for j in range(n)])
                worst = max(worst, float(np.abs(marg - p).max()))
                cases += 1
    return {"cases": cases, "max_abs_marginal_diff": worst, "pass": worst <= 1e-9}


def p2_acquisition_reproduction():
    import torch
    sys.path.insert(0, str(paths.AE03 / "runs"))
    import run_b_acquisition as B
    from ae03.models import Proposal
    hist = json.loads((paths.AE03 / "manifests" / "ACQUISITION-POLICY-COMPARISON.json").read_text(encoding="utf-8"))
    model = Proposal()
    model.load_state_dict(torch.load(paths.AE03_CKPT / "proposal_s31.pt", map_location="cpu"))
    model.eval()
    sp = B.specs()
    rows = []
    for terr, policy, seed in (("T0_trivial_control", "A1_random", 0), ("T0_trivial_control", "A4_exact_eig", 0),
                               ("T0_trivial_control", "A6_learned", 31), ("T0_trivial_control", "A7_learned_plus_exact", 31),
                               ("N12_large_action_space", "R32_random_plus_exact", 0),
                               ("N12_large_action_space", "CA_coordinate_ascent", 0)):
        gen = torch.Generator().manual_seed(seed + 5)
        torch.manual_seed(seed + 5)
        t0 = time.perf_counter()
        res = [B.episode(policy, model if seed else None, sp[terr], task, gen) for task in range(B.TASKS)]
        el = time.perf_counter() - t0
        got = B.summarise(res)
        rec = hist["territories"][terr]["policies"][policy][str(seed)]
        keys = ("mean_observations", "solved_rate", "false_claim", "accuracy_final")
        diffs = {k: abs(got[k] - rec[k]) for k in keys}
        rows.append({"territory": terr, "policy": policy, "seed": seed, "reproduced": {k: got[k] for k in keys},
                     "recorded": {k: rec[k] for k in keys}, "max_abs_diff": max(diffs.values()),
                     "exact_match": max(diffs.values()) == 0.0, "elapsed_s": round(el, 2),
                     "plan_ms_per_decision_now": got["plan_ms_per_decision"], "plan_ms_per_decision_recorded": rec["plan_ms_per_decision"]})
    return {"rows": rows, "pass": all(r["max_abs_diff"] <= 1e-9 for r in rows)}


def small_bit_problem(rng, M, A, budget):
    from ae04 import exact as X
    prior = tuple((w, F(1, M)) for w in range(M))
    acts = []
    for k in range(A):
        bits = [int(b) for b in rng.integers(0, 2, M)]
        r = F(9, 10) if rng.random() < 0.5 else F(1)

        def ch(w, bits=bits, r=r):
            b = bits[w]
            return {b: F(1)} if r == 1 else {b: r, 1 - b: 1 - r}
        acts.append(X.Action(f"a{k}", ch))
    return X.Problem(prior=prior, target=lambda w: w % 2 if M > 2 else w, actions=tuple(acts), budget=budget)


def p3_p4_ae04():
    from ae04 import exact as X
    sys.path.insert(0, str(paths.AE04))
    from verifier import enumerator as E
    import run_approximate_planning as AP
    rng = np.random.default_rng(600100)
    rows = []
    for i in range(12):
        M, A, b = (3, 3, 2) if i < 6 else (4, 3, 3)
        prob = small_bit_problem(rng, M, A, b)
        dp = X.optimal_value(prob)[0]
        en = E.optimal_by_enumeration(prob.prior, [{"name": a.name, "channel": a.channel} for a in prob.actions], prob.target, prob.budget)
        en = en[0] if isinstance(en, tuple) else en
        r1, r2 = AP.receding_policy_value(prob, 1), AP.receding_policy_value(prob, 2)
        rows.append({"M": M, "A": A, "budget": b, "dp": str(dp), "enumeration": str(en), "R1": str(r1), "R2": str(r2),
                     "dp_eq_enum": dp == en, "R1_le_dp": r1 <= dp, "R2_le_dp": r2 <= dp})
    return {"rows": rows, "pass": all(r["dp_eq_enum"] and r["R1_le_dp"] and r["R2_le_dp"] for r in rows)}


def p5_ae04r():
    from ae04 import exact as X
    from ae04r import tabular as T
    import r02_r05_composition as C
    from r01_transport_kill import to_tab
    from r00_adjudication import TERR
    import reconcile_c0_literal as C0
    res = {}
    roots = []
    for ti, (tname, cfg) in enumerate(TERR.items()):
        tab = to_tab(600200 + ti, cfg, 3)
        _, root = T.build_table(tab.to_problem(), 3, {i: i for i in range(len(tab.prior))})
        roots.append(root == X.optimal_value(tab.to_problem())[0])
    res["canonical_table_root_eq_dp"] = {"cases": len(roots), "equal": sum(roots)}
    lib = C.build_library()
    stored = json.loads((paths.AE04R / "manifests" / "C0-LITERAL.json").read_text(encoding="utf-8"))["rows"][:6]
    rep = []
    for r in stored:
        i, j = r["pair"]
        v, _ = C0.joint_separate_budgets(lib[i], lib[j], *r["budgets"])
        rep.append(str(v) == r["S0_joint"])
    res["c0_literal_rows_reproduced"] = {"cases": len(rep), "equal": sum(rep)}
    c1 = []
    for (i, j) in ((0, 1), (2, 5), (3, 7)):
        s0, s3 = C.s0_add(lib[i], lib[j], 2), C.s3_add(lib[i], lib[j], 2)
        U = min(C.J_local(lib[i], lam) + C.J_local(lib[j], lam) + lam * 2 for lam in C.LAMBDAS[::5])
        c1.append({"pair": [i, j], "s0_eq_s3": s0 == s3, "U_ge_V": U >= s0})
    res["c1_factored_and_bound"] = c1
    res["pass"] = (res["canonical_table_root_eq_dp"]["equal"] == len(roots) and all(rep)
                   and all(x["s0_eq_s3"] and x["U_ge_V"] for x in c1))
    return res


def p6_constructive():
    import reconcile_w1_w2_literal as W
    w1, w2 = W.w1(), W.w2()
    return {"W1": {"status": w1["status"], "fixed": w1["observed"]["fixed_allocation"], "adaptive": w1["observed"]["adaptive_optimum_recursion"]},
            "W2": {"status": w2["status"], "greedy": w2["observed"]["greedy_immediate_reward"], "optimal": w2["observed"]["optimal_recursion"]},
            "pass": w1["status"] == "reproduced" and w2["status"] == "reproduced"}


INSTRUMENTS = [
    ("Exact joint inference", "AE-03 core.joint_posterior / log_lik_values over explicit hypothesis tables", "exact (float64)"),
    ("Exact factored inference", "AE-03 core.factor_update (exact for unrestricted SourceMap with product prior)", "exact within family (float64)"),
    ("Fixed experimental designs", "AE-03 acquire.code_schedule (A2_canonical); AE-04 fixed_design_value", "non-adaptive"),
    ("Random candidate selection", "AE-03 A1_random", "baseline"),
    ("Exact expected information gain", "AE-03 acquire.eig over an explicit pool (A4)", "exact one-step score (float64)"),
    ("Exact task-risk selection", "AE-03 acquire.expected_risk (A5)", "exact one-step score (float64)"),
    ("Coordinate ascent", "AE-03 acquire.coordinate_ascent (CA)", "approximate search"),
    ("Random-32 exact scoring", "AE-03 R32_random_plus_exact", "bounded search"),
    ("Frozen learned proposal", "AE-03 models.Proposal, checkpoints s31-s33 (A6)", "learned, frozen"),
    ("Frozen learned-plus-exact proposal", "AE-03 A7 (32 proposals + exact EIG)", "learned + exact verification"),
    ("Exact sequential DP", "AE-04 exact.optimal_value (memoised history-joint DP)", "exact (Fraction)"),
    ("Receding-horizon planning", "AE-04 run_approximate_planning.receding_policy_value (R1, R2)", "approximate"),
    ("Persistent memoization", "AE-04 optimal_value memo (within call)", "exact"),
    ("Canonical memoization", "AE-04R tabular.canonical + build_table + transported_walk", "exact under admissible relabelling"),
    ("Compiled belief-state policies", "AE-04R tabular tables + restore.continue_episode", "exact on reachable states"),
    ("Local value frontiers", "AE-04R r02_r05_composition.curve / s4", "exact per component"),
    ("Factored adaptive coordination", "AE-04R r02_r05_composition.s3_add / s3_mult; reconcile_c0_literal", "exact under independence"),
    ("Existing Lagrangian relaxation", "AE-04R r02_r05_composition.J_local (U(lambda))", "valid upper bound"),
    ("Constructive transition engine", "AE-04R ae04r/constructive.py (REC01)", "exact (Fraction)"),
]


def main():
    journal("ES-00A", "started")
    t0 = time.perf_counter()
    src = check_sources()
    parity = {}
    for name, fn in (("P1_factored_vs_joint", p1_factored_vs_joint), ("P3_P4_ae04_dp_enum_receding", p3_p4_ae04),
                     ("P5_ae04r_tables_composition_bounds", p5_ae04r), ("P6_constructive_W1_W2", p6_constructive),
                     ("P2_ae03_acquisition_reproduction", p2_acquisition_reproduction)):
        t = time.perf_counter()
        try:
            parity[name] = fn()
        except Exception as e:  # noqa: BLE001  (recorded, not hidden)
            parity[name] = {"pass": False, "error": repr(e)}
        parity[name]["elapsed_s"] = round(time.perf_counter() - t, 2)
        print(name, parity[name].get("pass"), parity[name].get("error", ""), flush=True)
    mismatches = [(c, f) for c, v in src.items() for f, r in (v.get("files", v)).items() if r.get("status") == "MISMATCH"]
    pmap = {"Exact joint inference": "P1", "Exact factored inference": "P1", "Exact sequential DP": "P3",
            "Receding-horizon planning": "P4", "Canonical memoization": "P5", "Compiled belief-state policies": "P5",
            "Local value frontiers": "P5", "Factored adaptive coordination": "P5", "Existing Lagrangian relaxation": "P5",
            "Constructive transition engine": "P6", "Persistent memoization": "P3"}
    pkey = {"P1": "P1_factored_vs_joint", "P3": "P3_P4_ae04_dp_enum_receding", "P4": "P3_P4_ae04_dp_enum_receding",
            "P5": "P5_ae04r_tables_composition_bounds", "P6": "P6_constructive_W1_W2", "P2": "P2_ae03_acquisition_reproduction"}
    adm = []
    for name, src_desc, contract in INSTRUMENTS:
        pk = pkey[pmap.get(name, "P2")]
        ok = parity[pk].get("pass", False)
        adm.append({"instrument": name, "source": src_desc, "contract": contract, "parity_receipt": pk,
                    "admitted": bool(ok and not mismatches), "reason": "parity pass and source match" if ok and not mismatches
                    else ("source mismatch" if mismatches else "parity not passed")})
    out = {"schema": "es00.frozen_instrument_admission/1", "authority": "proposed", "qualification": "HOLD",
           "source_identity": src, "source_mismatches": mismatches, "instruments": adm,
           "unavailable": [
               {"item": "Notebook records note_661d3beec0b14bc4, note_507a6a10221d414d, note_5609c0afc4864f54, note_6db986f5758b4e40, note_259dff1d614646a1, note_df31f094e46a41f6",
                "status": "unavailable: no Notebook read route in this session; recorded as unread"},
               {"item": "Library artifacts art_b40dc943021c3910, art_ed21efa0e6338f7e, art_41f0e24ffd7654a1, art_6ad6eddef7d1475c, art_aa057ecc8c6b1310",
                "status": "art_* locators are not resolvable through the local V03 CLI; the frozen local workspaces they derive from are admitted instead"}],
           "learned_inference_contract": "AE-03 models.Proposal; state_dict from checkpoint; CPU; greedy=True for A6, 32 sampled for A7; torch.Generator seeded seed+5 per (cell, seed) as in AE-03",
           "elapsed_s": round(time.perf_counter() - t0, 1)}
    (paths.MAN / "FROZEN-INSTRUMENT-ADMISSION.json").write_text(json.dumps(out, indent=1), encoding="utf-8")
    (paths.MAN / "PREDECESSOR-PARITY-RECEIPTS.json").write_text(json.dumps({"schema": "es00.parity/1", "receipts": parity}, indent=1, default=str), encoding="utf-8")
    journal("ES-00A", "done", f"mismatches {len(mismatches)}; parity " + ", ".join(f"{k}={v.get('pass')}" for k, v in parity.items()))
    print("mismatches", mismatches)
    print("admitted", sum(a["admitted"] for a in adm), "/", len(adm))


if __name__ == "__main__":
    main()
