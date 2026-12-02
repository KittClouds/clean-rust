"""FOB-0B: insert the M1 observation hooks into the isolated fob-v4 tree (observation only).

Every anchor is asserted to occur exactly the expected number of times. Usage:
    python -I patch_m1.py <path-to-gen-engine-fob-v4/src>
"""
import sys
from pathlib import Path

SRC = Path(sys.argv[1])
D = SRC / "direct_runtime.rs"
s = D.read_text(encoding="utf-8")


def rep(old, new, count=1):
    global s
    n = s.count(old)
    assert n == count, (n, old[:90])
    s = s.replace(old, new)


# 1. scratch field and initializer
rep("    pack_att_docs: Vec<u32>,\n    // GEN-ACQ v01",
    "    pack_att_docs: Vec<u32>,\n"
    "    /// FOB-0B M1 observation sink (caller-enabled; None = historical behaviour).\n"
    "    pub(crate) obs: Option<Box<crate::fob_obs::FobObs>>,\n"
    "    // GEN-ACQ v01")
rep("            pack_att_docs: Vec::with_capacity(64),\n",
    "            pack_att_docs: Vec::with_capacity(64),\n            obs: None,\n")

# 2. group record before the scoring traversal
rep("        for gi in 0..group_count {\n            let r_norm = g_rnorm[gi];",
    """        let mut fob = scratch.obs.take();
        if let Some(o) = fob.as_mut() {
            o.begin_query();
            o.group_count = group_count as u32;
            for gi in 0..group_count {
                o.push_group(crate::fob_obs::FobGroupObs {
                    index: gi as u32,
                    is_oov: g_items[gi].cnt == 0,
                    item_count: g_items[gi].cnt as u32,
                    rarity: g_rarities[gi],
                    r_norm: g_rnorm[gi],
                    r_uniform: g_runi[gi],
                    r_visible: if acq.is_some() { Some(g_rvis[gi]) } else { None },
                });
            }
        }
        scratch.obs = fob;
        for gi in 0..group_count {
            let r_norm = g_rnorm[gi];""")

# 3. touched record after the scoring traversal, before pool construction
rep("        if let Some(v3) = self.v3.as_ref() {\n            self.v3_build_pool(",
    """        let mut fob = scratch.obs.take();
        if let Some(o) = fob.as_mut() {
            for ti in 0..scratch.touched.len() {
                let doc = scratch.touched[ti];
                let di = doc as usize;
                let base = di * MAX_GROUPS;
                let mut matched = 0_u32;
                let mut min_df: Option<u32> = None;
                for g in 0..group_count {
                    let kind = scratch.winners_kind[base + g];
                    if !matches!(kind, WinnerKind::None) {
                        matched += 1;
                        let df = self.winner_df(kind) as u32;
                        min_df = Some(min_df.map_or(df, |m| m.min(df)));
                    }
                }
                o.push_touched(crate::fob_obs::FobTouchObs {
                    doc,
                    cov_weight: scratch.cov_weight[di],
                    cov_uniform: if acq.is_some() { Some(scratch.cov_uniform[di]) } else { None },
                    cov_visible: if acq.is_some() { Some(scratch.cov_visible[di]) } else { None },
                    lexical: scratch.lexical[di],
                    matched_groups: matched,
                    min_winner_df: min_df,
                });
            }
        }
        scratch.obs = fob;
        if let Some(v3) = self.v3.as_ref() {
            self.v3_build_pool(""")

# 4. coherence loop: take the sink and record each computed (candidate, field) pair
rep("        for ci in 0..scratch.pool_cands.len() {\n            let (cs, doc, _) = scratch.pool_cands[ci];",
    "        let mut fob = scratch.obs.take();\n"
    "        for ci in 0..scratch.pool_cands.len() {\n            let (cs, doc, _) = scratch.pool_cands[ci];")
rep("                let mut ord = if self.cfg.order_weight != 0.0 {",
    "                let mut passive_hit = false;\n                let mut ord = if self.cfg.order_weight != 0.0 {")
rep("                        ord = po;\n                    }\n                }",
    "                        ord = po;\n                        passive_hit = true;\n                    }\n                }")
