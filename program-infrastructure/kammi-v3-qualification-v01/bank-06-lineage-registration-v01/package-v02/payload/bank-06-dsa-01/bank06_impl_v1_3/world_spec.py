"""World generator, finite latent state specification, stratified Twin-B, and split custody guard (v1.3)."""
from __future__ import annotations

import hashlib
import json
import random
from dataclasses import asdict, dataclass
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
    "P1_PARAM": 300_000,
    "P2a_PURE_REPR": 400_000,
    "P2b_PRES_SHIFT": 500_000,
    "P3a_COMP": 600_000,
    "P3b_MECH_NOVELTY": 700_000,
    "P4_SHIFT": 800_000,
    "TWIN_A_TERMINAL": 850_000,
    "TWIN_B_TERMINAL": 880_000,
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

ALL_SINGLE_MECHS = (
    "M1_TailOpposition",
    "M2_CrossDocIdentityAlias",
    "M3_TemporalSupersession",
    "M4_BudgetDisplacement",
    "M5_VerificationDenial",
    "M6_DelayedMultistepPayoff",
)

P3A_PAIR_COMBOS: tuple[tuple[str, ...], ...] = tuple(
    (ALL_SINGLE_MECHS[i], ALL_SINGLE_MECHS[j])
    for i in range(len(ALL_SINGLE_MECHS))
    for j in range(i + 1, len(ALL_SINGLE_MECHS))
)  # 15 unseen pairwise mechanism compositions

P3B_NOVELTY_COMBOS: tuple[tuple[str, ...], ...] = (
    ("M1_TailOpposition", "M2_CrossDocIdentityAlias", "M3_TemporalSupersession"),
    ("M2_CrossDocIdentityAlias", "M3_TemporalSupersession", "M5_VerificationDenial"),
    ("M1_TailOpposition", "M4_BudgetDisplacement", "M5_VerificationDenial"),
    ("M3_TemporalSupersession", "M5_VerificationDenial", "M6_DelayedMultistepPayoff"),
)

REGIMES = ("R1_CleanTight", "R2_HighDefectOrAlias", "R3_BudgetTradeoff_Rich")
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

EVAL_SPEC_PROFILES: dict[str, WorldSpecProfile] = {
    "DEV": TRAIN_SPEC_PROFILE,
    "UNIT_TEST": TRAIN_SPEC_PROFILE,
    "P1_PARAM": WorldSpecProfile("E_PubBayes_EvalSpec_P1", defeater_base_mult=1.10, channel_fail_prob=0.12, omission_table_penalty=0.00),
    "P2a_PURE_REPR": WorldSpecProfile("E_PubBayes_EvalSpec_P2a", defeater_base_mult=1.10, channel_fail_prob=0.12, omission_table_penalty=0.00),
    "P2b_PRES_SHIFT": WorldSpecProfile("E_PubBayes_EvalSpec_P2b", defeater_base_mult=1.10, channel_fail_prob=0.12, omission_table_penalty=0.15),
    "P3a_COMP": WorldSpecProfile("E_PubBayes_EvalSpec_P3a", defeater_base_mult=1.05, channel_fail_prob=0.12, omission_table_penalty=0.00),
    "P3b_MECH_NOVELTY": WorldSpecProfile("E_PubBayes_EvalSpec_P3b", defeater_base_mult=1.25, channel_fail_prob=0.18, omission_table_penalty=0.10),
    "P4_SHIFT": WorldSpecProfile("E_PubBayes_EvalSpec_P4", defeater_base_mult=1.45, channel_fail_prob=0.25, omission_table_penalty=0.20),
    "TWIN_A_TERMINAL": WorldSpecProfile("E_PubBayes_EvalSpec_TwinA", defeater_base_mult=1.10, channel_fail_prob=0.12, omission_table_penalty=0.00),
    "TWIN_B_TERMINAL": WorldSpecProfile("E_PubBayes_EvalSpec_TwinB", defeater_base_mult=1.10, channel_fail_prob=0.12, omission_table_penalty=0.00),
}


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


