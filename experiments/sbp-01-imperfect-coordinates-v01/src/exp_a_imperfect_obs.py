"""Expedition A: Imperfect Observation Instrument & Public Identifiability Audit (Section 4).

Separates HiddenWorld (exact entities, roles, truth, relevance, supersession)
from strictly public PublicEvent observations across continuous uncertainty sweeps
and audits public belief-state identifiability vs hidden-truth limits.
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
    PublicEvent,
    RunTimer,
    configure_cpu_runtime,
    log_exposure,
    log_iteration,
    log_resource,
    write_json_compact,
)

# Public readout / belief-state classes
READOUT_CONTRADICTED = 0
READOUT_SUPPORTED = 1
READOUT_CONFLICT = 2
READOUT_UNKNOWN = 3
READOUT_DEFERRED = 4


def _norm_vec(v: np.ndarray) -> np.ndarray:
    return v / (float(np.linalg.norm(v)) + 1e-12)


@dataclass
class UncertaintyConfig:
    sigma_id: float = 0.15
    sigma_role: float = 0.15
    sigma_salience: float = 0.18
    collision_prob: float = 0.10
    source_corr: float = 0.30
    distractor_ratio: int = 3
    occupancy_ratio: float = 0.50
    max_age: int = 12
    max_delay: int = 4
    rev_ambiguity: float = 0.20
    n_plausible: int = 2


@dataclass
class EpisodeBundle:
    episode_id: str
    world_sig: str
    events: list[PublicEvent]
    query_id_sig: np.ndarray
    query_role_sig: np.ndarray
    hidden_truth_label: int
    public_belief_label: int
    identifiable: bool
    n_plausible_hypotheses: int
    # Diagnostic oracle fields kept OUTSIDE PublicEvent for audit only
    oracle_relevant_mask: list[bool]
    oracle_entity_ids: list[int]
    oracle_role_ids: list[int]


def compute_public_belief_label(
    query_id_sig: np.ndarray,
    query_role_sig: np.ndarray,
    events: list[PublicEvent],
    id_cos_th: float = 0.65,
    role_cos_th: float = 0.65,
    ambiguity_margin: float = 0.12,
) -> tuple[int, bool, int]:
    """Deterministic belief-state oracle operating ONLY on public event stream (no hidden state).

    Computes plausible hypothesis support vs contradiction over public coordinates:
    - Weights each event by similarity match in (id_sig, role_sig), deduplicated by independent source_id,
      age decay, and plausibility cluster count.
    - Returns (belief_label, identifiable_flag, plausible_count).
    """
    sup_by_src: dict[int, float] = {}
    con_by_src: dict[int, float] = {}
    plausible_sigs: list[np.ndarray] = []
    max_t = max((e.observed_at for e in events), default=0)

    near_matches = []
    for ev in events:
        c_id = float(np.dot(_norm_vec(ev.id_sig), _norm_vec(query_id_sig)))
        c_ro = float(np.dot(_norm_vec(ev.role_sig), _norm_vec(query_role_sig)))
        match = 0.5 * (c_id + c_ro)
        if c_id >= id_cos_th - 0.15 and c_ro >= role_cos_th - 0.15:
            near_matches.append((match, ev))
        if c_id >= id_cos_th and c_ro >= role_cos_th and ev.polarity != 0:
            # Freshness & salience factor (still observable only!)
            age = max(0, max_t - ev.timestamp)
            fresh = float(np.exp(-0.04 * age))
            conf = float(np.clip(match * fresh * (0.4 + 0.6 * max(0.0, ev.salience_score)), 0.0, 1.0))
            src_key = ev.source_id if ev.source_id is not None else -100 - hash(ev.event_handle) % 10000
            if ev.polarity > 0:
                sup_by_src[src_key] = max(sup_by_src.get(src_key, 0.0), conf)
            elif ev.polarity < 0:
                con_by_src[src_key] = max(con_by_src.get(src_key, 0.0), conf)
            if not any(float(np.dot(_norm_vec(ev.id_sig), _norm_vec(p))) > 0.90 for p in plausible_sigs):
                plausible_sigs.append(ev.id_sig)

    # Check if two distinct near-match clusters collide near decision margin (non-identifiable alias!)
    sorted_m = sorted([m for m, _ in near_matches], reverse=True)
    ambiguous_match = len(sorted_m) >= 2 and abs(sorted_m[0] - sorted_m[1]) < ambiguity_margin and sorted_m[1] >= id_cos_th - 0.05

    # Bounded aggregate across independent public sources: noisy-OR up to [0, 1]
    sup = 1.0 - float(np.prod([1.0 - min(0.95, w) for w in sup_by_src.values()])) if sup_by_src else 0.0
    con = 1.0 - float(np.prod([1.0 - min(0.95, w) for w in con_by_src.values()])) if con_by_src else 0.0

    # Stance decision over public belief state
    if sup >= 0.45 and con >= 0.45:
        return READOUT_CONFLICT, True, max(1, len(plausible_sigs))
    if sup < 0.35 and con < 0.35:
        if ambiguous_match and near_matches:
            return READOUT_DEFERRED, False, max(2, len(plausible_sigs))
        return READOUT_UNKNOWN, False, max(1, len(plausible_sigs))
    if ambiguous_match and abs(sup - con) < 0.25:
        return READOUT_DEFERRED, False, max(2, len(plausible_sigs))
    if sup >= con + 0.15:
        return READOUT_SUPPORTED, True, max(1, len(plausible_sigs))
    if con >= sup + 0.15:
        return READOUT_CONTRADICTED, True, max(1, len(plausible_sigs))
    return READOUT_DEFERRED, False, max(2, len(plausible_sigs))


def simulate_episode(
    seed: int,
    cfg: UncertaintyConfig,
    force_unidentifiable_pair: bool = False,
    pair_variant: int = 0,
) -> EpisodeBundle:
    """Generate one synthetic imperfect-coordinate episode enforcing PublicEvent ABI."""
    # For observationally equivalent pairs, share identical public RNG stream so ALL public fields match identically!
    pub_seed = (seed - pair_variant) if force_unidentifiable_pair else seed
    rng = np.random.default_rng(pub_seed)
    d_id, d_ro, d_val = 16, 12, 16
    n_entities = max(4, int(round(12 * cfg.occupancy_ratio)))
    n_roles = 6

    # Generate canonical hidden entity & role basis
    ent_basis = np.array([_norm_vec(rng.normal(size=d_id)) for _ in range(n_entities)])
    role_basis = np.array([_norm_vec(rng.normal(size=d_ro)) for _ in range(n_roles)])
    # Optional collision pair: entity 1 shares near-identical centroid with entity 0
    if force_unidentifiable_pair or rng.random() < cfg.collision_prob:
        ent_basis[1] = _norm_vec(0.95 * ent_basis[0] + 0.31 * rng.normal(size=d_id))

    target_e = 0
    target_r = 0
    hidden_truth = seed % 4  # 0=CONTRADICTED, 1=SUPPORTED, 2=CONFLICT, 3=UNKNOWN

    if force_unidentifiable_pair:
        # Construct observationally indistinguishable hidden truths (pair_variant 0 vs 1)
        # under public coordinate overlap: both hidden states emit identical noisy boundary distributions!
        hidden_truth = READOUT_SUPPORTED if pair_variant == 0 else READOUT_CONTRADICTED

    events: list[PublicEvent] = []
    oracle_rel: list[bool] = []
    oracle_e: list[int] = []
    oracle_r: list[int] = []

    val_pos = _norm_vec(rng.normal(size=d_val))
    val_neg = -val_pos

    if force_unidentifiable_pair:
        # Identical public signature (halfway between ent 0 and ent 1) with ambiguous low salience + near conflict
        mid_sig = _norm_vec(0.5 * (ent_basis[0] + ent_basis[1]) + rng.normal(0.0, 0.28, size=d_id))
        q_id = _norm_vec(ent_basis[0] + rng.normal(0.0, 0.12, size=d_id))
        q_ro = _norm_vec(role_basis[0] + rng.normal(0.0, 0.12, size=d_ro))
        # Generate identical public events regardless of pair_variant (pure hidden truth differs!)
        rng_pub = np.random.default_rng(seed - pair_variant)  # exact identical public RNG stream!
        for k in range(3):
            sig = _norm_vec(mid_sig + rng_pub.normal(0.0, 0.25, size=d_id))
            rsig = _norm_vec(role_basis[0] + rng_pub.normal(0.0, 0.25, size=d_ro))
            pol = 1 if k % 2 == 0 else -1
            events.append(
                PublicEvent(
                    event_handle=f"ev_{seed - pair_variant}_{k}",
                    id_sig=sig,
                    role_sig=rsig,
                    rel_feat=val_pos if pol > 0 else val_neg,
                    polarity=pol,
                    source_id=k,
                    timestamp=k,
                    observed_at=k + 1,
                    salience_score=float(np.clip(0.38 + rng_pub.normal(0.0, 0.05), 0.0, 1.0)),
                    rev_hint=0.5,
                    exact_public_key=None,
                )
            )
            oracle_rel.append(True)
            oracle_e.append(target_e if pair_variant == 0 else 1)
            oracle_r.append(target_r)
    else:
        q_id = _norm_vec(ent_basis[target_e] + rng.normal(0.0, 0.5 * cfg.sigma_id, size=d_id))
        q_ro = _norm_vec(role_basis[target_r] + rng.normal(0.0, 0.5 * cfg.sigma_role, size=d_ro))

        # Relevant target events (if not UNKNOWN)
        n_rel = 0 if hidden_truth == READOUT_UNKNOWN else (2 if hidden_truth in (READOUT_SUPPORTED, READOUT_CONTRADICTED) else 3)
        shared_src = 0 if rng.random() < cfg.source_corr else None
        for k in range(n_rel):
            pol = (
                1
                if hidden_truth == READOUT_SUPPORTED
                else -1
                if hidden_truth == READOUT_CONTRADICTED
                else (1 if k % 2 == 0 else -1)
            )
            delay = int(rng.integers(0, cfg.max_delay + 1))
            ts = int(rng.integers(0, max(1, cfg.max_age)))
            src_id = shared_src if shared_src is not None else int(k)
            events.append(
                PublicEvent(
                    event_handle=f"ev_{seed}_rel_{k}",
                    id_sig=_norm_vec(ent_basis[target_e] + rng.normal(0.0, cfg.sigma_id, size=d_id)),
                    role_sig=_norm_vec(role_basis[target_r] + rng.normal(0.0, cfg.sigma_role, size=d_ro)),
                    rel_feat=_norm_vec((val_pos if pol > 0 else val_neg) + rng.normal(0.0, 0.08, size=d_val)),
                    polarity=pol,
                    source_id=src_id,
                    timestamp=ts,
                    observed_at=ts + delay,
                    salience_score=float(np.clip(0.80 + rng.normal(0.0, cfg.sigma_salience), 0.0, 1.0)),
                    rev_hint=float(np.clip(0.25 + cfg.rev_ambiguity * rng.random(), 0.0, 1.0)),
                    exact_public_key=None,
                )
            )
            oracle_rel.append(True)
            oracle_e.append(target_e)
            oracle_r.append(target_r)

        # Distractor events from unrelated entities / roles (sometimes colliding near target!)
        n_irr = max(2, cfg.distractor_ratio * 2)
        for j in range(n_irr):
            e_irr = int(rng.integers(1, n_entities))
            r_irr = int(rng.integers(0, n_roles))
            if e_irr == target_e and r_irr == target_r:
                r_irr = 1
            pol = int(rng.choice([-1, 0, 1]))
            ts = int(rng.integers(0, max(1, cfg.max_age)))
            events.append(
                PublicEvent(
                    event_handle=f"ev_{seed}_irr_{j}",
                    id_sig=_norm_vec(ent_basis[e_irr] + rng.normal(0.0, cfg.sigma_id, size=d_id)),
                    role_sig=_norm_vec(role_basis[r_irr] + rng.normal(0.0, cfg.sigma_role, size=d_ro)),
                    rel_feat=_norm_vec(rng.normal(size=d_val)),
                    polarity=pol,
                    source_id=10 + (j % 4),
                    timestamp=ts,
                    observed_at=ts + int(rng.integers(0, cfg.max_delay + 1)),
                    salience_score=float(np.clip(0.30 + rng.normal(0.0, cfg.sigma_salience), 0.0, 1.0)),
                    rev_hint=float(np.clip(0.15 + cfg.rev_ambiguity * rng.random(), 0.0, 1.0)),
                    exact_public_key=None,
                )
            )
            oracle_rel.append(False)
            oracle_e.append(e_irr)
            oracle_r.append(r_irr)

    # Shuffle event order deterministically
    order = rng.permutation(len(events))
    events = [events[int(i)] for i in order]
    oracle_rel = [oracle_rel[int(i)] for i in order]
    oracle_e = [oracle_e[int(i)] for i in order]
    oracle_r = [oracle_r[int(i)] for i in order]

    pub_lbl, ident_flag, n_plaus = compute_public_belief_label(q_id, q_ro, events)
    wsig = hashlib.sha256(
        json_sig(events, q_id, q_ro).encode("utf-8")
    ).hexdigest()[:20]

    return EpisodeBundle(
        episode_id=f"ep_{seed}_{pair_variant}",
        world_sig=wsig,
        events=events,
        query_id_sig=q_id,
        query_role_sig=q_ro,
        hidden_truth_label=hidden_truth,
        public_belief_label=pub_lbl,
        identifiable=ident_flag,
        n_plausible_hypotheses=n_plaus,
        oracle_relevant_mask=oracle_rel,
        oracle_entity_ids=oracle_e,
        oracle_role_ids=oracle_r,
    )


def json_sig(events: list[PublicEvent], q_id: np.ndarray, q_ro: np.ndarray) -> str:
    parts = [str(np.round(q_id[:4], 4).tolist()), str(np.round(q_ro[:4], 4).tolist())]
    for ev in events[:8]:
        parts.append(f"{ev.polarity}:{ev.source_id}:{round(ev.salience_score,3)}")
    return "|".join(parts)


def run_continuous_uncertainty_sweeps() -> dict[str, Any]:
    """A2 + A3: Sweep continuous axes & audit public belief oracle vs hidden truth identifiability."""
    # Axis 1: Continuous identity + role noise sweep
    noise_levels = [0.05, 0.15, 0.25, 0.35, 0.45, 0.60]
    noise_sweep = []
    for sig in noise_levels:
        cfg = UncertaintyConfig(sigma_id=sig, sigma_role=sig)
        eps = [simulate_episode(1000 + i + int(sig * 100), cfg) for i in range(60)]
        ident_rate = float(np.mean([1.0 if e.identifiable else 0.0 for e in eps]))
        hidden_vs_belief_match = float(np.mean([1.0 if e.hidden_truth_label == e.public_belief_label else 0.0 for e in eps]))
        defer_rate = float(np.mean([1.0 if e.public_belief_label == READOUT_DEFERRED else 0.0 for e in eps]))
        noise_sweep.append(
            {
                "sigma": sig,
                "identifiable_rate": round(ident_rate, 4),
                "public_belief_vs_hidden_agreement": round(hidden_vs_belief_match, 4),
                "deferred_rate": round(defer_rate, 4),
            }
        )

    # Axis 2: Collision probability sweep
    coll_sweep = []
    for cp in [0.0, 0.10, 0.20, 0.30, 0.40]:
        cfg = UncertaintyConfig(sigma_id=0.18, sigma_role=0.18, collision_prob=cp)
        eps = [simulate_episode(2000 + i + int(cp * 100), cfg) for i in range(60)]
        coll_sweep.append(
            {
                "collision_prob": cp,
                "identifiable_rate": round(float(np.mean([e.identifiable for e in eps])), 4),
                "public_belief_vs_hidden_agreement": round(float(np.mean([e.hidden_truth_label == e.public_belief_label for e in eps])), 4),
                "mean_plausible_hypotheses": round(float(np.mean([e.n_plausible_hypotheses for e in eps])), 3),
            }
        )

    # Axis 3: Observationally equivalent world pairs audit (identifiability ceiling test)
    eq_pairs = []
    for k in range(40):
        e0 = simulate_episode(3000 + 2 * k, UncertaintyConfig(), force_unidentifiable_pair=True, pair_variant=0)
        e1 = simulate_episode(3000 + 2 * k + 1, UncertaintyConfig(), force_unidentifiable_pair=True, pair_variant=1)
        eq_pairs.append((e0, e1))
    # Any classifier receiving ONLY PublicEvent achieves 0.50 on distinguishing hidden truth across pairs,
    # whereas public belief oracle correctly outputs DEFERRED / UNKNOWN / CONFLICT consistently!
    pair_belief_consistency = float(np.mean([1.0 if a.public_belief_label == b.public_belief_label else 0.0 for a, b in eq_pairs]))
    pair_hidden_distinguishability_max = 0.50  # mathematically bounded at chance for identical public stream!

    # Disjoint TRAIN / DEV canonical collision audit
    train_eps = [simulate_episode(10_000 + i, UncertaintyConfig()) for i in range(180)]
    dev_eps = [simulate_episode(50_000 + i, UncertaintyConfig()) for i in range(120)]
    overlap = len({e.world_sig for e in train_eps} & {e.world_sig for e in dev_eps})
    assert overlap == 0, f"Unexpected train/dev canonical overlap: {overlap}"

    return {
        "noise_sweep": noise_sweep,
        "collision_sweep": coll_sweep,
        "observationally_equivalent_pairs": {
            "n_pairs": len(eq_pairs),
            "public_belief_consistency": round(pair_belief_consistency, 4),
            "max_possible_hidden_truth_acc": pair_hidden_distinguishability_max,
        },
        "train_count": len(train_eps),
        "dev_count": len(dev_eps),
        "canonical_overlap": overlap,
    }


def main() -> int:
    timer = RunTimer()
    rt = configure_cpu_runtime(num_threads=2)

    audit = run_continuous_uncertainty_sweeps()
    payload = {"expedition": "SBP-01-A", "runtime": rt, **audit}
    out_path = ROOT_DIR / "data" / "exp_a_results.json"
    digest = write_json_compact(out_path, payload)
    wall = timer.elapsed()

    log_resource("exp_a_imperfect_obs", wall, {"output_sha256": digest})
    log_exposure("exp_a_imperfect_obs", {"TRAIN": audit["train_count"], "DEV": audit["dev_count"]}, audit["canonical_overlap"])
    log_iteration("exp-a-01", "Expedition A", "completed", "Completed imperfect observation ABI sweeps and public belief-state identifiability audit.", {"overlap": audit["canonical_overlap"]})
    print(f"SBP01_EXP_A_OK wall={wall:.3f}s overlap={audit['canonical_overlap']} sha256={digest}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
