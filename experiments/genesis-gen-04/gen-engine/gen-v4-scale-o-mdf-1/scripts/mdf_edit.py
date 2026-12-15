import sys

ROOT = "C:/code land/clean-rust/experiments/genesis-gen-04/gen-engine-scale-o-mdf-1/"


def load(rel):
    return open(ROOT + rel, "rb").read().decode("utf-8")


def save(rel, s):
    open(ROOT + rel, "wb").write(s.encode("utf-8"))


def rep(s, old, new, count=1):
    n = s.count(old)
    if n != count:
        sys.exit(f"ANCHOR COUNT {n} != {count}: {old[:90]!r}")
    return s.replace(old, new)


# ---------------- Cargo features ----------------
c = load("Cargo.toml")
assert "\r" not in c
c = c.rstrip("\n") + r'''
# O-MDF-1: group-final minimum-df fold.
# mdf_fold: fold maintained; authoritative eligibility uses the fold (MDF-1).
# mdf_counters: work counters (historical scan and fold), diagnostic only.
# mdf_shadow: fold maintained, historical scan authoritative, every touched document compared (MDF-S).
# mdf_defect_transient: deliberately defective transient fold (control; shadow must detect it).
mdf_fold = []
mdf_counters = []
mdf_shadow = ["mdf_fold", "mdf_counters"]
mdf_defect_transient = ["mdf_shadow"]
'''
save("Cargo.toml", c)

# ---------------- direct_runtime.rs ----------------
s = load("src/direct_runtime.rs")

# 1. MdfCounters struct, placed before the O-SEL-1 counters struct
s = rep(s, "/// O-SEL-1 diagnostic counters (feature `osel_counters` only;", r'''/// O-MDF-1 diagnostic counters (feature `mdf_counters` only; absent from principal builds).
#[cfg(feature = "mdf_counters")]
#[derive(Debug, Default, Clone, Serialize)]
pub struct MdfCounters {
    /// Historical minimum-df scans on the V3 eligibility path.
    pub hist_calls: u64,
    pub hist_slots_examined: u64,
    pub hist_nonnone_slots: u64,
    pub hist_df_lookups: u64,
    /// Eligibility calls served by the historical scan / by the authoritative fold.
    pub elig_historical_calls: u64,
    pub elig_authoritative_calls: u64,
    /// Group-final insertions (non-None final winners folded), and their document-frequency lookups.
    pub fold_group_insertions: u64,
    pub fold_df_lookups: u64,
    /// Updates that lowered a document minimum; first-touch initializations.
    pub fold_min_updates: u64,
    pub fold_doc_inits: u64,
    /// Group-final insertions for documents that never reach the historical min-df test
    /// (coverage at or above the floor, or zero coverage). Measures eager, unneeded folding.
    pub fold_winners_on_docs_without_mindf_test: u64,
    /// Documents that reach the historical min-df test (below floor, positive coverage).
    pub mindf_test_docs: u64,
    /// Largest group list length observed in a group.
    pub fold_group_list_high: u64,
    /// Shadow comparison over every touched document (feature `mdf_shadow`).
    pub shadow_docs_checked: u64,
    pub shadow_no_winner_docs: u64,
    pub shadow_int_mismatch: u64,
    pub shadow_ratio_mismatch: u64,
    /// First mismatches (document index, historical integer minimum, folded integer minimum).
    pub shadow_examples: Vec<(u32, u64, u64)>,
}

/// O-SEL-1 diagnostic counters (feature `osel_counters` only;''')

# 2. DenseScratch fields
s = rep(s, "    /// O-SEL-1: complete eligible tuples of the last V3 query (permuted; the admitted prefix is\n", r'''    /// O-MDF-1: document-level integer minimum of group-final winner frequencies (feature `mdf_fold`).
    #[cfg(feature = "mdf_fold")]
    doc_min_df: Vec<usize>,
    /// O-MDF-1: documents whose slot in the current group became non-None (feature `mdf_fold`).
    #[cfg(feature = "mdf_fold")]
    group_docs: Vec<u32>,
    /// O-MDF-1 diagnostic counters (feature `mdf_counters`).
    #[cfg(feature = "mdf_counters")]
    pub mdf: MdfCounters,
    /// O-SEL-1: complete eligible tuples of the last V3 query (permuted; the admitted prefix is
''')

# 3. constructor
s = rep(s, "            elig_cands: Vec::with_capacity(n_docs),\n", r'''            elig_cands: Vec::with_capacity(n_docs),
            #[cfg(feature = "mdf_fold")]
            doc_min_df: vec![usize::MAX; n_docs],
            #[cfg(feature = "mdf_fold")]
            group_docs: Vec::with_capacity(256),
            #[cfg(feature = "mdf_counters")]
            mdf: MdfCounters::default(),
''')