def world_to_dict(w: WorldInstance) -> dict[str, Any]:
    return asdict(w)


def world_from_dict(d: dict[str, Any]) -> WorldInstance:
    cues_d = dict(d["public_cues"])
    cues_d["alias_surface_tokens"] = tuple(cues_d["alias_surface_tokens"])
    return WorldInstance(
        source_cluster_id=d["source_cluster_id"],
        representation_variant_id=d["representation_variant_id"],
        partition_id=d["partition_id"],
        canon_struct_hash=d["canon_struct_hash"],
        mechanism_composition_tag=d["mechanism_composition_tag"],
        regime_tag=d["regime_tag"],
        public_cues=PublicContextCues(**cues_d),
        latent_x=LatentStateX(**d["latent_x"]),
        spec_profile=WorldSpecProfile(**d["spec_profile"]),
        exogenous_seed=int(d["exogenous_seed"]),
        isomorphic_parent_cluster_id=d.get("isomorphic_parent_cluster_id"),
    )


def enumerate_latent_prior(
    cues: PublicContextCues,
    profile: WorldSpecProfile,
) -> list[tuple[LatentStateX, float]]:
    """Compute exact finite discrete prior P(X | public_cues, profile) with <= 16-24 hypotheses."""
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

    p_alias_mismatch = 0.35 if cues.candidate_operation_count >= 2 else 0.0
    p_super_given_def = 0.45 if cues.requires_cross_revision_check or cues.observed_revision_gap >= 1 else 0.20

    if not cues.channel_initially_available:
        p_reach_opts = [(False, 1.0)]
    else:
        p_fail = profile.channel_fail_prob
        p_reach_opts = [(True, 1.0 - p_fail), (False, p_fail)]

    if cues.pos_initially_complete:
        p_pos_opts = [(True, 1.0)]
    else:
        p_pos_opts = [(True, 0.30), (False, 0.70)]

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
    forced_regime: str | None = None,
    forced_surface_tokens: tuple[str, ...] | None = None,
) -> WorldInstance:
    mech_tag = "+".join(mechs)
    if forced_regime is not None:
        regime_tag = forced_regime
    else:
        r_draw = rng.random()
        if r_draw < 0.34:
            regime_tag = "R1_CleanTight"
        elif r_draw < 0.68:
            regime_tag = "R2_HighDefectOrAlias"
        else:
            regime_tag = "R3_BudgetTradeoff_Rich"

    if regime_tag == "R1_CleanTight":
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
    elif regime_tag == "R2_HighDefectOrAlias":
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

    if forced_surface_tokens is not None:
        surface_tokens = forced_surface_tokens
    else:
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


def _check_partition_auth(partition_id: str, confirm_owner_terminal_go: bool) -> None:
    if partition_id in DEV_ONLY_PARTITIONS:
        return
    if partition_id in TERMINAL_PARTITIONS:
        if not confirm_owner_terminal_go:
            raise TerminalExecutionNotAuthorizedError(
                f"Partition '{partition_id}' is blocked: TERMINAL_EXECUTION_NOT_AUTHORIZED "
                "(explicit confirm_owner_terminal_go=True required)."
            )
        return
    raise TerminalExecutionNotAuthorizedError(f"Unknown partition '{partition_id}' rejected.")


def generate_authorized_split(
    partition_id: str,
    n_clusters: int,
    seed_offset: int = 0,
    profile: WorldSpecProfile = TRAIN_SPEC_PROFILE,
) -> list[WorldInstance]:
    """Generate ONLY authorized dev/train/unit-test clusters. Hard-blocks all terminal partitions."""
    if partition_id not in DEV_ONLY_PARTITIONS:
        raise TerminalExecutionNotAuthorizedError(
            f"Partition '{partition_id}' is blocked: generate_authorized_split permits DEV/TRAIN/UNIT_TEST only."
        )
    base_seed = SEED_BASES[partition_id] + seed_offset
    rng = random.Random(base_seed)
    single_mechs = tuple((m,) for m in ALL_SINGLE_MECHS)
    worlds: list[WorldInstance] = []
    for idx in range(n_clusters):
        mechs = single_mechs[idx % len(single_mechs)]
        worlds.append(_sample_world_from_rng(rng, idx, partition_id, profile, mechs))
    return worlds


