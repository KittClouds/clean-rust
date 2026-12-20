//! B2: Exact discourse witness register (DR0-DR7 + DrUnrestrictedRef),
//! competing scoped bindings, independent read/retention cardinality, eviction policies,
//! and exact byte/allocation accounting.
//!
//! HARD DATA-TYPE FIREWALL:
//! Zero gold, evaluator, source-family, or coreference oracle fields anywhere in this module.

use std::borrow::Cow;
use std::collections::BTreeMap;

use crate::acquisition::{
    canonical_surface_key, AcquisitionConfig, AcquisitionRule, OperationalCandidate,
    OperationalRelationship, RelationshipOrigin,
};
use crate::corpus_synth::EntityClass;
use crate::kernel_m2::RecognitionDisposition;

/// Stage B2 register comparator variants (`DR0..DR7` + `DrUnrestrictedRef`).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum RegisterComparator {
    /// Frozen baseline: zero memory, zero doc stats.
    Dr0FrozenBaseline,
    /// Enlarged local window comparator (`W` prior or symmetric sentences, same correction head).
    Dr1EnlargedLocalWindow { window_sents: usize },
    /// Strictly observable OOF document-level frozen base statistics (no per-entity bindings).
    Dr2ObservableDocStats,
    /// Exact byte-identical surface register (`AQ0` only).
    Dr3ExactSurface,
    /// Soft structural & explicit alias register (`AQ0..AQ5`).
    Dr4SoftStructuralAlias,
    /// Recency-conditioned witness retrieval & eviction.
    Dr5RecencyConditioned,
    /// Competing scoped bindings (retains distinct bounded hypotheses per ambiguous key).
    Dr6CompetingScopedBindings,
    /// Bounded exact multi-witness register (`k_read x k_retain x EvictionPolicy`).
    Dr7BoundedMultiWitness,
    /// Unrestricted exact reference (`R = All`, `k_read = All`, `AQ0..AQ7`, zero eviction).
    DrUnrestrictedRef,
}

impl RegisterComparator {
    pub fn label(self) -> String {
        match self {
            Self::Dr0FrozenBaseline => "DR0_FROZEN_BASELINE".to_string(),
            Self::Dr1EnlargedLocalWindow { window_sents } => {
                format!("DR1_LOCAL_W{window_sents}")
            }
            Self::Dr2ObservableDocStats => "DR2_OBS_DOC_STATS".to_string(),
            Self::Dr3ExactSurface => "DR3_EXACT_SURFACE".to_string(),
            Self::Dr4SoftStructuralAlias => "DR4_SOFT_STRUCT_ALIAS".to_string(),
            Self::Dr5RecencyConditioned => "DR5_RECENCY_CONDITIONED".to_string(),
            Self::Dr6CompetingScopedBindings => "DR6_COMPETING_SCOPED".to_string(),
            Self::Dr7BoundedMultiWitness => "DR7_BOUNDED_MULTI_WITNESS".to_string(),
            Self::DrUnrestrictedRef => "DR_UNRESTRICTED_REF".to_string(),
        }
    }

    pub fn default_acq_config(self) -> AcquisitionConfig {
        match self {
            Self::Dr0FrozenBaseline | Self::Dr2ObservableDocStats => AcquisitionConfig::NONE,
            Self::Dr3ExactSurface => AcquisitionConfig::AQ0_ONLY,
            Self::Dr4SoftStructuralAlias => AcquisitionConfig::AQ0_TO_AQ5,
            Self::Dr1EnlargedLocalWindow { .. }
            | Self::Dr5RecencyConditioned
            | Self::Dr6CompetingScopedBindings
            | Self::Dr7BoundedMultiWitness
            | Self::DrUnrestrictedRef => AcquisitionConfig::ALL,
        }
    }
}

/// Execution ordering mode (Causal prefix-only vs Offline 1st-pass symmetric).
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum ExecutionMode {
    /// `M_t = A(x_1..x_{t-1})`: evaluated BEFORE target's own witness write.
    CausalPrefixOnly,
    /// Pass-1 frozen complete across document; reads eligible earlier & later witnesses excluding self/overlap.
    OfflineSymmetric,
}

impl ExecutionMode {
    pub fn as_str(self) -> &'static str {
        match self {
            Self::CausalPrefixOnly => "CAUSAL_PREFIX_ONLY",
            Self::OfflineSymmetric => "OFFLINE_SYMMETRIC",
        }
    }
}

/// Independent read cardinality `k_read`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum ReadCardinality {
    One,
    Two,
    Four,
    All,
}

impl ReadCardinality {
    pub const ALL_LEVELS: [Self; 4] = [Self::One, Self::Two, Self::Four, Self::All];

    pub fn limit(self) -> usize {
        match self {
            Self::One => 1,
            Self::Two => 2,
            Self::Four => 4,
            Self::All => usize::MAX,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::One => "k_read=1",
            Self::Two => "k_read=2",
            Self::Four => "k_read=4",
            Self::All => "k_read=all",
        }
    }
}

/// Independent retained capacity `R` per key.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum RetainedCapacity {
    One,
    Two,
    Four,
    All,
}

impl RetainedCapacity {
    pub const ALL_LEVELS: [Self; 4] = [Self::One, Self::Two, Self::Four, Self::All];

    pub fn limit(self) -> usize {
        match self {
            Self::One => 1,
            Self::Two => 2,
            Self::Four => 4,
            Self::All => usize::MAX,
        }
    }

    pub fn as_str(self) -> &'static str {
        match self {
            Self::One => "R=1",
            Self::Two => "R=2",
            Self::Four => "R=4",
            Self::All => "R=all",
        }
    }
}

/// Witness eviction policy when a key bucket exceeds `RetainedCapacity`.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord)]
pub enum EvictionPolicy {
    FirstReliable,
    MostRecent,
    HighestConfidence,
    NearestEligible,
    CompetingPreserving,
}

impl EvictionPolicy {
    pub const ALL: [Self; 5] = [
        Self::FirstReliable,
        Self::MostRecent,
        Self::HighestConfidence,
        Self::NearestEligible,
        Self::CompetingPreserving,
    ];

