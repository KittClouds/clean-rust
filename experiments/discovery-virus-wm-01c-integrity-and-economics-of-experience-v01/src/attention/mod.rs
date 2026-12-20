//! Stage C3-C5: Attention Controller (`G1..G4`), Strict Separation of Exact (`AT1`/`AT2`) vs
//! Policy (`AT3..AT7`, incl. `AT5`/`WC-NC38`) Stopping, Independent Observable Regime Gate
//! Factorial (`RG-C0..RG-C7`), Bounded Stage C4 Residual Acquisition (`C4_F1`, `C4_F2`),
//! Attention Regret & Pareto Frontier Helpers, and Controlled `WC-NC38` Fixtures.
//!
//! HARD DATA-TYPE FIREWALL:
//! Zero gold spans, gold labels, coreference clusters, corpus/source labels, or evaluator masks
//! exist anywhere in this module. Every decision uses strictly target-blind text, frozen
//! `DVRVGEN2` Pass-1 observables, and `PhysicalOccurrenceGroup` provenance.

use std::collections::{HashMap, HashSet};

use crate::acquisition::{
    acquire_witness_relationships_fast, canonical_surface_key, AcquisitionConfig, AcquisitionRule,
    OperationalAuthorityClass, OperationalCandidate, OperationalDocument, OperationalRelationship,
    RelationshipOrigin,
};
use crate::corpus_synth::EntityClass;
use crate::eligibility::{
    finalize_post_correction_decisions, CandidateCorrectionDelta, EligibilityConfig,
    PostCorrectionCandidate, SelectivePolicy, WitnessFactorScores,
};
use crate::exact_register::{
    ExactWitnessRegister, ExecutionMode, RegisterComparator, RegisterConfig, RetrievedWitness,
    WitnessEntry, WitnessReadBundle,
};
use crate::head_abi::ComposedCapsule;
use crate::integrity::{
    compute_candidate_delta_with_provenance, EvidenceDependencyGraph, ScopeRetentionPolicy,
};
use crate::json::Json;
use crate::kernel_m2::RecognitionDisposition;
use crate::lifecycle::LifecycleViolation;
use crate::regime::{
    observe_document_regime, ObservableRegimeClass, ObservableRegimeTelemetry, RegimeModulation,
    RegimePolicy,
};
use crate::token::{SHAPE_ALL_UPPER, SHAPE_UPPER_START};

// ============================================================================
// 1. Independent Regime Gate Factorial (`RG-C0..RG-C7`) & Causal Prefix Telemetry
// ============================================================================

/// 8-cell independent observable regime gating factorial (`Write x Read x Intervention`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum RegimeGateCell {
    /// `W=Off, R=Off, I=Off` (unconditioned baseline `RG0`).
    RgC0,
    /// `W=Off, R=Off, I=On` (intervention-only modulation, equivalent to `RG3`).
    RgC1,
    /// `W=Off, R=On, I=Off` (retrieval-only regime gating).
    RgC2,
    /// `W=Off, R=On, I=On` (retrieval + intervention regime gating).
    RgC3,
    /// `W=On, R=Off, I=Off` (write-only regime gating).
    RgC4,
    /// `W=On, R=Off, I=On` (write + intervention regime gating).
    RgC5,
    /// `W=On, R=On, I=Off` (write + retrieval regime gating).
    RgC6,
    /// `W=On, R=On, I=On` (full 3-gate independent observable regime conditioning).
    RgC7,
}

impl RegimeGateCell {
    pub const ALL: [Self; 8] = [
        Self::RgC0,
        Self::RgC1,
        Self::RgC2,
        Self::RgC3,
        Self::RgC4,
        Self::RgC5,
        Self::RgC6,
        Self::RgC7,
    ];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::RgC0 => "RG_C0_W0_R0_I0",
            Self::RgC1 => "RG_C1_W0_R0_I1",
            Self::RgC2 => "RG_C2_W0_R1_I0",
            Self::RgC3 => "RG_C3_W0_R1_I1",
            Self::RgC4 => "RG_C4_W1_R0_I0",
            Self::RgC5 => "RG_C5_W1_R0_I1",
            Self::RgC6 => "RG_C6_W1_R1_I0",
            Self::RgC7 => "RG_C7_W1_R1_I1",
        }
    }

    #[inline(always)]
    pub const fn write_on(self) -> bool {
        matches!(self, Self::RgC4 | Self::RgC5 | Self::RgC6 | Self::RgC7)
    }

    #[inline(always)]
    pub const fn read_on(self) -> bool {
        matches!(self, Self::RgC2 | Self::RgC3 | Self::RgC6 | Self::RgC7)
    }

    #[inline(always)]
    pub const fn intervention_on(self) -> bool {
        matches!(self, Self::RgC1 | Self::RgC3 | Self::RgC5 | Self::RgC7)
    }
}

/// Strictly observable per-gate regime modulation derived ONLY from text + frozen Pass-1 observables
/// (never from `doc_id`, corpus/source labels, or future tokens in Causal mode).
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ObservableRegimeGateDecision {
    pub cell: RegimeGateCell,
    pub regime_class: ObservableRegimeClass,
    pub ooo_fraction: f64,
    pub cap_ratio: f64,
    pub repeat_fraction: f64,
    /// `G1_WriteGate`: minimum frozen reliability `c_w` required to admit a typed witness write.
    /// (OOO witnesses remain admitted so conflict/OOO protection is preserved.)
    pub write_min_typed_cw: f64,
    /// `G2_RetrievalGate`: if true, restrict retrieval to deferred `EntityTypeUnknown` or
    /// very low-margin (`< read_max_margin`) targets in high-OOO / sparse-cap regimes.
    pub restrict_read_to_high_uncertainty: bool,
    pub read_max_margin: f64,
    /// `G4_InterventionGate`: `RegimeModulation` passed into `SP7` / `PhysicalOccurrenceGroup`.
    pub intervention_mod: RegimeModulation,
}

impl ObservableRegimeGateDecision {
    /// Compute independent `W / R / I` gate parameters strictly from observable telemetry.
    pub fn from_telemetry(cell: RegimeGateCell, tel: &ObservableRegimeTelemetry) -> Self {
        let rclass = tel
            .regime_class
            .unwrap_or(ObservableRegimeClass::MixedSectionNarrative);
        let ooo = tel.pass1_ooo_fraction.clamp(0.0, 1.0);
        let cap = tel.cap_ratio.clamp(0.0, 1.0);
        let rep = tel.pass1_repeat_surface_fraction.clamp(0.0, 1.0);

        let high_ooo_or_sparse = ooo >= 0.35 || (tel.token_count >= 40 && cap < 0.08);

        // Independent Write Gate (G1): in high-OOO or sparse-cap regimes, demand higher
        // frozen reliability before admitting typed witnesses into memory.
        let write_min_typed_cw = if cell.write_on() {
            if ooo >= 0.30 || (tel.token_count >= 40 && cap < 0.08) {
                (0.42 + 0.35 * ooo).clamp(0.42, 0.72)
            } else if rep < 0.15 && tel.token_count >= 60 {
                0.45
            } else {
                0.0
            }
        } else {
            0.0
        };

        // Independent Read Gate (G2): in high-OOO / sparse-cap regimes, avoid probing
        // mid-confidence EntityTyped targets where spurious witnesses induce damage.
        let restrict_read_to_high_uncertainty = cell.read_on() && high_ooo_or_sparse;
        let read_max_margin = if restrict_read_to_high_uncertainty {
            0.20
        } else {
            1.0
        };

        // Independent Intervention Gate (G4): exact `RG3` continuous modulation when `I=On`,
        // unconditioned `RG0` (`gain_scale=1.0`) when `I=Off`.
        let intervention_mod = if cell.intervention_on() {
            let ooo_damp = (1.0 - 0.65 * ooo).clamp(0.35, 1.0);
            let rep_boost = (0.75 + 0.25 * rep).clamp(0.75, 1.0);
            let gain = (ooo_damp * rep_boost).clamp(0.35, 1.0);
            let floor_shift = (0.10 * ooo).clamp(0.0, 0.08);
            RegimeModulation {
                policy: RegimePolicy::Rg3ContinuousRegimeModulated,
                regime_class: rclass,
                gain_scale: gain,
                preserve_floor_shift: floor_shift,
                require_strict_corroboration: ooo >= 0.40,
            }
        } else {
            RegimeModulation::default()
        };

        Self {
            cell,
            regime_class: rclass,
            ooo_fraction: ooo,
            cap_ratio: cap,
            repeat_fraction: rep,
            write_min_typed_cw,
            restrict_read_to_high_uncertainty,
            read_max_margin,
            intervention_mod,
        }
    }
}

/// Strictly causal prefix-only observable regime estimator (ZERO lookahead past `up_to_byte`).
/// Used in `ExecutionMode::CausalPrefixOnly` so `RG-C0..RG-C7` never inspect future tokens or
/// future candidates.
#[derive(Clone, Debug, Default)]
pub struct PrefixRegimeAccumulator {
    tok_cursor: usize,
    tok_count: usize,
    cap_count: usize,
    all_caps_count: usize,
    admitted_count: usize,
    deferred_count: usize,
    ooo_count: usize,
    sum_q: f64,
    surf_counts: HashMap<String, usize>,
    repeat_occ: usize,
    total_surf_occ: usize,
}

impl PrefixRegimeAccumulator {
    pub fn new() -> Self {
        Self::default()
    }

    /// Advance token telemetry strictly through tokens whose `end_byte <= up_to_byte`.
    pub fn advance_tokens_to_byte(&mut self, doc: &OperationalDocument, up_to_byte: u32) {
        while self.tok_cursor < doc.tokens.len() && doc.tokens[self.tok_cursor].end_byte <= up_to_byte
        {
            let t = &doc.tokens[self.tok_cursor];
            self.tok_count += 1;
            if (t.shape & (SHAPE_UPPER_START | SHAPE_ALL_UPPER)) != 0 {
                self.cap_count += 1;
            }
            if (t.shape & SHAPE_ALL_UPPER) != 0 {
                self.all_caps_count += 1;
            }
            self.tok_cursor += 1;
        }
    }

    /// Record one past admitted candidate strictly AFTER it has been evaluated (causal update).
    pub fn observe_past_candidate(&mut self, c: &OperationalCandidate) {
        if !c.admitted_post_bc1 {
            return;
        }
        self.admitted_count += 1;
        self.sum_q += c.q;
        match c.frozen_disposition {
            RecognitionDisposition::EntityTypeUnknown => self.deferred_count += 1,
            RecognitionDisposition::EntityOutOfOntology => self.ooo_count += 1,
            _ => {}
        }
        let k = canonical_surface_key(&c.surface);
        if k.len() >= 2 {
            self.total_surf_occ += 1;
            let entry = self.surf_counts.entry(k).or_insert(0);
            *entry += 1;
            if *entry == 2 {
                self.repeat_occ += 2;
            } else if *entry > 2 {
                self.repeat_occ += 1;
            }
        }
    }

    /// Snapshot strictly prefix-only observable telemetry with small-sample shrinkage so the
    /// first 3 mentions do not misfire on noisy ratios.
    pub fn current_telemetry(&self) -> ObservableRegimeTelemetry {
        let tok_n = self.tok_count;
        let adm = self.admitted_count;
        let cap_ratio = if tok_n > 0 {
            self.cap_count as f64 / tok_n as f64
        } else {
            0.15
        };
        let all_caps_ratio = if tok_n > 0 {
            self.all_caps_count as f64 / tok_n as f64
        } else {
            0.0
        };
        // Laplace shrinkage (+4 pseudo-counts) keeps early prefix OOO fraction well-behaved
        let ooo_frac = if adm >= 4 {
            self.ooo_count as f64 / adm as f64
        } else {
            self.ooo_count as f64 / (adm + 4) as f64
        };
        let def_frac = if adm > 0 {
            self.deferred_count as f64 / adm as f64
        } else {
            0.0
        };
        let repeat_frac = if self.total_surf_occ > 0 {
            self.repeat_occ as f64 / self.total_surf_occ as f64
        } else {
            0.0
        };
        let rclass = if adm < 4 {
            ObservableRegimeClass::LowFootprintShort
        } else if ooo_frac >= 0.45 || (tok_n >= 40 && cap_ratio < 0.08) {
            ObservableRegimeClass::SparseCapOrHighOoo
        } else if repeat_frac >= 0.35 && cap_ratio >= 0.14 {
            ObservableRegimeClass::DenseRepeatProper
        } else {
            ObservableRegimeClass::MixedSectionNarrative
        };

        ObservableRegimeTelemetry {
            token_count: tok_n,
            sentence_count: 1,
            paragraph_count: 1,
            section_transitions: 0,
            cap_ratio,
            all_caps_ratio,
            p6_candidate_density: 0.0,
            admitted_mention_density: adm as f64 / tok_n.max(1) as f64,
            sentence_len_mean: 0.0,
            sentence_len_cv: 0.0,
            lexical_novelty_ttr: 0.0,
            section_transition_rate: 0.0,
            pass1_deferred_fraction: def_frac,
            pass1_ooo_fraction: ooo_frac,
            pass1_repeat_surface_fraction: repeat_frac,
            pass1_mean_q_admitted: if adm > 0 {
                self.sum_q / adm as f64
            } else {
                0.0
            },
            regime_class: Some(rclass),
        }
    }
}

// ============================================================================
// 2. Four Independent Attention Gates (`G1..G4`) & Recruitment Arms (`AT0..AT7`)
// ============================================================================

/// `G1_WriteGate`: decides whether a frozen Pass-1 witness observation enters retained state.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct WriteGateConfig {
    /// Minimum frozen Pass-1 `q` required to admit a witness.
    pub min_witness_q: f64,
    /// Base minimum frozen reliability `c_w` for typed witnesses (`0.0` = exact Phase B parity).
    pub base_min_typed_cw: f64,
    /// Whether `RegimeGateCell` write gating is active.
    pub enable_regime_write_gate: bool,
}

impl Default for WriteGateConfig {
    fn default() -> Self {
        Self {
            min_witness_q: 0.24,
            base_min_typed_cw: 0.0,
            enable_regime_write_gate: false,
        }
    }
}

/// `G2_RetrievalGate`: decides whether retained state is queried for target `x`.
/// Strictly separates lossless exact stopping (`AT1`, `AT2`) from changed-policy stopping (`AT3..AT7`).
#[derive(Clone, Copy, Debug, PartialEq)]
pub enum RetrievalGatePolicy {
    /// `AT0`: Full reference acquisition (`DD3_CAP3`, no early stopping).
    At0FullReference,
    /// `AT1`: Exact empty-bucket early exit (provably lossless: 0 diffs vs `AT0`).
    At1EmptyBucketExit,
    /// `AT2`: Exact `SP7` eligibility early exit (provably lossless: 0 diffs vs `AT0`).
    At2ExactEligibilityExit,
    /// `AT3`: Low-cost ambiguity routing (changed policy: skips mid-margin targets).
    At3AmbiguityRouting {
        max_tp_for_lookup: f64,
        max_margin_for_lookup: f64,
    },
    /// `AT4`: Progressive staged witness recruitment (`AQ0 -> AQ2+AQ7 -> full AQ0..AQ7`).
    At4ProgressiveStaged {
        stage1_min_unanimous_witnesses: usize,
        stage1_min_mean_cw: f64,
    },
    /// `AT5`: Contradiction-triggered escalation (`WC-NC38`! SEPARATE CHANGED-POLICY COMPARATOR).
    /// Also probes high-confidence frozen predictions when strong unanimous contradicting witnesses exist.
    At5ContradictionEscalation {
        min_independent_groups: usize,
        min_mean_cw: f64,
        min_consensus: f64,
        override_alpha_scale: f64,
    },
    /// `AT6`: Budget-conditioned stopping (hard caps on postings per candidate & lookups per doc).
    At6BudgetStopped {
        max_postings_per_cand: usize,
        max_lookups_per_doc: usize,
    },
    /// `AT7`: Best-supported composite controller selected prospectively on `DA-REG`.
    At7Composite,
}

