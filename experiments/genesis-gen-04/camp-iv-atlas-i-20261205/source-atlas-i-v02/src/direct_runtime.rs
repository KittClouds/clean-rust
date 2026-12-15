//! Isolated GEN-03 Execution Runtime supporting BaselineMaterialized, DeadExtractionElim,
//! and DirectDenseScratch packing over resident `DenseScratch` without mutating any math or GEN-02 sources.

#[cfg(all(feature = "w1_active", not(feature = "o1_compact")))]
compile_error!("W1 active addressing builds on the O1 compact representation (o1_compact)");
#[cfg(all(feature = "w1_active", feature = "o1_shadow"))]
compile_error!("W1 active addressing and the O1 shadow are separate builds");
#[cfg(all(feature = "w1_e", not(feature = "w1_active")))]
compile_error!("w1_e requires w1_active");

use crate::pos_store::PosLayout;
#[cfg(all(feature = "idx_p2_alchemist", not(feature = "idx_p2_quicksilver")))]
use crate::impact_codec::{ImpactChannel, ImpactStore, ImpactTermDecoder};
#[cfg(feature = "idx_p2_quicksilver")]
use crate::impact_direct::{DirectImpactChannel, DirectImpactStore, DirectImpactTermDecoder};
use std::cmp::Ordering;

use hashbrown::HashMap;
use serde::Serialize;

use crate::acq_v01::{
    compound_identity_key, compound_surface_key, for_each_compound_segment, idf, idf_oov_max,
    scan_compound_spans, scan_token_spans, stem_ascii_inflection, AcqV01Config, CompoundSpan,
    OovPolicy, StemWinnerPolicy, TokSpan, COMPOUND_KEY_BUF, STEM_BUF,
};
use crate::engine::{
    extract_compound_canonical_aliases, morph_canonical_stem, OrderScope, TemporalMode,
    VariantConfig,
};
use crate::entropy_math::{
    beta, finalize_pci, historical_entropy_term, EntropyArm, EntropyDiagnosticSummary,
    PostingAccumulator,
};
use crate::osel;
use crate::pack_eval::{
    pack_cost_normalized_density, pack_greedy, tokenize_qps_exact, ArmPackOutcome, AtlasPacket,
    PassageRecord, SemanticFoil, SpanWitness,
};
use crate::telemetry::{
    AcqCounters, MechanismActivity, MechanismId, TelemetryEvent, TelemetryOff, TelemetrySink,
    MECHANISM_COUNT,
};
use crate::v3_math::{
    adjustment_multiplier_bound, classify_unselected, coherence_multiplier_bound,
    continuous_factor, marginal_coverage, marginal_utility, normalized_cost, weighted_coverage,
    weighted_jaccard, MissReason, RelevanceMode, SelectionStep, StopReason, UtilityBreakdown,
    V3Admission, V3Config, V3Delivery, V3DiagnosticSummary, BOUND_TOLERANCE, MAX_SELECTED,
};

const MAX_GROUPS: usize = 32;
/// Expansion slots per query group: literal, historical alias/morph, and (GEN-ACQ only) the
/// inflection key or up to six compound fragments plus the surface and identity keys.
const MAX_EXPANSIONS: usize = 10;
// O1: ordinals are k+1 in u8; the expansion capacity must fit.
const _: () = assert!(MAX_EXPANSIONS <= u8::MAX as usize);

#[derive(Clone, Copy)]
struct GroupItems {
    kinds: [WinnerKind; MAX_EXPANSIONS],
    quals: [f32; MAX_EXPANSIONS],
    /// Bit `k` set: expansion `k` accumulates additively (M04.1b fragment evidence).
    additive: u16,
    cnt: usize,
}

impl GroupItems {
    const EMPTY: Self = Self {
        kinds: [WinnerKind::None; MAX_EXPANSIONS],
        quals: [0.0; MAX_EXPANSIONS],
        additive: 0,
        cnt: 0,
    };

    #[inline]
    fn push(&mut self, kind: WinnerKind, q: f32, additive: bool) -> bool {
        if self.cnt >= MAX_EXPANSIONS {
            return false;
        }
        self.kinds[self.cnt] = kind;
        self.quals[self.cnt] = q;
        if additive {
            self.additive |= 1 << self.cnt;
        }
        self.cnt += 1;
        true
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub enum ExecMode {
    BaselineMaterialized,
    DeadExtractionElim,
    DirectDenseScratch,
}

impl ExecMode {
    pub fn as_str(&self) -> &'static str {
        match self {
            ExecMode::BaselineMaterialized => "baseline_materialized",
            ExecMode::DeadExtractionElim => "dead_extraction_elim",
            ExecMode::DirectDenseScratch => "direct_dense_scratch",
        }
    }
}

#[derive(Clone, Copy, Debug)]
pub struct DirectPackSummary {
    pub used_bytes: usize,
    pub used_tokens: usize,
    pub complete: bool,
    pub n_foils_packed: usize,
    pub n_stale_packed: usize,
    pub stale_evidence_excluded: bool,
}

#[derive(Clone, Copy)]
struct DensePosting {
    #[cfg(not(feature = "ct1_ef"))]
    doc: u32,
    #[cfg(not(feature = "idx_p2_alchemist"))]
    impact: f32,
}

#[cfg(not(feature = "idx_p2_alchemist"))]
impl DensePosting {
    fn with_impact(doc: u32, impact: f32) -> Self {
        #[cfg(feature = "ct1_ef")]
        {
            let _ = doc;
            Self { impact }
        }
        #[cfg(not(feature = "ct1_ef"))]
        {
            Self { doc, impact }
        }
    }
}

#[cfg(feature = "ct1_ef")]
struct BuiltPostings {
    postings: Vec<Vec<DensePosting>>,
    doc_ids: Vec<Vec<u32>>,
}

#[cfg(not(feature = "ct1_ef"))]
type BuiltPostings = Vec<Vec<DensePosting>>;

#[cfg(feature = "ct1_ef")]
enum DocumentIdCursor<'a> {
    Raw(std::iter::Enumerate<std::slice::Iter<'a, u32>>),
    EliasFano(crate::doc_id_ef::EliasFanoCursor<'a>),
}

#[cfg(feature = "ct1_ef")]
impl DocumentIdCursor<'_> {
    fn next_checked(&mut self) -> Result<Option<(usize, u32)>, &'static str> {
        match self {
            Self::Raw(values) => Ok(values.next().map(|(ordinal, &document)| (ordinal, document))),
            Self::EliasFano(cursor) => cursor.next_checked(),
        }
    }
}

#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub struct DensePos {
    pub field: u16,
    pub pos: u32,
    pub seg: u16,
}

#[derive(Clone, Copy, Eq, PartialEq)]
enum HelperKind {
    AuxCopula,
    ByPrep,
}

#[derive(Clone, Copy)]
struct DenseHelper {
    field: u16,
    pos: u32,
    seg: u16,
    kind: HelperKind,
}

struct DenseTemporal {
    valid_from: Option<i64>,
    valid_to: Option<i64>,
    rev_group_id: Option<u32>,
}

#[derive(Clone, Debug, Serialize)]
pub struct DenseFootprint {
    pub base_index_bytes: usize,
    pub alias_index_bytes: usize,
    pub morph_index_bytes: usize,
    pub helper_index_bytes: usize,
    pub temporal_meta_bytes: usize,
    /// GEN-ACQ v01 `M04.2b` inflection channel (zero for frozen profiles).
    pub stem_index_bytes: usize,
    /// GEN-ACQ v01 `M04.1b` compound surface/identity channel (zero for frozen profiles).
    pub compound_index_bytes: usize,
    /// GEN-V3-ENTROPY-00 query-time statistics (`h`, `H_R`); zero unless an entropy arm.
    pub entropy_index_bytes: usize,
    pub total_index_bytes: usize,
}

/// GEN-V3-ENTROPY-00: per-channel distributional statistics, indexed by term id.
#[derive(Clone, Debug, Default)]
pub struct ChannelEntropy {
    /// Scoring multiplier `h = 1 + J~` from occurrence-rate PCI.
    pub h: Vec<f32>,
    /// Historical ResoRank entropy `H_R` (raw physical tf, sigmoid, upstream guards).
    pub hr: Vec<f32>,
    /// Normalized PCI `J~` from occurrence rates (primary), raw counts, parent-normalized TF.
    pub j_rate: Vec<f32>,
    pub j_raw: Vec<f32>,
    pub j_ntf: Vec<f32>,
    pub df: Vec<u32>,
    pub total_occ: Vec<u32>,
    /// Terms whose raw rate-PCI fell outside its mathematical range before clamping.
    pub out_of_range: u32,
}

/// GEN-V3-ENTROPY-00 index-time statistics for all posting channels (never pooled).
#[derive(Clone, Debug, Default)]
pub struct EntropyIndex {
    pub n_docs: usize,
    pub lit: ChannelEntropy,
    pub alias: ChannelEntropy,
    pub morph: ChannelEntropy,
    pub stem: ChannelEntropy,
    pub compound: ChannelEntropy,
    /// Repeated `(field, position)` representations removed within a term (mass not added).
    pub duplicate_occurrences_removed: u64,
    pub build_ns: u64,
    /// Bytes needed at query time (`h` and `H_R`, f32 each, per term).
    pub scoring_bytes: usize,
    /// Bytes of the descriptive arrays (three PCI variants, df, total occurrences).
    pub diagnostic_bytes: usize,
}

/// One visible query group's entropy view (diagnostic).
#[derive(Clone, Debug)]
pub struct EntropyGroupRow {
    pub group: usize,
    pub channel: &'static str,
    pub term: String,
    pub df: usize,
    pub idf: f64,
    pub pci_j_norm: f64,
    pub pci_h: f64,
    pub historical_entropy: f64,
    pub e_g: f64,
    pub visible_share: f64,
    pub pci_share: f64,
}

/// One indexed term's distributional statistics (diagnostic).
#[derive(Clone, Debug)]
pub struct EntropyTermRow {
    pub channel: &'static str,
    pub term: String,
    pub df: u32,
    pub total_occ: u32,
    pub idf: f64,
    pub pci_rate: f64,
    pub pci_raw: f64,
    pub pci_ntf: f64,
    pub h: f64,
    pub historical_entropy: f64,
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum WinnerKind {
    None,
    Lit(u32),
    Alias(u32),
    Morph(u32),
    /// GEN-ACQ `M04.2b` inflection key.
    Stem(u32),
    /// GEN-ACQ `M04.1b` compound surface or identity key.
    Compound(u32),
    /// GEN-ACQ `M04.1b` scattered fragment literal (additive, subordinate credit).
    Frag(u32),
}

#[cfg(feature = "cv_cost_observatory")]
#[inline]
fn cv_winner_kind(channel: usize, term: u32) -> WinnerKind {
    match channel {
        0 => WinnerKind::Lit(term),
        1 => WinnerKind::Alias(term),
        2 => WinnerKind::Morph(term),
        3 => WinnerKind::Stem(term),
        4 => WinnerKind::Compound(term),
        _ => unreachable!("CV channel is within the frozen five-channel schema"),
    }
}

/// S1b physical work counters (compile-time feature `s1_counters` only). Exactly the S0 coordinates
/// plus structural attempts and exclusions. Read by no retrieval logic.
#[cfg(feature = "s1_counters")]
#[derive(Clone, Copy, Debug, Default)]
pub struct S1WorkCounters {
    pub posting_visits: u64,
    pub touched_first: u64,
    pub occupied_slots: u64,
    pub winner_updates: u64,
    pub additive_accumulations: u64,
    pub max_replacements: u64,
    pub initial_max_assignments: u64,
    pub equal_impact_ties: u64,
    pub groups: u64,
    pub singleton_groups: u64,
    pub singleton_posting_visits: u64,
    pub structural_attempts: u64,
    pub structural_excluded: u64,
}

/// S1c group classes for traversal decomposition: 0 empty, 1 singleton non-additive,
/// 2 multi-expansion non-additive, 3 any additive expansion present.
pub const S1C_CLASSES: usize = 4;
pub const S1C_CLASS_NAMES: [&str; S1C_CLASSES] = [
    "empty",
    "singleton_nonadditive",
    "multi_expansion_nonadditive",
    "additive_present",
];

/// S1c eligibility and traversal decomposition counters (compile-time feature `s1c_counters` only).
/// Read by no retrieval logic. Counts are exact; byte fields are logical (layout-derived), not
/// allocator or cache measurements.
#[cfg(feature = "s1c_counters")]
#[derive(Clone, Copy, Debug, Default)]
pub struct S1cWorkCounters {
    // ---- eligibility (v3_build_pool) ----
    pub elig_touched: u64,
    pub elig_below_floor: u64,
    pub elig_zero_coverage: u64,
    pub elig_mindf_calls: u64,
    pub elig_mindf_slots_examined: u64,
    pub elig_mindf_nonnone_slots: u64,
    pub elig_reject_mindf: u64,
    pub elig_reject_visible: u64,
    pub elig_tier1: u64,
    pub elig_tier2: u64,
    pub elig_eligible_pre_cap: u64,
    pub elig_acquired_post_cap: u64,
    pub elig_scored_post_depth: u64,
    pub elig_inventory_records: u64,
    pub elig_inventory_bytes_logical: u64,
    // ---- traversal (group loop), indexed by S1C class ----
    pub trav_groups: [u64; S1C_CLASSES],
    pub trav_postings: [u64; S1C_CLASSES],
    pub trav_first_touch: [u64; S1C_CLASSES],
    pub trav_initial_assign: [u64; S1C_CLASSES],
    pub trav_replacements: [u64; S1C_CLASSES],
    pub trav_rejected_competitors: [u64; S1C_CLASSES],
    pub trav_literal_first_skips: u64,
    pub trav_active_width: u64,
    pub trav_winner_reset_bytes_logical: u64,
    pub trav_other_reset_bytes_logical: u64,
}

/// S1c group class of one query group (compile-time features `s1c_timers` / `s1c_counters` only).
#[cfg(any(feature = "s1c_timers", feature = "s1c_counters"))]
#[inline]
fn s1c_group_class(cnt: usize, additive: u16) -> usize {
    if cnt == 0 {
        0
    } else if additive != 0 {
        3
    } else if cnt == 1 {
        1
    } else {
        2
    }
}

/// O-SEL-1 diagnostic counters (feature `osel_counters` only; absent from principal timing builds).
#[cfg(feature = "osel_counters")]
#[derive(Debug, Default)]
pub struct OselCounters {
    /// Complete eligible inventory size E of the last V3 query.
    pub eligible_len: u64,
    /// Admitted prefix length P = min(E, K_A) of the last V3 query.
    pub admitted_len: u64,
    /// Comparator invocations in the selection and prefix sort of the last query.
    pub comparisons: u64,
    /// Calls to the lazy full-inventory accessor (must stay zero on the retrieval path).
    pub lazy_inventory_calls: std::sync::atomic::AtomicU64,
}

/// W1 counters: per-query width transitions and reallocation work (feature `w1_active`).
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct W1Counters {
    pub queries: u64,
    pub width_transitions: u64,
    pub grow_events: u64,
    pub shrink_events: u64,
    pub init_elements: u64,
}

/// W1 shadow statistics: active-width shadow compared with the fixed-width authoritative state.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct W1ShadowStats {
    pub checks: u64,
    pub kind_mismatch: u64,
    pub occupancy_mismatch: u64,
    pub score_mismatch: u64,
    pub qual_mismatch: u64,
}

/// W1 storage report: physical length and capacity of the winner arrays, and the addressing stride.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct W1Storage {
    pub docs: usize,
    pub stride: usize,
    pub score_len: usize,
    pub score_capacity: usize,
    pub ord_len: usize,
    pub ord_capacity: usize,
}

/// W1: size `v` to `need` elements. Growth zero-fills the new tail (counted as initialization).
/// Shrinking happens only when `reclaim` is set (W1-E); W1-H keeps the high-water allocation.
#[cfg(feature = "w1_active")]
fn w1_fit<T: Clone>(v: &mut Vec<T>, need: usize, fill: T, reclaim: bool, c: &mut W1Counters) {
    let len = v.len();
    if len < need {
        v.resize(need, fill);
        c.grow_events += 1;
        c.init_elements += (need - len) as u64;
    } else if reclaim && len > need {
        v.truncate(need);
        v.shrink_to_fit();
        c.shrink_events += 1;
    }
}

pub struct DenseScratch {
    /// Addressing width of the winner arrays for the current query (MAX_GROUPS when fixed).
    stride: usize,
    #[cfg(feature = "w1_active")]
    w1_alloc_stride: usize,
    #[cfg(feature = "w1_active")]
    w1c: W1Counters,
    #[cfg(feature = "w1_shadow")]
    w1s_cur: usize,
    #[cfg(feature = "w1_shadow")]
    w1s_prev: usize,
    #[cfg(feature = "w1_shadow")]
    w1s_on: bool,
    #[cfg(feature = "w1_shadow")]
    w1s: W1ShadowStats,
    /// S1b stage timers (compile-time feature `s1_timers` only; absent from the C0 build).
    #[cfg(feature = "s1_timers")]
    pub s1m: [u64; 8],
    #[cfg(feature = "s1_timers")]
    pub s1m_t0: Option<std::time::Instant>,
    #[cfg(feature = "s1_counters")]
    pub s1w: S1WorkCounters,
    /// S1c sub-boundaries inside v3_build_pool (feature `s1c_timers` only), nanoseconds since query start.
    /// 0 entry, 1 after eligibility scan, 2 after pre-scoring sort, 3 after inventory recording,
    /// 4 after acquisition-cap and depth truncation.
    #[cfg(feature = "s1c_timers")]
    pub s1c_m: [u64; 5],
    /// S1c traversal time per group class (sum of per-group intervals; feature `s1c_timers` only).
    #[cfg(feature = "s1c_timers")]
    pub s1c_group_ns: [u64; S1C_CLASSES],
    #[cfg(feature = "s1c_counters")]
    pub s1c: S1cWorkCounters,
    doc_stamp: Vec<u32>,
    epoch: u32,
    touched: Vec<u32>,
    /// Positional decoder workspace (research layouts; empty for the nested reference).
    pos_buf: Vec<DensePos>,
    /// Bounded query-local P2 navigation state; a zero-sized stub is used in reference builds.
    nav_cache: crate::pos_store::NavCache,
    lexical: Vec<f32>,
    cov_weight: Vec<f32>,
    winners_score: Vec<f32>,
    winners_qual: Vec<f32>,
    winners_kind: Vec<WinnerKind>,
    /// O1 (feature `o1_compact`): true when the current query uses compact storage.
    #[cfg(feature = "o1_compact")]
    compact: bool,
    /// O1 (feature `o1_compact`): ordinal per slot; 0 unmatched, k+1 expansion position k.
    #[cfg(feature = "o1_compact")]
    winners_ord: Vec<u8>,
    /// O1 (features `o1_compact`, `o1_shadow`): descriptor of the current query per group position.
    #[cfg(any(feature = "o1_compact", feature = "o1_shadow"))]
    desc_kind: [[WinnerKind; MAX_EXPANSIONS]; MAX_GROUPS],
    #[cfg(any(feature = "o1_compact", feature = "o1_shadow"))]
    desc_qual: [[f32; MAX_EXPANSIONS]; MAX_GROUPS],
    /// O1 shadow (feature `o1_shadow`): independent score and ordinal state.
    #[cfg(feature = "o1_shadow")]
    sh_score: Vec<f32>,
    #[cfg(feature = "o1_shadow")]
    sh_ord: Vec<u8>,
    #[cfg(feature = "o1_shadow")]
    pub o1s: O1ShadowStats,
    #[cfg(feature = "o1_counters")]
    pub o1c: O1Counters,
    pool_cands: Vec<(f32, u32, f32)>,
    pre_cap_candidates: usize,
    mechanism_activity: [MechanismActivity; MECHANISM_COUNT],
    pool_scored: Vec<(f64, u32)>,
    by_field: [Vec<(u32, u16, u64)>; 2],
    fpg: Vec<(u32, u16, u64)>,
    menu_cur_g: Vec<f32>,
    menu_pool_max_g: Vec<f32>,
    menu_remaining: Vec<(f64, u32)>,
    rev_max: Vec<i64>,
    // GEN-03 resident direct-packing buffers (preallocated, zero warm growth)
    pub out_internal_docs: Vec<u32>,
    doc_final_scores: Vec<f64>,
    pack_menu_max_g: Vec<f32>,
    pack_cur_g: Vec<f32>,
    pack_rem_docs: Vec<u32>,
    pack_sel_docs: Vec<u32>,
    pack_att_docs: Vec<u32>,
    // GEN-ACQ v01 resident buffers (allocated once; unused by frozen profiles)
    doc_tier: Vec<u8>,
    cov_uniform: Vec<f32>,
    cov_visible: Vec<f32>,
    acq_counters: AcqCounters,
    // GEN-V3-MATH resident buffers (allocated once; unused by frozen and GEN-ACQ profiles)
    v3_diag: V3DiagnosticSummary,
    /// O-SEL-1: complete eligible tuples of the last V3 query (permuted; the admitted prefix is
    /// ordered). Source for the lazily materialized full inventory; never read by retrieval.
    elig_cands: Vec<(f32, u32, f32)>,
    #[cfg(feature = "osel_counters")]
    pub osel: OselCounters,
    doc_prerank: Vec<u16>,
    v3_wg: [f32; MAX_GROUPS],
    v3_group_count: usize,
    v3_smax: f64,
    v3_sel: Vec<u32>,
    // GEN-V3-MATH-01 (Flight 03) recorded witness-utility state
    v3_steps: [SelectionStep; MAX_SELECTED],
    v3_nsteps: usize,
    v3_final_cur: [f32; MAX_GROUPS],
    v3_final_masks: [u64; MAX_SELECTED],
    v3_rem_bytes: usize,
    v3_rem_tokens: usize,
    v3_item_limit_hit: bool,
    v3_rel_denom: f64,
    v3_byte_budget: usize,
    v3_token_budget: Option<usize>,
    // GEN-V3-ENTROPY-00 per-query state (caller-owned, allocation-free on the query path)
    ent_rpci: [f32; MAX_GROUPS],
    ent_e: [f32; MAX_GROUPS],
    ent_rep: [WinnerKind; MAX_GROUPS],
    ent_diag: EntropyDiagnosticSummary,
    ent_lex: Vec<f32>,
    ent_ratio_sum: f64,
    ent_ratio_n: u32,
    // GEN-V4-01B competitive scheduler (caller-owned; None selects the historical loop)
    pub competitive_k: Option<usize>,
    pub competitive_cert: crate::competitive::CompetitiveCertificate,
    pub bound_audit: crate::competitive::BoundAudit,
    pub audit_on: bool,
    /// Verification-only adversarial control: replaces the proven multiplier when set.
    pub k_override: Option<f64>,
}

impl DenseScratch {
    /// S1b mark start (feature-gated).
    #[cfg(feature = "s1_timers")]
    pub fn s1_mark_start(&mut self) {
        self.s1m_t0 = Some(std::time::Instant::now());
        self.s1m = [0; 8];
        #[cfg(feature = "s1c_timers")]
        {
            self.s1c_m = [0; 5];
            self.s1c_group_ns = [0; S1C_CLASSES];
        }
    }

    /// S1b mark at a source boundary (feature-gated). Stores nanoseconds since the query start.
    #[cfg(feature = "s1_timers")]
    #[inline]
    pub fn s1_mark(&mut self, idx: usize) {
        let t0 = self.s1m_t0.expect("mark start");
        self.s1m[idx] = t0.elapsed().as_nanos() as u64;
    }

    /// S1c sub-boundary mark inside v3_build_pool (feature-gated). Nanoseconds since the query start.
    #[cfg(feature = "s1c_timers")]
    #[inline]
    pub fn s1c_mark(&mut self, idx: usize) {
        let t0 = self.s1m_t0.expect("mark start");
        self.s1c_m[idx] = t0.elapsed().as_nanos() as u64;
    }

    pub fn with_capacity(n_docs: usize, n_rev_groups: usize) -> Self {
        Self {
            stride: MAX_GROUPS,
            #[cfg(feature = "w1_active")]
            w1_alloc_stride: 0,
            #[cfg(feature = "w1_active")]
            w1c: W1Counters::default(),
            #[cfg(feature = "w1_shadow")]
            w1s_cur: 0,
            #[cfg(feature = "w1_shadow")]
            w1s_prev: 0,
            #[cfg(feature = "w1_shadow")]
            w1s_on: false,
            #[cfg(feature = "w1_shadow")]
            w1s: W1ShadowStats::default(),
            #[cfg(feature = "s1_counters")]
            s1w: S1WorkCounters::default(),
            #[cfg(feature = "s1_timers")]
            s1m: [0; 8],
            #[cfg(feature = "s1_timers")]
            s1m_t0: None,
            #[cfg(feature = "s1c_timers")]
            s1c_m: [0; 5],
            #[cfg(feature = "s1c_timers")]
            s1c_group_ns: [0; S1C_CLASSES],
            #[cfg(feature = "s1c_counters")]
            s1c: S1cWorkCounters::default(),
            doc_stamp: vec![0; n_docs],
            epoch: 0,
            touched: Vec::with_capacity(n_docs.min(512)),
            pos_buf: Vec::new(),
            nav_cache: crate::pos_store::NavCache::new(),
            lexical: vec![0.0; n_docs],
            cov_weight: vec![0.0; n_docs],
            winners_score: if cfg!(feature = "w1_active") {
                Vec::new()
            } else {
                vec![0.0; n_docs * MAX_GROUPS]
            },
            #[cfg(not(feature = "o1_compact"))]
            winners_qual: vec![0.0; n_docs * MAX_GROUPS],
            #[cfg(not(feature = "o1_compact"))]
            winners_kind: vec![WinnerKind::None; n_docs * MAX_GROUPS],
            #[cfg(feature = "o1_compact")]
            winners_qual: Vec::new(),
            #[cfg(feature = "o1_compact")]
            winners_kind: Vec::new(),
            #[cfg(feature = "o1_compact")]
            compact: false,
            #[cfg(feature = "o1_compact")]
            winners_ord: if cfg!(feature = "w1_active") {
                Vec::new()
            } else {
                vec![0u8; n_docs * MAX_GROUPS]
            },
            #[cfg(any(feature = "o1_compact", feature = "o1_shadow"))]
            desc_kind: [[WinnerKind::None; MAX_EXPANSIONS]; MAX_GROUPS],
            #[cfg(any(feature = "o1_compact", feature = "o1_shadow"))]
            desc_qual: [[0.0; MAX_EXPANSIONS]; MAX_GROUPS],
            #[cfg(feature = "o1_shadow")]
            sh_score: vec![0.0; n_docs * MAX_GROUPS],
            #[cfg(feature = "o1_shadow")]
            sh_ord: vec![0u8; n_docs * MAX_GROUPS],
            #[cfg(feature = "o1_shadow")]
            o1s: O1ShadowStats::default(),
            #[cfg(feature = "o1_counters")]
            o1c: O1Counters::default(),
            pool_cands: Vec::with_capacity(256),
            pre_cap_candidates: 0,
            mechanism_activity: [MechanismActivity::default(); MECHANISM_COUNT],
            pool_scored: Vec::with_capacity(256),
            by_field: [Vec::with_capacity(128), Vec::with_capacity(128)],
            fpg: Vec::with_capacity(128),
            menu_cur_g: vec![0.0; MAX_GROUPS],
            menu_pool_max_g: vec![0.0; MAX_GROUPS],
            menu_remaining: Vec::with_capacity(256),
            rev_max: vec![i64::MIN; n_rev_groups.max(1)],
            out_internal_docs: Vec::with_capacity(64),
            doc_final_scores: vec![0.0; n_docs],
            pack_menu_max_g: vec![0.0; MAX_GROUPS],
            pack_cur_g: vec![0.0; MAX_GROUPS],
            pack_rem_docs: Vec::with_capacity(64),
            pack_sel_docs: Vec::with_capacity(64),
            pack_att_docs: Vec::with_capacity(64),
            doc_tier: vec![0; n_docs],
            cov_uniform: vec![0.0; n_docs],
            cov_visible: vec![0.0; n_docs],
            acq_counters: AcqCounters::default(),
            v3_diag: V3DiagnosticSummary::default(),
            elig_cands: Vec::with_capacity(n_docs),
            #[cfg(feature = "osel_counters")]
            osel: OselCounters::default(),
            doc_prerank: vec![0; n_docs],
            v3_wg: [0.0; MAX_GROUPS],
            v3_group_count: 0,
            v3_smax: 0.0,
            v3_sel: Vec::with_capacity(MAX_SELECTED),
            v3_steps: [SelectionStep::default(); MAX_SELECTED],
            v3_nsteps: 0,
            v3_final_cur: [0.0; MAX_GROUPS],
            v3_final_masks: [0; MAX_SELECTED],
            v3_rem_bytes: 0,
            v3_rem_tokens: 0,
            v3_item_limit_hit: false,
            v3_rel_denom: 0.0,
            v3_byte_budget: 0,
            v3_token_budget: None,
            ent_rpci: [0.0; MAX_GROUPS],
            ent_e: [0.0; MAX_GROUPS],
            ent_rep: [WinnerKind::None; MAX_GROUPS],
            ent_diag: EntropyDiagnosticSummary::default(),
            ent_lex: Vec::new(),
            ent_ratio_sum: 0.0,
            ent_ratio_n: 0,
            competitive_k: None,
            competitive_cert: crate::competitive::CompetitiveCertificate::default(),
            bound_audit: crate::competitive::BoundAudit::default(),
            audit_on: false,
            k_override: None,
        }
    }

    pub fn alloc_snapshot(&self) -> (usize, usize, usize, usize, usize, usize) {
        (
            self.touched.capacity(),
            self.pool_cands.capacity(),
            self.pool_scored.capacity(),
            self.by_field[0].capacity() + self.by_field[1].capacity(),
            self.menu_remaining.capacity(),
            self.out_internal_docs.capacity()
                + self.pack_rem_docs.capacity()
                + self.pack_sel_docs.capacity(),
        )
    }
}

#[inline(always)]
fn activity_evaluated<S: TelemetrySink>(scratch: &mut DenseScratch, id: MechanismId) {
    if S::ENABLED {
        scratch.mechanism_activity[id as usize].evaluated = 1;
    }
}

#[inline(always)]
fn activity_triggered<S: TelemetrySink>(scratch: &mut DenseScratch, id: MechanismId, count: u32) {
    if S::ENABLED {
        let slot = &mut scratch.mechanism_activity[id as usize];
        slot.triggered = slot.triggered.saturating_add(count);
    }
}

#[inline(always)]
fn activity_output_changed<S: TelemetrySink>(
    scratch: &mut DenseScratch,
    id: MechanismId,
    before: f64,
    after: f64,
) {
    if S::ENABLED {
        let slot = &mut scratch.mechanism_activity[id as usize];
        slot.output_changes = slot.output_changes.saturating_add(1);
        slot.score_delta_sum += after - before;
    }
}

#[inline(always)]
fn activity_excluded<S: TelemetrySink>(scratch: &mut DenseScratch, id: MechanismId, count: u32) {
    if S::ENABLED {
        let slot = &mut scratch.mechanism_activity[id as usize];
        slot.candidates_excluded = slot.candidates_excluded.saturating_add(count);
    }
}

fn flush_activity<S: TelemetrySink>(scratch: &DenseScratch, telemetry: &mut S) {
    if !S::ENABLED {
        return;
    }
    const IDS: [MechanismId; MECHANISM_COUNT] = [
        MechanismId::M01_1Menu,
        MechanismId::M01_2Pack,
        MechanismId::M01_3Menu,
        MechanismId::M01_3Pack,
        MechanismId::M02_1Idf,
        MechanismId::M02_2Coverage,
        MechanismId::M03_1Fields,
        MechanismId::M04_1Alias,
        MechanismId::M04_2Morph,
        MechanismId::M05_1Order,
        MechanismId::M05_2Passive,
        MechanismId::M06_1Validity,
        MechanismId::M06_2StaleText,
    ];
    for (id, activity) in IDS.into_iter().zip(scratch.mechanism_activity) {
        if activity.evaluated > 0
            || activity.triggered > 0
            || activity.output_changes > 0
            || activity.candidates_excluded > 0
        {
            telemetry.record(TelemetryEvent::MechanismBatch { id, activity });
        }
    }
}

pub struct DenseIndex {
    pub cfg: VariantConfig,
    external_ids: Vec<u64>,
    doc_text_bytes: Vec<usize>,
    doc_tok_counts: Vec<usize>,
    doc_att_bytes: Vec<usize>,
    doc_is_stale: Vec<bool>,

    lit_dict: HashMap<String, u32>,
    lit_df: Vec<u32>,
    lit_postings: Vec<Vec<DensePosting>>,
    #[cfg(feature = "ct1_ef")]
    lit_doc_ids: crate::doc_id_ef::EliasFanoChannel,
    #[cfg(all(feature = "idx_p2_alchemist", not(feature = "idx_p2_quicksilver")))]
    impact_store: ImpactStore,
    #[cfg(feature = "idx_p2_quicksilver")]
    direct_impact_store: DirectImpactStore,
    pub(crate) pos: crate::pos_store::PosSel,

    alias_dict: HashMap<String, u32>,
    alias_postings: Vec<Vec<DensePosting>>,
    #[cfg(feature = "ct1_ef")]
    alias_doc_ids: Vec<Vec<u32>>,

    morph_dict: HashMap<String, u32>,
    morph_postings: Vec<Vec<DensePosting>>,
    #[cfg(feature = "ct1_ef")]
    morph_doc_ids: Vec<Vec<u32>>,

    helper_docs: Vec<Vec<DenseHelper>>,
    temporal_docs: Vec<DenseTemporal>,
    n_rev_groups: usize,
    text_stale_marker: Vec<bool>,
    pub footprint: DenseFootprint,

    /// `Some` only for GEN-ACQ descendant arms. Frozen profiles keep `None`.
    acq: Option<AcqV01Config>,
    /// `Some` only for GEN-V3-MATH research arms (implies `acq == Some(v3.acq)`).
    v3: Option<V3Config>,
    /// GEN-V3-ENTROPY-00 index-time statistics (only for entropy arms).
    entropy: Option<EntropyIndex>,
    stem_dict: HashMap<String, u32>,
    stem_postings: Vec<Vec<DensePosting>>,
    #[cfg(feature = "ct1_ef")]
    stem_doc_ids: crate::doc_id_ef::EliasFanoChannel,
    compound_dict: HashMap<String, u32>,
    compound_postings: Vec<Vec<DensePosting>>,
    #[cfg(feature = "ct1_ef")]
    compound_doc_ids: Vec<Vec<u32>>,
}

#[cfg(feature = "cv_cost_observatory")]
#[derive(Clone, Debug, Serialize)]
pub struct CvCostLevel {
    pub name: &'static str,
    pub operations_per_sample: u64,
    pub elapsed_ns: Vec<u64>,
    pub output_checksums: Vec<u64>,
}