    pub fn as_str(self) -> &'static str {
        match self {
            Self::FirstReliable => "FIRST_RELIABLE",
            Self::MostRecent => "MOST_RECENT",
            Self::HighestConfidence => "HIGHEST_CONFIDENCE",
            Self::NearestEligible => "NEAREST_ELIGIBLE",
            Self::CompetingPreserving => "COMPETING_PRESERVING",
        }
    }
}

/// Full configuration for `ExactWitnessRegister`.
#[derive(Clone, Copy, Debug, PartialEq)]
pub struct RegisterConfig {
    pub comparator: RegisterComparator,
    pub mode: ExecutionMode,
    pub acq_cfg: AcquisitionConfig,
    pub read_k: ReadCardinality,
    pub retain_r: RetainedCapacity,
    pub eviction: EvictionPolicy,
    /// Maximum total keys retained per document (`usize::MAX` for unrestricted).
    pub max_keys_per_doc: usize,
    /// Maximum competing class hypotheses retained per key in `DR6`/`DR7`.
    pub max_hypotheses_per_key: usize,
    /// Recency decay slope for `DR5` (`1.0 / (1.0 + recency_decay * sent_dist)`).
    pub recency_decay: f64,
    /// Minimum frozen `q` required to anchor a witness in memory.
    pub min_witness_q: f64,
}

impl RegisterConfig {
    pub fn for_comparator(comparator: RegisterComparator, mode: ExecutionMode) -> Self {
        let acq_cfg = comparator.default_acq_config();
        match comparator {
            RegisterComparator::Dr0FrozenBaseline => Self {
                comparator,
                mode,
                acq_cfg,
                read_k: ReadCardinality::One,
                retain_r: RetainedCapacity::One,
                eviction: EvictionPolicy::FirstReliable,
                max_keys_per_doc: 0,
                max_hypotheses_per_key: 0,
                recency_decay: 0.0,
                min_witness_q: 0.24,
            },
            RegisterComparator::Dr1EnlargedLocalWindow { .. } => Self {
                comparator,
                mode,
                acq_cfg,
                read_k: ReadCardinality::Four,
                retain_r: RetainedCapacity::Four,
                eviction: EvictionPolicy::NearestEligible,
                max_keys_per_doc: 512,
                max_hypotheses_per_key: 4,
                recency_decay: 0.05,
                min_witness_q: 0.24,
            },
            RegisterComparator::Dr2ObservableDocStats => Self {
                comparator,
                mode,
                acq_cfg,
                read_k: ReadCardinality::One,
                retain_r: RetainedCapacity::One,
                eviction: EvictionPolicy::FirstReliable,
                max_keys_per_doc: 0,
                max_hypotheses_per_key: 0,
                recency_decay: 0.0,
                min_witness_q: 0.24,
            },
            RegisterComparator::Dr3ExactSurface => Self {
                comparator,
                mode,
                acq_cfg,
                read_k: ReadCardinality::Four,
                retain_r: RetainedCapacity::Four,
                eviction: EvictionPolicy::HighestConfidence,
                max_keys_per_doc: 512,
                max_hypotheses_per_key: 4,
                recency_decay: 0.0,
                min_witness_q: 0.24,
            },
            RegisterComparator::Dr4SoftStructuralAlias => Self {
                comparator,
                mode,
                acq_cfg,
                read_k: ReadCardinality::Four,
                retain_r: RetainedCapacity::Four,
                eviction: EvictionPolicy::HighestConfidence,
                max_keys_per_doc: 512,
                max_hypotheses_per_key: 4,
                recency_decay: 0.0,
                min_witness_q: 0.24,
            },
            RegisterComparator::Dr5RecencyConditioned => Self {
                comparator,
                mode,
                acq_cfg,
                read_k: ReadCardinality::Four,
                retain_r: RetainedCapacity::Four,
                eviction: EvictionPolicy::MostRecent,
                max_keys_per_doc: 512,
                max_hypotheses_per_key: 4,
                recency_decay: 0.15,
                min_witness_q: 0.24,
            },
            RegisterComparator::Dr6CompetingScopedBindings => Self {
                comparator,
                mode,
                acq_cfg,
                read_k: ReadCardinality::Four,
                retain_r: RetainedCapacity::Four,
                eviction: EvictionPolicy::CompetingPreserving,
                max_keys_per_doc: 512,
                max_hypotheses_per_key: 4,
                recency_decay: 0.05,
                min_witness_q: 0.24,
            },
            RegisterComparator::Dr7BoundedMultiWitness => Self {
                comparator,
                mode,
                acq_cfg,
                read_k: ReadCardinality::Four,
                retain_r: RetainedCapacity::Four,
                eviction: EvictionPolicy::CompetingPreserving,
                max_keys_per_doc: 512,
                max_hypotheses_per_key: 4,
                recency_decay: 0.05,
                min_witness_q: 0.24,
            },
            RegisterComparator::DrUnrestrictedRef => Self {
                comparator,
                mode,
                acq_cfg,
                read_k: ReadCardinality::All,
                retain_r: RetainedCapacity::All,
                eviction: EvictionPolicy::CompetingPreserving,
                max_keys_per_doc: usize::MAX,
                max_hypotheses_per_key: 8,
                recency_decay: 0.0,
                min_witness_q: 0.24,
            },
        }
    }
}

/// Immutable frozen pass-1 witness stored inside the exact register.
/// Anti-self-reinforcing invariant: ONLY populated from frozen DVRVGEN2 pass-1 scores.
#[derive(Clone, Debug, PartialEq)]
pub struct WitnessEntry {
    pub cand_idx: usize,
    pub start_byte: u32,
    pub end_byte: u32,
    pub sentence_id: u32,
    pub paragraph_id: u32,
    pub section_id: u32,
    pub surface_key: String,
    pub frozen_q: f64,
    pub frozen_u: f64,
    pub frozen_r_probs: [f64; 4],
    pub frozen_best_type: EntityClass,
    pub frozen_best_tp: f64,
    pub frozen_second_tp: f64,
    pub frozen_disposition: RecognitionDisposition,
    /// Deterministic reliability score in `[0.0, 1.0]` (NOT a calibrated probability).
    pub reliability_cw: f64,
    pub write_seq: u64,
}