rep("""                let coh = f_cov
                    * (self.cfg.proximity_weight * prox
                        + self.cfg.order_weight * ord
                        + self.cfg.phrase_weight * phr
                        + self.cfg.segment_weight * seg_c);
                if coh > best_coh {""", """                let coh = f_cov
                    * (self.cfg.proximity_weight * prox
                        + self.cfg.order_weight * ord
                        + self.cfg.phrase_weight * phr
                        + self.cfg.segment_weight * seg_c);
                if let Some(o) = fob.as_mut() {
                    o.coh.push(crate::fob_obs::FobCohObs {
                        doc,
                        field: fi as u8,
                        f_cov,
                        prox,
                        ord,
                        passive_applied: passive_hit,
                        phr,
                        seg: seg_c,
                        coh,
                    });
                }
                if coh > best_coh {""")
rep("            scratch.pool_scored.push((final_sc, doc));\n        }\n\n        let tier_rank_key",
    "            scratch.pool_scored.push((final_sc, doc));\n        }\n"
    "        scratch.obs = fob.take();\n\n        let tier_rank_key")

# 5. pool order record after the ordering block and before V3 finish scoring
rep("        if self.v3.is_some() {\n            self.v3_finish_scoring(scratch);\n        }",
    """        let mut fob = scratch.obs.take();
        if let Some(o) = fob.as_mut() {
            if self.v3.is_some() {
                o.v3_inventory.extend(scratch.v3_inventory.iter().copied());
            }
            for &(sc, d) in &scratch.pool_scored {
                o.pool_order.push(crate::fob_obs::FobPoolEntry {
                    doc: d,
                    tier: if acq.is_some() { Some(scratch.doc_tier[d as usize]) } else { None },
                    final_score: sc,
                });
            }
        }
        scratch.obs = fob;
        if self.v3.is_some() {
            self.v3_finish_scoring(scratch);
        }""")

# 6. external id accessor on DenseIndex
s += """

impl DenseIndex {
    /// External id of an internal document index (FOB-0B observation mapping only).
    pub fn external_id_of(&self, doc: u32) -> u64 {
        self.external_ids[doc as usize]
    }
}
"""
D.write_text(s, encoding="utf-8", newline="\n")

# ---- pipeline hooks
P = SRC / "pipeline.rs"
t = P.read_text(encoding="utf-8")


def prep(old, new, count=1):
    global t
    n = t.count(old)
    assert n == count, (n, old[:80])
    t = t.replace(old, new)


prep("    pub fn selected_menu(&self) -> &[u64] {",
     """    /// FOB-0B: enable the caller-owned observation sink for this workspace (touched-record cap).
    pub fn enable_fob_observation(&mut self, touched_cap: usize) {
        self.scratch.obs = Some(Box::new(crate::fob_obs::FobObs::new(touched_cap)));
    }

    pub fn disable_fob_observation(&mut self) {
        self.scratch.obs = None;
    }

    /// FOB-0B: the observation record of the most recent query, when enabled.
    pub fn fob_observation(&self) -> Option<&crate::fob_obs::FobObs> {
        self.scratch.obs.as_deref()
    }

    pub fn selected_menu(&self) -> &[u64] {""")
prep("        if S::ENABLED {\n            telemetry.record(TelemetryEvent::MenuCounts {",
     """        if let Some(o) = workspace.scratch.obs.as_mut() {
            o.menu = workspace.menu_ids.clone();
        }
        if S::ENABLED {
            telemetry.record(TelemetryEvent::MenuCounts {""")
prep("        if compare_pack {\n            telemetry.record(TelemetryEvent::MechanismEvaluated(MechanismId::M01_3Pack));",
     """        if let Some(o) = workspace.scratch.obs.as_mut() {
            o.delivered = workspace.packed_ids.clone();
        }
        if compare_pack {
            telemetry.record(TelemetryEvent::MechanismEvaluated(MechanismId::M01_3Pack));""")
prep("    pub fn index_footprint(&self) -> &crate::direct_runtime::DenseFootprint {",
     """    /// FOB-0B: external id of an internal document index from an observation record.
    pub fn fob_external_id(&self, doc: u32) -> u64 {
        self.index.external_id_of(doc)
    }

    pub fn index_footprint(&self) -> &crate::direct_runtime::DenseFootprint {""")
P.write_text(t, encoding="utf-8", newline="\n")

L = SRC / "lib.rs"
u = L.read_text(encoding="utf-8")
assert u.count("pub mod entropy_math;\n") == 1
u = u.replace("pub mod entropy_math;\n", "pub mod entropy_math;\npub mod fob_obs;\n", 1)
L.write_text(u, encoding="utf-8", newline="\n")
print("patched M1 hooks")
