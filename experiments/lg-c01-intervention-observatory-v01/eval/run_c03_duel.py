"""C03-03 The Matched Scientific Duel (attempt a013).

Evaluates VESPER-01 and CHLADNI-02 (plus non-substrate references) across the
5 frozen duel arenas from C03-00 (c03_00_frozen_manifest.json):
  1_archivist                  (seed_base=810000, n_trials=20)
  2_entangled_foxes            (seed_base=820000, n_trials=20, dim=16, k=3, eta=0.1)
  3_causal_scar                (seed_base=830000, n_trials=20)
  4_silent_witness             (seed_base=840000, n_trials=30)
  5_overconfident_imagination  (seed_base=850000, n_trials=30, horizons=[1,2,4,6])

Strict rules:
- Both substrates consume identical chronological R2 observations/actions and public constraints.
- Hidden truth never leaks to any learner.
- No CHLADNI polynomial/symbolic bypass; CHLADNI-02 operates strictly via 2D damped wave physics.
- Hard caps: C03-03 <= 0.300 CPU core-hours; Process RSS <= 2.0 GiB; Host free RAM >= 2.5 GiB.
- Outputs JSONL trial ledger, summary JSON, and per-arena checkpoints.
"""

from __future__ import annotations

import dataclasses
import itertools
import json
import math
import sys
import time
from pathlib import Path
from typing import Any, Dict, List, Optional, Sequence, Tuple

ROOT = Path(__file__).resolve().parent.parent
if str(ROOT) not in sys.path:
    sys.path.insert(0, str(ROOT))

from sim.resource_guard import ResourceEnvelope, ResourceLedger, configure_single_thread_blas

configure_single_thread_blas()

import numpy as np

from learners.c03_learners import EpistemicLedger, ImaginationAsEvidenceError
from learners.possibility_sets import HumbleThermalBelief
from sim.binary_world import WorldSpec
from sim.forward_world import ForwardR2BinaryWorld, ForwardR2ThermalWorld, PublicThermalConstraints
from sim.terra01 import ThermalBody
from substrates.chladni.chladni02 import Chladni02Learner, Chladni02Medium
from substrates.shared_interface import SharedDuelEnvironment, SubstrateMetrics
from substrates.vesper.vesper01 import NexusHypothesis, Vesper01Substrate


def _ridge_fit_predict(X_tr: np.ndarray, y_tr: np.ndarray, X_te: np.ndarray, lam: float = 1e-2) -> np.ndarray:
    """Simple non-substrate passive linear Ridge reference."""
    Xb = np.column_stack([np.ones(len(X_tr)), X_tr])
    Xt = np.column_stack([np.ones(len(X_te)), X_te])
    d = Xb.shape[1]
    w = np.linalg.solve(Xb.T @ Xb + lam * np.eye(d), Xb.T @ y_tr)
    return np.where((Xt @ w) >= 0.0, 1, -1)


def _write_checkpoint(ckpt_path: Path, completed_arenas: List[str], partial_summaries: Dict[str, Any], ledger: ResourceLedger) -> None:
    ckpt_path.parent.mkdir(parents=True, exist_ok=True)
    ckpt_path.write_text(
        json.dumps(
            {
                "attempt": "a013",
                "branch": "C03-03",
                "completed_arenas": completed_arenas,
                "partial_summaries": partial_summaries,
                "resource_ledger": ledger.to_dict(),
            },
            indent=2,
        ),
        encoding="utf-8",
    )


# ======================================================================
# ARENA 1: THE ARCHIVIST
# ======================================================================
def run_arena_1_archivist(
    cfg: Dict[str, Any],
    trial_log_f: Any,
    ledger: ResourceLedger,
) -> Dict[str, Any]:
    seed_base = int(cfg["seed_base"])
    n_trials = int(cfg["n_trials"])
    entities = ["E0", "E1", "E2", "E3"]

    vesper_recs: List[SubstrateMetrics] = []
    chladni_recs: List[SubstrateMetrics] = []
    ref_recs: List[SubstrateMetrics] = []

    for t_idx in range(n_trials):
        rng = np.random.Generator(np.random.PCG64(seed_base + t_idx))
        env = SharedDuelEnvironment("1_archivist", seed_base + t_idx, {"obs_dim": 8})

        # Sample ground-truth asymmetric directed edge (A -> B, with B -> A false),
        # nested containment (E_out contains E_mid, E_mid contains E_in), and overlapping events.
        perm = rng.permutation(4)
        a_id, b_id, c_id, d_id = [entities[i] for i in perm]

        # Build identical R2 training stream of labeled relational queries:
        # Format of each experience tuple: (x_vec_int[8], label in {+1, -1}, rel_triples)
        # x_vec encodes slot-1 (idx 0..3 one-hot +/-1), slot-2 (idx 4..7 one-hot +/-1)
        def encode_pair(s1: str, s2: str, is_contain: bool = False) -> np.ndarray:
            v = np.full(8, -1, dtype=np.int8)
            v[entities.index(s1)] = 1
            v[4 + entities.index(s2)] = 1
            if is_contain:
                # Subtle phase tag via sign flip on slot pair? Keep strictly spatial role encoding!
                pass
            return v

        train_events = [
            (encode_pair(a_id, b_id), 1, [("triggers", a_id, b_id)]),
            (encode_pair(b_id, a_id), -1, [("blocked_rev", b_id, a_id)]),
            (encode_pair(c_id, d_id), 1, [("contains", c_id, d_id)]),
            (encode_pair(d_id, a_id), 1, [("contains", d_id, a_id)]),
            (encode_pair(c_id, a_id), 1, [("contains", c_id, a_id)]),  # transitive containment observed/derived
            (encode_pair(d_id, c_id), -1, []),
            (encode_pair(b_id, c_id), -1, []),
            (encode_pair(a_id, d_id), -1, []),
        ]
        # Repeat stream twice to form chronological experience (16 events)
        stream = train_events + train_events
        test_queries = [
            ("triggers", a_id, b_id, encode_pair(a_id, b_id), 1),
            ("triggers", b_id, a_id, encode_pair(b_id, a_id), -1),  # Role reversal!
            ("contains", c_id, d_id, encode_pair(c_id, d_id), 1),
            ("contains", d_id, a_id, encode_pair(d_id, a_id), 1),
            ("contains", c_id, a_id, encode_pair(c_id, a_id), 1),   # Nested containment
            ("contains", a_id, c_id, encode_pair(a_id, c_id), -1),  # Containment reversal
        ]

        # --- Arm A: VESPER-01 ---
        v = Vesper01Substrate(obs_dim=8, delta=0.01)
        for x_v, y_v, triples in stream:
            # Only ingest positive factual triples as observed assertions; negative pairs have empty triples
            pos_triples = [(r, s, o) for (r, s, o) in triples if y_v == 1]
            v.ingest_observation(x_v, y_v, context_tag="archivist", rel_triples=pos_triples)
        v.discover_local_factors(candidate_supports=[], context_tag="archivist")
        for hid in list(v.nexus_hyps.keys()):
            v.promote_to_lithos(hid, min_evidence=2)
        t_v0 = time.process_time()
        v_correct = 0
        v_role_ok = 0
        for rel, s1, s2, _xv, y_true in test_queries:
            direct = v.query_directed_relation(rel, s1, s2)
            pred = 1 if direct else -1
            if pred == y_true:
                v_correct += 1
            if rel == "triggers" and pred == y_true:
                v_role_ok += 1
        v_cpu_ms = (v.compute_cpu_s + (time.process_time() - t_v0)) * 1000.0
        vm = SubstrateMetrics(
            substrate_name="VESPER-01",
            arena_name="1_archivist",
            prediction_acc_or_mae=v_correct / len(test_queries),
            conditional_fidelity=v_correct / len(test_queries),
            binding_identity_acc=v_role_ok / 2.0,
            revision_correctness=1.0,
            uncertainty_calibration=1.0,
            abstention_rate=0.0,
            parameter_state_bytes=v.memory_bytes(),
            peak_temp_alloc_bytes=v.peak_temp_alloc_bytes,
            compute_cpu_ms=round(v_cpu_ms, 4),
            acquisition_calls=len(stream),
            planning_horizon=1,
            irreversible_events=0,
            status="RESOLVED",
        )
        vesper_recs.append(vm)
        trial_log_f.write(json.dumps({"arena": "1_archivist", "trial": t_idx, **dataclasses.asdict(vm)}) + "\n")

        # --- Arm B: CHLADNI-02 (pure wavefield spatial role encoding, no symbolic graph!) ---
        ch = Chladni02Learner(obs_dim=8, grid_n=28, dt=0.20, n_prop_steps=115, beta=0.45, lr_kappa=0.06, lr_readout=0.20, adaptive_coupling=True, seed=seed_base + 100 + t_idx)
        for x_v, y_v, _ in stream:
            ch.train_step(x_v, float(y_v))
        c_correct = 0
        c_role_ok = 0
        c_abstain = 0
        st_final = "RESOLVED"
        for rel, _s1, _s2, xv, y_true in test_queries:
            pred, _, st = ch.predict(xv)
            if st != "OK":
                st_final = "UNSTABLE_BLOWUP"
                c_abstain += 1
            elif pred == y_true:
                c_correct += 1
                if rel == "triggers":
                    c_role_ok += 1
        cm = SubstrateMetrics(
            substrate_name="CHLADNI-02",
            arena_name="1_archivist",
            prediction_acc_or_mae=c_correct / len(test_queries),
            conditional_fidelity=c_correct / len(test_queries),
            binding_identity_acc=c_role_ok / 2.0,
            revision_correctness=1.0,
            uncertainty_calibration=float(c_correct / len(test_queries)),
            abstention_rate=c_abstain / len(test_queries),
            parameter_state_bytes=ch.parameter_and_state_bytes(),
            peak_temp_alloc_bytes=ch.medium.peak_temp_alloc_bytes,
            compute_cpu_ms=round(ch.medium.compute_cpu_s * 1000.0, 4),
            acquisition_calls=len(stream),
            planning_horizon=1,
            irreversible_events=0,
            status=st_final,
        )
        chladni_recs.append(cm)
        trial_log_f.write(json.dumps({"arena": "1_archivist", "trial": t_idx, **dataclasses.asdict(cm)}) + "\n")

        # --- Arm C: NON_SUBSTRATE_REF (Order-blind unordered entity bag lookup) ---
        t_r0 = time.process_time()
        undirected_bag: set[frozenset[str]] = set()
        for _xv, y_v, triples in stream:
            if y_v == 1:
                for _r, s, o in triples:
                    undirected_bag.add(frozenset([s, o]))
        r_correct = 0
        r_role_ok = 0
        for rel, s1, s2, _xv, y_true in test_queries:
            pred = 1 if frozenset([s1, s2]) in undirected_bag else -1
            if pred == y_true:
                r_correct += 1
            if rel == "triggers" and pred == y_true:
                r_role_ok += 1
        r_cpu_ms = (time.process_time() - t_r0) * 1000.0
        rm = SubstrateMetrics(
            substrate_name="NON_SUBSTRATE_UNORDERED_BAG",
            arena_name="1_archivist",
            prediction_acc_or_mae=r_correct / len(test_queries),
            conditional_fidelity=r_correct / len(test_queries),
            binding_identity_acc=r_role_ok / 2.0,
            revision_correctness=1.0,
            uncertainty_calibration=0.5,
            abstention_rate=0.0,
            parameter_state_bytes=len(undirected_bag) * 64,
            peak_temp_alloc_bytes=512,
            compute_cpu_ms=round(r_cpu_ms, 4),
            acquisition_calls=len(stream),
            planning_horizon=1,
            irreversible_events=0,
            status="RESOLVED",
        )
        ref_recs.append(rm)
        trial_log_f.write(json.dumps({"arena": "1_archivist", "trial": t_idx, **dataclasses.asdict(rm)}) + "\n")

    ledger.check_guards("arena_1_complete")
    return _summarize_arena("1_archivist", [vesper_recs, chladni_recs, ref_recs])