impl WitnessEntry {
    /// Deterministic operational reliability `c_w` derived purely from frozen pass-1 scores.
    pub fn compute_reliability_cw(c: &OperationalCandidate) -> f64 {
        if !c.admitted_post_bc1 {
            return 0.0;
        }
        match c.frozen_disposition {
            RecognitionDisposition::EntityTyped(_) => {
                let margin = (c.best_type_prob - c.second_type_prob).clamp(0.0, 1.0);
                // Bounded monotone combination of admission confidence, type prob, and margin.
                (0.35 * c.q + 0.40 * c.best_type_prob + 0.25 * margin).clamp(0.0, 1.0)
            }
            RecognitionDisposition::EntityOutOfOntology => (0.5 * c.q + 0.5 * (1.0 - c.u)).clamp(0.0, 0.85),
            _ => 0.0,
        }
    }

    pub fn from_frozen_candidate(c: &OperationalCandidate, write_seq: u64) -> Self {
        Self {
            cand_idx: c.cand_idx,
            start_byte: c.start_byte,
            end_byte: c.end_byte,
            sentence_id: c.sentence_id,
            paragraph_id: c.paragraph_id,
            section_id: c.section_id,
            surface_key: canonical_surface_key(&c.surface),
            frozen_q: c.q,
            frozen_u: c.u,
            frozen_r_probs: c.r_probs,
            frozen_best_type: c.best_type,
            frozen_best_tp: c.best_type_prob,
            frozen_second_tp: c.second_type_prob,
            frozen_disposition: c.frozen_disposition,
            reliability_cw: Self::compute_reliability_cw(c),
            write_seq,
        }
    }

    #[inline]
    pub fn overlaps_span(&self, start_byte: u32, end_byte: u32) -> bool {
        self.start_byte < end_byte && start_byte < self.end_byte
    }
}

/// Discrete hypothesis key retained inside `DR6`/`DR7` competing-binding slots.
#[derive(Clone, Copy, Debug, PartialEq, Eq, PartialOrd, Ord, Hash)]
pub enum BindingHypothesis {
    Typed(EntityClass),
    OutOfOntology,
}

impl BindingHypothesis {
    pub fn from_disposition(d: RecognitionDisposition) -> Option<Self> {
        match d {
            RecognitionDisposition::EntityTyped(cls) if cls != EntityClass::NonEntity => {
                Some(Self::Typed(cls))
            }
            RecognitionDisposition::EntityOutOfOntology => Some(Self::OutOfOntology),
            _ => None,
        }
    }
}

/// Summary of one distinct hypothesis retained under an ambiguous key (`DR6`).
#[derive(Clone, Debug, PartialEq)]
pub struct CompetingHypothesisSummary {
    pub hypothesis: BindingHypothesis,
    pub count: usize,
    pub max_cw: f64,
    pub sum_cw: f64,
    pub latest_sentence_id: u32,
}

/// Bucket of witnesses & competing hypotheses stored for a single operational key.
#[derive(Clone, Debug, Default)]
pub struct WitnessKeyBucket {
    pub witnesses: Vec<WitnessEntry>,
    pub hypotheses: Vec<CompetingHypothesisSummary>,
    pub total_written: usize,
    pub total_evicted: usize,
}

impl WitnessKeyBucket {
    fn record_hypothesis(&mut self, w: &WitnessEntry, max_hyp: usize) {
        let Some(hyp) = BindingHypothesis::from_disposition(w.frozen_disposition) else {
            return;
        };
        if let Some(slot) = self.hypotheses.iter_mut().find(|h| h.hypothesis == hyp) {
            slot.count += 1;
            slot.max_cw = slot.max_cw.max(w.reliability_cw);
            slot.sum_cw += w.reliability_cw;
            slot.latest_sentence_id = slot.latest_sentence_id.max(w.sentence_id);
        } else if self.hypotheses.len() < max_hyp {
            self.hypotheses.push(CompetingHypothesisSummary {
                hypothesis: hyp,
                count: 1,
                max_cw: w.reliability_cw,
                sum_cw: w.reliability_cw,
                latest_sentence_id: w.sentence_id,
            });
        } else if let Some((min_idx, min_slot)) = self
            .hypotheses
            .iter()
            .enumerate()
            .min_by(|a, b| a.1.max_cw.total_cmp(&b.1.max_cw))
        {
            if w.reliability_cw > min_slot.max_cw {
                self.hypotheses[min_idx] = CompetingHypothesisSummary {
                    hypothesis: hyp,
                    count: 1,
                    max_cw: w.reliability_cw,
                    sum_cw: w.reliability_cw,
                    latest_sentence_id: w.sentence_id,
                };
            }
        }
    }

    pub fn active_competing_classes(&self) -> usize {
        self.hypotheses.len()
    }
}

/// Strictly observable leave-one-out (`OOF`) document-level frozen base statistics (`DR2`).
#[derive(Clone, Debug, Default)]
pub struct DocObservableStats {
    pub admitted_entries: Vec<(usize, u32, u32, RecognitionDisposition, f64)>,
    pub total_admitted: usize,
    pub class_counts: [usize; 4],
    pub ooo_count: usize,
    pub deferred_count: usize,
    pub sum_q: f64,
}

impl DocObservableStats {
    pub fn record(&mut self, c: &OperationalCandidate) {
        if !c.admitted_post_bc1 {
            return;
        }
        self.admitted_entries
            .push((c.cand_idx, c.start_byte, c.end_byte, c.frozen_disposition, c.q));
        self.total_admitted += 1;
        self.sum_q += c.q;
        match c.frozen_disposition {
            RecognitionDisposition::EntityTyped(cls) => {
                if cls.index() < 4 {
                    self.class_counts[cls.index()] += 1;
                }
            }
            RecognitionDisposition::EntityOutOfOntology => {
                self.ooo_count += 1;
            }
            RecognitionDisposition::EntityTypeUnknown => {
                self.deferred_count += 1;
            }
            _ => {}
        }
    }

