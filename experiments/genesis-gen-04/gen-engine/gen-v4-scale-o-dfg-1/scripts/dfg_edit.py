import sys

ROOT = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-scale-o-dfg-1/"


def load(rel):
    return open(ROOT + rel, "rb").read().decode("utf-8")


def save(rel, s):
    open(ROOT + rel, "wb").write(s.encode("utf-8"))


def rep(s, old, new):
    n = s.count(old)
    if n != 1:
        sys.exit(f"ANCHOR COUNT {n}: {old[:90]!r}")
    return s.replace(old, new)


# ---------------- Cargo features ----------------
c = load("Cargo.toml").rstrip("\n") + r'''
# O-DFG-1: exact existential rarity gate.
# dfg_1a: authoritative bare existential gate (DFG-1A).
# dfg_1b: authoritative query-classified gate (DFG-1B); requires query preparation.
# dfg_counters: work counters for whichever gate is active (diagnostic only).
# dfg_shadow: historical decision authoritative; DFG-1A and DFG-1B compared on every touched document
#   and at every eligibility call site (implies counters).
# dfg_defect_strict: control; strict < replaces <= in both candidate predicates (requires shadow).
# dfg_defect_mixed: control; Mixed groups classified AllRare (requires shadow).
dfg_1a = []
dfg_1b = []
dfg_counters = []
dfg_shadow = ["dfg_counters"]
dfg_defect_strict = ["dfg_shadow"]
dfg_defect_mixed = ["dfg_shadow"]
'''
save("Cargo.toml", c)

# ---------------- lib.rs ----------------
l = load("src/lib.rs")
l = rep(l, "pub mod direct_runtime;\n", "pub mod direct_runtime;\npub mod dfg_gate;\n")
save("src/lib.rs", l)

# ---------------- direct_runtime.rs ----------------
s = load("src/direct_runtime.rs")

# imports
s = rep(s, "use crate::osel;\n", "use crate::osel;\nuse crate::dfg_gate;\n")

# compile-time defect flags
s = rep(s, "/// O-SEL-1 diagnostic counters (feature `osel_counters` only;", r'''/// O-DFG-1 control flags (compile-time; false in every principal build).
const DFG_STRICT: bool = cfg!(feature = "dfg_defect_strict");
const DFG_DEFECT_MIXED: bool = cfg!(feature = "dfg_defect_mixed");

/// O-DFG-1 diagnostic counters (feature `dfg_counters` only; absent from principal builds).
#[cfg(feature = "dfg_counters")]
#[derive(Debug, Default, Clone, Serialize)]
pub struct DfgCounters {
    /// Historical min-df reference decisions on the eligibility path.
    pub hist_calls: u64,
    pub hist_slots_examined: u64,
    pub hist_nonnone_slots: u64,
    pub hist_df_lookups: u64,
    /// DFG-1A (bare existential).
    pub a1_calls: u64,
    pub a1_slots_examined: u64,
    pub a1_nonnone_slots: u64,
    pub a1_df_lookups: u64,
    pub a1_early_exits: u64,
    pub a1_full_scans: u64,
    /// Query preparation (DFG-1B classification), once per query.
    pub prep_queries: u64,
    pub prep_df_lookups: u64,
    pub prep_allrare_groups: u64,
    pub prep_nonerare_groups: u64,
    pub prep_mixed_groups: u64,
    /// DFG-1B (query-classified gate).
    pub b1_calls: u64,
    pub b1_allrare_slots_examined: u64,
    pub b1_allrare_occupied: u64,
    pub b1_mixed_slots_examined: u64,
    pub b1_mixed_nonnone: u64,
    pub b1_mixed_df_lookups: u64,
    /// NoneRare group slots whose examination the classified gate avoids (per call).
    pub b1_nonerare_slots_avoided: u64,
    pub b1_early_exits: u64,
    pub b1_full_scans: u64,
    /// Calls routed to the historical expression by the non-finite threshold guard.
    pub fallback_calls: u64,
    /// Shadow comparisons (feature `dfg_shadow`).
    pub shadow_docs_checked: u64,
    pub shadow_nowinner_docs: u64,
    pub shadow_hist_pass_docs: u64,
    pub shadow_a1_mismatch: u64,
    pub shadow_b1_mismatch: u64,
    pub shadow_callsite_checked: u64,
    pub shadow_callsite_mismatch: u64,
    pub shadow_nonfinite_docs: u64,
    /// First mismatches: (document index, historical, DFG-1A, DFG-1B) as 0/1 flags.
    pub shadow_examples: Vec<(u32, u8, u8, u8)>,
}

/// O-SEL-1 diagnostic counters (feature `osel_counters` only;''')

