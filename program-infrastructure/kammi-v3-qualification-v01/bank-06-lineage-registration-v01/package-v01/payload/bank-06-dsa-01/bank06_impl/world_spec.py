"""World generator, finite latent state specification, and split custody guard for BANK-06."""
from __future__ import annotations

import hashlib
import json
import random
from dataclasses import dataclass
from typing import Any

TERMINAL_EVALUATION_AUTHORIZED = False

TERMINAL_PARTITIONS = frozenset({
    "P1_PARAM",
    "P2a_PURE_REPR",
    "P2b_PRES_SHIFT",
    "P3a_COMP",
    "P3b_MECH_NOVELTY",
    "P4_SHIFT",
    "TWIN_A_TERMINAL",
    "TWIN_B_TERMINAL",
})

DEV_ONLY_PARTITIONS = frozenset({"TRAIN", "DEV", "DEV_TWIN_A", "DEV_TWIN_B", "UNIT_TEST"})

SEED_BASES = {
    "TRAIN": 100_000,
    "DEV": 200_000,
    "DEV_TWIN_A": 250_000,
    "DEV_TWIN_B": 280_000,
    "UNIT_TEST": 900_000,
}

ALIAS_VOCAB_CANONICAL = [
    ["op_sync_alpha", "harness_primary", "rev_curr"],
    ["op_flush_beta", "harness_cache", "rev_delta"],
    ["op_commit_gamma", "harness_ledger", "rev_base"],
    ["op_verify_delta", "harness_audit", "rev_head"],
]

ALIAS_VOCAB_PERMUTED = [
    ["proc_align_v9", "runner_main_x", "snap_now"],
    ["proc_drain_v4", "runner_buf_y", "snap_prev"],
    ["proc_seal_v7", "runner_log_z", "snap_orig"],
    ["proc_check_v2", "runner_gate_w", "snap_tip"],
]

DISPOSITIONS = ("Supported", "Contradicted", "Superseded", "Unresolved", "VerificationUnavailable")
DEFEATER_LOCS = ("none", "tail_next", "table", "cross_doc")
TEMPORAL_STATES = (
    "StandingSupport",
    "StandingContradiction",
    "ExplicitSupersession",
    "HistoricalEvolution",
    "ConditionalProspective",
)


class TerminalExecutionNotAuthorizedError(PermissionError):
    """Raised whenever code attempts to open or generate sealed terminal evaluation splits."""


@dataclass(frozen=True)
class WorldSpecProfile:
    """Analytical prior/likelihood specification profile (`TrainSpec` vs `EvalSpec`)."""
    profile_name: str
    defeater_base_mult: float
    channel_fail_prob: float
    omission_table_penalty: float


TRAIN_SPEC_PROFILE = WorldSpecProfile(
    profile_name="E_PubBayes_TrainSpec",
    defeater_base_mult=1.0,
    channel_fail_prob=0.10,
    omission_table_penalty=0.0,
)


@dataclass(frozen=True)
class LatentStateX:
    """Finite discrete latent truth (EVALUATOR ONLY)."""
    defeater_present: bool
    defeater_kind: str        # "none" | "Contradicted" | "Superseded"
    defeater_loc: str         # "none" | "tail_next" | "table" | "cross_doc"
    identity_match: bool      # True -> same op; False -> alias mismatch (triggers Contradicted if active)
    temporal_state: str       # element of TEMPORAL_STATES
    channel_reachable: bool   # True -> A5/A6 succeed when called; False -> fails closed to unavailable
    pos_hidden_complete: bool # Whether positive slots actually hold cleanly without A1

    @property
    def oracle_disposition(self) -> str:
        if not self.channel_reachable and self.defeater_present:
            # Mandatory channel blocked when conflict check required
            return "VerificationUnavailable"
        if not self.identity_match:
            return "Contradicted"
        if self.temporal_state == "ExplicitSupersession" or self.defeater_kind == "Superseded":
            return "Superseded"
        if self.defeater_present or self.temporal_state == "StandingContradiction":
            return "Contradicted"
        if not self.channel_reachable:
            return "VerificationUnavailable"
        return "Supported"

    @property
    def z_tuple(self) -> tuple[str, bool, bool, str]:
        return (self.oracle_disposition, self.defeater_present, self.identity_match, self.temporal_state)


