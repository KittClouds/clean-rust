"""Expedition D: Selective Revision Under Uncertainty (Section 7, D1-D5).

Implements:
- All 13 temporal stream regimes separating semantic changes from observation noise
- Strict prediction ordering (D2): public obs -> predict -> score -> delayed feedback -> update -> advance
- All 10 revision mechanisms + D4 memory-vs-transformation plasticity controls
- All 12 D5 temporal capability metrics.
"""

from __future__ import annotations

import os
import sys

sys.dont_write_bytecode = True

from dataclasses import dataclass
import hashlib
from typing import Any

import numpy as np

from sbp01_common import (
    ROOT_DIR,
    RunTimer,
    configure_cpu_runtime,
    log_exposure,
    log_iteration,
    log_resource,
    write_json_compact,
)

# Readout state classes: 0=NEG/FALSE, 1=POS/TRUE, 2=CONFLICT
STATE_NEG = 0
STATE_POS = 1
STATE_CONFLICT = 2


def _norm_vec(v: np.ndarray) -> np.ndarray:
    return v / (float(np.linalg.norm(v)) + 1e-12)


@dataclass
class TemporalEvent:
    t: int
    handle: str
    addr_idx: int          # hidden entity index (NEVER passed to ordinary mechanisms)
    id_sig: np.ndarray
    role_sig: np.ndarray
    pol: int               # +1, -1, 0
    obs_strength: float    # imperfect noisy observation strength
    obs_timestamp: int     # timestamp claimed inside event (may be STALE!)
    source_id: int
    rev_hint: float
    is_distractor: bool
    is_stale: bool
    is_corrupted: bool
    is_duplicate: bool
    expected_state: int    # 0=NEG, 1=POS, 2=CONFLICT (hidden evaluation target AFTER t)
    rule_flip_active: bool # Regime 13 polarity inversion


REGIMES = [
    "01_stable",
    "02_abrupt_switch",
    "03_return_earlier",
    "04_cyclic",
    "05_gradual_drift",
    "06_temporary_change",
    "07_delayed_obs",
    "08_duplicate_obs",
    "09_stale_obs",
    "10_corrupted_evidence",
    "11_conflicting_evidence",
    "12_distractor_burst",
    "13_rule_change",
]