# 4. clear the group list at query start
s = rep(s, "        scratch.touched.clear();\n        let total_rarity: f32", r'''        scratch.touched.clear();
        #[cfg(feature = "mdf_fold")]
        scratch.group_docs.clear();
        let total_rarity: f32''')

# 5. first touch: initialize the document minimum
s = rep(s, "                        scratch.winners_kind[base..base + group_count].fill(WinnerKind::None);\n", r'''                        scratch.winners_kind[base..base + group_count].fill(WinnerKind::None);
                        #[cfg(feature = "mdf_fold")]
                        {
                            scratch.doc_min_df[di] = usize::MAX;
                        }
                        #[cfg(feature = "mdf_counters")]
                        {
                            scratch.mdf.fold_doc_inits += 1;
                        }
''')

# 6. additive write: first non-None write of the slot enters the group list
s = rep(s, '''                        if matches!(scratch.winners_kind[slot], WinnerKind::None) {
                            scratch.winners_kind[slot] = kinds[k];
                        }
                        continue;''', r'''                        if matches!(scratch.winners_kind[slot], WinnerKind::None) {
                            scratch.winners_kind[slot] = kinds[k];
                            #[cfg(feature = "mdf_fold")]
                            scratch.group_docs.push(p.doc);
                            #[cfg(feature = "mdf_defect_transient")]
                            {
                                let dv = self.winner_df(kinds[k]);
                                scratch.doc_min_df[di] = scratch.doc_min_df[di].min(dv);
                            }
                        }
                        continue;''')

# 7. non-additive write
s = rep(s, '''                        scratch.winners_score[slot] = cand_sc;
                        scratch.winners_qual[slot] = q;
                        scratch.winners_kind[slot] = kinds[k];
                    } else {''', r'''                        #[cfg(feature = "mdf_fold")]
                        let mdf_was_none = matches!(scratch.winners_kind[slot], WinnerKind::None);
                        scratch.winners_score[slot] = cand_sc;
                        scratch.winners_qual[slot] = q;
                        scratch.winners_kind[slot] = kinds[k];
                        #[cfg(feature = "mdf_fold")]
                        if mdf_was_none {
                            scratch.group_docs.push(p.doc);
                        }
                        #[cfg(feature = "mdf_defect_transient")]
                        {
                            let dv = self.winner_df(kinds[k]);
                            scratch.doc_min_df[di] = scratch.doc_min_df[di].min(dv);
                        }
                    } else {''')

# 8. group end: fold the final winner of every document that gained one in this group
s = rep(s, '''            #[cfg(feature = "s1c_timers")]
            {
                scratch.s1c_group_ns[s1c_class]''', r'''            // O-MDF-1: fold the final winner of every document that gained a winner in this group. The
            // (document, group) slot is written only during this group, so its kind is final here.
            #[cfg(feature = "mdf_fold")]
            {
                let n_list = scratch.group_docs.len();
                for idx in 0..n_list {
                    let di = scratch.group_docs[idx] as usize;
                    let kind = scratch.winners_kind[di * MAX_GROUPS + gi];
                    let df = self.winner_df(kind);
                    if df < scratch.doc_min_df[di] {
                        scratch.doc_min_df[di] = df;
                        #[cfg(feature = "mdf_counters")]
                        {
                            scratch.mdf.fold_min_updates += 1;
                        }
                    }
                }
                #[cfg(feature = "mdf_counters")]
                {
                    scratch.mdf.fold_group_insertions += n_list as u64;
                    scratch.mdf.fold_df_lookups += n_list as u64;
                    scratch.mdf.fold_group_list_high = scratch.mdf.fold_group_list_high.max(n_list as u64);
                }
                scratch.group_docs.clear();
            }
            #[cfg(feature = "s1c_timers")]
            {
                scratch.s1c_group_ns[s1c_class]''')

