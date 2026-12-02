//! Frozen GEN-04 V02.1 Contender Inventory & Identity Lock.
//!
//! Enforces exact parameter configurations, active DoFs (Naked 0/6/8; Metadata 2/7/9),
//! original M05.2(w=6, b=0.85) retention, and fail-closed `config_blake3` / `det_blake3_ord` checks.

use anyhow::{ensure, Result};
use serde::Serialize;

use crate::engine::TemporalMode;
use crate::policy::{BracketKind, CandidateState, M01Spec, M06Spec};
use crate::shared::blake3_json;

#[derive(Clone, Debug)]
pub struct LockedContender {
    pub arm_id: &'static str,
    pub bracket: BracketKind,
    pub state: CandidateState,
    pub expected_dof: usize,
    pub expected_config_blake3: &'static str,
    pub expected_det_blake3_ord: &'static str,
    pub is_ancestor: bool,
}

#[derive(Clone, Debug, Serialize)]
pub struct VerifiedContenderManifestRow {
    pub arm_id: String,
    pub bracket: String,
    pub descriptor: String,
    pub active_dof: usize,
    pub config_blake3: String,
    pub det_blake3_ord_expected: String,
    pub is_ancestor: bool,
    pub m05_2_params: Option<(u32, f32)>,
}

/// Returns all 6 locked GEN-04 V02.1 contenders across Primary (`NAKED_LEXICAL_POS`)
/// and Secondary (`OBSERVABILITY_BOUNDARY_EXTENSION_TEMPORAL_META`) brackets.
/// Neither `w=8` R5 replay nor `PROBE_M03_1_PLUS_M01_2` enters this contender inventory.
pub fn locked_v02_1_contenders() -> Vec<LockedContender> {
    let m01_pld = Some(M01Spec::Combined(0.25, 0.25, 0.25));
    let m01_gen = Some(M01Spec::Combined(0.25, 0.10, 0.25));
    let m01_pm = Some(M01Spec::Combined(0.25, 0.25, 0.50));

    vec![
        LockedContender {
            arm_id: "OPT-DEV-ORD",
            bracket: BracketKind::NakedLexicalPos,
            state: CandidateState::incumbent(),
            expected_dof: 0,
            expected_config_blake3:
                "21259249298dbe6b7cad054569d06243f1ea0e7727c58383e5de8f7da5272e20",
            expected_det_blake3_ord:
                "eecb9af3db1af0d930f6a37d41bb29e242716bb97ad65ab85db3ff8fbcbff15f",
            is_ancestor: true,
        },
        LockedContender {
            arm_id: "OPT-DEV-POOLED",
            bracket: BracketKind::NakedLexicalPos,
            state: CandidateState {
                m01: m01_pld.clone(),
                m04_1_alias: Some(0.85),
                m06: Some(M06Spec::TextStale(0.10)),
                ..Default::default()
            },
            expected_dof: 6,
            expected_config_blake3:
                "cd850caf13fe53fb3d43d825e496f9b0c4fe0090d4159d231714c0b375152d45",
            expected_det_blake3_ord:
                "f07f4cd8c02f8a8836248e5158faf2da6e6dcf6d0fefb7097fd88b145cde0a24",
            is_ancestor: false,
        },
        LockedContender {
            arm_id: "OPT-GEN",
            bracket: BracketKind::NakedLexicalPos,
            state: CandidateState {
                m01: m01_gen,
                m04_1_alias: Some(0.85),
                m05_2_passive: Some((6, 0.85)),
                m06: Some(M06Spec::TextStale(0.10)),
                ..Default::default()
            },
            expected_dof: 8,
            expected_config_blake3:
                "4e93ce8c128982cb0a29fe3d9b4e1d4a82ff06c13ec8cf3046ca8e5da2411311",
            expected_det_blake3_ord:
                "f07f4cd8c02f8a8836248e5158faf2da6e6dcf6d0fefb7097fd88b145cde0a24",
            is_ancestor: false,
        },
        LockedContender {
            arm_id: "OPT-DEV-ORD+META",
            bracket: BracketKind::ObservabilityBoundaryMeta,
            state: CandidateState {
                m06: Some(M06Spec::MetaValidity(TemporalMode::HardFilter)),
                ..Default::default()
            },
            expected_dof: 2,
            expected_config_blake3:
                "4260a656555a007d94eba1bad3efe4a5e1f7ae222b585ae26d0097d949f46be2",
            expected_det_blake3_ord:
                "9ef0588e02e29e45ac5480ad64f62f5ec73a535fb347710d79da3dbdfd3f59e8",
            is_ancestor: true,
        },
        LockedContender {
            arm_id: "OPT-DEV-POOLED+META",
            bracket: BracketKind::ObservabilityBoundaryMeta,
            state: CandidateState {
                m01: m01_pm,
                m04_1_alias: Some(0.85),
                m06: Some(M06Spec::MetaValidity(TemporalMode::HardFilter)),
                ..Default::default()
            },
            expected_dof: 7,
            expected_config_blake3:
                "e6cf2eea0d717d4874c5a31edf45f1bbafe09e845be6cb0e1c72af1aaedd2fdf",
            expected_det_blake3_ord:
                "436ea6af2b3b213df667fde752f20986a9b32ad38b0ab80328df96571f2bed7f",
            is_ancestor: false,
        },
        LockedContender {
            arm_id: "OPT-GEN+META",
            bracket: BracketKind::ObservabilityBoundaryMeta,
            state: CandidateState {
                m01: m01_pld,
                m04_1_alias: Some(0.85),
                m05_2_passive: Some((6, 0.85)),
                m06: Some(M06Spec::MetaValidity(TemporalMode::HardFilter)),
                ..Default::default()
            },
            expected_dof: 9,
            expected_config_blake3:
                "5084db045e32bdd970d4b97344e94f5992a604179eed7463e555814072afd414",
            expected_det_blake3_ord:
                "436ea6af2b3b213df667fde752f20986a9b32ad38b0ab80328df96571f2bed7f",
            is_ancestor: false,
        },
    ]
}

