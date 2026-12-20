//! CF-02 & CF-05: Shared Evidence Environment, No-Fabricated-Atomic Pin Validation, and
//! Permission- & Currentness-Gated Source Resolution (`PH-05` sec 12-16, 32-35).

use memory_ascent_bc1_03::RevisionRef;
use pharos_lexicon::{
    evaluate_currentness, AuthorizedSourcePopulation, Bc1SourceProvider, ConservationError,
    CurrentnessReport, DimensionCurrency, DurableSourceBinding, IdentityAuthority,
    LexicalGeneration, PermissionCheckStage, PharosLexicon, ReadPolicy, SourceAccessContext,
    SourceProvider,
};
use std::collections::BTreeMap;

/// Compact shared request environment across participating Memory Ascent organs (`PH-05` sec 12-13).
///
/// Does NOT fabricate a single global cross-organ atomic transaction lock: holds each organ's
/// actual independent version/digest pin and requires explicit revalidation before returning
/// current evidence.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ConfluenceEnvironment {
    pub store_instance: String,
    pub store_namespace: String,
    pub population: AuthorizedSourcePopulation,
    pub resource_heads: BTreeMap<String, String>,
    pub authority_pins: Vec<(String, u64)>,
    pub pharos_generation_digest: [u8; 32],
    pub pharos_canonical_seal: [u8; 32],
    pub pharos_profile_digest: [u8; 32],
    pub genesis_spec_id: Option<String>,
    pub graph_topology_digest: Option<[u8; 32]>,
    pub graph_authority_digest: Option<[u8; 32]>,
    pub numerical_space_id: Option<String>,
    pub numerical_generation_id: Option<String>,
    pub numerical_representation_id: Option<String>,
    pub access_context_digest: [u8; 32],
    pub read_policy: ReadPolicy,
}

impl ConfluenceEnvironment {
    #[allow(clippy::too_many_arguments)]
    pub fn pin(
        provider: &Bc1SourceProvider<'_>,
        population: &AuthorizedSourcePopulation,
        lexicon: &PharosLexicon,
        generation: &LexicalGeneration,
        authorities: &[&dyn IdentityAuthority],
        access: &dyn SourceAccessContext,
        read_policy: ReadPolicy,
        genesis_spec_id: Option<String>,
        graph_topology_digest: Option<[u8; 32]>,
        graph_authority_digest: Option<[u8; 32]>,
        numerical_pins: Option<(String, String, String)>,
    ) -> Result<Self, ConservationError> {
        let mut resource_heads = BTreeMap::new();
        for res_id in &population.resources {
            if access
                .authorize_source(
                    provider.store_namespace(),
                    res_id,
                    PermissionCheckStage::BeforeEnumeration,
                )
                .is_err()
            {
                continue;
            }
            if let Some(head) = provider.inspect_head(res_id)? {
                resource_heads.insert(head.resource_id, head.current_revision_id);
            }
        }
        let authority_pins = authorities
            .iter()
            .map(|a| {
                let id = a.instance().id.clone();
                let rev = lexicon.authority_revision(&id).unwrap_or(0);
                (id, rev)
            })
            .collect();
        let (num_space, num_gen, num_repr) = match numerical_pins {
            Some((s, g, r)) => (Some(s), Some(g), Some(r)),
            None => (None, None, None),
        };
        Ok(Self {
            store_instance: provider.store_instance().to_owned(),
            store_namespace: provider.store_namespace().to_owned(),
            population: population.clone(),
            resource_heads,
            authority_pins,
            pharos_generation_digest: generation.digest(),
            pharos_canonical_seal: generation.canonical_seal(),
            pharos_profile_digest: generation.profile_digest(),
            genesis_spec_id,
            graph_topology_digest,
            graph_authority_digest,
            numerical_space_id: num_space,
            numerical_generation_id: num_gen,
            numerical_representation_id: num_repr,
            access_context_digest: access.context_digest(),
            read_policy,
        })
    }

