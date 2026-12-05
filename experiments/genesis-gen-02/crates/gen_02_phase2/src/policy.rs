//! Frozen Candidate State, Compatibility Rules, Proposal Generator, and Complexity Penalty (`GEN-02-DISCOVERY-POLICY-LOCK-V02`).

use std::collections::BTreeMap;

use serde::Serialize;

use crate::engine::{OrderScope, TemporalMode, VariantConfig};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Serialize)]
pub enum BracketKind {
    NakedLexicalPos,
    ObservabilityBoundaryMeta,
}

impl BracketKind {
    pub fn as_str(&self) -> &'static str {
        match self {
            BracketKind::NakedLexicalPos => "NAKED_LEXICAL_POS",
            BracketKind::ObservabilityBoundaryMeta => {
                "OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META"
            }
        }
    }
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub enum M01Spec {
    MenuOnly(f64),
    PackOnly(f64, f64),
    Combined(f64, f64, f64),
}

fn ser_temporal_mode<S: serde::Serializer>(m: &TemporalMode, s: S) -> Result<S::Ok, S::Error> {
    s.serialize_str(&format!("{m:?}"))
}

fn ser_order_scope<S: serde::Serializer>(sc: &Option<OrderScope>, s: S) -> Result<S::Ok, S::Error> {
    match sc {
        None => s.serialize_none(),
        Some(v) => s.serialize_some(&format!("{v:?}")),
    }
}

#[derive(Clone, Debug, PartialEq, Serialize)]
pub enum M06Spec {
    #[serde(serialize_with = "ser_temporal_mode")]
    MetaValidity(TemporalMode),
    TextStale(f32),
}

#[derive(Clone, Debug, Default, PartialEq, Serialize)]
pub struct CandidateState {
    pub m01: Option<M01Spec>,
    pub m02_1_idf: Option<f32>,
    pub m02_2_cov: Option<(f32, f32)>,   // (exp, floor)
    pub m03_1_field: Option<(f32, f32)>, // (title_weight, doc_len_alpha)
    pub m04_1_alias: Option<f32>,
    pub m04_2_morph: Option<f32>,
    #[serde(serialize_with = "ser_order_scope")]
    pub m05_1_scope: Option<OrderScope>,
    pub m05_2_passive: Option<(u32, f32)>, // (max_win, bonus)
    pub m06: Option<M06Spec>,
}

impl CandidateState {
    pub fn incumbent() -> Self {
        Self::default()
    }

    pub fn descriptor_id(&self) -> String {
        let mut parts = Vec::new();
        if let Some(m1) = &self.m01 {
            match m1 {
                M01Spec::MenuOnly(l) => parts.push(format!("M01.1(l={l:.2})")),
                M01Spec::PackOnly(a, b) => parts.push(format!("M01.2(a={a:.2},b={b:.2})")),
                M01Spec::Combined(l, a, b) => {
                    parts.push(format!("M01.3(l={l:.2},a={a:.2},b={b:.2})"))
                }
            }
        }
        if let Some(idf) = self.m02_1_idf {
            parts.push(format!("M02.1(idf={idf:.2})"));
        }
        if let Some((e, f)) = self.m02_2_cov {
            parts.push(format!("M02.2(e={e:.1},f={f:.2})"));
        }
        if let Some((tw, da)) = self.m03_1_field {
            parts.push(format!("M03.1(tw={tw:.2},da={da:.2})"));
        }
        if let Some(q) = self.m04_1_alias {
            parts.push(format!("M04.1(q={q:.2})"));
        }
        if let Some(q) = self.m04_2_morph {
            parts.push(format!("M04.2(q={q:.2})"));
        }
        if let Some(sc) = self.m05_1_scope {
            let lbl = match sc {
                OrderScope::GlobalField => "global",
                OrderScope::WithinFrozenSegment => "within_seg",
                OrderScope::MaxSegmentAndWindow6 => "max_seg_win6",
            };
            parts.push(format!("M05.1({lbl})"));
        }
        if let Some((w, b)) = self.m05_2_passive {
            parts.push(format!("M05.2(w={w},b={b:.2})"));
        }
        if let Some(m6) = &self.m06 {
            match m6 {
                M06Spec::MetaValidity(m) => parts.push(format!("M06.1({m:?})")),
                M06Spec::TextStale(f) => parts.push(format!("M06.2(f={f:.2})")),
            }
        }
        if parts.is_empty() {
            "M00_IDENTITY_INCUMBENT".to_string()
        } else {
            parts.join("+")
        }
    }