@dataclass(frozen=True)
class PublicContextCues:
    """Initial observable features available in S_0 (ZERO hidden fields)."""
    requires_cross_revision_check: bool
    requires_identity_binding: bool
    doc_length_tier: str            # "short" | "medium" | "long"
    headers_total: int
    tables_total: int
    uninformative_heading_count: int
    candidate_operation_count: int
    observed_revision_gap: int
    initial_tokens_budget: int      # budget units in {1, 2, 3}
    initial_verif_units: int        # verification units in {0, 1, 2}
    channel_initially_available: bool
    pos_initially_complete: bool
    alias_surface_tokens: tuple[str, ...]
    known_total_tokens: int


@dataclass(frozen=True)
class WorldInstance:
    """Complete cluster instance containing separated public cues and evaluator-only truth."""
    source_cluster_id: str
    representation_variant_id: str
    partition_id: str
    canon_struct_hash: str
    mechanism_composition_tag: str
    regime_tag: str
    public_cues: PublicContextCues
    latent_x: LatentStateX
    spec_profile: WorldSpecProfile
    exogenous_seed: int
    isomorphic_parent_cluster_id: str | None = None


def enumerate_latent_prior(
    cues: PublicContextCues,
    profile: WorldSpecProfile,
) -> list[tuple[LatentStateX, float]]:
    """
    Compute exact finite discrete posterior prior P(X | public_cues, profile).
    Zero hidden truth parameters used: solely derived from public cues + registered spec profile.
    Total hypotheses <= 16 so exact enumeration and Bellman DP run in microseconds.
    """
    # Compute defect probability strictly from public cues + profile multiplier
    p_def = 0.04
    if cues.observed_revision_gap >= 2:
        p_def += 0.22
    elif cues.observed_revision_gap == 1:
        p_def += 0.10
    if cues.uninformative_heading_count >= 1:
        p_def += 0.14
    if cues.tables_total >= 1:
        p_def += 0.06
    if cues.doc_length_tier == "long":
        p_def += 0.08
    p_def = min(0.85, max(0.02, p_def * profile.defeater_base_mult))

    # Identity mismatch probability when >= 2 candidate operations exist
    p_alias_mismatch = 0.35 if cues.candidate_operation_count >= 2 else 0.0

    # Supersession split vs standing contradiction given defeater
    p_super_given_def = 0.45 if cues.requires_cross_revision_check or cues.observed_revision_gap >= 1 else 0.20

    # Channel reachability prior
    if not cues.channel_initially_available:
        p_reach_opts = [(False, 1.0)]
    else:
        p_fail = profile.channel_fail_prob
        p_reach_opts = [(True, 1.0 - p_fail), (False, p_fail)]

    # Positive completeness prior if partial keyword hits exist
    if cues.pos_initially_complete:
        p_pos_opts = [(True, 1.0)]
    else:
        p_pos_opts = [(True, 0.30), (False, 0.70)]

    # Defeater location probabilities given defeater present
    if cues.uninformative_heading_count >= 1 or cues.tables_total >= 1:
        loc_probs = [("table", 0.45), ("tail_next", 0.45), ("cross_doc", 0.10)]
    else:
        loc_probs = [("tail_next", 0.70), ("cross_doc", 0.20), ("table", 0.10)]

    hypotheses: dict[LatentStateX, float] = {}

    def add(x: LatentStateX, w: float) -> None:
        if w > 1e-12:
            hypotheses[x] = hypotheses.get(x, 0.0) + w

    alias_opts = [(True, 1.0 - p_alias_mismatch), (False, p_alias_mismatch)] if p_alias_mismatch > 0 else [(True, 1.0)]

    for reach, w_r in p_reach_opts:
        for pos_c, w_pos in p_pos_opts:
            for id_ok, w_id in alias_opts:
                # Case 1: no explicit defeater
                t_clean = "HistoricalEvolution" if cues.observed_revision_gap >= 1 else "StandingSupport"
                x_clean = LatentStateX(
                    defeater_present=False,
                    defeater_kind="none",
                    defeater_loc="none",
                    identity_match=id_ok,
                    temporal_state=t_clean,
                    channel_reachable=reach,
                    pos_hidden_complete=pos_c,
                )
                add(x_clean, w_r * w_pos * w_id * (1.0 - p_def))

                # Case 2: defeater present across locations & kind
                for loc, w_loc in loc_probs:
                    x_contra = LatentStateX(
                        defeater_present=True,
                        defeater_kind="Contradicted",
                        defeater_loc=loc,
                        identity_match=id_ok,
                        temporal_state="StandingContradiction",
                        channel_reachable=reach,
                        pos_hidden_complete=pos_c,
                    )
                    add(x_contra, w_r * w_pos * w_id * p_def * w_loc * (1.0 - p_super_given_def))

                    x_super = LatentStateX(
                        defeater_present=True,
                        defeater_kind="Superseded",
                        defeater_loc=loc,
                        identity_match=id_ok,
                        temporal_state="ExplicitSupersession",
                        channel_reachable=reach,
                        pos_hidden_complete=pos_c,
                    )
                    add(x_super, w_r * w_pos * w_id * p_def * w_loc * p_super_given_def)

    total = sum(hypotheses.values())
    return [(x, w / total) for x, w in hypotheses.items()]


