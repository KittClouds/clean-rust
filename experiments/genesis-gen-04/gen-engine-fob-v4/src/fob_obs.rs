//! FOB-0B M1 observation sink (caller-owned, default off).
//!
//! The sink records copies of engine values after the engine has computed them. It never feeds a value
//! back into retrieval. Fields that a profile does not compute are `None` (never a zero placeholder).
//! Document references are internal indices until mapped by `GenEngine::fob_external_view`.

/// Per query group, as computed by the active profile.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct FobGroupObs {
    pub index: u32,
    /// True when the group has no lexical, alias or morph item in the corpus (corpus expansion absent).
    pub is_oov: bool,
    /// Expansion items attached to the group (0 for an OOV group).
    pub item_count: u32,
    /// Rarity term ln(1 + (N - df + 0.5)/(df + 0.5)) computed for the group (0 when no items).
    pub rarity: f32,
    /// Normalized weight used for the admission coverage accumulation.
    pub r_norm: f32,
    /// Uniform frozen weight (1 / group_count when idf_blend = 0).
    pub r_uniform: f32,
    /// Visible-only weight; `None` when the profile does not compute it (frozen Gen).
    pub r_visible: Option<f32>,
}

/// Per touched document, after the scoring traversal.
#[derive(Clone, Debug, Default, PartialEq)]
pub struct FobTouchObs {
    pub doc: u32,
    /// Coverage accumulated with `r_norm` (before the [0,1] clip).
    pub cov_weight: f32,
    /// Coverage accumulated with the uniform weight; `None` for frozen profiles that do not accumulate it.
    pub cov_uniform: Option<f32>,
    /// Coverage accumulated with the visible weight; `None` for frozen profiles.
    pub cov_visible: Option<f32>,
    /// Lexical score (sum over groups of the winner impact).
    pub lexical: f32,
    /// Number of groups with a winner for this document.
    pub matched_groups: u32,
    /// Smallest document frequency among the winners; `None` when no winner exists.
    pub min_winner_df: Option<u32>,
}

/// One structurally scored pool entry, in the engine's final pre-menu order.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct FobPoolEntry {
    pub doc: u32,
    /// Acquisition tier after backfill (0 tier 1, 1 tier 2); `None` for profiles without tiers.
    pub tier: Option<u8>,
    /// Final structural score as computed (f64, before any metadata discount).
    pub final_score: f64,
}

/// One coherence evaluation for one (candidate, field) pair that the engine actually computed.
#[derive(Clone, Copy, Debug, Default, PartialEq)]
pub struct FobCohObs {
    pub doc: u32,
    pub field: u8,
    pub f_cov: f32,
    pub prox: f32,
    pub ord: f32,
    /// True when the M05.2 passive override replaced the ordered-fraction term.
    pub passive_applied: bool,
    pub phr: f32,
    pub seg: f32,
    /// Coherence contribution: f_cov times the weighted sum of the four terms.
    pub coh: f32,
}

/// Caller-owned observation record for one query.
#[derive(Clone, Debug, Default)]
pub struct FobObs {
    pub touched_cap: usize,
    pub group_count: u32,
    pub oov_groups: u32,
    pub visible_groups: u32,
    pub groups: Vec<FobGroupObs>,
    pub touched: Vec<FobTouchObs>,
    pub touched_total: u32,
    pub touched_truncated: bool,
    pub coh: Vec<FobCohObs>,
    pub v3_inventory: Vec<u32>,
    pub pool_order: Vec<FobPoolEntry>,
    /// Menu members as external ids (in menu order).
    pub menu: Vec<u64>,
    /// Delivered members as external ids (in pack order).
    pub delivered: Vec<u64>,
}

impl FobObs {
    pub fn new(touched_cap: usize) -> Self {
        Self {
            touched_cap,
            groups: Vec::with_capacity(64),
            touched: Vec::with_capacity(touched_cap.min(512)),
            coh: Vec::with_capacity(256),
            ..Default::default()
        }
    }

    /// Clears per-query content and keeps capacity (steady-state allocation free after warm-up).
    pub fn begin_query(&mut self) {
        self.group_count = 0;
        self.oov_groups = 0;
        self.visible_groups = 0;
        self.groups.clear();
        self.touched.clear();
        self.touched_total = 0;
        self.touched_truncated = false;
        self.coh.clear();
        self.v3_inventory.clear();
        self.pool_order.clear();
        self.menu.clear();
        self.delivered.clear();
    }

    pub fn push_group(&mut self, g: FobGroupObs) {
        if g.is_oov {
            self.oov_groups += 1;
        } else {
            self.visible_groups += 1;
        }
        self.groups.push(g);
    }

    pub fn push_touched(&mut self, t: FobTouchObs) {
        self.touched_total += 1;
        if self.touched.len() < self.touched_cap {
            self.touched.push(t);
        } else {
            self.touched_truncated = true;
        }
    }
}