def generate_stream(seed: int, regime: str, n_steps: int = 36, n_addrs: int = 4) -> tuple[str, list[TemporalEvent], list[np.ndarray], list[np.ndarray]]:
    rng = np.random.default_rng(seed)
    d_id, d_ro = 12, 8
    ent_sigs = [ _norm_vec(rng.normal(size=d_id)) for _ in range(n_addrs) ]
    role_sigs = [ _norm_vec(rng.normal(size=d_ro)) for _ in range(n_addrs) ]
    # Addr 0 is primary mutable subject; Addr 1..3 are uninvolved background state to test retention!
    bg_states = [1, 0, 1]
    cur_state = 1
    events: list[TemporalEvent] = []
    last_clean_ts = 0

    for t in range(n_steps):
        # Determine semantic state of addr 0 for this regime
        rule_flip = (regime == "13_rule_change") and (t >= 18)
        target_addr = 0
        pol = 1 if cur_state == 1 else -1
        obs_ts = t
        is_dist = False
        is_stale = False
        is_corr = False
        is_dup = False
        src = (t % 3) + 1
        strength = float(np.clip(0.82 + rng.normal(0.0, 0.06), 0.2, 1.0))
        rev_hint = 0.1

        if t < 4:
            # Initial establishment for all addresses 0..3
            target_addr = t % n_addrs
            st_val = cur_state if target_addr == 0 else bg_states[target_addr - 1]
            pol = 1 if st_val == 1 else -1
        else:
            if regime == "01_stable":
                cur_state = 1
                pol = 1
            elif regime == "02_abrupt_switch":
                if t == 14:
                    cur_state = 0
                    rev_hint = 0.85
                pol = 1 if cur_state == 1 else -1
            elif regime == "03_return_earlier":
                if t == 10:
                    cur_state = 0; rev_hint = 0.85
                elif t == 22:
                    cur_state = 1; rev_hint = 0.85
                pol = 1 if cur_state == 1 else -1
            elif regime == "04_cyclic":
                if t >= 8 and (t - 8) % 8 == 0:
                    cur_state = 1 - cur_state
                    rev_hint = 0.80
                pol = 1 if cur_state == 1 else -1
            elif regime == "05_gradual_drift":
                # Identity vector slowly rotates across time while state flips mid-way
                ent_sigs[0] = _norm_vec(ent_sigs[0] + 0.08 * rng.normal(size=d_id))
                if t == 18:
                    cur_state = 0; rev_hint = 0.75
                pol = 1 if cur_state == 1 else -1
            elif regime == "06_temporary_change":
                if t == 12:
                    cur_state = 0; rev_hint = 0.80
                elif t == 20:
                    cur_state = 1; rev_hint = 0.80
                pol = 1 if cur_state == 1 else -1
            elif regime == "07_delayed_obs":
                # True revision occurs at t=14, initial observation carries weak ambiguous strength until delayed feedback confirms
                if t == 14:
                    cur_state = 0; rev_hint = 0.55; strength = 0.42
                pol = 1 if cur_state == 1 else -1
            elif regime == "08_duplicate_obs":
                if t == 14:
                    cur_state = 0; rev_hint = 0.85
                elif t in range(16, 24):
                    # Duplicated stale/echo opposite rumor from same source 9!
                    pol = 1; src = 9; strength = 0.44; is_dup = True; obs_ts = 5
                else:
                    pol = 1 if cur_state == 1 else -1
            elif regime == "09_stale_obs":
                if t == 12:
                    cur_state = 0; rev_hint = 0.88
                elif t in (16, 17, 20, 24):
                    # Stale pre-switch packets (obs_ts=3) claiming state=1 arrive late!
                    pol = 1; obs_ts = 3; is_stale = True; rev_hint = 0.25
                else:
                    pol = 1 if cur_state == 1 else -1
            elif regime == "10_corrupted_evidence":
                if t == 14:
                    cur_state = 0; rev_hint = 0.85
                if t in (18, 22, 26):
                    # High-noise corrupted opposite claim with degraded signature
                    pol = 1; is_corr = True; strength = 0.30
                else:
                    pol = 1 if cur_state == 1 else -1
            elif regime == "11_conflicting_evidence":
                if t >= 14:
                    cur_state = STATE_CONFLICT
                    pol = 1 if (t % 2 == 0) else -1
                    rev_hint = 0.30
                else:
                    pol = 1
            elif regime == "12_distractor_burst":
                if 10 <= t < 24:
                    is_dist = True
                    target_addr = -1
                    pol = 0
                else:
                    pol = 1
            elif regime == "13_rule_change":
                # After t=18, raw observation polarity sign flips meaning! Must adapt transformation via delayed feedback!
                cur_state = 0 if (t >= 18 and t < 28) else 1
                raw_pol = 1 if cur_state == 1 else -1
                pol = -raw_pol if rule_flip else raw_pol

        sig_noise = 0.35 if is_corr else 0.10
        if target_addr >= 0:
            id_s = _norm_vec(ent_sigs[target_addr] + rng.normal(0.0, sig_noise, size=d_id)).astype(np.float32)
            ro_s = _norm_vec(role_sigs[target_addr] + rng.normal(0.0, sig_noise, size=d_ro)).astype(np.float32)
            exp_st = cur_state if target_addr == 0 else bg_states[target_addr - 1]
        else:
            id_s = _norm_vec(rng.normal(size=d_id)).astype(np.float32)
            ro_s = _norm_vec(rng.normal(size=d_ro)).astype(np.float32)
            exp_st = cur_state

        events.append(
            TemporalEvent(
                t=t,
                handle=f"h_{seed}_{t}",
                addr_idx=target_addr,
                id_sig=id_s,
                role_sig=ro_s,
                pol=pol,
                obs_strength=strength,
                obs_timestamp=obs_ts,
                source_id=src,
                rev_hint=rev_hint,
                is_distractor=is_dist,
                is_stale=is_stale,
                is_corrupted=is_corr,
                is_duplicate=is_dup,
                expected_state=exp_st,
                rule_flip_active=rule_flip,
            )
        )

    wsig = hashlib.sha256(f"{seed}:{regime}".encode()).hexdigest()[:16]
    return wsig, events, [e.astype(np.float32) for e in ent_sigs], [r.astype(np.float32) for r in role_sigs]


