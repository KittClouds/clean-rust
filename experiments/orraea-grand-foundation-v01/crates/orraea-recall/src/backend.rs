//! Versioned CRYSTALLIS & legacy semantic backend registry, compatibility policy,
//! and provenance contracts for ORRÆA Recall.

use std::collections::{BTreeMap, BTreeSet};

use serde::{Deserialize, Serialize};

#[derive(Clone, Copy, Debug, Eq, PartialEq, Hash, Serialize, Deserialize)]
#[serde(rename_all = "snake_case")]
pub enum AdmissionState {
    Frozen,
    Diagnostic,
    Experimental,
    Admitted,
    Disabled,
    Rejected,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SemanticBackendSpec {
    pub profile_id: String,
    pub producer_id: String,
    pub device_kind: String,
    pub admission: AdmissionState,
    pub role: String,
    pub supported_dimensions: Vec<u32>,
    pub default_enabled: bool,
    pub notes: String,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct CompatibilityPolicy {
    /// Fail-closed by default: must be explicitly opted in to query across distinct spaces.
    pub allow_cross_backend_read: bool,
    /// Optional explicit allowlist of index `space_id` hex strings reachable via compatible query encoder.
    pub compatible_index_spaces: BTreeSet<String>,
    /// Optional explicit allowlist of query `space_id` hex strings allowed to read across spaces.
    pub compatible_query_spaces: BTreeSet<String>,
    /// Require identical embedding dimensions even across bridged spaces.
    pub require_same_dimension: bool,
}

impl CompatibilityPolicy {
    pub fn strict() -> Self {
        Self {
            allow_cross_backend_read: false,
            compatible_index_spaces: BTreeSet::new(),
            compatible_query_spaces: BTreeSet::new(),
            require_same_dimension: true,
        }
    }

    pub fn with_explicit_bridge(index_space: impl Into<String>, query_space: impl Into<String>) -> Self {
        let mut p = Self::strict();
        p.allow_cross_backend_read = true;
        p.compatible_index_spaces.insert(index_space.into());
        p.compatible_query_spaces.insert(query_space.into());
        p
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CompatibilityDecision {
    pub compatible: bool,
    pub same_space: bool,
    pub bridged: bool,
    pub query_space: String,
    pub query_producer: String,
    pub index_space: String,
    pub index_producer: String,
    pub reason: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct SelectedBackendOutcome {
    pub requested_profile: String,
    pub selected_profile: String,
    pub fell_back: bool,
    pub admission: AdmissionState,
    pub reason: String,
}

#[derive(Clone, Debug, Serialize, Deserialize)]
pub struct BackendRegistry {
    specs: BTreeMap<String, SemanticBackendSpec>,
    pub default_profile: String,
}

impl Default for BackendRegistry {
    fn default() -> Self {
        Self::default_registry()
    }
}

impl BackendRegistry {
    pub fn default_registry() -> Self {
        let mut specs = BTreeMap::new();
        let entries = [
            SemanticBackendSpec {
                profile_id: "legacy".into(),
                producer_id: "phoenix-embed/jina-embeddings-v5-text-nano-retrieval".into(),
                device_kind: "cuda".into(),
                admission: AdmissionState::Frozen,
                role: "legacy_default".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: true,
                notes: "Sovereign CUDA FP16 default Plug encoder; preserved unchanged.".into(),
            },
            SemanticBackendSpec {
                profile_id: "sovereign".into(),
                producer_id: "phoenix-embed/jina-embeddings-v5-text-nano-retrieval".into(),
                device_kind: "cuda".into(),
                admission: AdmissionState::Frozen,
                role: "legacy_default".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: true,
                notes: "Explicit alias for Sovereign CUDA FP16 baseline.".into(),
            },
            SemanticBackendSpec {
                profile_id: "ort-cpu-fp16".into(),
                producer_id: "phoenix-embed/jina-embeddings-v5-text-nano-retrieval".into(),
                device_kind: "cpu".into(),
                admission: AdmissionState::Frozen,
                role: "cpu_reference_baseline".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: false,
                notes: "ORT CPU FP16 encoder; preserved reference baseline.".into(),
            },
            SemanticBackendSpec {
                profile_id: "ort-cpu-q4f16".into(),
                producer_id: "phoenix-embed/jina-embeddings-v5-text-nano-retrieval:ort-cpu-q4f16".into(),
                device_kind: "cpu".into(),
                admission: AdmissionState::Frozen,
                role: "cpu_quantized_baseline".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: false,
                notes: "ORT CPU Q4F16 quantized baseline; distinct weight pin and space_id.".into(),
            },
            SemanticBackendSpec {
                profile_id: "crystal-compact".into(),
                producer_id: "crystallis-c01/crystal-compact:g5_tensor_crystal".into(),
                device_kind: "cuda".into(),
                admission: AdmissionState::Admitted,
                role: "compact_gpu_host".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: false,
                notes: "G5 Tensor Crystal + HostPinnedAsyncF16: low-VRAM C6B GPU host.".into(),
            },
            SemanticBackendSpec {
                profile_id: "crystal-ingest".into(),
                producer_id: "crystallis-c01/crystal-ingest:g3_proj_local".into(),
                device_kind: "cuda".into(),
                admission: AdmissionState::Experimental,
                role: "bulk_ingest_gpu".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: false,
                notes: "G3 Projection-local + HostPinnedAsyncF16; faster bulk GPU ingestion candidate.".into(),
            },
            SemanticBackendSpec {
                profile_id: "crystal-device".into(),
                producer_id: "crystallis-c01/crystal-device:g5_tensor_crystal".into(),
                device_kind: "cuda".into(),
                admission: AdmissionState::Diagnostic,
                role: "diagnostic_device_resident".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: false,
                notes: "G5 DeviceResidentF16 diagnostic comparator (~235 MiB extra embed VRAM).".into(),
            },
            SemanticBackendSpec {
                profile_id: "crystal-cpu".into(),
                producer_id: "crystallis-c01/crystal-cpu:p3_i8_m4n2".into(),
                device_kind: "cpu".into(),
                admission: AdmissionState::Experimental,
                role: "compact_cpu_i8".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: false,
                notes: "P3 M=4 N=2 AVX2 int8 host CPU encoder (~39 MiB packed trunk).".into(),
            },
            SemanticBackendSpec {
                profile_id: "crystal-cpu-ingest".into(),
                producer_id: "crystallis-c01/crystal-cpu-ingest:p5_proj_local_f32".into(),
                device_kind: "cpu".into(),
                admission: AdmissionState::Experimental,
                role: "bulk_ingest_cpu".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: false,
                notes: "P5 Projection-local FP32 host CPU encoder with close C6B numerical parity.".into(),
            },
            SemanticBackendSpec {
                profile_id: "crystal-cpu-p1".into(),
                producer_id: "crystallis-c01/crystal-cpu-p1:p1_c00_i8".into(),
                device_kind: "cpu".into(),
                admission: AdmissionState::Diagnostic,
                role: "diagnostic_predecessor".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: false,
                notes: "Preserved C00 CPU packed int8 predecessor.".into(),
            },
            SemanticBackendSpec {
                profile_id: "crystal-cpu-p2".into(),
                producer_id: "crystallis-c01/crystal-cpu-p2:p2_audited_i8".into(),
                device_kind: "cpu".into(),
                admission: AdmissionState::Diagnostic,
                role: "diagnostic_predecessor".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: false,
                notes: "Preserved C01 audited M=4 N=1 int8 CPU predecessor.".into(),
            },
            SemanticBackendSpec {
                profile_id: "crystal-g1".into(),
                producer_id: "crystallis-c01/crystal-g1:g1_simt".into(),
                device_kind: "cuda".into(),
                admission: AdmissionState::Diagnostic,
                role: "diagnostic_predecessor".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: false,
                notes: "Preserved G1 SIMT Q4 CUDA kernel baseline.".into(),
            },
            SemanticBackendSpec {
                profile_id: "crystal-g2".into(),
                producer_id: "crystallis-c01/crystal-g2:g2_recon_cublas".into(),
                device_kind: "cuda".into(),
                admission: AdmissionState::Diagnostic,
                role: "diagnostic_predecessor".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: false,
                notes: "Preserved G2 full-trunk FP16 reconstruction + cuBLAS baseline.".into(),
            },
            SemanticBackendSpec {
                profile_id: "crystal-p6".into(),
                producer_id: "crystallis-c01/crystal-p6:p6_pair_act_lut".into(),
                device_kind: "cpu".into(),
                admission: AdmissionState::Rejected,
                role: "rejected".into(),
                supported_dimensions: vec![768, 512, 256],
                default_enabled: false,
                notes: "Permanently rejected C01 candidate: pair-LUT collapse (cos ~0.002).".into(),
            },
        ];
        for s in entries {
            specs.insert(s.profile_id.clone(), s);
        }
        Self {
            specs,
            default_profile: "legacy".into(),
        }
    }

    pub fn get(&self, profile_id: &str) -> Option<&SemanticBackendSpec> {
        self.specs.get(profile_id)
    }

    pub fn set_admission(&mut self, profile_id: &str, state: AdmissionState) -> bool {
        if let Some(spec) = self.specs.get_mut(profile_id) {
            spec.admission = state;
            true
        } else {
            false
        }
    }

    pub fn is_rejected_producer(&self, producer_id: &str) -> bool {
        self.specs
            .values()
            .any(|s| s.producer_id == producer_id && s.admission == AdmissionState::Rejected)
    }

    pub fn list(&self) -> Vec<&SemanticBackendSpec> {
        self.specs.values().collect()
    }

    pub fn select_backend(
        &self,
        requested_profile: &str,
        available_profiles: &BTreeSet<String>,
        allow_fallback: bool,
        fallback_chain: &[&str],
    ) -> Result<SelectedBackendOutcome, String> {
        let spec = self
            .specs
            .get(requested_profile)
            .ok_or_else(|| format!("unknown backend profile '{requested_profile}'"))?;
        if spec.admission == AdmissionState::Rejected {
            return Err(format!(
                "refused rejected backend profile '{}': {}",
                spec.profile_id, spec.notes
            ));
        }
        if spec.admission == AdmissionState::Disabled {
            return Err(format!("backend profile '{}' is disabled", spec.profile_id));
        }
        if available_profiles.contains(requested_profile) {
            return Ok(SelectedBackendOutcome {
                requested_profile: requested_profile.into(),
                selected_profile: requested_profile.into(),
                fell_back: false,
                admission: spec.admission,
                reason: "requested backend available".into(),
            });
        }
        if !allow_fallback {
            return Err(format!(
                "requested backend '{}' is unavailable and silent fallback is disabled",
                requested_profile
            ));
        }
        for &cand in fallback_chain {
            if let Some(fb) = self.specs.get(cand)
                && !matches!(fb.admission, AdmissionState::Rejected | AdmissionState::Disabled)
                && available_profiles.contains(cand)
            {
                return Ok(SelectedBackendOutcome {
                    requested_profile: requested_profile.into(),
                    selected_profile: cand.into(),
                    fell_back: true,
                    admission: fb.admission,
                    reason: format!("explicit fallback from '{requested_profile}' to '{cand}'"),
                });
            }
        }
        Err(format!(
            "requested backend '{requested_profile}' and all explicit fallbacks are unavailable"
        ))
    }

    pub fn evaluate_compatibility(
        &self,
        policy: &CompatibilityPolicy,
        query_space: &str,
        query_producer: &str,
        query_dim: u32,
        index_space: &str,
        index_producer: &str,
        index_dim: u32,
    ) -> CompatibilityDecision {
        if self.is_rejected_producer(query_producer) || self.is_rejected_producer(index_producer) {
            return CompatibilityDecision {
                compatible: false,
                same_space: false,
                bridged: false,
                query_space: query_space.into(),
                query_producer: query_producer.into(),
                index_space: index_space.into(),
                index_producer: index_producer.into(),
                reason: "rejected backend producer cannot participate in numerical compatibility".into(),
            };
        }
        if query_dim != index_dim {
            return CompatibilityDecision {
                compatible: false,
                same_space: false,
                bridged: false,
                query_space: query_space.into(),
                query_producer: query_producer.into(),
                index_space: index_space.into(),
                index_producer: index_producer.into(),
                reason: format!("dimension mismatch: query={query_dim}, index={index_dim}"),
            };
        }
        if query_space == index_space {
            return CompatibilityDecision {
                compatible: true,
                same_space: true,
                bridged: false,
                query_space: query_space.into(),
                query_producer: query_producer.into(),
                index_space: index_space.into(),
                index_producer: index_producer.into(),
                reason: "exact same NumericalSpace identity".into(),
            };
        }
        if !policy.allow_cross_backend_read {
            return CompatibilityDecision {
                compatible: false,
                same_space: false,
                bridged: false,
                query_space: query_space.into(),
                query_producer: query_producer.into(),
                index_space: index_space.into(),
                index_producer: index_producer.into(),
                reason: "fail-closed: cross-backend query/index space mix requires explicit compatibility policy".into(),
            };
        }
        let idx_ok = policy.compatible_index_spaces.is_empty()
            || policy.compatible_index_spaces.contains(index_space);
        let q_ok = policy.compatible_query_spaces.is_empty()
            || policy.compatible_query_spaces.contains(query_space);
        if idx_ok && q_ok {
            CompatibilityDecision {
                compatible: true,
                same_space: false,
                bridged: true,
                query_space: query_space.into(),
                query_producer: query_producer.into(),
                index_space: index_space.into(),
                index_producer: index_producer.into(),
                reason: "explicitly authorized cross-backend compatibility bridge".into(),
            }
        } else {
            CompatibilityDecision {
                compatible: false,
                same_space: false,
                bridged: false,
                query_space: query_space.into(),
                query_producer: query_producer.into(),
                index_space: index_space.into(),
                index_producer: index_producer.into(),
                reason: "query/index pair not included in explicit compatibility bridge allowlist".into(),
            }
        }
    }
}