    /// Leave-one-out document statistics strictly excluding `target` and any overlapping spans.
    /// In `CausalPrefixOnly` mode, restricts to `entry.end_byte <= target.start_byte`.
    pub fn oof_stats_for(
        &self,
        target: &OperationalCandidate,
        mode: ExecutionMode,
    ) -> OofDocSummary {
        let mut class_counts = [0usize; 4];
        let mut ooo_count = 0usize;
        let mut total = 0usize;
        let mut sum_q = 0.0f64;

        for &(ci, sb, eb, disp, q) in &self.admitted_entries {
            if ci == target.cand_idx {
                continue;
            }
            if sb < target.end_byte && target.start_byte < eb {
                continue;
            }
            if mode == ExecutionMode::CausalPrefixOnly && eb > target.start_byte {
                continue;
            }
            total += 1;
            sum_q += q;
            match disp {
                RecognitionDisposition::EntityTyped(cls) if cls.index() < 4 => {
                    class_counts[cls.index()] += 1;
                }
                RecognitionDisposition::EntityOutOfOntology => {
                    ooo_count += 1;
                }
                _ => {}
            }
        }
        let dominant = (0..4)
            .filter(|&k| class_counts[k] > 0)
            .max_by_key(|&k| class_counts[k])
            .map(EntityClass::from_index);
        OofDocSummary {
            total_other_admitted: total,
            class_counts,
            ooo_count,
            mean_q: if total > 0 { sum_q / total as f64 } else { 0.0 },
            dominant_class: dominant,
        }
    }

    pub fn byte_capacity(&self) -> usize {
        self.admitted_entries.capacity()
            * std::mem::size_of::<(usize, u32, u32, RecognitionDisposition, f64)>()
    }
}

#[derive(Clone, Debug, Default)]
pub struct OofDocSummary {
    pub total_other_admitted: usize,
    pub class_counts: [usize; 4],
    pub ooo_count: usize,
    pub mean_q: f64,
    pub dominant_class: Option<EntityClass>,
}

/// Immutable witness view returned by `ExactWitnessRegister::read_eligible_witnesses(&self, ...)`.
#[derive(Clone, Debug)]
pub struct RetrievedWitness {
    pub witness: WitnessEntry,
    pub rel_rule: AcquisitionRule,
    pub rel_origin: RelationshipOrigin,
    pub derivation_rule: &'static str,
    pub rel_strength_rtw: f64,
    pub sentence_distance: usize,
    pub paragraph_distance: usize,
    pub key_competing_hypotheses: usize,
    pub recency_weight: f64,
}

/// Complete read result returned by `&self` immutable read.
#[derive(Clone, Debug, Default)]
pub struct WitnessReadBundle {
    pub witnesses: Vec<RetrievedWitness>,
    pub competing_hypotheses: Vec<CompetingHypothesisSummary>,
    pub oof_doc_stats: Option<OofDocSummary>,
    pub has_aq7_conflict: bool,
    pub raw_eligible_count: usize,
    pub truncated_by_k_read: bool,
}

/// Exact byte and allocation accounting on `ExactWitnessRegister`.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub struct RegisterMemoryAccounting {
    pub struct_stack_bytes: usize,
    pub key_table_bytes: usize,
    pub witness_slots_bytes: usize,
    pub string_arena_bytes: usize,
    pub competing_slots_bytes: usize,
    pub doc_stats_bytes: usize,
    pub rel_index_bytes: usize,
    pub total_allocated_bytes: usize,
    pub live_bytes: usize,
    pub peak_allocated_bytes: usize,
    pub heap_alloc_count: usize,
    pub realloc_count: usize,
    pub eviction_count: usize,
    pub active_keys: usize,
    pub active_witnesses: usize,
    pub active_competing_keys: usize,
}

/// Bounded exact document-local witness register (`DR0..DR7` + `DrUnrestrictedRef`).
#[derive(Clone, Debug)]
pub struct ExactWitnessRegister {
    pub cfg: RegisterConfig,
    pub buckets: BTreeMap<String, WitnessKeyBucket>,
    /// Index from `cand_idx` to stored `WitnessEntry` (for graph-based edge retrieval `AQ0..AQ7`).
    pub by_cand_idx: BTreeMap<usize, WitnessEntry>,
    /// Pre-indexed non-self relationships by `target_cand_idx` (strictly frozen Pass-1 operational edges).
    pub rels_by_target: BTreeMap<usize, Vec<OperationalRelationship>>,
    pub doc_stats: DocObservableStats,
    pub next_write_seq: u64,
    pub eviction_count: usize,
    pub heap_alloc_count: usize,
    pub realloc_count: usize,
    pub peak_allocated_bytes: usize,
}

impl ExactWitnessRegister {
    pub fn new(cfg: RegisterConfig) -> Self {
        let mut reg = Self {
            cfg,
            buckets: BTreeMap::new(),
            by_cand_idx: BTreeMap::new(),
            rels_by_target: BTreeMap::new(),
            doc_stats: DocObservableStats::default(),
            next_write_seq: 1,
            eviction_count: 0,
            heap_alloc_count: 0,
            realloc_count: 0,
            peak_allocated_bytes: 0,
        };
        reg.refresh_peak();
        reg
    }

    /// Load relationships by move (eliminates duplicate `String` / `Vec` clones on fast operational path).
    pub fn load_relationships_move(&mut self, rels: Vec<OperationalRelationship>) {
        self.rels_by_target.clear();
        if matches!(
            self.cfg.comparator,
            RegisterComparator::Dr0FrozenBaseline | RegisterComparator::Dr2ObservableDocStats
        ) {
            self.refresh_peak();
            return;
        }
        for r in rels {
            if !self.cfg.acq_cfg.is_enabled(r.rule) {
                continue;
            }
            if r.rule == AcquisitionRule::Aq4StructuralContainment {
                continue;
            }
            self.rels_by_target
                .entry(r.target_cand_idx)
                .or_default()
                .push(r);
        }
        for list in self.rels_by_target.values_mut() {
            list.sort_by(|a, b| {
                (a.rule as u8)
                    .cmp(&(b.rule as u8))
                    .then_with(|| a.source_cand_idx.cmp(&b.source_cand_idx))
                    .then_with(|| b.strength.total_cmp(&a.strength))
            });
        }
        self.heap_alloc_count += self.rels_by_target.len();
        self.refresh_peak();
    }