# DenseScratch fields (before O-SEL-1 elig buffer comment)
s = rep(s, "    /// O-SEL-1: complete eligible tuples of the last V3 query (permuted; the admitted prefix is\n", r'''    /// O-DFG-1: query-local class of each group (feature `dfg_1b` or `dfg_shadow`).
    #[cfg(any(feature = "dfg_1b", feature = "dfg_shadow"))]
    dfg_class: [u8; MAX_GROUPS],
    /// O-DFG-1: finite-threshold fast path available for this query (feature `dfg_1b` or `dfg_shadow`).
    #[cfg(any(feature = "dfg_1b", feature = "dfg_shadow"))]
    dfg_ok: bool,
    /// O-DFG-1 diagnostic counters (feature `dfg_counters`).
    #[cfg(feature = "dfg_counters")]
    pub dfg: DfgCounters,
    /// O-SEL-1: complete eligible tuples of the last V3 query (permuted; the admitted prefix is
''')

s = rep(s, "            elig_cands: Vec::with_capacity(n_docs),\n", r'''            elig_cands: Vec::with_capacity(n_docs),
            #[cfg(any(feature = "dfg_1b", feature = "dfg_shadow"))]
            dfg_class: [dfg_gate::CLASS_NONE_RARE; MAX_GROUPS],
            #[cfg(any(feature = "dfg_1b", feature = "dfg_shadow"))]
            dfg_ok: false,
            #[cfg(feature = "dfg_counters")]
            dfg: DfgCounters::default(),
''')

# query preparation before the group loop (group items are final here)
s = rep(s, "        for gi in 0..group_count {\n            let r_norm = g_rnorm[gi];\n", r'''        // O-DFG-1: query-level classification from the final prepared expansion descriptors.
        #[cfg(any(feature = "dfg_1b", feature = "dfg_shadow"))]
        if let Some(theta) = self.v3.as_ref().and_then(|v| v.acq.tier2.as_ref()).map(|t| t.theta_df) {
            self.dfg_prepare(scratch, &g_items[..group_count], group_count, theta);
        }
        for gi in 0..group_count {
            let r_norm = g_rnorm[gi];
''')

# shadow pass over every touched document, before the eligibility scan
s = rep(s, "        let (mut e1, mut e2) = (0_u32, 0_u32);\n", r'''        let (mut e1, mut e2) = (0_u32, 0_u32);
        #[cfg(feature = "dfg_shadow")]
        self.dfg_shadow_check(scratch, group_count, t2.theta_df);
''')

# eligibility call site
s = rep(s, "                if !(self.min_df_ratio(scratch, di, group_count) <= t2.theta_df) {",
        "                if !(self.dfg_decision(scratch, di, group_count, t2.theta_df)) {")