impl RetrievalGatePolicy {
    pub fn arm_tag(self) -> &'static str {
        match self {
            Self::At0FullReference => "AT0_FULL_REF",
            Self::At1EmptyBucketExit => "AT1_EMPTY_BUCKET_EXIT",
            Self::At2ExactEligibilityExit => "AT2_EXACT_ELIGIBILITY_EXIT",
            Self::At3AmbiguityRouting { .. } => "AT3_AMBIGUITY_ROUTING",
            Self::At4ProgressiveStaged { .. } => "AT4_PROGRESSIVE_STAGED",
            Self::At5ContradictionEscalation { .. } => "AT5_CONTRADICTION_OVERRIDE_WC_NC38",
            Self::At6BudgetStopped { .. } => "AT6_BUDGET_STOPPED",
            Self::At7Composite => "AT7_COMPOSITE_CONTROLLER",
        }
    }

    /// True iff this policy is mathematically lossless (0 decision diffs vs `DR7_SP7_RG3`).
    pub fn is_lossless_exact(self) -> bool {
        matches!(
            self,
            Self::At0FullReference | Self::At1EmptyBucketExit | Self::At2ExactEligibilityExit
        )
    }
}

/// Bounded Stage C4 deterministic residual acquisition families (strictly capped at `<= 2`).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct C4ResidualConfig {
    /// `C4_F1_EXPLICIT_APPOSITIVE_INTRO`: Expanded deterministic appositive/copular introduction
    /// and explicit title/determiner-stripped coreference templates (zero gold/pretrained/LLM).
    pub enable_f1_appositive_intro: bool,
    /// `C4_F2_NARROW_STRUCTURAL_HEAD_ALIAS`: Narrow capitalized structural head-inversion and
    /// legal/geographic affix alias linking (`Bank of America <-> America Bank`,
    /// `University of X <-> X University`, `Mount X <-> X`, legal Inc/Corp/Ltd stripping),
    /// strictly preserving `AQ7` conflict guard.
    pub enable_f2_narrow_structural_head_alias: bool,
}

impl C4ResidualConfig {
    pub const NONE: Self = Self {
        enable_f1_appositive_intro: false,
        enable_f2_narrow_structural_head_alias: false,
    };

    pub const F1_ONLY: Self = Self {
        enable_f1_appositive_intro: true,
        enable_f2_narrow_structural_head_alias: false,
    };

    pub const F2_ONLY: Self = Self {
        enable_f1_appositive_intro: false,
        enable_f2_narrow_structural_head_alias: true,
    };

    pub const BOTH: Self = Self {
        enable_f1_appositive_intro: true,
        enable_f2_narrow_structural_head_alias: true,
    };

    pub fn label(self) -> &'static str {
        match (
            self.enable_f1_appositive_intro,
            self.enable_f2_narrow_structural_head_alias,
        ) {
            (false, false) => "C4_NONE",
            (true, false) => "C4_F1_APPOSITIVE_INTRO",
            (false, true) => "C4_F2_STRUCTURAL_HEAD_ALIAS",
            (true, true) => "C4_F1_PLUS_F2",
        }
    }
}

/// `G3_ComputeAllocationGate`: controls acquisition tiers, stage escalation, and posting budgets.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct ComputeAllocationConfig {
    pub acq_cfg: AcquisitionConfig,
    /// Whether `direct bucket fallback` (matching Phase B `ExactWitnessRegister`) is enabled.
    pub enable_direct_bucket_fallback: bool,
    /// Optional hard cap on examined postings per candidate (`None` = unlimited).
    pub max_postings_per_cand: Option<usize>,
    /// Optional hard cap on active queries per document (`None` = unlimited).
    pub max_lookups_per_doc: Option<usize>,
    /// Bounded Stage C4 residual families (`<= 2` deterministic families).
    pub c4: C4ResidualConfig,
}

impl ComputeAllocationConfig {
    pub fn full_aq0_to_aq7() -> Self {
        Self {
            acq_cfg: AcquisitionConfig::ALL,
            enable_direct_bucket_fallback: true,
            max_postings_per_cand: None,
            max_lookups_per_doc: None,
            c4: C4ResidualConfig::NONE,
        }
    }

    pub fn dd4_narrow_aq0_aq2_aq7() -> Self {
        Self {
            acq_cfg: AcquisitionConfig {
                aq0_exact: true,
                aq2_alias: true,
                aq7_competing: true,
                ..AcquisitionConfig::NONE
            },
            enable_direct_bucket_fallback: false,
            max_postings_per_cand: None,
            max_lookups_per_doc: None,
            c4: C4ResidualConfig::NONE,
        }
    }
}

/// `G4_InterventionGate`: decides whether acquired evidence justifies modifying frozen Pass-1 scores.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct InterventionGateConfig {
    pub sel_cfg: EligibilityConfig,
    pub use_physical_occurrence_group: bool,
    pub scope_policy: ScopeRetentionPolicy,
}

impl Default for InterventionGateConfig {
    fn default() -> Self {
        Self {
            sel_cfg: EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation),
            use_physical_occurrence_group: true,
            scope_policy: ScopeRetentionPolicy::CompetingBindingRetention,
        }
    }
}

/// Complete configuration for the 4-gate `AttentionController`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct AttentionControllerConfig {
    pub mode: ExecutionMode,
    pub reg_comparator: RegisterComparator,
    pub regime_cell: RegimeGateCell,
    pub g1_write: WriteGateConfig,
    pub g2_retrieval: RetrievalGatePolicy,
    pub g3_compute: ComputeAllocationConfig,
    pub g4_intervention: InterventionGateConfig,
}

impl AttentionControllerConfig {
    /// `AT0`: Full reference acquisition (`DD3_CAP3`, no early stopping, 0 diffs vs `DR7_SP7_RG3`).
    pub fn at0_full_ref(mode: ExecutionMode) -> Self {
        Self {
            mode,
            reg_comparator: RegisterComparator::Dr7BoundedMultiWitness,
            regime_cell: RegimeGateCell::RgC1,
            g1_write: WriteGateConfig::default(),
            g2_retrieval: RetrievalGatePolicy::At0FullReference,
            g3_compute: ComputeAllocationConfig::full_aq0_to_aq7(),
            g4_intervention: InterventionGateConfig::default(),
        }
    }

    /// `AT1`: Exact empty-bucket early exit (0 diffs vs `AT0` / `DR7_SP7_RG3`).
    pub fn at1_empty_bucket(mode: ExecutionMode) -> Self {
        let mut c = Self::at0_full_ref(mode);
        c.g2_retrieval = RetrievalGatePolicy::At1EmptyBucketExit;
        c
    }

    /// `AT2`: Exact `SP7` eligibility early exit (0 diffs vs `AT0` / `DR7_SP7_RG3`).
    pub fn at2_exact_eligibility(mode: ExecutionMode) -> Self {
        let mut c = Self::at0_full_ref(mode);
        c.g2_retrieval = RetrievalGatePolicy::At2ExactEligibilityExit;
        c
    }

    /// `AT3`: Low-cost ambiguity routing (recruits ONLY for `EntityTypeUnknown` or margin `< 0.25`).
    pub fn at3_ambiguity_routing(mode: ExecutionMode, max_tp: f64, max_margin: f64) -> Self {
        let mut c = Self::at2_exact_eligibility(mode);
        c.g2_retrieval = RetrievalGatePolicy::At3AmbiguityRouting {
            max_tp_for_lookup: max_tp,
            max_margin_for_lookup: max_margin,
        };
        c
    }

    /// `AT4`: Progressive witness recruitment (`AQ0` unanimous >=2 -> stop; else `AQ2+AQ7` -> else structural).
    pub fn at4_progressive_staged(mode: ExecutionMode) -> Self {
        let mut c = Self::at2_exact_eligibility(mode);
        c.g2_retrieval = RetrievalGatePolicy::At4ProgressiveStaged {
            stage1_min_unanimous_witnesses: 2,
            stage1_min_mean_cw: 0.65,
        };
        c
    }

    /// `AT5`: Contradiction-triggered escalation (`WC-NC38` — SEPARATE CHANGED-POLICY COMPARATOR!).
    pub fn at5_contradiction_override(mode: ExecutionMode) -> Self {
        let mut c = Self::at2_exact_eligibility(mode);
        c.g2_retrieval = RetrievalGatePolicy::At5ContradictionEscalation {
            min_independent_groups: 2,
            min_mean_cw: 0.72,
            min_consensus: 0.85,
            override_alpha_scale: 1.50,
        };
        c
    }

    /// `AT6`: Budget-conditioned stopping (`max_postings_per_cand = 8`, `max_lookups_per_doc = 128`).
    pub fn at6_budget_stopped(
        mode: ExecutionMode,
        max_postings_per_cand: usize,
        max_lookups_per_doc: usize,
    ) -> Self {
        let mut c = Self::at2_exact_eligibility(mode);
        c.g2_retrieval = RetrievalGatePolicy::At6BudgetStopped {
            max_postings_per_cand,
            max_lookups_per_doc,
        };
        c.g3_compute.max_postings_per_cand = Some(max_postings_per_cand);
        c.g3_compute.max_lookups_per_doc = Some(max_lookups_per_doc);
        c
    }

    /// `AT7`: Composite controller (`DD4` narrow `AQ0+AQ2+AQ7` + `AT1` + `AT2` + `PhysicalOccurrenceGroup` + chosen `RG-C*` + optional C4).
    pub fn at7_composite(
        mode: ExecutionMode,
        regime_cell: RegimeGateCell,
        c4: C4ResidualConfig,
    ) -> Self {
        let mut g3 = ComputeAllocationConfig::dd4_narrow_aq0_aq2_aq7();
        g3.c4 = c4;
        Self {
            mode,
            reg_comparator: RegisterComparator::Dr7BoundedMultiWitness,
            regime_cell,
            g1_write: WriteGateConfig {
                min_witness_q: 0.24,
                base_min_typed_cw: 0.0,
                enable_regime_write_gate: regime_cell.write_on(),
            },
            g2_retrieval: RetrievalGatePolicy::At7Composite,
            g3_compute: g3,
            g4_intervention: InterventionGateConfig::default(),
        }
    }

    /// Construct an `RG-C0..RG-C7` factorial arm over exact `DD3_CAP3 + AT1 + AT2 + PhysicalOccurrenceGroup`.
    pub fn for_regime_cell(mode: ExecutionMode, cell: RegimeGateCell) -> Self {
        let mut c = Self::at2_exact_eligibility(mode);
        c.regime_cell = cell;
        c.g1_write.enable_regime_write_gate = cell.write_on();
        c
    }
}

/// Complete per-gate trace counters (`G1..G4`) emitted on every document/corpus run.
#[derive(Clone, Debug, Default)]
pub struct AttentionGateTrace {
    pub docs_processed: u64,
    pub total_p6_candidates: u64,
    pub admitted_post_bc1: u64,

    // G1 WriteGate
    pub g1_considered: u64,
    pub g1_admitted: u64,
    pub g1_rejected_unreliable: u64,
    pub g1_rejected_regime_write: u64,

    // G2 RetrievalGate
    pub g2_targets_considered: u64,
    pub g2_at2_exact_exits: u64,
    pub g2_at1_empty_exits: u64,
    pub g2_policy_ambiguity_skips: u64,
    pub g2_regime_read_skips: u64,
    pub g2_budget_skips: u64,
    pub g2_at5_highconf_probes: u64,
    pub g2_queries_executed: u64,

    // G3 ComputeAllocationGate
    pub g3_stage1_aq0_exits: u64,
    pub g3_stage2_alias_exits: u64,
    pub g3_stage3_full_escalations: u64,
    pub g3_postings_examined: u64,
    pub g3_budget_truncations: u64,
    pub g3_rels_derived: u64,
    pub g3_rels_by_rule: [u64; 8],
    pub g3_c4_f1_edges: u64,
    pub g3_c4_f2_edges: u64,

    // G4 InterventionGate
    pub g4_bundles_evaluated: u64,
    pub g4_preserved_frozen: u64,
    pub g4_abstained_conflict: u64,
    pub g4_abstained_corroboration: u64,
    pub g4_interventions_applied: u64,
    pub g4_at5_contradiction_overrides: u64,
    pub g4_dispositions_changed: u64,
    pub g4_physical_groups_total: u64,
    pub g4_cross_class_contested_groups: u64,

    // Peak memory accounting
    pub sum_peak_bytes: u64,
    pub max_peak_bytes: usize,
    pub sum_witness_only_bytes: u64,
    pub max_witness_only_bytes: usize,
}

impl AttentionGateTrace {
    pub fn merge(&mut self, o: &Self) {
        self.docs_processed += o.docs_processed;
        self.total_p6_candidates += o.total_p6_candidates;
        self.admitted_post_bc1 += o.admitted_post_bc1;

        self.g1_considered += o.g1_considered;
        self.g1_admitted += o.g1_admitted;
        self.g1_rejected_unreliable += o.g1_rejected_unreliable;
        self.g1_rejected_regime_write += o.g1_rejected_regime_write;

        self.g2_targets_considered += o.g2_targets_considered;
        self.g2_at2_exact_exits += o.g2_at2_exact_exits;
        self.g2_at1_empty_exits += o.g2_at1_empty_exits;
        self.g2_policy_ambiguity_skips += o.g2_policy_ambiguity_skips;
        self.g2_regime_read_skips += o.g2_regime_read_skips;
        self.g2_budget_skips += o.g2_budget_skips;
        self.g2_at5_highconf_probes += o.g2_at5_highconf_probes;
        self.g2_queries_executed += o.g2_queries_executed;

        self.g3_stage1_aq0_exits += o.g3_stage1_aq0_exits;
        self.g3_stage2_alias_exits += o.g3_stage2_alias_exits;
        self.g3_stage3_full_escalations += o.g3_stage3_full_escalations;
        self.g3_postings_examined += o.g3_postings_examined;
        self.g3_budget_truncations += o.g3_budget_truncations;
        self.g3_rels_derived += o.g3_rels_derived;
        for i in 0..8 {
            self.g3_rels_by_rule[i] += o.g3_rels_by_rule[i];
        }
        self.g3_c4_f1_edges += o.g3_c4_f1_edges;
        self.g3_c4_f2_edges += o.g3_c4_f2_edges;

        self.g4_bundles_evaluated += o.g4_bundles_evaluated;
        self.g4_preserved_frozen += o.g4_preserved_frozen;
        self.g4_abstained_conflict += o.g4_abstained_conflict;
        self.g4_abstained_corroboration += o.g4_abstained_corroboration;
        self.g4_interventions_applied += o.g4_interventions_applied;
        self.g4_at5_contradiction_overrides += o.g4_at5_contradiction_overrides;
        self.g4_dispositions_changed += o.g4_dispositions_changed;
        self.g4_physical_groups_total += o.g4_physical_groups_total;
        self.g4_cross_class_contested_groups += o.g4_cross_class_contested_groups;

        self.sum_peak_bytes += o.sum_peak_bytes;
        self.max_peak_bytes = self.max_peak_bytes.max(o.max_peak_bytes);
        self.sum_witness_only_bytes += o.sum_witness_only_bytes;
        self.max_witness_only_bytes = self.max_witness_only_bytes.max(o.max_witness_only_bytes);
    }

    pub fn mean_peak_bytes(&self) -> f64 {
        if self.docs_processed == 0 {
            0.0
        } else {
            self.sum_peak_bytes as f64 / self.docs_processed as f64
        }
    }

    pub fn mean_witness_only_bytes(&self) -> f64 {
        if self.docs_processed == 0 {
            0.0
        } else {
            self.sum_witness_only_bytes as f64 / self.docs_processed as f64
        }
    }

