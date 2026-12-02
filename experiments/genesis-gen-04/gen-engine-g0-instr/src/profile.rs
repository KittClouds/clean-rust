use crate::engine::{TemporalMode, VariantConfig};
use crate::telemetry::MechanismId;

/// The six GEN-04 V02.1 frozen configurations, exposed under product-facing names.
#[derive(Clone, Copy, Debug, Eq, PartialEq, Hash)]
pub enum FrozenProfile {
    Qps,
    Pooled,
    Gen,
    GenMeta,
    QpsMeta,
    PooledMeta,
}

impl FrozenProfile {
    pub const ALL: [Self; 6] = [
        Self::Qps,
        Self::Pooled,
        Self::Gen,
        Self::GenMeta,
        Self::QpsMeta,
        Self::PooledMeta,
    ];

    pub const fn as_str(self) -> &'static str {
        match self {
            Self::Qps => "QPS",
            Self::Pooled => "POOLED",
            Self::Gen => "GEN",
            Self::GenMeta => "GEN+META",
            Self::QpsMeta => "QPS+META",
            Self::PooledMeta => "POOLED+META",
        }
    }

    pub const fn historical_arm_id(self) -> &'static str {
        match self {
            Self::Qps => "OPT-DEV-ORD",
            Self::Pooled => "OPT-DEV-POOLED",
            Self::Gen => "OPT-GEN",
            Self::GenMeta => "OPT-GEN+META",
            Self::QpsMeta => "OPT-DEV-ORD+META",
            Self::PooledMeta => "OPT-DEV-POOLED+META",
        }
    }

    /// Recreates the fixed V02.1 parameterization. This is not a tuning surface.
    pub fn config(self) -> VariantConfig {
        let mut cfg = VariantConfig::incumbent();
        cfg.id = self.historical_arm_id().to_owned();
        cfg.family = "GENESIS_FROZEN_PROFILE".to_owned();

        match self {
            Self::Qps => {}
            Self::Pooled => {
                cfg.m01_menu_lambda = Some(0.25);
                cfg.m01_pack_alpha = Some(0.25);
                cfg.m01_pack_beta = Some(0.25);
                cfg.m04_compound_alias_quality = Some(0.85);
                cfg.m06_text_stale_factor = Some(0.10);
            }
            Self::Gen => {
                cfg.m01_menu_lambda = Some(0.25);
                cfg.m01_pack_alpha = Some(0.10);
                cfg.m01_pack_beta = Some(0.25);
                cfg.m04_compound_alias_quality = Some(0.85);
                cfg.m05_passive_max_window = Some(6);
                cfg.m05_voice_order_bonus = 0.85;
                cfg.m06_text_stale_factor = Some(0.10);
            }
            Self::GenMeta => {
                cfg.m01_menu_lambda = Some(0.25);
                cfg.m01_pack_alpha = Some(0.25);
                cfg.m01_pack_beta = Some(0.25);
                cfg.m04_compound_alias_quality = Some(0.85);
                cfg.m05_passive_max_window = Some(6);
                cfg.m05_voice_order_bonus = 0.85;
                cfg.m06_meta_mode = TemporalMode::HardFilter;
            }
            Self::QpsMeta => cfg.m06_meta_mode = TemporalMode::HardFilter,
            Self::PooledMeta => {
                cfg.m01_menu_lambda = Some(0.25);
                cfg.m01_pack_alpha = Some(0.25);
                cfg.m01_pack_beta = Some(0.50);
                cfg.m04_compound_alias_quality = Some(0.85);
                cfg.m06_meta_mode = TemporalMode::HardFilter;
            }
        }
        cfg
    }
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub enum RepertoireDisposition {
    FrozenProfileMechanism,
    RetainedOffByDefault,
    FalsifiedOrNonTransferring,
    ExperimentalOnly,
}

#[derive(Clone, Copy, Debug, Eq, PartialEq)]
pub struct RepertoireEntry {
    pub id: MechanismId,
    pub disposition: RepertoireDisposition,
    pub default_enabled: bool,
    pub note: &'static str,
}

/// Historical operators remain discoverable without being enabled by the default profile.
#[derive(Clone, Copy, Debug, Default)]
pub struct MechanismRepertoire;

impl MechanismRepertoire {
    pub const ENTRIES: &'static [RepertoireEntry] = &[
        RepertoireEntry { id: MechanismId::M01_1Menu, disposition: RepertoireDisposition::FrozenProfileMechanism, default_enabled: false, note: "Normalized marginal group-coverage menu selector." },
        RepertoireEntry { id: MechanismId::M01_2Pack, disposition: RepertoireDisposition::FrozenProfileMechanism, default_enabled: false, note: "Cost-normalized evidence packing." },
        RepertoireEntry { id: MechanismId::M01_3Menu, disposition: RepertoireDisposition::FrozenProfileMechanism, default_enabled: false, note: "Frozen lambda menu profile; preserved only at registered values." },
        RepertoireEntry { id: MechanismId::M01_3Pack, disposition: RepertoireDisposition::FrozenProfileMechanism, default_enabled: false, note: "Frozen alpha/beta packing profile; preserved only at registered values." },
        RepertoireEntry { id: MechanismId::M02_1Idf, disposition: RepertoireDisposition::FalsifiedOrNonTransferring, default_enabled: false, note: "IDF blend retained for historical replay; no default enablement." },
        RepertoireEntry { id: MechanismId::M02_2Coverage, disposition: RepertoireDisposition::ExperimentalOnly, default_enabled: false, note: "Coverage exponent/floor variants remain research-only." },
        RepertoireEntry { id: MechanismId::M03_1Fields, disposition: RepertoireDisposition::ExperimentalOnly, default_enabled: false, note: "Field and document-length variants remain research-only." },
        RepertoireEntry { id: MechanismId::M04_1Alias, disposition: RepertoireDisposition::FrozenProfileMechanism, default_enabled: false, note: "Compound canonical-alias matching." },
        RepertoireEntry { id: MechanismId::M04_2Morph, disposition: RepertoireDisposition::FalsifiedOrNonTransferring, default_enabled: false, note: "Morphology retained for historical replay; exact-literal controls dominate its prior probe." },
        RepertoireEntry { id: MechanismId::M05_1Order, disposition: RepertoireDisposition::FalsifiedOrNonTransferring, default_enabled: false, note: "Alternate order-window scopes remain disabled by default." },
        RepertoireEntry { id: MechanismId::M05_2Passive, disposition: RepertoireDisposition::FrozenProfileMechanism, default_enabled: false, note: "Passive auxiliary correspondence; only GEN profiles enable it." },
        RepertoireEntry { id: MechanismId::M06_1Validity, disposition: RepertoireDisposition::FrozenProfileMechanism, default_enabled: false, note: "Temporal validity metadata; only metadata profiles enable it." },
        RepertoireEntry { id: MechanismId::M06_2StaleText, disposition: RepertoireDisposition::FrozenProfileMechanism, default_enabled: false, note: "Textual stale cue; POOLED and GEN profiles enable it." },
    ];

    pub const fn entries(self) -> &'static [RepertoireEntry] {
        Self::ENTRIES
    }
}