    pub fn active_dof(&self) -> usize {
        let mut dof = 0_usize;
        if let Some(m1) = &self.m01 {
            dof += match m1 {
                M01Spec::MenuOnly(_) | M01Spec::PackOnly(_, _) => 2,
                M01Spec::Combined(_, _, _) => 3, // Supersedes M01.1+M01.2 with combined dof=3
            };
        }
        if self.m02_1_idf.is_some() {
            dof += 1;
        }
        if self.m02_2_cov.is_some() {
            dof += 2;
        }
        if self.m03_1_field.is_some() {
            dof += 2;
        }
        if self.m04_1_alias.is_some() {
            dof += 2;
        }
        if self.m04_2_morph.is_some() {
            dof += 1;
        }
        if self.m05_1_scope.is_some() {
            dof += 1;
        }
        if self.m05_2_passive.is_some() {
            dof += 2;
        }
        if let Some(m6) = &self.m06 {
            dof += match m6 {
                M06Spec::MetaValidity(_) => 2,
                M06Spec::TextStale(_) => 1,
            };
        }
        dof
    }

    pub fn has_l1(&self) -> bool {
        self.m04_1_alias.is_some() || self.m04_2_morph.is_some()
    }

    pub fn has_l2(&self) -> bool {
        self.m05_2_passive.is_some() || self.m06.is_some()
    }

    pub fn p_cost(&self) -> f64 {
        let dof = self.active_dof() as f64;
        0.004 * dof
            + if self.has_l1() { 0.005 } else { 0.0 }
            + if self.has_l2() { 0.010 } else { 0.0 }
    }

    pub fn to_variant_config(&self, bracket: BracketKind) -> VariantConfig {
        let mut c = VariantConfig::incumbent();
        c.id = self.descriptor_id();
        c.bracket = bracket.as_str().to_string();
        if let Some(m1) = &self.m01 {
            match *m1 {
                M01Spec::MenuOnly(l) => c.m01_menu_lambda = Some(l),
                M01Spec::PackOnly(a, b) => {
                    c.m01_pack_alpha = Some(a);
                    c.m01_pack_beta = Some(b);
                }
                M01Spec::Combined(l, a, b) => {
                    c.m01_menu_lambda = Some(l);
                    c.m01_pack_alpha = Some(a);
                    c.m01_pack_beta = Some(b);
                }
            }
        }
        if let Some(idf) = self.m02_1_idf {
            c.idf_blend = idf;
        }
        if let Some((e, f)) = self.m02_2_cov {
            c.coverage_exponent = e;
            c.coverage_floor = f;
        }
        if let Some((tw, da)) = self.m03_1_field {
            c.title_weight = tw;
            c.doc_total_len_damp_alpha = da;
        }
        if let Some(aq) = self.m04_1_alias {
            c.m04_compound_alias_quality = Some(aq);
        }
        if let Some(mq) = self.m04_2_morph {
            c.m04_morph_quality = Some(mq);
        }
        if let Some(sc) = self.m05_1_scope {
            c.order_scope = sc;
        }
        if let Some((w, b)) = self.m05_2_passive {
            c.m05_passive_max_window = Some(w);
            c.m05_voice_order_bonus = b;
        }
        if let Some(m6) = &self.m06 {
            match *m6 {
                M06Spec::MetaValidity(mode) => c.m06_meta_mode = mode,
                M06Spec::TextStale(sf) => c.m06_text_stale_factor = Some(sf),
            }
        }
        c
    }
}

#[derive(Clone, Debug, Serialize)]
pub struct ProposalMove {
    pub op_id: String,
    pub params: BTreeMap<String, String>,
    pub next_state: Option<CandidateState>,
    pub incompatible_reason: Option<String>,
}

fn emit_move(
    op_id: &str,
    params: BTreeMap<String, String>,
    ns: CandidateState,
    parent: &CandidateState,
) -> ProposalMove {
    if &ns == parent {
        ProposalMove {
            op_id: op_id.to_string(),
            params,
            next_state: None,
            incompatible_reason: Some("NO_OP_ALREADY_ACTIVE".to_string()),
        }
    } else {
        ProposalMove {
            op_id: op_id.to_string(),
            params,
            next_state: Some(ns),
            incompatible_reason: None,
        }
    }
}