    pub fn to_json(&self) -> Json {
        let mut by_rule = Json::obj();
        for r in AcquisitionRule::ALL {
            by_rule = by_rule.put(r.as_str(), self.g3_rels_by_rule[r as usize]);
        }
        Json::obj()
            .put("docs_processed", self.docs_processed)
            .put("total_p6_candidates", self.total_p6_candidates)
            .put("admitted_post_bc1", self.admitted_post_bc1)
            .put("g1_considered", self.g1_considered)
            .put("g1_admitted", self.g1_admitted)
            .put("g1_rejected_unreliable", self.g1_rejected_unreliable)
            .put("g1_rejected_regime_write", self.g1_rejected_regime_write)
            .put("g2_targets_considered", self.g2_targets_considered)
            .put("g2_at2_exact_exits", self.g2_at2_exact_exits)
            .put("g2_at1_empty_exits", self.g2_at1_empty_exits)
            .put("g2_policy_ambiguity_skips", self.g2_policy_ambiguity_skips)
            .put("g2_regime_read_skips", self.g2_regime_read_skips)
            .put("g2_budget_skips", self.g2_budget_skips)
            .put("g2_at5_highconf_probes", self.g2_at5_highconf_probes)
            .put("g2_queries_executed", self.g2_queries_executed)
            .put("g3_stage1_aq0_exits", self.g3_stage1_aq0_exits)
            .put("g3_stage2_alias_exits", self.g3_stage2_alias_exits)
            .put("g3_stage3_full_escalations", self.g3_stage3_full_escalations)
            .put("g3_postings_examined", self.g3_postings_examined)
            .put("g3_budget_truncations", self.g3_budget_truncations)
            .put("g3_rels_derived", self.g3_rels_derived)
            .put("g3_rels_by_rule", by_rule)
            .put("g3_c4_f1_edges", self.g3_c4_f1_edges)
            .put("g3_c4_f2_edges", self.g3_c4_f2_edges)
            .put("g4_bundles_evaluated", self.g4_bundles_evaluated)
            .put("g4_preserved_frozen", self.g4_preserved_frozen)
            .put("g4_abstained_conflict", self.g4_abstained_conflict)
            .put("g4_abstained_corroboration", self.g4_abstained_corroboration)
            .put("g4_interventions_applied", self.g4_interventions_applied)
            .put("g4_at5_contradiction_overrides", self.g4_at5_contradiction_overrides)
            .put("g4_dispositions_changed", self.g4_dispositions_changed)
            .put("g4_physical_groups_total", self.g4_physical_groups_total)
            .put("g4_cross_class_contested_groups", self.g4_cross_class_contested_groups)
            .put("mean_peak_bytes", self.mean_peak_bytes())
            .put("max_peak_bytes", self.max_peak_bytes)
            .put("mean_witness_only_bytes", self.mean_witness_only_bytes())
            .put("max_witness_only_bytes", self.max_witness_only_bytes)
    }
}

/// Output of executing `AttentionController` on one `OperationalDocument`.
#[derive(Clone, Debug)]
pub struct AttentionDocumentOutput {
    pub doc_id: String,
    pub post_candidates: Vec<PostCorrectionCandidate>,
    pub trace: AttentionGateTrace,
    pub regime_telemetry: ObservableRegimeTelemetry,
    pub final_regime_decision: ObservableRegimeGateDecision,
}

// ============================================================================
// 3. Bounded Stage C4 Deterministic Residual Acquisition (`<= 2` Families)
// ============================================================================

#[inline]
fn is_c4_stopword(s: &str) -> bool {
    matches!(
        s,
        "the"
            | "a"
            | "an"
            | "of"
            | "in"
            | "on"
            | "at"
            | "to"
            | "for"
            | "by"
            | "with"
            | "from"
            | "and"
            | "or"
            | "but"
            | "is"
            | "was"
            | "are"
            | "were"
            | "be"
            | "been"
            | "it"
            | "its"
            | "he"
            | "him"
            | "his"
            | "she"
            | "her"
            | "they"
            | "them"
            | "their"
            | "this"
            | "that"
            | "these"
            | "those"
            | "who"
            | "which"
            | "what"
            | "where"
            | "when"
            | "new"
            | "old"
            | "north"
            | "south"
            | "east"
            | "west"
            | "first"
            | "second"
            | "national"
            | "international"
            | "general"
            | "central"
            | "united"
            | "great"
            | "american"
            | "british"
            | "french"
            | "german"
    )
}

#[inline]
fn is_c4_generic_head(s: &str) -> bool {
    matches!(
        s,
        "bank"
            | "university"
            | "college"
            | "institute"
            | "school"
            | "city"
            | "state"
            | "republic"
            | "kingdom"
            | "county"
            | "province"
            | "town"
            | "village"
            | "island"
            | "islands"
            | "river"
            | "lake"
            | "mount"
            | "mountain"
            | "company"
            | "corporation"
            | "group"
            | "party"
            | "ministry"
            | "department"
            | "office"
            | "agency"
            | "board"
            | "committee"
            | "commission"
            | "association"
            | "foundation"
            | "society"
            | "hospital"
            | "museum"
            | "church"
            | "cathedral"
            | "station"
            | "airport"
            | "park"
            | "street"
            | "road"
            | "war"
            | "act"
            | "law"
            | "treaty"
            | "league"
            | "club"
            | "team"
            | "cup"
            | "award"
            | "prize"
    )
}

#[inline]
fn is_c4_title_or_det(w_lower: &str) -> bool {
    matches!(
        w_lower.trim_end_matches('.'),
        "the"
            | "dr"
            | "mr"
            | "mrs"
            | "ms"
            | "miss"
            | "prof"
            | "professor"
            | "pres"
            | "president"
            | "sen"
            | "senator"
            | "rep"
            | "representative"
            | "gov"
            | "governor"
            | "gen"
            | "general"
            | "col"
            | "colonel"
            | "capt"
            | "captain"
            | "lt"
            | "lieutenant"
            | "maj"
            | "major"
            | "sir"
            | "lord"
            | "lady"
            | "king"
            | "queen"
            | "prince"
            | "princess"
            | "judge"
            | "justice"
            | "mayor"
            | "minister"
            | "director"
            | "chief"
            | "rev"
            | "reverend"
            | "father"
            | "saint"
            | "st"
    )
}

#[inline]
fn starts_uppercase_alpha(s: &str) -> bool {
    s.chars()
        .find(|c| c.is_alphabetic())
        .is_some_and(|c| c.is_uppercase())
}

/// Strip leading title/honorific or `"The "` determiner to produce a deterministic core surface
/// (e.g. `"Dr. Elena Vance"` -> `"elena vance"`, `"The New York Times"` -> `"new york times"`).
pub fn extract_c4_f1_stripped_title_core(surface: &str) -> Option<String> {
    let trimmed = surface.trim();
    let words: Vec<&str> = trimmed.split_whitespace().collect();
    if words.len() < 2 {
        return None;
    }
    let mut start = 0usize;
    while start + 1 < words.len() && is_c4_title_or_det(&words[start].to_ascii_lowercase()) {
        start += 1;
    }
    if start == 0 {
        return None;
    }
    let rem = &words[start..];
    if rem.is_empty() || !starts_uppercase_alpha(rem[0]) {
        return None;
    }
    let core = rem.join(" ").to_ascii_lowercase();
    if core.len() < 4 || is_c4_stopword(&core) || is_c4_generic_head(&core) {
        return None;
    }
    // Single remaining token must be capitalized and >= 4 chars (or multi-token proper core)
    if rem.len() == 1 && (rem[0].len() < 4 || !rem[0].chars().all(|c| c.is_alphabetic() || c == '-' || c == '\'')) {
        return None;
    }
    Some(core)
}

/// Check if an inter-span gap in the same sentence is an explicit appositive/alias introduction cue
/// (strictly forbidding prepositions `of/in/at/for/to/from/with/by` to avoid cross-entity leakage).
#[inline]
pub fn is_c4_f1_explicit_appositive_gap(gap_raw: &str) -> bool {
    let g = gap_raw.trim().to_ascii_lowercase();
    let normalized = g
        .trim_start_matches(|c: char| matches!(c, ',' | ';' | '(' | '-' | '—' | '–'))
        .trim();
    matches!(
        normalized,
        "also known as"
            | "known as"
            | "formerly"
            | "formerly known as"
            | "previously"
            | "previously known as"
            | "née"
            | "nee"
            | "born"
            | "nicknamed"
            | "styled"
            | "called"
            | "i.e."
            | "ie"
            | "namely"
            | "alias"
            | "a.k.a."
            | "aka"
            | "or simply"
            | "better known as"
            | "commonly known as"
            | "officially"
            | "officially known as"
            | "originally"
            | "originally named"
            | "later renamed"
            | "renamed"
    )
}

/// Family 1 (`C4_F1_EXPLICIT_APPOSITIVE_INTRO`):
/// 1. Explicit identity/appositive introduction cues within the same sentence (`"X, also known as Y"`,
///    `"X, formerly Y"`, `"X, née Y"`, etc.).
/// 2. Explicit title/determiner-stripped exact coreference (`"Dr. Elena Vance"` <-> `"Elena Vance"`,
///    `"The New York Times"` <-> `"New York Times"`, `"President Lincoln"` <-> `"Lincoln"`).
pub fn acquire_c4_f1_appositive_intro_edges(
    doc: &OperationalDocument,
    mode: ExecutionMode,
    min_witness_q: f64,
) -> Vec<OperationalRelationship> {
    let mut out = Vec::new();
    let mut seen: HashSet<(usize, usize)> = HashSet::new();
    let mut next_id = 10_000_001u64;

    let admitted: Vec<usize> = doc
        .candidates
        .iter()
        .enumerate()
        .filter(|(_, c)| c.admitted_post_bc1)
        .map(|(i, _)| i)
        .collect();

    let is_valid_src = |idx: usize| -> bool {
        let c = &doc.candidates[idx];
        c.admitted_post_bc1
            && c.q >= min_witness_q
            && matches!(
                c.frozen_disposition,
                RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityOutOfOntology
            )
    };

    let mut push_pair = |src: usize, tgt: usize, rule_name: &'static str, strength: f64, key: String| {
        if src == tgt || !is_valid_src(src) {
            return;
        }
        let sc = &doc.candidates[src];
        let tc = &doc.candidates[tgt];
        if sc.overlaps(tc) {
            return;
        }
        if mode == ExecutionMode::CausalPrefixOnly && sc.end_byte > tc.start_byte {
            return;
        }
        if !seen.insert((src, tgt)) {
            return;
        }
        let s_dist = (sc.sentence_id as isize - tc.sentence_id as isize).unsigned_abs();
        let p_dist = (sc.paragraph_id as isize - tc.paragraph_id as isize).unsigned_abs();
        out.push(OperationalRelationship {
            rel_id: next_id,
            source_cand_idx: src,
            target_cand_idx: tgt,
            rule: AcquisitionRule::Aq3IntroDefinition,
            origin: RelationshipOrigin::AppositiveCopularPattern,
            authority_class: OperationalAuthorityClass::DeterministicSyntacticCue,
            derivation_rule: rule_name,
            strength,
            sentence_distance: s_dist,
            paragraph_distance: p_dist,
            causal_for_target: sc.end_byte <= tc.start_byte,
            binding_key: key,
        });
        next_id += 1;
    };

    // 1a. Same-sentence explicit appositive/alias intro cues
    for a_pos in 0..admitted.len() {
        let i = admitted[a_pos];
        let ci = &doc.candidates[i];
        if !starts_uppercase_alpha(&ci.surface) {
            continue;
        }
        for &j in &admitted[(a_pos + 1)..] {
            let cj = &doc.candidates[j];
            if cj.sentence_id != ci.sentence_id {
                if cj.sentence_id > ci.sentence_id {
                    break;
                }
                continue;
            }
            if cj.start_byte <= ci.end_byte {
                continue;
            }
            if cj.start_byte > ci.end_byte + 36 {
                break;
            }
            if !starts_uppercase_alpha(&cj.surface) {
                continue;
            }
            let gap = doc
                .text
                .get(ci.end_byte as usize..cj.start_byte as usize)
                .unwrap_or("");
            if is_c4_f1_explicit_appositive_gap(gap) {
                let k = format!(
                    "c4f1_intro:{}<->{}",
                    canonical_surface_key(&ci.surface),
                    canonical_surface_key(&cj.surface)
                );
                push_pair(i, j, "C4_F1_EXPLICIT_APPOSITIVE_INTRO", 0.84, k.clone());
                if mode == ExecutionMode::OfflineSymmetric {
                    push_pair(j, i, "C4_F1_EXPLICIT_APPOSITIVE_INTRO", 0.84, k);
                }
            }
        }
    }

    // 1b. Title / leading-determiner stripped exact coreference
    let mut by_canonical: HashMap<String, Vec<usize>> = HashMap::new();
    let mut by_stripped: HashMap<String, Vec<usize>> = HashMap::new();
    for &idx in &admitted {
        let c = &doc.candidates[idx];
        let canon = canonical_surface_key(&c.surface);
        if canon.len() >= 4 && starts_uppercase_alpha(&c.surface) {
            by_canonical.entry(canon).or_default().push(idx);
        }
        if let Some(core) = extract_c4_f1_stripped_title_core(&c.surface) {
            by_stripped.entry(core).or_default().push(idx);
        }
    }
    for (core, titled_list) in &by_stripped {
        if let Some(plain_list) = by_canonical.get(core) {
            // Bounded fanout guard (avoid huge generic buckets)
            if titled_list.len() * plain_list.len() > 256 {
                continue;
            }
            for &ti in titled_list {
                for &pi in plain_list {
                    if ti == pi {
                        continue;
                    }
                    let k = format!("c4f1_titlecore:{core}");
                    push_pair(ti, pi, "C4_F1_TITLE_OR_DET_CORE", 0.86, k.clone());
                    push_pair(pi, ti, "C4_F1_TITLE_OR_DET_CORE", 0.82, k);
                }
            }
        }
    }

    out
}