    /// Revalidates that all recorded cross-organ pins match current live state when `RequireCurrent`
    /// is in force (`PH-05` sec 13, 35). Refuses stale or changed environments instead of silently
    /// pretending cross-organ atomicity.
    #[allow(clippy::too_many_arguments)]
    pub fn revalidate_resource_currentness(
        &self,
        lexicon: &PharosLexicon,
        generation: &LexicalGeneration,
        provider: &Bc1SourceProvider<'_>,
        reference: &RevisionRef,
        authorities: &[&dyn IdentityAuthority],
        access: &dyn SourceAccessContext,
        stage: PermissionCheckStage,
    ) -> Result<CurrentnessReport, ConservationError> {
        if access.context_digest() != self.access_context_digest {
            return Err(ConservationError::PermissionDenied {
                stage,
                resource_id: reference.resource_id.clone(),
                reason: "access context changed since ConfluenceEnvironment pin".into(),
            });
        }
        let report = evaluate_currentness(
            lexicon,
            generation,
            provider,
            reference,
            authorities,
            access,
            stage,
        );
        if matches!(report.permission, DimensionCurrency::Denied { .. }) {
            return Err(ConservationError::PermissionDenied {
                stage,
                resource_id: reference.resource_id.clone(),
                reason: match &report.permission {
                    DimensionCurrency::Denied { detail } => detail.clone(),
                    _ => "denied".into(),
                },
            });
        }
        if self.read_policy == ReadPolicy::RequireCurrent && !report.all_current() {
            return Err(ConservationError::NotCurrent(Box::new(report)));
        }
        if self.read_policy == ReadPolicy::RequireCurrent {
            if generation.digest() != self.pharos_generation_digest
                || generation.canonical_seal() != self.pharos_canonical_seal
                || generation.profile_digest() != self.pharos_profile_digest
            {
                let mut stale_report = report;
                stale_report.recognition = DimensionCurrency::Superseded {
                    detail: "pinned Pharos generation differs from live generation".into(),
                };
                return Err(ConservationError::NotCurrent(Box::new(stale_report)));
            }
            for (auth_id, pinned_rev) in &self.authority_pins {
                if lexicon.authority_revision(auth_id).unwrap_or(0) != *pinned_rev {
                    let mut stale_report = report;
                    stale_report.identity = DimensionCurrency::Superseded {
                        detail: format!(
                            "pinned authority {auth_id} revision {pinned_rev} differs from current revision"
                        ),
                    };
                    return Err(ConservationError::NotCurrent(Box::new(stale_report)));
                }
            }
            if let Some(pinned_head) = self.resource_heads.get(&reference.resource_id) {
                if pinned_head != &reference.revision_id {
                    let mut superseded_report = report;
                    superseded_report.source = DimensionCurrency::Superseded {
                        detail: format!(
                            "pinned revision {} differs from current head {}",
                            reference.revision_id, pinned_head
                        ),
                    };
                    return Err(ConservationError::NotCurrent(Box::new(superseded_report)));
                }
            }
        }
        Ok(report)
    }
}

/// Trusted consumer gate wrapping PH-04's raw `SourceProvider::resolve_verified_interval`
/// (`PH-05` sec 34 & `note_4b80857704b04d0d` interface seam resolution).
///
/// Enforces BOTH source-read permission (`BeforeRead` -> `BeforeReturn`) AND `ReadPolicy`
/// currentness BEFORE returning verified bytes.
#[allow(clippy::too_many_arguments)]
pub fn resolve_verified_interval_authorized(
    env: &ConfluenceEnvironment,
    lexicon: &PharosLexicon,
    generation: &LexicalGeneration,
    provider: &Bc1SourceProvider<'_>,
    binding: &DurableSourceBinding,
    authorities: &[&dyn IdentityAuthority],
    access: &dyn SourceAccessContext,
) -> Result<String, ConservationError> {
    let reference = binding.revision_ref();
    let _report = env.revalidate_resource_currentness(
        lexicon,
        generation,
        provider,
        &reference,
        authorities,
        access,
        PermissionCheckStage::BeforeRead,
    )?;
    let slice = provider.resolve_verified_interval(binding)?;
    if let Err(reason) = access.authorize_source(
        provider.store_namespace(),
        &binding.resource_id,
        PermissionCheckStage::BeforeReturn,
    ) {
        return Err(ConservationError::PermissionDenied {
            stage: PermissionCheckStage::BeforeReturn,
            resource_id: binding.resource_id.clone(),
            reason,
        });
    }
    Ok(slice)
}