    pub fn load_relationships(&mut self, rels: &[OperationalRelationship]) {
        self.rels_by_target.clear();
        if matches!(
            self.cfg.comparator,
            RegisterComparator::Dr0FrozenBaseline | RegisterComparator::Dr2ObservableDocStats
        ) {
            self.refresh_peak();
            return;
        }
        for r in rels {
            if !self.cfg.acq_cfg.is_enabled(r.rule) {
                continue;
            }
            if r.rule == AcquisitionRule::Aq4StructuralContainment {
                // AQ4 containment pairs overlap by definition; never corroborate overlapping pairs.
                continue;
            }
            self.rels_by_target
                .entry(r.target_cand_idx)
                .or_default()
                .push(r.clone());
        }
        for list in self.rels_by_target.values_mut() {
            list.sort_by(|a, b| {
                (a.rule as u8)
                    .cmp(&(b.rule as u8))
                    .then_with(|| a.source_cand_idx.cmp(&b.source_cand_idx))
                    .then_with(|| b.strength.total_cmp(&a.strength))
            });
        }
        self.heap_alloc_count += self.rels_by_target.len();
        self.refresh_peak();
    }

    /// Anchor a single frozen Pass-1 candidate observation into the register.
    /// Anti-self-reinforcing: accepts ONLY `OperationalCandidate` frozen Pass-1 data.
    pub fn write_frozen_witness(&mut self, c: &OperationalCandidate) -> bool {
        if self.cfg.comparator == RegisterComparator::Dr0FrozenBaseline {
            return false;
        }
        if self.cfg.comparator == RegisterComparator::Dr2ObservableDocStats {
            self.doc_stats.record(c);
            self.refresh_peak();
            return c.admitted_post_bc1;
        }
        // Record OOF stats as diagnostic baseline across all active registers too
        self.doc_stats.record(c);

        if !c.admitted_post_bc1 || c.q < self.cfg.min_witness_q {
            return false;
        }
        if matches!(
            c.frozen_disposition,
            RecognitionDisposition::NonEntity
                | RecognitionDisposition::EntityAdmissionUnresolved
                | RecognitionDisposition::EntityTypeUnknown
        ) {
            return false;
        }
        let seq = self.next_write_seq;
        self.next_write_seq += 1;
        let entry = WitnessEntry::from_frozen_candidate(c, seq);
        if entry.reliability_cw <= 0.0 {
            return false;
        }

        let key = entry.surface_key.clone();
        self.by_cand_idx.insert(c.cand_idx, entry.clone());

        let can_create_new_key =
            self.buckets.contains_key(&key) || self.buckets.len() < self.cfg.max_keys_per_doc;
        if !can_create_new_key {
            self.eviction_count += 1;
            self.refresh_peak();
            return false;
        }

        let is_new = !self.buckets.contains_key(&key);
        let bucket = self.buckets.entry(key).or_default();
        if is_new {
            self.heap_alloc_count += 1;
        }
        bucket.total_written += 1;
        if self.cfg.max_hypotheses_per_key > 0 {
            bucket.record_hypothesis(&entry, self.cfg.max_hypotheses_per_key);
        }

        let r_cap = self.cfg.retain_r.limit();
        let ev_pol = self.cfg.eviction;
        let prev_cap = bucket.witnesses.capacity();
        let evicted = if bucket.witnesses.len() < r_cap {
            bucket.witnesses.push(entry);
            false
        } else {
            Self::evict_and_insert_into_bucket(ev_pol, bucket, entry)
        };
        if bucket.witnesses.capacity() > prev_cap {
            self.realloc_count += 1;
        }
        if evicted {
            self.eviction_count += 1;
        }
        true
    }

    fn evict_and_insert_into_bucket(
        eviction: EvictionPolicy,
        bucket: &mut WitnessKeyBucket,
        incoming: WitnessEntry,
    ) -> bool {
        if bucket.witnesses.is_empty() {
            return false;
        }
        let victim_idx_opt = match eviction {
            EvictionPolicy::FirstReliable => {
                // Keep first reliable entries; drop incoming unless incoming is much more reliable and bucket isn't locked?
                // Strict FirstReliable retains the earliest R reliable witnesses.
                None
            }
            EvictionPolicy::MostRecent | EvictionPolicy::NearestEligible => {
                // Evict oldest (smallest write_seq)
                bucket
                    .witnesses
                    .iter()
                    .enumerate()
                    .min_by_key(|(_, w)| w.write_seq)
                    .map(|(i, _)| i)
            }
            EvictionPolicy::HighestConfidence => {
                let (min_i, min_w) = bucket
                    .witnesses
                    .iter()
                    .enumerate()
                    .min_by(|a, b| a.1.reliability_cw.total_cmp(&b.1.reliability_cw))
                    .unwrap();
                if incoming.reliability_cw > min_w.reliability_cw {
                    Some(min_i)
                } else {
                    None
                }
            }
            EvictionPolicy::CompetingPreserving => {
                // Count witnesses per BindingHypothesis; protect singletons of minority hypotheses!
                let mut hyp_counts: BTreeMap<BindingHypothesis, usize> = BTreeMap::new();
                for w in &bucket.witnesses {
                    if let Some(h) = BindingHypothesis::from_disposition(w.frozen_disposition) {
                        *hyp_counts.entry(h).or_insert(0) += 1;
                    }
                }
                let inc_hyp = BindingHypothesis::from_disposition(incoming.frozen_disposition);
                let inc_is_new_hyp = inc_hyp.is_some_and(|h| !hyp_counts.contains_key(&h));

                // Prefer evicting from a hypothesis that has count >= 2 (lowest reliability among non-singletons)
                let non_singleton_victim = bucket
                    .witnesses
                    .iter()
                    .enumerate()
                    .filter(|(_, w)| {
                        BindingHypothesis::from_disposition(w.frozen_disposition)
                            .is_some_and(|h| hyp_counts.get(&h).copied().unwrap_or(0) >= 2)
                    })
                    .min_by(|a, b| a.1.reliability_cw.total_cmp(&b.1.reliability_cw))
                    .map(|(i, _)| i);

                if let Some(vi) = non_singleton_victim {
                    if inc_is_new_hyp
                        || incoming.reliability_cw > bucket.witnesses[vi].reliability_cw
                    {
                        Some(vi)
                    } else {
                        None
                    }
                } else {
                    // All entries are unique hypotheses: replace only same-hypothesis weaker entry
                    bucket
                        .witnesses
                        .iter()
                        .enumerate()
                        .filter(|(_, w)| {
                            BindingHypothesis::from_disposition(w.frozen_disposition) == inc_hyp
                        })
                        .min_by(|a, b| a.1.reliability_cw.total_cmp(&b.1.reliability_cw))
                        .and_then(|(i, w)| {
                            if incoming.reliability_cw > w.reliability_cw {
                                Some(i)
                            } else {
                                None
                            }
                        })
                }
            }
        };

        bucket.total_evicted += 1;
        if let Some(vi) = victim_idx_opt {
            bucket.witnesses[vi] = incoming;
        }
        true
    }