/// Extract narrow structural head-alias key(s) for Family 2 (`C4_F2_NARROW_STRUCTURAL_HEAD_ALIAS`):
/// - `"{Head} of {Core}"` <-> `"{Core} {Head}"` (same structural head noun: `bank`, `university`,
///   `college`, `institute`, `school`, `city`, `state`, `republic`, `kingdom`, `department`,
///   `ministry`, `museum`, `hospital`, `county`, `province`) -> canonical `"{core}::{head}"`!
/// - Narrow legal org suffix stripping: `"{Core} Inc."` / `"Corp."` / `"Corporation"` / `"Ltd."` /
///   `"LLC"` / `"PLC"` / `"Co."` <-> `"{Core}"` (only capitalized non-generic core `>= 4` chars).
/// - Narrow geographic prefix stripping: `"Mount {Core}"` / `"Mt. {Core}"` <-> `"{Core}"`
///   (only capitalized non-generic core `>= 4` chars).
pub fn extract_c4_f2_structural_alias_keys(surface: &str) -> Vec<(String, bool)> {
    let trimmed = surface.trim();
    if !starts_uppercase_alpha(trimmed) {
        return Vec::new();
    }
    let mut raw_words: Vec<&str> = trimmed
        .split_whitespace()
        .map(|w| w.trim_matches(|c: char| matches!(c, ',' | ';' | ':' | '"' | '\'')))
        .filter(|w| !w.is_empty())
        .collect();
    if raw_words.is_empty() {
        return Vec::new();
    }
    if raw_words.len() >= 2 && raw_words[0].eq_ignore_ascii_case("the") {
        raw_words.remove(0);
    }

    let mut keys: Vec<(String, bool)> = Vec::new(); // (key, is_expanded_form)

    const STRUCTURAL_HEADS: &[&str] = &[
        "bank",
        "university",
        "college",
        "institute",
        "school",
        "city",
        "state",
        "republic",
        "kingdom",
        "department",
        "ministry",
        "museum",
        "hospital",
        "county",
        "province",
    ];
    const LEGAL_SUFFIXES: &[&str] = &[
        "inc",
        "corp",
        "corporation",
        "ltd",
        "limited",
        "llc",
        "plc",
        "co",
        "company",
    ];

    // Pattern A: "{Head} of {Core}" <-> "{Core} {Head}"
    if raw_words.len() >= 3 && raw_words[1].eq_ignore_ascii_case("of") {
        let head_l = raw_words[0].to_ascii_lowercase();
        if STRUCTURAL_HEADS.contains(&head_l.as_str()) {
            let mut core_slice = &raw_words[2..];
            if core_slice.len() >= 2 && core_slice[0].eq_ignore_ascii_case("the") {
                core_slice = &core_slice[1..];
            }
            if !core_slice.is_empty() && starts_uppercase_alpha(core_slice[0]) {
                let core = core_slice.join(" ").to_ascii_lowercase();
                if core.len() >= 4 && !is_c4_stopword(&core) && !is_c4_generic_head(&core) {
                    keys.push((format!("headinv:{core}::{head_l}"), true));
                }
            }
        }
    }
    if raw_words.len() >= 2 {
        let last_l = raw_words[raw_words.len() - 1].to_ascii_lowercase();
        if STRUCTURAL_HEADS.contains(&last_l.as_str()) {
            let core_slice = &raw_words[..raw_words.len() - 1];
            if !core_slice.is_empty() && starts_uppercase_alpha(core_slice[0]) {
                let core = core_slice.join(" ").to_ascii_lowercase();
                if core.len() >= 4 && !is_c4_stopword(&core) && !is_c4_generic_head(&core) {
                    keys.push((format!("headinv:{core}::{last_l}"), false));
                }
            }
        }
    }

    // Pattern B: "{Core} Inc./Corp./Ltd./LLC/PLC" <-> "{Core}"
    if raw_words.len() >= 2 {
        let last_clean = raw_words[raw_words.len() - 1]
            .trim_end_matches('.')
            .to_ascii_lowercase();
        if LEGAL_SUFFIXES.contains(&last_clean.as_str()) {
            let core_slice = &raw_words[..raw_words.len() - 1];
            if !core_slice.is_empty() && starts_uppercase_alpha(core_slice[0]) {
                let core = core_slice.join(" ").to_ascii_lowercase();
                if core.len() >= 4 && !is_c4_stopword(&core) && !is_c4_generic_head(&core) {
                    keys.push((format!("orglegal:{core}"), true));
                }
            }
        }
    }

    // Pattern C: Narrow geographic prefix ("Mount/Mt./Lake/River/Fort/Port/Cape/Saint/St. {Core}") <-> "{Core}"
    if raw_words.len() >= 2 {
        let first_clean = raw_words[0].trim_end_matches('.').to_ascii_lowercase();
        if matches!(
            first_clean.as_str(),
            "mount" | "mt" | "lake" | "river" | "fort" | "port" | "cape" | "saint" | "st"
        ) {
            let core_slice = &raw_words[1..];
            if !core_slice.is_empty() && starts_uppercase_alpha(core_slice[0]) {
                let core = core_slice.join(" ").to_ascii_lowercase();
                if core.len() >= 4 && !is_c4_stopword(&core) && !is_c4_generic_head(&core) {
                    keys.push((format!("geopref:{core}"), true));
                }
            }
        }
    }

    // Pattern D: Narrow geographic suffix ("{Core} City/County/Island/River/Lake/Street/Avenue") <-> "{Core}"
    if raw_words.len() >= 2 {
        let last_clean = raw_words[raw_words.len() - 1]
            .trim_end_matches('.')
            .to_ascii_lowercase();
        if matches!(
            last_clean.as_str(),
            "city" | "county" | "island" | "river" | "lake" | "street" | "avenue"
        ) {
            let core_slice = &raw_words[..raw_words.len() - 1];
            if !core_slice.is_empty() && starts_uppercase_alpha(core_slice[0]) {
                let core = core_slice.join(" ").to_ascii_lowercase();
                if core.len() >= 4 && !is_c4_stopword(&core) && !is_c4_generic_head(&core) {
                    keys.push((format!("geopref:{core}"), true));
                }
            }
        }
    }

    keys
}

/// Family 2 (`C4_F2_NARROW_STRUCTURAL_HEAD_ALIAS`):
/// Links capitalized multi-token structural head aliases while strictly preserving `AQ7` conflict guard.
pub fn acquire_c4_f2_structural_head_alias_edges(
    doc: &OperationalDocument,
    mode: ExecutionMode,
    min_witness_q: f64,
) -> Vec<OperationalRelationship> {
    let mut out = Vec::new();
    let mut seen: HashSet<(usize, usize)> = HashSet::new();
    let mut next_id = 20_000_001u64;

    let admitted: Vec<usize> = doc
        .candidates
        .iter()
        .enumerate()
        .filter(|(_, c)| c.admitted_post_bc1)
        .map(|(i, _)| i)
        .collect();

    let is_valid_src = |idx: usize| -> bool {
        let c = &doc.candidates[idx];
        c.admitted_post_bc1
            && c.q >= min_witness_q
            && matches!(
                c.frozen_disposition,
                RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityOutOfOntology
            )
    };

    let mut headinv_buckets: HashMap<String, Vec<(usize, bool)>> = HashMap::new();
    let mut orglegal_expanded: HashMap<String, Vec<usize>> = HashMap::new();
    let mut geopref_expanded: HashMap<String, Vec<usize>> = HashMap::new();
    let mut plain_cap_buckets: HashMap<String, Vec<usize>> = HashMap::new();

    for &idx in &admitted {
        let c = &doc.candidates[idx];
        if !starts_uppercase_alpha(&c.surface) {
            continue;
        }
        let canon = canonical_surface_key(&c.surface);
        let canon_no_the = canon.strip_prefix("the ").unwrap_or(&canon);
        if canon_no_the.len() >= 4 && !is_c4_stopword(canon_no_the) && !is_c4_generic_head(canon_no_the) {
            plain_cap_buckets
                .entry(canon_no_the.to_string())
                .or_default()
                .push(idx);
        }
        for (key, is_exp) in extract_c4_f2_structural_alias_keys(&c.surface) {
            if let Some(rest) = key.strip_prefix("headinv:") {
                headinv_buckets
                    .entry(rest.to_string())
                    .or_default()
                    .push((idx, is_exp));
            } else if let Some(rest) = key.strip_prefix("orglegal:") {
                orglegal_expanded
                    .entry(rest.to_string())
                    .or_default()
                    .push(idx);
            } else if let Some(rest) = key.strip_prefix("geopref:") {
                geopref_expanded
                    .entry(rest.to_string())
                    .or_default()
                    .push(idx);
            }
        }
    }

    let mut push_pair = |src: usize, tgt: usize, rule_name: &'static str, strength: f64, key: String| {
        if src == tgt || !is_valid_src(src) {
            return;
        }
        let sc = &doc.candidates[src];
        let tc = &doc.candidates[tgt];
        if sc.overlaps(tc) {
            return;
        }
        if sc.surface.eq_ignore_ascii_case(&tc.surface) {
            return;
        }
        if mode == ExecutionMode::CausalPrefixOnly && sc.end_byte > tc.start_byte {
            return;
        }
        if !seen.insert((src, tgt)) {
            return;
        }
        let s_dist = (sc.sentence_id as isize - tc.sentence_id as isize).unsigned_abs();
        let p_dist = (sc.paragraph_id as isize - tc.paragraph_id as isize).unsigned_abs();
        out.push(OperationalRelationship {
            rel_id: next_id,
            source_cand_idx: src,
            target_cand_idx: tgt,
            rule: AcquisitionRule::Aq2ExplicitAlias,
            origin: RelationshipOrigin::SuperEntityHeadCompatibility,
            authority_class: OperationalAuthorityClass::DeterministicPatternAlias,
            derivation_rule: rule_name,
            strength,
            sentence_distance: s_dist,
            paragraph_distance: p_dist,
            causal_for_target: sc.end_byte <= tc.start_byte,
            binding_key: key,
        });
        next_id += 1;
    };

    // 2a. Head-inversion pairs ("Bank of America" <-> "America Bank", "University of X" <-> "X University")
    for (k, items) in &headinv_buckets {
        if items.len() < 2 || items.len() > 24 {
            continue;
        }
        for &(i, exp_i) in items {
            for &(j, exp_j) in items {
                if i == j || exp_i == exp_j {
                    continue;
                }
                push_pair(
                    i,
                    j,
                    "C4_F2_HEAD_INVERSION_ALIAS",
                    0.85,
                    format!("c4f2_headinv:{k}"),
                );
            }
        }
    }

    // 2b. Legal org suffix pairs ("Acme Corp." <-> "Acme")
    for (core, exp_list) in &orglegal_expanded {
        if let Some(plain_list) = plain_cap_buckets.get(core) {
            if exp_list.len() * plain_list.len() > 144 {
                continue;
            }
            for &ei in exp_list {
                for &pi in plain_list {
                    push_pair(
                        ei,
                        pi,
                        "C4_F2_ORG_LEGAL_SUFFIX_ALIAS",
                        0.84,
                        format!("c4f2_orglegal:{core}"),
                    );
                    push_pair(
                        pi,
                        ei,
                        "C4_F2_ORG_LEGAL_SUFFIX_ALIAS",
                        0.80,
                        format!("c4f2_orglegal:{core}"),
                    );
                }
            }
        }
    }

    // 2c. Geographic prefix pairs ("Mount Everest" <-> "Everest")
    for (core, exp_list) in &geopref_expanded {
        if let Some(plain_list) = plain_cap_buckets.get(core) {
            if exp_list.len() * plain_list.len() > 144 {
                continue;
            }
            for &ei in exp_list {
                for &pi in plain_list {
                    push_pair(
                        ei,
                        pi,
                        "C4_F2_GEO_PREFIX_ALIAS",
                        0.82,
                        format!("c4f2_geopref:{core}"),
                    );
                    push_pair(
                        pi,
                        ei,
                        "C4_F2_GEO_PREFIX_ALIAS",
                        0.78,
                        format!("c4f2_geopref:{core}"),
                    );
                }
            }
        }
    }

    out
}

// ============================================================================
// 4. Unified 4-Gate `AttentionController` Execution Engine
// ============================================================================

/// Exact `SP7` ineligibility predicate (Binding Refinement 2):
/// Returns `true` iff frozen Pass-1 observables guarantee `Delta == 0` under `SP7` BEFORE
/// touching any witness postings (`0` decision diffs vs `AT0` / `DR7_SP7_RG3`).
#[inline]
pub fn is_exact_sp7_ineligible(
    target: &OperationalCandidate,
    sel_cfg: &EligibilityConfig,
    regime: &RegimeModulation,
) -> bool {
    if sel_cfg.policy == SelectivePolicy::Sp0None {
        return true;
    }
    if !target.admitted_post_bc1 {
        let can_rescue = sel_cfg.enable_admission_rescue
            && !target.bc1_suppressed
            && target.q >= sel_cfg.rescue_q_min;
        if !can_rescue {
            return true;
        }
    }
    if target.frozen_disposition == RecognitionDisposition::EntityOutOfOntology
        && !sel_cfg.allow_ooo_override
    {
        return true;
    }
    if sel_cfg.policy == SelectivePolicy::Sp7SelectivePreservation
        && !sel_cfg.enable_contradictory_override
    {
        if matches!(target.frozen_disposition, RecognitionDisposition::EntityTyped(_))
            && (target.best_type_prob >= (sel_cfg.preserve_tp_floor + regime.preserve_floor_shift)
                || target.type_margin() >= sel_cfg.preserve_margin_floor)
        {
            return true;
        }
    }
    false
}

/// Evaluate `AT5_CONTRADICTION_OVERRIDE` (`WC-NC38`) on a high-confidence frozen `EntityTyped`
/// target using `EvidenceDependencyGraph` (`PhysicalOccurrenceGroup`).
///
/// STRICTLY SEPARATE FROM EXACT `AT2`:
/// Fires ONLY when:
/// - Target is a confident frozen `EntityTyped(local_cls)` (`best_tp >= 0.68 || margin >= 0.35`),
/// - `EvidenceDependencyGraph` finds `>= min_independent_groups` (default `2`) independent physical
///   occurrence groups unanimously supporting `other_cls != local_cls`,
/// - Mean reliability `mean_cw >= min_mean_cw` (default `0.72`),
/// - Consensus share across all groups `>= min_consensus` (default `0.85`),
/// - At least one exact or alias (`AQ0..AQ2`) relation corroborates `other_cls`,
/// - Zero cross-class conflict among witness groups (runner-up / best < 0.15).
pub fn evaluate_at5_contradiction_override(
    target: &OperationalCandidate,
    bundle: &WitnessReadBundle,
    sel_cfg: &EligibilityConfig,
    regime: &RegimeModulation,
    scope_policy: ScopeRetentionPolicy,
    min_independent_groups: usize,
    min_mean_cw: f64,
    min_consensus: f64,
    override_alpha_scale: f64,
) -> (CandidateCorrectionDelta, EvidenceDependencyGraph, bool) {
    let read_cnt = bundle.witnesses.len();
    let (graph, _) = EvidenceDependencyGraph::from_witness_bundle(target, bundle, scope_policy);
    let RecognitionDisposition::EntityTyped(local_cls) = target.frozen_disposition else {
        return (
            CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
            graph,
            false,
        );
    };
    if graph.groups.is_empty() || graph.identity_hypotheses.is_empty() {
        return (
            CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
            graph,
            false,
        );
    }

    let mut class_weights = [0.0f64; 4];
    let mut class_corr = [0.0f64; 4];
    let mut class_uncontested_groups = [0usize; 4];
    let mut class_cw_sum = [0.0f64; 4];
    let mut class_has_exact_or_alias = [false; 4];
    let mut ooo_weight = 0.0f64;

    for grp in &graph.groups {
        ooo_weight += grp.effective_ooo_weight;
        for k in 0..4 {
            if grp.effective_class_weights[k] > 0.0 {
                class_weights[k] += grp.effective_class_weights[k];
                class_corr[k] += grp.fractional_class_corroboration[k];
                if !grp.has_cross_class_competition {
                    class_uncontested_groups[k] += 1;
                }
                let cls = EntityClass::from_index(k);
                let max_cw = grp
                    .members
                    .iter()
                    .filter(|m| m.disposition == RecognitionDisposition::EntityTyped(cls))
                    .map(|m| m.reliability_cw)
                    .fold(0.0f64, f64::max);
                class_cw_sum[k] += max_cw * grp.fractional_class_corroboration[k];
                if grp.members.iter().any(|m| {
                    m.disposition == RecognitionDisposition::EntityTyped(cls)
                        && matches!(
                            m.provenance.rel_rule,
                            AcquisitionRule::Aq0ExactSurface
                                | AcquisitionRule::Aq1CaseNormalized
                                | AcquisitionRule::Aq2ExplicitAlias
                        )
                }) {
                    class_has_exact_or_alias[k] = true;
                }
            }
        }
    }

    let mut best_k = 0usize;
    let mut second_k = 1usize;
    if class_weights[1] > class_weights[0] {
        best_k = 1;
        second_k = 0;
    }
    for k in 2..4 {
        if class_weights[k] > class_weights[best_k] {
            second_k = best_k;
            best_k = k;
        } else if class_weights[k] > class_weights[second_k] {
            second_k = k;
        }
    }
    let best_cls = EntityClass::from_index(best_k);
    let total_w: f64 = class_weights.iter().sum::<f64>() + ooo_weight;
    if total_w <= 1e-12 || best_cls == local_cls {
        return (
            CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
            graph,
            false,
        );
    }

    let consensus = class_weights[best_k] / total_w;
    let indep_corr = class_corr[best_k];
    let mean_cw = if indep_corr > 1e-9 {
        class_cw_sum[best_k] / indep_corr
    } else {
        0.0
    };
    let has_witness_conflict = class_weights[second_k] >= 0.15 * class_weights[best_k]
        || ooo_weight >= 0.15 * class_weights[best_k];

    let override_ok = !has_witness_conflict
        && indep_corr + 1e-9 >= min_independent_groups as f64
        && class_uncontested_groups[best_k] >= min_independent_groups
        && mean_cw >= min_mean_cw
        && consensus >= min_consensus
        && class_has_exact_or_alias[best_k];

    if !override_ok {
        return (
            CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, has_witness_conflict, true),
            graph,
            false,
        );
    }

    let g = (mean_cw * consensus * regime.gain_scale).clamp(0.0, 1.0);
    if g <= 1e-12 {
        return (
            CandidateCorrectionDelta::zero(target.cand_idx, read_cnt, false, true),
            graph,
            false,
        );
    }

    let eff_alpha = sel_cfg.alpha_type * override_alpha_scale;
    let mut dz_t = [0.0f64; 4];
    for k in 0..4 {
        let p_mem_k = class_weights[k] / total_w;
        dz_t[k] = eff_alpha * g * (p_mem_k - 0.25);
    }

    let delta = CandidateCorrectionDelta {
        cand_idx: target.cand_idx,
        g_entity: g,
        delta_z_e: 0.0,
        delta_z_t: dz_t,
        delta_z_u: 0.0,
        witness_count_read: read_cnt,
        witness_count_used: class_uncontested_groups[best_k],
        abstained_conflict: false,
        preserved_frozen: false,
        factor_summary: Some(WitnessFactorScores {
            c_w: mean_cw,
            r_tw: consensus,
            i_tw: 1.0,
            a_tw: -1.0,
        }),
        dominant_witness_class: Some(best_cls),
    };
    (delta, graph, true)
}