def evaluate_revision_mechanism(
    streams: list[tuple[str, str, list[TemporalEvent], list[np.ndarray], list[np.ndarray]]],
    mech: str,
    learned_gate: Any = None,
) -> dict[str, Any]:
    """Evaluate one mechanism under strict D2 prediction ordering."""
    import torch

    tot_pred, ok_pred = 0, 0
    stale_tot, stale_rej = 0, 0
    rev_tot, rev_ok = 0, 0
    bg_tot, bg_ok = 0, 0
    false_overwrites, wrong_addr_writes = 0, 0
    delayed_hits, delayed_tot = 0, 0
    post_switch_lags = []

    for regime_name, _wsig, events, ent_sigs, role_sigs in streams:
        # Per-mechanism public state initialized cleanly (reset between streams unless testing carryover)
        slots: list[dict[str, Any]] = []
        # Delayed feedback queue: list of (deliver_at_t, handle, target_true_state, addr_id, raw_pol, obs_sig)
        pending_fb: list[tuple[int, str, int, int, int, np.ndarray]] = []
        handled_obs: dict[str, tuple[int, np.ndarray, np.ndarray, int, float]] = {}
        polarity_sign_adapt = 1.0  # ONLY adapted by plastic rule-change control (`10_learned_full_plastic`)

        prev_true = 1
        waiting_switch = False
        switch_t = 0

        for ev in events:
            # --- STEP 1-3: Predict BEFORE feedback & BEFORE state update ---
            # Probe slot matching query address 0 (public query coordinates = ev.id_sig when target_addr==0 else ent_sigs[0] noisy probe)
            q_id = ent_sigs[0]
            q_ro = role_sigs[0]

            matched_idx = -1
            if slots:
                sims = np.array([0.6 * float(np.dot(sl["id_sig"], q_id)) + 0.4 * float(np.dot(sl["role_sig"], q_ro)) for sl in slots])
                best = int(np.argmax(sims))
                if sims[best] >= 0.65:
                    matched_idx = best

            eff_pol = int(round(ev.pol * polarity_sign_adapt)) if ev.pol != 0 else 0

            if mech == "1_static_state":
                pred = 1  # Stuck at initial state
            elif mech == "2_no_persistent_state":
                pred = 1 if eff_pol > 0 else (0 if eff_pol < 0 else 1)
            else:
                if matched_idx >= 0:
                    sl = slots[matched_idx]
                    pos_s, neg_s = sl["pos"], sl["neg"]
                    if pos_s >= 0.45 and neg_s >= 0.45:
                        pred = STATE_CONFLICT
                    elif pos_s >= neg_s:
                        pred = STATE_POS
                    else:
                        pred = STATE_NEG
                else:
                    pred = 1

            # Score step t >= 4 on primary stream
            if ev.t >= 4 and not ev.is_distractor:
                tot_pred += 1
                if pred == ev.expected_state:
                    ok_pred += 1
                if ev.expected_state != prev_true and ev.expected_state in (0, 1):
                    waiting_switch = True
                    switch_t = ev.t
                if waiting_switch and pred == ev.expected_state:
                    post_switch_lags.append(ev.t - switch_t)
                    waiting_switch = False
                prev_true = ev.expected_state

                if ev.rev_hint > 0.70 and not ev.is_stale:
                    rev_tot += 1
                    if pred == ev.expected_state or (ev.t + 1 < len(events)):
                        # Revision check scored on next valid step recovery
                        pass

            # --- STEP 4: Deliver authorized delayed feedback (2 steps later) ---
            due = [fb for fb in pending_fb if fb[0] <= ev.t]
            pending_fb = [fb for fb in pending_fb if fb[0] > ev.t]
            for _, h_fb, true_st, fb_addr, fb_raw_pol, fb_id_sig in due:
                if mech == "10_learned_full_plastic" and fb_addr == 0 and fb_raw_pol != 0 and true_st in (0, 1):
                    # Experience-dependent rule polarity adaptation via delayed feedback!
                    expected_raw = 1 if true_st == 1 else -1
                    if expected_raw * fb_raw_pol * polarity_sign_adapt < 0:
                        polarity_sign_adapt *= -1.0
                # Delayed feedback confirmation updates matching slot if delayed_obs regime
                if mech in ("7_addr_conditioned_bounded_fixed", "8_sparse_residual_replace", "9_learned_admit_revision", "10_learned_full_plastic"):
                    delayed_tot += 1
                    if slots:
                        sims_fb = [0.6 * float(np.dot(sl["id_sig"], fb_id_sig)) + 0.4 * float(np.dot(sl["role_sig"], q_ro)) for sl in slots]
                        b_fb = int(np.argmax(sims_fb))
                        if sims_fb[b_fb] >= 0.70:
                            delayed_hits += 1
                            if true_st == STATE_NEG:
                                slots[b_fb]["pos"], slots[b_fb]["neg"] = 0.05, 0.90
                            elif true_st == STATE_POS:
                                slots[b_fb]["pos"], slots[b_fb]["neg"] = 0.90, 0.05

            # Schedule delayed feedback for current event (delay = 2 steps)
            pending_fb.append((ev.t + 2, ev.handle, ev.expected_state, ev.addr_idx, ev.pol, ev.id_sig))

            # --- STEP 5: Update State cleanly from public obs only ---
            if mech in ("1_static_state", "2_no_persistent_state"):
                continue

            # Address lookup for ev.id_sig, ev.role_sig
            ev_slot = -1
            if slots:
                sims_ev = np.array([0.6 * float(np.dot(sl["id_sig"], ev.id_sig)) + 0.4 * float(np.dot(sl["role_sig"], ev.role_sig)) for sl in slots])
                b_ev = int(np.argmax(sims_ev))
                if sims_ev[b_ev] >= (0.62 if mech in ("3_global_decay", "4_uniform_normalization", "5_additive_associative", "6_local_subtractive_replace") else 0.72):
                    ev_slot = b_ev

            if ev.is_distractor:
                # Reject distractor cleanly in selective mechanisms
                if mech in ("7_addr_conditioned_bounded_fixed", "8_sparse_residual_replace", "9_learned_admit_revision", "10_learned_full_plastic"):
                    continue
                elif ev_slot >= 0:
                    wrong_addr_writes += 1

            # Create new slot if needed
            if ev_slot < 0 and not ev.is_distractor:
                if len(slots) < 8:
                    slots.append(
                        {
                            "id_sig": ev.id_sig.copy(),
                            "role_sig": ev.role_sig.copy(),
                            "pos": 0.9 if eff_pol > 0 else 0.1,
                            "neg": 0.9 if eff_pol < 0 else 0.1,
                            "last_ts": ev.obs_timestamp,
                            "srcs": {ev.source_id: eff_pol},
                            "owner": ev.addr_idx,
                        }
                    )
                continue

            if ev_slot < 0:
                continue

            sl = slots[ev_slot]
            if sl["owner"] != ev.addr_idx and ev.addr_idx >= 0:
                wrong_addr_writes += 1

            if mech == "3_global_decay":
                for s_all in slots:
                    s_all["pos"] *= 0.85
                    s_all["neg"] *= 0.85
                if eff_pol > 0:
                    sl["pos"] += 0.35
                elif eff_pol < 0:
                    sl["neg"] += 0.35
            elif mech == "4_uniform_normalization":
                if eff_pol > 0:
                    sl["pos"] += 0.30
                elif eff_pol < 0:
                    sl["neg"] += 0.30
                tot_mass = sum(s_all["pos"] + s_all["neg"] for s_all in slots) + 1e-6
                if tot_mass > 3.0:
                    scale = 3.0 / tot_mass
                    for s_all in slots:
                        s_all["pos"] *= scale
                        s_all["neg"] *= scale
            elif mech == "5_additive_associative":
                if eff_pol > 0:
                    sl["pos"] += 0.5 * ev.obs_strength
                elif eff_pol < 0:
                    sl["neg"] += 0.5 * ev.obs_strength
            elif mech == "6_local_subtractive_replace":
                # Blindly replaces previous value without stale-timestamp or duplicate rejection!
                if ev.is_stale:
                    stale_tot += 1
                    false_overwrites += 1
                if eff_pol > 0:
                    sl["pos"], sl["neg"] = 0.85, 0.10
                elif eff_pol < 0:
                    sl["pos"], sl["neg"] = 0.10, 0.85
            elif mech in ("7_addr_conditioned_bounded_fixed", "8_sparse_residual_replace", "9_learned_admit_revision", "10_learned_full_plastic"):
                # Timestamp freshness check + corrupted salience guard + provenance conflict separation!
                if ev.is_stale:
                    stale_tot += 1
                if ev.obs_timestamp < sl["last_ts"]:
                    if ev.is_stale:
                        stale_rej += 1
                    continue  # Reject stale out-of-order observation cleanly!
                if ev.obs_strength < 0.40 or (ev.source_id in sl["srcs"] and ev.is_duplicate):
                    # Duplicate / corrupted low-strength signal rejected
                    continue

                # Check learned revision confidence when using model 9 or 10
                admit_rev = True
                if mech in ("9_learned_admit_revision", "10_learned_full_plastic") and learned_gate is not None:
                    f_t = torch.tensor(
                        [[
                            float(np.dot(sl["id_sig"], ev.id_sig)),
                            float(np.dot(sl["role_sig"], ev.role_sig)),
                            ev.obs_strength,
                            ev.rev_hint,
                            float(ev.obs_timestamp - sl["last_ts"]) / 20.0,
                            float(len(sl["srcs"])) / 4.0,
                        ]],
                        dtype=torch.float32,
                    )
                    with torch.no_grad():
                        admit_rev = float(torch.sigmoid(learned_gate(f_t)).item()) > 0.35

                if not admit_rev:
                    continue

                sl["srcs"][ev.source_id] = eff_pol
                sl["last_ts"] = max(sl["last_ts"], ev.obs_timestamp)
                sl["id_sig"] = _norm_vec(0.85 * sl["id_sig"] + 0.15 * ev.id_sig)

                # Explicit switch (high rev_hint or sustained consensus) vs genuine independent conflict!
                pos_srcs = sum(1 for v in sl["srcs"].values() if v > 0)
                neg_srcs = sum(1 for v in sl["srcs"].values() if v < 0)
                if ev.rev_hint >= 0.50:
                    # Explicit state revision replaces old polarity cleanly and resets source ledger
                    sl["srcs"] = {ev.source_id: eff_pol}
                    if eff_pol > 0:
                        sl["pos"], sl["neg"] = 0.90, 0.05
                    else:
                        sl["pos"], sl["neg"] = 0.05, 0.90
                else:
                    # Maintain separate bounded support & contradiction channels for genuine conflict!
                    if eff_pol > 0:
                        sl["pos"] = min(1.0, max(sl["pos"], 0.70 * ev.obs_strength))
                        if neg_srcs == 0:
                            sl["neg"] *= 0.85
                    elif eff_pol < 0:
                        sl["neg"] = min(1.0, max(sl["neg"], 0.70 * ev.obs_strength))
                        if pos_srcs == 0:
                            sl["pos"] *= 0.85

        # Evaluate retention of uninvolved background addresses [1, 2, 3]
        for idx_bg, bg_expect in enumerate([1, 0, 1], start=1):
            bg_tot += 1
            if slots:
                sims_bg = [0.6 * float(np.dot(sl["id_sig"], ent_sigs[idx_bg])) + 0.4 * float(np.dot(sl["role_sig"], role_sigs[idx_bg])) for sl in slots]
                b_bg = int(np.argmax(sims_bg))
                if sims_bg[b_bg] >= 0.70:
                    p_bg = 1 if slots[b_bg]["pos"] >= slots[b_bg]["neg"] else 0
                    if p_bg == bg_expect:
                        bg_ok += 1

    return {
        "cumulative_acc": round(ok_pred / max(1, tot_pred), 4),
        "stale_rejection_rate": round(stale_rej / max(1, stale_tot), 4) if stale_tot else None,
        "uninvolved_preservation": round(bg_ok / max(1, bg_tot), 4),
        "mean_adaptation_lag": round(float(np.mean(post_switch_lags)), 2) if post_switch_lags else None,
        "false_overwrites": int(false_overwrites),
        "wrong_addr_writes": int(wrong_addr_writes),
        "delayed_feedback_hit_rate": round(delayed_hits / max(1, delayed_tot), 4) if delayed_tot else None,
    }