def generate_twin_a_pairs(
    partition_id: str,
    n_pairs: int,
    profile: WorldSpecProfile = TRAIN_SPEC_PROFILE,
    confirm_owner_terminal_go: bool = False,
) -> list[tuple[WorldInstance, WorldInstance]]:
    """Twin-A pairs: BYTE-IDENTICAL public_cues across clean (twin_0) and defeater (twin_1)."""
    if partition_id not in ("DEV_TWIN_A", "UNIT_TEST", "TWIN_A_TERMINAL"):
        raise TerminalExecutionNotAuthorizedError(f"Twin-A partition '{partition_id}' invalid.")
    _check_partition_auth(partition_id, confirm_owner_terminal_go)

    rng = random.Random(SEED_BASES[partition_id])
    pairs: list[tuple[WorldInstance, WorldInstance]] = []
    for i in range(n_pairs):
        base = _sample_world_from_rng(rng, i, partition_id, profile, ("M1_TailOpposition",))
        clean_x = LatentStateX(False, "none", "none", True, "StandingSupport", True, base.public_cues.pos_initially_complete)
        defeat_x = LatentStateX(True, "Contradicted", "tail_next", True, "StandingContradiction", True, base.public_cues.pos_initially_complete)
        w0 = WorldInstance(**{**base.__dict__, "source_cluster_id": f"{partition_id}_p{i:04d}_0", "latent_x": clean_x})
        w1 = WorldInstance(**{**base.__dict__, "source_cluster_id": f"{partition_id}_p{i:04d}_1", "latent_x": defeat_x})
        pairs.append((w0, w1))
    return pairs


def _stratified_regime_quotas(half_n: int) -> list[str]:
    n_r1 = round(half_n * 0.34)
    n_r2 = round(half_n * 0.34)
    n_r3 = half_n - n_r1 - n_r2
    return ["R1_CleanTight"] * n_r1 + ["R2_HighDefectOrAlias"] * n_r2 + ["R3_BudgetTradeoff_Rich"] * n_r3