#[inline]
fn filter_bundle_for_stage(bundle: &WitnessReadBundle, stage: u8) -> WitnessReadBundle {
    let mut out = bundle.clone();
    out.witnesses = bundle
        .witnesses
        .iter()
        .filter(|rw| match stage {
            1 => rw.rel_rule == AcquisitionRule::Aq0ExactSurface,
            2 => matches!(
                rw.rel_rule,
                AcquisitionRule::Aq0ExactSurface
                    | AcquisitionRule::Aq1CaseNormalized
                    | AcquisitionRule::Aq2ExplicitAlias
            ),
            _ => true,
        })
        .cloned()
        .collect();
    if stage == 1 {
        out.has_aq7_conflict = false;
    }
    out
}

/// Apply `G3` progressive staged witness recruitment (`AT4`) over a target's candidate witnesses.
/// Returns `(selected_bundle, postings_examined, stage_exited)`.
fn apply_at4_progressive_stages(
    target: &OperationalCandidate,
    full_bundle: &WitnessReadBundle,
    stage1_min_unanimous: usize,
    stage1_min_mean_cw: f64,
    sel_cfg: &EligibilityConfig,
    regime: &RegimeModulation,
    scope_policy: ScopeRetentionPolicy,
) -> (WitnessReadBundle, u64, u8) {
    // Stage 1: AQ0 exact surface only
    let b1 = filter_bundle_for_stage(full_bundle, 1);
    let mut examined = b1.witnesses.len() as u64;
    if b1.witnesses.len() >= stage1_min_unanimous {
        let (g1, _) = EvidenceDependencyGraph::from_witness_bundle(target, &b1, scope_policy);
        // Check >=2 unanimous high-confidence same-class physical groups and zero bucket conflict
        let mut best_k = None;
        let mut unanimous = true;
        let mut cw_sum = 0.0;
        let mut grp_cnt = 0usize;
        for grp in &g1.groups {
            if grp.has_cross_class_competition || grp.effective_ooo_weight > 0.0 {
                unanimous = false;
                break;
            }
            if let Some(k) = (0..4).find(|&k| grp.effective_class_weights[k] > 0.0) {
                match best_k {
                    None => best_k = Some(k),
                    Some(bk) if bk != k => {
                        unanimous = false;
                        break;
                    }
                    _ => {}
                }
                let max_cw = grp
                    .members
                    .iter()
                    .map(|m| m.reliability_cw)
                    .fold(0.0f64, f64::max);
                cw_sum += max_cw;
                grp_cnt += 1;
            }
        }
        let bucket_conflict = full_bundle
            .competing_hypotheses
            .iter()
            .filter(|h| h.max_cw >= 0.55)
            .count()
            > 1;
        if unanimous
            && !bucket_conflict
            && grp_cnt >= stage1_min_unanimous
            && (cw_sum / grp_cnt.max(1) as f64) >= stage1_min_mean_cw
        {
            return (b1, examined, 1);
        }
    }

    // Stage 2: AQ0 + AQ1 + AQ2 + AQ7 conflict
    let b2 = filter_bundle_for_stage(full_bundle, 2);
    examined += b2.witnesses.len().saturating_sub(b1.witnesses.len()) as u64;
    if !b2.witnesses.is_empty() || b2.has_aq7_conflict {
        let out2 =
            compute_candidate_delta_with_provenance(target, &b2, sel_cfg, regime, scope_policy);
        if out2.delta.g_entity > 0.0 || out2.delta.abstained_conflict {
            return (b2, examined, 2);
        }
    }

    // Stage 3: Full AQ0..AQ7 structural escalation
    examined += full_bundle.witnesses.len().saturating_sub(b2.witnesses.len()) as u64;
    (full_bundle.clone(), examined, 3)
}

/// Apply `G3` posting budget cap (`AT6`) cleanly to a witness bundle.
fn apply_at6_posting_cap(
    bundle: &WitnessReadBundle,
    max_postings: usize,
) -> (WitnessReadBundle, u64, bool) {
    if bundle.witnesses.len() <= max_postings {
        return (bundle.clone(), bundle.witnesses.len() as u64, false);
    }
    let mut out = bundle.clone();
    out.witnesses.truncate(max_postings);
    (out, max_postings as u64, true)
}

/// Execute the complete 4-gate `AttentionController` (`G1 -> G2 -> G3 -> G4`) on one document.
#[allow(clippy::too_many_arguments)]
pub fn execute_attention_controller(
    doc: &OperationalDocument,
    cap: &ComposedCapsule,
    use_deferral: bool,
    cfg: &AttentionControllerConfig,
    expected_gen_id: &str,
    expected_gen_sha256: &str,
) -> Result<AttentionDocumentOutput, LifecycleViolation> {
    if doc.generation_id != expected_gen_id || doc.generation_sha256 != expected_gen_sha256 {
        return Err(LifecycleViolation::GenerationMismatch {
            expected_id: expected_gen_id.to_string(),
            actual_id: doc.generation_id.clone(),
            expected_sha256: expected_gen_sha256.to_string(),
            actual_sha256: doc.generation_sha256.clone(),
        });
    }

    let mut trace = AttentionGateTrace {
        docs_processed: 1,
        total_p6_candidates: doc.candidates.len() as u64,
        ..Default::default()
    };

    // Build RegisterConfig matching G3 acquisition & capacity bounds
    let base_acq = cfg.g3_compute.acq_cfg;
    let mut reg_cfg = RegisterConfig::for_comparator(cfg.reg_comparator, cfg.mode);
    reg_cfg.acq_cfg = base_acq;
    // Allow C4_F1 (Aq3IntroDefinition) and C4_F2 (Aq2ExplicitAlias) edges to pass register read filter
    // WITHOUT enabling legacy AQ3 during `acquire_witness_relationships_fast`!
    if cfg.g3_compute.c4.enable_f1_appositive_intro {
        reg_cfg.acq_cfg.aq3_intro = true;
    }
    if cfg.g3_compute.c4.enable_f2_narrow_structural_head_alias {
        reg_cfg.acq_cfg.aq2_alias = true;
    }
    reg_cfg.min_witness_q = cfg.g1_write.min_witness_q;

    let mut reg = ExactWitnessRegister::new(reg_cfg);

    // Acquire operational relationships strictly using `base_acq`, then append optional bounded C4 families (<= 2)
    let (mut rels, _acq_rep) = acquire_witness_relationships_fast(
        doc,
        &base_acq,
        reg_cfg.min_witness_q,
        cfg.g4_intervention.sel_cfg.enable_admission_rescue,
    );

    // If direct bucket fallback is disabled (DD4 narrow AQ0+AQ2+AQ7), strip any non-enabled rules
    // (already filtered by `reg_cfg.acq_cfg`)
    let mut c4_f1_cnt = 0u64;
    let mut c4_f2_cnt = 0u64;
    if cfg.g3_compute.c4.enable_f1_appositive_intro {
        let f1_edges = acquire_c4_f1_appositive_intro_edges(doc, cfg.mode, reg_cfg.min_witness_q);
        c4_f1_cnt = f1_edges.len() as u64;
        rels.extend(f1_edges);
    }
    if cfg.g3_compute.c4.enable_f2_narrow_structural_head_alias {
        let f2_edges =
            acquire_c4_f2_structural_head_alias_edges(doc, cfg.mode, reg_cfg.min_witness_q);
        c4_f2_cnt = f2_edges.len() as u64;
        rels.extend(f2_edges);
    }
    trace.g3_c4_f1_edges = c4_f1_cnt;
    trace.g3_c4_f2_edges = c4_f2_cnt;

    // Pre-index relationship counts per target for accurate G3 posting accounting
    let mut target_rel_counts = vec![0u32; doc.candidates.len()];
    let mut target_rel_rules: Vec<Vec<u8>> = vec![Vec::new(); doc.candidates.len()];
    for r in &rels {
        if r.target_cand_idx < target_rel_counts.len() {
            target_rel_counts[r.target_cand_idx] += 1;
            target_rel_rules[r.target_cand_idx].push(r.rule as u8);
        }
    }
    reg.load_relationships(&rels);

    // Compute offline observable regime telemetry once (for Offline mode), or maintain
    // strictly causal PrefixRegimeAccumulator (for CausalPrefixOnly mode).
    let offline_tel = if cfg.mode == ExecutionMode::OfflineSymmetric {
        if cfg.regime_cell == RegimeGateCell::RgC0 {
            ObservableRegimeTelemetry::default()
        } else {
            observe_document_regime(doc)
        }
    } else {
        ObservableRegimeTelemetry::default()
    };
    let offline_rg = ObservableRegimeGateDecision::from_telemetry(cfg.regime_cell, &offline_tel);

    // Helper: G1_WriteGate admissibility check
    let mut written_keys: HashSet<String> = HashSet::new();
    let admit_write = |c: &OperationalCandidate,
                           rg: &ObservableRegimeGateDecision,
                           reg: &mut ExactWitnessRegister,
                           wkeys: &mut HashSet<String>,
                           tr: &mut AttentionGateTrace| {
        if !c.admitted_post_bc1 {
            return;
        }
        if !matches!(
            c.frozen_disposition,
            RecognitionDisposition::EntityTyped(_) | RecognitionDisposition::EntityOutOfOntology
        ) {
            return;
        }
        tr.g1_considered += 1;
        let cw = WitnessEntry::compute_reliability_cw(c);
        if c.q < cfg.g1_write.min_witness_q || cw <= 0.0 {
            tr.g1_rejected_unreliable += 1;
            return;
        }
        let is_typed = matches!(c.frozen_disposition, RecognitionDisposition::EntityTyped(_));
        if is_typed && cw < cfg.g1_write.base_min_typed_cw {
            tr.g1_rejected_unreliable += 1;
            return;
        }
        if is_typed && cfg.g1_write.enable_regime_write_gate && cw < rg.write_min_typed_cw {
            tr.g1_rejected_regime_write += 1;
            return;
        }
        if reg.write_frozen_witness(c) {
            wkeys.insert(canonical_surface_key(&c.surface));
            tr.g1_admitted += 1;
        }
    };

    // Offline pre-pass: write all G1-admitted frozen Pass-1 witnesses
    if cfg.mode == ExecutionMode::OfflineSymmetric {
        for c in &doc.candidates {
            admit_write(c, &offline_rg, &mut reg, &mut written_keys, &mut trace);
        }
    }

    let mut prefix_acc = PrefixRegimeAccumulator::new();
    let mut deltas = Vec::with_capacity(doc.candidates.len());
    let mut doc_lookups_used = 0usize;

    let mut last_tel = offline_tel.clone();
    let mut last_rg = offline_rg;

    // Main target-evaluation loop (G2 -> G3 -> G4)
    for c in &doc.candidates {
        if c.admitted_post_bc1 {
            trace.admitted_post_bc1 += 1;
        }

        // Determine observable regime decision (strictly causal prefix-only in Causal mode!)
        let rg = if cfg.mode == ExecutionMode::CausalPrefixOnly {
            prefix_acc.advance_tokens_to_byte(doc, c.start_byte);
            let tel = prefix_acc.current_telemetry();
            let d = ObservableRegimeGateDecision::from_telemetry(cfg.regime_cell, &tel);
            last_tel = tel;
            last_rg = d;
            d
        } else {
            offline_rg
        };

        // Non-admitted candidates without admission rescue exit cleanly
        if !c.admitted_post_bc1 {
            deltas.push(CandidateCorrectionDelta::zero(c.cand_idx, 0, false, true));
            continue;
        }

        trace.g2_targets_considered += 1;

        let is_exact_inelig =
            is_exact_sp7_ineligible(c, &cfg.g4_intervention.sel_cfg, &rg.intervention_mod);
        let is_deferred = c.frozen_disposition == RecognitionDisposition::EntityTypeUnknown;
        let is_confident_typed = matches!(c.frozen_disposition, RecognitionDisposition::EntityTyped(_))
            && (c.best_type_prob
                >= (cfg.g4_intervention.sel_cfg.preserve_tp_floor
                    + rg.intervention_mod.preserve_floor_shift)
                || c.type_margin() >= cfg.g4_intervention.sel_cfg.preserve_margin_floor);

        // ---- G2_RetrievalGate ----
        let mut is_at5_highconf_probe = false;
        let skip_reason: Option<&'static str> = match cfg.g2_retrieval {
            RetrievalGatePolicy::At0FullReference => None,
            RetrievalGatePolicy::At1EmptyBucketExit => None, // checked right before bundle build
            RetrievalGatePolicy::At2ExactEligibilityExit
            | RetrievalGatePolicy::At4ProgressiveStaged { .. }
            | RetrievalGatePolicy::At7Composite => {
                if is_exact_inelig {
                    Some("AT2_EXACT")
                } else if rg.restrict_read_to_high_uncertainty
                    && !is_deferred
                    && c.type_margin() >= rg.read_max_margin
                {
                    Some("REGIME_READ")
                } else {
                    None
                }
            }
            RetrievalGatePolicy::At3AmbiguityRouting {
                max_tp_for_lookup,
                max_margin_for_lookup,
            } => {
                if is_exact_inelig {
                    Some("AT2_EXACT")
                } else if !is_deferred
                    && c.best_type_prob >= max_tp_for_lookup
                    && c.type_margin() >= max_margin_for_lookup
                {
                    Some("AT3_AMBIG")
                } else if rg.restrict_read_to_high_uncertainty
                    && !is_deferred
                    && c.type_margin() >= rg.read_max_margin
                {
                    Some("REGIME_READ")
                } else {
                    None
                }
            }
            RetrievalGatePolicy::At5ContradictionEscalation { .. } => {
                if c.frozen_disposition == RecognitionDisposition::EntityOutOfOntology {
                    Some("AT2_EXACT")
                } else if is_confident_typed {
                    is_at5_highconf_probe = true;
                    None
                } else if is_exact_inelig {
                    Some("AT2_EXACT")
                } else {
                    None
                }
            }
            RetrievalGatePolicy::At6BudgetStopped {
                max_lookups_per_doc,
                ..
            } => {
                if is_exact_inelig {
                    Some("AT2_EXACT")
                } else if doc_lookups_used >= max_lookups_per_doc {
                    Some("AT6_BUDGET")
                } else {
                    None
                }
            }
        };

        if let Some(reason) = skip_reason {
            match reason {
                "AT2_EXACT" => trace.g2_at2_exact_exits += 1,
                "AT3_AMBIG" => trace.g2_policy_ambiguity_skips += 1,
                "REGIME_READ" => trace.g2_regime_read_skips += 1,
                "AT6_BUDGET" => trace.g2_budget_skips += 1,
                _ => {}
            }
            deltas.push(CandidateCorrectionDelta::zero(c.cand_idx, 0, false, true));
            if cfg.mode == ExecutionMode::CausalPrefixOnly {
                admit_write(c, &rg, &mut reg, &mut written_keys, &mut trace);
                prefix_acc.observe_past_candidate(c);
            }
            continue;
        }

        // Check doc lookup cap if set via G3
        if let Some(max_l) = cfg.g3_compute.max_lookups_per_doc {
            if doc_lookups_used >= max_l {
                trace.g2_budget_skips += 1;
                deltas.push(CandidateCorrectionDelta::zero(c.cand_idx, 0, false, true));
                if cfg.mode == ExecutionMode::CausalPrefixOnly {
                    admit_write(c, &rg, &mut reg, &mut written_keys, &mut trace);
                    prefix_acc.observe_past_candidate(c);
                }
                continue;
            }
        }

        // AT1 exact empty-bucket exit check (only skip when ZERO incoming rels AND no direct bucket)
        let enable_at1 = !matches!(cfg.g2_retrieval, RetrievalGatePolicy::At0FullReference);
        let has_rels = target_rel_counts[c.cand_idx] > 0;
        let has_bucket = cfg.g3_compute.enable_direct_bucket_fallback
            && written_keys.contains(&canonical_surface_key(&c.surface));

        if enable_at1 && !has_rels && !has_bucket {
            trace.g2_at1_empty_exits += 1;
            deltas.push(CandidateCorrectionDelta::zero(c.cand_idx, 0, false, true));
            if cfg.mode == ExecutionMode::CausalPrefixOnly {
                admit_write(c, &rg, &mut reg, &mut written_keys, &mut trace);
                prefix_acc.observe_past_candidate(c);
            }
            continue;
        }

        // ---- G3_ComputeAllocationGate: Execute Query ----
        trace.g2_queries_executed += 1;
        doc_lookups_used += 1;
        if is_at5_highconf_probe {
            trace.g2_at5_highconf_probes += 1;
        }

        let raw_bundle = if cfg.g3_compute.enable_direct_bucket_fallback {
            reg.read_eligible_witnesses(c)
        } else {
            // DD4 narrow mode: do not pull non-relationship direct bucket fallback
            let mut b = reg.read_eligible_witnesses(c);
            b.witnesses.retain(|rw| rw.derivation_rule != "DR_DIRECT_KEY_BUCKET");
            b
        };

        // Record relationship derivations examined
        let raw_postings = (target_rel_counts[c.cand_idx] as u64).max(raw_bundle.witnesses.len() as u64);
        for &r_u8 in &target_rel_rules[c.cand_idx] {
            if (r_u8 as usize) < 8 {
                trace.g3_rels_by_rule[r_u8 as usize] += 1;
                trace.g3_rels_derived += 1;
            }
        }

        let (selected_bundle, postings_here) = match cfg.g2_retrieval {
            RetrievalGatePolicy::At4ProgressiveStaged {
                stage1_min_unanimous_witnesses,
                stage1_min_mean_cw,
            } => {
                let (sb, p, stg) = apply_at4_progressive_stages(
                    c,
                    &raw_bundle,
                    stage1_min_unanimous_witnesses,
                    stage1_min_mean_cw,
                    &cfg.g4_intervention.sel_cfg,
                    &rg.intervention_mod,
                    cfg.g4_intervention.scope_policy,
                );
                match stg {
                    1 => trace.g3_stage1_aq0_exits += 1,
                    2 => trace.g3_stage2_alias_exits += 1,
                    _ => trace.g3_stage3_full_escalations += 1,
                }
                (sb, p.max(1))
            }
            RetrievalGatePolicy::At6BudgetStopped {
                max_postings_per_cand,
                ..
            } => {
                let (sb, p, trunc) = apply_at6_posting_cap(&raw_bundle, max_postings_per_cand);
                if trunc || raw_postings > max_postings_per_cand as u64 {
                    trace.g3_budget_truncations += 1;
                }
                (sb, raw_postings.min(max_postings_per_cand as u64).max(p))
            }
            _ => {
                if let Some(max_p) = cfg.g3_compute.max_postings_per_cand {
                    let (sb, p, trunc) = apply_at6_posting_cap(&raw_bundle, max_p);
                    if trunc {
                        trace.g3_budget_truncations += 1;
                    }
                    (sb, raw_postings.min(max_p as u64).max(p))
                } else {
                    (raw_bundle, raw_postings)
                }
            }
        };
        trace.g3_postings_examined += postings_here;

        // ---- G4_InterventionGate ----
        trace.g4_bundles_evaluated += 1;
        let (delta, graph, at5_fired) = if is_at5_highconf_probe {
            if let RetrievalGatePolicy::At5ContradictionEscalation {
                min_independent_groups,
                min_mean_cw,
                min_consensus,
                override_alpha_scale,
            } = cfg.g2_retrieval
            {
                evaluate_at5_contradiction_override(
                    c,
                    &selected_bundle,
                    &cfg.g4_intervention.sel_cfg,
                    &rg.intervention_mod,
                    cfg.g4_intervention.scope_policy,
                    min_independent_groups,
                    min_mean_cw,
                    min_consensus,
                    override_alpha_scale,
                )
            } else {
                let p_out = compute_candidate_delta_with_provenance(
                    c,
                    &selected_bundle,
                    &cfg.g4_intervention.sel_cfg,
                    &rg.intervention_mod,
                    cfg.g4_intervention.scope_policy,
                );
                (p_out.delta, p_out.graph, false)
            }
        } else if cfg.g4_intervention.use_physical_occurrence_group {
            let p_out = compute_candidate_delta_with_provenance(
                c,
                &selected_bundle,
                &cfg.g4_intervention.sel_cfg,
                &rg.intervention_mod,
                cfg.g4_intervention.scope_policy,
            );
            (p_out.delta, p_out.graph, false)
        } else {
            let d = crate::eligibility::compute_candidate_delta(
                c,
                &selected_bundle,
                &cfg.g4_intervention.sel_cfg,
                &rg.intervention_mod,
            );
            (d, EvidenceDependencyGraph::default(), false)
        };

        trace.g4_physical_groups_total += graph.corroboration.total_physical_groups as u64;
        trace.g4_cross_class_contested_groups += graph.corroboration.contested_cross_class_groups as u64;

        if delta.g_entity > 0.0 {
            trace.g4_interventions_applied += 1;
            if at5_fired {
                trace.g4_at5_contradiction_overrides += 1;
            }
        } else if delta.abstained_conflict {
            trace.g4_abstained_conflict += 1;
        } else if !selected_bundle.witnesses.is_empty() {
            trace.g4_abstained_corroboration += 1;
            trace.g4_preserved_frozen += 1;
        } else {
            trace.g4_preserved_frozen += 1;
        }

        // Zero-evidence invariant check (E_entity == empty => Delta_entity == 0)
        debug_assert!(
            !selected_bundle.witnesses.is_empty()
                || (delta.g_entity == 0.0 && delta.delta_z_t == [0.0; 4] && delta.delta_z_e == 0.0)
        );
        deltas.push(delta);

        // Strictly causal post-evaluation write & prefix telemetry update
        if cfg.mode == ExecutionMode::CausalPrefixOnly {
            admit_write(c, &rg, &mut reg, &mut written_keys, &mut trace);
            prefix_acc.observe_past_candidate(c);
        }
    }

    let post_candidates = finalize_post_correction_decisions(&doc.candidates, &deltas, cap, use_deferral);
    for pc in &post_candidates {
        if pc.frozen_disposition != pc.post_disposition {
            trace.g4_dispositions_changed += 1;
        }
    }

    let acc = reg.memory_accounting();
    let peak_b = acc.peak_allocated_bytes;
    let wit_b = acc.struct_stack_bytes
        + acc.key_table_bytes
        + acc.witness_slots_bytes
        + acc.string_arena_bytes
        + acc.competing_slots_bytes;
    trace.sum_peak_bytes = peak_b as u64;
    trace.max_peak_bytes = peak_b;
    trace.sum_witness_only_bytes = wit_b as u64;
    trace.max_witness_only_bytes = wit_b;

    Ok(AttentionDocumentOutput {
        doc_id: doc.doc_id.clone(),
        post_candidates,
        trace,
        regime_telemetry: last_tel,
        final_regime_decision: last_rg,
    })
}