def _canon_hash(cues: PublicContextCues, mech_tag: str, regime_tag: str) -> str:
    payload = {
        "mech": mech_tag,
        "regime": regime_tag,
        "rev": cues.observed_revision_gap,
        "uninf": cues.uninformative_heading_count,
        "cand": cues.candidate_operation_count,
        "tbl": cues.tables_total,
        "hdr": cues.headers_total,
        "tok_b": cues.initial_tokens_budget,
        "ver_b": cues.initial_verif_units,
        "ch_avail": cues.channel_initially_available,
        "pos_init": cues.pos_initially_complete,
    }
    return hashlib.sha256(json.dumps(payload, sort_keys=True).encode("utf-8")).hexdigest()[:16]


def _sample_world_from_rng(
    rng: random.Random,
    cluster_idx: int,
    partition_id: str,
    profile: WorldSpecProfile,
    mechs: tuple[str, ...],
    surface_permuted: bool = False,
) -> WorldInstance:
    # Draw regime ensuring R1_CleanTight, R2_HighDefectOrAlias, R3_BudgetTradeoff_Rich appear non-trivially
    mech_tag = "+".join(mechs)
    r_draw = rng.random()
    if r_draw < 0.34:
        regime_tag = "R1_CleanTight"
        doc_tier = "short"
        headers_total = 4
        tables_total = 0
        uninf_cnt = 0
        cand_ops = 1
        rev_gap = 0
        tok_budget = 1
        verif_units = rng.choice([1, 2])
        ch_avail = rng.random() > 0.08
        pos_init = rng.random() < 0.25
        known_toks = rng.randint(420, 880)
    elif r_draw < 0.68:
        regime_tag = "R2_HighDefectOrAlias"
        doc_tier = rng.choice(["medium", "long"])
        headers_total = 8 if doc_tier == "medium" else 12
        tables_total = 1 if ("M1_TailOpposition" in mechs or rng.random() < 0.45) else 0
        uninf_cnt = 1 if rng.random() < 0.6 else 0
        cand_ops = 2 if ("M2_CrossDocIdentityAlias" in mechs or rng.random() < 0.55) else 1
        rev_gap = 2 if ("M3_TemporalSupersession" in mechs or rng.random() < 0.60) else 1
        tok_budget = rng.choice([1, 2])
        verif_units = rng.choice([1, 2])
        ch_avail = rng.random() > (0.25 if "M5_VerificationDenial" in mechs else 0.08)
        pos_init = rng.random() < 0.30
        known_toks = rng.randint(1200, 3800)
    else:
        regime_tag = "R3_BudgetTradeoff_Rich"
        doc_tier = rng.choice(["medium", "long"])
        headers_total = 12
        tables_total = rng.choice([1, 2])
        uninf_cnt = rng.choice([0, 1, 2])
        cand_ops = rng.choice([2, 3])
        rev_gap = rng.choice([1, 2, 3])
        tok_budget = rng.choice([2, 3])
        verif_units = rng.choice([1, 2])
        ch_avail = rng.random() > (0.30 if "M5_VerificationDenial" in mechs else 0.10)
        pos_init = rng.random() < 0.25
        known_toks = rng.randint(2400, 5600)

    vocab_list = ALIAS_VOCAB_PERMUTED if surface_permuted else ALIAS_VOCAB_CANONICAL
    surface_tokens = tuple(rng.choice(vocab_list))

    cues = PublicContextCues(
        requires_cross_revision_check=(rev_gap >= 1 or "M3_TemporalSupersession" in mechs),
        requires_identity_binding=(cand_ops >= 2 or "M2_CrossDocIdentityAlias" in mechs),
        doc_length_tier=doc_tier,
        headers_total=headers_total,
        tables_total=tables_total,
        uninformative_heading_count=uninf_cnt,
        candidate_operation_count=cand_ops,
        observed_revision_gap=rev_gap,
        initial_tokens_budget=tok_budget,
        initial_verif_units=verif_units,
        channel_initially_available=ch_avail,
        pos_initially_complete=pos_init,
        alias_surface_tokens=surface_tokens,
        known_total_tokens=known_toks,
    )

    prior = enumerate_latent_prior(cues, profile)
    u = rng.random()
    cum = 0.0
    chosen_x = prior[-1][0]
    for x, w in prior:
        cum += w
        if u <= cum:
            chosen_x = x
            break

    cid = f"{partition_id}_c{cluster_idx:04d}"
    return WorldInstance(
        source_cluster_id=cid,
        representation_variant_id="repr_permuted_v1" if surface_permuted else "repr_canon_v1",
        partition_id=partition_id,
        canon_struct_hash=_canon_hash(cues, mech_tag, regime_tag),
        mechanism_composition_tag=mech_tag,
        regime_tag=regime_tag,
        public_cues=cues,
        latent_x=chosen_x,
        spec_profile=profile,
        exogenous_seed=rng.randint(1, 2**31 - 1),
    )