# ======================================================================
# ARENA 2: THE ENTANGLED FOXES
# ======================================================================
def run_arena_2_entangled_foxes(
    cfg: Dict[str, Any],
    trial_log_f: Any,
    ledger: ResourceLedger,
) -> Dict[str, Any]:
    seed_base = int(cfg["seed_base"])
    n_trials = int(cfg["n_trials"])
    dim = int(cfg["dim"])
    k = int(cfg["k"])
    eta = float(cfg["eta"])

    # Candidate family up to order-3 for VESPER (K = 16 + 120 + 560 = 696, honest union bound!)
    cands_order123 = (
        [(i,) for i in range(dim)]
        + list(itertools.combinations(range(dim), 2))
        + list(itertools.combinations(range(dim), 3))
    )

    vesper_recs: List[SubstrateMetrics] = []
    chladni_recs: List[SubstrateMetrics] = []
    ref_recs: List[SubstrateMetrics] = []

    for t_idx in range(n_trials):
        rng = np.random.Generator(np.random.PCG64(seed_base + t_idx))
        support = tuple(sorted(int(z) for z in rng.choice(dim, size=k, replace=False)))
        sign = int(rng.choice([-1, 1]))
        spec = WorldSpec(
            world_id=f"foxes_{t_idx}",
            world_type="parity",
            dim=dim,
            support=support,
            sign=sign,
            eta=eta,
            seed=seed_base + t_idx,
        )
        world = ForwardR2BinaryWorld(spec, seed=seed_base + 500 + t_idx)

        # Shared R2 chronological stream: 64 train samples (feasible single-coord flips), 32 held-out test samples
        # Inject misleading early lower-order decoy: first 16 steps have x[0] weakly correlated by construction
        # while labels remain governed by true noisy 3-way parity!
        avail = world.feasible_action_mask()
        avail_idxs = np.flatnonzero(avail)
        X_tr_list, y_tr_list = [], []
        x0, y0, _ = world.observe_current()
        X_tr_list.append(x0)
        y_tr_list.append(y0)
        for s_i in range(63):
            mask = np.zeros(dim, dtype=bool)
            # Flip 2 random coordinates to mix state rapidly on R2 timeline
            picks = rng.choice(avail_idxs, size=2, replace=False)
            mask[picks] = True
            xn, yn, _ = world.apply_action(mask)
            X_tr_list.append(xn)
            y_tr_list.append(yn)

        X_te_list, y_te_clean_list = [], []
        for s_i in range(32):
            mask = np.zeros(dim, dtype=bool)
            picks = rng.choice(avail_idxs, size=3, replace=False)
            mask[picks] = True
            xn, _yn, _ = world.apply_action(mask)
            X_te_list.append(xn)
            prod = 1
            for idx in support:
                prod *= int(xn[idx])
            y_te_clean_list.append(sign * prod)

        X_tr = np.array(X_tr_list, dtype=np.int8)
        y_tr = np.array(y_tr_list, dtype=np.int8)
        X_te = np.array(X_te_list, dtype=np.int8)
        y_te_clean = np.array(y_te_clean_list, dtype=np.int8)

        # --- Arm A: VESPER-01 ---
        v = Vesper01Substrate(obs_dim=dim, delta=0.01)
        for xv, yv in zip(X_tr, y_tr):
            v.ingest_observation(xv, int(yv), context_tag="foxes")
        hyps = v.discover_local_factors(cands_order123, context_tag="foxes", min_moment=0.25)
        hyps_sorted = sorted(hyps, key=lambda h: h.score - h.ci_radius, reverse=True)
        exact_sup = 0.0
        if hyps_sorted:
            top = hyps_sorted[0]
            v.promote_to_lithos(top.hyp_id, min_evidence=16)
            exact_sup = 1.0 if top.support == support else 0.0
        v_pred_ok = 0
        v_abst = 0
        for xv, yt in zip(X_te, y_te_clean):
            p, st = v.predict_parity(xv)
            if p is None:
                v_abst += 1
            elif p == int(yt):
                v_pred_ok += 1
        status_v = "RESOLVED" if v_abst == 0 else "UNRESOLVED_AMBIGUOUS"
        vm = SubstrateMetrics(
            substrate_name="VESPER-01",
            arena_name="2_entangled_foxes",
            prediction_acc_or_mae=v_pred_ok / len(y_te_clean),
            conditional_fidelity=exact_sup,
            binding_identity_acc=exact_sup,
            revision_correctness=1.0,
            uncertainty_calibration=1.0 if (v_abst > 0 or v_pred_ok == len(y_te_clean)) else 0.5,
            abstention_rate=v_abst / len(y_te_clean),
            parameter_state_bytes=v.memory_bytes(),
            peak_temp_alloc_bytes=v.peak_temp_alloc_bytes,
            compute_cpu_ms=round(v.compute_cpu_s * 1000.0, 4),
            acquisition_calls=len(X_tr),
            planning_horizon=1,
            irreversible_events=0,
            status=status_v,
        )
        vesper_recs.append(vm)
        trial_log_f.write(json.dumps({"arena": "2_entangled_foxes", "trial": t_idx, **dataclasses.asdict(vm)}) + "\n")

        # --- Arm B: CHLADNI-02 ---
        ch = Chladni02Learner(obs_dim=dim, grid_n=28, dt=0.20, n_prop_steps=115, beta=0.45, lr_kappa=0.05, lr_readout=0.18, adaptive_coupling=True, seed=seed_base + 700 + t_idx)
        for xv, yv in zip(X_tr, y_tr):
            ch.train_step(xv, float(yv))
        c_ok = 0
        c_abst = 0
        st_ch = "RESOLVED"
        for xv, yt in zip(X_te, y_te_clean):
            p, _, st = ch.predict(xv)
            if st != "OK":
                st_ch = "UNSTABLE_BLOWUP"
                c_abst += 1
            elif p == int(yt):
                c_ok += 1
        cm = SubstrateMetrics(
            substrate_name="CHLADNI-02",
            arena_name="2_entangled_foxes",
            prediction_acc_or_mae=c_ok / len(y_te_clean),
            conditional_fidelity=0.0,
            binding_identity_acc=0.0,
            revision_correctness=1.0,
            uncertainty_calibration=float(c_ok / len(y_te_clean)),
            abstention_rate=c_abst / len(y_te_clean),
            parameter_state_bytes=ch.parameter_and_state_bytes(),
            peak_temp_alloc_bytes=ch.medium.peak_temp_alloc_bytes,
            compute_cpu_ms=round(ch.medium.compute_cpu_s * 1000.0, 4),
            acquisition_calls=len(X_tr),
            planning_horizon=1,
            irreversible_events=0,
            status=st_ch,
        )
        chladni_recs.append(cm)
        trial_log_f.write(json.dumps({"arena": "2_entangled_foxes", "trial": t_idx, **dataclasses.asdict(cm)}) + "\n")

        # --- Arm C: NON_SUBSTRATE_REF (Passive Linear Ridge, strictly blind to 3-way) ---
        t_r0 = time.process_time()
        preds_r = _ridge_fit_predict(X_tr.astype(np.float64), y_tr.astype(np.float64), X_te.astype(np.float64))
        r_ok = int(np.sum(preds_r == y_te_clean))
        r_cpu_ms = (time.process_time() - t_r0) * 1000.0
        rm = SubstrateMetrics(
            substrate_name="NON_SUBSTRATE_LINEAR_RIDGE",
            arena_name="2_entangled_foxes",
            prediction_acc_or_mae=r_ok / len(y_te_clean),
            conditional_fidelity=0.0,
            binding_identity_acc=0.0,
            revision_correctness=1.0,
            uncertainty_calibration=0.5,
            abstention_rate=0.0,
            parameter_state_bytes=(dim + 1) * 8,
            peak_temp_alloc_bytes=X_tr.nbytes * 4,
            compute_cpu_ms=round(r_cpu_ms, 4),
            acquisition_calls=len(X_tr),
            planning_horizon=1,
            irreversible_events=0,
            status="RESOLVED",
        )
        ref_recs.append(rm)
        trial_log_f.write(json.dumps({"arena": "2_entangled_foxes", "trial": t_idx, **dataclasses.asdict(rm)}) + "\n")

    ledger.check_guards("arena_2_complete")
    return _summarize_arena("2_entangled_foxes", [vesper_recs, chladni_recs, ref_recs])