// ============================================================================
// 5. Post-Hoc Attention Regret & Pareto Dominance Helpers (Evaluator-Side Only)
// ============================================================================

/// Post-hoc Attention Regret metrics comparing a selective policy against full reference `AT0`.
#[derive(Clone, Debug, PartialEq)]
pub struct AttentionRegretSummary {
    pub arm_label: String,
    pub reference_label: String,
    /// `U_full - U_selective` in Joint F1 percentage points (negative = selective beat full!).
    pub joint_f1_regret_pp: f64,
    /// Net utility `U_net = (r - l) - (a - f) = net_tp - net_fp`.
    pub net_utility_full: i64,
    pub net_utility_selective: i64,
    pub net_utility_regret: i64,
    /// Damage-adjusted utility `U_dmg(lambda) = (r - l) - lambda * D`.
    pub damage_adj_regret_l05: f64,
    pub damage_adj_regret_l10: f64,
    /// Compute savings relative to full reference `AT0`.
    pub lookups_saved_pct: f64,
    pub postings_saved_pct: f64,
    pub rels_saved_pct: f64,
}

impl AttentionRegretSummary {
    #[allow(clippy::too_many_arguments)]
    pub fn compute(
        arm_label: impl Into<String>,
        reference_label: impl Into<String>,
        full_jf1_pct: f64,
        sel_jf1_pct: f64,
        full_rlaf: (usize, usize, usize, usize),
        sel_rlaf: (usize, usize, usize, usize),
        full_lookups: u64,
        sel_lookups: u64,
        full_postings: u64,
        sel_postings: u64,
        full_rels: u64,
        sel_rels: u64,
    ) -> Self {
        let u_net = |(r, l, a, f): (usize, usize, usize, usize)| -> i64 {
            (r as i64 - l as i64) - (a as i64 - f as i64)
        };
        let u_dmg = |(r, l, a, _f): (usize, usize, usize, usize), lam: f64| -> f64 {
            (r as f64 - l as f64) - lam * ((l + a) as f64)
        };
        let pct_saved = |full: u64, sel: u64| -> f64 {
            if full == 0 {
                0.0
            } else {
                (1.0 - (sel as f64 / full as f64)) * 100.0
            }
        };
        let u_f = u_net(full_rlaf);
        let u_s = u_net(sel_rlaf);
        Self {
            arm_label: arm_label.into(),
            reference_label: reference_label.into(),
            joint_f1_regret_pp: full_jf1_pct - sel_jf1_pct,
            net_utility_full: u_f,
            net_utility_selective: u_s,
            net_utility_regret: u_f - u_s,
            damage_adj_regret_l05: u_dmg(full_rlaf, 0.5) - u_dmg(sel_rlaf, 0.5),
            damage_adj_regret_l10: u_dmg(full_rlaf, 1.0) - u_dmg(sel_rlaf, 1.0),
            lookups_saved_pct: pct_saved(full_lookups, sel_lookups),
            postings_saved_pct: pct_saved(full_postings, sel_postings),
            rels_saved_pct: pct_saved(full_rels, sel_rels),
        }
    }

    pub fn to_json(&self) -> Json {
        Json::obj()
            .put("arm_label", self.arm_label.as_str())
            .put("reference_label", self.reference_label.as_str())
            .put("joint_f1_regret_pp", self.joint_f1_regret_pp)
            .put("net_utility_full", self.net_utility_full)
            .put("net_utility_selective", self.net_utility_selective)
            .put("net_utility_regret", self.net_utility_regret)
            .put("damage_adj_regret_lambda_0_5", self.damage_adj_regret_l05)
            .put("damage_adj_regret_lambda_1_0", self.damage_adj_regret_l10)
            .put("lookups_saved_pct", self.lookups_saved_pct)
            .put("postings_saved_pct", self.postings_saved_pct)
            .put("rels_saved_pct", self.rels_saved_pct)
    }
}

/// 3-objective Pareto point: maximize `utility` (Joint F1), minimize `cost` (bytes or postings),
/// minimize `damage` (`D = l + a`).
#[derive(Clone, Debug, PartialEq)]
pub struct ParetoPoint {
    pub id: String,
    pub utility: f64,
    pub cost: f64,
    pub damage: f64,
}

/// Return booleans indicating which points are Pareto non-dominated (`true` = on frontier).
pub fn pareto_non_dominated(points: &[ParetoPoint]) -> Vec<bool> {
    let n = points.len();
    let mut non_dom = vec![true; n];
    for i in 0..n {
        for j in 0..n {
            if i == j {
                continue;
            }
            let better_or_eq_u = points[j].utility >= points[i].utility - 1e-12;
            let better_or_eq_c = points[j].cost <= points[i].cost + 1e-12;
            let better_or_eq_d = points[j].damage <= points[i].damage + 1e-12;
            let strictly_better = (points[j].utility > points[i].utility + 1e-12)
                || (points[j].cost < points[i].cost - 1e-12)
                || (points[j].damage < points[i].damage - 1e-12);
            if better_or_eq_u && better_or_eq_c && better_or_eq_d && strictly_better {
                non_dom[i] = false;
                break;
            }
        }
    }
    non_dom
}

// ============================================================================
// 6. Controlled `WC-NC38` Fixture Suite (`AT2` Lossless vs `AT5` Contradiction)
// ============================================================================

#[derive(Clone, Debug)]
pub struct WcNc38FixtureOutcome {
    pub fixture_id: &'static str,
    pub description: &'static str,
    pub target_frozen_disp: RecognitionDisposition,
    pub at2_post_disp: RecognitionDisposition,
    pub at5_post_disp: RecognitionDisposition,
    pub at2_g: f64,
    pub at5_g: f64,
    pub at5_override_fired: bool,
    pub passed: bool,
}

fn make_synth_cand(
    idx: usize,
    sb: u32,
    eb: u32,
    sent_id: u32,
    surface: &str,
    disp: RecognitionDisposition,
    best_tp: f64,
    second_tp: f64,
) -> OperationalCandidate {
    let best_cls = match disp {
        RecognitionDisposition::EntityTyped(c) => c,
        _ => EntityClass::Person,
    };
    let mut r_probs = [(1.0 - best_tp - second_tp).max(0.01) / 2.0; 4];
    r_probs[best_cls.index()] = best_tp;
    r_probs[(best_cls.index() + 1) % 4] = second_tp;
    let mut z_t = [0.0; 4];
    for k in 0..4 {
        z_t[k] = r_probs[k].max(1e-6).ln();
    }
    OperationalCandidate {
        cand_idx: idx,
        start_byte: sb,
        end_byte: eb,
        tok_start: idx as u32 * 2,
        tok_end: idx as u32 * 2 + 1,
        sentence_id: sent_id,
        paragraph_id: 0,
        section_id: 0,
        surface: surface.to_string(),
        p6_origin_mask: 1,
        p6_pattern_id: 0,
        z_e: 2.0,
        q: 0.90,
        z_t,
        r_probs,
        z_u: 2.0,
        u: 0.90,
        best_type: best_cls,
        best_type_prob: best_tp,
        second_type_prob: second_tp,
        admitted_pre_bc1: true,
        bc1_suppressed: false,
        admitted_post_bc1: true,
        frozen_disposition: disp,
        feature_digest_u64: idx as u64 + 1,
        base_feat_count: 5,
        rf3_feat_count: 1,
        rf1_feat_count: 1,
    }
}

