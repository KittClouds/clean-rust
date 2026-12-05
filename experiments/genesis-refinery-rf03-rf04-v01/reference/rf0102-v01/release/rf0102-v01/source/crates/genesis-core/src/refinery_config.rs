//! Closed configuration vocabulary accepted by the first W1-H/IDX-P1 snapshot format.

use serde::Serialize;
use sha2::{Digest, Sha256};

use crate::acq_v01::AcqV01Config;
use crate::engine::{OrderScope, TemporalMode, VariantConfig};
use crate::profile::FrozenProfile;

pub const GEN_CONFIG_ID: &str = "genesis.w1h.idx-p1.gen/v1";
pub const ACQ_V01_CONFIG_ID: &str = "genesis.w1h.idx-p1.gen-acq-v01/v1";
pub const ACQ_V01_1_CONFIG_ID: &str = "genesis.w1h.idx-p1.gen-acq-v01-1/v1";
pub const ACQ_V02_CONFIG_ID: &str = "genesis.w1h.idx-p1.gen-acq-v02/v1";
pub const ACQ_V02_META_CONFIG_ID: &str = "genesis.w1h.idx-p1.gen-acq-v02-meta/v1";
pub const SUPPORTED_CONFIGURATION_IDS: &[&str] = &[
    GEN_CONFIG_ID,
    ACQ_V01_CONFIG_ID,
    ACQ_V01_1_CONFIG_ID,
    ACQ_V02_CONFIG_ID,
    ACQ_V02_META_CONFIG_ID,
];

#[derive(Clone, Copy)]
pub(crate) struct BuildConfig {
    pub profile: FrozenProfile,
    pub acq: Option<AcqV01Config>,
}

impl BuildConfig {
    pub fn variant(self) -> VariantConfig {
        let mut config = self.profile.config();
        if let Some(acq) = self.acq {
            config.id = acq.label.to_owned();
            config.family = "GEN_ACQ_V01_DESCENDANT".to_owned();
            if let Some(floor) = acq.coverage_floor_override {
                config.coverage_floor = floor;
            }
            if let Some(exponent) = acq.coverage_exponent_override {
                config.coverage_exponent = exponent;
            }
        }
        config
    }
}

pub(crate) fn resolve(id: &str) -> Option<BuildConfig> {
    let (profile, acq) = match id {
        GEN_CONFIG_ID => (FrozenProfile::Gen, None),
        ACQ_V01_CONFIG_ID => (FrozenProfile::Gen, Some(AcqV01Config::gen_acq_v01())),
        ACQ_V01_1_CONFIG_ID => (
            FrozenProfile::Gen,
            Some(AcqV01Config::gen_acq_v01_1_posthoc()),
        ),
        ACQ_V02_CONFIG_ID => (FrozenProfile::Gen, Some(AcqV01Config::gen_acq_v02())),
        ACQ_V02_META_CONFIG_ID => (
            FrozenProfile::GenMeta,
            Some(AcqV01Config::gen_acq_v02_meta()),
        ),
        _ => return None,
    };
    configuration_id(profile, acq)?;
    Some(BuildConfig { profile, acq })
}

pub(crate) fn configuration_id(
    profile: FrozenProfile,
    acq: Option<AcqV01Config>,
) -> Option<&'static str> {
    match (profile, acq.map(|a| a.label)) {
        (FrozenProfile::Gen, None) => Some(GEN_CONFIG_ID),
        (FrozenProfile::Gen, Some("GEN-ACQ-v01")) => Some(ACQ_V01_CONFIG_ID),
        (FrozenProfile::Gen, Some("GEN-ACQ-v01.1-posthoc")) => Some(ACQ_V01_1_CONFIG_ID),
        (FrozenProfile::Gen, Some("GEN-ACQ-v02")) => Some(ACQ_V02_CONFIG_ID),
        (FrozenProfile::GenMeta, Some("GEN-ACQ-v02+META")) => Some(ACQ_V02_META_CONFIG_ID),
        _ => None,
    }
}

/// A fixed-field, portable digest over every query-affecting `VariantConfig` field.
pub(crate) fn variant_fingerprint(config: &VariantConfig) -> [u8; 32] {
    #[derive(Serialize)]
    struct Projection<'a> {
        id: &'a str,
        family: &'a str,
        bracket: &'a str,
        k1: u32,
        title_weight: u32,
        body_weight: u32,
        length_b: u32,
        doc_total_len_damp_alpha: u32,
        coverage_floor: u32,
        coverage_exponent: u32,
        idf_blend: u32,
        proximity_weight: u32,
        order_weight: u32,
        phrase_weight: u32,
        segment_weight: u32,
        proximity_decay: u32,
        exhaustive_pool: bool,
        m01_menu_lambda: Option<u64>,
        m01_pack_alpha: Option<u64>,
        m01_pack_beta: Option<u64>,
        order_scope: &'static str,
        m05_passive_max_window: Option<u32>,
        m05_voice_order_bonus: u32,
        m04_compound_alias_quality: Option<u32>,
        m04_morph_quality: Option<u32>,
        m06_meta_mode: &'static str,
        m06_text_stale_factor: Option<u32>,
    }
    let projection = Projection {
        id: &config.id,
        family: &config.family,
        bracket: &config.bracket,
        k1: config.k1.to_bits(),
        title_weight: config.title_weight.to_bits(),
        body_weight: config.body_weight.to_bits(),
        length_b: config.length_b.to_bits(),
        doc_total_len_damp_alpha: config.doc_total_len_damp_alpha.to_bits(),
        coverage_floor: config.coverage_floor.to_bits(),
        coverage_exponent: config.coverage_exponent.to_bits(),
        idf_blend: config.idf_blend.to_bits(),
        proximity_weight: config.proximity_weight.to_bits(),
        order_weight: config.order_weight.to_bits(),
        phrase_weight: config.phrase_weight.to_bits(),
        segment_weight: config.segment_weight.to_bits(),
        proximity_decay: config.proximity_decay.to_bits(),
        exhaustive_pool: config.exhaustive_pool,
        m01_menu_lambda: config.m01_menu_lambda.map(f64::to_bits),
        m01_pack_alpha: config.m01_pack_alpha.map(f64::to_bits),
        m01_pack_beta: config.m01_pack_beta.map(f64::to_bits),
        order_scope: match config.order_scope {
            OrderScope::GlobalField => "global_field",
            OrderScope::WithinFrozenSegment => "within_frozen_segment",
            OrderScope::MaxSegmentAndWindow6 => "max_segment_and_window6",
        },
        m05_passive_max_window: config.m05_passive_max_window,
        m05_voice_order_bonus: config.m05_voice_order_bonus.to_bits(),
        m04_compound_alias_quality: config.m04_compound_alias_quality.map(f32::to_bits),
        m04_morph_quality: config.m04_morph_quality.map(f32::to_bits),
        m06_meta_mode: match config.m06_meta_mode {
            TemporalMode::Disabled => "disabled",
            TemporalMode::SoftFloor0p05 => "soft_floor_005",
            TemporalMode::HardFilter => "hard_filter",
        },
        m06_text_stale_factor: config.m06_text_stale_factor.map(f32::to_bits),
    };
    let bytes = serde_json::to_vec(&projection).expect("config projection is serializable");
    Sha256::digest(bytes).into()
}