/// Fail-closed verification that every contender reproduces its locked `active_dof`, `M05.2(6, 0.85)`,
/// and canonical `config_blake3` digest prior to any dev preflight or prospective run.
pub fn verify_locked_contenders() -> Result<Vec<VerifiedContenderManifestRow>> {
    let arms = locked_v02_1_contenders();
    ensure!(
        arms.len() == 6,
        "Expected exactly 6 locked GEN-04 V02.1 contenders"
    );

    let mut out = Vec::with_capacity(arms.len());
    for a in &arms {
        let dof = a.state.active_dof();
        ensure!(
            dof == a.expected_dof,
            "DoF mismatch on {}: got {dof}, expected {}",
            a.arm_id,
            a.expected_dof
        );
        let b3 = blake3_json(&a.state)?;
        ensure!(
            b3 == a.expected_config_blake3,
            "Config BLAKE3 drift on {}: got {b3}, expected {}",
            a.arm_id,
            a.expected_config_blake3
        );
        ensure!(
            a.expected_det_blake3_ord.len() == 64
                && !a.expected_det_blake3_ord.chars().all(|c| c == '0'),
            "Placeholder zero det_blake3_ord prohibited on {}",
            a.arm_id
        );
        if let Some((w, bon)) = a.state.m05_2_passive {
            ensure!(
                w == 6 && (bon - 0.85_f32).abs() < 1e-6,
                "M05.2 parameter drift on {}",
                a.arm_id
            );
        }
        ensure!(
            a.state.m03_1_field.is_none(),
            "PROBE M03.1 prohibited inside primary/secondary contenders"
        );
        out.push(VerifiedContenderManifestRow {
            arm_id: a.arm_id.to_string(),
            bracket: a.bracket.as_str().to_string(),
            descriptor: a.state.descriptor_id(),
            active_dof: dof,
            config_blake3: b3,
            det_blake3_ord_expected: a.expected_det_blake3_ord.to_string(),
            is_ancestor: a.is_ancestor,
            m05_2_params: a.state.m05_2_passive,
        });
    }
    Ok(out)
}