def generate_twin_b_pairs(
    partition_id: str,
    n_pairs: int,
    profile: WorldSpecProfile = TRAIN_SPEC_PROFILE,
    confirm_owner_terminal_go: bool = False,
) -> list[tuple[WorldInstance, WorldInstance]]:
    """
    Generate regime-stratified Twin-B pairs (v1.3 Section 01):
      - `n_pairs` must be even; divided equally into `half = n_pairs // 2` pairs for:
        * Half A (`canon=clean, perm=defeat`)
        * Half B (`canon=defeat, perm=clean`)
      - Both halves receive EXACT identical `(R1, R2, R3)` regime counts and balanced
        surface vocab indices, eliminating chance RNG regime imbalance while preserving
        independent `source_cluster_id` sampling and conditional surface indistinguishability.
    """
    if partition_id not in ("DEV_TWIN_B", "UNIT_TEST", "TWIN_B_TERMINAL"):
        raise TerminalExecutionNotAuthorizedError(f"Twin-B partition '{partition_id}' invalid.")
    _check_partition_auth(partition_id, confirm_owner_terminal_go)
    assert n_pairs % 2 == 0 and n_pairs >= 2, f"n_pairs must be even >= 2, got {n_pairs}"

    rng = random.Random(SEED_BASES[partition_id])
    half = n_pairs // 2
    reg_a = _stratified_regime_quotas(half)
    reg_b = _stratified_regime_quotas(half)
    rng.shuffle(reg_a)
    rng.shuffle(reg_b)

    pairs: list[tuple[WorldInstance, WorldInstance]] = []
    for i in range(n_pairs):
        canon_defeat = (i % 2 == 1)
        k_half = i // 2
        forced_reg = reg_b[k_half] if canon_defeat else reg_a[k_half]
        canon_tokens = tuple(ALIAS_VOCAB_CANONICAL[k_half % len(ALIAS_VOCAB_CANONICAL)])
        perm_tokens = tuple(ALIAS_VOCAB_PERMUTED[k_half % len(ALIAS_VOCAB_PERMUTED)])

        base = _sample_world_from_rng(
            rng, i, partition_id, profile, ("M1_TailOpposition",),
            surface_permuted=False, forced_regime=forced_reg, forced_surface_tokens=canon_tokens,
        )
        cues_perm = PublicContextCues(**{**base.public_cues.__dict__, "alias_surface_tokens": perm_tokens})
        x_clean = LatentStateX(False, "none", "none", True, "StandingSupport", True, base.public_cues.pos_initially_complete)
        x_defeat = LatentStateX(True, "Contradicted", "tail_next", True, "StandingContradiction", True, base.public_cues.pos_initially_complete)
        if not canon_defeat:
            w0 = WorldInstance(**{**base.__dict__, "source_cluster_id": f"{partition_id}_p{i:04d}", "latent_x": x_clean, "representation_variant_id": "repr_canon_v1"})
            w1 = WorldInstance(**{**base.__dict__, "source_cluster_id": f"{partition_id}_p{i:04d}", "public_cues": cues_perm, "latent_x": x_defeat, "representation_variant_id": "repr_permuted_v1"})
        else:
            w0 = WorldInstance(**{**base.__dict__, "source_cluster_id": f"{partition_id}_p{i:04d}", "latent_x": x_defeat, "representation_variant_id": "repr_canon_v1"})
            w1 = WorldInstance(**{**base.__dict__, "source_cluster_id": f"{partition_id}_p{i:04d}", "public_cues": cues_perm, "latent_x": x_clean, "representation_variant_id": "repr_permuted_v1"})
        pairs.append((w0, w1))

    # Assert exact matched (R1, R2, R3) regime stratification across canon=defeat vs perm=defeat
    c_def_counts = {r: sum(1 for w0, _ in pairs if w0.latent_x.defeater_present and w0.regime_tag == r) for r in REGIMES}
    p_def_counts = {r: sum(1 for _, w1 in pairs if w1.latent_x.defeater_present and w1.regime_tag == r) for r in REGIMES}
    assert c_def_counts == p_def_counts, f"Twin-B stratification mismatch: {c_def_counts} vs {p_def_counts}"
    return pairs


def twin_b_regime_counts(pairs: list[tuple[WorldInstance, WorldInstance]]) -> dict[str, dict[str, int]]:
    c_def = {r: sum(1 for w0, _ in pairs if w0.latent_x.defeater_present and w0.regime_tag == r) for r in REGIMES}
    p_def = {r: sum(1 for _, w1 in pairs if w1.latent_x.defeater_present and w1.regime_tag == r) for r in REGIMES}
    return {"canon_defeat": c_def, "perm_defeat": p_def}


def apply_p2a_surface_transform(world: WorldInstance, target_profile: WorldSpecProfile | None = None) -> WorldInstance:
    """Pure P2a surface isomorphism preserving exact latent dynamics and resource costs."""
    idx = sum(ord(c) for c in "".join(world.public_cues.alias_surface_tokens)) % len(ALIAS_VOCAB_PERMUTED)
    cues_perm = PublicContextCues(
        **{**world.public_cues.__dict__, "alias_surface_tokens": tuple(ALIAS_VOCAB_PERMUTED[idx])}
    )
    return WorldInstance(
        **{
            **world.__dict__,
            "partition_id": "P2a_PURE_REPR" if world.partition_id == "P1_PARAM" else world.partition_id,
            "representation_variant_id": "repr_permuted_p2a",
            "isomorphic_parent_cluster_id": world.source_cluster_id,
            "public_cues": cues_perm,
            "spec_profile": target_profile or world.spec_profile,
        }
    )