# 9. helper methods: eligibility ratio (authoritative selector) and the shadow comparator
s = rep(s, "    /// Smallest `df(e*_g)/N` over the matched groups of `di` (the v02 existential rarity term).\n", r'''    /// O-MDF-1: minimum-df ratio consumed by the V3 eligibility test. Historical scan, except in the
    /// authoritative fold build (feature `mdf_fold` without `mdf_shadow`).
    #[cfg(all(feature = "mdf_fold", not(feature = "mdf_shadow")))]
    #[inline]
    fn mdf_eligibility_ratio(&self, scratch: &mut DenseScratch, di: usize, _group_count: usize) -> f32 {
        #[cfg(feature = "mdf_counters")]
        {
            scratch.mdf.elig_authoritative_calls += 1;
        }
        let n = self.external_ids.len().max(1) as f32;
        let m = scratch.doc_min_df[di];
        if m == usize::MAX {
            f32::INFINITY
        } else {
            m as f32 / n
        }
    }

    /// O-MDF-1: historical minimum-df ratio (authoritative in the historical and shadow builds).
    #[cfg(not(all(feature = "mdf_fold", not(feature = "mdf_shadow"))))]
    #[inline]
    fn mdf_eligibility_ratio(&self, scratch: &mut DenseScratch, di: usize, group_count: usize) -> f32 {
        #[cfg(feature = "mdf_counters")]
        {
            let base = di * MAX_GROUPS;
            let nonnone = (0..group_count)
                .filter(|&g| !matches!(scratch.winners_kind[base + g], WinnerKind::None))
                .count() as u64;
            scratch.mdf.hist_calls += 1;
            scratch.mdf.hist_slots_examined += group_count as u64;
            scratch.mdf.hist_nonnone_slots += nonnone;
            scratch.mdf.hist_df_lookups += nonnone;
            scratch.mdf.elig_historical_calls += 1;
        }
        self.min_df_ratio(scratch, di, group_count)
    }

    /// O-MDF-1 shadow gate (feature `mdf_shadow`): compares the folded integer minimum and the ratio
    /// bits with the historical scan for every touched document, regardless of coverage.
    #[cfg(feature = "mdf_shadow")]
    fn mdf_shadow_check(&self, scratch: &mut DenseScratch, group_count: usize) {
        let n = self.external_ids.len().max(1) as f32;
        for ti in 0..scratch.touched.len() {
            let di = scratch.touched[ti] as usize;
            let base = di * MAX_GROUPS;
            let mut hist = usize::MAX;
            for g in 0..group_count {
                let kind = scratch.winners_kind[base + g];
                if !matches!(kind, WinnerKind::None) {
                    hist = hist.min(self.winner_df(kind));
                }
            }
            let folded = scratch.doc_min_df[di];
            let hr = if hist == usize::MAX { f32::INFINITY } else { hist as f32 / n };
            let fr = if folded == usize::MAX { f32::INFINITY } else { folded as f32 / n };
            scratch.mdf.shadow_docs_checked += 1;
            if hist == usize::MAX {
                scratch.mdf.shadow_no_winner_docs += 1;
            }
            if hist != folded {
                scratch.mdf.shadow_int_mismatch += 1;
                if scratch.mdf.shadow_examples.len() < 16 {
                    scratch.mdf.shadow_examples.push((di as u32, hist as u64, folded as u64));
                }
            }
            if hr.to_bits() != fr.to_bits() {
                scratch.mdf.shadow_ratio_mismatch += 1;
            }
        }
    }

    /// Smallest `df(e*_g)/N` over the matched groups of `di` (the v02 existential rarity term).
''')

# 10. eligibility call site and counters
s = rep(s, "                if !(self.min_df_ratio(scratch, di, group_count) <= t2.theta_df) {", "                if !(self.mdf_eligibility_ratio(scratch, di, group_count) <= t2.theta_df) {")

s = rep(s, "        let (mut e1, mut e2) = (0_u32, 0_u32);\n", r'''        let (mut e1, mut e2) = (0_u32, 0_u32);
        #[cfg(feature = "mdf_shadow")]
        self.mdf_shadow_check(scratch, group_count);
''')

s = rep(s, "            let tier = if cov >= floor {\n", r'''            #[cfg(feature = "mdf_counters")]
            {
                let base = di * MAX_GROUPS;
                let nn = (0..group_count)
                    .filter(|&g| !matches!(scratch.winners_kind[base + g], WinnerKind::None))
                    .count() as u64;
                if cov >= floor || !(cov > 0.0) {
                    scratch.mdf.fold_winners_on_docs_without_mindf_test += nn;
                } else {
                    scratch.mdf.mindf_test_docs += 1;
                }
            }
            let tier = if cov >= floor {
''')

save("src/direct_runtime.rs", s)

# ---------------- pipeline.rs accessors ----------------
p = load("src/pipeline.rs")
p = rep(p, "    /// O-SEL-1: reset the selection diagnostics (feature `osel_counters` only).\n", r'''    /// O-MDF-1: reset the minimum-df fold diagnostics (feature `mdf_counters` only).
    #[cfg(feature = "mdf_counters")]
    pub fn mdf_reset(&mut self) {
        self.scratch.mdf = Default::default();
    }

    /// O-MDF-1: minimum-df fold diagnostics of the last acquisition (feature `mdf_counters` only).
    #[cfg(feature = "mdf_counters")]
    pub fn mdf_counters(&self) -> &crate::direct_runtime::MdfCounters {
        &self.scratch.mdf
    }

    /// O-MDF-1: retained capacities of the fold buffers (feature `mdf_fold` only): (doc_min_df, group_docs).
    #[cfg(feature = "mdf_fold")]
    pub fn mdf_capacities(&self) -> (usize, usize) {
        (self.scratch.doc_min_df.capacity(), self.scratch.group_docs.capacity())
    }

    /// O-SEL-1: reset the selection diagnostics (feature `osel_counters` only).
''')
save("src/pipeline.rs", p)
print("MDF edits applied")