# helper methods: placed before the historical minimum-df ratio helper
s = rep(s, "    /// Smallest `df(e*_g)/N` over the matched groups of `di` (the v02 existential rarity term).\n", r'''    /// O-DFG-1: query preparation. Classifies each group from its expansion set, using the same
    /// historical predicate per expansion. An empty expansion set is NoneRare.
    #[cfg(any(feature = "dfg_1b", feature = "dfg_shadow"))]
    fn dfg_prepare(&self, scratch: &mut DenseScratch, g_items: &[GroupItems], group_count: usize, theta: f32) {
        let n = self.external_ids.len().max(1) as f32;
        scratch.dfg_ok = dfg_gate::threshold_is_fast_path(theta);
        #[cfg(feature = "dfg_counters")]
        {
            scratch.dfg.prep_queries += 1;
        }
        for gi in 0..group_count {
            let it = &g_items[gi];
            let class = dfg_gate::classify(
                it.kinds[..it.cnt].iter().map(|&k| self.winner_df(k)),
                n,
                theta,
                DFG_STRICT,
                DFG_DEFECT_MIXED,
            );
            scratch.dfg_class[gi] = class;
            #[cfg(feature = "dfg_counters")]
            {
                scratch.dfg.prep_df_lookups += it.cnt as u64;
                match class {
                    dfg_gate::CLASS_ALL_RARE => scratch.dfg.prep_allrare_groups += 1,
                    dfg_gate::CLASS_MIXED => scratch.dfg.prep_mixed_groups += 1,
                    _ => scratch.dfg.prep_nonerare_groups += 1,
                }
            }
        }
        for gi in group_count..MAX_GROUPS {
            scratch.dfg_class[gi] = dfg_gate::CLASS_NONE_RARE;
        }
    }

    /// O-DFG-1 DFG-1A: bare existential over the active winner slots in historical group order.
    #[cfg(any(feature = "dfg_1a", feature = "dfg_shadow"))]
    fn dfg_a1(&self, scratch: &mut DenseScratch, di: usize, group_count: usize, theta: f32) -> bool {
        let n = self.external_ids.len().max(1) as f32;
        let base = di * MAX_GROUPS;
        #[cfg(feature = "dfg_counters")]
        {
            scratch.dfg.a1_calls += 1;
        }
        let mut found = false;
        for g in 0..group_count {
            let kind = scratch.winners_kind[base + g];
            #[cfg(feature = "dfg_counters")]
            {
                scratch.dfg.a1_slots_examined += 1;
            }
            if matches!(kind, WinnerKind::None) {
                continue;
            }
            #[cfg(feature = "dfg_counters")]
            {
                scratch.dfg.a1_nonnone_slots += 1;
                scratch.dfg.a1_df_lookups += 1;
            }
            let df = self.winner_df(kind);
            if dfg_gate::passes(df, n, theta, DFG_STRICT) {
                found = true;
                break;
            }
        }
        #[cfg(feature = "dfg_counters")]
        {
            if found {
                scratch.dfg.a1_early_exits += 1;
            } else {
                scratch.dfg.a1_full_scans += 1;
            }
        }
        found
    }

    /// O-DFG-1 DFG-1B: query-classified gate. AllRare groups answer from occupancy; Mixed groups
    /// evaluate the retained winner; NoneRare groups are skipped.
    #[cfg(any(feature = "dfg_1b", feature = "dfg_shadow"))]
    fn dfg_b1(&self, scratch: &mut DenseScratch, di: usize, group_count: usize, theta: f32) -> bool {
        let n = self.external_ids.len().max(1) as f32;
        let base = di * MAX_GROUPS;
        #[cfg(feature = "dfg_counters")]
        {
            scratch.dfg.b1_calls += 1;
            let nonerare = (0..group_count)
                .filter(|&g| scratch.dfg_class[g] == dfg_gate::CLASS_NONE_RARE)
                .count() as u64;
            scratch.dfg.b1_nonerare_slots_avoided += nonerare;
        }
        for g in 0..group_count {
            if scratch.dfg_class[g] != dfg_gate::CLASS_ALL_RARE {
                continue;
            }
            #[cfg(feature = "dfg_counters")]
            {
                scratch.dfg.b1_allrare_slots_examined += 1;
            }
            if !matches!(scratch.winners_kind[base + g], WinnerKind::None) {
                #[cfg(feature = "dfg_counters")]
                {
                    scratch.dfg.b1_allrare_occupied += 1;
                    scratch.dfg.b1_early_exits += 1;
                }
                return true;
            }
        }
        for g in 0..group_count {
            if scratch.dfg_class[g] != dfg_gate::CLASS_MIXED {
                continue;
            }
            #[cfg(feature = "dfg_counters")]
            {
                scratch.dfg.b1_mixed_slots_examined += 1;
            }
            let kind = scratch.winners_kind[base + g];
            if matches!(kind, WinnerKind::None) {
                continue;
            }
            #[cfg(feature = "dfg_counters")]
            {
                scratch.dfg.b1_mixed_nonnone += 1;
                scratch.dfg.b1_mixed_df_lookups += 1;
            }
            let df = self.winner_df(kind);
            if dfg_gate::passes(df, n, theta, DFG_STRICT) {
                #[cfg(feature = "dfg_counters")]
                {
                    scratch.dfg.b1_early_exits += 1;
                }
                return true;
            }
        }
        #[cfg(feature = "dfg_counters")]
        {
            scratch.dfg.b1_full_scans += 1;
        }
        false
    }

    /// O-DFG-1 shadow (feature `dfg_shadow`): compares DFG-1A and DFG-1B with the historical
    /// decision for every touched document, independently of eligibility reach.
    #[cfg(feature = "dfg_shadow")]
    fn dfg_shadow_check(&self, scratch: &mut DenseScratch, group_count: usize, theta: f32) {
        for ti in 0..scratch.touched.len() {
            let di = scratch.touched[ti] as usize;
            let hist = self.min_df_ratio(scratch, di, group_count) <= theta;
            let has_winner = (0..group_count).any(|g| !matches!(scratch.winners_kind[di * MAX_GROUPS + g], WinnerKind::None));
            let (a1, b1) = if dfg_gate::threshold_is_fast_path(theta) {
                (self.dfg_a1(scratch, di, group_count, theta), self.dfg_b1(scratch, di, group_count, theta))
            } else {
                scratch.dfg.fallback_calls += 1;
                scratch.dfg.shadow_nonfinite_docs += 1;
                (hist, hist)
            };
            scratch.dfg.shadow_docs_checked += 1;
            if !has_winner {
                scratch.dfg.shadow_nowinner_docs += 1;
            }
            if hist {
                scratch.dfg.shadow_hist_pass_docs += 1;
            }
            if a1 != hist {
                scratch.dfg.shadow_a1_mismatch += 1;
            }
            if b1 != hist {
                scratch.dfg.shadow_b1_mismatch += 1;
            }
            if (a1 != hist || b1 != hist) && scratch.dfg.shadow_examples.len() < 16 {
                scratch.dfg.shadow_examples.push((di as u32, hist as u8, a1 as u8, b1 as u8));
            }
        }
    }

    /// O-DFG-1 eligibility decision (`min_df_ratio <= theta`), DFG-0 / historical build.
    #[cfg(not(any(feature = "dfg_1a", feature = "dfg_1b", feature = "dfg_shadow")))]
    #[inline]
    fn dfg_decision(&self, scratch: &mut DenseScratch, di: usize, group_count: usize, theta: f32) -> bool {
        #[cfg(feature = "dfg_counters")]
        {
            let base = di * MAX_GROUPS;
            let nonnone = (0..group_count)
                .filter(|&g| !matches!(scratch.winners_kind[base + g], WinnerKind::None))
                .count() as u64;
            scratch.dfg.hist_calls += 1;
            scratch.dfg.hist_slots_examined += group_count as u64;
            scratch.dfg.hist_nonnone_slots += nonnone;
            scratch.dfg.hist_df_lookups += nonnone;
        }
        self.min_df_ratio(scratch, di, group_count) <= theta
    }

    /// O-DFG-1 eligibility decision, DFG-1A authoritative (non-finite thresholds use the historical expression).
    #[cfg(all(feature = "dfg_1a", not(any(feature = "dfg_1b", feature = "dfg_shadow"))))]
    #[inline]
    fn dfg_decision(&self, scratch: &mut DenseScratch, di: usize, group_count: usize, theta: f32) -> bool {
        if !dfg_gate::threshold_is_fast_path(theta) {
            #[cfg(feature = "dfg_counters")]
            {
                scratch.dfg.fallback_calls += 1;
            }
            return self.min_df_ratio(scratch, di, group_count) <= theta;
        }
        self.dfg_a1(scratch, di, group_count, theta)
    }

    /// O-DFG-1 eligibility decision, DFG-1B authoritative (non-finite thresholds use the historical expression).
    #[cfg(all(feature = "dfg_1b", not(feature = "dfg_shadow")))]
    #[inline]
    fn dfg_decision(&self, scratch: &mut DenseScratch, di: usize, group_count: usize, theta: f32) -> bool {
        if !scratch.dfg_ok {
            #[cfg(feature = "dfg_counters")]
            {
                scratch.dfg.fallback_calls += 1;
            }
            return self.min_df_ratio(scratch, di, group_count) <= theta;
        }
        self.dfg_b1(scratch, di, group_count, theta)
    }

    /// O-DFG-1 eligibility decision, shadow build: the historical decision is authoritative; both
    /// candidates are compared at this call site.
    #[cfg(feature = "dfg_shadow")]
    #[inline]
    fn dfg_decision(&self, scratch: &mut DenseScratch, di: usize, group_count: usize, theta: f32) -> bool {
        let hist = self.min_df_ratio(scratch, di, group_count) <= theta;
        let (a1, b1) = if dfg_gate::threshold_is_fast_path(theta) {
            (self.dfg_a1(scratch, di, group_count, theta), self.dfg_b1(scratch, di, group_count, theta))
        } else {
            (hist, hist)
        };
        scratch.dfg.shadow_callsite_checked += 1;
        if a1 != hist || b1 != hist {
            scratch.dfg.shadow_callsite_mismatch += 1;
        }
        hist
    }

    /// Smallest `df(e*_g)/N` over the matched groups of `di` (the v02 existential rarity term).
''')

save("src/direct_runtime.rs", s)

# ---------------- pipeline accessors ----------------
p = load("src/pipeline.rs")
p = rep(p, "    /// O-SEL-1: reset the selection diagnostics (feature `osel_counters` only).\n", r'''    /// O-DFG-1: reset the rarity-gate diagnostics (feature `dfg_counters` only).
    #[cfg(feature = "dfg_counters")]
    pub fn dfg_reset(&mut self) {
        self.scratch.dfg = Default::default();
    }

    /// O-DFG-1: rarity-gate diagnostics of the last acquisition (feature `dfg_counters` only).
    #[cfg(feature = "dfg_counters")]
    pub fn dfg_counters(&self) -> &crate::direct_runtime::DfgCounters {
        &self.scratch.dfg
    }

    /// O-SEL-1: reset the selection diagnostics (feature `osel_counters` only).
''')
save("src/pipeline.rs", p)
print("DFG edits applied")