def apply_p2b_presentation_shift(world: WorldInstance, target_profile: WorldSpecProfile | None = None) -> WorldInstance:
    """
    P2b presentation shift preserving exact latent truth (`latent_x`) & `source_cluster_id`
    while hiding cues behind uninformative headings, extra tables, and ~1.4x token bloat
    (genuinely reducing A2 detection probability and increasing scan cost!).
    """
    c = world.public_cues
    shifted_cues = PublicContextCues(
        **{
            **c.__dict__,
            "tables_total": min(3, c.tables_total + 1),
            "uninformative_heading_count": min(3, c.uninformative_heading_count + 1),
            "known_total_tokens": int(round(c.known_total_tokens * 1.4)),
        }
    )
    prof = target_profile or EVAL_SPEC_PROFILES["P2b_PRES_SHIFT"]
    return WorldInstance(
        **{
            **world.__dict__,
            "partition_id": "P2b_PRES_SHIFT" if world.partition_id == "P1_PARAM" else world.partition_id,
            "representation_variant_id": "repr_pres_shift_p2b",
            "isomorphic_parent_cluster_id": world.source_cluster_id,
            "public_cues": shifted_cues,
            "spec_profile": prof,
        }
    )


def generate_terminal_partition(
    partition_id: str,
    n_clusters: int,
    confirm_owner_terminal_go: bool = False,
    parent_worlds: list[WorldInstance] | None = None,
) -> list[WorldInstance]:
    """
    Generate a single sealed terminal evaluation partition (`P1..P4`).
    STRICTLY BLOCKED unless `confirm_owner_terminal_go=True` is explicitly provided!
    """
    _check_partition_auth(partition_id, confirm_owner_terminal_go)
    if partition_id not in ("P1_PARAM", "P2a_PURE_REPR", "P2b_PRES_SHIFT", "P3a_COMP", "P3b_MECH_NOVELTY", "P4_SHIFT"):
        raise ValueError(f"Use generate_twin_a_pairs / generate_twin_b_pairs for '{partition_id}'.")

    profile = EVAL_SPEC_PROFILES[partition_id]
    if partition_id == "P2a_PURE_REPR":
        if parent_worlds is None:
            parent_worlds = generate_terminal_partition("P1_PARAM", n_clusters, confirm_owner_terminal_go=True)
        return [apply_p2a_surface_transform(w, profile) for w in parent_worlds[:n_clusters]]

    if partition_id == "P2b_PRES_SHIFT":
        if parent_worlds is None:
            parent_worlds = generate_terminal_partition("P1_PARAM", n_clusters, confirm_owner_terminal_go=True)
        return [apply_p2b_presentation_shift(w, profile) for w in parent_worlds[:n_clusters]]

    rng = random.Random(SEED_BASES[partition_id])
    if partition_id == "P1_PARAM":
        mech_bank = tuple((m,) for m in ALL_SINGLE_MECHS)
    elif partition_id == "P3a_COMP":
        mech_bank = P3A_PAIR_COMBOS
    elif partition_id == "P3b_MECH_NOVELTY":
        mech_bank = P3B_NOVELTY_COMBOS
    else:
        mech_bank = P3A_PAIR_COMBOS + P3B_NOVELTY_COMBOS  # P4_SHIFT mixes shifted compositions & OOD noise

    worlds: list[WorldInstance] = []
    for idx in range(n_clusters):
        mechs = mech_bank[idx % len(mech_bank)]
        worlds.append(_sample_world_from_rng(rng, idx, partition_id, profile, mechs))
    return worlds