    /// Stage B2-B verified `&self` read: ZERO mutation on reads (`&self`, never `&mut self`).
    /// Strictly excludes target self and any overlapping byte span (`w.overlaps_span(t.sb, t.eb)`).
    pub fn read_eligible_witnesses(&self, target: &OperationalCandidate) -> WitnessReadBundle {
        let mut bundle = WitnessReadBundle::default();
        if self.cfg.comparator == RegisterComparator::Dr0FrozenBaseline {
            return bundle;
        }
        if self.cfg.comparator == RegisterComparator::Dr2ObservableDocStats {
            bundle.oof_doc_stats = Some(self.doc_stats.oof_stats_for(target, self.cfg.mode));
            return bundle;
        }

        let trimmed = target.surface.trim();
        let target_key: Cow<'_, str> = if trimmed.bytes().any(|b| b.is_ascii_uppercase()) {
            Cow::Owned(canonical_surface_key(trimmed))
        } else {
            Cow::Borrowed(trimmed)
        };
        let target_bucket = self.buckets.get(target_key.as_ref());
        if let Some(b) = target_bucket {
            bundle.competing_hypotheses = b.hypotheses.clone();
        }
        let target_rels = self.rels_by_target.get(&target.cand_idx);
        if target_rels.is_none() && target_bucket.is_none() {
            return bundle;
        }

        let mut seen_witness_cands: Vec<usize> = Vec::with_capacity(8);
        let mut candidates_out: Vec<RetrievedWitness> = Vec::with_capacity(8);

        if let Some(rels) = target_rels {
            for r in rels {
                if r.rule == AcquisitionRule::Aq7CompetingContradictory {
                    if let Some(w) = self.by_cand_idx.get(&r.source_cand_idx) {
                        let causal_ok = self.cfg.mode != ExecutionMode::CausalPrefixOnly
                            || (w.end_byte <= target.start_byte && !w.overlaps_span(target.start_byte, target.end_byte));
                        if causal_ok {
                            bundle.has_aq7_conflict = true;
                        }
                    }
                    continue;
                }

                if let RegisterComparator::Dr1EnlargedLocalWindow { window_sents } =
                    self.cfg.comparator
                {
                    if r.sentence_distance > window_sents {
                        continue;
                    }
                }

                let src_idx = r.source_cand_idx;
                if src_idx == target.cand_idx {
                    continue;
                }
                let Some(w) = self.by_cand_idx.get(&src_idx) else {
                    continue;
                };
                if self.cfg.retain_r != RetainedCapacity::All
                    && !self
                        .buckets
                        .get(&w.surface_key)
                        .is_some_and(|b| b.witnesses.iter().any(|bw| bw.cand_idx == src_idx))
                {
                    continue;
                }
                if w.overlaps_span(target.start_byte, target.end_byte) {
                    continue;
                }
                if self.cfg.mode == ExecutionMode::CausalPrefixOnly && w.end_byte > target.start_byte {
                    continue;
                }
                if seen_witness_cands.contains(&src_idx) {
                    continue;
                }
                seen_witness_cands.push(src_idx);

                let comp_hyps = self
                    .buckets
                    .get(&w.surface_key)
                    .map_or(1, |b| b.active_competing_classes().max(1));
                let recency_w = if self.cfg.recency_decay > 0.0 {
                    1.0 / (1.0 + self.cfg.recency_decay * (r.sentence_distance as f64))
                } else {
                    1.0
                };
                candidates_out.push(RetrievedWitness {
                    witness: w.clone(),
                    rel_rule: r.rule,
                    rel_origin: r.origin,
                    derivation_rule: r.derivation_rule,
                    rel_strength_rtw: r.strength,
                    sentence_distance: r.sentence_distance,
                    paragraph_distance: r.paragraph_distance,
                    key_competing_hypotheses: comp_hyps,
                    recency_weight: recency_w,
                });
            }
        }

        // Also check direct retained bucket witnesses (for AQ0 exact / AQ1 case if relationship list was pruned)
        if let Some(bucket) = self.buckets.get(target_key.as_ref()) {
            for w in &bucket.witnesses {
                if w.cand_idx == target.cand_idx || w.overlaps_span(target.start_byte, target.end_byte) {
                    continue;
                }
                if self.cfg.mode == ExecutionMode::CausalPrefixOnly && w.end_byte > target.start_byte {
                    continue;
                }
                let sd = (w.sentence_id as isize - target.sentence_id as isize).unsigned_abs();
                if let RegisterComparator::Dr1EnlargedLocalWindow { window_sents } =
                    self.cfg.comparator
                {
                    if sd > window_sents {
                        continue;
                    }
                }
                if !self.cfg.acq_cfg.aq0_exact && !self.cfg.acq_cfg.aq1_case {
                    continue;
                }
                let exact = w.start_byte < w.end_byte
                    && target.surface.trim() == w.surface_key; // fallback check
                let rule = if exact || self.cfg.acq_cfg.aq0_exact {
                    AcquisitionRule::Aq0ExactSurface
                } else {
                    AcquisitionRule::Aq1CaseNormalized
                };
                if !self.cfg.acq_cfg.is_enabled(rule) {
                    continue;
                }
                if seen_witness_cands.contains(&w.cand_idx) {
                    continue;
                }
                seen_witness_cands.push(w.cand_idx);
                let pd = (w.paragraph_id as isize - target.paragraph_id as isize).unsigned_abs();
                let recency_w = if self.cfg.recency_decay > 0.0 {
                    1.0 / (1.0 + self.cfg.recency_decay * (sd as f64))
                } else {
                    1.0
                };
                candidates_out.push(RetrievedWitness {
                    witness: w.clone(),
                    rel_rule: rule,
                    rel_origin: RelationshipOrigin::CaseFoldedSurfaceMatch,
                    derivation_rule: "BUCKET_DIRECT_SURFACE_MATCH",
                    rel_strength_rtw: 0.95,
                    sentence_distance: sd,
                    paragraph_distance: pd,
                    key_competing_hypotheses: bucket.active_competing_classes().max(1),
                    recency_weight: recency_w,
                });
            }
        }

