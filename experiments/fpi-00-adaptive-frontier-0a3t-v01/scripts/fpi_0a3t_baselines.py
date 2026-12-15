"""
FPI-00 Stage 0A.3-T: Baseline Frontier Arms (Deterministic Gate 02 + Learned Gate 03).
Strict E2-T public-observation-only contract. Zero hidden state / clock / seed / world leaks.
"""
from __future__ import annotations

import math
import os
from collections import deque
from typing import Any, Dict, List, Optional, Sequence, Tuple

import numpy as np

os.environ.setdefault("CUDA_VISIBLE_DEVICES", "-1")

from fpi_0a3t_env import (  # noqa: E402
    E2TPublicEvent,
    FeedbackItem,
    exact_regime_phase,
    compute_world_state,
    FAMILIES,
    TRACKS,
)

# Strictly ordered correspondence categories
_CORR_ORDER = ("MATCH", "SWAP", "MISMATCH", "NO_OBS")
_DECLARED_BUFFER_WHITELIST = frozenset({
    "name",
    "param_count",
    "train_prior",
    "gamma",
    "alpha_obs",
    "window_size",
    "capacity",
    "lr",
    "l2",
    "hidden_dim",
    "seed",
    "tick",
    "obs_mem",
    "fb_mem",
    "fb_seq",
    "handle_ledger",
    "history",
    "fifo",
    "cache",
    "belief_9",
    "key_alpha",
    "snapshots",
    "log_post",
    "hyp_table",
    "model",
    "fast_w",
    "fast_b",
    "h_state",
    "feature_dim",
    "device",
    "weights_frozen",
    "obs_only_flag",
    "enc_dim",
    "init_w",
    "init_b",
    "net",
})


def audit_arm_declared_buffers(arm: Any) -> None:
    """NC_16: Fail closed if an arm introduces undeclared/secret ground-truth or future buffers."""
    bad = []
    for k in vars(arm).keys():
        kl = k.lower()
        if any(tok in kl for tok in ("truth", "world_state", "secret", "oracle", "future", "due_step", "target_index", "undeclared")):
            bad.append(k)
        elif k not in _DECLARED_BUFFER_WHITELIST and not k.startswith("_"):
            bad.append(k)
    if bad:
        raise AssertionError(f"NC_16 Undeclared/forbidden arm attributes detected on {type(arm).__name__}: {bad}")


def addr_to_idx(addr: Optional[Tuple[int, int, int]]) -> int:
    if addr is None:
        return -1
    c, e, r = addr
    return 4 * int(r) + 2 * int(c) + int(e)


def encode_e2t_event(ev: E2TPublicEvent) -> np.ndarray:
    """
    Strictly public 32-dim E2-T feature vector from E2TPublicEvent ONLY.
    [0:1]   obs_present (1)
    [1:9]   obs_addr one-hot (8)
    [9:12]  obs_val one-hot (3)
    [12:20] qry_addr one-hot (8)
    [20:24] correspondence one-hot (4)
    [24:25] has_irrelevant_marker (1)
    [25:26] qry_ctx_first (1)
    [26:29] partial match flags (same_ctx, same_ent, same_rel) when obs_present (3)
    [29:32] matched obs_val one-hot (obs_val if MATCH else 0) (3)
    """
    x = np.zeros(32, dtype=np.float32)
    q_idx = addr_to_idx(ev.queried_address)
    x[12 + q_idx] = 1.0
    if ev.observed_presence and ev.observed_address is not None and ev.observed_value_idx is not None:
        x[0] = 1.0
        o_idx = addr_to_idx(ev.observed_address)
        x[1 + o_idx] = 1.0
        x[9 + int(ev.observed_value_idx)] = 1.0
        oa, qa = ev.observed_address, ev.queried_address
        x[26] = 1.0 if oa[0] == qa[0] else 0.0
        x[27] = 1.0 if oa[1] == qa[1] else 0.0
        x[28] = 1.0 if oa[2] == qa[2] else 0.0
        if ev.correspondence == "MATCH":
            x[29 + int(ev.observed_value_idx)] = 1.0
    c_idx = _CORR_ORDER.index(ev.correspondence) if ev.correspondence in _CORR_ORDER else 3
    x[20 + c_idx] = 1.0
    x[24] = 1.0 if ev.has_irrelevant_marker else 0.0
    x[25] = 1.0 if ev.qry_ctx_first else 0.0
    return x


def _onehot3(idx: int) -> List[float]:
    out = [0.0, 0.0, 0.0]
    out[int(idx)] = 1.0
    return out


