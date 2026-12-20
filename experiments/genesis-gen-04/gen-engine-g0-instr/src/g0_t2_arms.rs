//! G0 Tier-2 budget investigation arms (instrumented tree only; not part of the canonical engine).
//! Arm A: Tier-2 cap 0. Arm B: frozen `gen_acq_v02` (cap 10). Arm C: Tier-2 cap 24.
//! Each arm differs from `AcqV01Config::gen_acq_v02()` only in `label` and the Tier-2 `slot_cap`.

use crate::acq_v01::{AcqV01Config, Tier2Config, TIER2_V02};

/// Arm A: identical to `TIER2_V02` with the Tier-2 total pool cap at 0.
pub const TIER2_V02_T2OFF: Tier2Config = Tier2Config {
    slot_cap: Some(0),
    ..TIER2_V02
};

/// Arm C: identical to `TIER2_V02` with the Tier-2 total pool cap at 24 (K_target).
pub const TIER2_V02_T2K24: Tier2Config = Tier2Config {
    slot_cap: Some(24),
    ..TIER2_V02
};

impl AcqV01Config {
    /// Arm A (Tier-2 off).
    pub const fn gen_acq_v02_t2off() -> Self {
        let mut cfg = Self::gen_acq_v02();
        cfg.label = "GEN-ACQ-v02-T2off";
        cfg.tier2 = Some(TIER2_V02_T2OFF);
        cfg
    }

    /// Arm C (Tier-2 cap 24).
    pub const fn gen_acq_v02_t2k24() -> Self {
        let mut cfg = Self::gen_acq_v02();
        cfg.label = "GEN-ACQ-v02-T2K24";
        cfg.tier2 = Some(TIER2_V02_T2K24);
        cfg
    }
}