fn make_synth_rw(
    c: &OperationalCandidate,
    rule: AcquisitionRule,
    strength: f64,
    dist: usize,
) -> RetrievedWitness {
    let cw = WitnessEntry::compute_reliability_cw(c);
    RetrievedWitness {
        witness: WitnessEntry {
            cand_idx: c.cand_idx,
            start_byte: c.start_byte,
            end_byte: c.end_byte,
            sentence_id: c.sentence_id,
            paragraph_id: c.paragraph_id,
            section_id: c.section_id,
            surface_key: canonical_surface_key(&c.surface),
            frozen_disposition: c.frozen_disposition,
            frozen_q: c.q,
            frozen_u: c.u,
            frozen_r_probs: c.r_probs,
            frozen_best_type: c.best_type,
            frozen_best_tp: c.best_type_prob,
            frozen_second_tp: c.second_type_prob,
            reliability_cw: cw,
            write_seq: c.cand_idx as u64 + 1,
        },
        rel_rule: rule,
        rel_origin: RelationshipOrigin::ExactSurfaceMatch,
        derivation_rule: "WC_NC38_FIXTURE",
        rel_strength_rtw: strength,
        sentence_distance: dist,
        paragraph_distance: 0,
        recency_weight: 1.0 / (1.0 + 0.05 * dist as f64),
        key_competing_hypotheses: 1,
    }
}

/// Run the 5 controlled `WC-NC38` high-confidence contradiction fixtures comparing lossless `AT2`
/// against changed-policy `AT5_CONTRADICTION_OVERRIDE`.
pub fn run_wc_nc38_controlled_suite(cap: &ComposedCapsule) -> Vec<WcNc38FixtureOutcome> {
    let sel_cfg = EligibilityConfig::default_for(SelectivePolicy::Sp7SelectivePreservation);
    let regime = RegimeModulation::default();
    let scope = ScopeRetentionPolicy::CompetingBindingRetention;

    let mut results = Vec::new();

    // Helper to finalize a single target delta into PostDisposition
    let eval_pair = |target: &OperationalCandidate,
                     bundle: &WitnessReadBundle|
     -> (RecognitionDisposition, f64, RecognitionDisposition, f64, bool) {
        // AT2: lossless SP7 skips confident targets -> Delta = 0
        let at2_delta = if is_exact_sp7_ineligible(target, &sel_cfg, &regime) {
            CandidateCorrectionDelta::zero(target.cand_idx, 0, false, true)
        } else {
            compute_candidate_delta_with_provenance(target, bundle, &sel_cfg, &regime, scope).delta
        };
        // AT5: probes confident target with PhysicalOccurrenceGroup contradiction guard
        let (at5_delta, _, fired) = evaluate_at5_contradiction_override(
            target, bundle, &sel_cfg, &regime, scope, 2, 0.72, 0.85, 1.50,
        );
        let p_at2 = finalize_post_correction_decisions(
            std::slice::from_ref(target),
            std::slice::from_ref(&at2_delta),
            cap,
            true,
        );
        let p_at5 = finalize_post_correction_decisions(
            std::slice::from_ref(target),
            std::slice::from_ref(&at5_delta),
            cap,
            true,
        );
        (
            p_at2[0].post_disposition,
            at2_delta.g_entity,
            p_at5[0].post_disposition,
            at5_delta.g_entity,
            fired,
        )
    };

    // Fixture 1: Positive Control — High-confidence WRONG target (Place, p=0.78) + 2 disjoint
    // unanimous high-reliability remote witnesses (Person, c_w >= 0.80)
    {
        let tgt = make_synth_cand(
            0,
            100,
            106,
            4,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.78,
            0.14,
        );
        let w1 = make_synth_cand(
            1,
            0,
            10,
            0,
            "Dr. Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.88,
            0.06,
        );
        let w2 = make_synth_cand(
            2,
            40,
            46,
            2,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.86,
            0.07,
        );
        let bundle = WitnessReadBundle {
            witnesses: vec![
                make_synth_rw(&w1, AcquisitionRule::Aq2ExplicitAlias, 0.88, 4),
                make_synth_rw(&w2, AcquisitionRule::Aq0ExactSurface, 1.0, 2),
            ],
            competing_hypotheses: Vec::new(),
            has_aq7_conflict: false,
            oof_doc_stats: None,
            raw_eligible_count: 2,
            truncated_by_k_read: false,
        };
        let (d2, g2, d5, g5, fired) = eval_pair(&tgt, &bundle);
        let passed = d2 == RecognitionDisposition::EntityTyped(EntityClass::Place)
            && g2 == 0.0
            && d5 == RecognitionDisposition::EntityTyped(EntityClass::Person)
            && fired;
        results.push(WcNc38FixtureOutcome {
            fixture_id: "WC_NC38_POS_01",
            description: "High-conf WRONG Place (p=0.78) corrected to Person by 2 disjoint unanimous witnesses",
            target_frozen_disp: tgt.frozen_disposition,
            at2_post_disp: d2,
            at5_post_disp: d5,
            at2_g: g2,
            at5_g: g5,
            at5_override_fired: fired,
            passed,
        });
    }

    // Fixture 2: Negative Control — Single contradicting witness (count=1 < 2) MUST NOT override
    {
        let tgt = make_synth_cand(
            0,
            100,
            106,
            4,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.80,
            0.10,
        );
        let w1 = make_synth_cand(
            1,
            0,
            6,
            0,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.88,
            0.06,
        );
        let bundle = WitnessReadBundle {
            witnesses: vec![make_synth_rw(&w1, AcquisitionRule::Aq0ExactSurface, 1.0, 4)],
            competing_hypotheses: Vec::new(),
            has_aq7_conflict: false,
            oof_doc_stats: None,
            raw_eligible_count: 1,
            truncated_by_k_read: false,
        };
        let (d2, g2, d5, g5, fired) = eval_pair(&tgt, &bundle);
        let passed = d2 == RecognitionDisposition::EntityTyped(EntityClass::Person)
            && d5 == RecognitionDisposition::EntityTyped(EntityClass::Person)
            && !fired;
        results.push(WcNc38FixtureOutcome {
            fixture_id: "WC_NC38_NEG_02",
            description: "Single contradicting witness (count=1 < 2) blocked from overriding confident target",
            target_frozen_disp: tgt.frozen_disposition,
            at2_post_disp: d2,
            at5_post_disp: d5,
            at2_g: g2,
            at5_g: g5,
            at5_override_fired: fired,
            passed,
        });
    }

    // Fixture 3: Negative Control — 2 OVERLAPPING duplicate wrong witnesses at same locus collapsed to 1 group!
    {
        let tgt = make_synth_cand(
            0,
            100,
            106,
            4,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.80,
            0.10,
        );
        let w1 = make_synth_cand(
            1,
            0,
            6,
            0,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.88,
            0.06,
        );
        let w2 = make_synth_cand(
            2,
            0,
            6,
            0,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.87,
            0.06,
        );
        let bundle = WitnessReadBundle {
            witnesses: vec![
                make_synth_rw(&w1, AcquisitionRule::Aq0ExactSurface, 1.0, 4),
                make_synth_rw(&w2, AcquisitionRule::Aq0ExactSurface, 1.0, 4),
            ],
            competing_hypotheses: Vec::new(),
            has_aq7_conflict: false,
            oof_doc_stats: None,
            raw_eligible_count: 2,
            truncated_by_k_read: false,
        };
        let (d2, g2, d5, g5, fired) = eval_pair(&tgt, &bundle);
        let passed = d5 == RecognitionDisposition::EntityTyped(EntityClass::Person) && !fired;
        results.push(WcNc38FixtureOutcome {
            fixture_id: "WC_NC38_NEG_03",
            description: "2 overlapping duplicate witnesses collapse to 1 PhysicalOccurrenceGroup -> AT5 blocked",
            target_frozen_disp: tgt.frozen_disposition,
            at2_post_disp: d2,
            at5_post_disp: d5,
            at2_g: g2,
            at5_g: g5,
            at5_override_fired: fired,
            passed,
        });
    }

    // Fixture 4: Negative Control — Conflicting remote witnesses (2 Place vs 1 Org = 66% < 85%) blocked
    {
        let tgt = make_synth_cand(
            0,
            150,
            156,
            5,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.80,
            0.10,
        );
        let w1 = make_synth_cand(
            1,
            0,
            6,
            0,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.88,
            0.06,
        );
        let w2 = make_synth_cand(
            2,
            40,
            46,
            1,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.86,
            0.07,
        );
        let w3 = make_synth_cand(
            3,
            80,
            86,
            2,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.86,
            0.07,
        );
        let bundle = WitnessReadBundle {
            witnesses: vec![
                make_synth_rw(&w1, AcquisitionRule::Aq0ExactSurface, 1.0, 5),
                make_synth_rw(&w2, AcquisitionRule::Aq0ExactSurface, 1.0, 4),
                make_synth_rw(&w3, AcquisitionRule::Aq0ExactSurface, 1.0, 3),
            ],
            competing_hypotheses: Vec::new(),
            has_aq7_conflict: false,
            oof_doc_stats: None,
            raw_eligible_count: 3,
            truncated_by_k_read: false,
        };
        let (d2, g2, d5, g5, fired) = eval_pair(&tgt, &bundle);
        let passed = d5 == RecognitionDisposition::EntityTyped(EntityClass::Person) && !fired;
        results.push(WcNc38FixtureOutcome {
            fixture_id: "WC_NC38_NEG_04",
            description: "Conflicting witnesses (2 Place vs 1 Org, 67% < 85% consensus) -> AT5 abstains",
            target_frozen_disp: tgt.frozen_disposition,
            at2_post_disp: d2,
            at5_post_disp: d5,
            at2_g: g2,
            at5_g: g5,
            at5_override_fired: fired,
            passed,
        });
    }

    // Fixture 5: Honest Risk Demonstration — 2 unanimous WRONG anchors corrupt confident RIGHT target
    // under AT5 while AT2 preserves it (proves AT5 is a changed policy with real D risk, NEVER lossless AT2!)
    {
        let tgt = make_synth_cand(
            0,
            100,
            106,
            4,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.76,
            0.14,
        );
        let w1 = make_synth_cand(
            1,
            0,
            6,
            0,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.88,
            0.06,
        );
        let w2 = make_synth_cand(
            2,
            40,
            46,
            2,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.87,
            0.06,
        );
        let bundle = WitnessReadBundle {
            witnesses: vec![
                make_synth_rw(&w1, AcquisitionRule::Aq0ExactSurface, 1.0, 4),
                make_synth_rw(&w2, AcquisitionRule::Aq0ExactSurface, 1.0, 2),
            ],
            competing_hypotheses: Vec::new(),
            has_aq7_conflict: false,
            oof_doc_stats: None,
            raw_eligible_count: 2,
            truncated_by_k_read: false,
        };
        let (d2, g2, d5, g5, fired) = eval_pair(&tgt, &bundle);
        let passed = d2 == RecognitionDisposition::EntityTyped(EntityClass::Person)
            && g2 == 0.0
            && d5 == RecognitionDisposition::EntityTyped(EntityClass::Place)
            && fired;
        results.push(WcNc38FixtureOutcome {
            fixture_id: "WC_NC38_RISK_05",
            description: "Honest harm control: 2 unanimous WRONG anchors overwrite confident RIGHT target under AT5, shielded by lossless AT2",
            target_frozen_disp: tgt.frozen_disposition,
            at2_post_disp: d2,
            at5_post_disp: d5,
            at2_g: g2,
            at5_g: g5,
            at5_override_fired: fired,
            passed,
        });
    }

    results
}

// ============================================================================
// 7. Unit Tests (`cargo test --lib attention`)
// ============================================================================

#[cfg(test)]
mod tests {
    use super::*;
    use crate::head_abi::ComposedCapsule;
    use crate::token::TokenSpan;

    fn test_capsule() -> ComposedCapsule {
        ComposedCapsule {
            name: "TEST_ATTENTION".to_string(),
            cfg: crate::head_abi::HeadSpecificConfig::DV7_COMPOSED_DEFAULT,
            dim_base: 1,
            dim_adm: 1,
            dim_typ: 1,
            dim_onto: 1,
            w_e: vec![0.0],
            b_e: 0.0,
            w_t: vec![[0.0; 4]],
            b_t: [0.0; 4],
            w_u: vec![0.0],
            b_u: 0.0,
            cal_scale: 1.0,
            cal_shift: 0.0,
            tau_exist: 0.24,
            tau_u: 0.50,
            tau_defer: 0.40,
        }
    }

    fn mk_doc(doc_id: &str, text: &str, cands: Vec<OperationalCandidate>) -> OperationalDocument {
        let mut tokens = Vec::new();
        let mut pos = 0usize;
        let mut nid = 1u32;
        for part in text.split_whitespace() {
            if let Some(off) = text[pos..].find(part) {
                let sb = (pos + off) as u32;
                let eb = sb + part.len() as u32;
                let first_upper = part.chars().next().is_some_and(|c| c.is_uppercase());
                let all_upper = part.len() >= 2
                    && part.chars().all(|c| !c.is_alphabetic() || c.is_uppercase());
                let shape = if all_upper {
                    SHAPE_ALL_UPPER
                } else if first_upper {
                    SHAPE_UPPER_START
                } else {
                    0
                };
                tokens.push(TokenSpan {
                    start_byte: sb,
                    end_byte: eb,
                    norm_id: nid,
                    shape,
                    sentence_id: 0,
                });
                nid += 1;
                pos = eb as usize;
            }
        }
        OperationalDocument {
            doc_id: doc_id.to_string(),
            generation_id: "DVRVGEN2".to_string(),
            generation_sha256: "test_sha".to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens,
            candidates: cands,
        }
    }

    #[test]
    fn g1_write_gate_rejects_low_reliability_and_regime_gated_writes() {
        let cap = test_capsule();
        let text = "Alpha met Alpha yesterday. Alpha spoke.";
        let w_weak = make_synth_cand(
            0,
            0,
            5,
            0,
            "Alpha",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.45,
            0.35,
        );
        let t_def = make_synth_cand(
            1,
            10,
            15,
            0,
            "Alpha",
            RecognitionDisposition::EntityTypeUnknown,
            0.35,
            0.30,
        );
        let doc = mk_doc("doc_g1", text, vec![w_weak, t_def]);
        let mut cfg = AttentionControllerConfig::at2_exact_eligibility(ExecutionMode::OfflineSymmetric);
        cfg.g1_write.base_min_typed_cw = 0.70;
        let out = execute_attention_controller(&doc, &cap, true, &cfg, "DVRVGEN2", "test_sha").unwrap();
        assert_eq!(out.trace.g1_rejected_unreliable, 1);
        assert_eq!(out.trace.g1_admitted, 0);
        assert_eq!(
            out.post_candidates[1].post_disposition,
            RecognitionDisposition::EntityTypeUnknown
        );
    }