        // Order witnesses deterministically according to comparator / eviction priority
        match self.cfg.comparator {
            RegisterComparator::Dr5RecencyConditioned => {
                candidates_out.sort_by(|a, b| {
                    a.sentence_distance
                        .cmp(&b.sentence_distance)
                        .then_with(|| {
                            (b.witness.reliability_cw * b.rel_strength_rtw * b.recency_weight)
                                .total_cmp(&(a.witness.reliability_cw * a.rel_strength_rtw * a.recency_weight))
                        })
                        .then_with(|| a.witness.cand_idx.cmp(&b.witness.cand_idx))
                });
            }
            _ => match self.cfg.eviction {
                EvictionPolicy::NearestEligible | EvictionPolicy::MostRecent => {
                    candidates_out.sort_by(|a, b| {
                        a.sentence_distance
                            .cmp(&b.sentence_distance)
                            .then_with(|| {
                                b.witness
                                    .reliability_cw
                                    .total_cmp(&a.witness.reliability_cw)
                            })
                            .then_with(|| a.witness.cand_idx.cmp(&b.witness.cand_idx))
                    });
                }
                _ => {
                    candidates_out.sort_by(|a, b| {
                        (b.witness.reliability_cw * b.rel_strength_rtw)
                            .total_cmp(&(a.witness.reliability_cw * a.rel_strength_rtw))
                            .then_with(|| a.sentence_distance.cmp(&b.sentence_distance))
                            .then_with(|| a.witness.cand_idx.cmp(&b.witness.cand_idx))
                    });
                }
            },
        }