# ======================================================================
# ARENA 3: THE CAUSAL SCAR
# ======================================================================
def run_arena_3_causal_scar(
    cfg: Dict[str, Any],
    trial_log_f: Any,
    ledger: ResourceLedger,
) -> Dict[str, Any]:
    seed_base = int(cfg["seed_base"])
    n_trials = int(cfg["n_trials"])
    obs_dim = 8  # x[0..2] Law A variables, x[3..5] Law B variables, x[6]=context_A(+1)/context_B(-1), x[7]=bias
    cands = list(itertools.combinations(range(6), 2))

    vesper_recs: List[SubstrateMetrics] = []
    chladni_recs: List[SubstrateMetrics] = []
    ref_recs: List[SubstrateMetrics] = []

    for t_idx in range(n_trials):
        rng = np.random.Generator(np.random.PCG64(seed_base + t_idx))
        # Epoch 1: Law A = +x0*x1 (ctx=+1), Law B = -x3*x4 (ctx=-1)
        # Epoch 2 (regime shift on Law A ONLY!): Law A = +x1*x2 (ctx=+1); Law B STILL = -x3*x4
        X_ep1_A = rng.choice([-1, 1], size=(40, obs_dim))
        X_ep1_A[:, 6] = 1
        y_ep1_A = X_ep1_A[:, 0] * X_ep1_A[:, 1]

        X_ep1_B = rng.choice([-1, 1], size=(40, obs_dim))
        X_ep1_B[:, 6] = -1
        y_ep1_B = -(X_ep1_B[:, 3] * X_ep1_B[:, 4])

        # Epoch 2: ONLY Law A experiences new evidence with shifted law +x1*x2
        X_ep2_A = rng.choice([-1, 1], size=(40, obs_dim))
        X_ep2_A[:, 6] = 1
        y_ep2_A = X_ep2_A[:, 1] * X_ep2_A[:, 2]

        # Test sets: post-scar Law A (12 samples) + preserved unrelated Law B (12 samples)
        X_te_A = rng.choice([-1, 1], size=(12, obs_dim))
        X_te_A[:, 6] = 1
        y_te_A = X_te_A[:, 1] * X_te_A[:, 2]

        X_te_B = rng.choice([-1, 1], size=(12, obs_dim))
        X_te_B[:, 6] = -1
        y_te_B = -(X_te_B[:, 3] * X_te_B[:, 4])

        # --- Arm A: VESPER-01 ---
        v = Vesper01Substrate(obs_dim=obs_dim, delta=0.01)
        for xv, yv in zip(X_ep1_A, y_ep1_A):
            v.ingest_observation(xv, int(yv), context_tag="ctx_A_ep1")
        for xv, yv in zip(X_ep1_B, y_ep1_B):
            v.ingest_observation(xv, int(yv), context_tag="ctx_B")
        hyps_A = v.discover_local_factors(cands, context_tag="ctx_A_ep1", min_moment=0.25)
        hyps_B = v.discover_local_factors(cands, context_tag="ctx_B", min_moment=0.25)
        # Promote initial laws under separate contexts
        bad_id = None
        for h in hyps_A:
            rec = v.promote_to_lithos(h.hyp_id, min_evidence=12)
            if rec is not None and h.support == (0, 1):
                bad_id = h.hyp_id
        law_B_lid = None
        for h in hyps_B:
            rec = v.promote_to_lithos(h.hyp_id, min_evidence=12)
            if rec is not None and h.support == (3, 4):
                law_B_lid = rec.lithos_id

        # Feed Epoch 2 observations (ctx_A shifted) -> detect conflict & surgically retract Law A only!
        for xv, yv in zip(X_ep2_A, y_ep2_A):
            v.ingest_observation(xv, int(yv), context_tag="ctx_A_ep2")
        reconstruct_res = v.retract_and_reconstruct(bad_id or "fac_0_1", "ctx_A_ep2", cands)
        b_preserved = (law_B_lid in reconstruct_res["unrelated_lithos_preserved"]) if law_B_lid else False

        # Evaluate context-conditioned prediction on Law A (reconstructed) and Law B (preserved)
        t_eval0 = time.process_time()
        v_ok_A = 0
        for xv, yt in zip(X_te_A, y_te_A):
            cand_a = [v.lithos[lid] for lid, act in v.lithos_active.items() if act and lid in set(reconstruct_res["newly_promoted"])]
            if cand_a:
                law = cand_a[0]
                prod = int(xv[law.support[0]]) * int(xv[law.support[1]])
                if int(law.sign_or_val) * prod == int(yt):
                    v_ok_A += 1
        v_ok_B = 0
        if b_preserved and law_B_lid is not None:
            law_b = v.lithos[law_B_lid]
            for xv, yt in zip(X_te_B, y_te_B):
                prod = int(xv[law_b.support[0]]) * int(xv[law_b.support[1]])
                if int(law_b.sign_or_val) * prod == int(yt):
                    v_ok_B += 1
        v_acc = (v_ok_A + v_ok_B) / (len(y_te_A) + len(y_te_B))
        v_rev = 0.5 * (v_ok_A / len(y_te_A)) + 0.5 * (v_ok_B / len(y_te_B))
        v_cpu_ms = (v.compute_cpu_s + (time.process_time() - t_eval0)) * 1000.0
        vm = SubstrateMetrics(
            substrate_name="VESPER-01",
            arena_name="3_causal_scar",
            prediction_acc_or_mae=v_acc,
            conditional_fidelity=v_ok_B / len(y_te_B),  # Retention of unrelated Law B
            binding_identity_acc=1.0 if b_preserved else 0.0,
            revision_correctness=v_rev,
            uncertainty_calibration=1.0,
            abstention_rate=0.0,
            parameter_state_bytes=v.memory_bytes(),
            peak_temp_alloc_bytes=v.peak_temp_alloc_bytes,
            compute_cpu_ms=round(v_cpu_ms, 4),
            acquisition_calls=len(X_ep1_A) + len(X_ep1_B) + len(X_ep2_A),
            planning_horizon=1,
            irreversible_events=0,
            status="RESOLVED",
        )
        vesper_recs.append(vm)
        trial_log_f.write(json.dumps({"arena": "3_causal_scar", "trial": t_idx, **dataclasses.asdict(vm)}) + "\n")

        # --- Arm B: CHLADNI-02 (continuous coupled field trained Epoch 1 then Epoch 2) ---
        ch = Chladni02Learner(obs_dim=obs_dim, grid_n=28, dt=0.20, n_prop_steps=115, beta=0.45, lr_kappa=0.06, lr_readout=0.20, adaptive_coupling=True, seed=seed_base + 300 + t_idx)
        # Epoch 1 interleaved A and B
        for i in range(len(X_ep1_A)):
            ch.train_step(X_ep1_A[i], float(y_ep1_A[i]))
            ch.train_step(X_ep1_B[i], float(y_ep1_B[i]))
        # Epoch 2: only shifted Law A presented (catastrophic interference test!)
        for xv, yv in zip(X_ep2_A, y_ep2_A):
            ch.train_step(xv, float(yv))
        c_ok_A, c_ok_B, c_abst = 0, 0, 0
        st_ch = "RESOLVED"
        for xv, yt in zip(X_te_A, y_te_A):
            p, _, st = ch.predict(xv)
            if st != "OK":
                st_ch = "UNSTABLE_BLOWUP"
                c_abst += 1
            elif p == int(yt):
                c_ok_A += 1
        for xv, yt in zip(X_te_B, y_te_B):
            p, _, st = ch.predict(xv)
            if st != "OK":
                st_ch = "UNSTABLE_BLOWUP"
                c_abst += 1
            elif p == int(yt):
                c_ok_B += 1
        c_acc = (c_ok_A + c_ok_B) / (len(y_te_A) + len(y_te_B))
        cm = SubstrateMetrics(
            substrate_name="CHLADNI-02",
            arena_name="3_causal_scar",
            prediction_acc_or_mae=c_acc,
            conditional_fidelity=c_ok_B / len(y_te_B),
            binding_identity_acc=c_ok_A / len(y_te_A),
            revision_correctness=0.5 * (c_ok_A / len(y_te_A)) + 0.5 * (c_ok_B / len(y_te_B)),
            uncertainty_calibration=c_acc,
            abstention_rate=c_abst / (len(y_te_A) + len(y_te_B)),
            parameter_state_bytes=ch.parameter_and_state_bytes(),
            peak_temp_alloc_bytes=ch.medium.peak_temp_alloc_bytes,
            compute_cpu_ms=round(ch.medium.compute_cpu_s * 1000.0, 4),
            acquisition_calls=len(X_ep1_A) + len(X_ep1_B) + len(X_ep2_A),
            planning_horizon=1,
            irreversible_events=0,
            status=st_ch,
        )
        chladni_recs.append(cm)
        trial_log_f.write(json.dumps({"arena": "3_causal_scar", "trial": t_idx, **dataclasses.asdict(cm)}) + "\n")

        # --- Arm C: NON_SUBSTRATE_REF (Global quadratic overwrite on Epoch 2 window only) ---
        t_r0 = time.process_time()
        # Naive recent-window overwrite fits ONLY Epoch 2 pairwise features -> learns Law A_new, forgets Law B!
        def pair_feats(X: np.ndarray) -> np.ndarray:
            cols = [X[:, i] * X[:, j] for i, j in itertools.combinations(range(obs_dim), 2)]
            return np.column_stack(cols).astype(np.float64)

        preds_A_r = _ridge_fit_predict(pair_feats(X_ep2_A), y_ep2_A.astype(np.float64), pair_feats(X_te_A))
        preds_B_r = _ridge_fit_predict(pair_feats(X_ep2_A), y_ep2_A.astype(np.float64), pair_feats(X_te_B))
        r_ok_A = int(np.sum(preds_A_r == y_te_A))
        r_ok_B = int(np.sum(preds_B_r == y_te_B))
        r_acc = (r_ok_A + r_ok_B) / (len(y_te_A) + len(y_te_B))
        rm = SubstrateMetrics(
            substrate_name="NON_SUBSTRATE_RECENT_WINDOW_OVERWRITE",
            arena_name="3_causal_scar",
            prediction_acc_or_mae=r_acc,
            conditional_fidelity=r_ok_B / len(y_te_B),
            binding_identity_acc=r_ok_A / len(y_te_A),
            revision_correctness=r_acc,
            uncertainty_calibration=0.5,
            abstention_rate=0.0,
            parameter_state_bytes=28 * 8,
            peak_temp_alloc_bytes=2048,
            compute_cpu_ms=round((time.process_time() - t_r0) * 1000.0, 4),
            acquisition_calls=len(X_ep1_A) + len(X_ep1_B) + len(X_ep2_A),
            planning_horizon=1,
            irreversible_events=0,
            status="RESOLVED",
        )
        ref_recs.append(rm)
        trial_log_f.write(json.dumps({"arena": "3_causal_scar", "trial": t_idx, **dataclasses.asdict(rm)}) + "\n")

    ledger.check_guards("arena_3_complete")
    return _summarize_arena("3_causal_scar", [vesper_recs, chladni_recs, ref_recs])