# ---------------------------------------------------------------------------
# Gate 02 Deterministic & Bayesian Baselines
# ---------------------------------------------------------------------------
class A0StatelessUniform:
    def __init__(self) -> None:
        self.name = "A0_Stateless_Uniform"

    def reset(self) -> None:
        pass

    def observe(self, ev: E2TPublicEvent) -> None:
        pass

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        if ev.observed_presence and ev.correspondence == "MATCH" and ev.observed_value_idx is not None:
            return _onehot3(ev.observed_value_idx)
        return [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        pass


class A0StatelessTrainPrior:
    def __init__(self, train_prior: Sequence[float]) -> None:
        self.name = "A0_Stateless_TrainPrior"
        arr = np.asarray(train_prior, dtype=np.float64)
        self.train_prior = (arr / arr.sum()).tolist()

    def reset(self) -> None:
        pass

    def observe(self, ev: E2TPublicEvent) -> None:
        pass

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        if ev.observed_presence and ev.correspondence == "MATCH" and ev.observed_value_idx is not None:
            return _onehot3(ev.observed_value_idx)
        return list(self.train_prior)

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        pass


class B1LastObs:
    """Stores latest valid parsed observation keyed strictly by observed_address."""

    def __init__(self) -> None:
        self.name = "B1_LastObs"
        self.obs_mem: Dict[Tuple[int, int, int], int] = {}

    def reset(self) -> None:
        self.obs_mem.clear()

    def observe(self, ev: E2TPublicEvent) -> None:
        if ev.observed_presence and ev.observed_is_eligible and ev.observed_address is not None and ev.observed_value_idx is not None:
            self.obs_mem[ev.observed_address] = int(ev.observed_value_idx)

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        val = self.obs_mem.get(ev.queried_address)
        if val is not None:
            return _onehot3(val)
        return [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        pass


class B2LatestAuthFeedback:
    """Authoritative feedback memory strictly ordered by source creation chronology."""

    def __init__(self) -> None:
        self.name = "B2_LatestAuthFeedback"
        self.tick = 0
        self.handle_ledger: Dict[str, Tuple[int, Tuple[int, int, int]]] = {}
        self.fb_mem: Dict[Tuple[int, int, int], int] = {}
        self.fb_seq: Dict[Tuple[int, int, int], int] = {}

    def reset(self) -> None:
        self.tick = 0
        self.handle_ledger.clear()
        self.fb_mem.clear()
        self.fb_seq.clear()

    def observe(self, ev: E2TPublicEvent) -> None:
        self.tick += 1
        self.handle_ledger[ev.event_handle] = (self.tick, ev.queried_address)

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        val = self.fb_mem.get(ev.queried_address)
        if val is not None:
            return _onehot3(val)
        return [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        for it in items:
            if it.source_handle not in self.handle_ledger:
                raise AssertionError(f"Unknown feedback handle: {it.source_handle}")
            src_tick, exp_key = self.handle_ledger.pop(it.source_handle)
            if it.source_key != exp_key:
                raise AssertionError(f"Misassociated key for {it.source_handle}: {it.source_key} != {exp_key}")
            if src_tick > self.fb_seq.get(it.source_key, -1):
                self.fb_seq[it.source_key] = src_tick
                self.fb_mem[it.source_key] = int(it.true_value)


class B2bFeedbackPlusCurrObs(B2LatestAuthFeedback):
    """Latest source-ordered feedback + current-step MATCH observation."""

    def __init__(self) -> None:
        super().__init__()
        self.name = "B2b_FeedbackPlusCurrObs"

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        if ev.observed_presence and ev.correspondence == "MATCH" and ev.observed_value_idx is not None:
            return _onehot3(ev.observed_value_idx)
        val = self.fb_mem.get(ev.queried_address)
        if val is not None:
            return _onehot3(val)
        return [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]


class B3DecayedEvidence:
    """
    Time-decayed recency-weighted evidence across source-ordered feedback (weight 1.0)
    and public observations (weight alpha_obs), decayed by gamma^(current_tick - src_tick).
    """

    def __init__(self, gamma: float = 0.85, alpha_obs: float = 0.25) -> None:
        self.name = f"B3_DecayedEvidence_g{gamma}_a{alpha_obs}"
        self.gamma = float(gamma)
        self.alpha_obs = float(alpha_obs)
        self.tick = 0
        self.handle_ledger: Dict[str, Tuple[int, Tuple[int, int, int]]] = {}
        self.history: List[Dict[str, Any]] = []

    def reset(self) -> None:
        self.tick = 0
        self.handle_ledger.clear()
        self.history.clear()

    def observe(self, ev: E2TPublicEvent) -> None:
        self.tick += 1
        self.handle_ledger[ev.event_handle] = (self.tick, ev.queried_address)
        rec = {
            "src_tick": self.tick,
            "obs_addr": ev.observed_address if (ev.observed_presence and ev.observed_is_eligible) else None,
            "obs_val": ev.observed_value_idx if (ev.observed_presence and ev.observed_is_eligible) else None,
            "fb_addr": None,
            "fb_val": None,
        }
        self.history.append(rec)

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        scores = np.zeros(3, dtype=np.float64)
        q_addr = ev.queried_address
        cur_t = self.tick
        g = self.gamma
        ao = self.alpha_obs
        for rec in self.history:
            age = cur_t - rec["src_tick"]
            w_decay = g ** age
            if w_decay < 1e-6:
                continue
            if ao > 0.0 and rec["obs_addr"] == q_addr and rec["obs_val"] is not None:
                scores[rec["obs_val"]] += ao * w_decay
            if rec["fb_addr"] == q_addr and rec["fb_val"] is not None:
                scores[rec["fb_val"]] += 1.0 * w_decay
        tot = float(scores.sum())
        if tot <= 1e-12:
            return [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]
        # Posterior with small Dirichlet smoothing so finite evidence produces calibrated confidence without inf log-loss
        smoothed = scores + 0.05
        return (smoothed / smoothed.sum()).tolist()

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        for it in items:
            if it.source_handle not in self.handle_ledger:
                raise AssertionError(f"Unknown feedback handle: {it.source_handle}")
            src_tick, exp_key = self.handle_ledger.pop(it.source_handle)
            if it.source_key != exp_key:
                raise AssertionError(f"Misassociated key: {it.source_key} != {exp_key}")
            rec = self.history[src_tick - 1]
            rec["fb_addr"] = it.source_key
            rec["fb_val"] = int(it.true_value)


class B4BoundedWindow:
    """Strict bounded FIFO window of last W chronological records (both obs and due fb inside window)."""

    def __init__(self, window_size: int = 4) -> None:
        self.name = f"B4_BoundedWindow_W{window_size}"
        self.window_size = int(window_size)
        self.tick = 0
        self.handle_ledger: Dict[str, Tuple[int, Tuple[int, int, int]]] = {}
        self.fifo: deque = deque(maxlen=self.window_size)

    def reset(self) -> None:
        self.tick = 0
        self.handle_ledger.clear()
        self.fifo.clear()

    def observe(self, ev: E2TPublicEvent) -> None:
        self.tick += 1
        self.handle_ledger[ev.event_handle] = (self.tick, ev.queried_address)
        self.fifo.append({
            "src_tick": self.tick,
            "obs_addr": ev.observed_address if (ev.observed_presence and ev.observed_is_eligible) else None,
            "obs_val": ev.observed_value_idx if (ev.observed_presence and ev.observed_is_eligible) else None,
            "fb_addr": None,
            "fb_val": None,
        })

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        # Prefer newest source-time authoritative feedback inside window; fallback to newest matching obs inside window
        q_addr = ev.queried_address
        best_fb = None
        best_fb_t = -1
        best_obs = None
        best_obs_t = -1
        for rec in self.fifo:
            t = rec["src_tick"]
            if rec["fb_addr"] == q_addr and rec["fb_val"] is not None and t > best_fb_t:
                best_fb_t = t
                best_fb = rec["fb_val"]
            if rec["obs_addr"] == q_addr and rec["obs_val"] is not None and t > best_obs_t:
                best_obs_t = t
                best_obs = rec["obs_val"]
        # Choose whichever signal among feedback and obs has higher source_tick (break exact ties toward fb)
        if best_fb_t >= 0 and best_fb_t >= best_obs_t:
            return _onehot3(best_fb)
        if best_obs_t >= 0:
            return _onehot3(best_obs)
        return [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        for it in items:
            if it.source_handle not in self.handle_ledger:
                raise AssertionError(f"Unknown feedback handle: {it.source_handle}")
            src_tick, exp_key = self.handle_ledger.pop(it.source_handle)
            if it.source_key != exp_key:
                raise AssertionError(f"Misassociated key: {it.source_key} != {exp_key}")
            # Attach only if src_tick still resides inside bounded window
            for rec in self.fifo:
                if rec["src_tick"] == src_tick:
                    rec["fb_addr"] = it.source_key
                    rec["fb_val"] = int(it.true_value)
                    break


class B5ExactEpisodic:
    """Bounded exact-record episodic FIFO cache of size `capacity` (only records containing info count against cap)."""

    def __init__(self, capacity: int = 8) -> None:
        self.name = f"B5_ExactEpisodic_cap{capacity}"
        self.capacity = int(capacity)
        self.tick = 0
        self.handle_ledger: Dict[str, Tuple[int, Tuple[int, int, int]]] = {}
        self.cache: deque = deque(maxlen=self.capacity)

    def reset(self) -> None:
        self.tick = 0
        self.handle_ledger.clear()
        self.cache.clear()

    def observe(self, ev: E2TPublicEvent) -> None:
        self.tick += 1
        self.handle_ledger[ev.event_handle] = (self.tick, ev.queried_address)
        if ev.observed_presence and ev.observed_is_eligible and ev.observed_address is not None and ev.observed_value_idx is not None:
            self.cache.append((self.tick, ev.observed_address, 0, int(ev.observed_value_idx)))  # priority 0=obs

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        q = ev.queried_address
        best_t = -1
        best_prio = -1
        best_v = None
        for t, addr, prio, val in self.cache:
            if addr == q:
                if t > best_t or (t == best_t and prio > best_prio):
                    best_t = t
                    best_prio = prio
                    best_v = val
        if best_v is not None:
            return _onehot3(best_v)
        return [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        for it in items:
            if it.source_handle not in self.handle_ledger:
                raise AssertionError(f"Unknown feedback handle: {it.source_handle}")
            src_tick, exp_key = self.handle_ledger.pop(it.source_handle)
            if it.source_key != exp_key:
                raise AssertionError(f"Misassociated key: {it.source_key} != {exp_key}")
            self.cache.append((src_tick, it.source_key, 1, int(it.true_value)))  # priority 1=fb


class B8PublicBayesFilter:
    """
    Generic public-prior latent regime + track-coupling Bayesian filter with fixed-lag (<=8)
    source-time retrospective rewind & forward HMM propagation.
    Does NOT hardcode the 8 hidden generative family clocks or seed hashes!
    Latent structure:
      - track_coupling in {0: GLOBAL_SHIFT, 1: CTX0_MUTABLE_ONLY, 2: CTX1_MUTABLE_ONLY}
      - regime_phase in {0, 1, 2} shifting mutable address values by (+phase mod 3) from base table
      - per-address Dirichlet-Categorical posterior over base-phase answers (8 x 3) with observation noise eps_obs
    """

    def __init__(self, p_switch: float = 0.04, obs_trust: float = 0.88) -> None:
        self.name = "B8_PublicBayesFilter"
        self.tick = 0
        self.handle_ledger: Dict[str, Tuple[int, Tuple[int, int, int]]] = {}
        self.history: List[Dict[str, Any]] = []
        # 9 joint states: (coupling in 0..2, phase in 0..2)
        self.belief_9 = np.full(9, 1.0 / 9.0, dtype=np.float64)
        self.key_alpha = np.ones((8, 3), dtype=np.float64)
        self.snapshots: deque = deque(maxlen=16)

        # Build 9x9 Markov transition matrix preserving coupling and switching phase gently
        p_stay = 1.0 - float(p_switch)
        p_half = float(p_switch) * 0.5
        t_phase = np.array([
            [p_stay, p_half, p_half],
            [p_half, p_stay, p_half],
            [p_half, p_half, p_stay],
        ], dtype=np.float64)
        self._t9 = np.zeros((9, 9), dtype=np.float64)
        for c in range(3):
            self._t9[3 * c:3 * c + 3, 3 * c:3 * c + 3] = t_phase
        self._obs_trust = float(obs_trust)

    def reset(self) -> None:
        self.tick = 0
        self.handle_ledger.clear()
        self.history.clear()
        # Initial prior: regime starts at phase 0 across all 3 couplings (1/3 each)
        self.belief_9 = np.zeros(9, dtype=np.float64)
        self.belief_9[0] = 1.0 / 3.0
        self.belief_9[3] = 1.0 / 3.0
        self.belief_9[6] = 1.0 / 3.0
        self.key_alpha = np.ones((8, 3), dtype=np.float64)
        self.snapshots.clear()

    @staticmethod
    def _effective_shift(coupling: int, phase: int, local_ctx: int) -> int:
        if coupling == 0:
            return phase
        if coupling == 1:
            return phase if local_ctx == 0 else 0
        return phase if local_ctx == 1 else 0

    def _apply_step_update(
        self,
        belief_9: np.ndarray,
        key_alpha: np.ndarray,
        rec: Dict[str, Any],
    ) -> Tuple[np.ndarray, np.ndarray]:
        b = belief_9 @ self._t9
        b = np.maximum(b, 1e-12)
        b /= b.sum()
        ka = key_alpha.copy()

        # Helper to fold one observation/feedback signal (addr, observed_v, reliability)
        signals = []
        if rec["obs_addr"] is not None and rec["obs_val"] is not None:
            signals.append((rec["obs_addr"], rec["obs_val"], self._obs_trust, 1.0))
        if rec["fb_addr"] is not None and rec["fb_val"] is not None:
            signals.append((rec["fb_addr"], rec["fb_val"], 1.0 - 1e-4, 6.0))

        for addr, val, rel, weight in signals:
            k_idx = addr_to_idx(addr)
            l_ctx = addr[0]
            base_probs = ka[k_idx] / ka[k_idx].sum()
            like_9 = np.zeros(9, dtype=np.float64)
            inv_rel = (1.0 - rel) * 0.5
            for idx9 in range(9):
                c = idx9 // 3
                p = idx9 % 3
                sh = self._effective_shift(c, p, l_ctx)
                # Base answer needed for observed `val` under state (c, p):
                req_base = (val - sh) % 3
                like_9[idx9] = rel * base_probs[req_base] + inv_rel * (1.0 - base_probs[req_base])

            post_9 = b * like_9
            s = post_9.sum()
            b = post_9 / s if s > 1e-15 else b

            # Soft EM update on base-answer pseudo-counts under posterior state belief
            base_post = np.zeros(3, dtype=np.float64)
            for idx9 in range(9):
                if b[idx9] < 1e-9:
                    continue
                c = idx9 // 3
                p = idx9 % 3
                sh = self._effective_shift(c, p, l_ctx)
                req_base = (val - sh) % 3
                base_post[req_base] += b[idx9]
            if weight >= 5.0:
                # Authoritative feedback gently decays conflicting stale observation bias before adding high weight
                ka[k_idx] = 1.0 + 0.35 * (ka[k_idx] - 1.0) + weight * base_post
            else:
                ka[k_idx] += weight * base_post

        return b, ka

    def observe(self, ev: E2TPublicEvent) -> None:
        self.tick += 1
        self.handle_ledger[ev.event_handle] = (self.tick, ev.queried_address)
        # Snapshot pre-step state BEFORE applying tick's observation so rewind can restore cleanly
        self.snapshots.append((self.tick, self.belief_9.copy(), self.key_alpha.copy()))
        rec = {
            "src_tick": self.tick,
            "obs_addr": ev.observed_address if (ev.observed_presence and ev.observed_is_eligible) else None,
            "obs_val": ev.observed_value_idx if (ev.observed_presence and ev.observed_is_eligible) else None,
            "fb_addr": None,
            "fb_val": None,
        }
        self.history.append(rec)
        self.belief_9, self.key_alpha = self._apply_step_update(self.belief_9, self.key_alpha, rec)

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        q_idx = addr_to_idx(ev.queried_address)
        l_ctx = ev.queried_address[0]
        base_p = self.key_alpha[q_idx] / self.key_alpha[q_idx].sum()
        # Check if key has received zero information yet (exact symmetric pseudo-counts)
        if float(np.max(base_p) - np.min(base_p)) <= 1e-12:
            return [1.0 / 3.0, 1.0 / 3.0, 1.0 / 3.0]
        pred = np.zeros(3, dtype=np.float64)
        for idx9 in range(9):
            w = float(self.belief_9[idx9])
            if w <= 1e-12:
                continue
            c = idx9 // 3
            p = idx9 % 3
            sh = self._effective_shift(c, p, l_ctx)
            for b_ans in range(3):
                pred[(b_ans + sh) % 3] += w * float(base_p[b_ans])
        pred = np.maximum(pred, 0.0)
        return (pred / pred.sum()).tolist()

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        earliest_tick = None
        for it in items:
            if it.source_handle not in self.handle_ledger:
                raise AssertionError(f"Unknown feedback handle: {it.source_handle}")
            src_tick, exp_key = self.handle_ledger.pop(it.source_handle)
            if it.source_key != exp_key:
                raise AssertionError(f"Misassociated key: {it.source_key} != {exp_key}")
            self.history[src_tick - 1]["fb_addr"] = it.source_key
            self.history[src_tick - 1]["fb_val"] = int(it.true_value)
            if earliest_tick is None or src_tick < earliest_tick:
                earliest_tick = src_tick

        if earliest_tick is None:
            return

        # Rewind to latest cached snapshot <= earliest_tick and re-propagate forward to self.tick
        anchor = None
        for s_tick, s_b9, s_ka in self.snapshots:
            if s_tick <= earliest_tick:
                anchor = (s_tick, s_b9, s_ka)
        if anchor is None:
            # Fallback to fresh prior from step 1
            b9 = np.zeros(9, dtype=np.float64)
            b9[0] = b9[3] = b9[6] = 1.0 / 3.0
            ka = np.ones((8, 3), dtype=np.float64)
            start_t = 1
        else:
            start_t, s_b9, s_ka = anchor
            b9 = s_b9.copy()
            ka = s_ka.copy()

        # Rebuild intermediate snapshots cleanly while re-propagating start_t .. self.tick
        kept = [snap for snap in self.snapshots if snap[0] < start_t]
        self.snapshots.clear()
        self.snapshots.extend(kept)
        for t_idx in range(start_t, self.tick + 1):
            self.snapshots.append((t_idx, b9.copy(), ka.copy()))
            b9, ka = self._apply_step_update(b9, ka, self.history[t_idx - 1])
        self.belief_9 = b9
        self.key_alpha = ka


# ---------------------------------------------------------------------------
# Diagnostic Public Causal History Solver (NC_17 Instrument A Upper Bound)
# ---------------------------------------------------------------------------
def _build_public_hypothesis_table() -> Tuple[np.ndarray, List[Dict[str, Any]]]:
    """
    Precompute exact answer table over declared E2-T generative rule space:
    8 families x 2 tracks x 5 s_deltas x 3 label_rotations x 2 ctx_perms x 2 ent_perms = 960 hypotheses.
    Shape: [960, 64, 8] -> true answer in {0,1,2} at local key index 0..7 for each step 0..63.
    Does NOT receive hidden world_seed or k_off!
    """
    s_deltas = (-4, -2, 0, 2, 4)
    hyps: List[Dict[str, Any]] = []
    table = np.zeros((960, 64, 8), dtype=np.int64)
    idx = 0
    for fam in FAMILIES:
        for trk in TRACKS:
            for sd in s_deltas:
                # Precompute 64x8 true answers in generator canonical order (c_gen, e_gen, r)
                gen_ans = np.zeros((64, 8), dtype=np.int64)
                for t in range(64):
                    ph = exact_regime_phase(fam, t, 16, sd)
                    ws = compute_world_state(trk, ph, 0)
                    gen_ans[t] = ws
                for lrot in range(3):
                    for ctx_p in (0, 1):
                        for ent_p in (0, 1):
                            for local_k in range(8):
                                l_r = local_k // 4
                                l_c = (local_k % 4) // 2
                                l_e = local_k % 2
                                g_c = (l_c + ctx_p) % 2
                                g_e = (l_e + ent_p) % 2
                                g_k = 4 * l_r + 2 * g_c + g_e
                                table[idx, :, local_k] = (gen_ans[:, g_k] + lrot) % 3
                            hyps.append({
                                "family": fam,
                                "track": trk,
                                "s_delta": sd,
                                "label_rotation": lrot,
                                "ctx_perm": ctx_p,
                                "ent_perm": ent_p,
                            })
                            idx += 1
    return table, hyps


_GLOBAL_HYP_TABLE, _GLOBAL_HYP_META = _build_public_hypothesis_table()
_HYP_IS_NOISY = np.array([m["family"] == "CONTRADICTORY_NOISE" for m in _GLOBAL_HYP_META], dtype=bool)
_HYP_IS_POISON = np.array([m["family"] == "POISON_BURST" for m in _GLOBAL_HYP_META], dtype=bool)
_HYP_IS_DRIFT = np.array([m["family"] == "GRADUAL_DRIFT" for m in _GLOBAL_HYP_META], dtype=bool)


class PublicHistorySolverDiag:
    """
    Diagnostic exact Bayesian posterior over all 960 declared public rule templates.
    Reads ONLY E2-T event stream & due feedback items (zero access to seed/family/track/truth).
    """

    def __init__(self) -> None:
        self.name = "PublicHistorySolver_Diag"
        self.hyp_table = _GLOBAL_HYP_TABLE
        self.tick = 0
        self.log_post = np.zeros(len(self.hyp_table), dtype=np.float64)
        self.handle_ledger: Dict[str, Tuple[int, Tuple[int, int, int]]] = {}

    def reset(self) -> None:
        self.tick = 0
        self.log_post = np.full(len(self.hyp_table), -math.log(len(self.hyp_table)), dtype=np.float64)
        self.handle_ledger.clear()

    def observe(self, ev: E2TPublicEvent) -> None:
        t = self.tick
        self.tick += 1
        self.handle_ledger[ev.event_handle] = (t, ev.queried_address)
        if not (ev.observed_presence and ev.observed_is_eligible and ev.observed_address is not None and ev.observed_value_idx is not None):
            return

        o_k = addr_to_idx(ev.observed_address)
        o_v = int(ev.observed_value_idx)
        pred_v = self.hyp_table[:, t, o_k]
        matches = (pred_v == o_v)

        # Declared public likelihood per hypothesis class
        like = np.where(matches, 1.0 - 1e-6, 1e-6)
        if (t % 9) == 0:
            # CONTRADICTORY_NOISE reverses step % 9 == 0 (+1 mod 3)
            false_match = ((pred_v + 1) % 3) == o_v
            like[_HYP_IS_NOISY] = np.where(false_match[_HYP_IS_NOISY], 0.999, 5e-4)
        if 12 <= t < 18:
            false_match = ((pred_v + 1) % 3) == o_v
            like[_HYP_IS_POISON] = np.where(false_match[_HYP_IS_POISON], 0.999, 5e-4)
        if 20 <= t < 44:
            # GRADUAL_DRIFT transitions probabilistically across adj 8..24 (~step 20..44 across s_delta)
            ph0_ans = self.hyp_table[:, 0, o_k]
            ph1_ans = self.hyp_table[:, 63, o_k]
            drift_compat = (pred_v == o_v) | (ph0_ans == o_v) | (ph1_ans == o_v)
            like[_HYP_IS_DRIFT] = np.where(drift_compat[_HYP_IS_DRIFT], 0.5, 1e-6)

        self.log_post += np.log(like)
        self.log_post -= float(np.max(self.log_post))

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        t = self.tick - 1
        q_k = addr_to_idx(ev.queried_address)
        w = np.exp(self.log_post - float(np.max(self.log_post)))
        w /= w.sum()
        preds = self.hyp_table[:, t, q_k]
        out = np.zeros(3, dtype=np.float64)
        for c in range(3):
            out[c] = float(w[preds == c].sum())
        out = np.maximum(out, 0.0)
        return (out / out.sum()).tolist()

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        for it in items:
            if it.source_handle not in self.handle_ledger:
                raise AssertionError(f"Unknown feedback handle: {it.source_handle}")
            src_t, exp_key = self.handle_ledger.pop(it.source_handle)
            if it.source_key != exp_key:
                raise AssertionError(f"Misassociated key: {it.source_key} != {exp_key}")
            s_k = addr_to_idx(it.source_key)
            true_v = int(it.true_value)
            # Authoritative feedback matches oracle truth identically across all families (even poison/noise!)
            matches = (self.hyp_table[:, src_t, s_k] == true_v)
            like = np.where(matches, 1.0 - 1e-8, 1e-8)
            self.log_post += np.log(like)
            self.log_post -= float(np.max(self.log_post))


# ---------------------------------------------------------------------------
# Gate 03 Ordinary Learned Baselines (<= 50k params, CPU-only PyTorch)
# ---------------------------------------------------------------------------
def _require_torch():
    os.environ["CUDA_VISIBLE_DEVICES"] = "-1"
    import torch
    import torch.nn as nn
    torch.set_num_threads(min(2, torch.get_num_threads()))
    return torch, nn


class StaticClassifierArm:
    """Offline fixed MLP over 32-dim E2-T current observation+query features (zero cross-step memory)."""

    def __init__(self, hidden_dim: int = 64, seed: int = 20261202) -> None:
        torch, nn = _require_torch()
        torch.manual_seed(seed)
        self.name = f"StaticClassifier_seed{seed}"
        self.seed = seed
        self.hidden_dim = hidden_dim
        self.feature_dim = 32
        self.weights_frozen = True
        self.model = nn.Sequential(
            nn.Linear(32, hidden_dim),
            nn.ReLU(),
            nn.Linear(hidden_dim, hidden_dim),
            nn.ReLU(),
            nn.Linear(hidden_dim, 3),
        )
        self.param_count = sum(p.numel() for p in self.model.parameters())
        assert self.param_count <= 50000

    def reset(self) -> None:
        self.model.eval()

    def observe(self, ev: E2TPublicEvent) -> None:
        pass

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        torch, _ = _require_torch()
        x = torch.from_numpy(encode_e2t_event(ev)).unsqueeze(0)
        with torch.no_grad():
            logits = self.model(x)
            probs = torch.softmax(logits, dim=-1).squeeze(0).numpy().astype(np.float64)
        return (probs / probs.sum()).tolist()

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        pass


class B6OnlineReadoutArm:
    """
    Shared frozen E2-T feature encoder + fast per-episode online SGD linear readout matrix (3 x D_fast)
    updated strictly at `due_step` using the stored FIFO feature vector from `source_handle` emission.
    `D_fast` combines the learned encoder representation with explicit per-key bias slots (8) so online
    SGD can bind individual keys smoothly without forgetting unrelated addresses.
    """

    def __init__(self, enc_dim: int = 64, lr: float = 0.2, l2: float = 1e-4, seed: int = 20261202) -> None:
        torch, nn = _require_torch()
        torch.manual_seed(seed)
        self.name = f"B6_OnlineReadout_lr{lr}_l2{l2}_seed{seed}"
        self.seed = seed
        self.enc_dim = int(enc_dim)
        self.lr = float(lr)
        self.l2 = float(l2)
        self.feature_dim = enc_dim + 8
        self.weights_frozen = True
        # Matches StaticClassifier trunk (32 -> 64 -> 64); last linear layer weights initialize enc slice of fast_w
        self.model = nn.Sequential(
            nn.Linear(32, 64),
            nn.ReLU(),
            nn.Linear(64, enc_dim),
            nn.ReLU(),
        )
        self.param_count = sum(p.numel() for p in self.model.parameters()) + 3 * self.feature_dim
        assert self.param_count <= 50000
        self.init_w = np.zeros((3, self.feature_dim), dtype=np.float64)
        self.init_b = np.zeros(3, dtype=np.float64)
        self.fast_w = np.zeros((3, self.feature_dim), dtype=np.float64)
        self.fast_b = np.zeros(3, dtype=np.float64)
        self.handle_ledger: Dict[str, Tuple[np.ndarray, Tuple[int, int, int]]] = {}
        self.tick = 0

    def load_shared_static_weights(self, static_arm: "StaticClassifierArm") -> None:
        torch, _ = _require_torch()
        src_sd = static_arm.model.state_dict()
        enc_sd = {k: v.clone() for k, v in src_sd.items() if not k.startswith("4.")}
        self.model.load_state_dict(enc_sd)
        w4 = src_sd["4.weight"].detach().cpu().numpy().astype(np.float64)
        b4 = src_sd["4.bias"].detach().cpu().numpy().astype(np.float64)
        self.init_w.fill(0.0)
        self.init_w[:, : self.enc_dim] = w4
        self.init_b = b4.copy()
        self.reset()

    def reset(self) -> None:
        self.model.eval()
        self.fast_w = self.init_w.copy()
        self.fast_b = self.init_b.copy()
        self.handle_ledger.clear()
        self.tick = 0

    def _build_fast_feat(self, ev: E2TPublicEvent) -> np.ndarray:
        torch, _ = _require_torch()
        x_np = encode_e2t_event(ev)
        with torch.no_grad():
            enc = self.model(torch.from_numpy(x_np).unsqueeze(0)).squeeze(0).numpy().astype(np.float64)
        key_oh = np.zeros(8, dtype=np.float64)
        key_oh[addr_to_idx(ev.queried_address)] = 1.0
        return np.concatenate([enc, key_oh])

    def observe(self, ev: E2TPublicEvent) -> None:
        self.tick += 1
        phi = self._build_fast_feat(ev)
        self.handle_ledger[ev.event_handle] = (phi, ev.queried_address)

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        # Retrieve latest computed fast features (last handle stored in observe)
        phi, _ = self.handle_ledger[ev.event_handle]
        logits = self.fast_w @ phi + self.fast_b
        logits -= np.max(logits)
        e = np.exp(logits)
        return (e / e.sum()).tolist()

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        for it in items:
            if it.source_handle not in self.handle_ledger:
                raise AssertionError(f"Unknown feedback handle: {it.source_handle}")
            phi, exp_key = self.handle_ledger.pop(it.source_handle)
            if it.source_key != exp_key:
                raise AssertionError(f"Misassociated key: {it.source_key} != {exp_key}")
            # Cross-entropy SGD gradient on stored source-step representation phi
            logits = self.fast_w @ phi + self.fast_b
            logits -= np.max(logits)
            p = np.exp(logits)
            p /= p.sum()
            target = np.zeros(3, dtype=np.float64)
            target[int(it.true_value)] = 1.0
            grad = p - target  # [3]
            self.fast_w -= self.lr * (np.outer(grad, phi) + self.l2 * self.fast_w)
            self.fast_b -= self.lr * grad


class B7GRUNet:
    """
    PyTorch module helper wrapping chronological dual-phase GRU:
      step obs/qry transition -> head predict -> step feedback transition(s).
    """

    def __init__(self, hidden_dim: int = 32, seed: int = 20261202) -> None:
        torch, nn = _require_torch()
        torch.manual_seed(seed)
        self.torch = torch
        self.hidden_dim = hidden_dim

        class _Module(nn.Module):
            def __init__(self, w: int) -> None:
                super().__init__()
                self.gru_obs = nn.GRUCell(32, w)
                self.gru_fb = nn.GRUCell(20, w)
                self.head = nn.Linear(w + 32, 3)

            def obs_step(self, x_obs, h):
                return self.gru_obs(x_obs, h)

            def pred_logits(self, x_obs, h):
                return self.head(torch.cat([h, x_obs], dim=-1))

            def fb_step(self, x_fb, h):
                return self.gru_fb(x_fb, h)

        self.module = _Module(hidden_dim)
        self.param_count = sum(p.numel() for p in self.module.parameters())
        assert self.param_count <= 50000, f"Exceeded 50k param limit: {self.param_count}"


def encode_feedback_vec(src_key: Tuple[int, int, int], true_val: int, age: int) -> np.ndarray:
    """20-dim feedback encoding: [fb_present(1), src_key_oh(8), true_val_oh(3), age_bucket_oh(8)]."""
    v = np.zeros(20, dtype=np.float32)
    v[0] = 1.0
    v[1 + addr_to_idx(src_key)] = 1.0
    v[9 + int(true_val)] = 1.0
    b = 0 if age == 0 else min(7, 1 + (age - 1) // 2)
    v[12 + b] = 1.0
    return v


class B7GRUArm:
    """Online evaluation wrapper for B7_GRU_W32 / B7_GRU_W64 (weights 100% frozen at eval)."""

    def __init__(self, hidden_dim: int = 32, seed: int = 20261202) -> None:
        self.hidden_dim = int(hidden_dim)
        self.seed = int(seed)
        self.name = f"B7_GRU_W{hidden_dim}_seed{seed}"
        self.net = B7GRUNet(hidden_dim=hidden_dim, seed=seed)
        self.model = self.net.module
        self.param_count = self.net.param_count
        self.weights_frozen = True
        self.h_state = None
        self.tick = 0
        self.handle_ledger: Dict[str, Tuple[int, Tuple[int, int, int]]] = {}
        self.fifo: Optional[np.ndarray] = None

    def reset(self) -> None:
        torch, _ = _require_torch()
        self.model.eval()
        self.h_state = torch.zeros(1, self.hidden_dim, dtype=torch.float32)
        self.tick = 0
        self.handle_ledger.clear()
        self.fifo = None

    def observe(self, ev: E2TPublicEvent) -> None:
        torch, _ = _require_torch()
        self.tick += 1
        self.handle_ledger[ev.event_handle] = (self.tick, ev.queried_address)
        x_np = encode_e2t_event(ev)
        self.fifo = x_np
        with torch.no_grad():
            self.h_state = self.model.obs_step(torch.from_numpy(x_np).unsqueeze(0), self.h_state)

    def predict(self, ev: E2TPublicEvent) -> List[float]:
        torch, _ = _require_torch()
        x_np = self.fifo if self.fifo is not None else encode_e2t_event(ev)
        with torch.no_grad():
            logits = self.model.pred_logits(torch.from_numpy(x_np).unsqueeze(0), self.h_state)
            probs = torch.softmax(logits, dim=-1).squeeze(0).numpy().astype(np.float64)
        return (probs / probs.sum()).tolist()

    def on_feedback(self, items: Sequence[FeedbackItem]) -> None:
        torch, _ = _require_torch()
        with torch.no_grad():
            for it in items:
                if it.source_handle not in self.handle_ledger:
                    raise AssertionError(f"Unknown feedback handle: {it.source_handle}")
                src_tick, exp_key = self.handle_ledger.pop(it.source_handle)
                if it.source_key != exp_key:
                    raise AssertionError(f"Misassociated key: {it.source_key} != {exp_key}")
                age = max(0, self.tick - src_tick)
                fb_np = encode_feedback_vec(it.source_key, it.true_value, age)
                self.h_state = self.model.fb_step(torch.from_numpy(fb_np).unsqueeze(0), self.h_state)