/// Strictly symmetric round-proposal generator across all three arms within the declared bracket.
/// Never suppresses previously null-effect standalone operators (`M01.1`, `M02.1`, `M02.2`, `M04.2`, `M05.1`).
pub fn generate_round_proposals(
    parent: &CandidateState,
    bracket: BracketKind,
) -> Vec<ProposalMove> {
    let mut out = Vec::new();
    let pmap = |pairs: &[(&str, String)]| -> BTreeMap<String, String> {
        pairs
            .iter()
            .map(|(k, v)| ((*k).to_string(), v.clone()))
            .collect()
    };

    // 1. M01.1 (lambda in {0.25, 0.50, 0.75}) — upgrades PackOnly(a,b) -> Combined(l,a,b) cleanly
    for &lam in &[0.25_f64, 0.50, 0.75] {
        let mut ns = parent.clone();
        ns.m01 = Some(match &parent.m01 {
            Some(M01Spec::PackOnly(a, b)) | Some(M01Spec::Combined(_, a, b)) => {
                M01Spec::Combined(lam, *a, *b)
            }
            _ => M01Spec::MenuOnly(lam),
        });
        out.push(emit_move(
            "M01.1_GREEDY_SET_COVERAGE_MENU",
            pmap(&[("lambda", format!("{lam:.2}"))]),
            ns,
            parent,
        ));
    }

    // 2. M01.2 (alpha in {0.10, 0.25} x beta in {0.25, 0.50}) — upgrades MenuOnly(l) -> Combined(l,a,b) cleanly
    for &alpha in &[0.10_f64, 0.25] {
        for &beta in &[0.25_f64, 0.50] {
            let mut ns = parent.clone();
            ns.m01 = Some(match &parent.m01 {
                Some(M01Spec::MenuOnly(l)) | Some(M01Spec::Combined(l, _, _)) => {
                    M01Spec::Combined(*l, alpha, beta)
                }
                _ => M01Spec::PackOnly(alpha, beta),
            });
            out.push(emit_move(
                "M01.2_COVERAGE_DENSITY_PACKING",
                pmap(&[
                    ("alpha", format!("{alpha:.2}")),
                    ("beta", format!("{beta:.2}")),
                ]),
                ns,
                parent,
            ));
        }
    }

    // 3. M01.3 pure composition (lambda in {0.25, 0.50} x alpha in {0.10, 0.25} x beta in {0.25, 0.50})
    for &lam in &[0.25_f64, 0.50] {
        for &alpha in &[0.10_f64, 0.25] {
            for &beta in &[0.25_f64, 0.50] {
                let mut ns = parent.clone();
                ns.m01 = Some(M01Spec::Combined(lam, alpha, beta));
                out.push(emit_move(
                    "M01.3_COMBINED_SET_MENU_AND_PACK",
                    pmap(&[
                        ("lambda", format!("{lam:.2}")),
                        ("alpha", format!("{alpha:.2}")),
                        ("beta", format!("{beta:.2}")),
                    ]),
                    ns,
                    parent,
                ));
            }
        }
    }

    // 4. M02.1 (idf_blend in {0.50, 1.00})
    for &idf in &[0.50_f32, 1.00] {
        let mut ns = parent.clone();
        ns.m02_1_idf = Some(idf);
        out.push(emit_move(
            "M02.1_RARITY_WEIGHTED_GROUP_COVERAGE",
            pmap(&[("idf_blend", format!("{idf:.2}"))]),
            ns,
            parent,
        ));
    }

    // 5. M02.2 (coverage_exponent in {0.5, 1.0, 1.5} x coverage_floor in {0.10, 0.20})
    for &exp in &[0.5_f32, 1.0, 1.5] {
        for &fl in &[0.10_f32, 0.20] {
            let mut ns = parent.clone();
            ns.m02_2_cov = Some((exp, fl));
            out.push(emit_move(
                "M02.2_SOFT_EXPONENT_OR_FLOOR_RELAX",
                pmap(&[
                    ("coverage_exponent", format!("{exp:.1}")),
                    ("coverage_floor", format!("{fl:.2}")),
                ]),
                ns,
                parent,
            ));
        }
    }

    // 6. M03.1 (title_weight in {1.25, 1.50, 2.00} x doc_total_len_damp_alpha in {0.00, 0.25, 0.50}, skip (2.00, 0.00))
    for &tw in &[1.25_f32, 1.50, 2.00] {
        for &da in &[0.00_f32, 0.25, 0.50] {
            if (tw - 2.0).abs() < 1e-6 && da.abs() < 1e-6 {
                continue;
            }
            let mut ns = parent.clone();
            ns.m03_1_field = Some((tw, da));
            out.push(emit_move(
                "M03.1_FIELD_NORM_SATURATION_CAP",
                pmap(&[
                    ("title_weight", format!("{tw:.2}")),
                    ("doc_total_len_damp_alpha", format!("{da:.2}")),
                ]),
                ns,
                parent,
            ));
        }
    }

    // 7. M04.1 (canonical_alias_quality in {0.75, 0.85})
    for &aq in &[0.75_f32, 0.85] {
        let mut ns = parent.clone();
        ns.m04_1_alias = Some(aq);
        out.push(emit_move(
            "M04.1_WHOLE_IDENTIFIER_CANONICAL_ALIAS",
            pmap(&[("canonical_alias_quality", format!("{aq:.2}"))]),
            ns,
            parent,
        ));
    }

    // 8. M04.2 (stem_quality in {0.65, 0.75})
    for &mq in &[0.65_f32, 0.75] {
        let mut ns = parent.clone();
        ns.m04_2_morph = Some(mq);
        out.push(emit_move(
            "M04.2_DETERMINISTIC_RULE_MORPH_SUFFIX",
            pmap(&[("stem_quality", format!("{mq:.2}"))]),
            ns,
            parent,
        ));
    }

    // 9. M05.1 (order_scope in {WithinFrozenSegment, MaxSegmentAndWindow6})
    for (lbl, sc) in [
        ("within_frozen_segment", OrderScope::WithinFrozenSegment),
        (
            "max_within_segment_and_window6",
            OrderScope::MaxSegmentAndWindow6,
        ),
    ] {
        let mut ns = parent.clone();
        ns.m05_1_scope = Some(sc);
        out.push(emit_move(
            "M05.1_SEGMENT_LOCAL_ORDER",
            pmap(&[("order_scope", lbl.to_string())]),
            ns,
            parent,
        ));
    }

    // 10. M05.2 (passive_window_max_tokens in {6, 8} x voice_order_bonus in {0.85, 1.00})
    for &w in &[6_u32, 8] {
        for &b in &[0.85_f32, 1.00] {
            let mut ns = parent.clone();
            ns.m05_2_passive = Some((w, b));
            out.push(emit_move(
                "M05.2_PASSIVE_AUXILIARY_VOICE_CORRESPONDENCE",
                pmap(&[
                    ("passive_window_max_tokens", w.to_string()),
                    ("voice_order_bonus", format!("{b:.2}")),
                ]),
                ns,
                parent,
            ));
        }
    }

    // 11. M06.2 (stale_text_factor in {0.10, 0.25}) — mutually exclusive with M06.1
    for &sf in &[0.10_f32, 0.25] {
        if matches!(parent.m06, Some(M06Spec::MetaValidity(_))) {
            out.push(ProposalMove {
                op_id: "M06.2_TEXTUAL_PROVENANCE_STALE_DEMOTION".to_string(),
                params: pmap(&[("stale_text_factor", format!("{sf:.2}"))]),
                next_state: None,
                incompatible_reason: Some("INCOMPATIBLE_MUTUAL_EXCLUSION:M06.1_ACTIVE".to_string()),
            });
        } else {
            let mut ns = parent.clone();
            ns.m06 = Some(M06Spec::TextStale(sf));
            out.push(emit_move(
                "M06.2_TEXTUAL_PROVENANCE_STALE_DEMOTION",
                pmap(&[("stale_text_factor", format!("{sf:.2}"))]),
                ns,
                parent,
            ));
        }
    }

    // 12. M06.1 ONLY inside Secondary Bracket (`OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META`)
    if bracket == BracketKind::ObservabilityBoundaryMeta {
        for (lbl, mode) in [
            ("hard_filter", TemporalMode::HardFilter),
            ("soft_floor_0p05", TemporalMode::SoftFloor0p05),
        ] {
            if matches!(parent.m06, Some(M06Spec::TextStale(_))) {
                out.push(ProposalMove {
                    op_id: "M06.1_EXPLICIT_METADATA_VALIDITY_PRECEDENCE".to_string(),
                    params: pmap(&[("stale_demotion_mode", lbl.to_string())]),
                    next_state: None,
                    incompatible_reason: Some(
                        "INCOMPATIBLE_MUTUAL_EXCLUSION:M06.2_ACTIVE".to_string(),
                    ),
                });
            } else {
                let mut ns = parent.clone();
                ns.m06 = Some(M06Spec::MetaValidity(mode));
                out.push(emit_move(
                    "M06.1_EXPLICIT_METADATA_VALIDITY_PRECEDENCE",
                    pmap(&[("stale_demotion_mode", lbl.to_string())]),
                    ns,
                    parent,
                ));
            }
        }
    }

    out
}