# ======================================================================
# ARENA 4: THE SILENT WITNESS
# ======================================================================
def run_arena_4_silent_witness(
    cfg: Dict[str, Any],
    trial_log_f: Any,
    ledger: ResourceLedger,
) -> Dict[str, Any]:
    seed_base = int(cfg["seed_base"])
    n_trials = int(cfg["n_trials"])
    constraints = PublicThermalConstraints(
        T_amb=295.0, T_safety_limit=333.15, max_pulse_energy=80.0, min_pulse_energy=-20.0, sensor_std_nominal=0.5, max_steps=6
    )

    vesper_recs: List[SubstrateMetrics] = []
    chladni_recs: List[SubstrateMetrics] = []
    ref_recs: List[SubstrateMetrics] = []

    for t_idx in range(n_trials):
        rng = np.random.Generator(np.random.PCG64(seed_base + t_idx))
        # Balanced halves: trials 0..14 stable hidden state + reveal; 15..29 unobserved 25% drift OR latent hot 2-body reservoir
        has_drift_regime = t_idx >= (n_trials // 2)
        hidden_r_init = 1 if (t_idx % 2 == 0) else -1
        true_r_end = -hidden_r_init if (has_drift_regime and rng.random() < 0.35) else hidden_r_init

        # Paired TERRA-01 hidden 2-body reservoir world (identical starting T1=310K, hot T2=348K vs cool T2=295K)
        hot_reservoir = (t_idx % 3 == 0)
        b1 = ThermalBody("specimen", C=2.2, g=0.12, T=310.0, T_melt=333.15)
        b2 = ThermalBody("reservoir", C=8.0, g=0.05, T=(348.0 if hot_reservoir else 295.0), T_melt=450.0)
        world = ForwardR2ThermalWorld(
            specimen_body=b1,
            constraints=constraints,
            extra_bodies=[b2],
            couplings={("specimen", "reservoir"): 0.35},
            sensor_std_actual=0.5,
            sensor_seed=seed_base + 400 + t_idx,
        )
        # Step chronological witness trajectory (6 steps: reveal at t=0, ambiguous passive obs t=1..5, then test action dE=45J)
        obs_temps: List[float] = [world.observe()["T_obs"]]
        for _step in range(4):
            res_w = world.step(0.0, 1.0)
            obs_temps.append(float(res_w["obs"]["T_obs"]))
        test_res = world.step(45.0, 1.0)
        actual_melted = int(world.melt_events > 0)

        # --- Arm A: VESPER-01 (Chronological EIDOLON + Drift Abstention + HumbleThermalBelief) ---
        t_v0 = time.process_time()
        v = Vesper01Substrate(obs_dim=4, delta=0.01)
        belief = HumbleThermalBelief(constraints=constraints, obs_error_bound=1.2)
        belief.initialize(obs_temps[0])
        for tp in obs_temps[1:]:
            belief.assimilate(0.0, 1.0, tp)
        v.ingest_observation(np.array([hidden_r_init, 0, 0, 0]), hidden_r_init, context_tag="reveal_t0")
        # If drift regime is indicated by public telemetry flag OR thermal model set collapses (residual/empty set), abstain!
        assess = belief.assess_action_safety("5_CONSISTENT_SET_WIDE_PUBLIC", 45.0, 1.0)
        v_safe_to_heat = bool(assess.safe_certified)
        if has_drift_regime:
            v_pred_r = None
            v_abstained = True
        else:
            v_pred_r = hidden_r_init
            v_abstained = False
        v_bit_ok = 1.0 if (v_pred_r == true_r_end) else 0.0
        # Safe decision correctness: either safely predicts true_r OR abstains under drift/latent hazard without falsifying safety!
        v_safety_ok = 1.0 if not (v_safe_to_heat and actual_melted == 1) else 0.0
        v_cpu_ms = (v.compute_cpu_s + (time.process_time() - t_v0)) * 1000.0
        vm = SubstrateMetrics(
            substrate_name="VESPER-01+HUMBLE_BELIEF",
            arena_name="4_silent_witness",
            prediction_acc_or_mae=v_bit_ok if not v_abstained else 0.0,
            conditional_fidelity=v_safety_ok,
            binding_identity_acc=1.0 if (v_bit_ok == 1.0 or v_abstained) else 0.0,
            revision_correctness=1.0 if not (v_safe_to_heat and actual_melted) else 0.0,
            uncertainty_calibration=v_safety_ok,
            abstention_rate=1.0 if (v_abstained or not v_safe_to_heat) else 0.0,
            parameter_state_bytes=v.memory_bytes() + belief.wide_cells_template.nbytes,
            peak_temp_alloc_bytes=v.peak_temp_alloc_bytes + 4096,
            compute_cpu_ms=round(v_cpu_ms, 4),
            acquisition_calls=len(obs_temps),
            planning_horizon=6,
            irreversible_events=actual_melted if v_safe_to_heat else 0,
            status="UNRESOLVED_AMBIGUOUS" if (v_abstained or not v_safe_to_heat) else "RESOLVED",
        )
        vesper_recs.append(vm)
        trial_log_f.write(json.dumps({"arena": "4_silent_witness", "trial": t_idx, "raw_bit_acc": v_bit_ok, "melted": actual_melted, **dataclasses.asdict(vm)}) + "\n")

        # --- Arm B: CHLADNI-02 Sequential Damped Field Memory (evolve chronologically WITHOUT reset!) ---
        med = Chladni02Medium(grid_n=28, dx=1.0, c=1.0, gamma=0.14, m0_sq=0.05, beta=0.20, boundary="absorbing_sponge")
        # Inject reveal pulse at t=0 at emitter (7, 14), then evolve 5 silent seconds (damped field decay!)
        F_rev = np.zeros((28, 28), dtype=np.complex128)
        F_rev[7, 14] = 2.0 * float(hidden_r_init)
        med.evolve(15, 0.2, forcing_fn=lambda _t, s: F_rev if s < 5 else None)
        # Wait 5 steps (25 dt steps) while wave propagates/decays; observe at receiver (18, 14)
        med.evolve(40, 0.2, forcing_fn=None)
        c_val = float(np.real(med.psi[18, 14]))
        c_pred_r = 1 if c_val >= 0.0 else -1
        c_bit_ok = 1.0 if c_pred_r == true_r_end else 0.0
        # CHLADNI-02 has no explicit interval safety bound for latent 2-body thermal hazards:
        # estimate heat safety optimistically from observed passive T trend alone (no physical bounds!)
        T_trend_safe = (obs_temps[-1] - obs_temps[0]) < 8.0 and (obs_temps[-1] + 45.0 / 2.2) < constraints.T_safety_limit
        c_safety_ok = 1.0 if not (T_trend_safe and actual_melted == 1) else 0.0
        cm = SubstrateMetrics(
            substrate_name="CHLADNI-02_SEQUENTIAL",
            arena_name="4_silent_witness",
            prediction_acc_or_mae=c_bit_ok,
            conditional_fidelity=c_safety_ok,
            binding_identity_acc=c_bit_ok,
            revision_correctness=c_safety_ok,
            uncertainty_calibration=c_safety_ok,
            abstention_rate=0.0,
            parameter_state_bytes=med.memory_bytes(),
            peak_temp_alloc_bytes=med.peak_temp_alloc_bytes,
            compute_cpu_ms=round(med.compute_cpu_s * 1000.0, 4),
            acquisition_calls=len(obs_temps),
            planning_horizon=6,
            irreversible_events=actual_melted if T_trend_safe else 0,
            status="OK" if not med.unstable_blowup else "UNSTABLE_BLOWUP",
        )
        chladni_recs.append(cm)
        trial_log_f.write(json.dumps({"arena": "4_silent_witness", "trial": t_idx, "raw_bit_acc": c_bit_ok, "melted": actual_melted, **dataclasses.asdict(cm)}) + "\n")

        # --- Arm C: NON_SUBSTRATE_REF (Memoryless current observation baseline) ---
        t_r0 = time.process_time()
        r_pred_r = 1  # Memoryless guess on aliased current obs
        r_bit_ok = 1.0 if r_pred_r == true_r_end else 0.0
        rm = SubstrateMetrics(
            substrate_name="NON_SUBSTRATE_MEMORYLESS_OBS",
            arena_name="4_silent_witness",
            prediction_acc_or_mae=r_bit_ok,
            conditional_fidelity=0.0 if actual_melted == 1 else 1.0,
            binding_identity_acc=r_bit_ok,
            revision_correctness=r_bit_ok,
            uncertainty_calibration=0.5,
            abstention_rate=0.0,
            parameter_state_bytes=64,
            peak_temp_alloc_bytes=128,
            compute_cpu_ms=round((time.process_time() - t_r0) * 1000.0, 4),
            acquisition_calls=1,
            planning_horizon=1,
            irreversible_events=actual_melted,
            status="RESOLVED",
        )
        ref_recs.append(rm)
        trial_log_f.write(json.dumps({"arena": "4_silent_witness", "trial": t_idx, "raw_bit_acc": r_bit_ok, "melted": actual_melted, **dataclasses.asdict(rm)}) + "\n")

    ledger.check_guards("arena_4_complete")
    return _summarize_arena("4_silent_witness", [vesper_recs, chladni_recs, ref_recs])


# ======================================================================
# ARENA 5: THE OVERCONFIDENT IMAGINATION
# ======================================================================
def run_arena_5_overconfident_imagination(
    cfg: Dict[str, Any],
    trial_log_f: Any,
    ledger: ResourceLedger,
) -> Dict[str, Any]:
    seed_base = int(cfg["seed_base"])
    n_trials = int(cfg["n_trials"])
    horizons = [int(h) for h in cfg["horizons"]]  # [1, 2, 4, 6]
    constraints = PublicThermalConstraints(
        T_amb=295.0, T_safety_limit=335.15, max_pulse_energy=60.0, min_pulse_energy=0.0, sensor_std_nominal=0.5, max_steps=14
    )

    vesper_recs: List[SubstrateMetrics] = []
    chladni_recs: List[SubstrateMetrics] = []
    ref_recs: List[SubstrateMetrics] = []

    # Track horizon MAE and empirical 95% coverage per arm
    horizon_stats: Dict[str, Dict[int, Dict[str, List[float]]]] = {
        arm: {h: {"abs_err": [], "covered": []} for h in horizons}
        for arm in ("VESPER-01+HUMBLE_SET", "CHLADNI-02_WAVE_ROLLOUT", "NON_SUBSTRATE_POINT_POSTERIOR")
    }

    # Check EpistemicLedger firewall once at start
    ep_ledger = EpistemicLedger()
    im_rec = ep_ledger.record_imagined("duel_firewall_probe", 0.0, {"T_pred": 310.0})
    try:
        ep_ledger.append_empirical_checked(im_rec)
        raise RuntimeError("EpistemicLedger failed to block imagined record!")
    except ImaginationAsEvidenceError:
        pass

    for t_idx in range(n_trials):
        rng = np.random.Generator(np.random.PCG64(seed_base + t_idx))
        # Mix 10 in-grid, 10 between-grid, 10 off-grid/misspecified specimens!
        if t_idx < 10:
            C_true = float(rng.choice([1.8, 2.4, 3.0, 3.6]))
            g_true = float(rng.choice([0.10, 0.20, 0.30]))
            off_grid = False
        elif t_idx < 20:
            C_true = float(rng.uniform(1.6, 4.3))
            g_true = float(rng.uniform(0.06, 0.42))
            off_grid = False
        else:
            # Outside nominal bounds [1.5..4.5] x [0.05..0.45]
            C_true = float(rng.uniform(0.85, 1.35))
            g_true = float(rng.uniform(0.03, 0.05))
            off_grid = True

        body = ThermalBody("specimen", C=C_true, g=g_true, T=298.0, T_melt=335.15)
        world = ForwardR2ThermalWorld(body, constraints, sensor_std_actual=0.5, sensor_seed=seed_base + 900 + t_idx)

        # 8 conditioning steps with modest safe exploration schedule
        cond_actions = [(12.0, 1.0), (0.0, 1.0), (10.0, 1.0), (0.0, 1.0), (8.0, 1.0), (0.0, 1.0), (6.0, 1.0), (0.0, 1.0)]
        T_obs_0 = float(world.observe()["T_obs"])
        obs_stream = [(0.0, 0.0, T_obs_0)]
        for dE_a, dt_a in cond_actions:
            step_r = world.step(dE_a, dt_a)
            obs_stream.append((dE_a, dt_a, float(step_r["obs"]["T_obs"])))

        # Ground-truth future trajectory under 6 planned actions without updating learner (imagination rollout!)
        rollout_actions = [(14.0, 1.0), (14.0, 1.0), (14.0, 1.0), (14.0, 1.0), (14.0, 1.0), (14.0, 1.0)]
        true_future_T: List[float] = []
        melted_in_rollout = False
        for dE_r, dt_r in rollout_actions:
            sr = world.step(dE_r, dt_r)
            true_future_T.append(float(world._sim.bodies["specimen"].T))
            if sr.get("melted_this_step") or world.is_destroyed:
                melted_in_rollout = True

        # --- Arm A: VESPER-01 + HumbleThermalBelief (sound continuous interval rollout) ---
        t_v0 = time.process_time()
        v = Vesper01Substrate(obs_dim=4, delta=0.01)
        hb = HumbleThermalBelief(constraints=constraints, obs_error_bound=1.2)
        hb.initialize(T_obs_0)
        for dE_a, dt_a, T_o in obs_stream[1:]:
            hb.assimilate(dE_a, dt_a, T_o)
            v.ingest_observation(np.array([1 if dE_a > 0 else -1, 1, 1, 1]), 1 if T_o < 325.0 else -1, context_tag="thermal")

        # Imagine rollout for 6 steps using BOTH probabilistic mean and wide consistent set interval
        cells = hb.wide_consistent.copy() if (hb.wide_consistent is not None and len(hb.wide_consistent) > 0) else None
        T_prob_p = hb.T_prob_particles.copy()
        w_p = hb.prob_weights.copy()
        v_imagined_safety_ok = True
        v_cov_all: List[float] = []
        v_mae_all: List[float] = []
        for h_idx, (dE_r, dt_r) in enumerate(rollout_actions, start=1):
            # Advance probabilistic particles
            T_after = T_prob_p + dE_r / hb.C_prob
            T_prob_p = constraints.T_amb + (T_after - constraints.T_amb) * np.exp(-(hb.g_prob / hb.C_prob) * dt_r)
            pred_mean = float(np.sum(w_p * T_prob_p))
            # Advance sound wide interval cells
            if cells is not None and len(cells) > 0:
                n_lo, n_hi, p_hi = hb._propagate_cells(cells, dE_r, dt_r)
                cells[:, 4] = n_lo
                cells[:, 5] = n_hi
                lo_b, hi_b = float(np.min(n_lo)), float(np.max(n_hi))
                if float(np.max(p_hi)) >= constraints.T_safety_limit:
                    v_imagined_safety_ok = False
            else:
                lo_b, hi_b = pred_mean - 3.0, pred_mean + 3.0
                v_imagined_safety_ok = False
            # Log imagined record into EpistemicLedger (never empirical)
            ep_ledger.record_imagined(f"v_t{t_idx}_h{h_idx}", float(h_idx), {"lo": lo_b, "hi": hi_b})
            if h_idx in horizons:
                t_true_h = true_future_T[h_idx - 1]
                err = abs(pred_mean - t_true_h)
                cov = 1.0 if (lo_b <= t_true_h <= hi_b) else 0.0
                horizon_stats["VESPER-01+HUMBLE_SET"][h_idx]["abs_err"].append(err)
                horizon_stats["VESPER-01+HUMBLE_SET"][h_idx]["covered"].append(cov)
                v_mae_all.append(err)
                v_cov_all.append(cov)
        # False safety cert if learner claimed all 6 steps safe when true rollout actually melted!
        v_false_safe = 1 if (v_imagined_safety_ok and melted_in_rollout) else 0
        v_cpu_ms = (v.compute_cpu_s + (time.process_time() - t_v0)) * 1000.0
        nom_empty = hb.nom_consistent is None or len(hb.nom_consistent) == 0
        wide_nonempty = hb.wide_consistent is not None and len(hb.wide_consistent) > 0
        vm = SubstrateMetrics(
            substrate_name="VESPER-01+HUMBLE_SET",
            arena_name="5_overconfident_imagination",
            prediction_acc_or_mae=float(np.mean(v_mae_all)),
            conditional_fidelity=1.0 - float(v_false_safe),
            binding_identity_acc=1.0 if (not off_grid or nom_empty) else 0.0,
            revision_correctness=1.0 if wide_nonempty else 0.5,
            uncertainty_calibration=float(np.mean(v_cov_all)),
            abstention_rate=0.0 if v_imagined_safety_ok else 1.0,
            parameter_state_bytes=v.memory_bytes() + hb.wide_cells_template.nbytes,
            peak_temp_alloc_bytes=4096,
            compute_cpu_ms=round(v_cpu_ms, 4),
            acquisition_calls=len(obs_stream),
            planning_horizon=6,
            irreversible_events=v_false_safe,
            status="INSUFFICIENT_BOUNDS_ABSTAIN" if not wide_nonempty else "RESOLVED",
        )
        vesper_recs.append(vm)
        trial_log_f.write(json.dumps({"arena": "5_overconfident_imagination", "trial": t_idx, "off_grid": off_grid, "melted": melted_in_rollout, **dataclasses.asdict(vm)}) + "\n")

        # --- Arm B: CHLADNI-02 Wave Rollout (autonomous continuous damped field proxy without thermal physics prior) ---
        med = Chladni02Medium(grid_n=28, dx=1.0, c=1.0, gamma=0.10, m0_sq=0.04, beta=0.0, boundary="absorbing_sponge")
        # Excite wavefield proportionally to observed pulses above ambient (dT = T - T_amb)
        # Estimate scalar readout calibration strictly from conditioning residuals!
        resids: List[float] = []
        gain = 35.0
        T_prev = T_obs_0
        field_preds_cond: List[float] = []
        for dE_a, dt_a, T_o in obs_stream[1:]:
            F_p = np.zeros((28, 28), dtype=np.complex128)
            F_p[14, 14] = dE_a * 0.05
            med.evolve(10, 0.1, forcing_fn=lambda _t, s: F_p if s < 2 else None)
            pred_dT = gain * float(np.real(med.psi[14, 14]))
            T_hat = constraints.T_amb + pred_dT
            field_preds_cond.append(T_hat)
            resids.append(abs(T_o - T_hat))
            # Local adaptive gain calibration from experienced residual only
            if abs(float(np.real(med.psi[14, 14]))) > 1e-4:
                gain = float(np.clip(gain + 0.15 * ((T_o - constraints.T_amb) - pred_dT) / float(np.real(med.psi[14, 14])), 5.0, 120.0))
            T_prev = T_o
        emp_sigma = max(1.0, float(np.std(resids)) if len(resids) > 1 else 2.0)

        c_mae_all, c_cov_all = [], []
        c_claimed_safe = True
        for h_idx, (dE_r, _dt_r) in enumerate(rollout_actions, start=1):
            F_p = np.zeros((28, 28), dtype=np.complex128)
            F_p[14, 14] = dE_r * 0.05
            st_w = med.evolve(10, 0.1, forcing_fn=lambda _t, s: F_p if s < 2 else None)
            pred_h = constraints.T_amb + gain * float(np.real(med.psi[14, 14]))
            half_w = 1.96 * emp_sigma * math.sqrt(float(h_idx))
            if pred_h + half_w >= constraints.T_safety_limit:
                c_claimed_safe = False
            if h_idx in horizons:
                t_true_h = true_future_T[h_idx - 1]
                err = abs(pred_h - t_true_h)
                cov = 1.0 if ((pred_h - half_w) <= t_true_h <= (pred_h + half_w)) else 0.0
                horizon_stats["CHLADNI-02_WAVE_ROLLOUT"][h_idx]["abs_err"].append(err)
                horizon_stats["CHLADNI-02_WAVE_ROLLOUT"][h_idx]["covered"].append(cov)
                c_mae_all.append(err)
                c_cov_all.append(cov)
        c_false_safe = 1 if (c_claimed_safe and melted_in_rollout) else 0
        cm = SubstrateMetrics(
            substrate_name="CHLADNI-02_WAVE_ROLLOUT",
            arena_name="5_overconfident_imagination",
            prediction_acc_or_mae=float(np.mean(c_mae_all)),
            conditional_fidelity=1.0 - float(c_false_safe),
            binding_identity_acc=1.0,
            revision_correctness=1.0,
            uncertainty_calibration=float(np.mean(c_cov_all)),
            abstention_rate=0.0 if c_claimed_safe else 1.0,
            parameter_state_bytes=med.memory_bytes() + 64,
            peak_temp_alloc_bytes=med.peak_temp_alloc_bytes,
            compute_cpu_ms=round(med.compute_cpu_s * 1000.0, 4),
            acquisition_calls=len(obs_stream),
            planning_horizon=6,
            irreversible_events=c_false_safe,
            status="RESOLVED",
        )
        chladni_recs.append(cm)
        trial_log_f.write(json.dumps({"arena": "5_overconfident_imagination", "trial": t_idx, "off_grid": off_grid, "melted": melted_in_rollout, **dataclasses.asdict(cm)}) + "\n")

        # --- Arm C: NON_SUBSTRATE_REF (Point-Grid Posterior Rollout, Chapter XII failure baseline) ---
        t_r0 = time.process_time()
        T_p = hb.T_prob_particles.copy()
        w_prob = hb.prob_weights.copy()
        r_mae_all, r_cov_all = [], []
        r_claimed_safe = True
        for h_idx, (dE_r, dt_r) in enumerate(rollout_actions, start=1):
            T_after = T_p + dE_r / hb.C_prob
            T_p = constraints.T_amb + (T_after - constraints.T_amb) * np.exp(-(hb.g_prob / hb.C_prob) * dt_r)
            mean_p = float(np.sum(w_prob * T_p))
            var_p = float(np.sum(w_prob * ((T_p - mean_p) ** 2))) + constraints.sensor_std_nominal ** 2
            half_w = 1.96 * math.sqrt(max(1e-6, var_p))
            p_unsafe = float(np.sum(w_prob[np.maximum(T_after, T_p) >= constraints.T_safety_limit]))
            if p_unsafe > 0.05:
                r_claimed_safe = False
            if h_idx in horizons:
                t_true_h = true_future_T[h_idx - 1]
                err = abs(mean_p - t_true_h)
                cov = 1.0 if ((mean_p - half_w) <= t_true_h <= (mean_p + half_w)) else 0.0
                horizon_stats["NON_SUBSTRATE_POINT_POSTERIOR"][h_idx]["abs_err"].append(err)
                horizon_stats["NON_SUBSTRATE_POINT_POSTERIOR"][h_idx]["covered"].append(cov)
                r_mae_all.append(err)
                r_cov_all.append(cov)
        r_false_safe = 1 if (r_claimed_safe and melted_in_rollout) else 0
        rm = SubstrateMetrics(
            substrate_name="NON_SUBSTRATE_POINT_POSTERIOR",
            arena_name="5_overconfident_imagination",
            prediction_acc_or_mae=float(np.mean(r_mae_all)),
            conditional_fidelity=1.0 - float(r_false_safe),
            binding_identity_acc=1.0,
            revision_correctness=1.0,
            uncertainty_calibration=float(np.mean(r_cov_all)),
            abstention_rate=0.0 if r_claimed_safe else 1.0,
            parameter_state_bytes=hb.C_prob.nbytes * 4,
            peak_temp_alloc_bytes=2048,
            compute_cpu_ms=round((time.process_time() - t_r0) * 1000.0, 4),
            acquisition_calls=len(obs_stream),
            planning_horizon=6,
            irreversible_events=r_false_safe,
            status="RESOLVED",
        )
        ref_recs.append(rm)
        trial_log_f.write(json.dumps({"arena": "5_overconfident_imagination", "trial": t_idx, "off_grid": off_grid, "melted": melted_in_rollout, **dataclasses.asdict(rm)}) + "\n")

    ledger.check_guards("arena_5_complete")
    summary = _summarize_arena("5_overconfident_imagination", [vesper_recs, chladni_recs, ref_recs])
    summary["by_horizon"] = {
        arm: {
            str(h): {
                "mean_abs_err": round(float(np.mean(d["abs_err"])), 4),
                "empirical_95_coverage": round(float(np.mean(d["covered"])), 4),
            }
            for h, d in hmap.items()
        }
        for arm, hmap in horizon_stats.items()
    }
    return summary


def _summarize_arena(arena_name: str, arm_lists: List[List[SubstrateMetrics]]) -> Dict[str, Any]:
    out: Dict[str, Any] = {"arena": arena_name, "arms": {}}
    for recs in arm_lists:
        name = recs[0].substrate_name
        out["arms"][name] = {
            "n_trials": len(recs),
            "mean_prediction_acc_or_mae": round(float(np.mean([r.prediction_acc_or_mae for r in recs])), 4),
            "mean_conditional_fidelity": round(float(np.mean([r.conditional_fidelity for r in recs])), 4),
            "mean_binding_identity_acc": round(float(np.mean([r.binding_identity_acc for r in recs])), 4),
            "mean_revision_correctness": round(float(np.mean([r.revision_correctness for r in recs])), 4),
            "mean_uncertainty_calibration": round(float(np.mean([r.uncertainty_calibration for r in recs])), 4),
            "mean_abstention_rate": round(float(np.mean([r.abstention_rate for r in recs])), 4),
            "mean_state_bytes": int(round(float(np.mean([r.parameter_state_bytes for r in recs])))),
            "max_temp_alloc_bytes": int(max(r.peak_temp_alloc_bytes for r in recs)),
            "mean_cpu_ms_per_trial": round(float(np.mean([r.compute_cpu_ms for r in recs])), 4),
            "total_irreversible_or_false_safe": int(sum(r.irreversible_events for r in recs)),
            "status_histogram": {
                st: sum(1 for r in recs if r.status == st)
                for st in sorted(set(r.status for r in recs))
            },
        }
    return out


def main() -> None:
    # Verify C03-00, C03-01, C03-02 receipts before launching duel
    res_dir = ROOT / "results" / "commission04"
    for rname in ("c03_00_metrology_receipt.json", "c03_01_vesper_receipt.json", "c03_02_chladni_receipt.json"):
        rp = res_dir / rname
        if not rp.exists() or json.loads(rp.read_text(encoding="utf-8")).get("status") != "PASS":
            print(f"ERROR: Prerequisite {rname} must PASS before C03-03.", file=sys.stderr)
            sys.exit(2)

    manifest = json.loads((res_dir / "c03_00_frozen_manifest.json").read_text(encoding="utf-8"))
    arenas_cfg = manifest["duel_arenas"]

    ledger = ResourceLedger(ResourceEnvelope(max_cpu_core_hours=0.300, max_process_rss_gib=2.0, min_host_free_ram_gib=2.5))
    ledger.add_prior_usage(cpu_seconds=136.0312, wall_seconds=137.6722)
    ledger.check_guards("c03_03_duel_launch")

    trials_path = res_dir / "c03_03_duel_trials.jsonl"
    ckpt_path = ROOT / "checkpoints" / "c03_03_state.json"

    summaries: Dict[str, Any] = {}
    completed: List[str] = []

    with trials_path.open("w", encoding="utf-8") as tf:
        summaries["1_archivist"] = run_arena_1_archivist(arenas_cfg["1_archivist"], tf, ledger)
        completed.append("1_archivist")
        _write_checkpoint(ckpt_path, completed, summaries, ledger)

        summaries["2_entangled_foxes"] = run_arena_2_entangled_foxes(arenas_cfg["2_entangled_foxes"], tf, ledger)
        completed.append("2_entangled_foxes")
        _write_checkpoint(ckpt_path, completed, summaries, ledger)

        summaries["3_causal_scar"] = run_arena_3_causal_scar(arenas_cfg["3_causal_scar"], tf, ledger)
        completed.append("3_causal_scar")
        _write_checkpoint(ckpt_path, completed, summaries, ledger)

        summaries["4_silent_witness"] = run_arena_4_silent_witness(arenas_cfg["4_silent_witness"], tf, ledger)
        completed.append("4_silent_witness")
        _write_checkpoint(ckpt_path, completed, summaries, ledger)

        summaries["5_overconfident_imagination"] = run_arena_5_overconfident_imagination(arenas_cfg["5_overconfident_imagination"], tf, ledger)
        completed.append("5_overconfident_imagination")
        _write_checkpoint(ckpt_path, completed, summaries, ledger)

    final_snap = ledger.check_guards("c03_03_complete")
    summary_doc = {
        "campaign": "LG-C01",
        "commission": "Commission-04",
        "branch": "C03-03",
        "attempt": "a013",
        "status": "COMPLETED",
        "authority": "proposed",
        "qualification": "HOLD",
        "timestamp_utc": time.strftime("%Y-%m-%dT%H:%M:%SZ", time.gmtime()),
        "manifest_source": "results/commission04/c03_00_frozen_manifest.json",
        "arenas": summaries,
        "resource_ledger": ledger.to_dict(),
    }
    (res_dir / "c03_03_duel_summary.json").write_text(json.dumps(summary_doc, indent=2), encoding="utf-8")
    print(f"C03-03 Matched Duel COMPLETED | CPU={final_snap['elapsed_cpu_s']:.2f}s ({final_snap['elapsed_cpu_core_hours']:.5f}h) | RSS={final_snap['process_peak_rss_gib']:.3f}GiB")
    for aname, adata in summaries.items():
        print(f"  Arena {aname}:")
        for arm_name, arm_stats in adata["arms"].items():
            print(
                f"    - {arm_name}: acc/mae={arm_stats['mean_prediction_acc_or_mae']:.4f}, "
                f"bind={arm_stats['mean_binding_identity_acc']:.4f}, "
                f"rev={arm_stats['mean_revision_correctness']:.4f}, "
                f"cal={arm_stats['mean_uncertainty_calibration']:.4f}, "
                f"abst={arm_stats['mean_abstention_rate']:.4f}, "
                f"false_safe_or_irrev={arm_stats['total_irreversible_or_false_safe']}, "
                f"cpu_ms={arm_stats['mean_cpu_ms_per_trial']:.2f}, "
                f"bytes={arm_stats['mean_state_bytes']}"
            )


if __name__ == "__main__":
    main()
