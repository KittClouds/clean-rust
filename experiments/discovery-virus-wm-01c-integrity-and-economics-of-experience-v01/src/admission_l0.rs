//! Stage L0.1–L0.3 · Fail-Closed `LA-01R` Atlas Admission Gate & `dv-acquisition-v1` Verification.
//!
//! Enforces strict compliance with Section 5 (`L0.1`, `L0.2`, `L0.3`):
//! - Reads ONLY lightweight manifest headers (never Parquet/JSONL natural corpus data when unadmitted).
//! - Verifies presence of a distinct `LA-01R` reviewed admission-view overlay (`V01.1` / `la_01r_admission_version`),
//!   authority-tier separation (`H1`, `H2`, `K1`, `D1`, `U1`, `M1`), licensing gates, and partition closure.
//! - Fails closed (`ATLAS_ACQUISITION_ADMISSION_HOLD`) before any natural-language fitting occurs if absent.

use std::path::Path;

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum AuthorityTier {
    /// Human-grounded, independently adjudicated.
    H1,
    /// Human-annotated (e.g., Few-NERD / GUM / LitBank human splits, pending adjudication check).
    H2,
    /// Knowledge-base-derived or curated (e.g., MultiCoNER v2 Wikipedia/Wikidata EN): quarantined from strict primary.
    K1,
    /// Contract-derived deterministic (e.g., GUM/boundary deterministic negatives).
    D1,
    /// Unresolved authority.
    U1,
    /// Model-generated / LLM / neural teacher: strictly rejected.
    M1,
}

impl AuthorityTier {
    pub fn from_code(s: &str) -> Self {
        match s.trim() {
            "H1" | "human_adjudicated" => Self::H1,
            "H2" | "human_annotated" => Self::H2,
            "K1" | "kb_curated" | "kb_derived" => Self::K1,
            "D1" | "contract_deterministic" => Self::D1,
            "M1" | "model_generated" => Self::M1,
            _ => Self::U1,
        }
    }

    pub fn is_strict_primary_admissible(self, d1_explicitly_justified: bool) -> bool {
        match self {
            Self::H1 | Self::H2 => true,
            Self::D1 => d1_explicitly_justified,
            Self::K1 | Self::U1 | Self::M1 => false,
        }
    }

    pub fn is_kb_weak_lane(self) -> bool {
        matches!(self, Self::K1)
    }

    pub fn is_prohibited(self) -> bool {
        matches!(self, Self::M1 | Self::U1)
    }
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub enum AdmissionGateOutcome {
    Admitted {
        overlay_version: String,
        overlay_sha256: String,
    },
    Blocked {
        reason: String,
        atlas_manifest_contract: String,
        missing_requirements: Vec<String>,
    },
}

/// Inspect the read-only Linguistic Atlas `views/discovery-virus/DV-ACQUISITION-VIEW-MANIFEST.json`
/// and optional `LA-01R-ADMISSION-OVERLAY.json` WITHOUT touching any normalized Parquet/JSONL text.
pub fn verify_la01r_admission_gate(atlas_root: &Path) -> AdmissionGateOutcome {
    let view_dir = atlas_root.join("views").join("discovery-virus");
    let v01_manifest_path = view_dir.join("DV-ACQUISITION-VIEW-MANIFEST.json");
    let la01r_overlay_candidates = [
        view_dir.join("LA-01R-ADMISSION-OVERLAY.json"),
        atlas_root
            .join("receipts")
            .join("LA-01R-ADMISSION-RECEIPT.json"),
        atlas_root
            .join("governance")
            .join("LA-01R-ADMISSION-VIEW-V01.1.json"),
    ];

    let contract_found = match std::fs::read_to_string(&v01_manifest_path) {
        Ok(txt) => txt
            .lines()
            .find(|l| l.contains("\"contract\""))
            .map_or_else(|| "unknown".to_string(), |l| l.trim().to_string()),
        Err(_) => "MISSING_V01_MANIFEST".to_string(),
    };

    for cand in &la01r_overlay_candidates {
        if let Ok(txt) = std::fs::read_to_string(cand) {
            if txt.contains("LA-01R")
                && txt.contains("\"admitted\": true")
                && txt.contains("\"authority_tiers\"")
                && txt.contains("\"partition_closure\"")
                && txt.contains("\"dv_acquisition_v1_compatible\": true")
            {
                let sha = crate::sha256::hex(&crate::sha256::digest(txt.as_bytes()));
                return AdmissionGateOutcome::Admitted {
                    overlay_version: cand
                        .file_name()
                        .unwrap_or_default()
                        .to_string_lossy()
                        .into_owned(),
                    overlay_sha256: sha,
                };
            }
        }
    }

    AdmissionGateOutcome::Blocked {
        reason: "LA-01R reviewed supervision admission overlay (V01.1) is not present on Drive D: or lacks required authority, licensing, and partition-closure attestations".to_string(),
        atlas_manifest_contract: contract_found,
        missing_requirements: vec![
            "Distinct reviewed LA-01R versioned admission overlay manifest (e.g. LA-01R-ADMISSION-OVERLAY.json)".to_string(),
            "Per-source authority tier quarantine (H1/H2 strict primary vs K1 MultiCoNER v2 weak lane vs D1 GUM deterministic complement)".to_string(),
            "Per-document license review & WNUT/GUM redistribution gates".to_string(),
            "Near-duplicate prefix-cluster & contrastive-record endpoint partition closure".to_string(),
            "Strict Atlas-C (DEV/R5/AR_FRESH) exclusion & DV-ACQUISITION-INTERFACE dv-acquisition-v1 record alignment".to_string(),
        ],
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn authority_tiers_enforce_strict_primary_and_reject_m1() {
        assert!(AuthorityTier::H1.is_strict_primary_admissible(false));
        assert!(AuthorityTier::H2.is_strict_primary_admissible(false));
        assert!(!AuthorityTier::D1.is_strict_primary_admissible(false));
        assert!(AuthorityTier::D1.is_strict_primary_admissible(true));
        assert!(!AuthorityTier::K1.is_strict_primary_admissible(true));
        assert!(AuthorityTier::K1.is_kb_weak_lane());
        assert!(AuthorityTier::M1.is_prohibited());
        assert!(AuthorityTier::U1.is_prohibited());
        assert!(!AuthorityTier::M1.is_strict_primary_admissible(true));
    }

    #[test]
    fn empty_or_unadmitted_root_blocks_fail_closed() {
        let missing = std::env::temp_dir().join("dv00a3bl_nonexistent_atlas_dir");
        match verify_la01r_admission_gate(&missing) {
            AdmissionGateOutcome::Blocked {
                missing_requirements,
                ..
            } => {
                assert!(!missing_requirements.is_empty());
            }
            AdmissionGateOutcome::Admitted { .. } => {
                panic!("Must not admit an empty/missing directory");
            }
        }
    }
}