#[cfg(feature = "cv_cost_observatory")]
#[derive(Clone, Debug, Default, Serialize)]
pub struct CvCostChannelRegime {
    pub channel: &'static str,
    pub list_count: u64,
    pub posting_count: u64,
    pub empty_lists: u64,
    pub singleton_lists: u64,
    pub short_lists_le_32: u64,
    pub long_lists_ge_256: u64,
    pub sparse_lists_le_1pct: u64,
    pub dense_lists_ge_25pct: u64,
    pub code_width_4_postings: u64,
    pub code_width_5_postings: u64,
}

#[cfg(feature = "cv_cost_observatory")]
#[derive(Clone, Debug, Serialize)]
pub struct CvCostObservatory {
    pub document_count: u64,
    pub posting_count: u64,
    pub repetitions: usize,
    pub scratch_bytes: u64,
    pub channel_regimes: Vec<CvCostChannelRegime>,
    pub levels: [CvCostLevel; 4],
    pub access_regimes: Vec<CvCostAccessRegime>,
}

#[cfg(feature = "cv_cost_observatory")]
#[derive(Clone, Debug, Serialize)]
pub struct CvCostAccessRegime {
    pub name: &'static str,
    pub selected_lists_per_sample: Vec<u64>,
    pub selected_postings_per_sample: Vec<u64>,
    pub elapsed_ns: Vec<u64>,
    pub output_checksums: Vec<u64>,
}

fn find_pos_slice<'a>(spans: &[(u32, u32, u32)], pool: &'a [DensePos], tid: u32) -> &'a [DensePos] {
    if let Ok(idx) = spans.binary_search_by_key(&tid, |x| x.0) {
        let (_, st, ln) = spans[idx];
        &pool[st as usize..(st + ln) as usize]
    } else {
        &[]
    }
}

impl DenseIndex {
    /// Experimental exact-capacity storage treatment. Logical values and their ordering are
    /// unchanged; retained vectors are compacted to len and hash tables/keys are rebuilt tightly.
    pub fn compact_exact_capacities(&mut self) {
        fn compact_vec<T>(values: &mut Vec<T>) {
            *values = std::mem::take(values).into_boxed_slice().into_vec();
        }
        fn compact_nested<T>(values: &mut Vec<Vec<T>>) {
            for child in values.iter_mut() {
                compact_vec(child);
            }
            compact_vec(values);
        }
        fn compact_map(values: &mut HashMap<String, u32>) {
            let old = std::mem::take(values);
            let mut entries = Vec::with_capacity(old.len());
            for (key, value) in old {
                entries.push((key.into_boxed_str().into_string(), value));
            }
            let mut compact = HashMap::with_capacity(entries.len());
            compact.extend(entries);
            compact.shrink_to_fit();
            *values = compact;
        }

        compact_vec(&mut self.external_ids);
        compact_vec(&mut self.doc_text_bytes);
        compact_vec(&mut self.doc_tok_counts);
        compact_vec(&mut self.doc_att_bytes);
        compact_vec(&mut self.doc_is_stale);
        compact_map(&mut self.lit_dict);
        compact_vec(&mut self.lit_df);
        compact_nested(&mut self.lit_postings);
        #[cfg(feature = "ct1_ef")]
        self.lit_doc_ids.compact_exact_capacities();
        self.pos.compact_exact_capacities();
        compact_map(&mut self.alias_dict);
        compact_nested(&mut self.alias_postings);
        #[cfg(feature = "ct1_ef")]
        compact_nested(&mut self.alias_doc_ids);
        compact_map(&mut self.morph_dict);
        compact_nested(&mut self.morph_postings);
        #[cfg(feature = "ct1_ef")]
        compact_nested(&mut self.morph_doc_ids);
        compact_nested(&mut self.helper_docs);
        compact_vec(&mut self.temporal_docs);
        compact_vec(&mut self.text_stale_marker);
        compact_map(&mut self.stem_dict);
        compact_nested(&mut self.stem_postings);
        #[cfg(feature = "ct1_ef")]
        self.stem_doc_ids.compact_exact_capacities();
        compact_map(&mut self.compound_dict);
        compact_nested(&mut self.compound_postings);
        #[cfg(feature = "ct1_ef")]
        compact_nested(&mut self.compound_doc_ids);
        if let Some(entropy) = &mut self.entropy {
            for channel in [
                &mut entropy.lit,
                &mut entropy.alias,
                &mut entropy.morph,
                &mut entropy.stem,
                &mut entropy.compound,
            ] {
                compact_vec(&mut channel.h);
                compact_vec(&mut channel.hr);
                compact_vec(&mut channel.j_rate);
                compact_vec(&mut channel.j_raw);
                compact_vec(&mut channel.j_ntf);
                compact_vec(&mut channel.df);
                compact_vec(&mut channel.total_occ);
            }
        }
    }