        bundle.raw_eligible_count = candidates_out.len();
        let k_lim = self.cfg.read_k.limit();
        if candidates_out.len() > k_lim {
            candidates_out.truncate(k_lim);
            bundle.truncated_by_k_read = true;
        }
        bundle.witnesses = candidates_out;
        bundle
    }

    pub fn clear(&mut self) {
        self.refresh_peak();
        self.buckets.clear();
        self.by_cand_idx.clear();
        self.rels_by_target.clear();
        self.doc_stats = DocObservableStats::default();
        self.next_write_seq = 1;
    }

    pub fn memory_accounting(&self) -> RegisterMemoryAccounting {
        let struct_stack_bytes = std::mem::size_of::<Self>();
        let key_table_bytes = self.buckets.len()
            * (std::mem::size_of::<String>() + std::mem::size_of::<WitnessKeyBucket>() + 24)
            + self.by_cand_idx.len()
                * (std::mem::size_of::<usize>() + std::mem::size_of::<WitnessEntry>() + 24);
        let mut witness_slots_bytes = 0usize;
        let mut string_arena_bytes = 0usize;
        let mut competing_slots_bytes = 0usize;
        let mut active_witnesses = 0usize;
        let mut active_competing_keys = 0usize;

        for (k, b) in &self.buckets {
            string_arena_bytes += k.capacity();
            witness_slots_bytes += b.witnesses.capacity() * std::mem::size_of::<WitnessEntry>();
            for w in &b.witnesses {
                string_arena_bytes += w.surface_key.capacity();
            }
            competing_slots_bytes +=
                b.hypotheses.capacity() * std::mem::size_of::<CompetingHypothesisSummary>();
            active_witnesses += b.witnesses.len();
            if b.hypotheses.len() > 1 {
                active_competing_keys += 1;
            }
        }
        let doc_stats_bytes = self.doc_stats.byte_capacity();
        let mut rel_index_bytes = self.rels_by_target.len()
            * (std::mem::size_of::<usize>() + std::mem::size_of::<Vec<OperationalRelationship>>() + 24);
        for v in self.rels_by_target.values() {
            rel_index_bytes += v.capacity() * std::mem::size_of::<OperationalRelationship>();
        }
        let total_allocated_bytes = struct_stack_bytes
            + key_table_bytes
            + witness_slots_bytes
            + string_arena_bytes
            + competing_slots_bytes
            + doc_stats_bytes
            + rel_index_bytes;
        let live_bytes = struct_stack_bytes
            + self.buckets.len() * std::mem::size_of::<WitnessKeyBucket>()
            + active_witnesses * std::mem::size_of::<WitnessEntry>()
            + doc_stats_bytes;

        RegisterMemoryAccounting {
            struct_stack_bytes,
            key_table_bytes,
            witness_slots_bytes,
            string_arena_bytes,
            competing_slots_bytes,
            doc_stats_bytes,
            rel_index_bytes,
            total_allocated_bytes,
            live_bytes,
            peak_allocated_bytes: self.peak_allocated_bytes.max(total_allocated_bytes),
            heap_alloc_count: self.heap_alloc_count,
            realloc_count: self.realloc_count,
            eviction_count: self.eviction_count,
            active_keys: self.buckets.len(),
            active_witnesses,
            active_competing_keys,
        }
    }

    fn refresh_peak(&mut self) {
        let cur = self.memory_accounting().total_allocated_bytes;
        if cur > self.peak_allocated_bytes {
            self.peak_allocated_bytes = cur;
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use crate::acquisition::{acquire_operational_relationships, OperationalDocument};

    fn mk_cand(
        idx: usize,
        sb: u32,
        eb: u32,
        sent: u32,
        surf: &str,
        disp: RecognitionDisposition,
        tp: f64,
    ) -> OperationalCandidate {
        let bt = match disp {
            RecognitionDisposition::EntityTyped(c) => c,
            _ => EntityClass::Person,
        };
        OperationalCandidate {
            cand_idx: idx,
            start_byte: sb,
            end_byte: eb,
            tok_start: idx as u32,
            tok_end: idx as u32 + 1,
            sentence_id: sent,
            paragraph_id: 0,
            section_id: 0,
            surface: surf.to_string(),
            p6_origin_mask: 1,
            p6_pattern_id: 0,
            z_e: 1.5,
            q: 0.85,
            z_t: [0.5, 0.1, 0.1, 0.1],
            r_probs: [tp, (1.0 - tp) / 3.0, (1.0 - tp) / 3.0, (1.0 - tp) / 3.0],
            z_u: 2.0,
            u: 0.9,
            best_type: bt,
            best_type_prob: tp,
            second_type_prob: (1.0 - tp) / 3.0,
            admitted_pre_bc1: true,
            bc1_suppressed: false,
            admitted_post_bc1: true,
            frozen_disposition: disp,
            feature_digest_u64: idx as u64,
            base_feat_count: 10,
            rf3_feat_count: 1,
            rf1_feat_count: 2,
        }
    }

    #[test]
    fn dr6_competing_preserving_retains_both_hypotheses_under_bounded_r2() {
        let text = "Jordan met X. Jordan went Y. Jordan ran Z. Jordan in W.";
        let c0 = mk_cand(0, 0, 6, 0, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.88);
        let c1 = mk_cand(1, 14, 20, 1, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.86);
        let c2 = mk_cand(2, 29, 35, 2, "Jordan", RecognitionDisposition::EntityTyped(EntityClass::Place), 0.84);
        let c3 = mk_cand(3, 44, 50, 3, "Jordan", RecognitionDisposition::EntityTypeUnknown, 0.35);

        let doc = OperationalDocument {
            doc_id: "d".to_string(),
            generation_id: "DVRVGEN2".to_string(),
            generation_sha256: "s".to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 13), (14, 28), (29, 43), (44, text.len() as u32)],
            paragraph_spans: vec![(0, text.len() as u32)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0.clone(), c1.clone(), c2.clone(), c3.clone()],
        };
        let (rels, _) = acquire_operational_relationships(&doc, &AcquisitionConfig::ALL);

        let mut cfg = RegisterConfig::for_comparator(
            RegisterComparator::Dr6CompetingScopedBindings,
            ExecutionMode::CausalPrefixOnly,
        );
        cfg.retain_r = RetainedCapacity::Two;
        cfg.read_k = ReadCardinality::Two;
        let mut reg = ExactWitnessRegister::new(cfg);
        reg.load_relationships(&rels);

        assert!(reg.write_frozen_witness(&c0));
        assert!(reg.write_frozen_witness(&c1));
        assert!(reg.write_frozen_witness(&c2));
        assert!(!reg.write_frozen_witness(&c3)); // EntityTypeUnknown never anchored

        // Immutable read (&self) preserves both Person and Place under R=2!
        let bundle = reg.read_eligible_witnesses(&c3);
        assert_eq!(bundle.witnesses.len(), 2);
        assert!(bundle
            .witnesses
            .iter()
            .any(|w| w.witness.frozen_disposition == RecognitionDisposition::EntityTyped(EntityClass::Person)));
        assert!(bundle
            .witnesses
            .iter()
            .any(|w| w.witness.frozen_disposition == RecognitionDisposition::EntityTyped(EntityClass::Place)));
        assert_eq!(bundle.competing_hypotheses.len(), 2);
        assert!(reg.memory_accounting().total_allocated_bytes > 0);
    }

    #[test]
    fn dr1_enlarged_local_respects_window_and_excludes_overlaps() {
        let text = "Alice Corp works. S1. S2. S3. S4. Alice Corp grew.";
        let c0 = mk_cand(0, 0, 10, 0, "Alice Corp", RecognitionDisposition::EntityTyped(EntityClass::Org), 0.90);
        let c1_ov = mk_cand(1, 0, 5, 0, "Alice", RecognitionDisposition::EntityTyped(EntityClass::Person), 0.95);
        let c2 = mk_cand(2, 34, 44, 5, "Alice Corp", RecognitionDisposition::EntityTypeUnknown, 0.32);

        let doc = OperationalDocument {
            doc_id: "d".to_string(),
            generation_id: "DVRVGEN2".to_string(),
            generation_sha256: "s".to_string(),
            text: text.to_string(),
            sentence_spans: vec![(0, 17), (18, 21), (22, 25), (26, 29), (30, 33), (34, 50)],
            paragraph_spans: vec![(0, 50)],
            section_markers: vec![0],
            tokens: Vec::new(),
            candidates: vec![c0.clone(), c1_ov.clone(), c2.clone()],
        };
        let (rels, _) = acquire_operational_relationships(&doc, &AcquisitionConfig::ALL);

        let mut reg_w3 = ExactWitnessRegister::new(RegisterConfig::for_comparator(
            RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 3 },
            ExecutionMode::CausalPrefixOnly,
        ));
        reg_w3.load_relationships(&rels);
        reg_w3.write_frozen_witness(&c0);
        reg_w3.write_frozen_witness(&c1_ov);
        // Distance is 5 > 3 => W=3 finds 0 witnesses
        assert_eq!(reg_w3.read_eligible_witnesses(&c2).witnesses.len(), 0);

        let mut reg_w5 = ExactWitnessRegister::new(RegisterConfig::for_comparator(
            RegisterComparator::Dr1EnlargedLocalWindow { window_sents: 5 },
            ExecutionMode::CausalPrefixOnly,
        ));
        reg_w5.load_relationships(&rels);
        reg_w5.write_frozen_witness(&c0);
        // Distance is 5 <= 5 => W=5 finds c0!
        assert_eq!(reg_w5.read_eligible_witnesses(&c2).witnesses.len(), 1);
    }
}