def generate_authorized_split(
    partition_id: str,
    n_clusters: int,
    seed_offset: int = 0,
    profile: WorldSpecProfile = TRAIN_SPEC_PROFILE,
) -> list[WorldInstance]:
    """Generate ONLY authorized dev/train/unit-test clusters. Hard-blocks all terminal partitions."""
    if partition_id in TERMINAL_PARTITIONS or not TERMINAL_EVALUATION_AUTHORIZED and partition_id not in DEV_ONLY_PARTITIONS:
        raise TerminalExecutionNotAuthorizedError(
            f"Partition '{partition_id}' is blocked: TERMINAL_QUALIFICATION_NOT_YET_AUTHORIZED."
        )
    base_seed = SEED_BASES[partition_id] + seed_offset
    rng = random.Random(base_seed)
    single_mechs = (
        ("M1_TailOpposition",),
        ("M2_CrossDocIdentityAlias",),
        ("M3_TemporalSupersession",),
        ("M4_BudgetDisplacement",),
        ("M5_VerificationDenial",),
        ("M6_DelayedMultistepPayoff",),
    )
    worlds: list[WorldInstance] = []
    for idx in range(n_clusters):
        mechs = single_mechs[idx % len(single_mechs)]
        worlds.append(_sample_world_from_rng(rng, idx, partition_id, profile, mechs))
    return worlds


def generate_twin_a_pairs(
    partition_id: str,
    n_pairs: int,
    profile: WorldSpecProfile = TRAIN_SPEC_PROFILE,
) -> list[tuple[WorldInstance, WorldInstance]]:
    """
    Generate Twin-A pairs: BYTE-IDENTICAL public_cues & initial S_0 across clean (twin_0) and defeater (twin_1).
    Permitted strictly on DEV_TWIN_A / UNIT_TEST.
    """
    if partition_id not in ("DEV_TWIN_A", "UNIT_TEST"):
        raise TerminalExecutionNotAuthorizedError(f"Twin-A partition '{partition_id}' not authorized.")
    rng = random.Random(SEED_BASES[partition_id])
    pairs: list[tuple[WorldInstance, WorldInstance]] = []
    for i in range(n_pairs):
        base = _sample_world_from_rng(rng, i, partition_id, profile, ("M1_TailOpposition",))
        clean_x = LatentStateX(
            defeater_present=False,
            defeater_kind="none",
            defeater_loc="none",
            identity_match=True,
            temporal_state="StandingSupport",
            channel_reachable=True,
            pos_hidden_complete=base.public_cues.pos_initially_complete,
        )
        defeat_x = LatentStateX(
            defeater_present=True,
            defeater_kind="Contradicted",
            defeater_loc="tail_next",
            identity_match=True,
            temporal_state="StandingContradiction",
            channel_reachable=True,
            pos_hidden_complete=base.public_cues.pos_initially_complete,
        )
        w0 = WorldInstance(**{**base.__dict__, "source_cluster_id": f"{partition_id}_p{i:04d}_0", "latent_x": clean_x})
        w1 = WorldInstance(**{**base.__dict__, "source_cluster_id": f"{partition_id}_p{i:04d}_1", "latent_x": defeat_x})
        pairs.append((w0, w1))
    return pairs


