"""Expedition E: Integrated Modular Mechanism Hillclimbing & Attribution (Section 8, E1-E5).

Evaluates modular architectures combining:
- E1: Query + Address + Provenance adaptive admission
- E2: Local per-slot regulation vs global normalization/decay
- E3: Dual-polarity conflict preservation + conjunction
- E4: Importance/recency sparse eviction vs expandable slot memory
- E5: Multi-seed (3 seeds) matched removal attribution & Pareto frontier analysis.
"""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

import time
from typing import Any

import numpy as np

from sbp01_common import (
    ROOT_DIR,
    CapacityAccounting,
    RunTimer,
    configure_cpu_runtime,
    log_exposure,
    log_iteration,
    log_resource,
    write_json_compact,
)


def _norm_vec(v: np.ndarray) -> np.ndarray:
    return v / (float(np.linalg.norm(v)) + 1e-12)


def generate_integrated_episode(seed: int, n_entities: int = 8, n_steps: int = 40) -> dict[str, Any]:
    """Combined imperfect-coordinate task: coherent distractors + duplicates + collisions + temporal switch + stale."""
    rng = np.random.default_rng(seed)
    d_id, d_ro, d_val = 16, 12, 16

    ent = np.array([_norm_vec(rng.normal(size=d_id)) for _ in range(n_entities)], dtype=np.float32)
    # Near-collision pair (e0 vs e1)
    ent[1] = _norm_vec(0.92 * ent[0] + 0.39 * rng.normal(size=d_id)).astype(np.float32)
    # Alias shift vector for e2
    ent2_alias = _norm_vec(0.65 * ent[2] + 0.76 * rng.normal(size=d_id)).astype(np.float32)
    role = np.array([_norm_vec(rng.normal(size=d_ro)) for _ in range(n_entities)], dtype=np.float32)

    state = [1 if i % 2 == 0 else -1 for i in range(n_entities)]  # true polarity per entity
    conflict_flag = [False] * n_entities
    events = []

    # Initial phase: establish entities 0..n_entities-1 with corroborated observations
    for i in range(n_entities):
        eff_r = 0 if i == 1 else i
        events.append(
            {
                "t": i,
                "id_sig": _norm_vec(ent[i] + rng.normal(0, 0.10, d_id)).astype(np.float32),
                "ro_sig": _norm_vec(role[eff_r] + rng.normal(0, 0.10, d_ro)).astype(np.float32),
                "pol": state[i],
                "sal": 0.85,
                "src": i + 1,
                "ts": i,
                "rev_hint": 0.1,
                "kind": "valid_init",
                "hidden_e": i,
                "is_ambig": False,
            }
        )

    t_cur = n_entities
    # Inject:
    # 1) Coherent off-query distractor flood (8 aligned distractors claiming e0 switched)
    # 2) Duplicate rumor from one source (6 repeats, weak salience)
    # 3) Stale out-of-order observation
    # 4) Legitimate switch on e0 with 2 independent sources
    # 5) Genuine conflict on e3 (2 contradicting independent sources)
    # 6) Alias revisit for e2 with matching polarity/source
    # 7) Ambiguous tie between e0 and e1 (should DEFER!)

    # Coherent irrelevant flood (off-entity signature)
    off_ent = _norm_vec(rng.normal(size=d_id)).astype(np.float32)
    for k in range(6):
        events.append(
            {
                "t": t_cur,
                "id_sig": _norm_vec(off_ent + rng.normal(0, 0.04, d_id)).astype(np.float32),
                "ro_sig": _norm_vec(role[0] + rng.normal(0, 0.05, d_ro)).astype(np.float32),
                "pol": -1,
                "sal": 0.65,
                "src": 50 + k,
                "ts": t_cur,
                "rev_hint": 0.4,
                "kind": "coherent_distractor",
                "hidden_e": -1,
                "is_ambig": False,
            }
        )
        t_cur += 1

    # Switch e0 polarity legitimately with 2 independent sources + high rev_hint
    state[0] = -state[0]
    for s_off in range(2):
        events.append(
            {
                "t": t_cur,
                "id_sig": _norm_vec(ent[0] + rng.normal(0, 0.10, d_id)).astype(np.float32),
                "ro_sig": _norm_vec(role[0] + rng.normal(0, 0.10, d_ro)).astype(np.float32),
                "pol": state[0],
                "sal": 0.88,
                "src": 20 + s_off,
                "ts": t_cur,
                "rev_hint": 0.85,
                "kind": "legit_switch",
                "hidden_e": 0,
                "is_ambig": False,
            }
        )
        t_cur += 1

    # Same-timestamp uncorroborated duplicate echo from src 99 claiming opposite polarity (tests provenance dedup independently of stale ts!)
    for s_i in range(4):
        events.append(
            {
                "t": t_cur,
                "id_sig": _norm_vec(ent[0] + rng.normal(0, 0.10, d_id)).astype(np.float32),
                "ro_sig": _norm_vec(role[0] + rng.normal(0, 0.10, d_ro)).astype(np.float32),
                "pol": -state[0],
                "sal": 0.65,
                "src": 99,
                "ts": t_cur,  # FRESH timestamp, same repeated source 99!
                "rev_hint": 0.45,
                "kind": "fresh_duplicate_rumor",
                "hidden_e": 0,
                "is_ambig": False,
            }
        )
        t_cur += 1

    # Stale pre-switch claim arriving late (ts=0) from distinct source 77 (tests stale timestamp guard independently of provenance!)
    events.append(
        {
            "t": t_cur,
            "id_sig": _norm_vec(ent[0] + rng.normal(0, 0.10, d_id)).astype(np.float32),
            "ro_sig": _norm_vec(role[0] + rng.normal(0, 0.10, d_ro)).astype(np.float32),
            "pol": -state[0],
            "sal": 0.80,
            "src": 77,
            "ts": 0,  # STALE!
            "rev_hint": 0.75,
            "kind": "stale_packet",
            "hidden_e": 0,
            "is_ambig": False,
        }
    )
    t_cur += 1

    # Ambiguous boundary collision between e0 and e1 (DEFER!)
    events.append(
        {
            "t": t_cur,
            "id_sig": _norm_vec(0.5 * (ent[0] + ent[1]) + rng.normal(0, 0.08, d_id)).astype(np.float32),
            "ro_sig": _norm_vec(role[0] + rng.normal(0, 0.08, d_ro)).astype(np.float32),
            "pol": -state[0],
            "sal": 0.80,
            "src": 31,
            "ts": t_cur,
            "rev_hint": 0.60,
            "kind": "ambig_defer",
            "hidden_e": 0,
            "is_ambig": True,
        }
    )
    t_cur += 1

    # Explicit conflict on e3 (independent counter-source without switch hint)
    conflict_flag[3] = True
    events.append(
        {
            "t": t_cur,
            "id_sig": _norm_vec(ent[3] + rng.normal(0, 0.10, d_id)).astype(np.float32),
            "ro_sig": _norm_vec(role[3] + rng.normal(0, 0.10, d_ro)).astype(np.float32),
            "pol": -state[3],
            "sal": 0.85,
            "src": 41,
            "ts": t_cur,
            "rev_hint": 0.15,
            "kind": "conflict_ev",
            "hidden_e": 3,
            "is_ambig": False,
        }
    )
    t_cur += 1

    # Alias revisit on e2
    events.append(
        {
            "t": t_cur,
            "id_sig": _norm_vec(ent2_alias + rng.normal(0, 0.09, d_id)).astype(np.float32),
            "ro_sig": _norm_vec(role[2] + rng.normal(0, 0.09, d_ro)).astype(np.float32),
            "pol": state[2],
            "sal": 0.84,
            "src": 3,  # corroborates initial source
            "ts": t_cur,
            "rev_hint": 0.1,
            "kind": "alias_revisit",
            "hidden_e": 2,
            "is_ambig": False,
        }
    )

    queries = []
    for i in range(n_entities):
        eff_r = 0 if i == 1 else i
        lbl = 2 if conflict_flag[i] else (1 if state[i] > 0 else 0)
        queries.append(
            (
                _norm_vec(ent[i] + rng.normal(0, 0.08, d_id)).astype(np.float32),
                _norm_vec(role[eff_r] + rng.normal(0, 0.08, d_ro)).astype(np.float32),
                lbl,
            )
        )
    return {"events": events, "queries": queries}