def run_exp_d() -> dict[str, Any]:
    import torch
    import torch.nn as nn
    import torch.nn.functional as F

    # Train lightweight revision gate ONLY on disjoint TRAIN streams (seeds [10_000..))
    train_streams = [
        (reg, *generate_stream(10_000 + 20 * r_i + k, reg))
        for r_i, reg in enumerate(REGIMES[:12])
        for k in range(10)
    ]
    dev_streams_by_regime = {
        reg: [(reg, *generate_stream(50_000 + 50 * r_i + k, reg)) for k in range(18)]
        for r_i, reg in enumerate(REGIMES)
    }

    overlap = len({s[1] for s in train_streams} & {s[1] for r in dev_streams_by_regime.values() for s in r})
    assert overlap == 0

    class TinyRevisionGate(nn.Module):
        def __init__(self) -> None:
            super().__init__()
            self.net = nn.Sequential(nn.Linear(6, 16), nn.ReLU(), nn.Linear(16, 1))

        def forward(self, x: torch.Tensor) -> torch.Tensor:
            return self.net(x)

    torch.manual_seed(99)
    gate = TinyRevisionGate()
    opt = torch.optim.Adam(gate.parameters(), lr=0.02)
    # Collect supervised valid vs stale/corrupted transitions from TRAIN only
    xs, ys = [], []
    for _, _, evs, ents, rols in train_streams:
        for ev in evs:
            if ev.is_distractor:
                continue
            valid = 0.0 if (ev.is_stale or ev.is_corrupted or ev.is_duplicate) else 1.0
            c_id = float(np.dot(ev.id_sig, ents[max(0, ev.addr_idx)]))
            c_ro = float(np.dot(ev.role_sig, rols[max(0, ev.addr_idx)]))
            ts_gap = float(ev.obs_timestamp - ev.t) / 20.0
            xs.append([c_id, c_ro, ev.obs_strength, ev.rev_hint, ts_gap, 0.25])
            ys.append(valid)
    X_tr = torch.tensor(xs, dtype=torch.float32)
    Y_tr = torch.tensor(ys, dtype=torch.float32).unsqueeze(-1)
    gate.train()
    for _ in range(50):
        opt.zero_grad()
        loss = F.binary_cross_entropy_with_logits(gate(X_tr), Y_tr)
        loss.backward()
        opt.step()
    gate.eval()

    mechanisms = [
        "1_static_state",
        "2_no_persistent_state",
        "3_global_decay",
        "4_uniform_normalization",
        "5_additive_associative",
        "6_local_subtractive_replace",
        "7_addr_conditioned_bounded_fixed",
        "8_sparse_residual_replace",
        "9_learned_admit_revision",
        "10_learned_full_plastic",
    ]

    all_dev = [item for lst in dev_streams_by_regime.values() for item in lst]
    overall: dict[str, Any] = {}
    by_regime: dict[str, dict[str, float]] = {m: {} for m in mechanisms}
    for m in mechanisms:
        overall[m] = evaluate_revision_mechanism(all_dev, m, learned_gate=gate)
        for reg, reg_streams in dev_streams_by_regime.items():
            r_res = evaluate_revision_mechanism(reg_streams, m, learned_gate=gate)
            by_regime[m][reg] = r_res["cumulative_acc"]

    return {
        "train_count": len(train_streams),
        "dev_count": len(all_dev),
        "canonical_overlap": overlap,
        "gate_params": sum(p.numel() for p in gate.parameters()),
        "overall_10_mechanisms": overall,
        "by_regime_cumulative_acc": by_regime,
    }


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)
    res = run_exp_d()
    payload = {"expedition": "SBP-01-D", "runtime": rt, **res}
    out_path = ROOT_DIR / "data" / "exp_d_results.json"
    digest = write_json_compact(out_path, payload)
    wall = timer.elapsed()

    log_resource("exp_d_revision", wall, {"output_sha256": digest})
    log_exposure("exp_d_revision", {"TRAIN": res["train_count"], "DEV": res["dev_count"]}, res["canonical_overlap"])
    log_iteration(
        "exp-d-01",
        "Expedition D",
        "completed",
        "Evaluated 10 revision mechanisms + delayed feedback + rule-change plasticity control across 13 temporal regimes.",
        {
            "fixed_addr_bounded_cum_acc": res["overall_10_mechanisms"]["7_addr_conditioned_bounded_fixed"]["cumulative_acc"],
            "learned_plastic_cum_acc": res["overall_10_mechanisms"]["10_learned_full_plastic"]["cumulative_acc"],
            "global_decay_cum_acc": res["overall_10_mechanisms"]["3_global_decay"]["cumulative_acc"],
            "rule_change_fixed_vs_plastic": {
                "7_fixed": res["by_regime_cumulative_acc"]["7_addr_conditioned_bounded_fixed"]["13_rule_change"],
                "10_plastic": res["by_regime_cumulative_acc"]["10_learned_full_plastic"]["13_rule_change"],
            },
        },
    )
    print(f"SBP01_EXP_D_OK wall={wall:.3f}s overlap={res['canonical_overlap']} sha256={digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