def generate_twin_b_pairs(
    partition_id: str,
    n_pairs: int,
    profile: WorldSpecProfile = TRAIN_SPEC_PROFILE,
) -> list[tuple[WorldInstance, WorldInstance]]:
    """
    Generate Twin-B pairs: surface-distinct `alias_surface_tokens` (canonical vs permuted) sharing
    identical `public_cues` except surface tokens, with paired clean (False) vs defeater (True)
    worlds alternating which surface gets the defeater (`i % 2 == 0` vs `i % 2 == 1`).
    Permitted strictly on DEV_TWIN_B / UNIT_TEST.
    """
    if partition_id not in ("DEV_TWIN_B", "UNIT_TEST"):
        raise TerminalExecutionNotAuthorizedError(f"Twin-B partition '{partition_id}' not authorized.")
    rng = random.Random(SEED_BASES[partition_id])
    pairs: list[tuple[WorldInstance, WorldInstance]] = []
    for i in range(n_pairs):
        base = _sample_world_from_rng(rng, i, partition_id, profile, ("M1_TailOpposition",), surface_permuted=False)
        perm_tokens = tuple(ALIAS_VOCAB_PERMUTED[i % len(ALIAS_VOCAB_PERMUTED)])
        cues_perm = PublicContextCues(**{**base.public_cues.__dict__, "alias_surface_tokens": perm_tokens})
        x_clean = LatentStateX(False, "none", "none", True, "StandingSupport", True, base.public_cues.pos_initially_complete)
        x_defeat = LatentStateX(True, "Contradicted", "tail_next", True, "StandingContradiction", True, base.public_cues.pos_initially_complete)
        if i % 2 == 0:
            w0 = WorldInstance(**{**base.__dict__, "source_cluster_id": f"{partition_id}_p{i:04d}", "latent_x": x_clean, "representation_variant_id": "repr_canon_v1"})
            w1 = WorldInstance(**{**base.__dict__, "source_cluster_id": f"{partition_id}_p{i:04d}", "public_cues": cues_perm, "latent_x": x_defeat, "representation_variant_id": "repr_permuted_v1"})
        else:
            w0 = WorldInstance(**{**base.__dict__, "source_cluster_id": f"{partition_id}_p{i:04d}", "latent_x": x_defeat, "representation_variant_id": "repr_canon_v1"})
            w1 = WorldInstance(**{**base.__dict__, "source_cluster_id": f"{partition_id}_p{i:04d}", "public_cues": cues_perm, "latent_x": x_clean, "representation_variant_id": "repr_permuted_v1"})
        pairs.append((w0, w1))
    return pairs


def apply_p2a_surface_transform(world: WorldInstance) -> WorldInstance:
    """Pure P2a surface isomorphism preserving exact latent dynamics and costs."""
    idx = sum(ord(c) for c in "".join(world.public_cues.alias_surface_tokens)) % len(ALIAS_VOCAB_PERMUTED)
    cues_perm = PublicContextCues(
        **{**world.public_cues.__dict__, "alias_surface_tokens": tuple(ALIAS_VOCAB_PERMUTED[idx])}
    )
    return WorldInstance(
        **{
            **world.__dict__,
            "representation_variant_id": "repr_permuted_p2a",
            "isomorphic_parent_cluster_id": world.source_cluster_id,
            "public_cues": cues_perm,
        }
    )