    #[inline]
    fn positional_occ<'a>(
        &'a self,
        namespace: usize,
        doc: usize,
        term_id: u32,
        scratch: &'a mut Vec<DensePos>,
        nav: &mut crate::pos_store::NavCache,
    ) -> Result<&'a [DensePos], crate::pos_store::CodecError> {
        #[cfg(feature = "idx_p2_nav_reuse")]
        {
            #[cfg(feature = "ig01m_instrument")]
            {
                return crate::pos_store::ig01m_trace_occ_nav(
                    &self.pos, namespace, doc, term_id, scratch, nav,
                );
            }
            #[cfg(not(feature = "ig01m_instrument"))]
            {
                return self.pos.occ_with_nav(namespace, doc, term_id, scratch, nav);
            }
        }
        #[cfg(not(feature = "idx_p2_nav_reuse"))]
        #[cfg(feature = "ig01m_instrument")]
        {
            return crate::pos_store::ig01m_trace_occ(&self.pos, namespace, doc, term_id, scratch);
        }
        #[cfg(not(feature = "idx_p2_nav_reuse"))]
        #[cfg(not(feature = "ig01m_instrument"))]
        {
            let _ = nav;
            self.pos.occ(namespace, doc, term_id, scratch)
        }
    }

    pub fn build(passages: &[PassageRecord], multi_field: bool, cfg: VariantConfig) -> Self {
        Self::build_with_acq(passages, multi_field, cfg, None)
    }

    /// Builds the frozen index and, for a GEN-ACQ arm, its auxiliary inflection and compound
    /// channels. With `acq == None` this is exactly the historical build.
    pub fn build_with_acq(
        passages: &[PassageRecord],
        multi_field: bool,
        cfg: VariantConfig,
        acq: Option<AcqV01Config>,
    ) -> Self {
        let use_stem = acq.is_some_and(|a| a.stem.is_some());
        let use_compound = acq.is_some_and(|a| a.compound.is_some());
        let mut docs: Vec<&PassageRecord> = passages.iter().collect();
        docs.sort_unstable_by_key(|p| p.id);
        let n = docs.len();

        let mut external_ids = Vec::with_capacity(n);
        let mut doc_text_bytes = Vec::with_capacity(n);
        let mut doc_tok_counts = Vec::with_capacity(n);
        let mut doc_att_bytes = Vec::with_capacity(n);
        let mut doc_is_stale = Vec::with_capacity(n);
        let mut field_lens = Vec::with_capacity(n);
        let mut tot0 = 0_u64;
        let mut tot1 = 0_u64;

        let use_alias = cfg.m04_compound_alias_quality.is_some();
        let use_morph = cfg.m04_morph_quality.is_some();
        let use_helpers = cfg.m05_passive_max_window.is_some();

        let mut lit_dict: HashMap<String, u32> = HashMap::new();
        let mut lit_df: Vec<u32> = Vec::new();
        let mut lit_pos_pool: Vec<DensePos> = Vec::new();
        let mut lit_doc_pos_terms: Vec<Vec<(u32, u32, u32)>> = vec![Vec::new(); n];
        let mut doc_lit_tfs: Vec<(HashMap<u32, u32>, HashMap<u32, u32>)> = Vec::with_capacity(n);

        let mut alias_dict: HashMap<String, u32> = HashMap::new();
        let mut alias_df: Vec<u32> = Vec::new();
        let mut alias_pos_pool: Vec<DensePos> = Vec::new();
        let mut alias_doc_pos_terms: Vec<Vec<(u32, u32, u32)>> = if use_alias {
            vec![Vec::new(); n]
        } else {
            Vec::new()
        };
        let mut doc_alias_tfs: Vec<(HashMap<u32, u32>, HashMap<u32, u32>)> = Vec::new();

        let mut morph_dict: HashMap<String, u32> = HashMap::new();
        let mut morph_df: Vec<u32> = Vec::new();
        let mut morph_pos_pool: Vec<DensePos> = Vec::new();
        let mut morph_doc_pos_terms: Vec<Vec<(u32, u32, u32)>> = if use_morph {
            vec![Vec::new(); n]
        } else {
            Vec::new()
        };
        let mut doc_morph_tfs: Vec<(HashMap<u32, u32>, HashMap<u32, u32>)> = Vec::new();

        let mut stem_dict: HashMap<String, u32> = HashMap::new();
        let mut stem_df: Vec<u32> = Vec::new();
        let mut stem_pos_pool: Vec<DensePos> = Vec::new();
        let mut stem_doc_pos_terms: Vec<Vec<(u32, u32, u32)>> = if use_stem {
            vec![Vec::new(); n]
        } else {
            Vec::new()
        };
        let mut doc_stem_tfs: Vec<(HashMap<u32, u32>, HashMap<u32, u32>)> = Vec::new();

        let mut compound_dict: HashMap<String, u32> = HashMap::new();
        let mut compound_df: Vec<u32> = Vec::new();
        let mut compound_pos_pool: Vec<DensePos> = Vec::new();
        let mut compound_doc_pos_terms: Vec<Vec<(u32, u32, u32)>> = if use_compound {
            vec![Vec::new(); n]
        } else {
            Vec::new()
        };
        let mut doc_compound_tfs: Vec<(HashMap<u32, u32>, HashMap<u32, u32>)> = Vec::new();
        let mut field_spans: Vec<TokSpan> = Vec::new();

        let mut helper_docs: Vec<Vec<DenseHelper>> = Vec::with_capacity(n);
        let mut rev_map: HashMap<String, u32> = HashMap::new();
        let mut temporal_docs: Vec<DenseTemporal> = Vec::with_capacity(n);
        let mut text_stale_marker: Vec<bool> = Vec::with_capacity(n);

        let intern = |dict: &mut HashMap<String, u32>, df: &mut Vec<u32>, term: &str| -> u32 {
            if let Some(&id) = dict.get(term) {
                id
            } else {
                let id = df.len() as u32;
                dict.insert(term.to_string(), id);
                df.push(0);
                id
            }
        };

        for (di, p) in docs.iter().enumerate() {
            external_ids.push(p.id);
            doc_text_bytes.push(p.text.len());
            doc_att_bytes.push(p.attachment_bytes);
            doc_is_stale.push(p.is_stale_revision);

            let ftexts: [&str; 2] = if multi_field {
                [&p.title, &p.text]
            } else {
                ["", &p.text]
            };
            let mut tf0 = HashMap::new();
            let mut tf1 = HashMap::new();
            let mut lpos: HashMap<u32, Vec<DensePos>> = HashMap::new();

            let mut atf0 = HashMap::new();
            let mut atf1 = HashMap::new();
            let mut apos: HashMap<u32, Vec<DensePos>> = HashMap::new();

            let mut mtf0 = HashMap::new();
            let mut mtf1 = HashMap::new();
            let mut mpos: HashMap<u32, Vec<DensePos>> = HashMap::new();

            let mut stf0: HashMap<u32, u32> = HashMap::new();
            let mut stf1: HashMap<u32, u32> = HashMap::new();
            let mut spos: HashMap<u32, Vec<DensePos>> = HashMap::new();

            let mut ctf0: HashMap<u32, u32> = HashMap::new();
            let mut ctf1: HashMap<u32, u32> = HashMap::new();
            let mut cpos: HashMap<u32, Vec<DensePos>> = HashMap::new();

            let mut h_occs = Vec::new();
            let mut lens = [0_u32; 2];

            for (fi, &ft) in ftexts.iter().enumerate() {
                if fi == 0 && !multi_field {
                    continue;
                }
                let toks = tokenize_qps_exact(ft);
                lens[fi] = toks.len() as u32;
                if fi == 0 {
                    tot0 += toks.len() as u64;
                } else {
                    tot1 += toks.len() as u64;
                }
                if use_stem || use_compound {
                    field_spans.clear();
                    scan_token_spans(ft, |s| field_spans.push(s));
                    debug_assert_eq!(field_spans.len(), toks.len());
                }
                for (ti, o) in toks.into_iter().enumerate() {
                    if use_stem && field_spans.get(ti).is_some_and(|s| !s.protected) {
                        let mut buf = [0_u8; STEM_BUF];
                        if let Some(key) = stem_ascii_inflection(&o.token, &mut buf) {
                            let sid = intern(&mut stem_dict, &mut stem_df, key);
                            let smap = if fi == 0 { &mut stf0 } else { &mut stf1 };
                            *smap.entry(sid).or_insert(0) += 1;
                            spos.entry(sid).or_default().push(DensePos {
                                field: fi as u16,
                                pos: o.position,
                                seg: o.segment as u16,
                            });
                        }
                    }
                    let tid = intern(&mut lit_dict, &mut lit_df, &o.token);
                    let tmap = if fi == 0 { &mut tf0 } else { &mut tf1 };
                    *tmap.entry(tid).or_insert(0) += 1;
                    lpos.entry(tid).or_default().push(DensePos {
                        field: fi as u16,
                        pos: o.position,
                        seg: o.segment as u16,
                    });
                    if use_helpers {
                        let hk = match o.token.as_str() {
                            "is" | "was" | "are" | "were" | "be" | "been" => {
                                Some(HelperKind::AuxCopula)
                            }
                            "by" => Some(HelperKind::ByPrep),
                            _ => None,
                        };
                        if let Some(kind) = hk {
                            h_occs.push(DenseHelper {
                                field: fi as u16,
                                pos: o.position,
                                seg: o.segment as u16,
                                kind,
                            });
                        }
                    }
                    if use_morph {
                        if let Some(st) = morph_canonical_stem(&o.token) {
                            let mid = intern(&mut morph_dict, &mut morph_df, &st);
                            let mmap = if fi == 0 { &mut mtf0 } else { &mut mtf1 };
                            *mmap.entry(mid).or_insert(0) += 1;
                            mpos.entry(mid).or_default().push(DensePos {
                                field: fi as u16,
                                pos: o.position,
                                seg: o.segment as u16,
                            });
                        }
                    }
                }
                if use_compound {
                    let spans_ref = &field_spans;
                    let mut emitted: Vec<(String, u32, u16)> = Vec::new();
                    scan_compound_spans(ft, |c: CompoundSpan| {
                        let first = spans_ref.partition_point(|s| s.start < c.start);
                        let Some(tok) = spans_ref.get(first) else {
                            return;
                        };
                        let span = &ft[c.start..c.end];
                        let mut kb = [0_u8; COMPOUND_KEY_BUF];
                        if let Some(k) = compound_surface_key(span, &mut kb) {
                            emitted.push((k.to_owned(), first as u32, tok.segment as u16));
                        }
                        if let Some(k) = compound_identity_key(span, &mut kb) {
                            emitted.push((k.to_owned(), first as u32, tok.segment as u16));
                        }
                    });
                    for (key, pos, seg) in emitted {
                        let cid = intern(&mut compound_dict, &mut compound_df, &key);
                        let cmap = if fi == 0 { &mut ctf0 } else { &mut ctf1 };
                        *cmap.entry(cid).or_insert(0) += 1;
                        cpos.entry(cid).or_default().push(DensePos {
                            field: fi as u16,
                            pos,
                            seg,
                        });
                    }
                }
                if use_alias {
                    for (sig, _parts, approx_pos) in extract_compound_canonical_aliases(ft) {
                        let aid = intern(&mut alias_dict, &mut alias_df, &sig);
                        let amap = if fi == 0 { &mut atf0 } else { &mut atf1 };
                        *amap.entry(aid).or_insert(0) += 1;
                        apos.entry(aid).or_default().push(DensePos {
                            field: fi as u16,
                            pos: approx_pos as u32,
                            seg: 0,
                        });
                    }
                }
            }

            // Preserve exact passage_tokens_count semantics even if !multi_field
            let title_tok_len = if multi_field {
                lens[0] as usize
            } else {
                tokenize_qps_exact(&p.title).len()
            };
            doc_tok_counts.push(title_tok_len + lens[1] as usize);

            for &tid in lpos.keys() {
                lit_df[tid as usize] += 1;
            }
            let mut lentries: Vec<(u32, Vec<DensePos>)> = lpos.into_iter().collect();
            lentries.sort_unstable_by_key(|x| x.0);
            for (tid, vecp) in lentries {
                let st = lit_pos_pool.len() as u32;
                let ln = vecp.len() as u32;
                lit_pos_pool.extend(vecp);
                lit_doc_pos_terms[di].push((tid, st, ln));
            }

            if use_alias {
                for &aid in apos.keys() {
                    alias_df[aid as usize] += 1;
                }
                let mut aentries: Vec<(u32, Vec<DensePos>)> = apos.into_iter().collect();
                aentries.sort_unstable_by_key(|x| x.0);
                for (aid, vecp) in aentries {
                    let st = alias_pos_pool.len() as u32;
                    let ln = vecp.len() as u32;
                    alias_pos_pool.extend(vecp);
                    alias_doc_pos_terms[di].push((aid, st, ln));
                }
                doc_alias_tfs.push((atf0, atf1));
            }
            if use_morph {
                for &mid in mpos.keys() {
                    morph_df[mid as usize] += 1;
                }
                let mut mentries: Vec<(u32, Vec<DensePos>)> = mpos.into_iter().collect();
                mentries.sort_unstable_by_key(|x| x.0);
                for (mid, vecp) in mentries {
                    let st = morph_pos_pool.len() as u32;
                    let ln = vecp.len() as u32;
                    morph_pos_pool.extend(vecp);
                    morph_doc_pos_terms[di].push((mid, st, ln));
                }
                doc_morph_tfs.push((mtf0, mtf1));
            }
            if use_stem {
                for &sid in spos.keys() {
                    stem_df[sid as usize] += 1;
                }
                let mut sentries: Vec<(u32, Vec<DensePos>)> = spos.into_iter().collect();
                sentries.sort_unstable_by_key(|x| x.0);
                for (sid, vecp) in sentries {
                    let st = stem_pos_pool.len() as u32;
                    let ln = vecp.len() as u32;
                    stem_pos_pool.extend(vecp);
                    stem_doc_pos_terms[di].push((sid, st, ln));
                }
                doc_stem_tfs.push((stf0, stf1));
            }
            if use_compound {
                for &cid in cpos.keys() {
                    compound_df[cid as usize] += 1;
                }
                let mut centries: Vec<(u32, Vec<DensePos>)> = cpos.into_iter().collect();
                centries.sort_unstable_by_key(|x| x.0);
                for (cid, mut vecp) in centries {
                    vecp.sort_unstable_by_key(|p| (p.field, p.pos));
                    let st = compound_pos_pool.len() as u32;
                    let ln = vecp.len() as u32;
                    compound_pos_pool.extend(vecp);
                    compound_doc_pos_terms[di].push((cid, st, ln));
                }
                doc_compound_tfs.push((ctf0, ctf1));
            }

            field_lens.push(lens);
            doc_lit_tfs.push((tf0, tf1));
            helper_docs.push(h_occs);

            let low_title = p.title.to_lowercase();
            let seg0_prefix: String = p
                .text
                .split(['.', '\n'])
                .next()
                .unwrap_or("")
                .to_lowercase();
            let is_txt_stale = ["superseded", "deprecated", "obsolete", "retired"]
                .iter()
                .any(|cue| low_title.starts_with(cue) || seg0_prefix.contains(&format!("{cue} ")));
            text_stale_marker.push(is_txt_stale);

            let rg_id = p.revision_group.as_ref().map(|rg| {
                let next_id = rev_map.len() as u32;
                *rev_map.entry(rg.clone()).or_insert(next_id)
            });
            temporal_docs.push(DenseTemporal {
                valid_from: p.validity_from_ms,
                valid_to: p.validity_to_ms,
                rev_group_id: rg_id,
            });
        }

        let denom = n.max(1) as f32;
        let avg0 = (tot0 as f32 / denom).max(1.0);
        let avg1 = (tot1 as f32 / denom).max(1.0);
        let mean_doc_tokens = (doc_tok_counts.iter().sum::<usize>() as f32 / denom).max(1.0);

        let build_postings = |n_terms: usize,
                              doc_tfs: &[(HashMap<u32, u32>, HashMap<u32, u32>)],
                              dfs: &[u32],
                              mut impact_rows: Option<&mut Vec<Vec<u32>>>|
         -> BuiltPostings {
            let mut out = vec![Vec::new(); n_terms];
            #[cfg(feature = "ct1_ef")]
            let mut document_rows = vec![Vec::new(); n_terms];
            for (di, (t0, t1)) in doc_tfs.iter().enumerate() {
                let n0 = (1.0 - cfg.length_b + cfg.length_b * (field_lens[di][0] as f32) / avg0)
                    .max(0.01);
                let n1 = (1.0 - cfg.length_b + cfg.length_b * (field_lens[di][1] as f32) / avg1)
                    .max(0.01);
                let damp = if cfg.doc_total_len_damp_alpha > 0.0 {
                    (mean_doc_tokens / (doc_tok_counts[di].max(1) as f32))
                        .min(1.0)
                        .powf(cfg.doc_total_len_damp_alpha)
                } else {
                    1.0
                };
                let mut combined: HashMap<u32, f32> = HashMap::new();
                if multi_field {
                    for (&t, &c) in t0 {
                        *combined.entry(t).or_insert(0.0) += cfg.title_weight * (c as f32) / n0;
                    }
                }
                for (&t, &c) in t1 {
                    *combined.entry(t).or_insert(0.0) += cfg.body_weight * (c as f32) / n1;
                }
                for (tid, wtf) in combined {
                    let df = dfs[tid as usize] as f32;
                    let nf = n as f32;
                    let idf = (1.0 + (nf - df + 0.5) / (df + 0.5)).ln();
                    let imp = idf * (cfg.k1 + 1.0) * wtf / (cfg.k1 + wtf) * damp;
                    if let Some(rows) = impact_rows.as_deref_mut() {
                        rows[tid as usize].push(imp.to_bits());
                    }
                    #[cfg(feature = "ct1_ef")]
                    document_rows[tid as usize].push(di as u32);
                    #[cfg(all(feature = "idx_p2_alchemist", not(feature = "ct1_ef")))]
                    out[tid as usize].push(DensePosting { doc: di as u32 });
                    #[cfg(all(feature = "idx_p2_alchemist", feature = "ct1_ef"))]
                    out[tid as usize].push(DensePosting {});
                    #[cfg(all(feature = "ct1_ef", not(feature = "idx_p2_alchemist")))]
                    out[tid as usize].push(DensePosting { impact: imp });
                    #[cfg(all(not(feature = "ct1_ef"), not(feature = "idx_p2_alchemist")))]
                    out[tid as usize].push(DensePosting { doc: di as u32, impact: imp });
                }
            }
            #[cfg(feature = "ct1_ef")]
            {
                BuiltPostings {
                    postings: out,
                    doc_ids: document_rows,
                }
            }
            #[cfg(not(feature = "ct1_ef"))]
            {
                out
            }
        };

        macro_rules! build_channel {
            ($enabled:expr, $n_terms:expr, $tfs:expr, $dfs:expr) => {{
                #[cfg(feature = "idx_p2_quicksilver")]
                {
                    if $enabled {
                        let mut rows = vec![Vec::new(); $n_terms];
                        let postings = build_postings($n_terms, $tfs, $dfs, Some(&mut rows));
                        (postings, DirectImpactChannel::from_rows(rows).expect("bounded exact direct impact construction"))
                    } else {
                        (Vec::new(), DirectImpactChannel::empty())
                    }
                }
                #[cfg(all(feature = "idx_p2_alchemist", feature = "ct1_ef", not(feature = "idx_p2_quicksilver")))]
                {
                    if $enabled {
                        let mut rows = vec![Vec::new(); $n_terms];
                        let built = build_postings($n_terms, $tfs, $dfs, Some(&mut rows));
                        let impacts = ImpactChannel::from_rows(rows)
                            .expect("bounded exact impact codec construction");
                        (built.postings, impacts, built.doc_ids)
                    } else {
                        (Vec::new(), ImpactChannel::empty(), Vec::new())
                    }
                }
                #[cfg(all(feature = "idx_p2_alchemist", not(feature = "ct1_ef"), not(feature = "idx_p2_quicksilver")))]
                {
                    if $enabled {
                        let mut rows = vec![Vec::new(); $n_terms];
                        let postings = build_postings($n_terms, $tfs, $dfs, Some(&mut rows));
                        (postings, ImpactChannel::from_rows(rows).expect("bounded exact impact codec construction"))
                    } else {
                        (Vec::new(), ImpactChannel::empty())
                    }
                }
                #[cfg(all(feature = "ct1_ef", not(feature = "idx_p2_alchemist")))]
                {
                    if $enabled {
                        build_postings($n_terms, $tfs, $dfs, None)
                    } else {
                        BuiltPostings {
                            postings: Vec::new(),
                            doc_ids: Vec::new(),
                        }
                    }
                }
                #[cfg(all(not(feature = "ct1_ef"), not(feature = "idx_p2_alchemist")))]
                {
                    if $enabled { build_postings($n_terms, $tfs, $dfs, None) } else { Vec::new() }
                }
            }};
        }

        #[cfg(all(feature = "idx_p2_alchemist", not(feature = "ct1_ef")))]
        let (lit_postings, lit_impacts) = build_channel!(true, lit_df.len(), &doc_lit_tfs, &lit_df);
        #[cfg(all(feature = "idx_p2_alchemist", feature = "ct1_ef"))]
        let (lit_postings, lit_impacts, lit_doc_rows) =
            build_channel!(true, lit_df.len(), &doc_lit_tfs, &lit_df);
        #[cfg(all(feature = "idx_p2_alchemist", feature = "ct1_ef"))]
        let lit_doc_ids = crate::doc_id_ef::EliasFanoChannel::from_lists(
            lit_doc_rows,
            u32::try_from(n).expect("CT1 document universe must fit u32"),
        )
        .expect("CT1 lexical document IDs must be strictly increasing");
        #[cfg(all(feature = "ct1_ef", not(feature = "idx_p2_alchemist")))]
        let (lit_postings, lit_doc_ids) = {
            let built = build_channel!(true, lit_df.len(), &doc_lit_tfs, &lit_df);
            let docs = crate::doc_id_ef::EliasFanoChannel::from_lists(
                built.doc_ids,
                u32::try_from(n).expect("CT1 document universe must fit u32"),
            )
            .expect("CT1 lexical document IDs must be strictly increasing");
            (built.postings, docs)
        };
        #[cfg(all(not(feature = "ct1_ef"), not(feature = "idx_p2_alchemist")))]
        let lit_postings = build_channel!(true, lit_df.len(), &doc_lit_tfs, &lit_df);
        #[cfg(all(feature = "idx_p2_alchemist", not(feature = "ct1_ef")))]
        let (alias_postings, alias_impacts) = build_channel!(use_alias, alias_df.len(), &doc_alias_tfs, &alias_df);
        #[cfg(all(feature = "idx_p2_alchemist", feature = "ct1_ef"))]
        let (alias_postings, alias_impacts, alias_doc_ids) =
            build_channel!(use_alias, alias_df.len(), &doc_alias_tfs, &alias_df);
        #[cfg(all(feature = "ct1_ef", not(feature = "idx_p2_alchemist")))]
        let (alias_postings, alias_doc_ids) = {
            let built = build_channel!(use_alias, alias_df.len(), &doc_alias_tfs, &alias_df);
            (built.postings, built.doc_ids)
        };
        #[cfg(all(not(feature = "ct1_ef"), not(feature = "idx_p2_alchemist")))]
        let alias_postings = build_channel!(use_alias, alias_df.len(), &doc_alias_tfs, &alias_df);
        #[cfg(all(feature = "idx_p2_alchemist", not(feature = "ct1_ef")))]
        let (morph_postings, morph_impacts) = build_channel!(use_morph, morph_df.len(), &doc_morph_tfs, &morph_df);
        #[cfg(all(feature = "idx_p2_alchemist", feature = "ct1_ef"))]
        let (morph_postings, morph_impacts, morph_doc_ids) =
            build_channel!(use_morph, morph_df.len(), &doc_morph_tfs, &morph_df);
        #[cfg(all(feature = "ct1_ef", not(feature = "idx_p2_alchemist")))]
        let (morph_postings, morph_doc_ids) = {
            let built = build_channel!(use_morph, morph_df.len(), &doc_morph_tfs, &morph_df);
            (built.postings, built.doc_ids)
        };
        #[cfg(all(not(feature = "ct1_ef"), not(feature = "idx_p2_alchemist")))]
        let morph_postings = build_channel!(use_morph, morph_df.len(), &doc_morph_tfs, &morph_df);
        #[cfg(all(feature = "idx_p2_alchemist", not(feature = "ct1_ef")))]
        let (stem_postings, stem_impacts) = build_channel!(use_stem, stem_df.len(), &doc_stem_tfs, &stem_df);
        #[cfg(all(feature = "idx_p2_alchemist", feature = "ct1_ef"))]
        let (stem_postings, stem_impacts, stem_doc_rows) =
            build_channel!(use_stem, stem_df.len(), &doc_stem_tfs, &stem_df);
        #[cfg(all(feature = "idx_p2_alchemist", feature = "ct1_ef"))]
        let stem_doc_ids = crate::doc_id_ef::EliasFanoChannel::from_lists(
            stem_doc_rows,
            u32::try_from(n).expect("CT1 document universe must fit u32"),
        )
        .expect("CT1 stem document IDs must be strictly increasing");
        #[cfg(all(feature = "ct1_ef", not(feature = "idx_p2_alchemist")))]
        let (stem_postings, stem_doc_ids) = {
            let built = build_channel!(use_stem, stem_df.len(), &doc_stem_tfs, &stem_df);
            let docs = crate::doc_id_ef::EliasFanoChannel::from_lists(
                built.doc_ids,
                u32::try_from(n).expect("CT1 document universe must fit u32"),
            )
            .expect("CT1 stem document IDs must be strictly increasing");
            (built.postings, docs)
        };
        #[cfg(all(not(feature = "ct1_ef"), not(feature = "idx_p2_alchemist")))]
        let stem_postings = build_channel!(use_stem, stem_df.len(), &doc_stem_tfs, &stem_df);
        #[cfg(all(feature = "idx_p2_alchemist", not(feature = "ct1_ef")))]
        let (compound_postings, compound_impacts) = build_channel!(use_compound, compound_df.len(), &doc_compound_tfs, &compound_df);
        #[cfg(all(feature = "idx_p2_alchemist", feature = "ct1_ef"))]
        let (compound_postings, compound_impacts, compound_doc_ids) =
            build_channel!(use_compound, compound_df.len(), &doc_compound_tfs, &compound_df);
        #[cfg(all(feature = "ct1_ef", not(feature = "idx_p2_alchemist")))]
        let (compound_postings, compound_doc_ids) = {
            let built = build_channel!(use_compound, compound_df.len(), &doc_compound_tfs, &compound_df);
            (built.postings, built.doc_ids)
        };
        #[cfg(all(not(feature = "ct1_ef"), not(feature = "idx_p2_alchemist")))]
        let compound_postings = build_channel!(use_compound, compound_df.len(), &doc_compound_tfs, &compound_df);
        #[cfg(feature = "idx_p2_quicksilver")]
        let direct_impact_store = DirectImpactStore::new([
            lit_impacts, alias_impacts, morph_impacts, stem_impacts, compound_impacts,
        ]);
        #[cfg(all(feature = "idx_p2_alchemist", not(feature = "idx_p2_quicksilver")))]
        let impact_store = ImpactStore::new([lit_impacts, alias_impacts, morph_impacts, stem_impacts, compound_impacts]);
        let channel_bytes = |dict: &HashMap<String, u32>,
                             postings: &[Vec<DensePosting>],
                             pool: &[DensePos],
                             terms: &[Vec<(u32, u32, u32)>]|
         -> usize {
            dict.keys().map(|k| k.len() + 24).sum::<usize>()
                + postings.iter().map(Vec::len).sum::<usize>() * std::mem::size_of::<DensePosting>()
                + pool.len() * std::mem::size_of::<DensePos>()
                + terms.iter().map(|v| v.len() * 12).sum::<usize>()
        };
        #[cfg(feature = "ct1_ef")]
        let raw_doc_logical_bytes = |lists: &[Vec<u32>]| {
            lists.len() * std::mem::size_of::<Vec<u32>>()
                + lists.iter().map(|list| list.len() * std::mem::size_of::<u32>()).sum::<usize>()
        };
        let stem_index_bytes = if use_stem {
            channel_bytes(
                &stem_dict,
                &stem_postings,
                &stem_pos_pool,
                &stem_doc_pos_terms,
            )
                + {
                    #[cfg(feature = "ct1_ef")]
                    { stem_doc_ids.logical_bytes() }
                    #[cfg(not(feature = "ct1_ef"))]
                    { 0 }
                }
        } else {
            0
        };
        let compound_index_bytes = if use_compound {
            channel_bytes(
                &compound_dict,
                &compound_postings,
                &compound_pos_pool,
                &compound_doc_pos_terms,
            )
                + {
                    #[cfg(feature = "ct1_ef")]
                    { raw_doc_logical_bytes(&compound_doc_ids) }
                    #[cfg(not(feature = "ct1_ef"))]
                    { 0 }
                }
        } else {
            0
        };

        let lit_terms_b: usize = lit_dict.keys().map(|k| k.len() + 24).sum();
        let lit_rows: usize = lit_postings.iter().map(Vec::len).sum();
        let base_index_bytes = lit_terms_b
            + n * 32
            + lit_rows * std::mem::size_of::<DensePosting>()
            + lit_pos_pool.len() * std::mem::size_of::<DensePos>()
            + lit_doc_pos_terms
                .iter()
                .map(|v| v.len() * 12)
                .sum::<usize>()
            + {
                #[cfg(feature = "ct1_ef")]
                { lit_doc_ids.logical_bytes() }
                #[cfg(not(feature = "ct1_ef"))]
                { 0 }
            };

        let alias_index_bytes = if use_alias {
            let terms_b: usize = alias_dict.keys().map(|k| k.len() + 24).sum();
            let rows: usize = alias_postings.iter().map(Vec::len).sum();
            terms_b
                + rows * std::mem::size_of::<DensePosting>()
                + alias_pos_pool.len() * std::mem::size_of::<DensePos>()
                + alias_doc_pos_terms
                    .iter()
                    .map(|v| v.len() * 12)
                    .sum::<usize>()
                + {
                    #[cfg(feature = "ct1_ef")]
                    { raw_doc_logical_bytes(&alias_doc_ids) }
                    #[cfg(not(feature = "ct1_ef"))]
                    { 0 }
                }
        } else {
            0
        };
        let morph_index_bytes = if use_morph {
            let terms_b: usize = morph_dict.keys().map(|k| k.len() + 24).sum();
            let rows: usize = morph_postings.iter().map(Vec::len).sum();
            terms_b
                + rows * std::mem::size_of::<DensePosting>()
                + morph_pos_pool.len() * std::mem::size_of::<DensePos>()
                + morph_doc_pos_terms
                    .iter()
                    .map(|v| v.len() * 12)
                    .sum::<usize>()
                + {
                    #[cfg(feature = "ct1_ef")]
                    { raw_doc_logical_bytes(&morph_doc_ids) }
                    #[cfg(not(feature = "ct1_ef"))]
                    { 0 }
                }
        } else {
            0
        };
        let helper_index_bytes = if use_helpers {
            helper_docs
                .iter()
                .map(|v| v.len() * std::mem::size_of::<DenseHelper>() + 24)
                .sum()
        } else {
            0
        };
        let temporal_meta_bytes = if cfg.m06_meta_mode != TemporalMode::Disabled {
            n * std::mem::size_of::<DenseTemporal>()
                + rev_map.keys().map(|k| k.len() + 16).sum::<usize>()
        } else {
            0
        };
        #[cfg(feature = "idx_p2_quicksilver")]
        let impact_store_bytes = direct_impact_store.retained_bytes();
        #[cfg(all(feature = "idx_p2_alchemist", not(feature = "idx_p2_quicksilver")))]
        let impact_store_bytes = impact_store.retained_bytes();
        #[cfg(not(feature = "idx_p2_alchemist"))]
        let impact_store_bytes = 0usize;
        let total_index_bytes = base_index_bytes
            + alias_index_bytes
            + morph_index_bytes
            + helper_index_bytes
            + temporal_meta_bytes
            + stem_index_bytes
            + compound_index_bytes
            + impact_store_bytes;

        let pos = crate::pos_store::select_layout(crate::pos_store::NestedIdx {
            ns: [
                crate::pos_store::NestedNs {
                    dir: lit_doc_pos_terms,
                    pool: lit_pos_pool,
                },
                crate::pos_store::NestedNs {
                    dir: alias_doc_pos_terms,
                    pool: alias_pos_pool,
                },
                crate::pos_store::NestedNs {
                    dir: morph_doc_pos_terms,
                    pool: morph_pos_pool,
                },
                crate::pos_store::NestedNs {
                    dir: stem_doc_pos_terms,
                    pool: stem_pos_pool,
                },
                crate::pos_store::NestedNs {
                    dir: compound_doc_pos_terms,
                    pool: compound_pos_pool,
                },
            ],
        })
        .expect("positional layout construction");

        Self {
            cfg,
            external_ids,
            doc_text_bytes,
            doc_tok_counts,
            doc_att_bytes,
            doc_is_stale,
            lit_dict,
            lit_df,
            lit_postings,
            #[cfg(feature = "ct1_ef")]
            lit_doc_ids,
            #[cfg(all(feature = "idx_p2_alchemist", not(feature = "idx_p2_quicksilver")))]
            impact_store,
            #[cfg(feature = "idx_p2_quicksilver")]
            direct_impact_store,
            alias_dict,
            alias_postings,
            #[cfg(feature = "ct1_ef")]
            alias_doc_ids,
            morph_dict,
            morph_postings,
            #[cfg(feature = "ct1_ef")]
            morph_doc_ids,
            helper_docs,
            temporal_docs,
            n_rev_groups: rev_map.len(),
            text_stale_marker,
            pos,
            footprint: DenseFootprint {
                base_index_bytes,
                alias_index_bytes,
                morph_index_bytes,
                helper_index_bytes,
                temporal_meta_bytes,
                stem_index_bytes,
                compound_index_bytes,
                entropy_index_bytes: 0,
                total_index_bytes,
            },
            acq,
            v3: None,
            entropy: None,
            stem_dict,
            stem_postings,
            #[cfg(feature = "ct1_ef")]
            stem_doc_ids,
            compound_dict,
            compound_postings,
            #[cfg(feature = "ct1_ef")]
            compound_doc_ids,
        }
    }

    pub fn acq_config(&self) -> Option<&AcqV01Config> {
        self.acq.as_ref()
    }

    /// Builds a GEN-V3-MATH research arm over the GEN-ACQ v02 index channels.
    pub fn build_with_v3(
        passages: &[PassageRecord],
        multi_field: bool,
        cfg: VariantConfig,
        v3: V3Config,
    ) -> Self {
        let mut index = Self::build_with_acq(passages, multi_field, cfg, Some(v3.acq));
        index.v3 = Some(v3);
        if v3.entropy.is_some() {
            let e = index.compute_entropy_index();
            index.footprint.entropy_index_bytes = e.scoring_bytes;
            index.footprint.total_index_bytes += e.scoring_bytes;
            index.entropy = Some(e);
        }
        index
    }

    pub fn v3_config(&self) -> Option<&V3Config> {
        self.v3.as_ref()
    }

    /// Smallest `df(e*_g)/N` over the matched groups of `di` (the v02 existential rarity term).
    fn min_df_ratio(&self, scratch: &DenseScratch, di: usize, group_count: usize) -> f32 {
        let n = self.external_ids.len().max(1) as f32;
        let base = di * scratch.stride;
        let mut min_df = usize::MAX;
        for g in 0..group_count {
            let kind = scratch.kind_at(base + g, g);
            if !matches!(kind, WinnerKind::None) {
                min_df = min_df.min(self.winner_df(kind));
            }
        }
        if min_df == usize::MAX {
            f32::INFINITY
        } else {
            min_df as f32 / n
        }
    }

    /// Query-dependent bound `B(q) = (k1 + 1) * sum_{g in V} max_{e in E_g} q_e IDF(e)` for the
    /// max-pooled BM25F accumulation. Each posting impact is
    /// `IDF(e) * (k1+1) * wtf/(k1+wtf) * damp` with `wtf/(k1+wtf) < 1` and `damp <= 1`
    /// (`build_postings`), so a group's winner `max_e q_e impact(e,d) < q_e IDF(e) (k1+1)`.
    /// Additive (fragment) expansions are bounded by their sum.
    fn lexical_bound(&self, g_items: &[GroupItems; MAX_GROUPS], group_count: usize) -> f64 {
        let nf = self.external_ids.len() as f32;
        let mut total = 0.0_f64;
        for it in &g_items[..group_count] {
            let mut best = 0.0_f64;
            let mut additive = 0.0_f64;
            for k in 0..it.cnt {
                let df = self.winner_df(it.kinds[k]) as f32;
                if df <= 0.0 {
                    continue;
                }
                let idf = (1.0 + (nf - df + 0.5) / (df + 0.5)).ln();
                let v = f64::from(it.quals[k]) * f64::from(idf);
                if it.additive & (1 << k) != 0 {
                    additive += v;
                } else {
                    best = best.max(v);
                }
            }
            // A slot holds either the fragment sum or a max-pooled key, never both.
            total += best.max(additive);
        }
        total * f64::from(self.cfg.k1 + 1.0)
    }

    #[inline]
    fn winner_df(&self, kind: WinnerKind) -> usize {
        match kind {
            WinnerKind::Lit(id) | WinnerKind::Frag(id) => self.lit_postings[id as usize].len(),
            WinnerKind::Alias(id) => self.alias_postings[id as usize].len(),
            WinnerKind::Morph(id) => self.morph_postings[id as usize].len(),
            WinnerKind::Stem(id) => self.stem_postings[id as usize].len(),
            WinnerKind::Compound(id) => self.compound_postings[id as usize].len(),
            WinnerKind::None => 0,
        }
    }

    #[inline]
    fn postings_for(&self, kind: WinnerKind) -> &[DensePosting] {
        match kind {
            WinnerKind::Lit(id) | WinnerKind::Frag(id) => &self.lit_postings[id as usize],
            WinnerKind::Alias(id) => &self.alias_postings[id as usize],
            WinnerKind::Morph(id) => &self.morph_postings[id as usize],
            WinnerKind::Stem(id) => &self.stem_postings[id as usize],
            WinnerKind::Compound(id) => &self.compound_postings[id as usize],
            WinnerKind::None => &[],
        }
    }

    #[cfg(feature = "ct1_ef")]
    fn document_cursor(&self, kind: WinnerKind) -> Result<DocumentIdCursor<'_>, &'static str> {
        use WinnerKind::*;
        match kind {
            Lit(id) | Frag(id) => Ok(DocumentIdCursor::EliasFano(
                self.lit_doc_ids.cursor(id as usize)?,
            )),
            Alias(id) => Ok(DocumentIdCursor::Raw(
                self.alias_doc_ids
                    .get(id as usize)
                    .ok_or("alias document list is out of range")?
                    .iter()
                    .enumerate(),
            )),
            Morph(id) => Ok(DocumentIdCursor::Raw(
                self.morph_doc_ids
                    .get(id as usize)
                    .ok_or("morph document list is out of range")?
                    .iter()
                    .enumerate(),
            )),
            Stem(id) => Ok(DocumentIdCursor::EliasFano(
                self.stem_doc_ids.cursor(id as usize)?,
            )),
            Compound(id) => Ok(DocumentIdCursor::Raw(
                self.compound_doc_ids
                    .get(id as usize)
                    .ok_or("compound document list is out of range")?
                    .iter()
                    .enumerate(),
            )),
            None => Ok(DocumentIdCursor::Raw([].iter().enumerate())),
        }
    }

    #[inline]
    fn posting_impact_bits(&self, kind: WinnerKind, ordinal: usize, list: &[DensePosting], posting: &DensePosting) -> u32 {
        #[cfg(feature = "idx_p2_quicksilver")]
        {
            let (channel, term) = match kind {
                WinnerKind::Lit(id) | WinnerKind::Frag(id) => (0, id),
                WinnerKind::Alias(id) => (1, id),
                WinnerKind::Morph(id) => (2, id),
                WinnerKind::Stem(id) => (3, id),
                WinnerKind::Compound(id) => (4, id),
                WinnerKind::None => return 0,
            };
            self.direct_impact_store.decode(channel, term as usize, ordinal, list.len())
                .expect("native impact term metadata must match posting list")
        }
        #[cfg(all(feature = "idx_p2_alchemist", not(feature = "idx_p2_quicksilver")))]
        {
            let (channel, term) = match kind {
                WinnerKind::Lit(id) | WinnerKind::Frag(id) => (0, id),
                WinnerKind::Alias(id) => (1, id),
                WinnerKind::Morph(id) => (2, id),
                WinnerKind::Stem(id) => (3, id),
                WinnerKind::Compound(id) => (4, id),
                WinnerKind::None => return 0,
            };
            self.impact_store.decode(channel, term as usize, ordinal, list.len())
                .expect("native impact term metadata must match posting list")
        }
        #[cfg(not(feature = "idx_p2_alchemist"))]
        {
            let _ = (kind, ordinal, list);
            posting.impact.to_bits()
        }
    }

    #[cfg(feature = "idx_p2_quicksilver")]
    #[inline]
    fn posting_decoder(&self, kind: WinnerKind, count: usize) -> DirectImpactTermDecoder<'_> {
        let (channel, term) = match kind {
            WinnerKind::Lit(id) | WinnerKind::Frag(id) => (0, id),
            WinnerKind::Alias(id) => (1, id),
            WinnerKind::Morph(id) => (2, id),
            WinnerKind::Stem(id) => (3, id),
            WinnerKind::Compound(id) => (4, id),
            WinnerKind::None => panic!("a scored posting must have an impact channel"),
        };
        self.direct_impact_store.term_decoder(channel, term as usize, count)
            .expect("native impact metadata must bind the posting list")
    }

    #[cfg(all(feature = "idx_p2_alchemist", not(feature = "idx_p2_quicksilver")))]
    #[inline]
    fn posting_decoder(&self, kind: WinnerKind, count: usize) -> ImpactTermDecoder<'_> {
        let (channel, term) = match kind {
            WinnerKind::Lit(id) | WinnerKind::Frag(id) => (0, id),
            WinnerKind::Alias(id) => (1, id),
            WinnerKind::Morph(id) => (2, id),
            WinnerKind::Stem(id) => (3, id),
            WinnerKind::Compound(id) => (4, id),
            WinnerKind::None => panic!("a scored posting must have an impact channel"),
        };
        self.impact_store
            .term_decoder(channel, term as usize, count)
            .expect("native impact metadata must bind the posting list")
    }

    /// GEN-ACQ query-group construction. Regular tokens form one group each (literal, the
    /// frozen M04.1 alias, and the M04.2b inflection key when the raw source span is not a
    /// protected identifier). With M04.1b, each contiguous compound span forms ONE concept
    /// group replacing its fragment groups: additive fragment evidence capped at
    /// `fragment_quality`, then the surface and identity keys by max pooling.
    #[allow(clippy::too_many_arguments)]
    fn build_acq_groups<S: TelemetrySink>(
        &self,
        acq: &AcqV01Config,
        query_text: &str,
        raw_toks: &[crate::pack_eval::TokenOcc],
        aliases: &[(String, Vec<String>, usize)],
        g_items: &mut [GroupItems; MAX_GROUPS],
        g_rarities: &mut [f32; MAX_GROUPS],
        scratch: &mut DenseScratch,
    ) -> usize {
        let n_docs = self.external_ids.len() as f32;
        let mut spans = [TokSpan::default(); MAX_GROUPS];
        let mut n_spans = 0_usize;
        scan_token_spans(query_text, |s| {
            if n_spans < MAX_GROUPS {
                spans[n_spans] = s;
            }
            n_spans += 1;
        });
        debug_assert_eq!(n_spans, raw_toks.len());
        let n_tok = raw_toks.len().min(n_spans);

        // Compound spans mapped to token ranges [t0, t1).
        let mut comp: [(usize, usize, usize, usize, usize); MAX_GROUPS] =
            [(0, 0, 0, 0, 0); MAX_GROUPS];
        let mut n_comp = 0_usize;
        if acq.compound.is_some() {
            scan_compound_spans(query_text, |c| {
                if n_comp >= MAX_GROUPS {
                    return;
                }
                let t0 = spans[..n_tok].partition_point(|s| s.start < c.start);
                let t1 = spans[..n_tok].partition_point(|s| s.start < c.end);
                if t0 < t1 && spans[t0].start == c.start && spans[t1 - 1].end == c.end {
                    comp[n_comp] = (t0, t1, c.start, c.end, c.segments);
                    n_comp += 1;
                }
            });
        }

        let mut gi = 0_usize;
        let mut t = 0_usize;
        let mut ci = 0_usize;
        while t < n_tok {
            let items = &mut g_items[gi];
            *items = GroupItems::EMPTY;
            if ci < n_comp && comp[ci].0 == t {
                let (_, t1, cs, ce, segments) = comp[ci];
                let cc = acq.compound.expect("compound spans imply M04.1b");
                let span = &query_text[cs..ce];
                let frag_q = cc.fragment_quality / segments.max(1) as f32;
                let mut seen = [u32::MAX; MAX_EXPANSIONS];
                let mut n_seen = 0_usize;
                for_each_compound_segment(span, |seg| {
                    if !cc.fragment_credit {
                        return;
                    }
                    if let Some(&tid) = self.lit_dict.get(seg) {
                        if cc.dedupe_fragments {
                            if seen[..n_seen].contains(&tid) {
                                return;
                            }
                            if n_seen < MAX_EXPANSIONS {
                                seen[n_seen] = tid;
                                n_seen += 1;
                            }
                        }
                        items.push(WinnerKind::Frag(tid), frag_q, true);
                    }
                });
                if cc.retain_m041_alias {
                    if let Some(aq) = self.cfg.m04_compound_alias_quality {
                        if let Some((sig, _, _)) = aliases.iter().find(|x| x.2 == t) {
                            if let Some(&aid) = self.alias_dict.get(sig) {
                                activity_triggered::<S>(scratch, MechanismId::M04_1Alias, 1);
                                items.push(WinnerKind::Alias(aid), aq, false);
                            }
                        }
                    }
                }
                let mut kb = [0_u8; COMPOUND_KEY_BUF];
                if let Some(k) = compound_surface_key(span, &mut kb) {
                    if let Some(&cid) = self.compound_dict.get(k) {
                        items.push(WinnerKind::Compound(cid), cc.surface_quality, false);
                    }
                }
                if let Some(k) = compound_identity_key(span, &mut kb) {
                    if let Some(&cid) = self.compound_dict.get(k) {
                        items.push(WinnerKind::Compound(cid), cc.identity_quality, false);
                    }
                }
                let df = self
                    .lit_dict
                    .get(&raw_toks[t].token)
                    .map_or(0.0, |&tid| self.lit_df[tid as usize] as f32);
                g_rarities[gi] = idf(n_docs, df);
                scratch.acq_counters.compound_groups += 1;
                t = t1;
                ci += 1;
            } else {
                let tok = &raw_toks[t];
                let df = if let Some(&tid) = self.lit_dict.get(&tok.token) {
                    items.push(WinnerKind::Lit(tid), 1.0, false);
                    self.lit_df[tid as usize] as f32
                } else {
                    0.0_f32
                };
                g_rarities[gi] = idf(n_docs, df);
                if let Some(aq) = self.cfg.m04_compound_alias_quality {
                    if let Some((sig, _, _)) = aliases.iter().find(|x| x.2 == t) {
                        if let Some(&aid) = self.alias_dict.get(sig) {
                            activity_triggered::<S>(scratch, MechanismId::M04_1Alias, 1);
                            items.push(WinnerKind::Alias(aid), aq, false);
                        }
                    }
                }
                if let Some(mq) = self.cfg.m04_morph_quality {
                    if let Some(st) = morph_canonical_stem(&tok.token) {
                        if let Some(&mid) = self.morph_dict.get(&st) {
                            activity_triggered::<S>(scratch, MechanismId::M04_2Morph, 1);
                            items.push(WinnerKind::Morph(mid), mq, false);
                        }
                    }
                }
                if let Some(sc) = acq.stem {
                    if !spans[t].protected {
                        let mut buf = [0_u8; STEM_BUF];
                        if let Some(key) = stem_ascii_inflection(&tok.token, &mut buf) {
                            if let Some(&sid) = self.stem_dict.get(key) {
                                items.push(WinnerKind::Stem(sid), sc.quality, false);
                            }
                        }
                    }
                }
                t += 1;
            }
            gi += 1;
        }
        gi
    }

    /// `M07.1a` coverage weights (`r_norm` per group) for the selected OOV policy, and the
    /// unmet-demand fraction `U_OOV` measured at the `ln(1+2N)` OOV weight.
    fn acq_group_weights(
        &self,
        acq: &AcqV01Config,
        policy: Option<OovPolicy>,
        g_items: &[GroupItems; MAX_GROUPS],
        group_count: usize,
        out: &mut [f32; MAX_GROUPS],
    ) -> (u32, f32) {
        let n_docs = self.external_ids.len() as f32;
        let w_oov_max = idf_oov_max(n_docs);
        let frag_full = acq.compound.map_or(1.0, |c| c.fragment_quality);
        let mut vis_sum = 0.0_f32;
        let mut vis_n = 0_u32;
        let mut oov_n = 0_u32;
        let mut raw = [0.0_f32; MAX_GROUPS];
        let mut is_oov = [false; MAX_GROUPS];
        for gi in 0..group_count {
            let it = &g_items[gi];
            let mut w = 0.0_f32;
            for k in 0..it.cnt {
                let q = if it.additive & (1 << k) != 0 {
                    frag_full
                } else {
                    it.quals[k]
                };
                let df = self.winner_df(it.kinds[k]) as f32;
                if df > 0.0 {
                    w = w.max(q * idf(n_docs, df));
                }
            }
            if it.cnt == 0 {
                is_oov[gi] = true;
                oov_n += 1;
            } else {
                raw[gi] = w;
                vis_sum += w;
                vis_n += 1;
            }
        }
        let unmet = {
            let oov_mass = oov_n as f32 * w_oov_max;
            let denom = vis_sum + oov_mass;
            if denom > 0.0 {
                oov_mass / denom
            } else {
                0.0
            }
        };
        if let Some(policy) = policy {
            let w_oov = match policy {
                OovPolicy::MaxOov => w_oov_max,
                OovPolicy::CappedOov => {
                    if vis_n > 0 {
                        w_oov_max.min(vis_sum / vis_n as f32)
                    } else {
                        w_oov_max
                    }
                }
                OovPolicy::VisibleOnly => 0.0,
            };
            for gi in 0..group_count {
                if is_oov[gi] {
                    raw[gi] = w_oov;
                }
            }
            let total: f32 = raw[..group_count].iter().sum::<f32>().max(1e-6);
            for gi in 0..group_count {
                out[gi] = raw[gi] / total;
            }
        }
        (oov_n, unmet)
    }

    /// `M07.1b`: admit up to `slots` below-floor touched documents whose matched evidence
    /// contains at least one rare group (existential condition:
    /// `min_{g: hit(g,d)} df(e*_g)/N <= theta_df`). Candidates keep their natural pre-coherence
    /// acquisition score `L * C^p`; tier separation is carried by the explicit rank key, not by
    /// score rescaling. Appends Tier-2 entries after the (already sorted) Tier-1 entries.
    fn tier2_backfill(
        &self,
        scratch: &mut DenseScratch,
        group_count: usize,
        theta_df: f32,
        min_visible_coverage: Option<f32>,
        slots: usize,
    ) {
        let n = self.external_ids.len().max(1) as f32;
        let floor = self.cfg.coverage_floor;
        let start = scratch.pool_cands.len();
        let mut suppressed = 0_u32;
        let mut quality_suppressed = 0_u32;
        for ti in 0..scratch.touched.len() {
            let doc = scratch.touched[ti];
            let di = doc as usize;
            let cov = scratch.cov_weight[di].min(1.0);
            if !(cov > 0.0 && cov < floor) {
                continue;
            }
            let base = di * scratch.stride;
            let mut min_df = usize::MAX;
            for g in 0..group_count {
                let kind = scratch.kind_at(base + g, g);
                if !matches!(kind, WinnerKind::None) {
                    min_df = min_df.min(self.winner_df(kind));
                }
            }
            if min_df == usize::MAX || (min_df as f32) / n > theta_df {
                suppressed += 1;
                continue;
            }
            if min_visible_coverage.is_some_and(|m| scratch.cov_visible[di].min(1.0) < m) {
                quality_suppressed += 1;
                continue;
            }
            let cf = if (self.cfg.coverage_exponent - 2.0).abs() < 1e-6 {
                cov * cov
            } else {
                cov.powf(self.cfg.coverage_exponent)
            };
            scratch.doc_tier[di] = 1;
            scratch
                .pool_cands
                .push((scratch.lexical[di] * cf, doc, cov));
        }
        scratch.pool_cands[start..]
            .sort_unstable_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
        scratch.pool_cands.truncate(start + slots);
        scratch.acq_counters.backfill_df_suppressed = suppressed;
        scratch.acq_counters.backfill_quality_suppressed = quality_suppressed;
        scratch.acq_counters.tier2_backfilled = (scratch.pool_cands.len() - start) as u32;
    }

    pub fn new_scratch(&self) -> DenseScratch {
        let mut s = DenseScratch::with_capacity(self.external_ids.len(), self.n_rev_groups);
        if self.entropy.is_some() {
            s.ent_lex = vec![0.0; self.external_ids.len()];
        }
        s
    }

    pub fn document_count(&self) -> usize {
        self.external_ids.len()
    }

    pub fn config(&self) -> &VariantConfig {
        &self.cfg
    }

    pub fn doc_meta_for_external(&self, external_id: u64) -> Option<(usize, usize, usize, bool)> {
        let internal = self.external_ids.binary_search(&external_id).ok()?;
        Some(self.doc_meta_tuple(internal as u32))
    }

    pub fn n_rev_groups(&self) -> usize {
        self.n_rev_groups
    }

    fn parse_query_intent(&self, query: &str) -> (Option<i64>, bool, bool) {
        let low = query.to_lowercase();
        let mut explicit_as_of = None;
        for w in low.split(|c: char| !c.is_alphanumeric() && c != '_') {
            if let Some(num) = w.strip_prefix("as_of_") {
                if let Ok(ts) = num.parse::<i64>() {
                    explicit_as_of = Some(ts);
                }
            }
        }
        let m061_sd = [
            "compare",
            "diff",
            "between",
            "historical_diff",
            "comparative_versions",
        ]
        .iter()
        .any(|k| low.contains(k));
        let m062_sd = m061_sd
            || explicit_as_of.is_some()
            || [
                "revision_",
                "version_",
                "as_of",
                "superseded",
                "deprecated",
                "obsolete",
                "legacy",
                "history",
            ]
            .iter()
            .any(|k| low.contains(k));
        (explicit_as_of, m061_sd, m062_sd)
    }

    /// Runs Dense retrieval/menu selection, populating `out_ids` (external IDs) and
    /// `scratch.out_internal_docs` (internal doc indices) plus `scratch.doc_final_scores[d]`.
    pub fn search_into(
        &self,
        query_text: &str,
        top_k: usize,
        scratch: &mut DenseScratch,
        out_ids: &mut Vec<u64>,
    ) -> Result<usize, &'static str> {
        self.search_into_impl(
            query_text,
            top_k,
            None,
            true,
            top_k,
            scratch,
            out_ids,
            &mut TelemetryOff,
        )
    }

    /// Acquisition/scoring stage. The candidate-pool policy is explicit and menu
    /// selection is deferred until `select_menu_into` is called.
    pub fn acquire_score_into<S: TelemetrySink>(
        &self,
        query_text: &str,
        pool_policy: CandidatePoolPolicy,
        scratch: &mut DenseScratch,
        telemetry: &mut S,
    ) -> Result<usize, &'static str> {
        self.acquire_score_into_planned(query_text, pool_policy, 0, scratch, telemetry)
    }

    /// As `acquire_score_into`, also passing the planned menu depth. Frozen profiles ignore
    /// the depth; GEN-ACQ `M07.1b` uses it for `K_target = min(pool_cap, max(depth, k_min))`.
    pub fn acquire_score_into_planned<S: TelemetrySink>(
        &self,
        query_text: &str,
        pool_policy: CandidatePoolPolicy,
        menu_depth: usize,
        scratch: &mut DenseScratch,
        telemetry: &mut S,
    ) -> Result<usize, &'static str> {
        let (legacy_depth, explicit_limit) = match pool_policy {
            CandidatePoolPolicy::LegacyForMenuDepth(depth) => (depth, None),
            CandidatePoolPolicy::ExactLimit(limit) => (0, Some(limit)),
            CandidatePoolPolicy::Exhaustive => (0, Some(self.external_ids.len())),
        };
        let mut no_menu = Vec::new();
        self.search_into_impl(
            query_text,
            legacy_depth,
            explicit_limit,
            false,
            menu_depth.max(legacy_depth),
            scratch,
            &mut no_menu,
            telemetry,
        )
    }

    /// Menu-selection stage over the scored candidate pool already in `scratch`.
    pub fn select_menu_into<S: TelemetrySink>(
        &self,
        group_count: usize,
        top_k: usize,
        scratch: &mut DenseScratch,
        out_ids: &mut Vec<u64>,
        telemetry: &mut S,
    ) {
        out_ids.clear();
        scratch.out_internal_docs.clear();
        self.select_menu_from_scored(group_count, top_k, scratch, out_ids, telemetry);
    }

    /// GEN-V4-01B: structural score of one admitted candidate. This is the historical scoring loop
    /// body moved without change; the only edit is the metadata hard filter returning `None`.
    #[inline]
    fn structural_score_one<S: TelemetrySink>(
        &self,
        scratch: &mut DenseScratch,
        ci: usize,
        group_count: usize,
        t_ref: i64,
        m061_sd: bool,
        m062_sd: bool,
    ) -> Option<f64> {
        let (cs, doc, _) = scratch.pool_cands[ci];
        let di = doc as usize;
        let base = di * scratch.stride;
        let mut matched_total = 0_usize;
        for g in 0..group_count {
            if !matches!(scratch.kind_at(base + g, g), WinnerKind::None) {
                matched_total += 1;
            }
        }
        let matched_raw = matched_total;
        matched_total = matched_total.max(1);

        scratch.by_field[0].clear();
        scratch.by_field[1].clear();
        for g in 0..group_count {
            let occs: &[DensePos] = match scratch.kind_at(base + g, g) {
                WinnerKind::Lit(tid) | WinnerKind::Frag(tid) => self
                    .positional_occ(0, di, tid, &mut scratch.pos_buf, &mut scratch.nav_cache)
                    .expect("positional layout integrity"),
                WinnerKind::Alias(aid) => self
                    .positional_occ(1, di, aid, &mut scratch.pos_buf, &mut scratch.nav_cache)
                    .expect("positional layout integrity"),
                WinnerKind::Morph(mid) => self
                    .positional_occ(2, di, mid, &mut scratch.pos_buf, &mut scratch.nav_cache)
                    .expect("positional layout integrity"),
                WinnerKind::Stem(sid) => self
                    .positional_occ(3, di, sid, &mut scratch.pos_buf, &mut scratch.nav_cache)
                    .expect("positional layout integrity"),
                WinnerKind::Compound(cid) => self
                    .positional_occ(4, di, cid, &mut scratch.pos_buf, &mut scratch.nav_cache)
                    .expect("positional layout integrity"),
                WinnerKind::None => &[],
            };
            let gmask = 1_u64 << g;
            for &po in occs {
                scratch.by_field[po.field as usize].push((po.pos, po.seg, gmask));
            }
        }

        let mut best_coh = 0.0_f32;
        for fi in 0..2 {
            let raw = &mut scratch.by_field[fi];
            if raw.is_empty() {
                continue;
            }
            raw.sort_unstable_by_key(|x| x.0);
            scratch.fpg.clear();
            for &(p, s, m) in raw.iter() {
                if let Some(last) = scratch.fpg.last_mut() {
                    if last.0 == p {
                        last.2 |= m;
                        continue;
                    }
                }
                scratch.fpg.push((p, s, m));
            }
            let mut fmask = 0_u64;
            for &x in &scratch.fpg {
                fmask |= x.2;
            }
            let f_groups = fmask.count_ones() as usize;
            let f_cov = f_groups as f32 / matched_total as f32;

            let prox = if self.cfg.proximity_weight != 0.0 {
                let bs = if f_groups <= 1 {
                    1_u32
                } else {
                    let mut cnt = [0_u16; MAX_GROUPS];
                    let mut pres = 0_usize;
                    let mut left = 0_usize;
                    let mut best_s = u32::MAX;
                    for right in 0..scratch.fpg.len() {
                        for g in 0..group_count {
                            if scratch.fpg[right].2 & (1_u64 << g) != 0 {
                                if cnt[g] == 0 {
                                    pres += 1;
                                }
                                cnt[g] += 1;
                            }
                        }
                        while pres == f_groups {
                            best_s = best_s
                                .min(scratch.fpg[right].0.saturating_sub(scratch.fpg[left].0) + 1);
                            for g in 0..group_count {
                                if scratch.fpg[left].2 & (1_u64 << g) != 0 {
                                    cnt[g] -= 1;
                                    if cnt[g] == 0 {
                                        pres -= 1;
                                    }
                                }
                            }
                            left += 1;
                        }
                    }
                    if best_s == u32::MAX {
                        1
                    } else {
                        best_s
                    }
                };
                let excess = bs.saturating_sub(f_groups as u32) as f32;
                1.0 / (1.0 + excess / self.cfg.proximity_decay)
            } else {
                0.0
            };

            let mut kbuf = [WinnerKind::None; MAX_GROUPS];
            let krow = scratch.kinds_row(base, group_count, &mut kbuf);
            let mut ord = if self.cfg.order_weight != 0.0 {
                match self.cfg.order_scope {
                    OrderScope::GlobalField => ordered_frac_slice(&scratch.fpg, krow),
                    OrderScope::WithinFrozenSegment => {
                        let mut b = 0.0_f32;
                        let mut cur = 0;
                        while cur < scratch.fpg.len() {
                            let s = scratch.fpg[cur].1;
                            let st = cur;
                            while cur < scratch.fpg.len() && scratch.fpg[cur].1 == s {
                                cur += 1;
                            }
                            b = b.max(ordered_frac_slice(&scratch.fpg[st..cur], krow));
                        }
                        b
                    }
                    OrderScope::MaxSegmentAndWindow6 => {
                        let mut b = 0.0_f32;
                        let mut cur = 0;
                        while cur < scratch.fpg.len() {
                            let s = scratch.fpg[cur].1;
                            let st = cur;
                            while cur < scratch.fpg.len() && scratch.fpg[cur].1 == s {
                                cur += 1;
                            }
                            b = b.max(ordered_frac_slice(&scratch.fpg[st..cur], krow));
                        }
                        for i in 0..scratch.fpg.len() {
                            let p0 = scratch.fpg[i].0;
                            let end =
                                scratch.fpg[i..].iter().take_while(|x| x.0 - p0 < 6).count() + i;
                            b = b.max(ordered_frac_slice(&scratch.fpg[i..end], krow));
                        }
                        b
                    }
                }
            } else {
                0.0
            };

            if let Some(max_win) = self.cfg.m05_passive_max_window {
                let hdoc = &self.helper_docs[di];
                if let Some(po) = check_passive(
                    &scratch.fpg,
                    hdoc,
                    fi as u16,
                    group_count,
                    max_win,
                    self.cfg.m05_voice_order_bonus,
                ) {
                    activity_triggered::<S>(scratch, MechanismId::M05_2Passive, 1);
                    if po != ord {
                        activity_output_changed::<S>(
                            scratch,
                            MechanismId::M05_2Passive,
                            f64::from(ord),
                            f64::from(po),
                        );
                    }
                    ord = po;
                }
            }

            let phr =
                if self.cfg.phrase_weight != 0.0 && exact_phrase_slice(&scratch.fpg, group_count) {
                    1.0
                } else {
                    0.0
                };
            let seg_c = if self.cfg.segment_weight != 0.0 {
                let mut sc = 0.0_f32;
                let mut cur = 0;
                while cur < scratch.fpg.len() {
                    let s = scratch.fpg[cur].1;
                    let mut m = 0_u64;
                    while cur < scratch.fpg.len() && scratch.fpg[cur].1 == s {
                        m |= scratch.fpg[cur].2;
                        cur += 1;
                    }
                    sc = sc.max(m.count_ones() as f32 / matched_total as f32);
                }
                sc
            } else {
                0.0
            };

            let coh = f_cov
                * (self.cfg.proximity_weight * prox
                    + self.cfg.order_weight * ord
                    + self.cfg.phrase_weight * phr
                    + self.cfg.segment_weight * seg_c);
            if coh > best_coh {
                best_coh = coh;
            }
        }

        let mut final_sc = (cs * (1.0 + best_coh)) as f64;
        // GEN-V3-ENTROPY-00 E3/E4: additive coverage after positional coherence and before
        // any metadata discount or exclusion (an excluded candidate is never revived).
        if let Some(arm) = self.v3.and_then(|v| v.entropy) {
            let m = scratch.ent_diag.visible_groups;
            if arm.is_additive() && m > 0 {
                let c_b = (matched_raw as f64 / f64::from(m)).min(1.0);
                let add = scratch.ent_diag.additive_coefficient * c_b;
                if final_sc > 0.0 {
                    let r = add / final_sc;
                    scratch.ent_ratio_sum += r;
                    scratch.ent_ratio_n += 1;
                    if r > scratch.ent_diag.additive_ratio_max {
                        scratch.ent_diag.additive_ratio_max = r;
                    }
                }
                final_sc += add;
            }
        }
        if self.cfg.m06_meta_mode != TemporalMode::Disabled && !m061_sd {
            let tm = &self.temporal_docs[di];
            let ok_iv = tm.valid_from.is_none_or(|vf| vf <= t_ref)
                && tm.valid_to.is_none_or(|vt| t_ref < vt);
            let is_sup = tm
                .rev_group_id
                .zip(tm.valid_from)
                .is_some_and(|(rg, vf)| vf < scratch.rev_max[rg as usize]);
            if !ok_iv || is_sup {
                activity_triggered::<S>(scratch, MechanismId::M06_1Validity, 1);
                match self.cfg.m06_meta_mode {
                    TemporalMode::HardFilter => {
                        activity_excluded::<S>(scratch, MechanismId::M06_1Validity, 1);
                        return None;
                    }
                    TemporalMode::SoftFloor0p05 => {
                        let before = final_sc;
                        final_sc *= 0.05;
                        activity_output_changed::<S>(
                            scratch,
                            MechanismId::M06_1Validity,
                            before,
                            final_sc,
                        );
                    }
                    TemporalMode::Disabled => {}
                }
            }
        } else if let Some(sf) = self.cfg.m06_text_stale_factor {
            if !m062_sd && self.text_stale_marker[di] {
                activity_triggered::<S>(scratch, MechanismId::M06_2StaleText, 1);
                let before = final_sc;
                final_sc *= f64::from(sf);
                if final_sc != before {
                    activity_output_changed::<S>(
                        scratch,
                        MechanismId::M06_2StaleText,
                        before,
                        final_sc,
                    );
                }
            }
        }
        Some(final_sc)
    }

    /// GEN-V4-01B: multiplier `K` of the candidate envelope `U_i = K * cs_i`.
    /// `K = (1 + B) * (1 + u)^2 * (1 + 2^-40)` with `u = 2^-24`, `B = (1 + u)^5 * W`, and
    /// `W = w_prox + w_ord * O + w_phr + w_seg` over the f32 weight values, where `O` is the
    /// M05.2 order ceiling `max(bonus, 1, 0.5)` (or 1 without passive). Returns the reason when the
    /// configuration lies outside the proof domain (see V4_01B_EXECUTABLE_BOUND_PROOF_V02.md).
    pub fn competitive_multiplier(&self) -> Result<f64, &'static str> {
        let v3 = self.v3.as_ref().ok_or("NoV3Configuration")?;
        if v3.entropy.is_some() {
            return Err("EntropyArmUnsupported");
        }
        if !matches!(v3.admission, V3Admission::Continuous { .. }) {
            return Err("NonContinuousAdmissionUnsupported");
        }
        let c = &self.cfg;
        for w in [
            c.proximity_weight,
            c.order_weight,
            c.phrase_weight,
            c.segment_weight,
        ] {
            if !(w.is_finite() && w >= 0.0) {
                return Err("NegativeOrNonFiniteCoherenceWeight");
            }
        }
        if !(c.proximity_decay.is_finite() && c.proximity_decay > 0.0) {
            return Err("ProximityDecayUnsupported");
        }
        if let Some(sf) = c.m06_text_stale_factor {
            if !(sf.is_finite() && (0.0..=1.0).contains(&sf)) {
                return Err("StaleFactorOutsideUnitInterval");
            }
        }
        let ord_max = if c.m05_passive_max_window.is_some() {
            if !(c.m05_voice_order_bonus.is_finite() && c.m05_voice_order_bonus >= 0.0) {
                return Err("PassiveBonusUnsupported");
            }
            f64::from(c.m05_voice_order_bonus).max(1.0).max(0.5)
        } else {
            1.0
        };
        let u = 2f64.powi(-24);
        let w_sum = f64::from(c.proximity_weight)
            + f64::from(c.order_weight) * ord_max
            + f64::from(c.phrase_weight)
            + f64::from(c.segment_weight);
        let b = (1.0 + u).powi(5) * w_sum;
        Ok((1.0 + b) * (1.0 + u).powi(2) * (1.0 + 2f64.powi(-40)))
    }

    fn insert_top(top: &mut Vec<(f64, u32)>, k: usize, item: (f64, u32)) {
        let pos = top
            .iter()
            .position(|x| match item.0.total_cmp(&x.0) {
                std::cmp::Ordering::Greater => true,
                std::cmp::Ordering::Less => false,
                std::cmp::Ordering::Equal => item.1 < x.1,
            })
            .unwrap_or(top.len());
        if pos < k {
            top.insert(pos, item);
            top.truncate(k);
        }
    }

    /// GEN-V4-01B competitive scalar scan over the frozen admitted inventory. Candidates are visited
    /// in pool order (envelope descending). The scan stops only when the next envelope is strictly
    /// below the k-th exact score; equal envelopes are evaluated. Unsupported configuration or
    /// numerical state falls back to exhaustive evaluation with no competitive certificate.
    fn competitive_scan<S: TelemetrySink>(
        &self,
        scratch: &mut DenseScratch,
        group_count: usize,
        t_ref: i64,
        m061_sd: bool,
        m062_sd: bool,
        k: usize,
        mult: Result<f64, &'static str>,
    ) {
        use crate::competitive::{
            CompetitiveCertificate, Termination, BOUND_CONTRACT, CERT_VERSION, COMPARATOR, SCOPE,
        };
        let n = scratch.pool_cands.len();
        let mut cert = CompetitiveCertificate {
            version: CERT_VERSION,
            bound_contract: BOUND_CONTRACT,
            scope: SCOPE,
            comparator: COMPARATOR,
            k_requested: k,
            inventory_size: n,
            ..Default::default()
        };
        let mut fallback: Option<&'static str> = None;
        if k == 0 {
            fallback = Some("ZeroRequestedK");
        } else if let Err(reason) = mult {
            fallback = Some(reason);
        } else {
            let mut prev: Option<(f32, u32)> = None;
            for &(cs, doc, _) in scratch.pool_cands.iter() {
                if !(cs.is_finite() && cs >= 0.0 && cs <= f32::MAX / 4.0)
                    || (cs > 0.0 && cs < f32::MIN_POSITIVE)
                {
                    fallback = Some("NonFiniteSubnormalOrOutOfRangeKey");
                    break;
                }
                if let Some((pc, pd)) = prev {
                    if cs > pc || (cs == pc && doc < pd) {
                        fallback = Some("InventoryOrderViolation");
                        break;
                    }
                }
                prev = Some((cs, doc));
            }
        }
        if let Some(reason) = fallback {
            cert.k_multiplier = mult.unwrap_or(0.0);
            for ci in 0..n {
                if let Some(f) = self.structural_score_one::<S>(
                    scratch,
                    ci,
                    group_count,
                    t_ref,
                    m061_sd,
                    m062_sd,
                ) {
                    let (_, doc, _) = scratch.pool_cands[ci];
                    scratch.doc_final_scores[doc as usize] = f;
                    scratch.pool_scored.push((f, doc));
                }
            }
            cert.evaluated = scratch.pool_scored.len();
            cert.excluded = n - cert.evaluated;
            cert.termination = Termination::FallbackUnsupported(reason);
            cert.exact_scalar_topk = "NOT_CERTIFIED_FALLBACK_EXHAUSTIVE";
            scratch.competitive_cert = cert;
            return;
        }
        let m = mult.unwrap_or(0.0);
        cert.k_multiplier = m;
        let mut top: Vec<(f64, u32)> = Vec::with_capacity(k + 1);
        let mut violated_any = false;
        let mut viol_count: u64 = 0;
        let mut excluded = 0_usize;
        let mut stopped = false;
        let mut pruned = 0_usize;
        for ci in 0..n {
            let (cs, doc, _) = scratch.pool_cands[ci];
            let u = m * f64::from(cs);
            if !violated_any && top.len() == k && u < top[k - 1].0 {
                pruned = n - ci;
                cert.max_remaining_upper = Some(u);
                stopped = true;
                break;
            }
            match self.structural_score_one::<S>(scratch, ci, group_count, t_ref, m061_sd, m062_sd)
            {
                None => excluded += 1,
                Some(f) => {
                    scratch.doc_final_scores[doc as usize] = f;
                    scratch.pool_scored.push((f, doc));
                    if scratch.audit_on {
                        scratch.bound_audit.record(cs, f, u);
                    }
                    if !f.is_finite() || f > u {
                        violated_any = true;
                        viol_count += 1;
                    }
                    Self::insert_top(&mut top, k, (f, doc));
                }
            }
        }
        let kth = if top.len() == k {
            Some(top[k - 1].0)
        } else {
            None
        };
        cert.kth_exact = kth;
        cert.pruned = pruned;
        cert.excluded = excluded;
        cert.evaluated = scratch.pool_scored.len();
        cert.tie_boundary_evaluated = kth.map_or(0, |t| {
            scratch.pool_scored.iter().filter(|x| x.0 == t).count()
        });
        cert.bound_violations = viol_count;
        cert.termination = if violated_any {
            Termination::FallbackBoundViolation
        } else if stopped {
            Termination::BoundExclusion
        } else if n < k {
            Termination::InventoryBelowK
        } else {
            Termination::Exhaustive
        };
        cert.exact_scalar_topk = if violated_any {
            "NOT_CERTIFIED_BOUND_VIOLATION"
        } else {
            "CERTIFIED_INVENTORY_RELATIVE"
        };
        scratch.competitive_cert = cert;
    }

    fn search_into_impl<S: TelemetrySink>(
        &self,
        query_text: &str,
        top_k: usize,
        explicit_pool_limit: Option<usize>,
        run_menu: bool,
        menu_depth_hint: usize,
        scratch: &mut DenseScratch,
        out_ids: &mut Vec<u64>,
        telemetry: &mut S,
    ) -> Result<usize, &'static str> {
        out_ids.clear();
        scratch.out_internal_docs.clear();
        scratch.nav_cache.begin_query();
        #[cfg(feature = "s1_timers")]
        scratch.s1_mark_start();
        let raw_toks = tokenize_qps_exact(query_text);
        if raw_toks.is_empty() {
            return Err("EmptyQuery");
        }
        if raw_toks.len() > MAX_GROUPS {
            return Err("QueryTooLarge");
        }
        scratch
            .mechanism_activity
            .fill(MechanismActivity::default());
        if self.cfg.m04_compound_alias_quality.is_some() {
            activity_evaluated::<S>(scratch, MechanismId::M04_1Alias);
        }
        if self.cfg.m04_morph_quality.is_some() {
            activity_evaluated::<S>(scratch, MechanismId::M04_2Morph);
        }
        if self.cfg.m05_passive_max_window.is_some() {
            activity_evaluated::<S>(scratch, MechanismId::M05_2Passive);
        }
        if self.cfg.m06_meta_mode != TemporalMode::Disabled {
            activity_evaluated::<S>(scratch, MechanismId::M06_1Validity);
        }
        if self.cfg.m06_text_stale_factor.is_some() {
            activity_evaluated::<S>(scratch, MechanismId::M06_2StaleText);
        }
        let n_docs = self.external_ids.len() as f32;

        let aliases = if self.cfg.m04_compound_alias_quality.is_some() {
            extract_compound_canonical_aliases(query_text)
        } else {
            Vec::new()
        };

        let mut g_rarities = [0.0_f32; MAX_GROUPS];
        let mut g_items: [GroupItems; MAX_GROUPS] = [GroupItems::EMPTY; MAX_GROUPS];
        let acq = self.acq.as_ref();

        let group_count = if let Some(acq) = acq {
            scratch.acq_counters = AcqCounters::default();
            self.build_acq_groups::<S>(
                acq,
                query_text,
                &raw_toks,
                &aliases,
                &mut g_items,
                &mut g_rarities,
                scratch,
            )
        } else {
            for (gi, tok) in raw_toks.iter().enumerate() {
                let mut cnt = 0_usize;
                let df = if let Some(&tid) = self.lit_dict.get(&tok.token) {
                    g_items[gi].kinds[cnt] = WinnerKind::Lit(tid);
                    g_items[gi].quals[cnt] = 1.0;
                    cnt += 1;
                    self.lit_df[tid as usize] as f32
                } else {
                    0.0_f32
                };
                g_rarities[gi] = (1.0 + (n_docs - df + 0.5) / (df + 0.5)).ln();
                if let Some(aq) = self.cfg.m04_compound_alias_quality {
                    if let Some((sig, _, _)) = aliases.iter().find(|x| x.2 == gi) {
                        if let Some(&aid) = self.alias_dict.get(sig) {
                            activity_triggered::<S>(scratch, MechanismId::M04_1Alias, 1);
                            g_items[gi].kinds[cnt] = WinnerKind::Alias(aid);
                            g_items[gi].quals[cnt] = aq;
                            cnt += 1;
                        }
                    }
                }
                if let Some(mq) = self.cfg.m04_morph_quality {
                    if let Some(st) = morph_canonical_stem(&tok.token) {
                        if let Some(&mid) = self.morph_dict.get(&st) {
                            activity_triggered::<S>(scratch, MechanismId::M04_2Morph, 1);
                            g_items[gi].kinds[cnt] = WinnerKind::Morph(mid);
                            g_items[gi].quals[cnt] = mq;
                            cnt += 1;
                        }
                    }
                }
                g_items[gi].cnt = cnt;
            }
            raw_toks.len()
        };

        scratch.epoch = scratch.epoch.wrapping_add(1);
        if scratch.epoch == 0 {
            scratch.doc_stamp.fill(0);
            scratch.epoch = 1;
        }
        let ep = scratch.epoch;
        scratch.touched.clear();
        let total_rarity: f32 = g_rarities[..group_count].iter().sum::<f32>().max(1e-6);

        // Frozen per-group coverage weight (`OP-04`, optional historical M02.1 IDF blend).
        let mut g_rnorm = [0.0_f32; MAX_GROUPS];
        for gi in 0..group_count {
            g_rnorm[gi] = if self.cfg.idf_blend > 0.0 {
                (1.0 - self.cfg.idf_blend) / (group_count as f32)
                    + self.cfg.idf_blend * (g_rarities[gi] / total_rarity)
            } else {
                1.0 / (group_count as f32)
            };
        }
        // GEN-ACQ: `M07.1a` replaces the admission weight; the frozen weight is kept in
        // `g_runi` only to count floor rescues.
        let g_runi = g_rnorm;
        let idf_cov = acq.and_then(|a| a.idf_coverage);
        let literal_first = acq
            .and_then(|a| a.stem)
            .is_some_and(|s| s.policy == StemWinnerPolicy::LiteralFirst);
        // Visible-IDF weights for the v02 backfill quality gate, independent of admission policy.
        let mut g_rvis = [0.0_f32; MAX_GROUPS];
        if let Some(acq) = acq {
            let (oov, unmet) =
                self.acq_group_weights(acq, idf_cov, &g_items, group_count, &mut g_rnorm);
            scratch.acq_counters.oov_groups = oov;
            scratch.acq_counters.unmet_oov_demand = unmet;
            if acq.tier2.is_some_and(|t| t.min_visible_coverage.is_some()) {
                self.acq_group_weights(
                    acq,
                    Some(OovPolicy::VisibleOnly),
                    &g_items,
                    group_count,
                    &mut g_rvis,
                );
            }
            if oov as usize == group_count {
                // Zero visible groups: nothing is observable, so no coverage or evidence is
                // manufactured; the pool stays empty.
                scratch.acq_counters.zero_visible_query = 1;
            }
            if self.v3.is_some() {
                let b = self.lexical_bound(&g_items, group_count);
                scratch.v3_diag = V3DiagnosticSummary {
                    visible_groups: group_count as u32 - oov,
                    zero_visible: oov as usize == group_count,
                    lexical_bound: b,
                    score_bound: b
                        * coherence_multiplier_bound(&self.cfg)
                        * adjustment_multiplier_bound(&self.cfg),
                    score_hat_min: f64::INFINITY,
                    ..V3DiagnosticSummary::default()
                };
                scratch.v3_smax = scratch.v3_diag.score_bound;
                scratch.v3_group_count = group_count;
                scratch.v3_wg = [0.0; MAX_GROUPS];
                scratch.v3_wg[..group_count].copy_from_slice(&g_rnorm[..group_count]);
                if let Some(arm) = self.v3.and_then(|v| v.entropy) {
                    scratch.ent_ratio_sum = 0.0;
                    self.entropy_prepare_query(arm, &g_items, group_count, scratch);
                }
            }
        }

        #[cfg(feature = "s1_timers")]
        scratch.s1_mark(1);
        #[cfg(feature = "s1c_counters")]
        {
            scratch.s1c.trav_active_width = group_count as u64;
        }
        // O1: storage mode from the prepared descriptor, before any winner write.
        #[cfg(feature = "o1_compact")]
        {
            let additive_any = g_items[..group_count].iter().any(|it| it.additive != 0);
            scratch.begin_query_o1(&g_items[..group_count], group_count, !additive_any);
        }
        #[cfg(all(feature = "o1_shadow", not(feature = "o1_compact")))]
        scratch.begin_query_o1(&g_items[..group_count], group_count, true);
        for gi in 0..group_count {
            let r_norm = g_rnorm[gi];
            let r_uni = g_runi[gi];
            let r_vis = g_rvis[gi];
            let GroupItems {
                kinds,
                quals,
                additive,
                cnt,
            } = g_items[gi];
            // S1c: coarse group-class boundary (one clock read pair per group, never per posting).
            #[cfg(feature = "s1c_timers")]
            let s1c_t_group = std::time::Instant::now();
            #[cfg(any(feature = "s1c_timers", feature = "s1c_counters"))]
            let s1c_class = s1c_group_class(cnt, additive);
            #[cfg(feature = "s1c_counters")]
            {
                scratch.s1c.trav_groups[s1c_class] += 1;
            }
            #[cfg(feature = "s1_counters")]
            {
                let mut work = 0u64;
                for k in 0..cnt {
                    work += self.postings_for(kinds[k]).len() as u64;
                }
                scratch.s1w.groups += 1;
                if cnt == 1 {
                    scratch.s1w.singleton_groups += 1;
                    scratch.s1w.singleton_posting_visits += work;
                }
            }
            for k in 0..cnt {
                let q = quals[k];
                let is_additive = additive & (1 << k) != 0;
                let plist: &[DensePosting] = self.postings_for(kinds[k]);
                #[cfg(feature = "ct1_ef")]
                let mut document_cursor = self
                    .document_cursor(kinds[k])
                    .expect("validated CT1 document list metadata");
                #[cfg(feature = "idx_p2_alchemist")]
                let impact_decoder = self.posting_decoder(kinds[k], plist.len());
                for (posting_ordinal, p) in plist.iter().enumerate() {
                    #[cfg(feature = "qs_access_counters")]
                    crate::qs_access::posting_visit();
                    #[cfg(feature = "ct1_ef")]
                    let document = document_cursor
                        .next_checked()
                        .expect("validated CT1 cursor state")
                        .expect("CT1 document stream must match posting count")
                        .1;
                    #[cfg(not(feature = "ct1_ef"))]
                    let document = p.doc;
                    let di = document as usize;
                    #[cfg(feature = "s1_counters")]
                    {
                        scratch.s1w.posting_visits += 1;
                    }
                    #[cfg(feature = "s1c_counters")]
                    {
                        scratch.s1c.trav_postings[s1c_class] += 1;
                    }
                    if scratch.doc_stamp[di] != ep {
                        #[cfg(feature = "s1_counters")]
                        {
                            scratch.s1w.touched_first += 1;
                        }
                        // S1c logical reset bytes: winner slots (f32 score, f32 qual, WinnerKind) for
                        // this query's active width, and the per-document scalar and touched state.
                        #[cfg(feature = "s1c_counters")]
                        {
                            scratch.s1c.trav_first_touch[s1c_class] += 1;
                            scratch.s1c.trav_winner_reset_bytes_logical +=
                                (group_count * (4 + 4 + std::mem::size_of::<WinnerKind>())) as u64;
                            scratch.s1c.trav_other_reset_bytes_logical += (4 // doc_stamp
                                + 4 // touched
                                + 4 // lexical
                                + 4 // cov_weight
                                + 8 // doc_final_scores
                                + if acq.is_some() { 8 } else { 0 })
                                as u64;
                        }
                        scratch.doc_stamp[di] = ep;
                        scratch.touched.push(document);
                        scratch.lexical[di] = 0.0;
                        scratch.cov_weight[di] = 0.0;
                        scratch.doc_final_scores[di] = 0.0;
                        let base = di * scratch.stride;
                        scratch.winners_score[base..base + group_count].fill(0.0);
                        scratch.reset_winners(base, group_count);
                        #[cfg(feature = "w1_shadow")]
                        scratch.w1s_reset(di);
                        if acq.is_some() {
                            scratch.cov_uniform[di] = 0.0;
                            scratch.cov_visible[di] = 0.0;
                        }
                    }
                    #[cfg(feature = "idx_p2_alchemist")]
                    let impact = f32::from_bits(
                        impact_decoder
                            .decode(posting_ordinal)
                            .expect("impact ordinal must be within its validated term"),
                    );
                    #[cfg(not(feature = "idx_p2_alchemist"))]
                    let impact = p.impact;
                    let cand_sc = impact * q;
                    let slot = di * scratch.stride + gi;
                    let prev_sc = scratch.winners_score[slot];
                    #[cfg(all(feature = "o1_shadow", not(feature = "w1_shadow")))]
                    scratch.shadow_visit(
                        slot,
                        k,
                        cand_sc,
                        kinds[k],
                        is_additive,
                        literal_first && acq.is_some(),
                    );
                    #[cfg(feature = "w1_shadow")]
                    scratch.w1s_visit(
                        di,
                        gi,
                        k,
                        cand_sc,
                        kinds[k],
                        is_additive,
                        literal_first && acq.is_some(),
                    );
                    if is_additive {
                        #[cfg(feature = "o1_compact")]
                        assert!(
                            !scratch.compact,
                            "O1: additive expansion reached a compact query"
                        );
                        // M04.1b scattered fragments: subordinate additive credit within ONE
                        // concept group (fragments precede the compound keys in the group).
                        scratch.lexical[di] += cand_sc;
                        scratch.cov_weight[di] += q * r_norm;
                        scratch.cov_uniform[di] += q * r_uni;
                        scratch.cov_visible[di] += q * r_vis;
                        scratch.winners_score[slot] = prev_sc + cand_sc;
                        scratch.winners_qual[slot] += q;
                        #[cfg(feature = "s1_counters")]
                        {
                            scratch.s1w.additive_accumulations += 1;
                            scratch.s1w.winner_updates += 1;
                            if matches!(scratch.kind_at(slot, gi), WinnerKind::None) {
                                scratch.s1w.occupied_slots += 1;
                            }
                        }
                        if matches!(scratch.kind_at(slot, gi), WinnerKind::None) {
                            scratch.winners_kind[slot] = kinds[k];
                        }
                        continue;
                    }
                    if cand_sc > prev_sc {
                        if acq.is_some() {
                            match (kinds[k], scratch.kind_at(slot, gi)) {
                                (WinnerKind::Stem(_), WinnerKind::Lit(_)) if literal_first => {
                                    #[cfg(feature = "s1c_counters")]
                                    {
                                        scratch.s1c.trav_literal_first_skips += 1;
                                    }
                                    continue;
                                }
                                (WinnerKind::Stem(_), prev) => {
                                    scratch.acq_counters.stem_hits += 1;
                                    if matches!(prev, WinnerKind::Lit(_)) {
                                        scratch.acq_counters.stem_over_literal += 1;
                                    }
                                }
                                (WinnerKind::Compound(_), _) => {
                                    scratch.acq_counters.compound_key_hits += 1;
                                }
                                _ => {}
                            }
                            let prev_q = scratch.qual_at(slot, gi);
                            scratch.cov_uniform[di] += (q - prev_q) * r_uni;
                            scratch.cov_visible[di] += (q - prev_q) * r_vis;
                        }
                        let mechanism = match kinds[k] {
                            WinnerKind::Alias(_) => Some(MechanismId::M04_1Alias),
                            WinnerKind::Morph(_) => Some(MechanismId::M04_2Morph),
                            _ => None,
                        };
                        if let Some(id) = mechanism {
                            activity_output_changed::<S>(
                                scratch,
                                id,
                                f64::from(prev_sc),
                                f64::from(cand_sc),
                            );
                        }
                        let prev_q = scratch.qual_at(slot, gi);
                        #[cfg(feature = "s1_counters")]
                        {
                            scratch.s1w.winner_updates += 1;
                            if matches!(scratch.kind_at(slot, gi), WinnerKind::None) {
                                scratch.s1w.initial_max_assignments += 1;
                                scratch.s1w.occupied_slots += 1;
                            } else {
                                scratch.s1w.max_replacements += 1;
                            }
                        }
                        #[cfg(feature = "s1c_counters")]
                        {
                            if matches!(scratch.kind_at(slot, gi), WinnerKind::None) {
                                scratch.s1c.trav_initial_assign[s1c_class] += 1;
                            } else {
                                scratch.s1c.trav_replacements[s1c_class] += 1;
                            }
                        }
                        scratch.lexical[di] += cand_sc - prev_sc;
                        scratch.cov_weight[di] += (q - prev_q) * r_norm;
                        scratch.winners_score[slot] = cand_sc;
                        scratch.write_winner(slot, k, q, kinds[k]);
                    } else {
                        // S1c: non-additive visit that does not change the winner (equal or lower impact).
                        #[cfg(feature = "s1c_counters")]
                        {
                            scratch.s1c.trav_rejected_competitors[s1c_class] += 1;
                        }
                    }
                }
            }
            #[cfg(all(feature = "o1_shadow", not(feature = "w1_shadow")))]
            scratch.shadow_group_check(gi, additive != 0);
            #[cfg(feature = "w1_shadow")]
            scratch.w1s_check(gi);
            #[cfg(feature = "s1c_timers")]
            {
                scratch.s1c_group_ns[s1c_class] += s1c_t_group.elapsed().as_nanos() as u64;
            }
        }

        #[cfg(feature = "s1_timers")]
        scratch.s1_mark(2);
        if let Some(v3) = self.v3.as_ref() {
            self.v3_build_pool(
                v3,
                scratch,
                group_count,
                top_k,
                explicit_pool_limit,
                raw_toks.len(),
            );
        } else {
            scratch.pool_cands.clear();
            for &doc in &scratch.touched {
                let di = doc as usize;
                let cov = scratch.cov_weight[di].min(1.0);
                if cov >= self.cfg.coverage_floor {
                    let cf = if (self.cfg.coverage_exponent - 2.0).abs() < 1e-6 {
                        cov * cov
                    } else {
                        cov.powf(self.cfg.coverage_exponent)
                    };
                    scratch
                        .pool_cands
                        .push((scratch.lexical[di] * cf, doc, cov));
                    if acq.is_some() {
                        scratch.doc_tier[di] = 0;
                        if idf_cov.is_some()
                            && scratch.cov_uniform[di].min(1.0) < self.cfg.coverage_floor
                        {
                            scratch.acq_counters.idf_floor_rescues += 1;
                        }
                    }
                }
            }

            // The historical legacy cap is keyed on the raw query token count; GEN-ACQ keeps that
            // key so M04.1b group collapsing does not silently change the pool policy.
            let legacy_groups = if acq.is_some() {
                raw_toks.len()
            } else {
                group_count
            };
            let legacy_limit = if self.cfg.exhaustive_pool {
                self.external_ids.len()
            } else if legacy_groups == 1 {
                top_k.saturating_mul(4).max(top_k).min(256).max(top_k)
            } else {
                top_k.saturating_mul(16).max(64).min(256).max(top_k)
            };
            scratch.pre_cap_candidates = scratch.pool_cands.len();
            let limit = explicit_pool_limit.unwrap_or(legacy_limit);
            scratch
                .pool_cands
                .sort_unstable_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
            if let Some(acq) = acq {
                let k1 = scratch.pool_cands.len();
                scratch.acq_counters.tier1_admitted = k1.min(limit) as u32;
                if let Some(t2) = acq.tier2 {
                    let k_target = limit.min(menu_depth_hint.max(t2.k_target_min));
                    let bound = t2.slot_cap.map_or(k_target, |cap| cap.min(k_target));
                    if k1 < bound {
                        self.tier2_backfill(
                            scratch,
                            group_count,
                            t2.theta_df,
                            t2.min_visible_coverage,
                            bound - k1,
                        );
                    }
                }
                scratch.pre_cap_candidates = scratch.pool_cands.len();
            }
            scratch.pool_cands.truncate(limit);
        }

        let (explicit_as_of, m061_sd, m062_sd) = self.parse_query_intent(query_text);
        let t_ref = explicit_as_of.unwrap_or(10_000_000);
        if self.cfg.m06_meta_mode != TemporalMode::Disabled {
            scratch.rev_max.fill(i64::MIN);
            for &(_, doc, _) in &scratch.pool_cands {
                let tm = &self.temporal_docs[doc as usize];
                let ok_iv = tm.valid_from.is_none_or(|vf| vf <= t_ref)
                    && tm.valid_to.is_none_or(|vt| t_ref < vt);
                if ok_iv {
                    if let (Some(rg), Some(vf)) = (tm.rev_group_id, tm.valid_from) {
                        if vf > scratch.rev_max[rg as usize] {
                            scratch.rev_max[rg as usize] = vf;
                        }
                    }
                }
            }
        }

        scratch.pool_scored.clear();
        #[cfg(feature = "s1_timers")]
        scratch.s1_mark(3);
        scratch.bound_audit = crate::competitive::BoundAudit::default();
        scratch.competitive_cert = crate::competitive::CompetitiveCertificate::default();
        let mult = match scratch.k_override {
            Some(k) => Ok(k),
            None => self.competitive_multiplier(),
        };
        match scratch.competitive_k {
            Some(k) => {
                self.competitive_scan::<S>(scratch, group_count, t_ref, m061_sd, m062_sd, k, mult)
            }
            None => {
                for ci in 0..scratch.pool_cands.len() {
                    #[cfg(feature = "s1_counters")]
                    {
                        scratch.s1w.structural_attempts += 1;
                    }
                    if let Some(final_sc) = self.structural_score_one::<S>(
                        scratch,
                        ci,
                        group_count,
                        t_ref,
                        m061_sd,
                        m062_sd,
                    ) {
                        let (cs, doc, _) = scratch.pool_cands[ci];
                        if scratch.audit_on {
                            match mult {
                                Ok(m) => {
                                    scratch.bound_audit.record(cs, final_sc, m * f64::from(cs))
                                }
                                Err(_) => scratch.bound_audit.unsupported += 1,
                            }
                        }
                        scratch.doc_final_scores[doc as usize] = final_sc;
                        scratch.pool_scored.push((final_sc, doc));
                    } else {
                        #[cfg(feature = "s1_counters")]
                        {
                            scratch.s1w.structural_excluded += 1;
                        }
                    }
                }
            }
        }

        #[cfg(feature = "s1_timers")]
        scratch.s1_mark(4);
        let tier_rank_key = acq.is_some()
            && !self
                .v3
                .is_some_and(|v| matches!(v.admission, V3Admission::Continuous { .. }));
        if !tier_rank_key && acq.is_some() {
            // GEN-V3 continuous arms: a single smooth ranking, tier kept as provenance only.
            scratch
                .pool_scored
                .sort_unstable_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
            if S::ENABLED {
                telemetry.record(TelemetryEvent::Acquisition(scratch.acq_counters));
            }
        } else if acq.is_some() {
            // Explicit RankKey = (TierPriority, S, TieBreak): Tier-1 strictly precedes Tier-2.
            let tiers = &scratch.doc_tier;
            scratch.pool_scored.sort_unstable_by(|a, b| {
                tiers[a.1 as usize]
                    .cmp(&tiers[b.1 as usize])
                    .then_with(|| b.0.total_cmp(&a.0))
                    .then_with(|| a.1.cmp(&b.1))
            });
            if S::ENABLED {
                telemetry.record(TelemetryEvent::Acquisition(scratch.acq_counters));
            }
        } else {
            scratch
                .pool_scored
                .sort_unstable_by(|a, b| b.0.total_cmp(&a.0).then_with(|| a.1.cmp(&b.1)));
        }

        #[cfg(feature = "s1_timers")]
        scratch.s1_mark(5);
        if self.v3.is_some() {
            self.v3_finish_scoring(scratch);
        }

        #[cfg(feature = "s1_timers")]
        scratch.s1_mark(6);
        flush_activity::<S>(scratch, telemetry);
        #[cfg(feature = "s1_timers")]
        scratch.s1_mark(7);

        if run_menu {
            self.select_menu_from_scored(group_count, top_k, scratch, out_ids, telemetry);
        }

        Ok(group_count)
    }

    fn select_menu_from_scored<S: TelemetrySink>(
        &self,
        group_count: usize,
        top_k: usize,
        scratch: &mut DenseScratch,
        out_ids: &mut Vec<u64>,
        telemetry: &mut S,
    ) {
        if let Some(lambda) = self.cfg.m01_menu_lambda {
            telemetry.record(TelemetryEvent::MechanismEvaluated(MechanismId::M01_3Menu));
            let eps = 1e-9_f64;
            let max_v2 = scratch
                .pool_scored
                .iter()
                .map(|x| x.0)
                .fold(0.0_f64, f64::max);
            scratch.menu_pool_max_g[..group_count].fill(0.0);
            for &(_, d) in &scratch.pool_scored {
                let base = d as usize * scratch.stride;
                for g in 0..group_count {
                    let v = scratch.winners_score[base + g];
                    if v > scratch.menu_pool_max_g[g] {
                        scratch.menu_pool_max_g[g] = v;
                    }
                }
            }
            let m_pool: f64 = scratch.menu_pool_max_g[..group_count]
                .iter()
                .map(|&x| f64::from(x))
                .sum();
            scratch.menu_cur_g[..group_count].fill(0.0);
            scratch.menu_remaining.clear();
            scratch
                .menu_remaining
                .extend_from_slice(&scratch.pool_scored);

            while out_ids.len() < top_k && !scratch.menu_remaining.is_empty() {
                let mut score_best_doc = u32::MAX;
                let mut score_best = f64::NEG_INFINITY;
                let mut best_i = 0;
                let mut best_obj = f64::NEG_INFINITY;
                let mut best_v2 = f64::NEG_INFINITY;
                let mut best_doc = u32::MAX;
                for (i, &(sc, doc)) in scratch.menu_remaining.iter().enumerate() {
                    if sc > score_best || (sc == score_best && doc < score_best_doc) {
                        score_best = sc;
                        score_best_doc = doc;
                    }
                    let base = doc as usize * scratch.stride;
                    let v2_norm = if max_v2 <= eps {
                        0.0
                    } else {
                        sc / (max_v2 + eps)
                    };
                    let marg = if m_pool <= eps {
                        0.0
                    } else {
                        let mut sum = 0.0_f64;
                        for g in 0..group_count {
                            sum += f64::from(
                                (scratch.winners_score[base + g] - scratch.menu_cur_g[g]).max(0.0),
                            );
                        }
                        sum / m_pool
                    };
                    let obj = (1.0 - lambda) * v2_norm + lambda * marg;
                    let cmp = obj
                        .total_cmp(&best_obj)
                        .then_with(|| sc.total_cmp(&best_v2))
                        .then_with(|| best_doc.cmp(&doc));
                    if cmp == Ordering::Greater {
                        best_i = i;
                        best_obj = obj;
                        best_v2 = sc;
                        best_doc = doc;
                    }
                }
                let (_, chosen) = scratch.menu_remaining.swap_remove(best_i);
                if score_best_doc != chosen {
                    telemetry.record(TelemetryEvent::MechanismTriggered(MechanismId::M01_3Menu));
                }
                let base = chosen as usize * scratch.stride;
                for g in 0..group_count {
                    let v = scratch.winners_score[base + g];
                    if v > scratch.menu_cur_g[g] {
                        scratch.menu_cur_g[g] = v;
                    }
                }
                out_ids.push(self.external_ids[chosen as usize]);
                scratch.out_internal_docs.push(chosen);
            }
            let changed = out_ids
                .iter()
                .zip(scratch.pool_scored.iter().take(top_k))
                .any(|(actual, (_, internal))| self.external_ids[*internal as usize] != *actual)
                || out_ids.len() != scratch.pool_scored.len().min(top_k);
            if changed {
                telemetry.record(TelemetryEvent::MechanismOrderChanged(
                    MechanismId::M01_3Menu,
                ));
            }
        } else {
            for &(_, d) in scratch.pool_scored.iter().take(top_k) {
                out_ids.push(self.external_ids[d as usize]);
                scratch.out_internal_docs.push(d);
            }
        }
    }

    pub fn extract_pool_evidence(
        &self,
        scratch: &DenseScratch,
        group_count: usize,
        scores_by_id: &mut HashMap<u64, f64>,
        group_strengths: &mut HashMap<u64, Vec<f32>>,
        pool_ids: &mut Vec<u64>,
    ) {
        scores_by_id.clear();
        group_strengths.clear();
        pool_ids.clear();
        let gcount = group_count.min(MAX_GROUPS);
        pool_ids.reserve(scratch.pool_scored.len());
        for &(sc, doc) in &scratch.pool_scored {
            let ext = self.external_ids[doc as usize];
            pool_ids.push(ext);
            scores_by_id.insert(ext, sc);
            let base = doc as usize * scratch.stride;
            group_strengths.insert(ext, scratch.winners_score[base..base + gcount].to_vec());
        }
    }

    /// `DeadExtractionElim`: extracts ONLY `scratch.out_internal_docs` (`<= 24` items), not full pool.
    pub fn extract_menu_evidence(
        &self,
        scratch: &DenseScratch,
        group_count: usize,
        scores_by_id: &mut HashMap<u64, f64>,
        group_strengths: &mut HashMap<u64, Vec<f32>>,
    ) {
        scores_by_id.clear();
        group_strengths.clear();
        let gcount = group_count.min(MAX_GROUPS);
        for &doc in &scratch.out_internal_docs {
            let di = doc as usize;
            let ext = self.external_ids[di];
            scores_by_id.insert(ext, scratch.doc_final_scores[di]);
            let base = di * scratch.stride;
            group_strengths.insert(ext, scratch.winners_score[base..base + gcount].to_vec());
        }
    }

    /// Zero-allocation Direct Packing over resident `DenseScratch` arrays (`EXP-3A` target intervention).
    /// Bit-for-bit equivalent to `pack_cost_normalized_density` / `pack_greedy`.
    #[allow(clippy::too_many_arguments)]
    pub fn pack_direct_into(
        &self,
        scratch: &mut DenseScratch,
        group_count: usize,
        alts: &[Vec<SpanWitness>],
        foils: &[SemanticFoil],
        item_budget: usize,
        byte_budget: usize,
        token_budget: Option<usize>,
        out_packed: &mut Vec<u64>,
    ) -> DirectPackSummary {
        out_packed.clear();
        scratch.pack_sel_docs.clear();
        scratch.pack_att_docs.clear();
        let mut rem_bytes = byte_budget;
        let mut rem_tokens = token_budget.unwrap_or(usize::MAX);
        let mut used_tokens = 0_usize;

        if let (Some(alpha), Some(beta)) = (self.cfg.m01_pack_alpha, self.cfg.m01_pack_beta) {
            let eps = 1e-9_f64;
            let mut max_score = 0.0_f64;
            for &doc in &scratch.out_internal_docs {
                let sc = scratch.doc_final_scores[doc as usize];
                if sc > max_score {
                    max_score = sc;
                }
            }
            let n_groups = if scratch.out_internal_docs.is_empty() {
                0
            } else {
                group_count.min(MAX_GROUPS)
            };
            scratch.pack_menu_max_g[..n_groups].fill(0.0);
            for &doc in &scratch.out_internal_docs {
                let base = doc as usize * scratch.stride;
                for g in 0..n_groups {
                    let v = scratch.winners_score[base + g];
                    if v > scratch.pack_menu_max_g[g] {
                        scratch.pack_menu_max_g[g] = v;
                    }
                }
            }
            let m_menu: f64 = scratch.pack_menu_max_g[..n_groups]
                .iter()
                .map(|&x| f64::from(x))
                .sum();
            scratch.pack_cur_g[..n_groups].fill(0.0);
            scratch.pack_rem_docs.clear();
            scratch
                .pack_rem_docs
                .extend_from_slice(&scratch.out_internal_docs);

            let tok_denom = token_budget.unwrap_or(1500).max(1) as f64;
            let byte_denom = byte_budget.max(1) as f64;

            while scratch.pack_sel_docs.len() < item_budget && !scratch.pack_rem_docs.is_empty() {
                let mut best_pos = None;
                let mut best_obj = f64::NEG_INFINITY;
                let mut best_v2 = f64::NEG_INFINITY;
                let mut best_ext = u64::MAX;

                for (idx, &doc) in scratch.pack_rem_docs.iter().enumerate() {
                    let di = doc as usize;
                    let tb = self.doc_text_bytes[di];
                    let pt = self.doc_tok_counts[di];
                    if tb > rem_bytes || pt > rem_tokens {
                        continue;
                    }
                    let marg = if m_menu <= eps {
                        0.0
                    } else {
                        let base = di * scratch.stride;
                        let mut gain = 0.0_f64;
                        for g in 0..n_groups {
                            gain += f64::from(
                                (scratch.winners_score[base + g] - scratch.pack_cur_g[g]).max(0.0),
                            );
                        }
                        gain / m_menu
                    };
                    let sc = scratch.doc_final_scores[di];
                    let rel_norm = if max_score <= eps {
                        0.0
                    } else {
                        sc / (max_score + eps)
                    };
                    let cost_norm =
                        ((pt as f64 / tok_denom) + beta * (tb as f64 / byte_denom)).max(1e-4);
                    let obj = (marg + alpha * rel_norm) / cost_norm;
                    let ext_id = self.external_ids[di];
                    let cmp = obj
                        .total_cmp(&best_obj)
                        .then_with(|| sc.total_cmp(&best_v2))
                        .then_with(|| best_ext.cmp(&ext_id));
                    if best_pos.is_none() || cmp == Ordering::Greater {
                        best_pos = Some(idx);
                        best_obj = obj;
                        best_v2 = sc;
                        best_ext = ext_id;
                    }
                }
                let Some(pos) = best_pos else {
                    break;
                };
                let chosen = scratch.pack_rem_docs.remove(pos);
                let ci = chosen as usize;
                rem_bytes -= self.doc_text_bytes[ci];
                if token_budget.is_some() {
                    rem_tokens -= self.doc_tok_counts[ci];
                }
                used_tokens += self.doc_tok_counts[ci];
                scratch.pack_sel_docs.push(chosen);
                let base = ci * scratch.stride;
                for g in 0..n_groups {
                    let v = scratch.winners_score[base + g];
                    if v > scratch.pack_cur_g[g] {
                        scratch.pack_cur_g[g] = v;
                    }
                }
            }
        } else {
            for &doc in &scratch.out_internal_docs {
                let di = doc as usize;
                let tb = self.doc_text_bytes[di];
                let pt = self.doc_tok_counts[di];
                if tb <= rem_bytes && pt <= rem_tokens {
                    rem_bytes -= tb;
                    if token_budget.is_some() {
                        rem_tokens -= pt;
                    }
                    used_tokens += pt;
                    scratch.pack_sel_docs.push(doc);
                    if scratch.pack_sel_docs.len() == item_budget {
                        break;
                    }
                }
            }
        }

        for i in 0..scratch.pack_sel_docs.len() {
            let doc = scratch.pack_sel_docs[i];
            let di = doc as usize;
            out_packed.push(self.external_ids[di]);
            let cost = self.doc_att_bytes[di];
            if cost > 0 && cost <= rem_bytes {
                rem_bytes -= cost;
                scratch.pack_att_docs.push(doc);
            }
        }

        let complete = alts.iter().any(|alt| {
            !alt.is_empty()
                && alt.iter().all(|w| {
                    out_packed.contains(&w.passage_id)
                        && (!w.requires_attachment
                            || scratch
                                .pack_att_docs
                                .iter()
                                .any(|&d| self.external_ids[d as usize] == w.passage_id))
                })
        });
        let n_foils_packed = out_packed
            .iter()
            .filter(|&&id| foils.iter().any(|f| f.passage_id == id))
            .count();
        let n_stale_packed = scratch
            .pack_sel_docs
            .iter()
            .filter(|&&d| {
                let ext = self.external_ids[d as usize];
                self.doc_is_stale[d as usize]
                    || foils
                        .iter()
                        .any(|f| f.passage_id == ext && f.stale_revision)
            })
            .count();

        DirectPackSummary {
            used_bytes: byte_budget - rem_bytes,
            used_tokens,
            complete,
            n_foils_packed,
            n_stale_packed,
            stale_evidence_excluded: n_stale_packed == 0,
        }
    }

    /// GEN-V3 Law I/II: build the common eligible inventory (v02 Tier-1 eligibility OR v02 Tier-2
    /// eligibility, with Tier-2 rarity applied only to below-floor candidates), rank it by the
    /// arm's admission law, then apply acquisition capacity `K_A` and structural depth `K_R`
    /// before positional coherence runs.
    #[allow(clippy::too_many_arguments)]
    fn v3_build_pool(
        &self,
        v3: &V3Config,
        scratch: &mut DenseScratch,
        group_count: usize,
        top_k: usize,
        explicit_pool_limit: Option<usize>,
        raw_token_count: usize,
    ) {
        let t2 = v3.acq.tier2.expect("validated");
        let floor = self.cfg.coverage_floor;
        let cf = |cov: f32| {
            if (self.cfg.coverage_exponent - 2.0).abs() < 1e-6 {
                cov * cov
            } else {
                cov.powf(self.cfg.coverage_exponent)
            }
        };
        #[cfg(feature = "s1c_timers")]
        scratch.s1c_mark(0);
        scratch.pool_cands.clear();
        scratch.elig_cands.clear();
        let (mut e1, mut e2) = (0_u32, 0_u32);
        for ti in 0..scratch.touched.len() {
            let doc = scratch.touched[ti];
            let di = doc as usize;
            let cov = scratch.cov_weight[di].min(1.0);
            #[cfg(feature = "s1c_counters")]
            {
                scratch.s1c.elig_touched += 1;
            }
            // Same tier decision as the S1b expression, split into explicit steps (equivalence
            // checked by the S1c parity digests): cov >= floor -> tier 0; otherwise tier 1 requires
            // cov > 0, min-df within theta, and visible coverage at or above the floor.
            let tier = if cov >= floor {
                0_u8
            } else {
                #[cfg(feature = "s1c_counters")]
                {
                    scratch.s1c.elig_below_floor += 1;
                }
                if !(cov > 0.0) {
                    #[cfg(feature = "s1c_counters")]
                    {
                        scratch.s1c.elig_zero_coverage += 1;
                    }
                    continue;
                }
                #[cfg(feature = "s1c_counters")]
                {
                    let base = di * scratch.stride;
                    let nonnone = (0..group_count)
                        .filter(|&g| !matches!(scratch.kind_at(base + g, g), WinnerKind::None))
                        .count() as u64;
                    scratch.s1c.elig_mindf_calls += 1;
                    scratch.s1c.elig_mindf_slots_examined += group_count as u64;
                    scratch.s1c.elig_mindf_nonnone_slots += nonnone;
                }
                if !(self.min_df_ratio(scratch, di, group_count) <= t2.theta_df) {
                    #[cfg(feature = "s1c_counters")]
                    {
                        scratch.s1c.elig_reject_mindf += 1;
                    }
                    continue;
                }
                if !t2
                    .min_visible_coverage
                    .is_none_or(|m| scratch.cov_visible[di].min(1.0) >= m)
                {
                    #[cfg(feature = "s1c_counters")]
                    {
                        scratch.s1c.elig_reject_visible += 1;
                    }
                    continue;
                }
                1_u8
            };
            let mut lex = scratch.lexical[di];
            let mut cov_s = cov;
            match v3.entropy {
                Some(EntropyArm::PciCoverage) => {
                    cov_s = self.entropy_pci_coverage(scratch, di, group_count);
                }
                Some(EntropyArm::PciLexical) => {
                    lex = self.entropy_pci_lexical(scratch, di, group_count);
                    scratch.ent_lex[di] = lex;
                }
                _ => {}
            }
            let score = match v3.admission {
                V3Admission::Tiered => lex * cf(cov_s),
                V3Admission::Continuous { gamma } => lex * continuous_factor(gamma, cov_s),
            };
            scratch.doc_tier[di] = tier;
            if tier == 0 {
                e1 += 1;
            } else {
                e2 += 1;
            }
            scratch.elig_cands.push((score, doc, cov));
        }
        #[cfg(feature = "s1c_timers")]
        scratch.s1c_mark(1);
        // O-SEL-1: exact acquisition selection. `elig_cands` keeps every eligible tuple. Only the
        // admitted prefix P = min(E, K_A) is ordered, under the historical total order, and copied
        // into `pool_cands`. The unadmitted suffix is never ordered on the retrieval path; the full
        // inventory is materialized only by `v3_inventory_into` (see `osel.rs`).
        let legacy_limit = if self.cfg.exhaustive_pool {
            self.external_ids.len()
        } else if raw_token_count == 1 {
            top_k.saturating_mul(4).max(top_k).min(256).max(top_k)
        } else {
            top_k.saturating_mul(16).max(64).min(256).max(top_k)
        };
        let k_a = explicit_pool_limit.unwrap_or(legacy_limit);
        let eligible = scratch.elig_cands.len();
        scratch.pre_cap_candidates = eligible;
        #[cfg(not(feature = "osel_counters"))]
        let admitted = {
            let tiers = &scratch.doc_tier;
            match v3.admission {
                V3Admission::Tiered => {
                    osel::select_exact_prefix(&mut scratch.elig_cands, k_a, |a, b| {
                        osel::tiered_cmp(tiers, a, b)
                    })
                }
                V3Admission::Continuous { .. } => {
                    osel::select_exact_prefix(&mut scratch.elig_cands, k_a, osel::continuous_cmp)
                }
            }
        };
        #[cfg(feature = "osel_counters")]
        let admitted = {
            let tiers = &scratch.doc_tier;
            let mut n_cmp: u64 = 0;
            let p = match v3.admission {
                V3Admission::Tiered => {
                    osel::select_exact_prefix(&mut scratch.elig_cands, k_a, |a, b| {
                        n_cmp += 1;
                        osel::tiered_cmp(tiers, a, b)
                    })
                }
                V3Admission::Continuous { .. } => {
                    osel::select_exact_prefix(&mut scratch.elig_cands, k_a, |a, b| {
                        n_cmp += 1;
                        osel::continuous_cmp(a, b)
                    })
                }
            };
            scratch.osel.comparisons += n_cmp;
            scratch.osel.eligible_len = eligible as u64;
            scratch.osel.admitted_len = p as u64;
            p
        };
        #[cfg(feature = "s1c_timers")]
        scratch.s1c_mark(2);
        // Pre-ranks for the admitted prefix only. The prefix is sorted under a total order, so an
        // index in the prefix equals the index in the full historical order.
        for (i, &(_, doc, _)) in scratch.elig_cands[..admitted].iter().enumerate() {
            scratch.doc_prerank[doc as usize] = i.min(u16::MAX as usize) as u16;
        }
        #[cfg(feature = "s1c_timers")]
        scratch.s1c_mark(3);
        scratch.pool_cands.clear();
        scratch
            .pool_cands
            .extend_from_slice(&scratch.elig_cands[..admitted]);
        scratch.pool_cands.truncate(v3.structural_depth);
        let scored = scratch.pool_cands.len();
        #[cfg(feature = "s1c_timers")]
        scratch.s1c_mark(4);
        #[cfg(feature = "s1c_counters")]
        {
            scratch.s1c.elig_tier1 = e1 as u64;
            scratch.s1c.elig_tier2 = e2 as u64;
            scratch.s1c.elig_eligible_pre_cap = eligible as u64;
            scratch.s1c.elig_acquired_post_cap = admitted as u64;
            scratch.s1c.elig_scored_post_depth = scored as u64;
        }
        scratch.acq_counters.tier1_admitted = e1;
        scratch.acq_counters.tier2_backfilled = e2;
        let d = &mut scratch.v3_diag;
        d.touched = scratch.touched.len() as u32;
        d.eligible = eligible as u32;
        d.eligible_tier1 = e1;
        d.eligible_tier2 = e2;
        d.admitted = admitted as u32;
        d.structurally_scored = scored as u32;
        d.truncated_by_ka = (eligible - admitted) as u32;
        d.truncated_by_kr = (admitted - scored) as u32;
    }

    /// GEN-V3: ordering changes introduced by structural scoring and bounded-score checks. The
    /// raw ratio is inspected before any clamping; a violation is counted, never saturated.
    fn v3_finish_scoring(&self, scratch: &mut DenseScratch) {
        let n = scratch.pool_scored.len();
        let mut changes = 0_u32;
        let mut inversions = 0_u32;
        for j in 0..n {
            let pj = scratch.doc_prerank[scratch.pool_scored[j].1 as usize];
            if pj as usize != j {
                changes += 1;
            }
            for k in (j + 1)..n {
                if scratch.doc_prerank[scratch.pool_scored[k].1 as usize] < pj {
                    inversions += 1;
                }
            }
        }
        let (b_lex, b_full) = (scratch.v3_diag.lexical_bound, scratch.v3_diag.score_bound);
        let mut lex_max = 0.0_f64;
        let mut lo = f64::INFINITY;
        let mut hi = 0.0_f64;
        let mut violations = 0_u32;
        let e2 = matches!(
            self.v3.and_then(|v| v.entropy),
            Some(EntropyArm::PciLexical)
        );
        for &(final_sc, doc) in &scratch.pool_scored {
            let lex = f64::from(if e2 {
                scratch.ent_lex[doc as usize]
            } else {
                scratch.lexical[doc as usize]
            });
            let lr = if b_lex > 0.0 { lex / b_lex } else { f64::NAN };
            let sr = if b_full > 0.0 {
                final_sc / b_full
            } else {
                f64::NAN
            };
            if !lr.is_finite()
                || !sr.is_finite()
                || lr < 0.0
                || sr < 0.0
                || lr > 1.0 + BOUND_TOLERANCE
                || sr > 1.0 + BOUND_TOLERANCE
            {
                violations += 1;
            }
            if lr.is_finite() {
                lex_max = lex_max.max(lr);
            }
            if sr.is_finite() {
                lo = lo.min(sr);
                hi = hi.max(sr);
            }
        }
        let d = &mut scratch.v3_diag;
        d.pool = n as u32;
        d.rank_changes = changes;
        d.inversion_pairs = inversions;
        d.lexical_ratio_max = lex_max;
        d.score_hat_min = if n == 0 { 0.0 } else { lo };
        d.score_hat_max = hi;
        d.bound_violations = violations;
    }

    /// Bounded score `S_hat = S_final / S_max(q)`; zero for an empty or zero-bound query.
    #[inline]
    fn v3_score_hat(&self, scratch: &DenseScratch, di: usize) -> f64 {
        let b = scratch.v3_smax;
        if b > 0.0 && b.is_finite() {
            scratch.doc_final_scores[di] / b
        } else {
            0.0
        }
    }

    fn v3_set_coverage(&self, scratch: &DenseScratch, docs: &[u32]) -> f64 {
        let gc = scratch.v3_group_count;
        let mut cur = [0.0_f32; MAX_GROUPS];
        for &d in docs {
            let base = d as usize * scratch.stride;
            for g in 0..gc {
                let kind = scratch.kind_at(base + g, g);
                if !matches!(kind, WinnerKind::None) {
                    cur[g] = cur[g].max(scratch.qual_at(base + g, g));
                }
            }
        }
        weighted_coverage(&scratch.v3_wg[..gc], &cur[..gc])
    }

    fn v3_group_mask(&self, scratch: &DenseScratch, di: usize) -> (u64, [f32; MAX_GROUPS]) {
        let gc = scratch.v3_group_count;
        let base = di * scratch.stride;
        let mut mask = 0_u64;
        let mut q = [0.0_f32; MAX_GROUPS];
        for g in 0..gc {
            if !matches!(scratch.kind_at(base + g, g), WinnerKind::None) {
                mask |= 1 << g;
                q[g] = scratch.qual_at(base + g, g);
            }
        }
        (mask, q)
    }

    /// GEN-V3 Law III delivery over the M01.3 menu already in `scratch.out_internal_docs`,
    /// followed by the unchanged physical packer. `Original` is exactly `pack_direct_into`.
    #[allow(clippy::too_many_arguments)]
    pub fn v3_deliver_into(
        &self,
        scratch: &mut DenseScratch,
        group_count: usize,
        alts: &[Vec<SpanWitness>],
        foils: &[SemanticFoil],
        item_budget: usize,
        byte_budget: usize,
        token_budget: Option<usize>,
        out_packed: &mut Vec<u64>,
    ) -> DirectPackSummary {
        let v3 = self.v3.expect("V3 delivery requires a V3 index");
        let menu_len = scratch.out_internal_docs.len();
        scratch.v3_diag.menu = menu_len as u32;
        scratch.v3_diag.coverage_menu = {
            let menu = std::mem::take(&mut scratch.out_internal_docs);
            let c = self.v3_set_coverage(scratch, &menu);
            scratch.out_internal_docs = menu;
            c
        };
        scratch.v3_sel.clear();
        scratch.v3_nsteps = 0;
        scratch.v3_byte_budget = byte_budget;
        scratch.v3_token_budget = token_budget;
        let gc = scratch.v3_group_count;
        match v3.delivery {
            V3Delivery::Original => {
                scratch.v3_diag.stop_reason = StopReason::NotAdaptive;
                scratch.v3_sel.extend_from_slice(&scratch.out_internal_docs);
            }
            V3Delivery::Ratio {
                first_min,
                ratio_min,
            } => {
                let reason = if menu_len == 0 {
                    StopReason::EmptyMenu
                } else {
                    let s1 = self.v3_score_hat(scratch, scratch.out_internal_docs[0] as usize);
                    if !(s1.is_finite() && s1 > 0.0) {
                        StopReason::InvalidDenominator
                    } else if s1 < first_min {
                        StopReason::FirstBelowFloor
                    } else {
                        let mut reason = StopReason::MenuExhausted;
                        for i in 0..menu_len {
                            let d = scratch.out_internal_docs[i];
                            let si = self.v3_score_hat(scratch, d as usize);
                            if i > 0 && si / s1 < ratio_min {
                                reason = StopReason::RatioCut;
                                break;
                            }
                            if scratch.v3_sel.len() >= item_budget.min(MAX_SELECTED) {
                                reason = StopReason::ItemLimit;
                                break;
                            }
                            scratch.v3_sel.push(d);
                        }
                        reason
                    }
                };
                scratch.v3_diag.stop_reason = reason;
            }
            V3Delivery::MarginalUtility(p) => {
                let mut cur = [0.0_f32; MAX_GROUPS];
                let mut sel_masks = [0_u64; MAX_SELECTED];
                let mut taken = [false; MAX_SELECTED];
                let mut rem_bytes = byte_budget;
                let mut rem_tokens = token_budget.unwrap_or(usize::MAX);
                let mut evals = 0_u32;
                let mut infeasible = 0_u32;
                let (mut red_sum, mut cost_sum, mut last) = (0.0_f64, 0.0_f64, 0.0_f64);
                let limit = item_budget.min(MAX_SELECTED).min(menu_len);
                let reason = loop {
                    if menu_len == 0 {
                        break StopReason::EmptyMenu;
                    }
                    if scratch.v3_sel.len() >= item_budget.min(MAX_SELECTED) {
                        break StopReason::ItemLimit;
                    }
                    let mut best: Option<(usize, f64, f64, f64, f64)> = None;
                    let mut any_feasible = false;
                    for (i, &d) in scratch
                        .out_internal_docs
                        .iter()
                        .enumerate()
                        .take(MAX_SELECTED)
                    {
                        if taken[i] {
                            continue;
                        }
                        let di = d as usize;
                        let need = self.doc_text_bytes[di] + self.doc_att_bytes[di];
                        let toks = self.doc_tok_counts[di];
                        if need > rem_bytes || toks > rem_tokens {
                            infeasible += 1;
                            continue;
                        }
                        any_feasible = true;
                        evals += 1;
                        let (mask, q) = self.v3_group_mask(scratch, di);
                        let s_hat = self.v3_score_hat(scratch, di);
                        let d_f = marginal_coverage(&scratch.v3_wg[..gc], &cur[..gc], &q[..gc]);
                        let mut r = 0.0_f64;
                        for &m in &sel_masks[..scratch.v3_sel.len()] {
                            r = r.max(weighted_jaccard(&scratch.v3_wg[..gc], mask, m));
                        }
                        let cost = normalized_cost(need, byte_budget, toks, token_budget);
                        let u = marginal_utility(&p, s_hat, d_f, r, cost);
                        let better = match best {
                            None => true,
                            Some((bi, bu, bs, _, _)) => {
                                u.total_cmp(&bu)
                                    .then_with(|| s_hat.total_cmp(&bs))
                                    .then_with(|| {
                                        self.external_ids[scratch.out_internal_docs[bi] as usize]
                                            .cmp(&self.external_ids[di])
                                    })
                                    == Ordering::Greater
                            }
                        };
                        if better {
                            best = Some((i, u, s_hat, r, cost));
                        }
                    }
                    let Some((i, u, _, r, cost)) = best else {
                        break if any_feasible || scratch.v3_sel.len() < limit {
                            StopReason::BudgetInfeasible
                        } else {
                            StopReason::MenuExhausted
                        };
                    };
                    last = u;
                    if u < p.tau_stop {
                        break StopReason::Threshold;
                    }
                    let d = scratch.out_internal_docs[i];
                    let di = d as usize;
                    taken[i] = true;
                    let (mask, q) = self.v3_group_mask(scratch, di);
                    for g in 0..gc {
                        cur[g] = cur[g].max(q[g]);
                    }
                    sel_masks[scratch.v3_sel.len()] = mask;
                    scratch.v3_sel.push(d);
                    rem_bytes -= self.doc_text_bytes[di] + self.doc_att_bytes[di];
                    if token_budget.is_some() {
                        rem_tokens -= self.doc_tok_counts[di];
                    }
                    red_sum += r;
                    cost_sum += cost;
                    if scratch.v3_sel.len() == menu_len {
                        break StopReason::MenuExhausted;
                    }
                };
                let dg = &mut scratch.v3_diag;
                dg.stop_reason = reason;
                dg.utility_evaluations = evals;
                dg.infeasible_skips = infeasible;
                dg.redundancy_sum = red_sum;
                dg.cost_sum = cost_sum;
                dg.last_utility = last;
            }
            V3Delivery::WitnessUtility {
                params: p,
                relevance,
                redundancy,
            } => {
                // Flight 03: identical greedy loop to `MarginalUtility`, with a selectable
                // relevance term and a switchable redundancy penalty, plus recorded state.
                let denom = match relevance {
                    RelevanceMode::Bounded => 1.0,
                    RelevanceMode::Relative => {
                        let mut m = 0.0_f64;
                        for &d in &scratch.out_internal_docs {
                            let s = scratch.doc_final_scores[d as usize];
                            if s.is_finite() && s > m {
                                m = s;
                            }
                        }
                        m
                    }
                };
                scratch.v3_rel_denom = denom;
                let rel_of = |scratch: &DenseScratch, di: usize| -> f64 {
                    match relevance {
                        RelevanceMode::Bounded => self.v3_score_hat(scratch, di),
                        RelevanceMode::Relative => {
                            let s = scratch.doc_final_scores[di];
                            if denom > 0.0 && s.is_finite() {
                                s / denom
                            } else {
                                0.0
                            }
                        }
                    }
                };
                let mut cur = [0.0_f32; MAX_GROUPS];
                let mut sel_masks = [0_u64; MAX_SELECTED];
                let mut taken = [false; MAX_SELECTED];
                let mut rem_bytes = byte_budget;
                let mut rem_tokens = token_budget.unwrap_or(usize::MAX);
                let mut evals = 0_u32;
                let mut infeasible = 0_u32;
                let (mut red_sum, mut cost_sum, mut last) = (0.0_f64, 0.0_f64, 0.0_f64);
                let limit = item_budget.min(MAX_SELECTED).min(menu_len);
                scratch.v3_nsteps = 0;
                let mut item_limit_hit = false;
                let reason = loop {
                    if menu_len == 0 {
                        break StopReason::EmptyMenu;
                    }
                    if matches!(relevance, RelevanceMode::Relative)
                        && !(denom > 0.0 && denom.is_finite())
                    {
                        break StopReason::InvalidDenominator;
                    }
                    if scratch.v3_sel.len() >= item_budget.min(MAX_SELECTED) {
                        item_limit_hit = true;
                        break StopReason::ItemLimit;
                    }
                    let mut best: Option<(usize, f64, f64, f64, f64, f64)> = None;
                    let mut any_feasible = false;
                    for (i, &d) in scratch
                        .out_internal_docs
                        .iter()
                        .enumerate()
                        .take(MAX_SELECTED)
                    {
                        if taken[i] {
                            continue;
                        }
                        let di = d as usize;
                        let need = self.doc_text_bytes[di] + self.doc_att_bytes[di];
                        let toks = self.doc_tok_counts[di];
                        if need > rem_bytes || toks > rem_tokens {
                            infeasible += 1;
                            continue;
                        }
                        any_feasible = true;
                        evals += 1;
                        let (mask, q) = self.v3_group_mask(scratch, di);
                        let rel = rel_of(scratch, di);
                        let d_f = marginal_coverage(&scratch.v3_wg[..gc], &cur[..gc], &q[..gc]);
                        let mut r = 0.0_f64;
                        if redundancy {
                            for &m in &sel_masks[..scratch.v3_sel.len()] {
                                r = r.max(weighted_jaccard(&scratch.v3_wg[..gc], mask, m));
                            }
                        }
                        let cost = normalized_cost(need, byte_budget, toks, token_budget);
                        let u = marginal_utility(&p, rel, d_f, r, cost);
                        let better = match best {
                            None => true,
                            Some((bi, bu, bs, _, _, _)) => {
                                u.total_cmp(&bu)
                                    .then_with(|| rel.total_cmp(&bs))
                                    .then_with(|| {
                                        self.external_ids[scratch.out_internal_docs[bi] as usize]
                                            .cmp(&self.external_ids[di])
                                    })
                                    == Ordering::Greater
                            }
                        };
                        if better {
                            best = Some((i, u, rel, r, cost, d_f));
                        }
                    }
                    let Some((i, u, rel, r, cost, d_f)) = best else {
                        break if any_feasible || scratch.v3_sel.len() < limit {
                            StopReason::BudgetInfeasible
                        } else {
                            StopReason::MenuExhausted
                        };
                    };
                    last = u;
                    if u < p.tau_stop {
                        break StopReason::Threshold;
                    }
                    let d = scratch.out_internal_docs[i];
                    let di = d as usize;
                    taken[i] = true;
                    let (mask, q) = self.v3_group_mask(scratch, di);
                    for g in 0..gc {
                        cur[g] = cur[g].max(q[g]);
                    }
                    sel_masks[scratch.v3_sel.len()] = mask;
                    if scratch.v3_nsteps < MAX_SELECTED {
                        scratch.v3_steps[scratch.v3_nsteps] = SelectionStep {
                            ext_id: self.external_ids[di],
                            relevance: rel,
                            bounded_score: self.v3_score_hat(scratch, di),
                            delta_f: d_f,
                            redundancy: r,
                            cost,
                            utility: u,
                        };
                        scratch.v3_nsteps += 1;
                    }
                    scratch.v3_sel.push(d);
                    rem_bytes -= self.doc_text_bytes[di] + self.doc_att_bytes[di];
                    if token_budget.is_some() {
                        rem_tokens -= self.doc_tok_counts[di];
                    }
                    red_sum += r;
                    cost_sum += cost;
                    if scratch.v3_sel.len() == menu_len {
                        break StopReason::MenuExhausted;
                    }
                };
                scratch.v3_final_cur = cur;
                scratch.v3_final_masks = sel_masks;
                scratch.v3_rem_bytes = rem_bytes;
                scratch.v3_rem_tokens = rem_tokens;
                scratch.v3_item_limit_hit = item_limit_hit;
                let dg = &mut scratch.v3_diag;
                dg.stop_reason = reason;
                dg.utility_evaluations = evals;
                dg.infeasible_skips = infeasible;
                dg.redundancy_sum = red_sum;
                dg.cost_sum = cost_sum;
                dg.last_utility = last;
            }
        }
        let selected = scratch.v3_sel.len();
        scratch.v3_diag.selected = selected as u32;
        scratch.v3_diag.coverage_selected = {
            let sel = std::mem::take(&mut scratch.v3_sel);
            let c = self.v3_set_coverage(scratch, &sel);
            scratch.v3_sel = sel;
            c
        };
        // Physical delivery: the unchanged packer over the selected set (menu restored after).
        std::mem::swap(&mut scratch.out_internal_docs, &mut scratch.v3_sel);
        let summary = self.pack_direct_into(
            scratch,
            group_count,
            alts,
            foils,
            item_budget,
            byte_budget,
            token_budget,
            out_packed,
        );
        std::mem::swap(&mut scratch.out_internal_docs, &mut scratch.v3_sel);
        let delivered = out_packed.len();
        scratch.v3_diag.delivered = delivered as u32;
        scratch.v3_diag.selected_undelivered = selected.saturating_sub(delivered) as u32;
        scratch.v3_diag.coverage_delivered = {
            let mut cur = [0.0_f32; MAX_GROUPS];
            for &ext in out_packed.iter() {
                if let Ok(di) = self.external_ids.binary_search(&ext) {
                    let base = di * scratch.stride;
                    for g in 0..gc {
                        if !matches!(scratch.kind_at(base + g, g), WinnerKind::None) {
                            cur[g] = cur[g].max(scratch.qual_at(base + g, g));
                        }
                    }
                }
            }
            weighted_coverage(&scratch.v3_wg[..gc], &cur[..gc])
        };
        summary
    }

    /// Flight 03: recorded selection steps of the last witness-utility delivery.
    pub fn v3_steps<'a>(&self, scratch: &'a DenseScratch) -> &'a [SelectionStep] {
        &scratch.v3_steps[..scratch.v3_nsteps]
    }

    /// Flight 03: utility components of `ext` against the FINAL selected set of the last
    /// witness-utility delivery, with a deterministic miss classification. `delivered` is the
    /// packer's output. Returns `None` for other delivery policies.
    pub fn v3_explain(
        &self,
        scratch: &DenseScratch,
        ext: u64,
        delivered: &[u64],
    ) -> Option<UtilityBreakdown> {
        let (p, relevance, redundancy) = match self.v3?.delivery {
            V3Delivery::WitnessUtility {
                params,
                relevance,
                redundancy,
            } => (params, relevance, redundancy),
            _ => return None,
        };
        let mut b = UtilityBreakdown {
            ext_id: ext,
            delivered: delivered.contains(&ext),
            ..UtilityBreakdown::default()
        };
        let Ok(di) = self.external_ids.binary_search(&ext) else {
            b.reason = MissReason::AbsentFromMenu;
            return Some(b);
        };
        b.in_menu = scratch.out_internal_docs.iter().any(|&d| d as usize == di);
        b.selected = scratch.v3_sel.iter().any(|&d| d as usize == di);
        if b.delivered {
            b.reason = MissReason::Delivered;
            return Some(b);
        }
        if !b.in_menu {
            b.reason = MissReason::AbsentFromMenu;
            return Some(b);
        }
        if b.selected {
            b.reason = MissReason::PhysicalPackingLoss;
            return Some(b);
        }
        let gc = scratch.v3_group_count;
        let denom = scratch.v3_rel_denom;
        if matches!(relevance, RelevanceMode::Relative) && !(denom > 0.0 && denom.is_finite()) {
            b.reason = MissReason::NoValidRelevanceDenominator;
            return Some(b);
        }
        let need = self.doc_text_bytes[di] + self.doc_att_bytes[di];
        let toks = self.doc_tok_counts[di];
        b.feasible = need <= scratch.v3_rem_bytes && toks <= scratch.v3_rem_tokens;
        let (mask, q) = self.v3_group_mask(scratch, di);
        b.bounded_score = self.v3_score_hat(scratch, di);
        b.relevance = match relevance {
            RelevanceMode::Bounded => b.bounded_score,
            RelevanceMode::Relative => scratch.doc_final_scores[di] / denom,
        };
        b.delta_f = marginal_coverage(&scratch.v3_wg[..gc], &scratch.v3_final_cur[..gc], &q[..gc]);
        if redundancy {
            for &m in &scratch.v3_final_masks[..scratch.v3_sel.len()] {
                b.redundancy = b
                    .redundancy
                    .max(weighted_jaccard(&scratch.v3_wg[..gc], mask, m));
            }
        }
        b.cost = normalized_cost(need, scratch.v3_byte_budget, toks, scratch.v3_token_budget);
        b.utility = marginal_utility(&p, b.relevance, b.delta_f, b.redundancy, b.cost);
        b.reason = classify_unselected(
            &p,
            b.feasible,
            scratch.v3_item_limit_hit,
            b.relevance,
            b.delta_f,
            b.redundancy,
            b.utility,
        );
        Some(b)
    }

    // =========================================================================
    // GEN-V3-ENTROPY-00 (Flight 04): index-time distributional statistics
    // =========================================================================

    /// Computes PCI (rate, raw-count, parent-normalized-TF) and the historical ResoRank entropy
    /// for every term of every posting channel. Occurrences are counted as DISTINCT physical
    /// `(field, position)` pairs per term and document, so repeated representations of one
    /// occurrence inside a channel never add mass; channels are never pooled together.
    #[cfg(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2"))]
    fn compute_entropy_index(&self) -> EntropyIndex {
        panic!("GEN-V3-ENTROPY PCI channel is not implemented for the IDX positional layouts (out of scope for IDX-COLD-01)");
    }

    #[cfg(not(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2")))]
    fn compute_entropy_index(&self) -> EntropyIndex {
        let started = std::time::Instant::now();
        let n = self.external_ids.len();
        // Physical document length = number of indexed literal token occurrences.
        let mut doc_len = vec![0_u32; n];
        let mut field_len = vec![[0_u32; 2]; n];
        for di in 0..n {
            for &(_, st, ln) in &self.pos.ns[0].dir[di] {
                for p in &self.pos.ns[0].pool[st as usize..(st + ln) as usize] {
                    field_len[di][usize::from(p.field.min(1))] += 1;
                }
                doc_len[di] += ln;
            }
        }
        let avg = |f: usize| {
            (field_len.iter().map(|x| f64::from(x[f])).sum::<f64>() / n.max(1) as f64).max(1.0)
        };
        let (avg0, avg1) = (avg(0), avg(1));
        let b = f64::from(self.cfg.length_b);
        let norm = |di: usize, f: usize, avg_f: f64| {
            (1.0 - b + b * f64::from(field_len[di][f]) / avg_f).max(0.01)
        };
        let (w0, w1) = (
            f64::from(self.cfg.title_weight),
            f64::from(self.cfg.body_weight),
        );
        let mut dedup_removed = 0_u64;
        let mut buf: Vec<(u16, u32)> = Vec::with_capacity(64);
        let mut channel = |terms: &[Vec<(u32, u32, u32)>], pool: &[DensePos], n_terms: usize| {
            let mut rate = vec![PostingAccumulator::default(); n_terms];
            let mut raw = vec![PostingAccumulator::default(); n_terms];
            let mut ntf = vec![PostingAccumulator::default(); n_terms];
            let mut hr = vec![0.0_f32; n_terms];
            let mut total = vec![0_u32; n_terms];
            for di in 0..terms.len() {
                for &(tid, st, ln) in &terms[di] {
                    buf.clear();
                    buf.extend(
                        pool[st as usize..(st + ln) as usize]
                            .iter()
                            .map(|p| (p.field, p.pos)),
                    );
                    buf.sort_unstable();
                    buf.dedup();
                    dedup_removed += u64::from(ln) - buf.len() as u64;
                    let f = buf.len() as u32;
                    let c0 = buf.iter().filter(|x| x.0 == 0).count() as f64;
                    let c1 = f64::from(f) - c0;
                    let t = tid as usize;
                    total[t] += f;
                    raw[t].add(f64::from(f));
                    if doc_len[di] > 0 {
                        rate[t].add(f64::from(f) / f64::from(doc_len[di]));
                    }
                    ntf[t].add(w0 * c0 / norm(di, 0, avg0) + w1 * c1 / norm(di, 1, avg1));
                    hr[t] += historical_entropy_term(f);
                }
            }
            let mut out = ChannelEntropy::default();
            for t in 0..n_terms {
                let pr = finalize_pci(&rate[t], n);
                out.out_of_range += u32::from(pr.out_of_range);
                out.h.push(pr.h as f32);
                out.j_rate.push(pr.j_norm as f32);
                out.j_raw.push(finalize_pci(&raw[t], n).j_norm as f32);
                out.j_ntf.push(finalize_pci(&ntf[t], n).j_norm as f32);
                out.df.push(rate[t].support.max(raw[t].support));
                out.total_occ.push(total[t]);
            }
            out.hr = hr;
            out
        };
        let lit = channel(
            &self.pos.ns[0].dir,
            &self.pos.ns[0].pool,
            self.lit_postings.len(),
        );
        let alias = channel(
            &self.pos.ns[1].dir,
            &self.pos.ns[1].pool,
            self.alias_postings.len(),
        );
        let morph = channel(
            &self.pos.ns[2].dir,
            &self.pos.ns[2].pool,
            self.morph_postings.len(),
        );
        let stem = channel(
            &self.pos.ns[3].dir,
            &self.pos.ns[3].pool,
            self.stem_postings.len(),
        );
        let compound = channel(
            &self.pos.ns[4].dir,
            &self.pos.ns[4].pool,
            self.compound_postings.len(),
        );
        let scoring_bytes = [&lit, &alias, &morph, &stem, &compound]
            .iter()
            .map(|c| c.h.len() * 8)
            .sum();
        let diagnostic_bytes = [&lit, &alias, &morph, &stem, &compound]
            .iter()
            .map(|c| c.h.len() * 20)
            .sum();
        EntropyIndex {
            n_docs: n,
            lit,
            alias,
            morph,
            stem,
            compound,
            duplicate_occurrences_removed: dedup_removed,
            build_ns: started.elapsed().as_nanos().min(u64::MAX as u128) as u64,
            scoring_bytes,
            diagnostic_bytes,
        }
    }

    #[inline]
    fn entropy_channel(&self, kind: WinnerKind) -> Option<(&ChannelEntropy, usize)> {
        let e = self.entropy.as_ref()?;
        match kind {
            WinnerKind::Lit(id) | WinnerKind::Frag(id) => Some((&e.lit, id as usize)),
            WinnerKind::Alias(id) => Some((&e.alias, id as usize)),
            WinnerKind::Morph(id) => Some((&e.morph, id as usize)),
            WinnerKind::Stem(id) => Some((&e.stem, id as usize)),
            WinnerKind::Compound(id) => Some((&e.compound, id as usize)),
            WinnerKind::None => None,
        }
    }

    /// PCI multiplier `h(e)`; neutral (1.0) when the channel statistic is unavailable.
    #[inline]
    fn pci_h(&self, kind: WinnerKind) -> f32 {
        self.entropy_channel(kind)
            .and_then(|(c, i)| c.h.get(i).copied())
            .unwrap_or(1.0)
    }

    /// Per-query entropy preparation (once per query): PCI coverage weights, PCI lexical bound,
    /// historical representative entropies `E_g`, and the additive coefficient.
    fn entropy_prepare_query(
        &self,
        arm: EntropyArm,
        g_items: &[GroupItems; MAX_GROUPS],
        group_count: usize,
        scratch: &mut DenseScratch,
    ) {
        let n = self.external_ids.len();
        let nf = n as f32;
        let frag_full = self
            .acq
            .and_then(|a| a.compound)
            .map_or(1.0, |c| c.fragment_quality);
        let mut d = EntropyDiagnosticSummary {
            beta: beta(n),
            h_min: f64::INFINITY,
            ..EntropyDiagnosticSummary::default()
        };
        let mut w_pci = [0.0_f64; MAX_GROUPS];
        let mut hr_rep = [0.0_f32; MAX_GROUPS];
        let mut visible = [false; MAX_GROUPS];
        let mut b_pci = 0.0_f64;
        scratch.ent_rep = [WinnerKind::None; MAX_GROUPS];
        for gi in 0..group_count {
            let it = &g_items[gi];
            let (mut best_w, mut best_rep, mut best_pci) = (0.0_f64, None, 0.0_f64);
            let (mut add_sum, mut best_nonadd) = (0.0_f64, 0.0_f64);
            if it.additive != 0 {
                d.unsupported_groups += 1;
            }
            for k in 0..it.cnt {
                let df = self.winner_df(it.kinds[k]) as f32;
                if df <= 0.0 {
                    continue;
                }
                visible[gi] = true;
                let additive = it.additive & (1 << k) != 0;
                let q = if additive { frag_full } else { it.quals[k] };
                let idf_e = f64::from(idf(nf, df));
                let h = f64::from(if additive {
                    1.0
                } else {
                    self.pci_h(it.kinds[k])
                });
                let w = f64::from(q) * idf_e;
                if best_rep.is_none() || w > best_w {
                    best_w = w;
                    best_rep = Some(it.kinds[k]);
                }
                best_pci = best_pci.max(w * h);
                if additive {
                    add_sum += f64::from(it.quals[k]) * idf_e;
                } else {
                    best_nonadd = best_nonadd.max(f64::from(it.quals[k]) * idf_e * h);
                }
                d.h_min = d.h_min.min(h);
                d.h_max = d.h_max.max(h);
            }
            if visible[gi] {
                d.visible_groups += 1;
                w_pci[gi] = best_pci;
                b_pci += best_nonadd.max(add_sum);
                if let Some(rep) = best_rep {
                    scratch.ent_rep[gi] = rep;
                    hr_rep[gi] = self
                        .entropy_channel(rep)
                        .and_then(|(c, i)| c.hr.get(i).copied())
                        .unwrap_or(0.0);
                }
            }
        }
        if d.visible_groups == 0 {
            d.h_min = 1.0;
            d.h_max = 1.0;
        }
        let total_pci: f64 = w_pci[..group_count].iter().sum();
        let max_hr = hr_rep[..group_count]
            .iter()
            .copied()
            .fold(0.0_f32, f32::max)
            .max(1e-9);
        let mut sum_e = 0.0_f64;
        for gi in 0..group_count {
            scratch.ent_rpci[gi] = if total_pci > 0.0 {
                (w_pci[gi] / total_pci) as f32
            } else {
                0.0
            };
            scratch.ent_e[gi] = if visible[gi] {
                hr_rep[gi] / max_hr
            } else {
                0.0
            };
            sum_e += f64::from(scratch.ent_e[gi]);
        }
        d.sum_e = sum_e;
        let m = f64::from(d.visible_groups);
        d.additive_coefficient = match arm {
            EntropyArm::AddUnit => d.beta * m,
            EntropyArm::AddMean { mu } => d.beta * m * f64::from(mu),
            EntropyArm::ResoEntropy => d.beta * sum_e,
            _ => 0.0,
        };
        b_pci *= f64::from(self.cfg.k1 + 1.0);
        let lexical_bound = if matches!(arm, EntropyArm::PciLexical) {
            b_pci
        } else {
            scratch.v3_diag.lexical_bound
        };
        d.lexical_bound = lexical_bound;
        scratch.v3_diag.lexical_bound = lexical_bound;
        scratch.v3_diag.score_bound = (lexical_bound * coherence_multiplier_bound(&self.cfg)
            + d.additive_coefficient)
            * adjustment_multiplier_bound(&self.cfg);
        scratch.v3_smax = scratch.v3_diag.score_bound;
        scratch.ent_diag = d;
        scratch.ent_ratio_n = 0;
    }

    /// E1 scoring coverage `C_PCI(d)` from the recorded winners (eligibility is untouched).
    #[inline]
    fn entropy_pci_coverage(&self, scratch: &DenseScratch, di: usize, group_count: usize) -> f32 {
        let base = di * scratch.stride;
        let mut c = 0.0_f32;
        for g in 0..group_count {
            if !matches!(scratch.kind_at(base + g, g), WinnerKind::None) {
                c += scratch.ent_rpci[g] * scratch.qual_at(base + g, g);
            }
        }
        c.min(1.0)
    }

    /// E2 lexical accumulation over the ORIGINAL winners: `sum_g I0(e*_g, d) * h(e*_g)`.
    /// Groups recorded as additive use the neutral multiplier (none exist under COMPOUND_V02).
    #[inline]
    fn entropy_pci_lexical(&self, scratch: &DenseScratch, di: usize, group_count: usize) -> f32 {
        let base = di * scratch.stride;
        let mut l = 0.0_f32;
        for g in 0..group_count {
            let kind = scratch.kind_at(base + g, g);
            if !matches!(kind, WinnerKind::None) {
                l += scratch.winners_score[base + g] * self.pci_h(kind);
            }
        }
        l
    }

    pub fn entropy_index(&self) -> Option<&EntropyIndex> {
        self.entropy.as_ref()
    }

    pub fn entropy_diagnostics(&self, scratch: &DenseScratch) -> EntropyDiagnosticSummary {
        if self.entropy.is_some() {
            let mut d = scratch.ent_diag;
            if scratch.ent_ratio_n > 0 {
                d.additive_ratio_mean = scratch.ent_ratio_sum / f64::from(scratch.ent_ratio_n);
            }
            d
        } else {
            EntropyDiagnosticSummary::default()
        }
    }

    /// Diagnostic: per visible query group of the last query — representative expansion term,
    /// channel, df, IDF, PCI multiplier, historical entropy, `E_g`, VisibleOnly and PCI shares.
    pub fn entropy_group_rows(&self, scratch: &DenseScratch) -> Vec<EntropyGroupRow> {
        let mut out = Vec::new();
        if self.entropy.is_none() {
            return out;
        }
        let nf = self.external_ids.len() as f32;
        for g in 0..scratch.v3_group_count {
            let rep = scratch.ent_rep[g];
            if matches!(rep, WinnerKind::None) {
                continue;
            }
            let (chan, id) = match rep {
                WinnerKind::Lit(i) | WinnerKind::Frag(i) => ("lit", i),
                WinnerKind::Alias(i) => ("alias", i),
                WinnerKind::Morph(i) => ("morph", i),
                WinnerKind::Stem(i) => ("stem", i),
                WinnerKind::Compound(i) => ("compound", i),
                WinnerKind::None => continue,
            };
            let dict = match chan {
                "lit" => &self.lit_dict,
                "alias" => &self.alias_dict,
                "morph" => &self.morph_dict,
                "stem" => &self.stem_dict,
                _ => &self.compound_dict,
            };
            let term = dict
                .iter()
                .find(|(_, &v)| v == id)
                .map(|(k, _)| k.clone())
                .unwrap_or_default();
            let (c, i) = self.entropy_channel(rep).expect("entropy present");
            let df = self.winner_df(rep);
            out.push(EntropyGroupRow {
                group: g,
                channel: chan,
                term,
                df,
                idf: f64::from(idf(nf, df as f32)),
                pci_j_norm: f64::from(c.j_rate[i]),
                pci_h: f64::from(c.h[i]),
                historical_entropy: f64::from(c.hr[i]),
                e_g: f64::from(scratch.ent_e[g]),
                visible_share: f64::from(scratch.v3_wg[g]),
                pci_share: f64::from(scratch.ent_rpci[g]),
            });
        }
        out
    }

    /// Diagnostic: every term of every channel with its distributional statistics.
    pub fn entropy_term_rows(&self) -> Vec<EntropyTermRow> {
        let mut out = Vec::new();
        let Some(e) = self.entropy.as_ref() else {
            return out;
        };
        let nf = self.external_ids.len() as f32;
        for (chan, dict, c) in [
            ("lit", &self.lit_dict, &e.lit),
            ("alias", &self.alias_dict, &e.alias),
            ("stem", &self.stem_dict, &e.stem),
            ("compound", &self.compound_dict, &e.compound),
        ] {
            let mut terms: Vec<(&String, &u32)> = dict.iter().collect();
            terms.sort_unstable_by_key(|x| *x.1);
            for (term, &id) in terms {
                let i = id as usize;
                out.push(EntropyTermRow {
                    channel: chan,
                    term: term.clone(),
                    df: c.df[i],
                    total_occ: c.total_occ[i],
                    idf: f64::from(idf(nf, c.df[i] as f32)),
                    pci_rate: f64::from(c.j_rate[i]),
                    pci_raw: f64::from(c.j_raw[i]),
                    pci_ntf: f64::from(c.j_ntf[i]),
                    h: f64::from(c.h[i]),
                    historical_entropy: f64::from(c.hr[i]),
                });
            }
        }
        out
    }

    pub fn v3_diagnostics(&self, scratch: &DenseScratch) -> V3DiagnosticSummary {
        if self.v3.is_some() {
            scratch.v3_diag
        } else {
            V3DiagnosticSummary::default()
        }
    }

    /// Ranked common eligible inventory of the last V3 query (external IDs, complete, pre-truncation).
    ///
    /// O-SEL-1: materialized on request only. Retrieval keeps the complete eligible tuples and orders
    /// only the admitted prefix. This accessor sorts a copy of the complete tuples under the arm's
    /// historical comparator. The comparator is a strict total order (document identities are
    /// unique), so the output equals the historical full sort. The scratch is not mutated.
    pub fn v3_inventory_into(&self, scratch: &DenseScratch, out: &mut Vec<u64>) {
        out.clear();
        let Some(v3) = self.v3.as_ref() else {
            return;
        };
        #[cfg(feature = "osel_counters")]
        scratch
            .osel
            .lazy_inventory_calls
            .fetch_add(1, std::sync::atomic::Ordering::Relaxed);
        let mut all: Vec<(f32, u32, f32)> = scratch.elig_cands.clone();
        let tiers = &scratch.doc_tier;
        match v3.admission {
            V3Admission::Tiered => all.sort_unstable_by(|a, b| osel::tiered_cmp(tiers, a, b)),
            V3Admission::Continuous { .. } => all.sort_unstable_by(osel::continuous_cmp),
        }
        out.extend(all.iter().map(|t| self.external_ids[t.1 as usize]));
    }

    /// Ids selected by V3 adaptive delivery in the last query (before physical packing).
    pub fn v3_selected_into(&self, scratch: &DenseScratch, out: &mut Vec<u64>) {
        out.clear();
        if self.v3.is_some() {
            out.extend(
                scratch
                    .v3_sel
                    .iter()
                    .map(|&d| self.external_ids[d as usize]),
            );
        }
    }

    /// Bounded score of an external id in the last V3 query (0 when not scored).
    pub fn v3_score_hat_for_external(&self, scratch: &DenseScratch, ext: u64) -> f64 {
        match (self.v3.is_some(), self.external_ids.binary_search(&ext)) {
            (true, Ok(di)) if scratch.pool_scored.iter().any(|x| x.1 as usize == di) => {
                self.v3_score_hat(scratch, di)
            }
            _ => 0.0,
        }
    }

    pub fn v3_capacity_snapshot(&self, scratch: &DenseScratch) -> [usize; 3] {
        [
            scratch.elig_cands.capacity(),
            scratch.v3_sel.capacity(),
            scratch.doc_prerank.capacity(),
        ]
    }

    pub fn pool_scored_ids_into(&self, scratch: &DenseScratch, out_pool: &mut Vec<u64>) {
        out_pool.clear();
        for &(_, d) in &scratch.pool_scored {
            out_pool.push(self.external_ids[d as usize]);
        }
    }

    pub fn pool_scored_slice<'a>(&self, scratch: &'a DenseScratch) -> &'a [(f64, u32)] {
        &scratch.pool_scored
    }

    pub fn pre_cap_candidate_count(&self, scratch: &DenseScratch) -> usize {
        scratch.pre_cap_candidates
    }

    pub fn ext_id(&self, internal_doc: u32) -> u64 {
        self.external_ids[internal_doc as usize]
    }

    pub fn doc_meta_tuple(&self, internal_doc: u32) -> (usize, usize, usize, bool) {
        let di = internal_doc as usize;
        (
            self.doc_text_bytes[di],
            self.doc_tok_counts[di],
            self.doc_att_bytes[di],
            self.doc_is_stale[di],
        )
    }

    /// GEN-ACQ counters of the last acquisition in `scratch` (zero for frozen profiles).
    pub fn acq_counters(&self, scratch: &DenseScratch) -> AcqCounters {
        if self.acq.is_some() {
            scratch.acq_counters
        } else {
            AcqCounters::default()
        }
    }

    /// Tier of an internal document in the last scored pool (0 = Tier 1, 1 = Tier-2 backfill).
    /// Frozen profiles have only Tier 1.
    pub fn doc_tier(&self, scratch: &DenseScratch, internal_doc: u32) -> u8 {
        if self.acq.is_some() {
            scratch.doc_tier[internal_doc as usize]
        } else {
            0
        }
    }

    /// Diagnostic read-out of every document touched by the last acquisition, with its
    /// admission coverage. Read-only; used for oracle-ceiling analysis.
    pub fn touched_coverage_into(&self, scratch: &DenseScratch, out: &mut Vec<(u64, f32)>) {
        out.clear();
        for &doc in &scratch.touched {
            out.push((
                self.external_ids[doc as usize],
                scratch.cov_weight[doc as usize].min(1.0),
            ));
        }
    }

    /// IDX-COLD-01 Stage A: capacity-based and length-based heap bytes for every index field.
    /// Hash tables are modelled with the hashbrown layout (buckets = next power of two of
    /// capacity * 8/7, one control byte per bucket, a 16-byte group tail); key strings count their
    /// allocated capacity. Returns rows (component, length_bytes, capacity_bytes).
    pub fn allocation_anatomy(&self) -> Vec<(String, usize, usize)> {
        use std::mem::size_of;
        fn vec_rows<T>(v: &Vec<T>) -> (usize, usize) {
            (v.len() * size_of::<T>(), v.capacity() * size_of::<T>())
        }
        fn nested_rows<T>(v: &Vec<Vec<T>>) -> (usize, usize) {
            let len_b = v.len() * size_of::<Vec<T>>()
                + v.iter().map(|x| x.len() * size_of::<T>()).sum::<usize>();
            let cap_b = v.capacity() * size_of::<Vec<T>>()
                + v.iter()
                    .map(|x| x.capacity() * size_of::<T>())
                    .sum::<usize>();
            (len_b, cap_b)
        }
        fn map_rows(m: &HashMap<String, u32>) -> (usize, usize) {
            let entry = size_of::<(String, u32)>();
            let cap = m.capacity();
            let buckets = if cap == 0 {
                0
            } else {
                (cap * 8 / 7).next_power_of_two()
            };
            let table = if buckets == 0 {
                0
            } else {
                buckets * (entry + 1) + 16
            };
            let keys_cap: usize = m.keys().map(|k| k.capacity()).sum();
            let keys_len: usize = m.keys().map(|k| k.len()).sum();
            (m.len() * entry + keys_len, table + keys_cap)
        }
        let mut rows: Vec<(String, usize, usize)> = Vec::new();
        let mut push = |name: &str, (l, c): (usize, usize)| rows.push((name.to_string(), l, c));
        push("doc_external_ids", vec_rows(&self.external_ids));
        push("doc_text_bytes", vec_rows(&self.doc_text_bytes));
        push("doc_tok_counts", vec_rows(&self.doc_tok_counts));
        push("doc_att_bytes", vec_rows(&self.doc_att_bytes));
        push("doc_is_stale", vec_rows(&self.doc_is_stale));
        push("text_stale_marker", vec_rows(&self.text_stale_marker));
        push("doc_helpers_nested", nested_rows(&self.helper_docs));
        push("doc_temporal", vec_rows(&self.temporal_docs));
        for (ns, dict, df, postings) in [
            (
                "lexical",
                &self.lit_dict,
                Some(&self.lit_df),
                &self.lit_postings,
            ),
            ("alias", &self.alias_dict, None, &self.alias_postings),
            ("morph", &self.morph_dict, None, &self.morph_postings),
            ("stem", &self.stem_dict, None, &self.stem_postings),
            (
                "compound",
                &self.compound_dict,
                None,
                &self.compound_postings,
            ),
        ] {
            push(&format!("{ns}_dictionary"), map_rows(dict));
            if let Some(df) = df {
                push(&format!("{ns}_df"), vec_rows(df));
            }
            push(&format!("{ns}_postings"), nested_rows(postings));
        }
        drop(push);
        #[cfg(feature = "ct1_ef")]
        {
            rows.extend(self.lit_doc_ids.allocation_rows("lexical_doc_ids_ef"));
            let (len, cap) = nested_rows(&self.alias_doc_ids);
            rows.push(("alias_doc_ids_raw".to_string(), len, cap));
            let (len, cap) = nested_rows(&self.morph_doc_ids);
            rows.push(("morph_doc_ids_raw".to_string(), len, cap));
            rows.extend(self.stem_doc_ids.allocation_rows("stem_doc_ids_ef"));
            let (len, cap) = nested_rows(&self.compound_doc_ids);
            rows.push(("compound_doc_ids_raw".to_string(), len, cap));
        }
        for (name, l, c) in self.pos.anatomy() {
            rows.push((name, l, c));
        }
        #[cfg(all(feature = "idx_p2_alchemist", not(feature = "idx_p2_quicksilver")))]
        rows.extend(self.impact_store.allocation_rows());
        #[cfg(feature = "idx_p2_quicksilver")]
        rows.extend(self.direct_impact_store.allocation_rows());
        rows
    }

    /// Research census: retained index bytes by component (vector lengths times element sizes,
    /// dictionaries approximated by key bytes plus a fixed per-entry overhead).
    #[cfg(not(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2")))]
    pub fn component_bytes(&self) -> Vec<(String, usize)> {
        use std::mem::size_of;
        let lists = |v: &Vec<Vec<DensePosting>>| {
            v.iter()
                .map(|l| l.len() * size_of::<DensePosting>())
                .sum::<usize>()
                + v.len() * size_of::<Vec<DensePosting>>()
        };
        let terms = |v: &Vec<Vec<(u32, u32, u32)>>| {
            v.iter()
                .map(|l| l.len() * size_of::<(u32, u32, u32)>())
                .sum::<usize>()
                + v.len() * size_of::<Vec<(u32, u32, u32)>>()
        };
        let pool = |v: &Vec<DensePos>| v.len() * size_of::<DensePos>();
        let dict = |m: &HashMap<String, u32>| m.iter().map(|(k, _)| k.len() + 48).sum::<usize>();
        let mut out = vec![
            ("postings_lexical".to_string(), lists(&self.lit_postings)),
            ("postings_alias".to_string(), lists(&self.alias_postings)),
            ("postings_morph".to_string(), lists(&self.morph_postings)),
            ("postings_stem".to_string(), lists(&self.stem_postings)),
            (
                "postings_compound".to_string(),
                lists(&self.compound_postings),
            ),
            (
                "doc_pos_terms_lexical".to_string(),
                terms(&self.pos.ns[0].dir),
            ),
            (
                "doc_pos_terms_alias".to_string(),
                terms(&self.pos.ns[1].dir),
            ),
            (
                "doc_pos_terms_morph".to_string(),
                terms(&self.pos.ns[2].dir),
            ),
            ("doc_pos_terms_stem".to_string(), terms(&self.pos.ns[3].dir)),
            ("positions_lexical".to_string(), pool(&self.pos.ns[0].pool)),
            ("positions_alias".to_string(), pool(&self.pos.ns[1].pool)),
            ("positions_morph".to_string(), pool(&self.pos.ns[2].pool)),
            (
                "dictionaries".to_string(),
                dict(&self.lit_dict)
                    + dict(&self.alias_dict)
                    + dict(&self.morph_dict)
                    + dict(&self.stem_dict),
            ),
            (
                "doc_external_ids".to_string(),
                self.external_ids.len() * size_of::<u64>(),
            ),
            (
                "doc_helpers".to_string(),
                self.helper_docs
                    .iter()
                    .map(|h| h.len() * size_of::<DenseHelper>())
                    .sum::<usize>(),
            ),
            (
                "doc_temporal".to_string(),
                self.temporal_docs.len() * size_of::<DenseTemporal>(),
            ),
        ];
        let total: usize = out.iter().map(|(_, b)| *b).sum();
        out.push(("sum_of_listed_components".to_string(), total));
        out
    }

    /// Research census: total posting entries over all lists (lexical, alias, morph, stem, compound).
    pub fn total_postings(&self) -> usize {
        let sum = |lists: &Vec<Vec<DensePosting>>| lists.iter().map(|l| l.len()).sum::<usize>();
        sum(&self.lit_postings)
            + sum(&self.alias_postings)
            + sum(&self.morph_postings)
            + sum(&self.stem_postings)
            + sum(&self.compound_postings)
    }

    /// Diagnostic-only layered cost measurements over the actual in-memory posting streams.
    /// The code is feature-gated and absent from every clean timing profile.
    #[cfg(feature = "cv_cost_observatory")]
    pub fn cv_cost_observatory(&self, repetitions: usize) -> Result<CvCostObservatory, String> {
        use std::time::Instant;

        if repetitions == 0 {
            return Err("observatory repetitions must be nonzero".into());
        }
        const CHANNEL_NAMES: [&str; 5] = ["lexical", "alias", "morph", "stem", "compound"];
        let channels: [(&Vec<Vec<DensePosting>>, usize); 5] = [
            (&self.lit_postings, 0),
            (&self.alias_postings, 1),
            (&self.morph_postings, 2),
            (&self.stem_postings, 3),
            (&self.compound_postings, 4),
        ];
        let documents = self.external_ids.len();
        let postings = self.total_postings();

        // One untimed census derives the observed list and A1-P width regimes. The only
        // temporary collection is reused across terms, so capacity is bounded by the largest list.
        let mut channel_regimes = Vec::with_capacity(channels.len());
        let mut access_selections: [Vec<(usize, usize)>; 7] = std::array::from_fn(|_| Vec::new());
        let mut rotating_sets: [Vec<(usize, usize)>; 6] = std::array::from_fn(|_| Vec::new());
        let mut unique_bits = Vec::<u32>::new();
        let mut nonempty_ordinal = 0usize;
        for (lists, channel) in channels {
            let mut regime = CvCostChannelRegime {
                channel: CHANNEL_NAMES[channel],
                ..CvCostChannelRegime::default()
            };
            for (term, list) in lists.iter().enumerate() {
                let count = list.len();
                regime.list_count += 1;
                regime.posting_count += count as u64;
                regime.empty_lists += (count == 0) as u64;
                regime.singleton_lists += (count == 1) as u64;
                regime.short_lists_le_32 += (count <= 32) as u64;
                regime.long_lists_ge_256 += (count >= 256) as u64;
                if documents > 0 {
                    let density = count as f64 / documents as f64;
                    regime.sparse_lists_le_1pct += (density <= 0.01) as u64;
                    regime.dense_lists_ge_25pct += (density >= 0.25) as u64;
                }
                unique_bits.clear();
                let kind = cv_winner_kind(channel, term as u32);
                #[cfg(feature = "idx_p2_alchemist")]
                let impact_decoder = self.posting_decoder(kind, count);
                for (ordinal, posting) in list.iter().enumerate() {
                    #[cfg(feature = "idx_p2_alchemist")]
                    let bits = impact_decoder
                        .decode(ordinal)
                        .map_err(|error| format!("impact census failed: {error}"))?;
                    #[cfg(not(feature = "idx_p2_alchemist"))]
                    let bits = posting.impact.to_bits();
                    unique_bits.push(bits);
                }
                unique_bits.sort_unstable();
                unique_bits.dedup();
                let width = if unique_bits.len() <= 1 {
                    0
                } else {
                    (usize::BITS - (unique_bits.len() - 1).leading_zeros()) as u8
                };
                match width {
                    4 => {
                        regime.code_width_4_postings += count as u64;
                        if count > 0 {
                            access_selections[4].push((channel, term));
                        }
                    }
                    5 => {
                        regime.code_width_5_postings += count as u64;
                        if count > 0 {
                            access_selections[5].push((channel, term));
                        }
                    }
                    _ => {}
                }
                if count > 0 {
                    let density = count as f64 / documents.max(1) as f64;
                    if count <= 32 { access_selections[0].push((channel, term)); }
                    if count >= 256 { access_selections[1].push((channel, term)); }
                    if density <= 0.01 { access_selections[2].push((channel, term)); }
                    if density >= 0.25 { access_selections[3].push((channel, term)); }
                    if access_selections[6].len() < 128 && (33..256).contains(&count) {
                        access_selections[6].push((channel, term));
                    }
                    rotating_sets[nonempty_ordinal % rotating_sets.len()].push((channel, term));
                    nonempty_ordinal += 1;
                }
            }
            channel_regimes.push(regime);
        }
        if access_selections[6].is_empty() {
            for (lists, channel) in channels {
                for (term, list) in lists.iter().enumerate() {
                    if !list.is_empty() && access_selections[6].len() < 128 {
                        access_selections[6].push((channel, term));
                    }
                }
            }
        }

        let mut doc_level = CvCostLevel {
            name: "level_1_identifier_reconstruction",
            operations_per_sample: postings as u64,
            elapsed_ns: Vec::with_capacity(repetitions),
            output_checksums: Vec::with_capacity(repetitions),
        };
        let mut impact_level = CvCostLevel {
            name: "level_2_numerical_reconstruction",
            operations_per_sample: postings as u64,
            elapsed_ns: Vec::with_capacity(repetitions),
            output_checksums: Vec::with_capacity(repetitions),
        };
        let mut paired_level = CvCostLevel {
            name: "level_3_paired_reconstruction",
            operations_per_sample: postings as u64,
            elapsed_ns: Vec::with_capacity(repetitions),
            output_checksums: Vec::with_capacity(repetitions),
        };
        let mut consume_level = CvCostLevel {
            name: "level_4_reconstruction_and_max_pool_consumption",
            operations_per_sample: postings as u64,
            elapsed_ns: Vec::with_capacity(repetitions),
            output_checksums: Vec::with_capacity(repetitions),
        };

        let mut scores = vec![0.0f32; documents];
        let mut stamps = vec![0u32; documents];
        let mut touched = Vec::with_capacity(documents);
        let scratch_bytes = (scores.capacity() * std::mem::size_of::<f32>()
            + stamps.capacity() * std::mem::size_of::<u32>()
            + touched.capacity() * std::mem::size_of::<u32>()) as u64;

        for _ in 0..repetitions {
            let started = Instant::now();
            let mut checksum = 0xCBF2_9CE4_8422_2325u64;
            for (lists, channel) in channels {
                for (term, list) in lists.iter().enumerate() {
                    let kind = cv_winner_kind(channel, term as u32);
                    #[cfg(feature = "ct1_ef")]
                    let mut document_cursor = self
                        .document_cursor(kind)
                        .map_err(|error| format!("identifier cursor init failed: {error}"))?;
                    for posting in list {
                        #[cfg(feature = "ct1_ef")]
                        let document = document_cursor
                            .next_checked()
                            .map_err(|error| format!("identifier decode failed: {error}"))?
                            .ok_or_else(|| "identifier cursor ended early".to_owned())?
                            .1;
                        #[cfg(not(feature = "ct1_ef"))]
                        let document = posting.doc;
                        checksum = checksum.rotate_left(5) ^ u64::from(document);
                    }
                }
            }
            doc_level.elapsed_ns.push(started.elapsed().as_nanos().min(u64::MAX as u128) as u64);
            doc_level.output_checksums.push(std::hint::black_box(checksum));

            let started = Instant::now();
            let mut checksum = 0xCBF2_9CE4_8422_2325u64;
            for (lists, channel) in channels {
                for (term, list) in lists.iter().enumerate() {
                    let kind = cv_winner_kind(channel, term as u32);
                    #[cfg(feature = "idx_p2_alchemist")]
                    let impact_decoder = self.posting_decoder(kind, list.len());
                    for (ordinal, posting) in list.iter().enumerate() {
                        #[cfg(feature = "idx_p2_alchemist")]
                        let bits = impact_decoder
                            .decode(ordinal)
                            .map_err(|error| format!("impact decode failed: {error}"))?;
                        #[cfg(not(feature = "idx_p2_alchemist"))]
                        let bits = posting.impact.to_bits();
                        checksum = checksum.rotate_left(7) ^ u64::from(bits);
                    }
                }
            }
            impact_level.elapsed_ns.push(started.elapsed().as_nanos().min(u64::MAX as u128) as u64);
            impact_level.output_checksums.push(std::hint::black_box(checksum));

            let started = Instant::now();
            let mut checksum = 0xCBF2_9CE4_8422_2325u64;
            for (lists, channel) in channels {
                for (term, list) in lists.iter().enumerate() {
                    let kind = cv_winner_kind(channel, term as u32);
                    #[cfg(feature = "ct1_ef")]
                    let mut document_cursor = self
                        .document_cursor(kind)
                        .map_err(|error| format!("paired cursor init failed: {error}"))?;
                    #[cfg(feature = "idx_p2_alchemist")]
                    let impact_decoder = self.posting_decoder(kind, list.len());
                    for (ordinal, posting) in list.iter().enumerate() {
                        #[cfg(feature = "ct1_ef")]
                        let document = document_cursor
                            .next_checked()
                            .map_err(|error| format!("paired identifier decode failed: {error}"))?
                            .ok_or_else(|| "paired identifier cursor ended early".to_owned())?
                            .1;
                        #[cfg(not(feature = "ct1_ef"))]
                        let document = posting.doc;
                        #[cfg(feature = "idx_p2_alchemist")]
                        let bits = impact_decoder
                            .decode(ordinal)
                            .map_err(|error| format!("paired impact decode failed: {error}"))?;
                        #[cfg(not(feature = "idx_p2_alchemist"))]
                        let bits = posting.impact.to_bits();
                        checksum = checksum.rotate_left(7)
                            ^ ((u64::from(document) << 32) | u64::from(bits));
                    }
                }
            }
            paired_level.elapsed_ns.push(started.elapsed().as_nanos().min(u64::MAX as u128) as u64);
            paired_level.output_checksums.push(std::hint::black_box(checksum));

            let epoch = u32::try_from(consume_level.elapsed_ns.len() + 1)
                .map_err(|_| "too many observatory repetitions".to_owned())?;
            touched.clear();
            let started = Instant::now();
            for (lists, channel) in channels {
                for (term, list) in lists.iter().enumerate() {
                    let kind = cv_winner_kind(channel, term as u32);
                    #[cfg(feature = "ct1_ef")]
                    let mut document_cursor = self
                        .document_cursor(kind)
                        .map_err(|error| format!("consumer cursor init failed: {error}"))?;
                    #[cfg(feature = "idx_p2_alchemist")]
                    let impact_decoder = self.posting_decoder(kind, list.len());
                    let q = 1.0f32 + ((term as u32 * 13 + channel as u32) % 17) as f32 / 32.0;
                    for (ordinal, posting) in list.iter().enumerate() {
                        #[cfg(feature = "ct1_ef")]
                        let document = document_cursor
                            .next_checked()
                            .map_err(|error| format!("consumer identifier decode failed: {error}"))?
                            .ok_or_else(|| "consumer identifier cursor ended early".to_owned())?
                            .1;
                        #[cfg(not(feature = "ct1_ef"))]
                        let document = posting.doc;
                        #[cfg(feature = "idx_p2_alchemist")]
                        let bits = impact_decoder
                            .decode(ordinal)
                            .map_err(|error| format!("consumer impact decode failed: {error}"))?;
                        #[cfg(not(feature = "idx_p2_alchemist"))]
                        let bits = posting.impact.to_bits();
                        let slot = document as usize;
                        if stamps[slot] != epoch {
                            stamps[slot] = epoch;
                            scores[slot] = 0.0;
                            touched.push(document);
                        }
                        let candidate = f32::from_bits(bits) * q;
                        if candidate > scores[slot] {
                            scores[slot] = candidate;
                        }
                    }
                }
            }
            std::hint::black_box(scores.as_slice());
            std::hint::black_box(touched.as_slice());
            let elapsed = started.elapsed().as_nanos().min(u64::MAX as u128) as u64;
            let mut checksum = 0xCBF2_9CE4_8422_2325u64;
            for &document in &touched {
                checksum = checksum.rotate_left(7)
                    ^ ((u64::from(document) << 32) | u64::from(scores[document as usize].to_bits()));
            }
            consume_level.elapsed_ns.push(elapsed);
            consume_level.output_checksums.push(checksum);
        }
        let names = [
            "short_lists_le_32",
            "long_lists_ge_256",
            "sparse_lists_le_1pct",
            "dense_lists_ge_25pct",
            "four_bit_palette_codes",
            "five_bit_palette_codes",
            "repeated_active_lists_up_to_128",
        ];
        let mut access_regimes = Vec::with_capacity(8);
        for (name, selected) in names.into_iter().zip(access_selections.iter()) {
            let mut row = CvCostAccessRegime {
                name,
                selected_lists_per_sample: Vec::with_capacity(repetitions),
                selected_postings_per_sample: Vec::with_capacity(repetitions),
                elapsed_ns: Vec::with_capacity(repetitions),
                output_checksums: Vec::with_capacity(repetitions),
            };
            for _ in 0..repetitions {
                let (elapsed_ns, count, checksum) = self.cv_measure_pair_subset(selected)?;
                row.selected_lists_per_sample.push(selected.len() as u64);
                row.selected_postings_per_sample.push(count);
                row.elapsed_ns.push(elapsed_ns);
                row.output_checksums.push(checksum);
            }
            access_regimes.push(row);
        }
        let mut rotating = CvCostAccessRegime {
            name: "rotating_disjoint_list_buckets",
            selected_lists_per_sample: Vec::with_capacity(repetitions),
            selected_postings_per_sample: Vec::with_capacity(repetitions),
            elapsed_ns: Vec::with_capacity(repetitions),
            output_checksums: Vec::with_capacity(repetitions),
        };
        for sample in 0..repetitions {
            let selected = &rotating_sets[sample % rotating_sets.len()];
            let (elapsed_ns, count, checksum) = self.cv_measure_pair_subset(selected)?;
            rotating.selected_lists_per_sample.push(selected.len() as u64);
            rotating.selected_postings_per_sample.push(count);
            rotating.elapsed_ns.push(elapsed_ns);
            rotating.output_checksums.push(checksum);
        }
        access_regimes.push(rotating);

        Ok(CvCostObservatory {
            document_count: documents as u64,
            posting_count: postings as u64,
            repetitions,
            scratch_bytes,
            channel_regimes,
            levels: [doc_level, impact_level, paired_level, consume_level],
            access_regimes,
        })
    }

    #[cfg(feature = "cv_cost_observatory")]
    fn cv_measure_pair_subset(
        &self,
        selected: &[(usize, usize)],
    ) -> Result<(u64, u64, u64), String> {
        use std::time::Instant;

        let channels: [&Vec<Vec<DensePosting>>; 5] = [
            &self.lit_postings,
            &self.alias_postings,
            &self.morph_postings,
            &self.stem_postings,
            &self.compound_postings,
        ];
        let started = Instant::now();
        let mut checksum = 0xCBF2_9CE4_8422_2325u64;
        let mut operations = 0u64;
        for &(channel, term) in selected {
            let list = channels
                .get(channel)
                .and_then(|rows| rows.get(term))
                .ok_or_else(|| "selected diagnostic list is out of range".to_owned())?;
            let kind = cv_winner_kind(channel, term as u32);
            #[cfg(feature = "ct1_ef")]
            let mut document_cursor = self
                .document_cursor(kind)
                .map_err(|error| format!("subset cursor init failed: {error}"))?;
            #[cfg(feature = "idx_p2_alchemist")]
            let impact_decoder = self.posting_decoder(kind, list.len());
            for (ordinal, posting) in list.iter().enumerate() {
                #[cfg(feature = "ct1_ef")]
                let document = document_cursor
                    .next_checked()
                    .map_err(|error| format!("subset identifier decode failed: {error}"))?
                    .ok_or_else(|| "subset identifier cursor ended early".to_owned())?
                    .1;
                #[cfg(not(feature = "ct1_ef"))]
                let document = posting.doc;
                #[cfg(feature = "idx_p2_alchemist")]
                let bits = impact_decoder
                    .decode(ordinal)
                    .map_err(|error| format!("subset impact decode failed: {error}"))?;
                #[cfg(not(feature = "idx_p2_alchemist"))]
                let bits = posting.impact.to_bits();
                checksum = checksum.rotate_left(7)
                    ^ ((u64::from(document) << 32) | u64::from(bits));
                operations += 1;
            }
        }
        let elapsed_ns = started.elapsed().as_nanos().min(u64::MAX as u128) as u64;
        Ok((elapsed_ns, operations, std::hint::black_box(checksum)))
    }

    /// IG-01M measurement-only export. It walks stored posting lists in native
    /// channel/term/document order and exposes the exact stored impact bit pattern.
    /// It does not reconstruct postings from query scores or source text.
    #[cfg(feature = "ig01m_instrument")]
    pub fn ig01m_visit_postings<T, P>(&self, mut on_term: T, mut on_posting: P)
    where
        T: FnMut(u8, u32, Option<&str>, u32, Option<u32>),
        P: FnMut(u8, u32, u64, u64, u32),
    {
        let channels: [(
            &Vec<Vec<DensePosting>>,
            &HashMap<String, u32>,
            Option<&[u32]>,
        ); 5] = [
            (&self.lit_postings, &self.lit_dict, Some(&self.lit_df)),
            (&self.alias_postings, &self.alias_dict, None),
            (&self.morph_postings, &self.morph_dict, None),
            (&self.stem_postings, &self.stem_dict, None),
            (&self.compound_postings, &self.compound_dict, None),
        ];
        for (channel, (lists, dict, stored_df)) in channels.into_iter().enumerate() {
            let mut text_by_id = vec![None; dict.len()];
            for (text, &term_id) in dict {
                if let Some(slot) = text_by_id.get_mut(term_id as usize) {
                    *slot = Some(text.as_str());
                }
            }
            for (term_index, list) in lists.iter().enumerate() {
                let term_id = term_index as u32;
                on_term(
                    channel as u8,
                    term_id,
                    text_by_id.get(term_index).copied().flatten(),
                    list.len() as u32,
                    stored_df.and_then(|values| values.get(term_index).copied()),
                );
                let mut previous_external_doc = 0_u64;
                #[cfg(feature = "ct1_ef")]
                let kind = match channel {
                    0 => WinnerKind::Lit(term_id),
                    1 => WinnerKind::Alias(term_id),
                    2 => WinnerKind::Morph(term_id),
                    3 => WinnerKind::Stem(term_id),
                    4 => WinnerKind::Compound(term_id),
                    _ => unreachable!("posting channel is bounded by the frozen schema"),
                };
                #[cfg(feature = "ct1_ef")]
                let mut document_cursor = self
                    .document_cursor(kind)
                    .expect("validated CT1 document-list metadata");
                for (posting_ordinal, posting) in list.iter().enumerate() {
                    #[cfg(feature = "ct1_ef")]
                    let internal_doc = document_cursor
                        .next_checked()
                        .expect("validated CT1 cursor state")
                        .expect("CT1 document stream must match posting count")
                        .1;
                    #[cfg(not(feature = "ct1_ef"))]
                    let internal_doc = posting.doc;
                    let external_doc = self.external_ids[internal_doc as usize];
                    let gap = external_doc - previous_external_doc;
                    #[cfg(not(feature = "ct1_ef"))]
                    let kind = match channel {
                        0 => WinnerKind::Lit(term_id),
                        1 => WinnerKind::Alias(term_id),
                        2 => WinnerKind::Morph(term_id),
                        3 => WinnerKind::Stem(term_id),
                        4 => WinnerKind::Compound(term_id),
                        _ => unreachable!("posting channel is bounded by the frozen schema"),
                    };
                    let impact_bits = self.posting_impact_bits(
                        kind,
                        posting_ordinal,
                        list,
                        posting,
                    );
                    on_posting(
                        channel as u8,
                        term_id,
                        external_doc,
                        gap,
                        impact_bits,
                    );
                    previous_external_doc = external_doc;
                }
            }
        }
    }

    /// IG-01M streaming occurrence census in native namespace/document/term order. The visitor
    /// receives source IDs and borrowed ordered spans; only the layout's required decoder scratch
    /// is retained, so exact comparison need not materialize a second index.
    #[cfg(feature = "ig01m_instrument")]
    pub fn ig01m_visit_occurrence_spans<T>(
        &self,
        mut on_span: T,
    ) -> Result<(), crate::pos_store::CodecError>
    where
        T: FnMut(u8, u64, u32, &[DensePos]),
    {
        let mut scratch = Vec::new();
        for namespace in 0..crate::pos_store::NS_COUNT {
            for doc in 0..self.external_ids.len() {
                let external_id = self.external_ids[doc];
                self.pos
                    .for_each_span(namespace, doc, &mut scratch, &mut |term_id, rows| {
                        on_span(namespace as u8, external_id, term_id, rows);
                    })?;
            }
        }
        Ok(())
    }

    /// IG-01M full P2 stream-header census for the currently compiled layout.
    #[cfg(all(feature = "ig01m_instrument", feature = "idx_p2"))]
    pub fn ig01m_visit_stream_headers<B, H>(
        &self,
        on_block: B,
        on_header: H,
    ) -> Result<(), crate::pos_store::CodecError>
    where
        B: FnMut(crate::pos_store::Ig01mStreamBlock),
        H: FnMut(crate::pos_store::Ig01mStreamHeader),
    {
        self.pos.ig01m_for_each_header(on_block, on_header)
    }

    /// Research: the nested reference layout, when the nested layout is the build's representation.
    #[cfg(not(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2")))]
    pub fn pos_reference(&self) -> Option<&crate::pos_store::NestedIdx> {
        Some(&self.pos)
    }

    #[cfg(any(feature = "idx_p0", feature = "idx_p1", feature = "idx_p2"))]
    pub fn pos_reference(&self) -> Option<&crate::pos_store::NestedIdx> {
        None
    }

    pub fn doc_winners_scores<'a>(
        &self,
        scratch: &'a DenseScratch,
        internal_doc: u32,
        group_count: usize,
    ) -> &'a [f32] {
        let base = internal_doc as usize * scratch.stride;
        // The stride clamp is identical to the fixed-width contract for every valid call (the caller
        // passes the current query's group count) and prevents reads into a neighbouring document.
        &scratch.winners_score[base..base + group_count.min(MAX_GROUPS).min(scratch.stride)]
    }

    /// ROB-00A V2 export (read-only diagnostic): for one document, each group's winner as
    /// (group, namespace code 0..=4, term id, occurrences as (field, pos, seg)).
    /// Reads the winner state and the positional layout only; allocates; does not mutate.
    pub fn doc_winner_positions(
        &self,
        scratch: &DenseScratch,
        internal_doc: u32,
        group_count: usize,
        out: &mut Vec<(usize, u8, u32, Vec<(u16, u32, u16)>)>,
    ) {
        out.clear();
        let di = internal_doc as usize;
        let base = di * scratch.stride;
        let mut buf: Vec<DensePos> = Vec::new();
        for g in 0..group_count.min(MAX_GROUPS).min(scratch.stride) {
            let (ns, tid) = match scratch.kind_at(base + g, g) {
                WinnerKind::None => continue,
                WinnerKind::Lit(t) | WinnerKind::Frag(t) => (0_u8, t),
                WinnerKind::Alias(t) => (1, t),
                WinnerKind::Morph(t) => (2, t),
                WinnerKind::Stem(t) => (3, t),
                WinnerKind::Compound(t) => (4, t),
            };
            let occs = self
                .pos
                .occ(ns as usize, di, tid, &mut buf)
                .expect("positional layout integrity");
            out.push((
                g,
                ns,
                tid,
                occs.iter().map(|p| (p.field, p.pos, p.seg)).collect(),
            ));
        }
    }
}