    #[test]
    fn g2_at1_and_at2_exact_zero_diff_vs_at0_both_modes() {
        let cap = test_capsule();
        let text = "Dr. Vance arrived. Vance presented. Solo left. Vance smiled.";
        let c0 = make_synth_cand(
            0,
            0,
            9,
            0,
            "Dr. Vance",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.88,
            0.06,
        );
        let c1 = make_synth_cand(
            1,
            19,
            24,
            1,
            "Vance",
            RecognitionDisposition::EntityTypeUnknown,
            0.34,
            0.30,
        );
        let c2 = make_synth_cand(
            2,
            36,
            40,
            2,
            "Solo",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.85,
            0.08,
        );
        let c3 = make_synth_cand(
            3,
            47,
            52,
            3,
            "Vance",
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.52,
            0.38,
        );
        let doc = mk_doc("doc_at_parity", text, vec![c0, c1, c2, c3]);

        for mode in [ExecutionMode::OfflineSymmetric, ExecutionMode::CausalPrefixOnly] {
            let r0 = execute_attention_controller(
                &doc,
                &cap,
                true,
                &AttentionControllerConfig::at0_full_ref(mode),
                "DVRVGEN2",
                "test_sha",
            )
            .unwrap();
            let r1 = execute_attention_controller(
                &doc,
                &cap,
                true,
                &AttentionControllerConfig::at1_empty_bucket(mode),
                "DVRVGEN2",
                "test_sha",
            )
            .unwrap();
            let r2 = execute_attention_controller(
                &doc,
                &cap,
                true,
                &AttentionControllerConfig::at2_exact_eligibility(mode),
                "DVRVGEN2",
                "test_sha",
            )
            .unwrap();
            assert_eq!(r0.post_candidates.len(), r1.post_candidates.len());
            assert_eq!(r0.post_candidates.len(), r2.post_candidates.len());
            for i in 0..r0.post_candidates.len() {
                assert_eq!(
                    r0.post_candidates[i].post_disposition,
                    r1.post_candidates[i].post_disposition
                );
                assert_eq!(
                    r0.post_candidates[i].post_disposition,
                    r2.post_candidates[i].post_disposition
                );
                assert!(
                    (r0.post_candidates[i].post_best_tp - r2.post_candidates[i].post_best_tp).abs()
                        < 1e-12
                );
            }
            // AT2 must skip confident targets c0 & c2 BEFORE lookup!
            assert!(r2.trace.g2_at2_exact_exits >= 2);
            assert!(r2.trace.g2_queries_executed < r0.trace.g2_queries_executed);
        }
    }

    #[test]
    fn g2_at3_ambiguity_routing_skips_mid_margin_targets() {
        let cap = test_capsule();
        let text = "Mercury rose. Mercury fell.";
        let w = make_synth_cand(
            0,
            0,
            7,
            0,
            "Mercury",
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.88,
            0.05,
        );
        // Mid-margin target: best_tp = 0.62, second_tp = 0.32 -> margin = 0.30 (in 0.25..0.35!)
        let mid = make_synth_cand(
            1,
            14,
            21,
            1,
            "Mercury",
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.62,
            0.32,
        );
        let doc = mk_doc("doc_at3", text, vec![w, mid]);
        let cfg = AttentionControllerConfig::at3_ambiguity_routing(
            ExecutionMode::OfflineSymmetric,
            0.58,
            0.25,
        );
        let out = execute_attention_controller(&doc, &cap, true, &cfg, "DVRVGEN2", "test_sha").unwrap();
        assert_eq!(out.trace.g2_policy_ambiguity_skips, 1);
        assert_eq!(
            out.post_candidates[1].post_disposition,
            RecognitionDisposition::EntityTyped(EntityClass::Org)
        );
    }

    #[test]
    fn g3_at4_progressive_stops_at_stage1_on_unanimous_aq0() {
        let cap = test_capsule();
        let text = "CERN announced. CERN confirmed. CERN expanded.";
        let w1 = make_synth_cand(
            0,
            0,
            4,
            0,
            "CERN",
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.88,
            0.05,
        );
        let w2 = make_synth_cand(
            1,
            16,
            20,
            1,
            "CERN",
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.85,
            0.07,
        );
        let tgt = make_synth_cand(
            2,
            32,
            36,
            2,
            "CERN",
            RecognitionDisposition::EntityTypeUnknown,
            0.35,
            0.30,
        );
        let doc = mk_doc("doc_at4", text, vec![w1, w2, tgt]);
        let cfg = AttentionControllerConfig::at4_progressive_staged(ExecutionMode::OfflineSymmetric);
        let out = execute_attention_controller(&doc, &cap, true, &cfg, "DVRVGEN2", "test_sha").unwrap();
        assert_eq!(out.trace.g3_stage1_aq0_exits, 1);
        assert_eq!(
            out.post_candidates[2].post_disposition,
            RecognitionDisposition::EntityTyped(EntityClass::Org)
        );
    }

    #[test]
    fn g3_at6_budget_stops_lookups_deterministically() {
        let cap = test_capsule();
        let text = "CERN met. CERN A. CERN B. CERN C.";
        let w = make_synth_cand(
            0,
            0,
            4,
            0,
            "CERN",
            RecognitionDisposition::EntityTyped(EntityClass::Org),
            0.88,
            0.05,
        );
        let t1 = make_synth_cand(1, 10, 14, 1, "CERN", RecognitionDisposition::EntityTypeUnknown, 0.34, 0.30);
        let t2 = make_synth_cand(2, 18, 22, 2, "CERN", RecognitionDisposition::EntityTypeUnknown, 0.34, 0.30);
        let t3 = make_synth_cand(3, 26, 30, 3, "CERN", RecognitionDisposition::EntityTypeUnknown, 0.34, 0.30);
        let doc = mk_doc("doc_at6", text, vec![w, t1, t2, t3]);
        let cfg = AttentionControllerConfig::at6_budget_stopped(ExecutionMode::OfflineSymmetric, 4, 1);
        let out = execute_attention_controller(&doc, &cap, true, &cfg, "DVRVGEN2", "test_sha").unwrap();
        assert_eq!(out.trace.g2_queries_executed, 1);
        assert_eq!(out.trace.g2_budget_skips, 2);
    }

    #[test]
    fn at5_wc_nc38_controlled_suite_all_five_fixtures_pass() {
        let cap = test_capsule();
        let outcomes = run_wc_nc38_controlled_suite(&cap);
        assert_eq!(outcomes.len(), 5);
        for o in &outcomes {
            assert!(
                o.passed,
                "WC-NC38 fixture {} failed: at2={:?}, at5={:?}, fired={}",
                o.fixture_id, o.at2_post_disp, o.at5_post_disp, o.at5_override_fired
            );
        }
    }

    #[test]
    fn rg_c0_to_c7_causal_prefix_telemetry_has_zero_lookahead() {
        let cap = test_capsule();
        // Doc A and Doc B are identical up to byte 35, then Doc B appends massive OOO mentions!
        let text_a = "Alice arrived. Alice spoke. Bob left.";
        let text_b = "Alice arrived. Alice spoke. Bob left. X1 X2 X3 X4 X5 X6 X7 X8.";
        let mk_prefix_cands = || {
            vec![
                make_synth_cand(
                    0,
                    0,
                    5,
                    0,
                    "Alice",
                    RecognitionDisposition::EntityTyped(EntityClass::Person),
                    0.85,
                    0.07,
                ),
                make_synth_cand(
                    1,
                    15,
                    20,
                    1,
                    "Alice",
                    RecognitionDisposition::EntityTypeUnknown,
                    0.35,
                    0.30,
                ),
            ]
        };
        let mut cands_b = mk_prefix_cands();
        for k in 0..8 {
            let sb = 38 + (k as u32) * 3;
            cands_b.push(make_synth_cand(
                2 + k,
                sb,
                sb + 2,
                2,
                "X1",
                RecognitionDisposition::EntityOutOfOntology,
                0.50,
                0.25,
            ));
        }
        let doc_a = mk_doc("causal_a", text_a, mk_prefix_cands());
        let doc_b = mk_doc("causal_b", text_b, cands_b);

        for cell in RegimeGateCell::ALL {
            let cfg = AttentionControllerConfig::for_regime_cell(
                ExecutionMode::CausalPrefixOnly,
                cell,
            );
            let out_a =
                execute_attention_controller(&doc_a, &cap, true, &cfg, "DVRVGEN2", "test_sha")
                    .unwrap();
            let out_b =
                execute_attention_controller(&doc_b, &cap, true, &cfg, "DVRVGEN2", "test_sha")
                    .unwrap();
            assert_eq!(
                out_a.post_candidates[1].post_disposition,
                out_b.post_candidates[1].post_disposition,
                "Causal lookahead violation in cell {:?}",
                cell
            );
            assert!(
                (out_a.post_candidates[1].post_best_tp - out_b.post_candidates[1].post_best_tp)
                    .abs()
                    < 1e-12
            );
        }
    }

    #[test]
    fn rg_c0_to_c7_doc_id_blindness_and_zero_evidence_invariant() {
        let cap = test_capsule();
        let text = "Lonely span here.";
        let c = make_synth_cand(
            0,
            0,
            6,
            0,
            "Lonely",
            RecognitionDisposition::EntityTypeUnknown,
            0.34,
            0.30,
        );
        let d_gum = mk_doc("atlas:document:gum:GUM_test", text, vec![c.clone()]);
        let d_craft = mk_doc("atlas:document:craft:CRAFT_test", text, vec![c]);
        for cell in RegimeGateCell::ALL {
            let cfg = AttentionControllerConfig::for_regime_cell(
                ExecutionMode::OfflineSymmetric,
                cell,
            );
            let og =
                execute_attention_controller(&d_gum, &cap, true, &cfg, "DVRVGEN2", "test_sha")
                    .unwrap();
            let oc =
                execute_attention_controller(&d_craft, &cap, true, &cfg, "DVRVGEN2", "test_sha")
                    .unwrap();
            assert_eq!(og.final_regime_decision, oc.final_regime_decision);
            // Zero-evidence invariant: E_entity == empty => Delta_entity == 0
            assert_eq!(og.post_candidates[0].delta.g_entity, 0.0);
            assert_eq!(og.post_candidates[0].delta.delta_z_t, [0.0; 4]);
        }
    }

    #[test]
    fn c4_f1_appositive_intro_and_title_core_deterministic() {
        let text = "Dr. Elena Vance, formerly Elena Rostova, spoke. Elena Vance returned.";
        let c0 = make_synth_cand(
            0,
            0,
            15,
            0,
            "Dr. Elena Vance",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.90,
            0.05,
        );
        let c1 = make_synth_cand(
            1,
            26,
            39,
            0,
            "Elena Rostova",
            RecognitionDisposition::EntityTypeUnknown,
            0.35,
            0.30,
        );
        let c2 = make_synth_cand(
            2,
            48,
            59,
            0,
            "Elena Vance",
            RecognitionDisposition::EntityTypeUnknown,
            0.35,
            0.30,
        );
        let doc = mk_doc("doc_c4_f1", text, vec![c0, c1, c2]);
        let edges = acquire_c4_f1_appositive_intro_edges(&doc, ExecutionMode::OfflineSymmetric, 0.24);
        assert!(edges
            .iter()
            .any(|e| e.source_cand_idx == 0 && e.target_cand_idx == 1));
        assert!(edges
            .iter()
            .any(|e| e.source_cand_idx == 0 && e.target_cand_idx == 2));
        // Negative check: preposition gap must NOT match appositive intro
        assert!(!is_c4_f1_explicit_appositive_gap(", a scientist at "));
    }

    #[test]
    fn c4_f2_narrow_structural_head_alias_links_bank_univ_mount() {
        let text = "Bank of America merged with America Bank. University of Iowa met Iowa University. Mount Rainier rose above Rainier.";
        let c0 = make_synth_cand(0, 0, 15, 0, "Bank of America", RecognitionDisposition::EntityTyped(EntityClass::Org), 0.90, 0.05);
        let c1 = make_synth_cand(1, 28, 40, 0, "America Bank", RecognitionDisposition::EntityTypeUnknown, 0.35, 0.30);
        let c2 = make_synth_cand(2, 42, 60, 0, "University of Iowa", RecognitionDisposition::EntityTyped(EntityClass::Org), 0.90, 0.05);
        let c3 = make_synth_cand(3, 65, 80, 0, "Iowa University", RecognitionDisposition::EntityTypeUnknown, 0.35, 0.30);
        let c4 = make_synth_cand(4, 82, 95, 0, "Mount Rainier", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.90, 0.05);
        let c5 = make_synth_cand(5, 107, 114, 0, "Rainier", RecognitionDisposition::EntityTypeUnknown, 0.35, 0.30);
        let doc = mk_doc("doc_c4_f2", text, vec![c0, c1, c2, c3, c4, c5]);
        let edges = acquire_c4_f2_structural_head_alias_edges(&doc, ExecutionMode::OfflineSymmetric, 0.24);
        assert!(edges.iter().any(|e| e.source_cand_idx == 0 && e.target_cand_idx == 1));
        assert!(edges.iter().any(|e| e.source_cand_idx == 2 && e.target_cand_idx == 3));
        assert!(edges.iter().any(|e| e.source_cand_idx == 4 && e.target_cand_idx == 5));
        // Must NOT link "Bank of America" to "University of Iowa"
        assert!(!edges.iter().any(|e| e.source_cand_idx == 0 && e.target_cand_idx == 2));
    }

    #[test]
    fn attention_regret_and_pareto_dominance_exact() {
        let reg = AttentionRegretSummary::compute(
            "AT7",
            "AT0",
            29.74,
            29.76,
            (133, 14, 49, 144),
            (136, 14, 45, 140),
            13446,
            1800,
            48121,
            19089,
            15636,
            14621,
        );
        assert!(reg.joint_f1_regret_pp < 0.0); // AT7 outperformed AT0 -> negative regret!
        assert!(reg.postings_saved_pct > 50.0);

        let pts = vec![
            ParetoPoint { id: "A".into(), utility: 35.42, cost: 19000.0, damage: 15.0 },
            ParetoPoint { id: "B".into(), utility: 35.39, cost: 48000.0, damage: 24.0 }, // dominated by A!
            ParetoPoint { id: "C".into(), utility: 35.60, cost: 60000.0, damage: 111.0 }, // higher F1 -> non-dominated!
        ];
        let nd = pareto_non_dominated(&pts);
        assert_eq!(nd, vec![true, false, true]);
    }

    #[test]
    fn g4_generation_mismatch_fails_closed_and_provenance_blocks_cross_class_overlap() {
        let cap = test_capsule();
        let text = "Dr. Jordan spoke. Jordan left.";
        let c0 = make_synth_cand(
            0,
            0,
            10,
            0,
            "Dr. Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Person),
            0.88,
            0.05,
        );
        let c1 = make_synth_cand(
            1,
            4,
            10,
            0,
            "Jordan",
            RecognitionDisposition::EntityTyped(EntityClass::Place),
            0.85,
            0.07,
        );
        let c2 = make_synth_cand(
            2,
            18,
            24,
            1,
            "Jordan",
            RecognitionDisposition::EntityTypeUnknown,
            0.35,
            0.30,
        );
        let doc = mk_doc("doc_g4_prov", text, vec![c0, c1, c2]);
        let cfg = AttentionControllerConfig::at2_exact_eligibility(ExecutionMode::OfflineSymmetric);

        // Generation mismatch MUST fail closed
        let err = execute_attention_controller(&doc, &cap, true, &cfg, "DVRVGEN2", "wrong_sha");
        assert!(matches!(err, Err(LifecycleViolation::GenerationMismatch { .. })));

        // Cross-class title-alias overlap ("Dr. Jordan" Person + "Jordan" Place at [0..10]/[4..10])
        // collapses into 1 contested PhysicalOccurrenceGroup -> G4 abstains!
        let out = execute_attention_controller(&doc, &cap, true, &cfg, "DVRVGEN2", "test_sha").unwrap();
        assert_eq!(out.trace.g4_cross_class_contested_groups, 1);
        assert_eq!(out.post_candidates[2].delta.g_entity, 0.0);
        assert!(out.post_candidates[2].delta.abstained_conflict);
    }
}