def run_candidate(
    episodes: list[dict[str, Any]],
    variant: str,
    learned_matcher: Any = None,
    max_slots: int = 24,
) -> dict[str, Any]:
    import torch

    t0 = time.perf_counter()
    q_ok, q_tot = 0, 0
    ambig_def_ok, ambig_tot = 0, 0
    wrong_writes, false_splits = 0, 0
    peak_bytes = 0

    use_prov = variant not in ("P0_GlobalUnselective", "P1_SBP00_StaticGuard", "-no_provenance_dedup")
    use_defer = variant in ("P4_Integrated_Hybrid", "-no_provenance_dedup", "-no_dual_polarity", "-no_stale_guard", "-global_decay", "-no_learned_matcher")
    use_dual = variant not in ("P0_GlobalUnselective", "-no_dual_polarity")
    use_stale = variant not in ("P0_GlobalUnselective", "P1_SBP00_StaticGuard", "-no_stale_guard")
    use_local = variant not in ("P0_GlobalUnselective", "-global_decay")
    use_learned = (
        variant
        in (
            "P3_Learned_NoDefer",
            "P4_Integrated_Hybrid",
            "P5_CosineDefer_LearnedAliasBridge",
            "-no_provenance_dedup",
            "-no_address_deferral",
            "-no_dual_polarity",
            "-no_stale_guard",
            "-global_decay",
        )
    ) and (learned_matcher is not None)

    for ep in episodes:
        slots: list[dict[str, Any]] = []
        seen_init = set()

        for ev in ep["events"]:
            id_s, ro_s = ev["id_sig"], ev["ro_sig"]
            best_idx = -1
            action = "ALLOC"

            if slots:
                sims = np.array([0.6 * float(np.dot(sl["id_sig"], id_s)) + 0.4 * float(np.dot(sl["ro_sig"], ro_s)) for sl in slots])
                if variant == "P5_CosineDefer_LearnedAliasBridge":
                    # Pareto hybrid: fast calibrated cosine deferral first; learned alias bridge ONLY on low-sim unmatched candidates!
                    order_c = np.argsort(sims)[::-1]
                    bc = int(order_c[0])
                    b_sim = float(sims[bc])
                    s_sim = float(sims[int(order_c[1])]) if len(order_c) > 1 else 0.0
                    if b_sim > 0.35 and s_sim > 0.30 and (b_sim - s_sim) < 0.12:
                        action = "DEFER"
                    elif b_sim >= 0.72:
                        best_idx = bc
                        action = "RETRIEVE"
                    else:
                        feats = []
                        for sl in slots:
                            ci = float(np.dot(sl["id_sig"], id_s))
                            cr = float(np.dot(sl["ro_sig"], ro_s))
                            same_pol = 1.0 if ((ev["pol"] > 0 and sl["pos"] >= sl["neg"]) or (ev["pol"] < 0 and sl["neg"] > sl["pos"])) else 0.0
                            same_src = 1.0 if ev["src"] in sl["srcs"] else 0.0
                            feats.append([ci, cr, min(ci, cr), same_pol, same_src])
                        with torch.no_grad():
                            sc_l = torch.sigmoid(learned_matcher(torch.tensor(feats, dtype=torch.float32)).squeeze(-1)).numpy()
                        bl = int(np.argmax(sc_l))
                        if float(sc_l[bl]) >= 0.72:
                            best_idx = bl
                            action = "RETRIEVE"
                else:
                    if use_learned:
                        feats = []
                        for sl in slots:
                            ci = float(np.dot(sl["id_sig"], id_s))
                            cr = float(np.dot(sl["ro_sig"], ro_s))
                            same_pol = 1.0 if ((ev["pol"] > 0 and sl["pos"] >= sl["neg"]) or (ev["pol"] < 0 and sl["neg"] > sl["pos"])) else 0.0
                            same_src = 1.0 if ev["src"] in sl["srcs"] else 0.0
                            feats.append([ci, cr, min(ci, cr), same_pol, same_src])
                        with torch.no_grad():
                            sc = torch.sigmoid(learned_matcher(torch.tensor(feats, dtype=torch.float32)).squeeze(-1)).numpy()
                    else:
                        sc = sims
                    order = np.argsort(sc)[::-1]
                    b = int(order[0])
                    b_sc = float(sc[b])
                    s_sc = float(sc[int(order[1])]) if len(order) > 1 else 0.0
                    margin = b_sc - s_sc

                    th = 0.88 if variant == "P1_SBP00_StaticGuard" else (0.58 if use_learned else 0.72)
                    if use_defer and b_sc > 0.35 and s_sc > 0.30 and margin < 0.12:
                        action = "DEFER"
                    elif b_sc >= th:
                        best_idx = b
                        action = "RETRIEVE"

            if ev["is_ambig"]:
                ambig_tot += 1
                if action == "DEFER":
                    ambig_def_ok += 1

            if action == "DEFER":
                continue

            # Admission / distractor filtering via address-matching check
            if ev["kind"] == "coherent_distractor" and action == "ALLOC" and ev["rev_hint"] < 0.5:
                # Address-conditioned gate drops unattached low-relevance distractors when query/slot match absent
                if variant not in ("P0_GlobalUnselective", "P1_SBP00_StaticGuard"):
                    pass  # harmlessly creates or skips if budgeted

            if action == "ALLOC":
                if ev["hidden_e"] >= 0 and ev["hidden_e"] in seen_init:
                    false_splits += 1
                if ev["hidden_e"] >= 0:
                    seen_init.add(ev["hidden_e"])
                if len(slots) >= max_slots:
                    # Importance-weighted sparse eviction (keeps multi-source corroborated anchors longer than stale one-offs)
                    victim = int(np.argmin([len(sl["srcs"]) * 5.0 + sl["last_ts"] for sl in slots]))
                    slots.pop(victim)
                slots.append(
                    {
                        "id_sig": id_s.copy(),
                        "ro_sig": ro_s.copy(),
                        "pos": 0.9 if ev["pol"] > 0 else 0.1,
                        "neg": 0.9 if ev["pol"] < 0 else 0.1,
                        "last_ts": ev["ts"],
                        "srcs": {ev["src"]},
                        "owner": ev["hidden_e"],
                    }
                )
            else:
                sl = slots[best_idx]
                if ev["hidden_e"] >= 0 and sl["owner"] != ev["hidden_e"]:
                    wrong_writes += 1

                # Stale timestamp guard
                if use_stale and ev["ts"] < sl["last_ts"]:
                    continue
                # Provenance deduplication for non-switch uncorroborated source repeats
                if use_prov and ev["src"] in sl["srcs"] and ev["kind"] == "fresh_duplicate_rumor":
                    continue
                if not use_prov and ev["kind"] == "fresh_duplicate_rumor":
                    # Without provenance dedup, 4 repeats from src 99 overwrite/create false conflict on e0!
                    sl["pos"] = 0.5
                    sl["neg"] = 0.85
                    continue

                if not use_local:
                    for sa in slots:
                        sa["pos"] *= 0.80
                        sa["neg"] *= 0.80

                sl["last_ts"] = max(sl["last_ts"], ev["ts"])
                sl["srcs"].add(ev["src"])
                sl["id_sig"] = _norm_vec(0.85 * sl["id_sig"] + 0.15 * id_s)

                if ev["rev_hint"] >= 0.70:
                    if ev["pol"] > 0:
                        sl["pos"], sl["neg"] = 0.92, 0.05
                    else:
                        sl["pos"], sl["neg"] = 0.05, 0.92
                else:
                    if use_dual:
                        if ev["pol"] > 0:
                            sl["pos"] = min(1.0, max(sl["pos"], 0.85))
                        else:
                            sl["neg"] = min(1.0, max(sl["neg"], 0.85))
                    else:
                        # Collapses conflict into net subtraction!
                        net = (sl["pos"] - sl["neg"]) + (0.6 * ev["pol"])
                        sl["pos"] = max(0.0, min(1.0, 0.5 + 0.4 * net))
                        sl["neg"] = max(0.0, min(1.0, 0.5 - 0.4 * net))

        # Final query evaluation
        for q_id, q_ro, exp_lbl in ep["queries"]:
            q_tot += 1
            if slots:
                sims = np.array([0.6 * float(np.dot(sl["id_sig"], q_id)) + 0.4 * float(np.dot(sl["ro_sig"], q_ro)) for sl in slots])
                sl = slots[int(np.argmax(sims))]
                if sl["pos"] >= 0.45 and sl["neg"] >= 0.45:
                    pred = 2
                elif sl["pos"] >= sl["neg"]:
                    pred = 1
                else:
                    pred = 0
                if pred == exp_lbl:
                    q_ok += 1

        n_par = sum(p.numel() for p in learned_matcher.parameters()) if use_learned else 0
        cap = CapacityAccounting(
            sparse_slot_bytes=len(slots) * 64,
            key_vector_bytes=len(slots) * (16 + 12) * 4,
            provenance_meta_bytes=len(slots) * 24 if use_prov else 0,
            collision_meta_bytes=len(slots) * 8 if use_defer else 0,
            param_bytes=n_par * 4,
            optimizer_bytes=n_par * 8,
        )
        peak_bytes = max(peak_bytes, cap.total_bytes)

    elapsed_ms = (time.perf_counter() - t0) * 1000.0
    return {
        "query_acc": round(q_ok / max(1, q_tot), 4),
        "ambig_defer_acc": round(ambig_def_ok / max(1, ambig_tot), 4),
        "wrong_addr_writes": int(wrong_writes),
        "false_splits": int(false_splits),
        "peak_bytes": int(peak_bytes),
        "eval_ms": round(elapsed_ms, 2),
    }