/// O1 shadow statistics (feature `o1_shadow`).
#[cfg(feature = "o1_shadow")]
#[derive(Debug, Default, Clone, Serialize)]
pub struct O1ShadowStats {
    pub checks: u64,
    pub kind_mismatch: u64,
    pub occupancy_mismatch: u64,
    pub score_mismatch: u64,
    pub qual_mismatch: u64,
    /// First mismatches: (document index, group, code) with code 1 kind, 2 occupancy, 3 score, 4 quality.
    pub examples: Vec<(u32, u32, u32)>,
}

/// O1 counters (feature `o1_counters`).
#[cfg(feature = "o1_counters")]
#[derive(Debug, Default, Clone, Serialize)]
pub struct O1Counters {
    pub compact_queries: u64,
    pub fallback_queries: u64,
    pub compact_writes: u64,
    pub historical_writes: u64,
    pub reclaim_events: u64,
    pub historical_alloc_events: u64,
    pub decodes: std::cell::Cell<u64>,
}

impl DenseScratch {
    /// O1: kind of a slot in the current query. Compact decoding goes through the descriptor.
    #[cfg(not(feature = "o1_compact"))]
    #[inline(always)]
    fn kind_at(&self, slot: usize, _g: usize) -> WinnerKind {
        self.winners_kind[slot]
    }

    #[cfg(feature = "o1_compact")]
    #[inline(always)]
    fn kind_at(&self, slot: usize, g: usize) -> WinnerKind {
        if !self.compact {
            return self.winners_kind[slot];
        }
        let ord = self.winners_ord[slot];
        if ord == 0 {
            WinnerKind::None
        } else {
            #[cfg(feature = "o1_counters")]
            self.o1c.decodes.set(self.o1c.decodes.get() + 1);
            self.desc_kind[self.dec_row(slot, g)][ord as usize - 1]
        }
    }

    /// O1: quality of a slot in the current query. Unmatched slots carry the historical 0.0.
    #[cfg(not(feature = "o1_compact"))]
    #[inline(always)]
    fn qual_at(&self, slot: usize, _g: usize) -> f32 {
        self.winners_qual[slot]
    }

    #[cfg(feature = "o1_compact")]
    #[inline(always)]
    fn qual_at(&self, slot: usize, g: usize) -> f32 {
        if !self.compact {
            return self.winners_qual[slot];
        }
        let ord = self.winners_ord[slot];
        if ord == 0 {
            0.0
        } else {
            self.desc_qual[self.dec_row(slot, g)][ord as usize - 1]
        }
    }

    /// O1: contiguous kind row of one document over the active groups. Compact queries decode
    /// into the caller's stack buffer; historical queries borrow the stored row.
    #[cfg(not(feature = "o1_compact"))]
    #[inline(always)]
    fn kinds_row<'a>(
        &'a self,
        base: usize,
        gc: usize,
        _buf: &'a mut [WinnerKind; MAX_GROUPS],
    ) -> &'a [WinnerKind] {
        &self.winners_kind[base..base + gc]
    }

    #[cfg(feature = "o1_compact")]
    #[inline(always)]
    fn kinds_row<'a>(
        &'a self,
        base: usize,
        gc: usize,
        buf: &'a mut [WinnerKind; MAX_GROUPS],
    ) -> &'a [WinnerKind] {
        if !self.compact {
            return &self.winners_kind[base..base + gc];
        }
        let b = buf;
        for g in 0..gc {
            b[g] = self.kind_at(base + g, g);
        }
        &b[..gc]
    }

    /// O1: first-touch reset of a document's winner state.
    #[cfg(not(feature = "o1_compact"))]
    #[inline(always)]
    fn reset_winners(&mut self, base: usize, gc: usize) {
        self.winners_qual[base..base + gc].fill(0.0);
        self.winners_kind[base..base + gc].fill(WinnerKind::None);
        #[cfg(feature = "o1_shadow")]
        {
            self.sh_score[base..base + gc].fill(0.0);
            self.sh_ord[base..base + gc].fill(0);
        }
    }

    #[cfg(feature = "o1_compact")]
    #[inline(always)]
    fn reset_winners(&mut self, base: usize, gc: usize) {
        if self.compact {
            self.winners_ord[base..base + gc].fill(0);
        } else {
            self.winners_qual[base..base + gc].fill(0.0);
            self.winners_kind[base..base + gc].fill(WinnerKind::None);
        }
        #[cfg(feature = "o1_shadow")]
        {
            self.sh_score[base..base + gc].fill(0.0);
            self.sh_ord[base..base + gc].fill(0);
        }
    }

    /// O1: store the winner of a non-additive transition at `slot`.
    #[cfg(not(feature = "o1_compact"))]
    #[inline(always)]
    fn write_winner(&mut self, slot: usize, _k: usize, q: f32, kind: WinnerKind) {
        self.winners_qual[slot] = q;
        self.winners_kind[slot] = kind;
    }

    #[cfg(feature = "o1_compact")]
    #[inline(always)]
    fn write_winner(&mut self, slot: usize, k: usize, q: f32, kind: WinnerKind) {
        if self.compact {
            // Checked conversion: the ordinal is k + 1 and must fit in u8 (guaranteed by the
            // compile-time capacity assertion; no wrapping cast).
            let ord = u8::try_from(k + 1).expect("O1: expansion ordinal out of range");
            self.winners_ord[slot] = ord;
            #[cfg(feature = "o1_counters")]
            {
                self.o1c.compact_writes += 1;
            }
        } else {
            self.winners_qual[slot] = q;
            self.winners_kind[slot] = kind;
            #[cfg(feature = "o1_counters")]
            {
                self.o1c.historical_writes += 1;
            }
        }
    }

    /// O1 shadow ordinal encoding. Control C1 (feature `o1_defect_c1`) uses an offset of zero.
    #[cfg(feature = "o1_shadow")]
    #[inline(always)]
    fn shadow_encode(k: usize) -> u8 {
        #[cfg(feature = "o1_defect_c1")]
        {
            k as u8
        }
        #[cfg(not(feature = "o1_defect_c1"))]
        {
            u8::try_from(k + 1).expect("O1: shadow ordinal out of range")
        }
    }

    #[cfg(feature = "o1_shadow")]
    #[inline(always)]
    fn shadow_kind(&self, ord: u8, g: usize) -> WinnerKind {
        if ord == 0 {
            WinnerKind::None
        } else {
            self.desc_kind[g][ord as usize - 1]
        }
    }

    /// O1 shadow quality decode. Control C2 (feature `o1_defect_c2`) decodes the first position
    /// with the same kind, which conflates same-kind expansions of different quality.
    #[cfg(feature = "o1_shadow")]
    #[inline(always)]
    fn shadow_qual(&self, ord: u8, g: usize) -> f32 {
        if ord == 0 {
            return 0.0;
        }
        let pos = ord as usize - 1;
        #[cfg(feature = "o1_defect_c2")]
        {
            let kind = self.desc_kind[g][pos];
            for j in 0..MAX_EXPANSIONS {
                if self.desc_kind[g][j] == kind {
                    return self.desc_qual[g][j];
                }
            }
            self.desc_qual[g][pos]
        }
        #[cfg(not(feature = "o1_defect_c2"))]
        {
            self.desc_qual[g][pos]
        }
    }

    /// O1 shadow transition for one posting visit. Uses only shadow state and the descriptor.
    #[cfg(feature = "o1_shadow")]
    #[inline(always)]
    fn shadow_visit(
        &mut self,
        slot: usize,
        k: usize,
        cand_sc: f32,
        kind: WinnerKind,
        additive: bool,
        literal_guard: bool,
    ) {
        let g = slot % MAX_GROUPS;
        let prev_sc = self.sh_score[slot];
        if additive {
            self.sh_score[slot] = prev_sc + cand_sc;
            if self.sh_ord[slot] == 0 {
                self.sh_ord[slot] = Self::shadow_encode(k);
            }
            return;
        }
        if cand_sc > prev_sc {
            if literal_guard {
                let prev_kind = self.shadow_kind(self.sh_ord[slot], g);
                if matches!(kind, WinnerKind::Stem(_)) && matches!(prev_kind, WinnerKind::Lit(_)) {
                    return;
                }
            }
            self.sh_score[slot] = cand_sc;
            self.sh_ord[slot] = Self::shadow_encode(k);
        }
    }

    /// O1 shadow comparison of every touched document at the end of group `gi`.
    #[cfg(feature = "o1_shadow")]
    fn shadow_group_check(&mut self, gi: usize, group_additive: bool) {
        for ti in 0..self.touched.len() {
            let d = self.touched[ti] as usize;
            let slot = d * MAX_GROUPS + gi;
            self.o1s.checks += 1;
            let hk = self.winners_kind[slot];
            let ord = self.sh_ord[slot];
            let sk = self.shadow_kind(ord, gi);
            if hk != sk {
                self.o1s.kind_mismatch += 1;
                if self.o1s.examples.len() < 16 {
                    self.o1s.examples.push((d as u32, gi as u32, 1));
                }
            }
            if matches!(hk, WinnerKind::None) != (ord == 0) {
                self.o1s.occupancy_mismatch += 1;
                if self.o1s.examples.len() < 16 {
                    self.o1s.examples.push((d as u32, gi as u32, 2));
                }
            }
            if self.winners_score[slot].to_bits() != self.sh_score[slot].to_bits() {
                self.o1s.score_mismatch += 1;
                if self.o1s.examples.len() < 16 {
                    self.o1s.examples.push((d as u32, gi as u32, 3));
                }
            }
            if !group_additive
                && self.winners_qual[slot].to_bits() != self.shadow_qual(ord, gi).to_bits()
            {
                self.o1s.qual_mismatch += 1;
                if self.o1s.examples.len() < 16 {
                    self.o1s.examples.push((d as u32, gi as u32, 4));
                }
            }
        }
    }

    /// O1: copy the current query's ordered descriptor (valid until the next query).
    #[cfg(any(feature = "o1_compact", feature = "o1_shadow"))]
    fn desc_fill(&mut self, items: &[GroupItems], gc: usize) {
        for g in 0..gc {
            let it = &items[g];
            for k in 0..it.cnt {
                self.desc_kind[g][k] = it.kinds[k];
                self.desc_qual[g][k] = it.quals[k];
            }
        }
    }

    /// O1: select the storage mode for the current query before any winner write.
    /// Compact mode drops historical arrays left by an earlier fallback query. Fallback mode
    /// (any additive expansion) allocates the historical arrays.
    #[cfg(feature = "o1_compact")]
    fn begin_query_o1(&mut self, items: &[GroupItems], gc: usize, compact: bool) {
        self.desc_fill(items, gc);
        self.w1_begin(gc, compact);
        if compact {
            if !self.winners_kind.is_empty() {
                self.winners_kind = Vec::new();
                self.winners_qual = Vec::new();
                #[cfg(feature = "o1_counters")]
                {
                    self.o1c.reclaim_events += 1;
                }
            }
            self.compact = true;
            #[cfg(feature = "o1_counters")]
            {
                self.o1c.compact_queries += 1;
            }
        } else {
            if self.winners_kind.is_empty() {
                let n = self.doc_stamp.len() * MAX_GROUPS;
                self.winners_kind = vec![WinnerKind::None; n];
                self.winners_qual = vec![0.0; n];
                #[cfg(feature = "o1_counters")]
                {
                    self.o1c.historical_alloc_events += 1;
                }
            }
            self.compact = false;
            #[cfg(feature = "o1_counters")]
            {
                self.o1c.fallback_queries += 1;
            }
        }
    }

    /// W1: addressing stride of the current query. Compact queries address by the prepared
    /// width under `w1_active`; fallback queries and fixed builds keep MAX_GROUPS.
    #[cfg(feature = "o1_compact")]
    fn w1_begin(&mut self, gc: usize, compact: bool) {
        let stride = if compact && cfg!(feature = "w1_active") {
            gc
        } else {
            MAX_GROUPS
        };
        self.stride = stride;
        #[cfg(feature = "w1_shadow")]
        {
            self.w1s_prev = self.w1s_cur;
            self.w1s_cur = gc;
            self.w1s_on = compact;
        }
        #[cfg(feature = "w1_active")]
        self.w1_size(stride, compact);
    }

    /// W1: size the winner arrays for the query stride. H keeps the high-water allocation;
    /// E releases capacity whenever the width shrinks.
    #[cfg(feature = "w1_active")]
    fn w1_size(&mut self, stride: usize, compact: bool) {
        let n = self.doc_stamp.len();
        let reclaim = cfg!(feature = "w1_e");
        if stride != self.w1_alloc_stride {
            self.w1c.width_transitions += 1;
        }
        self.w1c.queries += 1;
        w1_fit(
            &mut self.winners_score,
            n * stride,
            0.0,
            reclaim,
            &mut self.w1c,
        );
        let need_ord = if compact { n * stride } else { 0 };
        w1_fit(&mut self.winners_ord, need_ord, 0u8, reclaim, &mut self.w1c);
        self.w1_alloc_stride = stride;
    }

    /// W1 shadow: base index of document `di` in the active-width shadow arrays. Defect control
    /// `w1_defect_stale` addresses with the previous query's width instead of the current one.
    #[cfg(feature = "w1_shadow")]
    #[inline(always)]
    fn w1s_base(&self, di: usize) -> usize {
        let stride = if cfg!(feature = "w1_defect_stale") {
            self.w1s_prev
        } else {
            self.w1s_cur
        };
        di * stride
    }

    /// W1 shadow: first touch of a document in a query. Defect control `w1_defect_init` skips it.
    #[cfg(feature = "w1_shadow")]
    fn w1s_reset(&mut self, di: usize) {
        if !self.w1s_on || cfg!(feature = "w1_defect_init") {
            return;
        }
        let base = self.w1s_base(di);
        let gc = self.w1s_cur;
        self.sh_score[base..base + gc].fill(0.0);
        self.sh_ord[base..base + gc].fill(0);
    }

    /// W1 shadow transition for one posting visit (independent active-width state).
    #[cfg(feature = "w1_shadow")]
    #[allow(clippy::too_many_arguments)]
    fn w1s_visit(
        &mut self,
        di: usize,
        gi: usize,
        k: usize,
        cand_sc: f32,
        kind: WinnerKind,
        additive: bool,
        literal_guard: bool,
    ) {
        if !self.w1s_on || additive {
            return;
        }
        let s = self.w1s_base(di) + gi;
        let prev_sc = self.sh_score[s];
        if cand_sc > prev_sc {
            if literal_guard {
                let prev_kind = self.shadow_kind(self.sh_ord[s], gi);
                if matches!(kind, WinnerKind::Stem(_)) && matches!(prev_kind, WinnerKind::Lit(_)) {
                    return;
                }
            }
            self.sh_score[s] = cand_sc;
            self.sh_ord[s] = Self::shadow_encode(k);
        }
    }

    /// W1 shadow comparison at the end of group `gi`: every touched document, the authoritative
    /// fixed-width slot against the shadow's active-width slot.
    #[cfg(feature = "w1_shadow")]
    fn w1s_check(&mut self, gi: usize) {
        if !self.w1s_on {
            return;
        }
        for ti in 0..self.touched.len() {
            let d = self.touched[ti] as usize;
            let f = d * MAX_GROUPS + gi;
            let s = self.w1s_base(d) + gi;
            self.w1s.checks += 1;
            let hk = self.kind_at(f, gi);
            let ord = self.sh_ord[s];
            if hk != self.shadow_kind(ord, gi) {
                self.w1s.kind_mismatch += 1;
            }
            if matches!(hk, WinnerKind::None) != (ord == 0) {
                self.w1s.occupancy_mismatch += 1;
            }
            if self.winners_score[f].to_bits() != self.sh_score[s].to_bits() {
                self.w1s.score_mismatch += 1;
            }
            if self.qual_at(f, gi).to_bits() != self.shadow_qual(ord, gi).to_bits() {
                self.w1s.qual_mismatch += 1;
            }
        }
    }

    /// W1 shadow statistics (zero when `w1_shadow` is off).
    pub fn w1s_stats(&self) -> W1ShadowStats {
        #[cfg(feature = "w1_shadow")]
        {
            self.w1s
        }
        #[cfg(not(feature = "w1_shadow"))]
        {
            W1ShadowStats::default()
        }
    }

    /// IDX-COLD-01: bytes held by the positional decoder workspace of this scratch.
    pub fn pos_buf_bytes(&self) -> usize {
        self.pos_buf.capacity() * std::mem::size_of::<DensePos>()
    }

    pub fn navigator_capacity_bytes(&self) -> usize {
        self.nav_cache.capacity_bytes()
    }

    /// W1 observation of the winner-array storage (all builds).
    pub fn w1_storage(&self) -> W1Storage {
        W1Storage {
            docs: self.doc_stamp.len(),
            stride: self.stride,
            score_len: self.winners_score.len(),
            score_capacity: self.winners_score.capacity(),
            ord_len: self.ord_storage().0,
            ord_capacity: self.ord_storage().1,
        }
    }

    /// Length and capacity of the ordinal array (zero when the build has no compact storage).
    #[cfg(feature = "o1_compact")]
    fn ord_storage(&self) -> (usize, usize) {
        (self.winners_ord.len(), self.winners_ord.capacity())
    }

    #[cfg(not(feature = "o1_compact"))]
    fn ord_storage(&self) -> (usize, usize) {
        (0, 0)
    }

    /// W1 counters (zero when `w1_active` is off).
    pub fn w1_counters(&self) -> W1Counters {
        #[cfg(feature = "w1_active")]
        {
            self.w1c
        }
        #[cfg(not(feature = "w1_active"))]
        {
            W1Counters::default()
        }
    }

    /// Descriptor row used by compact decoding. Production uses the explicit group coordinate.
    /// Defect controls: `w1_defect_rem` recovers the group from the slot by remainder (correct only
    /// at stride 32); `w1_defect_off` decodes the next group's descriptor.
    #[cfg(feature = "o1_compact")]
    #[inline(always)]
    fn dec_row(&self, slot: usize, g: usize) -> usize {
        #[cfg(feature = "w1_defect_rem")]
        {
            let _ = g;
            return slot % MAX_GROUPS;
        }
        #[cfg(feature = "w1_defect_off")]
        {
            let _ = slot;
            return (g + 1) % MAX_GROUPS;
        }
        #[cfg(not(any(feature = "w1_defect_rem", feature = "w1_defect_off")))]
        {
            let _ = slot;
            g
        }
    }

    /// O1 shadow-build query start: the historical storage stays authoritative.
    #[cfg(all(feature = "o1_shadow", not(feature = "o1_compact")))]
    fn begin_query_o1(&mut self, items: &[GroupItems], gc: usize, _compact: bool) {
        self.desc_fill(items, gc);
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum CandidatePoolPolicy {
    /// Reproduce the historical pool cap derived from the requested menu depth.
    LegacyForMenuDepth(usize),
    /// Use an explicitly frozen candidate cap, independent of menu depth.
    ExactLimit(usize),
    /// Score every candidate admitted by the retrieval layer.
    Exhaustive,
}

/// Runs ONE complete E2E query under the specified `ExecMode` cleanly using reused buffers.
#[allow(clippy::too_many_arguments)]
pub fn run_mode_e2e_one(
    mode: ExecMode,
    didx: &DenseIndex,
    scratch: &mut DenseScratch,
    query_text: &str,
    alts: &[Vec<SpanWitness>],
    foils: &[SemanticFoil],
    corpus: &HashMap<u64, &PassageRecord>,
    tok_counts: &HashMap<u64, usize>,
    pkt: &AtlasPacket,
    out_ids: &mut Vec<u64>,
    scores_by_id: &mut HashMap<u64, f64>,
    group_strengths: &mut HashMap<u64, Vec<f32>>,
    pool_ids: &mut Vec<u64>,
    out_packed: &mut Vec<u64>,
) -> Option<DirectPackSummary> {
    let gcount = didx
        .search_into(query_text, pkt.primary_depth, scratch, out_ids)
        .ok()?;
    let uses_m01_pack = didx.cfg.m01_pack_alpha.is_some() && didx.cfg.m01_pack_beta.is_some();
    match mode {
        ExecMode::BaselineMaterialized => {
            didx.extract_pool_evidence(scratch, gcount, scores_by_id, group_strengths, pool_ids);
            let p: ArmPackOutcome =
                if let (Some(a), Some(b)) = (didx.cfg.m01_pack_alpha, didx.cfg.m01_pack_beta) {
                    pack_cost_normalized_density(
                        out_ids,
                        scores_by_id,
                        group_strengths,
                        alts,
                        foils,
                        corpus,
                        tok_counts,
                        pkt.item_budget,
                        pkt.byte_budget,
                        pkt.token_budget,
                        a,
                        b,
                    )
                } else {
                    pack_greedy(
                        out_ids,
                        alts,
                        foils,
                        corpus,
                        tok_counts,
                        pkt.item_budget,
                        pkt.byte_budget,
                        pkt.token_budget,
                    )
                };
            out_packed.clear();
            out_packed.extend_from_slice(&p.packed_text);
            Some(DirectPackSummary {
                used_bytes: p.used_bytes,
                used_tokens: p.used_tokens,
                complete: p.complete,
                n_foils_packed: p.n_foils_packed,
                n_stale_packed: p.n_stale_packed,
                stale_evidence_excluded: p.stale_evidence_excluded,
            })
        }
        ExecMode::DeadExtractionElim => {
            let p: ArmPackOutcome = if uses_m01_pack {
                didx.extract_menu_evidence(scratch, gcount, scores_by_id, group_strengths);
                let a = didx.cfg.m01_pack_alpha.unwrap();
                let b = didx.cfg.m01_pack_beta.unwrap();
                pack_cost_normalized_density(
                    out_ids,
                    scores_by_id,
                    group_strengths,
                    alts,
                    foils,
                    corpus,
                    tok_counts,
                    pkt.item_budget,
                    pkt.byte_budget,
                    pkt.token_budget,
                    a,
                    b,
                )
            } else {
                pack_greedy(
                    out_ids,
                    alts,
                    foils,
                    corpus,
                    tok_counts,
                    pkt.item_budget,
                    pkt.byte_budget,
                    pkt.token_budget,
                )
            };
            out_packed.clear();
            out_packed.extend_from_slice(&p.packed_text);
            Some(DirectPackSummary {
                used_bytes: p.used_bytes,
                used_tokens: p.used_tokens,
                complete: p.complete,
                n_foils_packed: p.n_foils_packed,
                n_stale_packed: p.n_stale_packed,
                stale_evidence_excluded: p.stale_evidence_excluded,
            })
        }
        ExecMode::DirectDenseScratch => Some(didx.pack_direct_into(
            scratch,
            gcount,
            alts,
            foils,
            pkt.item_budget,
            pkt.byte_budget,
            pkt.token_budget,
            out_packed,
        )),
    }
}

fn ordered_frac_slice(fpg: &[(u32, u16, u64)], kinds: &[WinnerKind]) -> f32 {
    let mut seq = [0_usize; MAX_GROUPS];
    let mut n = 0_usize;
    for (g, &k) in kinds.iter().enumerate() {
        if !matches!(k, WinnerKind::None) {
            seq[n] = g;
            n += 1;
        }
    }
    if n <= 1 {
        return 1.0;
    }
    let mut ord = 0_usize;
    let mut cursor = 0_usize;
    for wi in 0..n {
        let mask = 1_u64 << seq[wi];
        if let Some(off) = fpg[cursor..].iter().position(|it| it.2 & mask != 0) {
            cursor += off + 1;
            ord += 1;
        }
    }
    ord as f32 / n as f32
}

fn exact_phrase_slice(fpg: &[(u32, u16, u64)], total_groups: usize) -> bool {
    let mut prev_pos: Option<u32> = None;
    let mut matched = 0_usize;
    for &(pos, _, mask) in fpg {
        if matched > 0 && prev_pos.is_none_or(|p| p + 1 != pos) {
            matched = 0;
        }
        if mask & (1_u64 << matched) != 0 {
            matched += 1;
            if matched == total_groups {
                return true;
            }
        } else if mask & 1_u64 != 0 {
            matched = 1;
        } else {
            matched = 0;
        }
        prev_pos = Some(pos);
    }
    false
}

fn check_passive(
    fpg: &[(u32, u16, u64)],
    helpers: &[DenseHelper],
    field: u16,
    group_count: usize,
    max_win: u32,
    bonus: f32,
) -> Option<f32> {
    if group_count < 3 {
        return None;
    }
    for h_aux in helpers
        .iter()
        .filter(|h| h.field == field && h.kind == HelperKind::AuxCopula)
    {
        let Some(v_occ) = fpg
            .iter()
            .find(|x| x.1 == h_aux.seg && x.0 > h_aux.pos && x.0 <= h_aux.pos + 2)
        else {
            continue;
        };
        let Some(h_by) = helpers.iter().find(|h| {
            h.field == field
                && h.seg == h_aux.seg
                && h.kind == HelperKind::ByPrep
                && h.pos > v_occ.0
                && h.pos <= v_occ.0 + 2
        }) else {
            continue;
        };
        let Some(pat_occ) = fpg
            .iter()
            .rev()
            .find(|x| x.1 == h_aux.seg && x.0 < h_aux.pos && h_aux.pos - x.0 <= 3)
        else {
            continue;
        };
        let Some(ag_occ) = fpg
            .iter()
            .find(|x| x.1 == h_aux.seg && x.0 > h_by.pos && x.0 - h_by.pos <= 3)
        else {
            continue;
        };
        if ag_occ.0 - pat_occ.0 > max_win {
            continue;
        }
        let pat_g = pat_occ.2.trailing_zeros() as usize;
        let v_g = v_occ.2.trailing_zeros() as usize;
        let ag_g = ag_occ.2.trailing_zeros() as usize;
        if ag_g < v_g && v_g < pat_g {
            return Some(bonus);
        }
        if pat_g < v_g && v_g < ag_g {
            return Some(0.5);
        }
    }
    None
}

// ---------------------------------------------------------------------------------------------
// O1 closeout (test-only). Drives the production compact representation functions directly:
// ordinal write (`write_winner`), descriptor fill (`desc_fill`), query mode (`begin_query_o1`),
// first-touch reset (`reset_winners`) and decode (`kind_at`, `qual_at`). Compiled only under
// `cfg(test)`; the retrieval code above this module is unchanged.
// ---------------------------------------------------------------------------------------------
#[cfg(all(test, feature = "o1_compact", not(feature = "w1_active")))]
mod o1_repr_tests {
    use super::*;

    struct Lcg(u64);
    impl Lcg {
        fn next(&mut self) -> u64 {
            self.0 = self
                .0
                .wrapping_mul(6_364_136_223_846_793_005)
                .wrapping_add(1_442_695_040_888_963_407);
            self.0 >> 33
        }
        fn unit(&mut self) -> f32 {
            (self.next() % 1_000_000) as f32 / 1_000_000.0 + 0.05
        }
    }

    /// C2 control decode (defect instrument): kind-only lookup returns the quality of the first
    /// expansion of the same kind, ignoring which position actually won.
    fn c2_decode(s: &DenseScratch, slot: usize, items: &GroupItems) -> f32 {
        let kind = s.kind_at(slot, (slot) % MAX_GROUPS);
        if matches!(kind, WinnerKind::None) {
            return 0.0;
        }
        for j in 0..items.cnt {
            if items.kinds[j] == kind {
                return items.quals[j];
            }
        }
        0.0
    }

    /// Non-additive transition rule of the scoring loop: a visit writes when its candidate score
    /// strictly exceeds the stored score. Historical truth and compact storage follow this rule.
    #[allow(clippy::too_many_arguments)]
    fn transition(
        s: &mut DenseScratch,
        slot: usize,
        k: usize,
        impact: f32,
        q: f32,
        kind: WinnerKind,
        score: &mut f32,
        hist_kind: &mut WinnerKind,
        hist_qual: &mut f32,
    ) {
        let cand = impact * q;
        if cand > *score {
            *score = cand;
            *hist_kind = kind;
            *hist_qual = q;
            s.write_winner(slot, k, q, kind);
        }
    }

    /// Production item sets. Ordinary tokens yield at most one item per kind (Lit, Alias, Morph,
    /// Stem). Compound groups yield the surface item (1.00) before the identity item (0.95) for the
    /// same compound id, as in the production push order. Additive fragments are excluded because
    /// the compact path never receives them.
    fn production_group(rng: &mut Lcg, reversed_compound: bool) -> GroupItems {
        let mut it = GroupItems::EMPTY;
        if rng.next() % 3 == 0 {
            let cid = (rng.next() % 50) as u32;
            let surface = rng.next() % 4 != 0;
            let identity = rng.next() % 4 != 0 || !surface;
            if reversed_compound {
                if identity {
                    assert!(it.push(WinnerKind::Compound(cid), 0.95, false));
                }
                if surface {
                    assert!(it.push(WinnerKind::Compound(cid), 1.0, false));
                }
            } else {
                if surface {
                    assert!(it.push(WinnerKind::Compound(cid), 1.0, false));
                }
                if identity {
                    assert!(it.push(WinnerKind::Compound(cid), 0.95, false));
                }
            }
        } else {
            if rng.next() % 2 == 0 {
                assert!(it.push(WinnerKind::Lit((rng.next() % 40) as u32), 1.0, false));
            }
            if rng.next() % 3 == 0 {
                assert!(it.push(WinnerKind::Alias((rng.next() % 40) as u32), 0.85, false));
            }
            if rng.next() % 3 == 0 {
                assert!(it.push(WinnerKind::Morph((rng.next() % 40) as u32), 0.80, false));
            }
            if rng.next() % 3 == 0 {
                assert!(it.push(WinnerKind::Stem((rng.next() % 40) as u32), 0.80, false));
            }
        }
        it
    }

    /// Runs random queries through the production compact functions and an explicit historical
    /// model. Returns (slots compared, ordinal decode mismatches, C2 decode mismatches,
    /// identity-won slots, groups with a same-kind pair).
    fn run_trials(
        trials: usize,
        seed: u64,
        reversed_compound: bool,
    ) -> (u64, u64, u64, u64, u64, u64) {
        let mut rng = Lcg(seed);
        let (mut slots, mut ord_mm, mut c2_mm, mut id_won, mut id_surface, mut pairs) =
            (0u64, 0u64, 0u64, 0u64, 0u64, 0u64);
        let n_docs = 8usize;
        for _ in 0..trials {
            let gc = 1 + (rng.next() % 4) as usize;
            let mut all = vec![GroupItems::EMPTY; MAX_GROUPS];
            for g in 0..gc {
                all[g] = production_group(&mut rng, reversed_compound);
                let n = all[g].cnt;
                if (0..n).any(|a| (a + 1..n).any(|b| all[g].kinds[a] == all[g].kinds[b])) {
                    pairs += 1;
                }
            }
            let mut s = DenseScratch::with_capacity(n_docs, 1);
            s.begin_query_o1(&all, gc, true);
            let mut score = vec![0.0f32; n_docs * MAX_GROUPS];
            let mut hk = vec![WinnerKind::None; n_docs * MAX_GROUPS];
            let mut hq = vec![0.0f32; n_docs * MAX_GROUPS];
            for d in 0..n_docs {
                let base = d * MAX_GROUPS;
                s.reset_winners(base, gc);
                for g in 0..gc {
                    let slot = base + g;
                    // One impact per (document, group) for compound items: the surface and
                    // identity items read the same postings in production, so they share impact.
                    let shared = rng.unit();
                    for k in 0..all[g].cnt {
                        let imp = if matches!(all[g].kinds[k], WinnerKind::Compound(_)) {
                            shared
                        } else {
                            rng.unit()
                        };
                        let (kind, q) = (all[g].kinds[k], all[g].quals[k]);
                        transition(
                            &mut s,
                            slot,
                            k,
                            imp,
                            q,
                            kind,
                            &mut score[slot],
                            &mut hk[slot],
                            &mut hq[slot],
                        );
                    }
                }
            }
            for d in 0..n_docs {
                for g in 0..gc {
                    let slot = d * MAX_GROUPS + g;
                    slots += 1;
                    if matches!(hk[slot], WinnerKind::None) {
                        if !matches!(s.kind_at(slot, (slot) % MAX_GROUPS), WinnerKind::None)
                            || s.qual_at(slot, (slot) % MAX_GROUPS) != 0.0
                        {
                            ord_mm += 1;
                        }
                        continue;
                    }
                    if !(s.kind_at(slot, (slot) % MAX_GROUPS) == hk[slot])
                        || s.qual_at(slot, (slot) % MAX_GROUPS).to_bits() != hq[slot].to_bits()
                    {
                        ord_mm += 1;
                    }
                    if c2_decode(&s, slot, &all[g]).to_bits() != hq[slot].to_bits() {
                        c2_mm += 1;
                    }
                    if matches!(hk[slot], WinnerKind::Compound(_)) && hq[slot] == 0.95 {
                        id_won += 1;
                        let surface_present = (0..all[g].cnt).any(|j| {
                            matches!(all[g].kinds[j], WinnerKind::Compound(_))
                                && all[g].quals[j] == 1.0
                        });
                        if surface_present {
                            id_surface += 1;
                        }
                    }
                }
            }
        }
        (slots, ord_mm, c2_mm, id_won, id_surface, pairs)
    }

    fn fill_set() -> GroupItems {
        let mut g = GroupItems::EMPTY;
        let v = [
            (WinnerKind::Lit(0), 1.0f32),
            (WinnerKind::Alias(u32::MAX), 0.85),
            (WinnerKind::Morph(2), 0.80),
            (WinnerKind::Stem(3), 0.80),
            (WinnerKind::Compound(4), 1.0),
            (WinnerKind::Frag(5), 0.85),
            (WinnerKind::Lit(u32::MAX - 1), 0.5),
            (WinnerKind::Compound(4), 0.95),
            (WinnerKind::Stem(7), 0.7),
            (WinnerKind::Lit(9), 0.3),
        ];
        for (k, q) in v {
            assert!(g.push(k, q, false));
        }
        g
    }

    #[test]
    fn expansion_capacity_boundary() {
        let mut g = GroupItems::EMPTY;
        for i in 0..MAX_EXPANSIONS {
            assert!(g.push(WinnerKind::Lit(i as u32), 1.0, false));
        }
        assert!(
            !g.push(WinnerKind::Lit(99), 1.0, false),
            "11th expansion must be refused"
        );
        assert_eq!(g.cnt, MAX_EXPANSIONS);
        assert!(MAX_EXPANSIONS <= u8::MAX as usize);
        println!(
            "O1_CLOSEOUT {{\"test\":\"expansion_capacity_boundary\",\"max_expansions\":{},\"ordinal_max\":{},\"refused_11th\":true}}",
            MAX_EXPANSIONS, MAX_EXPANSIONS
        );
    }

    #[test]
    fn ordinal_encode_decode_boundaries() {
        let g = fill_set();
        assert_eq!(g.cnt, MAX_EXPANSIONS);
        let mut s = DenseScratch::with_capacity(2, 1);
        s.begin_query_o1(&[g], 1, true);
        // Unmatched slot: ordinal 0 decodes to None and quality 0.0.
        s.reset_winners(0, 1);
        assert!(matches!(s.kind_at(0, (0) % MAX_GROUPS), WinnerKind::None));
        assert_eq!(s.qual_at(0, (0) % MAX_GROUPS).to_bits(), 0.0f32.to_bits());
        // Every ordinal 1..=MAX_EXPANSIONS: encode, store, decode kind and quality exactly.
        for k in 0..MAX_EXPANSIONS {
            s.reset_winners(0, 1);
            s.write_winner(0, k, g.quals[k], g.kinds[k]);
            assert_eq!(s.winners_ord[0] as usize, k + 1, "ordinal of position {k}");
            assert!(
                s.kind_at(0, (0) % MAX_GROUPS) == g.kinds[k],
                "kind at position {k}"
            );
            assert_eq!(
                s.qual_at(0, (0) % MAX_GROUPS).to_bits(),
                g.quals[k].to_bits(),
                "quality at position {k}"
            );
        }
        // Second document: slot 32 decodes through group 0's descriptor row.
        s.reset_winners(MAX_GROUPS, 1);
        s.write_winner(MAX_GROUPS, 9, g.quals[9], g.kinds[9]);
        assert!(s.kind_at(MAX_GROUPS, (MAX_GROUPS) % MAX_GROUPS) == g.kinds[9]);
        // Last group index (31): descriptor row 31 is used.
        let mut all = vec![GroupItems::EMPTY; MAX_GROUPS];
        all[31] = g;
        let mut s31 = DenseScratch::with_capacity(1, MAX_GROUPS);
        s31.begin_query_o1(&all, MAX_GROUPS, true);
        s31.reset_winners(31, 1);
        s31.write_winner(31, 7, g.quals[7], g.kinds[7]);
        assert!(s31.kind_at(31, (31) % MAX_GROUPS) == g.kinds[7]);
        assert_eq!(
            s31.qual_at(31, (31) % MAX_GROUPS).to_bits(),
            g.quals[7].to_bits()
        );
        println!(
            "O1_CLOSEOUT {{\"test\":\"ordinal_encode_decode_boundaries\",\"ordinals_checked\":{},\"unmatched_decodes_none\":true,\"doc1_group0_row\":true,\"group31_row\":true}}",
            MAX_EXPANSIONS
        );
    }

    #[test]
    fn production_ordered_transitions_are_exact_and_c2_not_reached() {
        let (slots, ord_mm, c2_mm, id_won, id_surface, pairs) =
            run_trials(4000, 0x9E37_79B9_7F4A_7C15, false);
        println!(
            "O1_CLOSEOUT {{\"test\":\"production_order\",\"slots\":{slots},\"ordinal_mismatches\":{ord_mm},\"c2_mismatches\":{c2_mm},\"identity_won_slots\":{id_won},\"identity_won_while_surface_present\":{id_surface},\"same_kind_pair_groups\":{pairs}}}"
        );
        assert_eq!(ord_mm, 0, "compact decode must equal historical storage");
        assert!(
            pairs > 0,
            "generator must produce same-kind pairs with different quality"
        );
        assert_eq!(
            id_surface, 0,
            "identity (0.95) never wins while a surface (1.00) position is present"
        );
        assert_eq!(c2_mm, 0, "C2 is not reached under production item order");
    }

    #[test]
    fn reversed_order_c2_sensitivity_and_exact_decode() {
        let (slots, ord_mm, c2_mm, id_won, id_surface, pairs) =
            run_trials(4000, 0x1234_5678_9ABC_DEF1, true);
        println!(
            "O1_CLOSEOUT {{\"test\":\"reversed_order_sensitivity\",\"slots\":{slots},\"ordinal_mismatches\":{ord_mm},\"c2_mismatches\":{c2_mm},\"identity_won_slots\":{id_won},\"identity_won_while_surface_present\":{id_surface},\"same_kind_pair_groups\":{pairs}}}"
        );
        assert_eq!(ord_mm, 0, "ordinal decode stays exact under any item order");
        assert!(
            c2_mm > 0,
            "C2 instrument must fire when a later same-kind position wins"
        );
    }

    #[test]
    fn c2_direct_sensitivity_on_production_decode() {
        // State no production order produces: the identity position (0.95) wins over the surface
        // position (1.00) of the same kind, written through the production write function.
        let mut g = GroupItems::EMPTY;
        assert!(g.push(WinnerKind::Compound(7), 1.0, false));
        assert!(g.push(WinnerKind::Compound(7), 0.95, false));
        let all = vec![g; MAX_GROUPS];
        let mut s = DenseScratch::with_capacity(1, MAX_GROUPS);
        s.begin_query_o1(&all, 1, true);
        s.reset_winners(0, 1);
        s.write_winner(0, 1, 0.95, WinnerKind::Compound(7));
        let production = s.qual_at(0, (0) % MAX_GROUPS);
        let c2 = c2_decode(&s, 0, &g);
        println!(
            "O1_CLOSEOUT {{\"test\":\"c2_direct\",\"true_quality\":{production},\"c2_quality\":{c2},\"detected\":{}}}",
            production.to_bits() != c2.to_bits()
        );
        assert_eq!(
            production.to_bits(),
            0.95f32.to_bits(),
            "production decode is exact"
        );
        assert_eq!(
            c2.to_bits(),
            1.0f32.to_bits(),
            "C2 decodes the first same-kind position"
        );
    }
}

// ---------------------------------------------------------------------------------------------
// W1 focused closure (test-only): active-width addressing at widths 1, 16, 31 and 32.
// ---------------------------------------------------------------------------------------------
#[cfg(all(test, feature = "w1_active"))]
mod w1_repr_tests {
    use super::*;

    fn fill_set() -> GroupItems {
        let mut g = GroupItems::EMPTY;
        let v = [
            (WinnerKind::Lit(0), 1.0f32),
            (WinnerKind::Alias(7), 0.85),
            (WinnerKind::Morph(2), 0.80),
            (WinnerKind::Stem(3), 0.80),
            (WinnerKind::Compound(4), 1.0),
            (WinnerKind::Frag(5), 0.85),
            (WinnerKind::Lit(9), 0.5),
            (WinnerKind::Compound(4), 0.95),
            (WinnerKind::Stem(7), 0.7),
            (WinnerKind::Lit(11), 0.3),
        ];
        for (k, q) in v {
            assert!(g.push(k, q, false));
        }
        g
    }

    /// Last document and last group of each width address the correct row, and writes do not
    /// disturb the neighbouring documents or groups. Widths 1, 16, 31 and 32 are exercised, with
    /// width transitions 1 -> 32 -> 1 and 8 -> 16 -> 8 on one workspace.
    #[test]
    fn last_document_and_last_group_addressing_across_widths() {
        let n_docs = 3usize;
        let mut s = DenseScratch::with_capacity(n_docs, 1);
        let sequence = [1usize, 32, 1, 8, 16, 8, 31, 32, 16, 1];
        for &gc in &sequence {
            let mut all = vec![GroupItems::EMPTY; gc];
            for g in 0..gc {
                all[g] = fill_set();
            }
            s.begin_query_o1(&all, gc, true);
            assert_eq!(s.stride, gc, "addressing stride is the prepared width");
            for d in 0..n_docs {
                s.reset_winners(d * gc, gc);
            }
            let (d, g) = (n_docs - 1, gc - 1);
            let slot = d * gc + g;
            s.write_winner(slot, 9, fill_set().quals[9], fill_set().kinds[9]);
            assert!(
                s.kind_at(slot, g) == fill_set().kinds[9],
                "last doc, last group decodes at width {gc}"
            );
            assert_eq!(s.qual_at(slot, g).to_bits(), fill_set().quals[9].to_bits());
            if gc > 1 {
                // previous group of the same document, and last group of the previous document: untouched
                assert!(
                    matches!(s.kind_at(slot - 1, g - 1), WinnerKind::None),
                    "neighbour group stays unmatched"
                );
                assert!(
                    matches!(s.kind_at((d - 1) * gc + g, g), WinnerKind::None),
                    "neighbour document stays unmatched"
                );
            }
            println!("W1_REPR {{\"test\":\"last_doc_last_group\",\"width\":{gc},\"slot\":{slot}}}");
        }
    }
}

#[cfg(all(test, feature = "ig01m_instrument"))]
mod ig01m_census_controls {
    use super::*;
    use crate::engine::VariantConfig;
    use crate::pack_eval::PassageRecord;

    fn passage(id: u64) -> PassageRecord {
        PassageRecord {
            id,
            title: String::new(),
            text: "alpha beta".to_string(),
            attachment_bytes: 0,
            validity_from_ms: None,
            validity_to_ms: None,
            revision_group: None,
            is_stale_revision: false,
        }
    }

    #[cfg(not(feature = "idx_p2_alchemist"))]
    #[test]
    fn ig01m_posting_export_preserves_channels_ids_gaps_df_and_exact_impact_bits() {
        let docs = [passage(101), passage(205), passage(999)];
        let mut index = DenseIndex::build(&docs, true, VariantConfig::incumbent());
        index.external_ids = vec![101, 205, 999];
        index.lit_df = vec![2];
        index.lit_postings = vec![vec![
            DensePosting::with_impact(0, f32::from_bits(0x0000_0000)),
            DensePosting::with_impact(2, f32::from_bits(0x8000_0000)),
        ]];
        index.alias_postings = vec![vec![DensePosting::with_impact(
            1, f32::from_bits(0x3f80_0001),
        )]];
        index.morph_postings = vec![Vec::new()];
        index.stem_postings = vec![vec![DensePosting::with_impact(
            1, f32::from_bits(0xbf80_0000),
        )]];
        index.compound_postings = vec![vec![
            DensePosting::with_impact(0, f32::from_bits(0x3f00_0000)),
            DensePosting::with_impact(2, f32::from_bits(0x3f00_0000)),
        ]];
        #[cfg(feature = "ct1_ef")]
        {
            index.lit_doc_ids = crate::doc_id_ef::EliasFanoChannel::from_lists(
                vec![vec![0, 2]], 3,
            )
            .unwrap();
            index.alias_doc_ids = vec![vec![1]];
            index.morph_doc_ids = vec![vec![]];
            index.stem_doc_ids = crate::doc_id_ef::EliasFanoChannel::from_lists(
                vec![vec![1]], 3,
            )
            .unwrap();
            index.compound_doc_ids = vec![vec![0, 2]];
        }

        let mut terms = Vec::new();
        let mut postings = Vec::new();
        index.ig01m_visit_postings(
            |channel, term, _text, df, stored_df| terms.push((channel, term, df, stored_df)),
            |channel, term, doc, gap, bits| postings.push((channel, term, doc, gap, bits)),
        );

        assert_eq!(
            terms,
            vec![
                (0, 0, 2, Some(2)),
                (1, 0, 1, None),
                (2, 0, 0, None),
                (3, 0, 1, None),
                (4, 0, 2, None),
            ]
        );
        assert_eq!(
            postings,
            vec![
                (0, 0, 101, 101, 0x0000_0000),
                (0, 0, 999, 898, 0x8000_0000),
                (1, 0, 205, 205, 0x3f80_0001),
                (3, 0, 205, 205, 0xbf80_0000),
                (4, 0, 101, 101, 0x3f00_0000),
                (4, 0, 999, 898, 0x3f00_0000),
            ]
        );
    }

    #[test]
    fn atlas_external_identity_lookup_preserves_sparse_ids_and_unknowns() {
        let mut first = passage(101);
        first.text = "alpha".to_string();
        first.attachment_bytes = 1;
        let mut second = passage(205);
        second.attachment_bytes = 2;
        let mut third = passage(999);
        third.text = "alpha beta gamma".to_string();
        third.attachment_bytes = 3;
        third.is_stale_revision = true;
        let index = DenseIndex::build(&[first, second, third], true, VariantConfig::incumbent());

        assert_eq!(index.doc_meta_for_external(101), Some((5, 1, 1, false)));
        assert_eq!(index.doc_meta_for_external(205), Some((10, 2, 2, false)));
        assert_eq!(index.doc_meta_for_external(999), Some((16, 3, 3, true)));
        for unknown in [0, 100, 102, 204, 206, 1_000, u64::MAX] {
            assert_eq!(index.doc_meta_for_external(unknown), None, "external id {unknown}");
        }
    }

    #[cfg(all(feature = "ct1_ef", feature = "idx_p2_alchemist"))]
    #[test]
    fn atlas_cv3_channel_boundary_control_preserves_ids_and_exact_palette_bits() {
        let docs = [passage(101), passage(205), passage(999)];
        let mut index = DenseIndex::build(&docs, true, VariantConfig::incumbent());
        index.external_ids = vec![101, 205, 999];
        index.lit_df = vec![2];
        index.lit_postings = vec![vec![
            DensePosting::with_impact(0, f32::from_bits(0x0000_0000)),
            DensePosting::with_impact(2, f32::from_bits(0x8000_0000)),
        ]];
        index.alias_postings = vec![vec![DensePosting::with_impact(
            1,
            f32::from_bits(0x3f80_0001),
        )]];
        index.morph_postings = vec![Vec::new()];
        index.stem_postings = vec![vec![DensePosting::with_impact(
            1,
            f32::from_bits(0xbf80_0000),
        )]];
        index.compound_postings = vec![vec![
            DensePosting::with_impact(0, f32::from_bits(0x3f00_0000)),
            DensePosting::with_impact(2, f32::from_bits(0x3f00_0000)),
        ]];
        index.lit_doc_ids = crate::doc_id_ef::EliasFanoChannel::from_lists(
            vec![vec![0, 2]], 3,
        )
        .unwrap();
        index.alias_doc_ids = vec![vec![1]];
        index.morph_doc_ids = vec![vec![]];
        index.stem_doc_ids = vec![vec![1]];
        index.compound_doc_ids = vec![vec![0, 2]];
        index.impact_store = ImpactStore::new([
            ImpactChannel::from_rows(vec![vec![0x0000_0000, 0x8000_0000]]).unwrap(),
            ImpactChannel::from_rows(vec![vec![0x3f80_0001]]).unwrap(),
            ImpactChannel::from_rows(vec![vec![]]).unwrap(),
            ImpactChannel::from_rows(vec![vec![0xbf80_0000]]).unwrap(),
            ImpactChannel::from_rows(vec![vec![0x3f00_0000, 0x3f00_0000]]).unwrap(),
        ]);

        let mut terms = Vec::new();
        let mut postings = Vec::new();
        index.ig01m_visit_postings(
            |channel, term, _text, df, stored_df| terms.push((channel, term, df, stored_df)),
            |channel, term, doc, gap, bits| postings.push((channel, term, doc, gap, bits)),
        );

        assert_eq!(
            terms,
            vec![
                (0, 0, 2, Some(2)),
                (1, 0, 1, None),
                (2, 0, 0, None),
                (3, 0, 1, None),
                (4, 0, 2, None),
            ]
        );
        assert_eq!(
            postings,
            vec![
                (0, 0, 101, 101, 0x0000_0000),
                (0, 0, 999, 898, 0x8000_0000),
                (1, 0, 205, 205, 0x3f80_0001),
                (3, 0, 205, 205, 0xbf80_0000),
                (4, 0, 101, 101, 0x3f00_0000),
                (4, 0, 999, 898, 0x3f00_0000),
            ]
        );
    }

    #[test]
    fn ig01m_runtime_query_path_emits_ordered_access_events_and_reconciles() {
        let docs = [passage(101), passage(205), passage(999)];
        let index = DenseIndex::build(&docs, true, VariantConfig::incumbent());
        let mut scratch = index.new_scratch();
        let mut output = Vec::new();
        let query_digest = [0xa5; 32];
        crate::pos_store::counters::reset();
        crate::pos_store::ig01m_trace_begin_query(1, 0, query_digest).unwrap();
        let candidate_count = index
            .search_into("alpha beta", 24, &mut scratch, &mut output)
            .unwrap();
        let events = crate::pos_store::ig01m_trace_end_query().unwrap();

        assert!(candidate_count > 0);
        assert!(
            !events.is_empty(),
            "the high-level runtime must expose its native positional reads"
        );
        assert!(events
            .iter()
            .all(|event| event.query_seq == 0 && event.query_digest == query_digest));
        assert!(events
            .iter()
            .enumerate()
            .all(|(i, event)| event.operation_seq == i as u32));
        assert!(events
            .iter()
            .all(|event| event.doc < docs.len() as u32 && event.namespace < 5));
        assert!(events.iter().all(|event| event.parent_event.is_none()));

        let mut event_totals = [0_u64; 4];
        for event in &events {
            event_totals[0] += event.materialized_spans;
            event_totals[1] += event.materialized_occurrences;
            event_totals[2] += event.payload_bytes_accessed;
            event_totals[3] += event.header_visits;
        }
        assert_eq!(event_totals, crate::pos_store::counters::snapshot());
    }
}