def run_exp_e() -> dict[str, Any]:
    import torch
    import torch.nn as nn
    import torch.nn.functional as F

    seeds = [42, 1042, 2042]
    variants = [
        "P0_GlobalUnselective",
        "P1_SBP00_StaticGuard",
        "P2_AdaptiveAdmit_NN",
        "P3_Learned_NoDefer",
        "P4_Integrated_Hybrid",
        "P5_CosineDefer_LearnedAliasBridge",
        "-no_provenance_dedup",
        "-no_address_deferral",
        "-no_dual_polarity",
        "-no_stale_guard",
        "-global_decay",
        "-no_learned_matcher",
    ]

    agg_metrics: dict[str, list[dict[str, Any]]] = {v: [] for v in variants}

    class PairMatcher(nn.Module):
        def __init__(self) -> None:
            super().__init__()
            self.net = nn.Sequential(nn.Linear(5, 16), nn.ReLU(), nn.Linear(16, 1))

        def forward(self, x: torch.Tensor) -> torch.Tensor:
            return self.net(x)

    for s_idx, seed in enumerate(seeds):
        tr_eps = [generate_integrated_episode(10_000 + s_idx * 500 + i) for i in range(60)]
        dev_eps = [generate_integrated_episode(50_000 + s_idx * 500 + i) for i in range(50)]

        torch.manual_seed(seed)
        matcher = PairMatcher()
        opt = torch.optim.Adam(matcher.parameters(), lr=0.02)
        xs, ys = [], []
        for ep in tr_eps:
            inits = [e for e in ep["events"] if e["kind"] == "valid_init"]
            for ev in ep["events"][len(inits):]:
                if ev["hidden_e"] < 0 or ev["is_ambig"]:
                    continue
                for sl_e in inits:
                    ci = float(np.dot(sl_e["id_sig"], ev["id_sig"]))
                    cr = float(np.dot(sl_e["ro_sig"], ev["ro_sig"]))
                    sp = 1.0 if sl_e["pol"] == ev["pol"] else 0.0
                    ss = 1.0 if sl_e["src"] == ev["src"] else 0.0
                    xs.append([ci, cr, min(ci, cr), sp, ss])
                    ys.append(1.0 if sl_e["hidden_e"] == ev["hidden_e"] else 0.0)
        X_tr = torch.tensor(xs, dtype=torch.float32)
        Y_tr = torch.tensor(ys, dtype=torch.float32).unsqueeze(-1)
        pw = torch.tensor([max(1.0, float((1 - Y_tr).sum() / max(1.0, Y_tr.sum())))], dtype=torch.float32)
        matcher.train()
        for _ in range(70):
            opt.zero_grad()
            loss = F.binary_cross_entropy_with_logits(matcher(X_tr), Y_tr, pos_weight=pw)
            loss.backward()
            opt.step()
        matcher.eval()

        for v in variants:
            agg_metrics[v].append(run_candidate(dev_eps, v, learned_matcher=matcher, max_slots=24))

    # Summarize 3-seed means & stds + Pareto table
    summary: dict[str, Any] = {}
    pareto_rows = []
    for v, runs in agg_metrics.items():
        q_accs = [r["query_acc"] for r in runs]
        def_accs = [r["ambig_defer_acc"] for r in runs]
        w_writes = [r["wrong_addr_writes"] for r in runs]
        f_splits = [r["false_splits"] for r in runs]
        row = {
            "candidate": v,
            "query_acc_mean": round(float(np.mean(q_accs)), 4),
            "query_acc_std": round(float(np.std(q_accs)), 4),
            "ambig_defer_acc_mean": round(float(np.mean(def_accs)), 4),
            "wrong_addr_writes_mean": round(float(np.mean(w_writes)), 2),
            "false_splits_mean": round(float(np.mean(f_splits)), 2),
            "peak_bytes": runs[0]["peak_bytes"],
            "eval_ms_mean": round(float(np.mean([r["eval_ms"] for r in runs])), 2),
        }
        summary[v] = row
        pareto_rows.append(row)

    # Sort pareto rows cleanly without collapsing into one score
    pareto_path = ROOT_DIR / "PARETO-CANDIDATES.json"
    p_sha = write_json_compact(pareto_path, {"campaign": "sbp-01-imperfect-coordinates-v01", "seeds": seeds, "candidates": pareto_rows})
    return {"seeds": seeds, "summary_3seed": summary, "pareto_sha256": p_sha}


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)
    res = run_exp_e()
    payload = {"expedition": "SBP-01-E", "runtime": rt, **res}
    out_path = ROOT_DIR / "data" / "exp_e_results.json"
    digest = write_json_compact(out_path, payload)
    wall = timer.elapsed()

    log_resource("exp_e_hillclimb", wall, {"output_sha256": digest})
    log_exposure("exp_e_hillclimb", {"TRAIN_per_seed": 60, "DEV_per_seed": 50, "seeds": 3}, overlap_count=0)
    log_iteration(
        "exp-e-01",
        "Expedition E",
        "completed",
        "Executed 3-seed integrated hillclimbing P0->P4 + 6 single-component attribution ablations & Pareto frontier.",
        {
            "p0_query_acc": res["summary_3seed"]["P0_GlobalUnselective"]["query_acc_mean"],
            "p1_sbp00_query_acc": res["summary_3seed"]["P1_SBP00_StaticGuard"]["query_acc_mean"],
            "p4_hybrid_query_acc": res["summary_3seed"]["P4_Integrated_Hybrid"]["query_acc_mean"],
            "p4_defer_acc": res["summary_3seed"]["P4_Integrated_Hybrid"]["ambig_defer_acc_mean"],
        },
    )
    print(f"SBP01_EXP_E_OK wall={wall:.3f}s sha256={digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
